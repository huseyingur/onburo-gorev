-- v47: Check-in Kontrol raporlarında yönetici onayı, oturum iptali ve onaylı raporlar için 1 yıl saklama.
-- Supabase > SQL Editor'de bir kez çalıştırın; HEMEN ardından yeni kodu yayınlayın (eski "Vardiyayı kapat" düğmesi bu dosyadan sonra çalışmaz).
begin;

-- Durumlar: kayıt oturumu acik → bekliyor → onaylandi | geri; acik/geri → iptal ('kapali' eski kayıtlar)
alter table public.kb_sessions drop constraint kb_sessions_status_check;
alter table public.kb_sessions add constraint kb_sessions_status_check
  check (status in ('acik','bekliyor','onaylandi','geri','iptal','kapali'));
alter table public.kb_sessions
  add column submitted_by uuid references public.profiles(id),
  add column submitted_at timestamptz,
  add column decided_by uuid references public.profiles(id),
  add column decided_at timestamptz,
  add column durum_notu text not null default '';

alter table public.checkin_reports
  add column status text not null default 'taslak' check (status in ('taslak','bekliyor','onaylandi','geri')),
  add column submitted_by uuid references public.profiles(id),
  add column submitted_at timestamptz,
  add column decided_by uuid references public.profiles(id),
  add column decided_at timestamptz,
  add column durum_notu text not null default '';

-- Onay sırası: 4 Yönetici, 3 Manager, 2 Süpervizör, 1 diğer personel (lib/onay.js ile aynı)
create function public.onay_sira(p uuid) returns int language sql stable security definer set search_path = public as $$
  select case when user_group = 'manager' then 3 when role = 'admin' then 4 when role = 'supervisor' then 2 else 1 end
  from profiles where id = p $$;
revoke execute on function public.onay_sira(uuid) from public, anon, authenticated;

-- Onaya gönder: hazırlayanın kendisi ya da süpervizör ve üstü
create function public.onaya_gonder(p_tur text, p_id uuid) returns void language plpgsql security definer set search_path = public as $$
declare v_owner uuid; v_status text;
begin
  if my_role() is null or not has_perm('checkin','add') then raise exception 'Bu işlem için yetkiniz yok.'; end if;
  if p_tur = 'kayit' then
    select created_by, status into v_owner, v_status from kb_sessions where id = p_id for update;
  elsif p_tur = 'voucher' then
    select created_by, status into v_owner, v_status from checkin_reports where id = p_id for update;
  end if;
  if v_owner is null then raise exception 'Kayıt bulunamadı.'; end if;
  if v_owner <> auth.uid() and my_role() not in ('admin','supervisor') then raise exception 'Yalnızca kendi kaydınızı onaya gönderebilirsiniz.'; end if;
  if p_tur = 'kayit' then
    if v_status not in ('acik','geri','kapali') then raise exception 'Bu oturum onaya gönderilemez.'; end if;
    if exists (select 1 from kb_entries where session_id = p_id and tur = 'istisna' and durum = 'acik') then
      raise exception 'Açık istisnalar kapatılmadan oturum bitirilemez.'; end if;
    update kb_sessions set status = 'bekliyor', submitted_by = auth.uid(), submitted_at = now(), closed_by = auth.uid(), closed_at = now(),
      decided_by = null, decided_at = null, durum_notu = '' where id = p_id;
  else
    if v_status not in ('taslak','geri') then raise exception 'Bu rapor onaya gönderilemez.'; end if;
    update checkin_reports set status = 'bekliyor', submitted_by = auth.uid(), submitted_at = now(),
      decided_by = null, decided_at = null, durum_notu = '' where id = p_id;
  end if;
end $$;

-- Onayla / geri gönder: kontrolü yapanlardan üst seviye; Yönetici kontrolünü başka bir Yönetici onaylar
create function public.onay_karar(p_tur text, p_id uuid, p_onay boolean, p_not text default '') returns void
language plpgsql security definer set search_path = public as $$
declare v_status text; v_who uuid[]; v_me int; v_max int;
begin
  if my_role() is null or not has_perm('checkin','view') then raise exception 'Bu işlem için yetkiniz yok.'; end if;
  if p_tur = 'kayit' then
    select status, array[created_by, submitted_by] into v_status, v_who from kb_sessions where id = p_id for update;
    v_who := v_who || array(select distinct created_by from kb_entries where session_id = p_id);
  elsif p_tur = 'voucher' then
    select status, array[created_by, submitted_by] into v_status, v_who from checkin_reports where id = p_id for update;
  end if;
  if v_status is distinct from 'bekliyor' then raise exception 'Bu kayıt onay beklemiyor.'; end if;
  v_me := onay_sira(auth.uid());
  select max(onay_sira(u)) into v_max from unnest(v_who) u;
  if auth.uid() = any(v_who) or v_me < 2 or not (v_me > v_max or (v_me = 4 and v_max = 4)) then
    raise exception 'Bu raporu yalnızca kontrolü yapanların üst seviyesindeki bir kullanıcı onaylayabilir.'; end if;
  if not p_onay and btrim(coalesce(p_not,'')) = '' then raise exception 'Geri gönderme sebebini yazın.'; end if;
  if p_tur = 'kayit' then
    update kb_sessions set status = case when p_onay then 'onaylandi' else 'geri' end,
      decided_by = auth.uid(), decided_at = now(), durum_notu = btrim(coalesce(p_not,'')) where id = p_id;
  else
    update checkin_reports set status = case when p_onay then 'onaylandi' else 'geri' end,
      decided_by = auth.uid(), decided_at = now(), durum_notu = btrim(coalesce(p_not,'')) where id = p_id;
  end if;
