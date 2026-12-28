-- v85: personel "ayrıldı" <-> kullanıcı "pasif" birlikte yürür
select tests.reset();
create table auth.users (id uuid primary key, banned_until timestamptz);
create table staff (id int primary key, active boolean not null default true, profile_id uuid unique references profiles(id));
grant select, update on staff to authenticated;
insert into auth.users (id) select id from profiles;
insert into staff values (1, true, tests.uid('staff')), (2, true, tests.uid('supervisor')), (3, true, tests.uid('admin')), (4, true, null);

-- Migration öncesi uyumsuz kayıtlar: bir kereye mahsus kapalıya eşitlenir
insert into profiles (id, full_name, active) values
  ('30000000-0000-0000-0000-000000000001', 'Kartı ayrılmış', true), ('30000000-0000-0000-0000-000000000002', 'Kullanıcısı pasif', false);
insert into profiles (id, full_name, role, active) values ('30000000-0000-0000-0000-000000000003', 'Yönetici, kartı ayrılmış', 'admin', true);
insert into auth.users (id) values ('30000000-0000-0000-0000-000000000001'), ('30000000-0000-0000-0000-000000000002'), ('30000000-0000-0000-0000-000000000003');
insert into staff values (11, false, '30000000-0000-0000-0000-000000000001'), (12, true, '30000000-0000-0000-0000-000000000002'), (13, false, '30000000-0000-0000-0000-000000000003');

\! sed '/^begin;[[:space:]]*$/d; /^commit;[[:space:]]*$/d' supabase/migration_v85.sql > /tmp/ayrildi.sql
\i /tmp/ayrildi.sql

create function tests.durum(p_staff int) returns text language sql security definer as $$
  select (case when s.active then 'kart-aktif' else 'kart-ayrıldı' end) || ' ' || case when p.id is null then 'hesapsız' when p.active then 'hesap-aktif' else 'hesap-pasif' end
    || case when u.banned_until > now() then ' engelli' else '' end
  from public.staff s left join public.profiles p on p.id = s.profile_id left join auth.users u on u.id = p.id where s.id = p_staff $$;

select tests.check('geçiş: ayrılmış kartın hesabı kapanır', tests.durum(11), 'kart-ayrıldı hesap-pasif engelli');
select tests.check('geçiş: pasif hesabın kartı ayrıldı olur', tests.durum(12), 'kart-ayrıldı hesap-pasif');
select tests.check('geçiş: yönetici hesabına dokunulmaz', tests.durum(13), 'kart-ayrıldı hesap-aktif');

select tests.as_user(tests.uid('supervisor'));
update staff set active = false where id = 1;
select tests.check('süpervizör ayrıldı yapınca giriş kapanır', tests.durum(1), 'kart-ayrıldı hesap-pasif engelli');
update staff set active = true where id = 1;
select tests.check('karttan aktif edince giriş açılır', tests.durum(1), 'kart-aktif hesap-aktif');
select tests.fails('süpervizör yönetici hesabını kapatamaz', $$update staff set active = false where id = 3$$, 'P0001');
select tests.fails('kendi hesabını kapatamaz', $$update staff set active = false where id = 2$$, 'P0001');
update staff set active = false where id = 4;
select tests.check('hesapsız personel', tests.durum(4), 'kart-ayrıldı hesapsız');
select tests.denied('eşitleme işlevi doğrudan çağrılamaz', $$select hesap_ac_kapat(tests.uid('admin'), false)$$);
select tests.reset();

-- Kullanıcı ekranı (sunucu, service_role) yalnız profiles yazar
update profiles set active = false where id = tests.uid('staff');
select tests.check('kullanıcı pasif olunca kart ayrıldı', tests.durum(1), 'kart-ayrıldı hesap-pasif');
update profiles set active = true where id = tests.uid('staff');
select tests.check('kullanıcı aktif olunca kart aktif', tests.durum(1), 'kart-aktif hesap-aktif');

-- Excel yüklemesi (security definer işlev): kapatır, ama girişi kendiliğinden açmaz
create function tests.excel(p_id int, p_active boolean) returns void language sql security definer as $$ update public.staff set active = p_active where id = p_id $$;
grant execute on function tests.excel(int, boolean) to authenticated;
select tests.as_user(tests.uid('supervisor'));
select tests.excel(1, false);
select tests.check('Excel ayrıldı yapınca giriş kapanır', tests.durum(1), 'kart-ayrıldı hesap-pasif engelli');
select tests.excel(1, true);
select tests.check('Excel kartı açar, girişi açmaz', tests.durum(1), 'kart-aktif hesap-pasif engelli');
-- Ayrılmış karta sonradan hesap bağlanırsa hesap kapanır
select tests.reset();
update staff set profile_id = null where id = 1;
update profiles set active = true where id = tests.uid('staff');
select tests.as_user(tests.uid('admin'));
update staff set profile_id = tests.uid('staff') where id = 4;
select tests.check('ayrılmış karta bağlanan hesap kapanır', tests.durum(4), 'kart-ayrıldı hesap-pasif engelli');
select tests.reset();
