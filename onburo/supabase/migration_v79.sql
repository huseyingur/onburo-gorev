-- v79: Zorunlu vardiya kontrolleri yapılmadan / bitirilmeden vardiya devredilemez. Süpervizör ve üstü sebep yazıp atlayabilir.
-- Sıra: v77 ve v78'den sonra; önce bu SQL, HEMEN ardından deploy.

begin;

-- Bir anın vardiya günü ve vardiyası (A 08-16, B 16-24, C 00-08; C önceki günündür)
create or replace function public.vardiya_an(p timestamptz, out gun date, out vardiya text)
language sql immutable set search_path = public as $$
  select (l::date - case when l::time < '08:00' then 1 else 0 end),
         case when l::time < '08:00' then 'C' when l::time < '16:00' then 'A' else 'B' end
  from (select p at time zone 'Europe/Nicosia' as l) x
$$;
revoke execute on function public.vardiya_an(timestamptz) from public, anon;
grant execute on function public.vardiya_an(timestamptz) to authenticated, service_role;

-- Üç oturum tablosuna gün ve vardiya; eski kayıtlar oluşturulma anından doldurulur
alter table public.kb_sessions add column if not exists vardiya_gunu date, add column if not exists vardiya text check (vardiya in ('A','B','C'));
alter table public.checkin_reports add column if not exists vardiya_gunu date, add column if not exists vardiya text check (vardiya in ('A','B','C'));
alter table public.eb_sessions add column if not exists vardiya_gunu date, add column if not exists vardiya text check (vardiya in ('A','B','C'));
update public.kb_sessions set vardiya_gunu = (public.vardiya_an(created_at)).gun, vardiya = (public.vardiya_an(created_at)).vardiya where vardiya is null;
update public.checkin_reports set vardiya_gunu = (public.vardiya_an(created_at)).gun, vardiya = (public.vardiya_an(created_at)).vardiya where vardiya is null;
update public.eb_sessions set vardiya_gunu = (public.vardiya_an(created_at)).gun, vardiya = (public.vardiya_an(created_at)).vardiya where vardiya is null;
alter table public.kb_sessions alter column vardiya_gunu set default (public.vardiya_an(now())).gun, alter column vardiya set default (public.vardiya_an(now())).vardiya,
  alter column vardiya_gunu set not null, alter column vardiya set not null;
alter table public.checkin_reports alter column vardiya_gunu set default (public.vardiya_an(now())).gun, alter column vardiya set default (public.vardiya_an(now())).vardiya,
  alter column vardiya_gunu set not null, alter column vardiya set not null;
alter table public.eb_sessions alter column vardiya_gunu set default (public.vardiya_an(now())).gun, alter column vardiya set default (public.vardiya_an(now())).vardiya,
  alter column vardiya_gunu set not null, alter column vardiya set not null;

-- Zorunlu kontroller ve geçiş anı: bu andan önce başlayan vardiyalarda "yapılmadı" aranmaz
insert into public.checkin_settings (key, value) values
  ('zorunlu_kontroller', '{"kayit":["A","B"],"voucher":["A","B"],"eksik":["A","B"]}'),
  ('zorunlu_baslangic', to_jsonb(now()))
on conflict (key) do nothing;
-- Geçiş anı arayüzden değiştirilemez / silinemez: yoksa zorunlu kontroller iz bırakmadan kapanır
drop policy if exists cs_write on public.checkin_settings;
create policy cs_write on public.checkin_settings for all to authenticated
  using ((select my_role()) in ('admin','supervisor') and key <> 'zorunlu_baslangic')
  with check ((select my_role()) in ('admin','supervisor') and key <> 'zorunlu_baslangic');

create table if not exists public.kontrol_atlama (
  duty_date date not null,
  shift text not null check (shift in ('A','B','C')),
  tur text not null check (tur in ('kayit','voucher','eksik')),
  sebep text not null check (length(trim(sebep)) > 0),
  created_by uuid not null references public.profiles(id),
  created_at timestamptz not null default now(),
  primary key (duty_date, shift, tur)
);
alter table public.kontrol_atlama enable row level security;
revoke all on public.kontrol_atlama from anon, authenticated;
grant select on public.kontrol_atlama to authenticated;   -- yazma yalnızca kontrol_atla ile
grant all on public.kontrol_atlama to service_role;
drop policy if exists kontrol_atlama_read on public.kontrol_atlama;
create policy kontrol_atlama_read on public.kontrol_atlama for select to authenticated
  using ((select has_perm('checkin','view')) or (select has_perm('devir_takip','view')) or (select has_perm('vardiya_kapat','view')));

