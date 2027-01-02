-- Eğitim Aşama 4 (v88), G2: egitim_tekrar_durumlari — son tamamlanma, vade, durum (güncel / yaklaşıyor / doldu / okunmalı), uygunluk, işaretler.
-- Hepsi postgres olarak çalışır; "bugün" p_bugun ile sabitlenir (2027-06-15) ki sınır günleri her gün aynı sonucu versin.
\i test/sql/egitim_kurulum.inc.sql

-- ===== Kurulum =====
create function pg_temp.kisi(n int) returns uuid language sql immutable as $$
  select ('bbbbbbbb-0000-4000-8000-0000000000' || lpad(n::text, 2, '0'))::uuid $$;
insert into profiles (id, full_name, role, user_group, active)
  select pg_temp.kisi(n), 'Tekrar Kişi ' || n, 'receptionist', 'receptionist', true from generate_series(1, 20) n;
update profiles set active = false where id = pg_temp.kisi(13);                                  -- pasif
update profiles set role = 'supervisor', user_group = 'shift_leader' where id = pg_temp.kisi(14);  -- grubu değişmiş
update profiles set user_group = 'bellboy' where id = pg_temp.kisi(17);                          -- arşivli programın grubu

-- Bölüm A (id ...11): 12 ay, Bölüm B (...12): 1 ay, Bölüm C (...13): yayında değil (kurulumda). D (...14): arşivli. E (...15): arşivli programda.
update egitim_sections set repeat_months = 12 where id = 'e2000000-0000-4000-8000-000000000011';
update egitim_sections set repeat_months = 1 where id = 'e2000000-0000-4000-8000-000000000012';
insert into egitim_sections (id, program_id, title, sort_order, target_days, test_size, published_at, archived_at, repeat_months) values
  ('e2000000-0000-4000-8000-000000000014', 'e2000000-0000-4000-8000-000000000001', 'Arşivli bölüm', 0, 3, 10, now(), now(), 12);
insert into egitim_programs (id, user_group, name, archived_at) values ('e2000000-0000-4000-8000-000000000002', 'bellboy', 'ÖRNEK arşivli program', now());
insert into egitim_sections (id, program_id, title, sort_order, target_days, test_size, published_at, repeat_months) values
  ('e2000000-0000-4000-8000-000000000015', 'e2000000-0000-4000-8000-000000000002', 'Arşivli programın bölümü', 1, 3, 10, now(), 12);

-- Bölümü mentor onayıyla bitirmiş kapalı program ataması (p_neden: 'tamamlandi' | 'iptal')
create function pg_temp.bitir(p_kisi int, p_bolum text, p_zaman timestamptz, p_neden text default 'tamamlandi') returns void language plpgsql as $$
declare a uuid := gen_random_uuid();
begin
  insert into egitim_assignments (id, profile_id, program_id, start_date, closed_at, closed_reason)
    values (a, pg_temp.kisi(p_kisi), 'e2000000-0000-4000-8000-000000000001', (p_zaman at time zone 'Europe/Nicosia')::date - 10, p_zaman + interval '1 day', p_neden);
  insert into egitim_section_progress (assignment_id, section_id, opened_at, due_on, test_passed_at, mentor_ok_at, mentor_ok_by)
    values (a, ('e2000000-0000-4000-8000-0000000000' || p_bolum)::uuid, p_zaman - interval '10 days', ((p_zaman - interval '5 days') at time zone 'Europe/Nicosia')::date,
            p_zaman - interval '1 hour', p_zaman, tests.uid('supervisor'));
end $$;
-- Tekrar ataması: p_gecti boşsa AÇIK, doluysa o zamanda testi geçilip kapanmış
create function pg_temp.tekrar(p_kisi int, p_bolum text, p_gecti timestamptz) returns uuid language plpgsql as $$
declare a uuid := gen_random_uuid(); b uuid := ('e2000000-0000-4000-8000-0000000000' || p_bolum)::uuid;
begin
  insert into egitim_assignments (id, profile_id, program_id, start_date, kind, section_id, reason, closed_at, closed_reason)
    values (a, pg_temp.kisi(p_kisi), 'e2000000-0000-4000-8000-000000000001', coalesce((p_gecti at time zone 'Europe/Nicosia')::date, '2027-06-10'),
            'tekrar', b, 'periyot', p_gecti, case when p_gecti is not null then 'tamamlandi' end);
  insert into egitim_section_progress (assignment_id, section_id, opened_at, due_on, test_passed_at)
    values (a, b, coalesce(p_gecti - interval '3 days', timestamptz '2027-06-10 10:00+03'), date '2027-06-17', p_gecti);
  return a;
