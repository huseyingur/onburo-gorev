-- Eğitim Aşama 4 (v90), G6: egitim_tekrar_raporu — yönetici için bölüm bazlı "Düzenli eğitim" raporu.
-- Yalnızca Yönetici ve Manager sonuç alır; diğerleri '[]'. Sayılar tüm bitirenleri, kisiler yalnızca dikkat isteyenleri kapsar.
-- Ayrıca tüm egitim_tekrar* işlevlerinde current_date / now()::date kullanılmadığı (gün sınırı hep Europe/Nicosia) taranır.
\i test/sql/egitim_kurulum.inc.sql

-- ===== Yardımcılar =====
create function pg_temp.k(n int) returns uuid language sql immutable as $$
  select ('bbbbbbbb-0000-4000-8000-0000000000' || lpad(n::text, 2, '0'))::uuid $$;
create function pg_temp.bitir(p_kisi uuid, p_bolum text, p_zaman timestamptz) returns void language plpgsql as $$
declare a uuid := gen_random_uuid();
begin
  insert into egitim_assignments (id, profile_id, program_id, start_date, closed_at, closed_reason)
    values (a, p_kisi, 'e2000000-0000-4000-8000-000000000001', (p_zaman at time zone 'Europe/Nicosia')::date - 10, p_zaman + interval '1 hour', 'tamamlandi');
  insert into egitim_section_progress (assignment_id, section_id, opened_at, due_on, test_passed_at, mentor_ok_at, mentor_ok_by)
    values (a, ('e2000000-0000-4000-8000-0000000000' || p_bolum)::uuid, p_zaman - interval '10 days', ((p_zaman - interval '5 days') at time zone 'Europe/Nicosia')::date,
            p_zaman - interval '1 hour', p_zaman, tests.uid('supervisor'));
end $$;
create function pg_temp.oglen(p_gun date) returns timestamptz language sql immutable as $$
  select (p_gun::timestamp + interval '12 hours') at time zone 'Europe/Nicosia' $$;
-- Rapordaki bölümün öğesi (section_id ile) ya da null
create function pg_temp.bolum(p_rapor jsonb, p_section text) returns jsonb language sql immutable as $$
  select e from jsonb_array_elements(p_rapor) e where e ->> 'section_id' = p_section $$;
grant execute on function pg_temp.bolum(jsonb, text) to public;
-- Bölümdeki kişinin satırı (profile_id ile) ya da null
create function pg_temp.kisi(p_bolum jsonb, p_profile uuid) returns jsonb language sql immutable as $$
  select e from jsonb_array_elements(p_bolum -> 'kisiler') e where e ->> 'profile_id' = p_profile::text $$;
grant execute on function pg_temp.kisi(jsonb, uuid) to public;

-- ===== Kurulum (postgres) =====
-- A (...11): 12 ay. B (...12): aralık yok. C (...13): yayında değil, 12 ay. D (...14): arşivli, 12 ay.
update egitim_sections set repeat_months = 12 where id in ('e2000000-0000-4000-8000-000000000011', 'e2000000-0000-4000-8000-000000000013');
insert into egitim_sections (id, program_id, title, sort_order, target_days, test_size, published_at, archived_at, repeat_months) values
  ('e2000000-0000-4000-8000-000000000014', 'e2000000-0000-4000-8000-000000000001', 'Arşivli bölüm', 4, 3, 10, now(), now(), 12);
insert into profiles (id, full_name, role, user_group, active)
  select pg_temp.k(n), 'Rapor Kişi ' || n, 'receptionist', 'receptionist', true from generate_series(1, 9) n;
update profiles set active = false where id = pg_temp.k(5);
-- A: p1 güncel, p2 yaklaşan (vade ~ +10 gün), p3 dolan, p4 dolan + açık tekrar (devam), p5 pasif (sayılmaz)
select pg_temp.bitir(pg_temp.k(1), '11', now() - interval '30 days');
select pg_temp.bitir(pg_temp.k(2), '11', pg_temp.oglen((tests.bugun() + 10 - interval '12 months')::date));
select pg_temp.bitir(pg_temp.k(3), '11', pg_temp.oglen((tests.bugun() - interval '13 months')::date));
select pg_temp.bitir(pg_temp.k(4), '11', pg_temp.oglen((tests.bugun() - interval '13 months')::date));
select pg_temp.bitir(pg_temp.k(5), '11', pg_temp.oglen((tests.bugun() - interval '13 months')::date));
insert into egitim_assignments (id, profile_id, program_id, start_date, kind, section_id, reason) values
  ('e9600000-0000-4000-8000-000000000004', pg_temp.k(4), 'e2000000-0000-4000-8000-000000000001', tests.bugun(), 'tekrar', 'e2000000-0000-4000-8000-000000000011', 'periyot');
insert into egitim_section_progress (assignment_id, section_id, opened_at, due_on) values
  ('e9600000-0000-4000-8000-000000000004', 'e2000000-0000-4000-8000-000000000011', now(), tests.bugun() + 5);
