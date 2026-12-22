-- ===== v69: Eksik bilgi kontrolü (migration_v69.sql ile aynı) =====
-- UYGULAMA SIRASI: önce SQL (Supabase > SQL Editor, bir kez), sonra deploy. Eski kod bu dosyadan etkilenmez.
-- Yeni oturum türü "eksik": PMS Misafir Rezervasyonları listesinde eksik kimlik / telefon takibi.
-- Durum yalnızca onaya_gonder / onay_karar / eb_iptal ile değişir (kb_sessions ile aynı kural). Kimlik ve telefon değerleri saklanmaz.
begin;

create table public.eb_sessions (
  id uuid primary key default gen_random_uuid(),
  created_at timestamptz not null default now(),
  created_by uuid not null default auth.uid() references public.profiles(id),
  kontrol_tarihi date,
  items jsonb not null default '[]',        -- [{ key, room_no, guest, agency, market, rez_id, arrival, eksik: ['kimlik','telefon'] }]
  guncel jsonb,                             -- güncel rapor doğrulaması: [{ key, sonuc: dolu|hala_eksik|bulunamadi, eksik: [] }]
  status text not null default 'acik' check (status in ('acik','bekliyor','onaylandi','geri','iptal')),
  submitted_by uuid references public.profiles(id),
  submitted_at timestamptz,
  decided_by uuid references public.profiles(id),
  decided_at timestamptz,
  durum_notu text not null default ''
);
create index on public.eb_sessions (created_at);

create table public.eb_entries (
  id uuid primary key default gen_random_uuid(),
  session_id uuid not null references public.eb_sessions(id) on delete cascade,
  satir_key text not null,
  tamamlandi boolean not null default false,
  neden text not null default '',
  updated_by uuid references public.profiles(id),
  updated_at timestamptz not null default now(),
  unique (session_id, satir_key)
);

-- İşaretleyen ve saat veritabanında damgalanır (istemci değerine güvenilmez)
create function public.eb_entries_stamp() returns trigger language plpgsql as $$
begin new.updated_by := auth.uid(); new.updated_at := now(); return new; end $$;
revoke execute on function public.eb_entries_stamp() from public, anon, authenticated;
create trigger eb_entries_stamp before insert or update on public.eb_entries for each row execute function public.eb_entries_stamp();

alter table public.eb_sessions enable row level security;
alter table public.eb_entries enable row level security;

create policy ebs_read on public.eb_sessions for select to authenticated using (has_perm('checkin','view'));
create policy ebs_add on public.eb_sessions for insert to authenticated
  with check (has_perm('checkin','add') and created_by = auth.uid() and status = 'acik' and submitted_by is null and decided_by is null);
create policy ebs_upd on public.eb_sessions for update to authenticated
  using (has_perm('checkin','add') and status in ('acik','geri')) with check (status in ('acik','geri'));
create policy ebs_del on public.eb_sessions for delete to authenticated using (has_perm('checkin','delete') and status <> 'onaylandi');
create policy ebe_read on public.eb_entries for select to authenticated using (has_perm('checkin','view'));
create policy ebe_add on public.eb_entries for insert to authenticated
  with check (has_perm('checkin','add') and exists (select 1 from public.eb_sessions s where s.id = session_id and s.status in ('acik','geri')));
create policy ebe_upd on public.eb_entries for update to authenticated
  using (has_perm('checkin','add') and exists (select 1 from public.eb_sessions s where s.id = session_id and s.status in ('acik','geri')))
  with check (has_perm('checkin','add'));

revoke all on public.eb_sessions, public.eb_entries from public, anon, authenticated;
grant select, insert, delete on public.eb_sessions to authenticated;
grant update (guncel) on public.eb_sessions to authenticated;          -- durum sütunları istemciye kapalı
grant select on public.eb_entries to authenticated;
grant insert (session_id, satir_key, tamamlandi, neden) on public.eb_entries to authenticated;
grant update (tamamlandi, neden) on public.eb_entries to authenticated;
grant all on public.eb_sessions, public.eb_entries to service_role;

-- Kontrol edilmeyecek market kodları (Rapordaki "Market" sütunu). Listede olmayan market otomatik kontrol edilir.
insert into public.checkin_settings (key, value) values ('excluded_markets', '["MICE","CASINO"]') on conflict (key) do nothing;