end $$;
-- Bir kişinin bir bölümdeki satırı: 'son vade durum' ya da 'satır yok' (bugün 2027-06-15)
create function pg_temp.d(p_kisi int, p_bolum text) returns text language sql as $$
  select coalesce((select son_tamamlanma || ' ' || coalesce(vade::text, '-') || ' ' || durum
    from egitim_tekrar_durumlari(pg_temp.kisi(p_kisi), ('e2000000-0000-4000-8000-0000000000' || p_bolum)::uuid, false, null, date '2027-06-15')), 'satır yok') $$;

-- Sınır günleri (A, 12 ay; vade - bugün: 31, 30, 0, -1)
select pg_temp.bitir(1, '11', '2026-07-16 12:00+03');
select pg_temp.bitir(2, '11', '2026-07-15 12:00+03');
select pg_temp.bitir(3, '11', '2026-06-15 12:00+03');
select pg_temp.bitir(4, '11', '2026-06-14 12:00+03');
-- Ay sonu ve gün sınırı (B, 1 ay)
select pg_temp.bitir(5, '12', '2027-01-31 12:00+02');
select pg_temp.bitir(6, '12', '2027-01-31 23:30+00');   -- Nicosia'da 1 Şubat 01:30
-- Sayılmayanlar ve çoklu tamamlanma
select pg_temp.bitir(8, '11', '2026-07-16 12:00+03', 'iptal');
select pg_temp.bitir(9, '11', '2025-01-10 12:00+02');
select pg_temp.bitir(9, '11', '2026-07-15 12:00+03');
select pg_temp.bitir(10, '11', '2025-01-10 12:00+02');
select pg_temp.tekrar(10, '11', '2027-06-01 10:00+03');
-- Açık program atamasında onaylanmış bölüm de sayılır
insert into egitim_assignments (id, profile_id, program_id, start_date)
  values ('e9200000-0000-4000-8000-000000000011', pg_temp.kisi(11), 'e2000000-0000-4000-8000-000000000001', date '2026-07-01');
insert into egitim_section_progress (assignment_id, section_id, opened_at, due_on, test_passed_at, mentor_ok_at, mentor_ok_by)
  values ('e9200000-0000-4000-8000-000000000011', 'e2000000-0000-4000-8000-000000000011', timestamptz '2026-07-02 10:00+03', date '2026-07-07',
          timestamptz '2026-07-14 10:00+03', timestamptz '2026-07-15 10:00+03', tests.uid('supervisor'));
-- Uygun olmayanlar
select pg_temp.bitir(13, '11', '2026-06-14 12:00+03');   -- pasif
select pg_temp.bitir(14, '11', '2026-06-14 12:00+03');   -- grubu değişmiş
select pg_temp.bitir(15, '13', '2026-06-14 12:00+03');   -- yayında olmayan bölüm
select pg_temp.bitir(16, '14', '2026-06-14 12:00+03');   -- arşivli bölüm
insert into egitim_assignments (id, profile_id, program_id, start_date, closed_at, closed_reason)
  values ('e9200000-0000-4000-8000-000000000017', pg_temp.kisi(17), 'e2000000-0000-4000-8000-000000000002', date '2026-06-01', timestamptz '2026-06-15 10:00+03', 'tamamlandi');
insert into egitim_section_progress (assignment_id, section_id, opened_at, due_on, test_passed_at, mentor_ok_at, mentor_ok_by)
  values ('e9200000-0000-4000-8000-000000000017', 'e2000000-0000-4000-8000-000000000015', timestamptz '2026-06-02 10:00+03', date '2026-06-05',
          timestamptz '2026-06-14 10:00+03', timestamptz '2026-06-14 12:00+03', tests.uid('supervisor'));
-- Açık tekrarı olan: doldu olan kişi (18)
select pg_temp.bitir(18, '11', '2026-06-14 12:00+03');
select pg_temp.tekrar(18, '11', null) as k18_tekrar \gset