-- C ve D: bitirenleri var ama bölüm yayında değil / arşivli
select pg_temp.bitir(pg_temp.k(8), '13', pg_temp.oglen((tests.bugun() - interval '13 months')::date));
select pg_temp.bitir(pg_temp.k(9), '14', pg_temp.oglen((tests.bugun() - interval '13 months')::date));

-- ===== Yetki =====
select tests.as_user(tests.uid('admin'));
select tests.check('Yönetici rapor alır', (jsonb_array_length(egitim_tekrar_raporu()) > 0)::text, 'true');
select tests.as_user(tests.uid('manager'));
select tests.check('Manager rapor alır', (jsonb_array_length(egitim_tekrar_raporu()) > 0)::text, 'true');
select tests.as_user(tests.uid('staff'));
select tests.check('resepsiyonist boş liste alır', egitim_tekrar_raporu()::text, '[]');
select tests.as_user(tests.uid('supervisor'));
select tests.check('süpervizör boş liste alır', egitim_tekrar_raporu()::text, '[]');
select tests.as_user(tests.uid2('sleader'));
select tests.check('Shift Leader boş liste alır', egitim_tekrar_raporu()::text, '[]');
select tests.as_user(tests.uid('inactive'));
select tests.check('pasif yönetici boş liste alır', egitim_tekrar_raporu()::text, '[]');
select tests.as_anon();
select tests.denied('anon egitim_tekrar_raporu çağıramaz', $$select egitim_tekrar_raporu()$$);

-- ===== Bölüm listesi =====
select tests.as_user(tests.uid('admin'));
select egitim_tekrar_raporu() as r1 \gset
select tests.check('yalnızca aralığı olan, yayında ve arşivsiz bölüm listelenir (A)', jsonb_array_length(:'r1'::jsonb)::bigint, 1);
select tests.check('A listede', (pg_temp.bolum(:'r1'::jsonb, 'e2000000-0000-4000-8000-000000000011') is not null)::text, 'true');
select tests.check('aralığı ve işareti olmayan bölüm (B) listede yok', (pg_temp.bolum(:'r1'::jsonb, 'e2000000-0000-4000-8000-000000000012') is null)::text, 'true');
select tests.check('yayında olmayan bölüm (C) listede yok', (pg_temp.bolum(:'r1'::jsonb, 'e2000000-0000-4000-8000-000000000013') is null)::text, 'true');
select tests.check('arşivli bölüm (D) listede yok', (pg_temp.bolum(:'r1'::jsonb, 'e2000000-0000-4000-8000-000000000014') is null)::text, 'true');
select pg_temp.bolum(:'r1'::jsonb, 'e2000000-0000-4000-8000-000000000011') as a1 \gset
select tests.check('A: bölüm bilgileri', (:'a1'::jsonb ->> 'bolum_adi') || ' ' || (:'a1'::jsonb ->> 'aralik_ay') || ' ' || (:'a1'::jsonb ->> 'program_grubu') || ' ' || ((:'a1'::jsonb ->> 'program_id') = 'e2000000-0000-4000-8000-000000000001')::text,
  'Bölüm A 12 receptionist true');
select tests.check('A: sayılar (bitiren 4: güncel 1, yaklaşan 1, dolan 2, okunmalı 0, devam 1; pasif sayılmaz)',
  ((:'a1'::jsonb -> 'sayilar') = '{"bitiren": 4, "guncel": 1, "yaklasan": 1, "dolan": 2, "okunmali": 0, "devam": 1}'::jsonb)::text, 'true');
select tests.check('A: güncel kişi (p1) kişiler dışında', (pg_temp.kisi(:'a1'::jsonb, pg_temp.k(1)) is null)::text, 'true');
select tests.check('A: pasif kişi (p5) ne sayıda ne kişilerde', (pg_temp.kisi(:'a1'::jsonb, pg_temp.k(5)) is null)::text, 'true');
select tests.check('A: kişiler yalnızca dikkat isteyenler (3)', jsonb_array_length(:'a1'::jsonb -> 'kisiler')::bigint, 3);
select tests.check('A: sıra: dolanlar (ad sırasıyla) önce, yaklaşan sonra',
  (select string_agg(e ->> 'ad', ', ' order by ord) from jsonb_array_elements(:'a1'::jsonb -> 'kisiler') with ordinality t(e, ord)), 'Rapor Kişi 3, Rapor Kişi 4, Rapor Kişi 2');
select tests.check('A: yaklaşan kişi alanları (durum, vade, kalan, son tamamlanma, devam)',
  (pg_temp.kisi(:'a1'::jsonb, pg_temp.k(2)) ->> 'durum') || ' ' || (pg_temp.kisi(:'a1'::jsonb, pg_temp.k(2)) ->> 'vade') || ' ' || (pg_temp.kisi(:'a1'::jsonb, pg_temp.k(2)) ->> 'kalan') || ' '
    || (pg_temp.kisi(:'a1'::jsonb, pg_temp.k(2)) ->> 'son_tamamlanma') || ' ' || (pg_temp.kisi(:'a1'::jsonb, pg_temp.k(2)) ->> 'devam'),
  'yaklasiyor ' || (((tests.bugun() + 10 - interval '12 months')::date + interval '12 months')::date)::text || ' '
    || ((((tests.bugun() + 10 - interval '12 months')::date + interval '12 months')::date) - tests.bugun())::text || ' '
    || ((tests.bugun() + 10 - interval '12 months')::date)::text || ' false');
