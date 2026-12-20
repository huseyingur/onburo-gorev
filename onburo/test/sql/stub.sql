-- Yerel test düzeneği: Supabase'in `auth` ve `storage` şemalarının, rollerinin ve denetim tetikleyicisinin
-- yalnızca testlerin ihtiyaç duyduğu kadarını taklit eder. Canlı veritabanında ÇALIŞTIRILMAZ.
-- Sıra: stub.sql → supabase/migration_v66.sql → blok örnekleri → test/sql/*.test.sql (bkz. run.sh)

-- Roller (Supabase'deki gibi)
create role anon nologin;
create role authenticated nologin;
create role service_role nologin bypassrls;

create schema auth;
create schema storage;
create schema tests;
grant usage on schema public, auth, storage, tests to anon, authenticated, service_role;

-- Supabase'in varsayılan davranışını EN KÖTÜ durumda taklit eder: yeni tablo ve fonksiyonlar tüm rollere açık gelir.
-- Migration her yeni tabloda `revoke all` ile bunu kapatmak zorundadır; "yetki yok" testleri bu yüzden bir şey kanıtlar.
alter default privileges in schema public grant all on tables to anon, authenticated, service_role;
alter default privileges in schema public grant all on sequences to anon, authenticated, service_role;
alter default privileges in schema public grant all on functions to anon, authenticated, service_role;

-- auth.uid(): `request.jwt.claim.sub` ayarından okunur (tests.as_user ayarlar)
create function auth.uid() returns uuid language sql stable as $$
  select nullif(current_setting('request.jwt.claim.sub', true), '')::uuid $$;

-- Yalnızca testlerin kullandığı sütunlarla profiles (canlıda daha çok sütun var)
create table public.profiles (
  id uuid primary key,
  full_name text not null default '',
  role text not null default 'receptionist' check (role in ('admin','supervisor','receptionist')),
  user_group text not null default 'receptionist',
  active boolean not null default true
);

-- schema.sql ile aynı tanım
create function my_role() returns text language sql stable security definer set search_path = public as $$
  select role from profiles where id = auth.uid() and active $$;
revoke execute on function my_role() from public, anon;
grant execute on function my_role() to authenticated;

-- schema.sql ile aynı denetim tablosu
create table audit_log (
  id bigint generated always as identity primary key,
  at timestamptz not null default now(),
  actor uuid,
  actor_name text,
  action text not null check (action in ('INSERT','UPDATE','DELETE')),
  table_name text not null,
  row_id uuid,
  label text,
  details jsonb      -- UPDATE: {alan: [eski, yeni]}; INSERT/DELETE: satırın özeti
);
create index on audit_log (at desc);
create index on audit_log (table_name, at desc);
revoke all on audit_log from anon, authenticated;
grant select on audit_log to authenticated;
grant all on audit_log to service_role;
alter table audit_log enable row level security;
-- schema.sql'deki SON tanım (v19): süpervizör de denetim kaydını okur
create policy audit_read on audit_log for select to authenticated using (my_role() in ('admin','supervisor'));

-- (audit_row() kopyası yok: Bilgi Merkezi audit_row() kullanmaz; wiki_pages_audit() içerik yazmaz)

-- storage: yalnızca bucket ve nesne tabloları (canlıda RLS açık, roller tam yetkili)
create table storage.buckets (
  id text primary key,
  name text not null,
  public boolean not null default false,
  file_size_limit bigint,
  allowed_mime_types text[]
);
create table storage.objects (
  id uuid primary key default gen_random_uuid(),
  bucket_id text references storage.buckets(id),
  name text,
  owner uuid,
  created_at timestamptz not null default now()
);
alter table storage.objects enable row level security;
grant all on storage.buckets, storage.objects to anon, authenticated, service_role;

-- Tohum kullanıcılar
insert into public.profiles (id, full_name, role, user_group, active) values
  ('aaaaaaaa-0000-0000-0000-000000000001', 'Yönetici Deneme',      'admin',        'admin',        true),
  ('aaaaaaaa-0000-0000-0000-000000000002', 'Manager Deneme',       'admin',        'manager',      true),
  ('aaaaaaaa-0000-0000-0000-000000000003', 'Süpervizör Deneme',    'supervisor',   'supervisor',   true),
  ('aaaaaaaa-0000-0000-0000-000000000004', 'Resepsiyonist Deneme', 'receptionist', 'receptionist', true),
  ('aaaaaaaa-0000-0000-0000-000000000005', 'Pasif Yönetici',       'admin',        'admin',        false);

-- Test yardımcıları. Hepsi çağıran rolle çalışır (security definer değil); bu yüzden RLS ve yetkiler gerçekten uygulanır.
create function tests.uid(who text) returns uuid language sql immutable as $$
  select case who
    when 'admin' then 'aaaaaaaa-0000-0000-0000-000000000001'::uuid
    when 'manager' then 'aaaaaaaa-0000-0000-0000-000000000002'::uuid
    when 'supervisor' then 'aaaaaaaa-0000-0000-0000-000000000003'::uuid
    when 'staff' then 'aaaaaaaa-0000-0000-0000-000000000004'::uuid
    when 'inactive' then 'aaaaaaaa-0000-0000-0000-000000000005'::uuid
  end $$;

create function tests.as_user(uid uuid) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claim.sub', uid::text, false);
  execute 'set role authenticated';
end $$;

create function tests.as_anon() returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claim.sub', '', false);
  execute 'set role anon';
end $$;

create function tests.reset() returns void language plpgsql as $$
begin
  execute 'reset role';
  perform set_config('request.jwt.claim.sub', '', false);
end $$;

create function tests.check(name text, actual text, expected text) returns text language plpgsql as $$
begin
  if actual is distinct from expected then
    raise exception 'FAIL - %: beklenen [%], gelen [%]', name, expected, actual;
  end if;
  return 'ok - ' || name;
end $$;
create function tests.check(name text, actual bigint, expected bigint) returns text language sql as $$
  select tests.check(name, actual::text, expected::text) $$;
create function tests.check(name text, actual boolean, expected boolean) returns text language sql as $$
  select tests.check(name, actual::text, expected::text) $$;

-- SQL'in beklenen hata koduyla (SQLSTATE) düştüğünü doğrular
create function tests.fails(name text, sql text, expected_state text) returns text language plpgsql as $$
declare st text;
begin
  begin
    execute sql;
  exception when others then
    get stacked diagnostics st = returned_sqlstate;
    if st = expected_state then return 'ok - ' || name; end if;
    raise exception 'FAIL - %: beklenen hata kodu %, gelen % (%)', name, expected_state, st, sqlerrm;
  end;
  raise exception 'FAIL - %: hata bekleniyordu ama SQL başarılı oldu', name;
end $$;

-- Yetki veya RLS reddi (42501)
create function tests.denied(name text, sql text) returns text language sql as $$
  select tests.fails(name, sql, '42501') $$;

-- SQL'i çalıştırır, etkilenen veya dönen satır sayısını verir (RLS'nin sessizce 0 satır etkilemesini yakalamak için)
create function tests.affected(sql text) returns bigint language plpgsql as $$
declare n bigint;
begin
  execute sql;
  get diagnostics n = row_count;
  return n;
end $$;