end $$;

-- Açık oturumu iptal: Yönetici, Manager, Süpervizör; sebep zorunlu, oturum silinmez
create function public.kb_iptal(p_id uuid, p_not text) returns void language plpgsql security definer set search_path = public as $$
begin
  if coalesce(my_role(),'') not in ('admin','supervisor') then raise exception 'Oturumu yalnızca yönetici, manager veya süpervizör iptal edebilir.'; end if;
  if btrim(coalesce(p_not,'')) = '' then raise exception 'İptal sebebini yazın.'; end if;
  update kb_sessions set status = 'iptal', decided_by = auth.uid(), decided_at = now(), durum_notu = btrim(p_not)
    where id = p_id and status in ('acik','geri');
  if not found then raise exception 'Yalnızca açık oturum iptal edilebilir.'; end if;
end $$;

revoke execute on function public.onaya_gonder(text,uuid), public.onay_karar(text,uuid,boolean,text), public.kb_iptal(uuid,text) from public, anon;
grant execute on function public.onaya_gonder(text,uuid), public.onay_karar(text,uuid,boolean,text), public.kb_iptal(uuid,text) to authenticated;

-- Durum yalnızca yukarıdaki fonksiyonlarla değişir
drop policy kbs_upd on public.kb_sessions;
revoke update on public.kb_sessions from authenticated;
revoke update (status, closed_at, closed_by) on public.kb_sessions from authenticated;

drop policy kbs_add on public.kb_sessions;
create policy kbs_add on public.kb_sessions for insert to authenticated
  with check (has_perm('checkin','add') and created_by = auth.uid() and status = 'acik' and submitted_by is null and decided_by is null);
drop policy cr_add on public.checkin_reports;
create policy cr_add on public.checkin_reports for insert to authenticated
  with check (has_perm('checkin','add') and created_by = auth.uid() and status = 'taslak' and submitted_by is null and decided_by is null);

-- Geri gönderilen oturum yeniden düzenlenebilir; onaylanan rapor kilitlidir ve elle silinemez
drop policy kbe_add on public.kb_entries;
create policy kbe_add on public.kb_entries for insert to authenticated
  with check (has_perm('checkin','add') and created_by = auth.uid() and exists (select 1 from public.kb_sessions s where s.id = session_id and s.status in ('acik','geri')));
drop policy kbe_upd on public.kb_entries;
create policy kbe_upd on public.kb_entries for update to authenticated
  using (tur = 'istisna' and has_perm('checkin','edit') and exists (select 1 from public.kb_sessions s where s.id = session_id and s.status in ('acik','geri')))
  with check (tur = 'istisna' and has_perm('checkin','edit'));
drop policy kbs_del on public.kb_sessions;
create policy kbs_del on public.kb_sessions for delete to authenticated using (has_perm('checkin','delete') and status <> 'onaylandi');
drop policy cr_del on public.checkin_reports;
create policy cr_del on public.checkin_reports for delete to authenticated
  using (status <> 'onaylandi' and (has_perm('checkin','delete') or (has_perm('checkin','add') and created_by = auth.uid())));
drop policy crr_upd on public.checkin_report_rows;
create policy crr_upd on public.checkin_report_rows for update to authenticated
  using (has_perm('checkin','edit') and exists (select 1 from public.checkin_reports r where r.id = report_id and r.status <> 'onaylandi'))
  with check (has_perm('checkin','edit'));
drop policy crr_add on public.checkin_report_rows;
create policy crr_add on public.checkin_report_rows for insert to authenticated
  with check (has_perm('checkin','add') and exists (select 1 from public.checkin_reports r where r.id = report_id and r.created_by = auth.uid() and r.status = 'taslak'));

-- Saklama: onaylanan / onay bekleyen 1 yıl, diğerleri ayarlardaki gün sayısı (varsayılan 30)
create or replace function public.purge_checkin_reports() returns int language plpgsql security definer set search_path = public as $$
declare days int; n int; m int;
begin
  select coalesce((select (value #>> '{}')::int from checkin_settings where key = 'retention_days'), 30) into days;
  delete from checkin_reports where created_at < now() - case when status in ('bekliyor','onaylandi') then interval '365 days' else make_interval(days => greatest(days, 1)) end;
  get diagnostics n = row_count;
  delete from kb_sessions where created_at < now() - case when status in ('bekliyor','onaylandi') then interval '365 days' else make_interval(days => greatest(days, 1)) end;
  get diagnostics m = row_count;
  return n + m;
end $$;

commit;
