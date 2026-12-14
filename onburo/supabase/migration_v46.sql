-- v46: Check-in Kontrol (voucher PDF ↔ PMS Excel raporları ve kayıt belgesi vardiya kontrolü).
-- Supabase > SQL Editor'de bir kez çalıştırın. Kodu yayınlamadan ÖNCE çalıştırılmalı.
-- Ham PDF / Excel dosyaları saklanmaz. Sonuç satırları ve PMS giriş listesi (oda, misafir adı) saklama süresi (varsayılan 30 gün) sonunda silinir.
begin;

-- Yeni yetki modülü: Check-in Kontrol (Yönetici ve Manager her zaman tam yetkili; Süpervizör ve Resepsiyonist varsayılan olarak kullanır)
alter table public.role_permissions drop constraint role_permissions_module_check;
alter table public.role_permissions add constraint role_permissions_module_check
  check (module in ('gorevlerim','vardiya','vardiya_plani','bilgilendirmeler','gruplar','checkin'));
insert into public.role_permissions (user_group, module, can_view, can_add, can_edit, can_delete)
select g, 'checkin', g in ('supervisor','receptionist'), g in ('supervisor','receptionist'), g in ('supervisor','receptionist'), g = 'supervisor'
from unnest(array['supervisor','receptionist','santralist','rezidans','bellboy','bellcaptain','buggy','trainee']) g
on conflict (user_group, module) do nothing;

-- Voucher kontrolü raporları
create table public.checkin_reports (
  id uuid primary key default gen_random_uuid(),
  created_at timestamptz not null default now(),
  created_by uuid not null default auth.uid() references public.profiles(id),
  kontrol_tarihi date,
  ozet jsonb not null default '{}'
);
create index on public.checkin_reports (created_at);

create table public.checkin_report_rows (
  id uuid primary key default gen_random_uuid(),
  report_id uuid not null references public.checkin_reports(id) on delete cascade,
  sira int not null default 0,
  durum text not null check (durum in ('ok','warn','err')),
  kind text not null default 'match' check (kind in ('match','unmatched')),
  oda_no text not null default '',
  acenta text not null default '',
  voucher_no text not null default '',
  misafirler text not null default '',
  farklar jsonb not null default '[]',
  detay jsonb not null default '{}',
  takip_durumu text check (takip_durumu in ('bildirildi','duzeltildi','onaylandi')),
  note text not null default ''
);
create index on public.checkin_report_rows (report_id, sira);

-- Ayarlar: konsept eşleme (sıra önemli), oda tipi alias, küçük anahtar-değer tablosu
create table public.concept_map (
  id uuid primary key default gen_random_uuid(),
  voucher_key text not null unique,
  pms_code text not null,
  sort_order int not null default 0          -- küçük olan önce denenir; ilk eşleşen kazanır
);
create table public.room_alias (voucher_key text primary key, pms_key text not null);
create table public.checkin_settings (key text primary key, value jsonb not null);
insert into public.concept_map (voucher_key, pms_code, sort_order) values
  ('ULTRAHERSEYDAHIL','UHD',10), ('ULTRAALLINCLUSIVE','UHD',20), ('ALLINCLUSIVE','AI',30), ('HERSEYDAHIL','AI',40);
insert into public.room_alias (voucher_key, pms_key) values
  ('RESIDENCE11','RESIDENCEDELUXE11'), ('RESIDENCE10','RESIDENCESTUDIO10');   -- tahmin: PMS oda adlarıyla doğrulayın
insert into public.checkin_settings (key, value) values
  ('excluded_agencies','["INDIVIDUAL","BOOKING.COM"]'), ('retention_days','30'), ('istisna_iki_kisi','true');

-- Kayıt belgesi kontrolü: vardiya oturumları, onaylar, istisnalar
create table public.kb_sessions (
  id uuid primary key default gen_random_uuid(),
  created_at timestamptz not null default now(),
  created_by uuid not null default auth.uid() references public.profiles(id),
  kontrol_tarihi date,
  pms jsonb not null default '[]',          -- [{ room_no, guests, agency, arrival, departure }]
  status text not null default 'acik' check (status in ('acik','kapali')),
  closed_at timestamptz,
  closed_by uuid references public.profiles(id)
);
create index on public.kb_sessions (created_at);

create table public.kb_entries (
  id uuid primary key default gen_random_uuid(),
  session_id uuid not null references public.kb_sessions(id) on delete cascade,
  created_at timestamptz not null default now(),
  created_by uuid not null default auth.uid() references public.profiles(id),
  tur text not null check (tur in ('onay','istisna')),
  oda_no text not null,
  girilen_isim text not null,
  pms_isim text,
  sonuc text not null check (sonuc in ('uyumlu','benzer','farkli','listede_yok')),
  anahtar_verildi boolean,
  note text not null default '',
  durum text check (durum in ('acik','kapandi')),   -- yalnızca istisnalar için
  closed_by uuid references public.profiles(id),
  closed_at timestamptz,
  kapatma_notu text
);
create index on public.kb_entries (session_id, created_at);