-- ===== Sınır günleri =====
select tests.check('vade - bugün = 31 gün: güncel', pg_temp.d(1, '11'), '2026-07-16 2027-07-16 guncel');
select tests.check('vade - bugün = 30 gün: yaklaşıyor', pg_temp.d(2, '11'), '2026-07-15 2027-07-15 yaklasiyor');
select tests.check('vade günü kendisi: yaklaşıyor', pg_temp.d(3, '11'), '2026-06-15 2027-06-15 yaklasiyor');
select tests.check('vadeden 1 gün sonra: doldu', pg_temp.d(4, '11'), '2026-06-14 2027-06-14 doldu');

-- ===== Ay sonu ve Nicosia günü =====
select tests.check('31 Ocak + 1 ay = 28 Şubat', pg_temp.d(5, '12'), '2027-01-31 2027-02-28 doldu');
select tests.check('UTC 23:30 = Nicosia ertesi gün (1 Şubat)', pg_temp.d(6, '12'), '2027-02-01 2027-03-01 doldu');

-- ===== Tamamlanma kaynakları =====
select tests.check('bölümü bitirmemiş kişi için satır yok', (select count(*) from egitim_tekrar_durumlari(pg_temp.kisi(7))), 0);
select tests.check('iptal edilmiş atamanın onayı sayılmaz', pg_temp.d(8, '11'), 'satır yok');
select tests.check('en yeni onay kazanır', pg_temp.d(9, '11'), '2026-07-15 2027-07-15 yaklasiyor');
select tests.check('kapanmış tekrar yeni tamamlanma olur (test geçme günü)', pg_temp.d(10, '11'), '2027-06-01 2028-06-01 guncel');
select tests.check('açık program atamasında onaylı bölüm de sayılır', pg_temp.d(11, '11'), '2026-07-15 2027-07-15 yaklasiyor');

-- ===== Uygunluk =====
select tests.check('pasif kişi için satır yok', pg_temp.d(13, '11'), 'satır yok');
select tests.check('grubu değişmiş, açık tekrarı olmayan kişi için satır yok', pg_temp.d(14, '11'), 'satır yok');
select tests.check('yayında olmayan bölüm için satır yok', pg_temp.d(15, '13'), 'satır yok');
select tests.check('arşivli bölüm için satır yok', pg_temp.d(16, '14'), 'satır yok');
select tests.check('arşivli programın bölümü için satır yok', pg_temp.d(17, '15'), 'satır yok');
select pg_temp.tekrar(14, '11', null);
select tests.check('grubu değişmiş ama açık tekrarı olan kişi için satır döner',
  (select count(*) from egitim_tekrar_durumlari(pg_temp.kisi(14), 'e2000000-0000-4000-8000-000000000011', false, null, date '2027-06-15') where assignment_id is not null), 1);

-- ===== Açık tekrar =====
select tests.check('açık tekrarı olan kişinin kimliği döner',
  (select assignment_id::text from egitim_tekrar_durumlari(pg_temp.kisi(18), 'e2000000-0000-4000-8000-000000000011', false, null, date '2027-06-15')), :'k18_tekrar');
select tests.check('açık tekrar durumu değiştirmez (doldu)', pg_temp.d(18, '11'), '2026-06-14 2027-06-14 doldu');
select tests.check('açık tekrarı olmayan kişide kimlik boş',
  (select assignment_id is null from egitim_tekrar_durumlari(pg_temp.kisi(1), 'e2000000-0000-4000-8000-000000000011', false, null, date '2027-06-15')), true);

-- ===== Filtreler =====
select tests.check('A bölümünde uygun satır sayısı',
  (select count(*) from egitim_tekrar_durumlari(null, 'e2000000-0000-4000-8000-000000000011', false, null, date '2027-06-15')), 9);
select tests.check('kişi süzgeci yalnızca o kişiyi getirir',
  (select count(distinct profile_id) from egitim_tekrar_durumlari(pg_temp.kisi(9), null, false, null, date '2027-06-15')), 1);

-- ===== Önizleme (p_ay_kullan) ve aralıksız bölüm =====
select tests.check('önizleme: 3 ay verilince kayıtlı 12 ay yerine 3 ay hesaplanır',
  (select vade || ' ' || durum from egitim_tekrar_durumlari(pg_temp.kisi(1), 'e2000000-0000-4000-8000-000000000011', true, 3, date '2027-06-15')), '2026-10-16 doldu');
select tests.check('önizleme: aralık boş verilince vade yok, güncel',
  (select coalesce(vade::text, '-') || ' ' || durum from egitim_tekrar_durumlari(pg_temp.kisi(1), 'e2000000-0000-4000-8000-000000000011', true, null, date '2027-06-15')), '- guncel');