create or replace function public.kontrol_atla(p_date date, p_shift text, p_tur text, p_not text) returns void
language plpgsql security definer set search_path = public as $$
begin
  if my_role() is null or coalesce(onay_sira(auth.uid()), 0) < 2 then raise exception 'Kontrolü yalnızca süpervizör ve üstü atlayabilir.'; end if;
  if length(trim(coalesce(p_not, ''))) < 3 then raise exception 'Atlama sebebini yazın (en az 3 harf).'; end if;
  insert into kontrol_atlama (duty_date, shift, tur, sebep, created_by) values (p_date, p_shift, p_tur, trim(p_not), auth.uid())
    on conflict (duty_date, shift, tur) do update set sebep = excluded.sebep, created_by = excluded.created_by, created_at = now();
end $$;
revoke execute on function public.kontrol_atla(date,text,text,text) from public, anon;
grant execute on function public.kontrol_atla(date,text,text,text) to authenticated;

/* [{ tur, neden: 'yapilmadi' | 'acik', id }]. Başlatılıp bitirilmemiş (açık / geri) kayıt her vardiyada engeller.
   "Yapılmadı" yalnızca o vardiyada zorunlu türler için. Atlanan tür listeye girmez. Yalnızca diğer fonksiyonlar çağırır */
create or replace function public.kontrol_eksikleri(p_date date, p_shift text) returns jsonb
language sql stable security definer set search_path = public as $$
  with g as (  -- geçiş anı
    select coalesce((select (value #>> '{}')::timestamptz from checkin_settings where key = 'zorunlu_baslangic'), 'infinity') as bas
  ), k as (
    select 'kayit' as tur, id, status, created_at from kb_sessions where vardiya_gunu = p_date and vardiya = p_shift
    union all select 'voucher', id, status, created_at from checkin_reports where vardiya_gunu = p_date and vardiya = p_shift
    union all select 'eksik', id, status, created_at from eb_sessions where vardiya_gunu = p_date and vardiya = p_shift
  ), d as (
    select t.tur, t.sira,
      (select id from k, g where k.tur = t.tur and k.status in ('acik','geri') and k.created_at >= g.bas order by created_at desc limit 1) as acik,
      exists (select 1 from k where k.tur = t.tur and k.status in ('bekliyor','onaylandi')) as tamam,
      coalesce((select value -> t.tur ? p_shift from checkin_settings where key = 'zorunlu_kontroller'), false)
        and (case p_shift when 'A' then p_date + time '08:00' when 'B' then p_date + time '16:00' else (p_date + 1) + time '00:00' end) at time zone 'Europe/Nicosia'
            >= (select bas from g) as zorunlu
    from (values ('kayit', 1), ('voucher', 2), ('eksik', 3)) as t(tur, sira)
  )
  select coalesce(jsonb_agg(jsonb_build_object('tur', tur, 'neden', case when acik is null then 'yapilmadi' else 'acik' end, 'id', acik) order by sira), '[]'::jsonb)
  from d
  where (acik is not null or (zorunlu and not tamam))
    and not exists (select 1 from kontrol_atlama a where a.duty_date = p_date and a.shift = p_shift and a.tur = d.tur)
$$;
revoke execute on function public.kontrol_eksikleri(date,text) from public, anon, authenticated;

create or replace function public.devir_onizleme(p_date date, p_shift text) returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  if not has_perm('vardiya_kapat','view') then raise exception 'Vardiya kapatma yetkiniz yok.'; end if;
  return devir_durum(p_date, p_shift) || jsonb_build_object('kontroller', kontrol_eksikleri(p_date, p_shift));
end $$;
revoke execute on function public.devir_onizleme(date, text) from public, anon;
grant execute on function public.devir_onizleme(date, text) to authenticated;

-- Voucher kaydı seçilen gün ve vardiyayla açılır (yeniden yüklemede vardiya değişmez)
drop function if exists public.voucher_kaydet(uuid,date,jsonb,jsonb);
create or replace function public.voucher_kaydet(p_id uuid, p_tarih date, p_ozet jsonb, p_rows jsonb, p_gun date default null, p_vardiya text default null) returns uuid
language plpgsql security definer set search_path = public as $$
declare v_id uuid := p_id; v_owner uuid; v_status text;
begin
  if my_role() is null or not has_perm('checkin','add') then raise exception 'Bu işlem için yetkiniz yok.'; end if;
  if v_id is null then
    insert into checkin_reports (created_by, kontrol_tarihi, ozet, vardiya_gunu, vardiya)
      values (auth.uid(), p_tarih, coalesce(p_ozet, '{}'), coalesce(p_gun, (vardiya_an(now())).gun), coalesce(p_vardiya, (vardiya_an(now())).vardiya)) returning id into v_id;
  else
    select created_by, status into v_owner, v_status from checkin_reports where id = v_id for update;
    if v_owner is null then raise exception 'Kayıt bulunamadı.'; end if;
    if v_owner <> auth.uid() and my_role() not in ('admin','supervisor') then raise exception 'Yalnızca kendi kaydınızı değiştirebilirsiniz.'; end if;
    if v_status not in ('acik','geri') then raise exception 'Bu rapor artık değiştirilemez.'; end if;
    update checkin_reports set kontrol_tarihi = p_tarih, ozet = coalesce(p_ozet, '{}') where id = v_id;
    delete from checkin_report_rows where report_id = v_id;
  end if;
  insert into checkin_report_rows (report_id, sira, durum, kind, oda_no, acenta, voucher_no, misafirler, farklar, detay, takip_durumu, note)
    select v_id, coalesce(x.sira, 0), x.durum, coalesce(x.kind, 'match'), coalesce(x.oda_no, ''), coalesce(x.acenta, ''), coalesce(x.voucher_no, ''),
      coalesce(x.misafirler, ''), coalesce(x.farklar, '[]'), coalesce(x.detay, '{}'), x.takip_durumu, coalesce(x.note, '')
    from jsonb_to_recordset(p_rows) as x(sira int, durum text, kind text, oda_no text, acenta text, voucher_no text, misafirler text,
      farklar jsonb, detay jsonb, takip_durumu text, note text);
  return v_id;
end $$;
revoke execute on function public.voucher_kaydet(uuid,date,jsonb,jsonb,date,text) from public, anon;
grant execute on function public.voucher_kaydet(uuid,date,jsonb,jsonb,date,text) to authenticated;

-- Devreden imzası (v55) + kontrol şartı; atlanan kontroller imzalanan listeye yazılır
create or replace function public.devir_ver(p_user uuid, p_date date, p_shift text, p_cash text, p_reasons jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare d jsonb; v_tasks jsonb; v_id uuid; v_now timestamp := now() at time zone 'Europe/Nicosia';
begin
  perform devir_kimlik(p_user);
  perform pg_advisory_xact_lock(hashtext('shift_closings'));
  if p_shift not in ('A','B','C') then raise exception 'Vardiya geçersiz.'; end if;
  if v_now < p_date + (case p_shift when 'A' then interval '8 hours' when 'B' then interval '16 hours' else interval '24 hours' end) then
    raise exception 'Bu vardiya henüz başlamadı.'; end if;
  if p_date < v_now::date - 3 then raise exception 'Üç günden eski vardiya kapatılamaz.'; end if;
  if exists (select 1 from shift_closings where duty_date = p_date and shift = p_shift and status <> 'iade') then
    raise exception 'Bu vardiya için devir zaten yapılmış.'; end if;

  d := devir_durum(p_date, p_shift);
  if devir_acik_checklist(d) > 0 then raise exception 'Açık checklist maddesi var: % görev tamamlanmadan vardiya kapatılamaz.', devir_acik_checklist(d); end if;
  if jsonb_array_length(kontrol_eksikleri(p_date, p_shift)) > 0 then raise exception 'Kontroller tamamlanmadan vardiya devredilemez.'; end if;
  if p_cash is null or p_cash not like 'devir/%'
     or not exists (select 1 from storage.objects where bucket_id = 'kasa-raporlari' and name = p_cash) then
    raise exception 'Kasa formu fotoğrafı yüklenmeden devredilemez.'; end if;
  if exists (select 1 from jsonb_array_elements(d -> 'tasks') x where length(trim(coalesce(p_reasons ->> (x ->> 'id'), ''))) < 3) then
    raise exception 'Devredilen her görev için sebep yazın (en az 3 harf).'; end if;

  select coalesce(jsonb_agg(x || jsonb_build_object('reason', trim(p_reasons ->> (x ->> 'id'))) order by n), '[]'::jsonb)
    into v_tasks from jsonb_array_elements(d -> 'tasks') with ordinality as e(x, n);
  insert into shift_closings (duty_date, shift, giver, cash_path, snapshot)
    values (p_date, p_shift, p_user, p_cash, jsonb_set(d, '{tasks}', v_tasks) || jsonb_build_object('atlamalar', coalesce((
      select jsonb_agg(jsonb_build_object('tur', a.tur, 'sebep', a.sebep, 'who', p.full_name, 'at', a.created_at) order by a.tur)
      from kontrol_atlama a left join profiles p on p.id = a.created_by where a.duty_date = p_date and a.shift = p_shift), '[]'::jsonb))) returning id into v_id;
  return v_id;
end $$;
revoke execute on function public.devir_ver(uuid, date, text, text, jsonb) from public, anon, authenticated;
grant execute on function public.devir_ver(uuid, date, text, text, jsonb) to service_role;

commit;