alter table public.checkin_reports enable row level security;
alter table public.checkin_report_rows enable row level security;
alter table public.concept_map enable row level security;
alter table public.room_alias enable row level security;
alter table public.checkin_settings enable row level security;
alter table public.kb_sessions enable row level security;
alter table public.kb_entries enable row level security;

-- Yetkiler role_permissions 'checkin' modülünden gelir (has_perm). Ayarları yalnızca yönetici / süpervizör değiştirir.
create policy cr_read on public.checkin_reports for select to authenticated using (has_perm('checkin','view'));
create policy cr_add on public.checkin_reports for insert to authenticated with check (has_perm('checkin','add') and created_by = auth.uid());
create policy cr_del on public.checkin_reports for delete to authenticated using (has_perm('checkin','delete') or (has_perm('checkin','add') and created_by = auth.uid()));
create policy crr_read on public.checkin_report_rows for select to authenticated using (has_perm('checkin','view'));
create policy crr_add on public.checkin_report_rows for insert to authenticated
  with check (has_perm('checkin','add') and exists (select 1 from public.checkin_reports r where r.id = report_id and r.created_by = auth.uid()));
create policy crr_upd on public.checkin_report_rows for update to authenticated using (has_perm('checkin','edit')) with check (has_perm('checkin','edit'));

create policy cm_read on public.concept_map for select to authenticated using (has_perm('checkin','view'));
create policy cm_write on public.concept_map for all to authenticated using (my_role() in ('admin','supervisor')) with check (my_role() in ('admin','supervisor'));
create policy ra_read on public.room_alias for select to authenticated using (has_perm('checkin','view'));
create policy ra_write on public.room_alias for all to authenticated using (my_role() in ('admin','supervisor')) with check (my_role() in ('admin','supervisor'));
create policy cs_read on public.checkin_settings for select to authenticated using (has_perm('checkin','view'));
create policy cs_write on public.checkin_settings for all to authenticated using (my_role() in ('admin','supervisor')) with check (my_role() in ('admin','supervisor'));

create policy kbs_read on public.kb_sessions for select to authenticated using (has_perm('checkin','view'));
create policy kbs_add on public.kb_sessions for insert to authenticated with check (has_perm('checkin','add') and created_by = auth.uid());
create policy kbs_upd on public.kb_sessions for update to authenticated using (has_perm('checkin','edit')) with check (has_perm('checkin','edit'));
create policy kbs_del on public.kb_sessions for delete to authenticated using (has_perm('checkin','delete'));
create policy kbe_read on public.kb_entries for select to authenticated using (has_perm('checkin','view'));
create policy kbe_add on public.kb_entries for insert to authenticated
  with check (has_perm('checkin','add') and created_by = auth.uid() and exists (select 1 from public.kb_sessions s where s.id = session_id and s.status = 'acik'));
create policy kbe_upd on public.kb_entries for update to authenticated using (tur = 'istisna' and has_perm('checkin','edit')) with check (tur = 'istisna' and has_perm('checkin','edit'));

-- Bu proje otomatik yetki vermez: grantler açıkça yazılır (yalnızca takip / kapatma alanları güncellenebilir)
revoke all on public.checkin_reports, public.checkin_report_rows, public.concept_map, public.room_alias, public.checkin_settings, public.kb_sessions, public.kb_entries from anon, authenticated;
grant select, insert, delete on public.checkin_reports to authenticated;
grant select, insert on public.checkin_report_rows to authenticated;
grant update (takip_durumu, note) on public.checkin_report_rows to authenticated;
grant select, insert, update, delete on public.concept_map, public.room_alias, public.checkin_settings to authenticated;
grant select, insert, delete on public.kb_sessions to authenticated;
grant update (status, closed_at, closed_by) on public.kb_sessions to authenticated;
grant select, insert on public.kb_entries to authenticated;
grant update (durum, closed_by, closed_at, kapatma_notu) on public.kb_entries to authenticated;
grant all on public.checkin_reports, public.checkin_report_rows, public.concept_map, public.room_alias, public.checkin_settings, public.kb_sessions, public.kb_entries to service_role;

-- Saklama süresi (checkin_settings.retention_days, varsayılan 30 gün) dolan kayıtlar silinir; günlük cron çağırır
create function public.purge_checkin_reports() returns int language plpgsql security definer set search_path = public as $$
declare days int; n int; m int;
begin
  select coalesce((select (value #>> '{}')::int from checkin_settings where key = 'retention_days'), 30) into days;
  delete from checkin_reports where created_at < now() - make_interval(days => greatest(days, 1));
  get diagnostics n = row_count;
  delete from kb_sessions where created_at < now() - make_interval(days => greatest(days, 1));
  get diagnostics m = row_count;
  return n + m;
end $$;
revoke execute on function public.purge_checkin_reports() from public, anon, authenticated;
grant execute on function public.purge_checkin_reports() to service_role;

commit;