select tests.check('A: dolan kişide kalan eksi', ((pg_temp.kisi(:'a1'::jsonb, pg_temp.k(3)) ->> 'kalan')::int < 0)::text, 'true');
select tests.check('A: devam eden kişi (p4) dolan ve devam true', (pg_temp.kisi(:'a1'::jsonb, pg_temp.k(4)) ->> 'durum') || ' ' || (pg_temp.kisi(:'a1'::jsonb, pg_temp.k(4)) ->> 'devam'), 'doldu true');
select tests.check('A: işaret notu yalnızca okunmalıda (şimdi hepsi boş)', (select count(*) from jsonb_array_elements(:'a1'::jsonb -> 'kisiler') e where e ->> 'isaret_notu' is not null), 0);
select tests.check('A: işaret geçmişi raporda yok', (:'a1'::jsonb ? 'isaretler')::text, 'false');

-- ===== İşaretli bölüm (B): aralık yok ama işaret var => listelenir =====
select tests.reset();
select pg_temp.bitir(pg_temp.k(6), '12', now() - interval '10 days');   -- işaretten ÖNCE bitirdi => okunmalı
select pg_temp.bitir(pg_temp.k(7), '12', now() - interval '2 days');    -- işaretten SONRA bitirdi => güncel
insert into egitim_tekrar_isaretleri (id, section_id, marked_at, marked_by, note, due_on) values
  ('e9600000-0000-4000-8000-0000000000b1', 'e2000000-0000-4000-8000-000000000012', now() - interval '5 days', tests.uid('admin'), 'Check-in adımı değişti', tests.bugun() + 2);
select tests.as_user(tests.uid('admin'));
select egitim_tekrar_raporu() as r2 \gset
select pg_temp.bolum(:'r2'::jsonb, 'e2000000-0000-4000-8000-000000000012') as b2 \gset
select tests.check('B: işaretle birlikte listelenir; aralık boş', (:'b2'::jsonb ->> 'bolum_adi') || ' ' || coalesce(:'b2'::jsonb ->> 'aralik_ay', 'yok'), 'Bölüm B yok');
select tests.check('B: sayılar (bitiren 2: güncel 1, okunmalı 1)', ((:'b2'::jsonb -> 'sayilar') = '{"bitiren": 2, "guncel": 1, "yaklasan": 0, "dolan": 0, "okunmali": 1, "devam": 0}'::jsonb)::text,
  'true');
select tests.check('B: kişiler yalnızca okunmalı kişi (p6)', jsonb_array_length(:'b2'::jsonb -> 'kisiler')::bigint || ' ' || ((:'b2'::jsonb -> 'kisiler' -> 0) ->> 'profile_id'), '1 ' || pg_temp.k(6)::text);
select tests.check('B: okunmalı kişinin notu, vadesi (işaret hedefi) ve kalanı',
  ((:'b2'::jsonb -> 'kisiler' -> 0) ->> 'isaret_notu') || ' ' || ((:'b2'::jsonb -> 'kisiler' -> 0) ->> 'durum') || ' ' || ((:'b2'::jsonb -> 'kisiler' -> 0) ->> 'vade') || ' ' || ((:'b2'::jsonb -> 'kisiler' -> 0) ->> 'kalan'),
  'Check-in adımı değişti okunmali ' || (tests.bugun() + 2)::text || ' 2');
select tests.check('B: iki bölüm artık listede, sıra A sonra B', (select string_agg(e ->> 'bolum_adi', ', ' order by ord) from jsonb_array_elements(:'r2'::jsonb) with ordinality t(e, ord)), 'Bölüm A, Bölüm B');
select tests.reset();
update egitim_tekrar_isaretleri set cancelled_at = now(), cancelled_by = tests.uid('admin') where id = 'e9600000-0000-4000-8000-0000000000b1';
select tests.as_user(tests.uid('admin'));
select tests.check('B: işaret geri alınınca (aralık da yok) bölüm listeden çıkar', jsonb_array_length(egitim_tekrar_raporu())::bigint, 1);
select tests.reset();

-- ===== Gün sınırı: egitim_tekrar* işlevlerinde current_date / now()::date yok =====
select tests.check('taranan egitim_tekrar* işlev sayısı 8 (boş tarama olmasın)',
  (select count(*) from pg_proc where pronamespace = 'public'::regnamespace and proname like 'egitim\_tekrar%'), 8);
select tests.check('egitim_tekrar* işlevlerinde current_date / now()::date geçmez',
  (select count(*) from pg_proc where pronamespace = 'public'::regnamespace and proname like 'egitim\_tekrar%'
     and pg_get_functiondef(oid) ~* '(current_date|now\(\)\s*::\s*date|current_timestamp\s*::\s*date)'), 0);