-- Onaya gönder: hazırlayanın kendisi ya da süpervizör ve üstü. 'eksik': Tamamlandı kaydı varsa güncel rapor doğrulaması şart.
create or replace function public.onaya_gonder(p_tur text, p_id uuid) returns void language plpgsql security definer set search_path = public as $$
declare v_owner uuid; v_status text;
begin
  if my_role() is null or not has_perm('checkin','add') then raise exception 'Bu işlem için yetkiniz yok.'; end if;
  if p_tur = 'kayit' then
    select created_by, status into v_owner, v_status from kb_sessions where id = p_id for update;
  elsif p_tur = 'eksik' then
    select created_by, status into v_owner, v_status from eb_sessions where id = p_id for update;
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
  elsif p_tur = 'eksik' then
    if v_status not in ('acik','geri') then raise exception 'Bu oturum onaya gönderilemez.'; end if;
    -- Tamamlandı işaretli HER kayıt güncel rapor doğrulamasında (guncel) yer almalı; boş, eski veya eksik guncel kabul edilmez
    if exists (select 1 from eb_entries e where e.session_id = p_id and e.tamamlandi
        and not exists (select 1 from eb_sessions s, jsonb_array_elements(coalesce(s.guncel, '[]'::jsonb)) g where s.id = p_id and g->>'key' = e.satir_key)) then
      raise exception 'Tamamlandı işaretli her kayıt için güncel rapor doğrulaması gerekli.'; end if;
    update eb_sessions set status = 'bekliyor', submitted_by = auth.uid(), submitted_at = now(),
      decided_by = null, decided_at = null, durum_notu = '' where id = p_id;
  else
    if v_status not in ('taslak','geri') then raise exception 'Bu rapor onaya gönderilemez.'; end if;
    update checkin_reports set status = 'bekliyor', submitted_by = auth.uid(), submitted_at = now(),
      decided_by = null, decided_at = null, durum_notu = '' where id = p_id;
  end if;
end $$;

-- Onayla / geri gönder: kontrolü yapanlardan üst seviye; Yönetici kontrolünü başka bir Yönetici onaylar
create or replace function public.onay_karar(p_tur text, p_id uuid, p_onay boolean, p_not text default '') returns void
language plpgsql security definer set search_path = public as $$
declare v_status text; v_who uuid[]; v_me int; v_max int;
begin
  if my_role() is null or not has_perm('checkin','view') then raise exception 'Bu işlem için yetkiniz yok.'; end if;
  if p_tur = 'kayit' then
    select status, array[created_by, submitted_by] into v_status, v_who from kb_sessions where id = p_id for update;
    v_who := v_who || array(select distinct created_by from kb_entries where session_id = p_id);
  elsif p_tur = 'eksik' then
    select status, array[created_by, submitted_by] into v_status, v_who from eb_sessions where id = p_id for update;
    v_who := v_who || array(select distinct updated_by from eb_entries where session_id = p_id and updated_by is not null);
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
  elsif p_tur = 'eksik' then
    -- Geri gönderilen oturumda eski doğrulama silinir; düzeltmeden sonra güncel rapor yeniden yüklenir
    update eb_sessions set status = case when p_onay then 'onaylandi' else 'geri' end, guncel = case when p_onay then guncel else null end,
      decided_by = auth.uid(), decided_at = now(), durum_notu = btrim(coalesce(p_not,'')) where id = p_id;
  else
    update checkin_reports set status = case when p_onay then 'onaylandi' else 'geri' end,
      decided_by = auth.uid(), decided_at = now(), durum_notu = btrim(coalesce(p_not,'')) where id = p_id;
  end if;
end $$;

-- Açık oturumu iptal: Yönetici, Manager, Süpervizör; sebep zorunlu, oturum silinmez
create function public.eb_iptal(p_id uuid, p_not text) returns void language plpgsql security definer set search_path = public as $$
begin
  if coalesce(my_role(),'') not in ('admin','supervisor') then raise exception 'Oturumu yalnızca yönetici, manager veya süpervizör iptal edebilir.'; end if;
  if btrim(coalesce(p_not,'')) = '' then raise exception 'İptal sebebini yazın.'; end if;
  update eb_sessions set status = 'iptal', decided_by = auth.uid(), decided_at = now(), durum_notu = btrim(p_not)
    where id = p_id and status in ('acik','geri');
  if not found then raise exception 'Yalnızca açık oturum iptal edilebilir.'; end if;
end $$;

revoke execute on function public.onaya_gonder(text,uuid), public.onay_karar(text,uuid,boolean,text), public.eb_iptal(uuid,text) from public, anon;
grant execute on function public.onaya_gonder(text,uuid), public.onay_karar(text,uuid,boolean,text), public.eb_iptal(uuid,text) to authenticated;

-- Saklama: onaylanan / onay bekleyen 1 yıl, diğerleri ayarlardaki gün sayısı (eksik oturumlar da dahil)
create or replace function public.purge_checkin_reports() returns int language plpgsql security definer set search_path = public as $$
declare days int; n int; m int; k int;
begin
  select coalesce((select (value #>> '{}')::int from checkin_settings where key = 'retention_days'), 30) into days;
  delete from checkin_reports where created_at < now() - case when status in ('bekliyor','onaylandi') then interval '365 days' else make_interval(days => greatest(days, 1)) end;
  get diagnostics n = row_count;
  delete from kb_sessions where created_at < now() - case when status in ('bekliyor','onaylandi') then interval '365 days' else make_interval(days => greatest(days, 1)) end;
  get diagnostics m = row_count;
  delete from eb_sessions where created_at < now() - case when status in ('bekliyor','onaylandi') then interval '365 days' else make_interval(days => greatest(days, 1)) end;
  get diagnostics k = row_count;
  return n + m + k;
end $$;

commit;