update egitim_sections set repeat_months = null where id = 'e2000000-0000-4000-8000-000000000011';
select tests.check('aralığı olmayan bölüm: vade yok, güncel', pg_temp.d(1, '11'), '2026-07-16 - guncel');
update egitim_sections set repeat_months = 12 where id = 'e2000000-0000-4000-8000-000000000011';

-- ===== "Tekrar okunmalı" işaretleri (A) =====
insert into egitim_tekrar_isaretleri (id, section_id, marked_at, marked_by, note, due_on) values
  ('e9100000-0000-4000-8000-0000000000a1', 'e2000000-0000-4000-8000-000000000011', timestamptz '2027-06-01 09:00+03', tests.uid('admin'), 'ilk işaret', date '2027-06-20');
select tests.check('işaret tamamlanmadan sonra: okunmalı, vade en yakın tarih (işaret hedefi)', pg_temp.d(1, '11'), '2026-07-16 2027-06-20 okunmali');
select tests.check('işaret: aralık vadesi işaret hedefinden önceyse o kalır', pg_temp.d(4, '11'), '2026-06-14 2027-06-14 okunmali');
select tests.check('işaretten SONRA tamamlayan etkilenmez', pg_temp.d(10, '11'), '2027-06-01 2028-06-01 guncel');
select tests.check('işaretin kimliği döner',
  (select isaret_id::text from egitim_tekrar_durumlari(pg_temp.kisi(1), 'e2000000-0000-4000-8000-000000000011', false, null, date '2027-06-15')), 'e9100000-0000-4000-8000-0000000000a1');
insert into egitim_tekrar_isaretleri (id, section_id, marked_at, marked_by, note, due_on) values
  ('e9100000-0000-4000-8000-0000000000a2', 'e2000000-0000-4000-8000-000000000011', timestamptz '2027-06-05 09:00+03', tests.uid('admin'), 'ikinci işaret', date '2027-06-25');
select tests.check('iki işaret: en yenisi geçerli',
  (select isaret_id::text || ' ' || vade from egitim_tekrar_durumlari(pg_temp.kisi(1), 'e2000000-0000-4000-8000-000000000011', false, null, date '2027-06-15')), 'e9100000-0000-4000-8000-0000000000a2 2027-06-25');
update egitim_tekrar_isaretleri set cancelled_at = now(), cancelled_by = tests.uid('admin') where id = 'e9100000-0000-4000-8000-0000000000a2';
select tests.check('en yeni iptal edilirse bir öncekinin iptal edilmemişi geçerli olur',
  (select isaret_id::text || ' ' || vade from egitim_tekrar_durumlari(pg_temp.kisi(1), 'e2000000-0000-4000-8000-000000000011', false, null, date '2027-06-15')), 'e9100000-0000-4000-8000-0000000000a1 2027-06-20');
update egitim_tekrar_isaretleri set cancelled_at = now(), cancelled_by = tests.uid('admin') where id = 'e9100000-0000-4000-8000-0000000000a1';
select tests.check('tüm işaretler iptal: eski duruma döner', pg_temp.d(1, '11'), '2026-07-16 2027-07-16 guncel');
select tests.check('iptal edilmiş işaretin kimliği dönmez',
  (select isaret_id is null from egitim_tekrar_durumlari(pg_temp.kisi(1), 'e2000000-0000-4000-8000-000000000011', false, null, date '2027-06-15')), true);

-- ===== Yetki: yalnızca service_role =====
select tests.check('service_role çalıştırabilir', has_function_privilege('service_role', 'public.egitim_tekrar_durumlari(uuid, uuid, boolean, int, date)', 'execute'), true);
select tests.check('authenticated çalıştıramaz', has_function_privilege('authenticated', 'public.egitim_tekrar_durumlari(uuid, uuid, boolean, int, date)', 'execute'), false);
select tests.check('anon çalıştıramaz', has_function_privilege('anon', 'public.egitim_tekrar_durumlari(uuid, uuid, boolean, int, date)', 'execute'), false);
select tests.as_user(tests.uid('admin'));
select tests.denied('Yönetici bile tarayıcıdan çağıramaz', $q$select * from egitim_tekrar_durumlari()$q$);
select tests.reset(); select tests.as_anon();
select tests.denied('anon çağıramaz', $q$select * from egitim_tekrar_durumlari()$q$);
select tests.reset();
