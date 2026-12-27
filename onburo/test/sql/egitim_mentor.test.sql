-- Eğitim Aşama 2: mentor onayı (egitim_mentor_tamam), mentor listesi (egitim_mentor_listesi), yayın sonrası kuralları (egitim_yayin_sonrasi)
\i test/sql/egitim_kurulum.inc.sql

-- M1 staff  : A'da, test geçildi (%90), mentor supervisor, yedek sleader
-- M2 staff2 : A'da, A1 tamam, test geçilmedi, mentor supervisor, süresi dün doldu
-- M3 staff3 : A'da, test geçildi, MENTORSUZ
-- M4 istaff : PASİF kişi, A'da, test geçildi, mentor supervisor
insert into egitim_assignments (id, profile_id, program_id, mentor_id, backup_mentor_id, start_date) values
  ('e7000000-0000-4000-8000-000000000001', tests.uid('staff'),   'e2000000-0000-4000-8000-000000000001', tests.uid('supervisor'), tests.uid2('sleader'), tests.bugun() - 3),
  ('e7000000-0000-4000-8000-000000000002', tests.uid2('staff2'), 'e2000000-0000-4000-8000-000000000001', tests.uid('supervisor'), null, tests.bugun() - 3),
  ('e7000000-0000-4000-8000-000000000003', tests.uid2('staff3'), 'e2000000-0000-4000-8000-000000000001', null, null, tests.bugun() - 3),
  ('e7000000-0000-4000-8000-000000000004', tests.uid2('istaff'), 'e2000000-0000-4000-8000-000000000001', tests.uid('supervisor'), null, tests.bugun() - 3);
insert into egitim_section_progress (assignment_id, section_id, opened_at, due_on, test_passed_at) values
  ('e7000000-0000-4000-8000-000000000001', 'e2000000-0000-4000-8000-000000000011', now() - interval '3 days', tests.bugun() + 2, now() - interval '1 day'),
  ('e7000000-0000-4000-8000-000000000002', 'e2000000-0000-4000-8000-000000000011', now() - interval '3 days', tests.bugun() - 1, null),
  ('e7000000-0000-4000-8000-000000000003', 'e2000000-0000-4000-8000-000000000011', now() - interval '3 days', tests.bugun() + 2, now() - interval '1 day'),
  ('e7000000-0000-4000-8000-000000000004', 'e2000000-0000-4000-8000-000000000011', now() - interval '3 days', tests.bugun() + 2, now() - interval '1 day');
insert into egitim_tests (assignment_id, section_id, attempt_no, started_at, submitted_at, score, passed, repeat_subsections) values
  ('e7000000-0000-4000-8000-000000000001', 'e2000000-0000-4000-8000-000000000011', 1, now() - interval '2 days', now() - interval '2 days', 60, false, '{}'),
  ('e7000000-0000-4000-8000-000000000001', 'e2000000-0000-4000-8000-000000000011', 2, now() - interval '1 day', now() - interval '1 day', 90, true, '{}');
insert into egitim_subsection_progress (assignment_id, subsection_id, completed_at) values
  ('e7000000-0000-4000-8000-000000000002', 'e2000000-0000-4000-8000-000000000021', now() - interval '1 day');

-- M1'i başlangıç durumuna döndürür: yalnızca A bölümü, test geçilmiş, onaysız, atama açık
create function pg_temp.m1_sifirla() returns void language sql security definer as $$
  delete from egitim_section_progress where assignment_id = 'e7000000-0000-4000-8000-000000000001' and section_id <> 'e2000000-0000-4000-8000-000000000011';
  update egitim_section_progress set mentor_ok_at = null, mentor_ok_by = null, test_passed_at = now() - interval '1 day'
    where assignment_id = 'e7000000-0000-4000-8000-000000000001';
  update egitim_assignments set closed_at = null, closed_reason = null where id = 'e7000000-0000-4000-8000-000000000001' $$;
grant execute on function pg_temp.m1_sifirla() to public;

-- ===== Yetki matrisi =====
select tests.as_anon();
select tests.denied('anon egitim_mentor_tamam çağıramaz', $$select egitim_mentor_tamam('e7000000-0000-4000-8000-000000000001', 'e2000000-0000-4000-8000-000000000011')$$);
select tests.denied('anon egitim_mentor_listesi çağıramaz', $$select egitim_mentor_listesi()$$);
select tests.as_user(tests.uid('staff'));
select tests.fails('atamadaki kişi kendi bölümünü onaylayamaz', $$select egitim_mentor_tamam('e7000000-0000-4000-8000-000000000001', 'e2000000-0000-4000-8000-000000000011')$$, '42501');
select tests.as_user(tests.uid2('staff2'));
select tests.fails('başka personel onaylayamaz', $$select egitim_mentor_tamam('e7000000-0000-4000-8000-000000000001', 'e2000000-0000-4000-8000-000000000011')$$, '42501');
select tests.as_user(tests.uid2('super2'));
select tests.fails('atanmamış başka mentor onaylayamaz', $$select egitim_mentor_tamam('e7000000-0000-4000-8000-000000000001', 'e2000000-0000-4000-8000-000000000011')$$, '42501');
select tests.fails('olmayan atama için de aynı hata', $$select egitim_mentor_tamam('99999999-0000-4000-8000-000000000000', 'e2000000-0000-4000-8000-000000000011')$$, '42501');
select tests.as_user(tests.uid('supervisor'));
select tests.fails('mentorsuz atamayı mentor olmayan onaylayamaz', $$select egitim_mentor_tamam('e7000000-0000-4000-8000-000000000003', 'e2000000-0000-4000-8000-000000000011')$$, '42501');
select tests.check('test geçilmeden onay verilemez', pg_temp.hata($$select egitim_mentor_tamam('e7000000-0000-4000-8000-000000000002', 'e2000000-0000-4000-8000-000000000011')$$), 'Bölüm testi geçilmeden onay verilemez.');
select tests.check('pasif kişi için onay verilemez', pg_temp.hata($$select egitim_mentor_tamam('e7000000-0000-4000-8000-000000000004', 'e2000000-0000-4000-8000-000000000011')$$), 'Pasif kişi için onay verilemez.');
select tests.check('açılmamış bölüm onaylanamaz', pg_temp.hata($$select egitim_mentor_tamam('e7000000-0000-4000-8000-000000000001', 'e2000000-0000-4000-8000-000000000012')$$), 'Bu bölüm henüz açılmadı.');
select tests.check('programda olmayan bölüm onaylanamaz', pg_temp.hata($$select egitim_mentor_tamam('e7000000-0000-4000-8000-000000000001', '99999999-0000-4000-8000-000000000000')$$), 'Bu bölüm henüz açılmadı.');
select tests.reset();
select tests.check('reddedilen çağrılar hiçbir şey yazmadı', (select count(*) from egitim_section_progress where mentor_ok_at is not null or section_id <> 'e2000000-0000-4000-8000-000000000011'), 0);

-- Onay verebilen herkes: atanan mentor, yedek mentor (Shift Leader), Yönetici ve Manager
select tests.as_user(tests.uid('supervisor'));
select tests.check('atanan mentor onaylar, sonraki bölüm açılır', egitim_mentor_tamam('e7000000-0000-4000-8000-000000000001', 'e2000000-0000-4000-8000-000000000011'), 'acildi');
select tests.reset();
select tests.check('onaylayan mentor kaydedildi', (select mentor_ok_by::text from egitim_section_progress where assignment_id = 'e7000000-0000-4000-8000-000000000001' and section_id = 'e2000000-0000-4000-8000-000000000011'), tests.uid('supervisor')::text);
select pg_temp.m1_sifirla();
select tests.as_user(tests.uid2('sleader'));
select tests.check('yedek mentor (Shift Leader) onaylar', egitim_mentor_tamam('e7000000-0000-4000-8000-000000000001', 'e2000000-0000-4000-8000-000000000011'), 'acildi');
select tests.reset();
select tests.check('yedek mentor kaydedildi', (select mentor_ok_by::text from egitim_section_progress where assignment_id = 'e7000000-0000-4000-8000-000000000001' and section_id = 'e2000000-0000-4000-8000-000000000011'), tests.uid2('sleader')::text);
select pg_temp.m1_sifirla();
select tests.as_user(tests.uid('admin'));
select tests.check('Yönetici onaylar', egitim_mentor_tamam('e7000000-0000-4000-8000-000000000001', 'e2000000-0000-4000-8000-000000000011'), 'acildi');
select pg_temp.m1_sifirla();
select tests.as_user(tests.uid('manager'));
select tests.check('Manager onaylar', egitim_mentor_tamam('e7000000-0000-4000-8000-000000000001', 'e2000000-0000-4000-8000-000000000011'), 'acildi');
select tests.reset();
select pg_temp.m1_sifirla();

-- Yönetici / Manager'ın kendi ataması varsa kendi bölümünü de onaylayamaz (editör olması yetmez)
insert into egitim_assignments (id, profile_id, program_id, mentor_id, start_date) values
  ('e7000000-0000-4000-8000-000000000006', tests.uid('manager'), 'e2000000-0000-4000-8000-000000000001', null, tests.bugun() - 3);
insert into egitim_section_progress (assignment_id, section_id, opened_at, due_on, test_passed_at) values
  ('e7000000-0000-4000-8000-000000000006', 'e2000000-0000-4000-8000-000000000011', now() - interval '3 days', tests.bugun() + 2, now());
select tests.as_user(tests.uid('manager'));
select tests.fails('Manager kendi bölümünü onaylayamaz', $$select egitim_mentor_tamam('e7000000-0000-4000-8000-000000000006', 'e2000000-0000-4000-8000-000000000011')$$, '42501');
select tests.as_user(tests.uid('admin'));
select tests.check('Yönetici başkasının atamasında onaylar', egitim_mentor_tamam('e7000000-0000-4000-8000-000000000006', 'e2000000-0000-4000-8000-000000000011'), 'acildi');
select tests.reset();
delete from egitim_section_progress where assignment_id = 'e7000000-0000-4000-8000-000000000006';
delete from egitim_assignments where id = 'e7000000-0000-4000-8000-000000000006';

-- Mentorsuz atamada yalnızca Yönetici veya Manager onaylar
select tests.as_user(tests.uid('admin'));
select tests.check('mentorsuz atamayı Yönetici onaylar', egitim_mentor_tamam('e7000000-0000-4000-8000-000000000003', 'e2000000-0000-4000-8000-000000000011'), 'acildi');
select tests.reset();

-- ===== Onay sonraki bölümü açar; çift çağrı ikinci bölüm açmaz =====
select tests.as_user(tests.uid('supervisor'));
select egitim_mentor_tamam('e7000000-0000-4000-8000-000000000001', 'e2000000-0000-4000-8000-000000000011');
select tests.check('çift çağrı reddedilir', pg_temp.hata($$select egitim_mentor_tamam('e7000000-0000-4000-8000-000000000001', 'e2000000-0000-4000-8000-000000000011')$$), 'Bu bölüm zaten onaylandı.');
select tests.reset();
select tests.check('yalnızca B açıldı (C yok)', (select string_agg(section_id::text, ',' order by section_id) from egitim_section_progress where assignment_id = 'e7000000-0000-4000-8000-000000000001'), 'e2000000-0000-4000-8000-000000000011,e2000000-0000-4000-8000-000000000012');
select tests.check('B bugün açıldı, hedef 7 gün', (select (opened_at <= now())::text || '/' || (due_on - tests.bugun())::text from egitim_section_progress where assignment_id = 'e7000000-0000-4000-8000-000000000001' and section_id = 'e2000000-0000-4000-8000-000000000012'), 'true/7');
select tests.as_user(tests.uid('staff'));
select tests.check('personel B bölümünü devam ediyor görür', (select b ->> 'durum' from jsonb_array_elements(egitim_benim() -> 'bolumler') b where b ->> 'baslik' = 'Bölüm B'), 'devam');
select tests.check('A tamamlandı görünür', (select b ->> 'durum' from jsonb_array_elements(egitim_benim() -> 'bolumler') b where b ->> 'baslik' = 'Bölüm A'), 'tamamlandi');
select tests.reset();

-- ===== Sonraki bölüm yayınlanmamışsa 'hazirlaniyor'; yayınlanınca bekleyen atamada açılır =====
update egitim_section_progress set test_passed_at = now() where assignment_id = 'e7000000-0000-4000-8000-000000000001' and section_id = 'e2000000-0000-4000-8000-000000000012';
select tests.as_user(tests.uid('supervisor'));
select tests.check('sonraki bölüm yayında değil: hazirlaniyor', egitim_mentor_tamam('e7000000-0000-4000-8000-000000000001', 'e2000000-0000-4000-8000-000000000012'), 'hazirlaniyor');
select tests.check('mentor listesinde hazirlaniyor görünür, bölüm başlığı sızmaz', (select (e ->> 'durum') || '/' || (e -> 'bolum')::text from jsonb_array_elements(egitim_mentor_listesi()) e where e ->> 'assignment_id' = 'e7000000-0000-4000-8000-000000000001'), 'hazirlaniyor/null');
select tests.as_user(tests.uid('staff'));
select tests.check('personel de hazirlaniyor görür', (select count(*) from jsonb_array_elements(egitim_benim() -> 'bolumler') b where b ->> 'durum' = 'hazirlaniyor'), 1);
select tests.reset();
select tests.check('C için satır açılmadı', (select count(*) from egitim_section_progress where assignment_id = 'e7000000-0000-4000-8000-000000000001' and section_id = 'e2000000-0000-4000-8000-000000000013'), 0);
-- M2 henüz A'da: C yayınlansa da ona açılmaz
update egitim_sections set published_at = now() where id = 'e2000000-0000-4000-8000-000000000013';
select egitim_yayin_sonrasi('e2000000-0000-4000-8000-000000000013', array['e2000000-0000-4000-8000-000000000024']::uuid[]);
select tests.check('bekleyen atamada C açıldı', (select (due_on - tests.bugun())::text from egitim_section_progress where assignment_id = 'e7000000-0000-4000-8000-000000000001' and section_id = 'e2000000-0000-4000-8000-000000000013'), '3');
select tests.check('A bölümündeki kişiye C açılmadı', (select count(*) from egitim_section_progress where assignment_id = 'e7000000-0000-4000-8000-000000000002' and section_id = 'e2000000-0000-4000-8000-000000000013'), 0);
select tests.check('mentorsuz M3 (A onaylı, B açık) için C açılmadı', (select count(*) from egitim_section_progress where assignment_id = 'e7000000-0000-4000-8000-000000000003' and section_id = 'e2000000-0000-4000-8000-000000000013'), 0);
select egitim_yayin_sonrasi('e2000000-0000-4000-8000-000000000013', array['e2000000-0000-4000-8000-000000000024']::uuid[]);
select tests.check('yayın kancası tekrar çalışınca ikinci satır açılmaz', (select count(*) from egitim_section_progress where assignment_id = 'e7000000-0000-4000-8000-000000000001' and section_id = 'e2000000-0000-4000-8000-000000000013'), 1);
select tests.as_user(tests.uid('staff'));
select tests.check('açılan bölüm geciken sayılmaz', (select (b ->> 'durum') || '/' || (b ->> 'geciken') from jsonb_array_elements(egitim_benim() -> 'bolumler') b where b ->> 'baslik' = 'Bölüm C'), 'devam/false');
select tests.reset();

-- ===== Son bölümün onayı atamayı tamamlar =====
update egitim_section_progress set test_passed_at = now() where assignment_id = 'e7000000-0000-4000-8000-000000000001' and section_id = 'e2000000-0000-4000-8000-000000000013';
select tests.as_user(tests.uid('supervisor'));
select tests.check('son bölüm onayı: tamamlandi', egitim_mentor_tamam('e7000000-0000-4000-8000-000000000001', 'e2000000-0000-4000-8000-000000000013'), 'tamamlandi');
select tests.check('tamamlanan atama mentor listesinde yok', (select count(*) from jsonb_array_elements(egitim_mentor_listesi()) e where e ->> 'assignment_id' = 'e7000000-0000-4000-8000-000000000001'), 0);
select tests.reset();
select tests.check('atama kapandı: tamamlandi', (select closed_reason from egitim_assignments where id = 'e7000000-0000-4000-8000-000000000001'), 'tamamlandi');
select tests.as_user(tests.uid('supervisor'));
select tests.check('tamamlanmış atamada yeniden onay yok', pg_temp.hata($$select egitim_mentor_tamam('e7000000-0000-4000-8000-000000000001', 'e2000000-0000-4000-8000-000000000013')$$), 'Bu bölüm zaten onaylandı.');
select tests.as_user(tests.uid('staff'));
select tests.check('personel: atama durumu tamamlandi', egitim_benim() ->> 'durum', 'tamamlandi');
select tests.reset();

-- ===== İptal edilen atama onaylanamaz =====
select pg_temp.m1_sifirla();
update egitim_assignments set closed_at = now(), closed_reason = 'iptal' where id = 'e7000000-0000-4000-8000-000000000001';
select tests.as_user(tests.uid('supervisor'));
select tests.check('iptal edilmiş atama onaylanamaz', pg_temp.hata($$select egitim_mentor_tamam('e7000000-0000-4000-8000-000000000001', 'e2000000-0000-4000-8000-000000000011')$$), 'Bu atama kapatıldı.');
select tests.reset();
select pg_temp.m1_sifirla();

-- ===== Arşivli bölüm atlanır =====
update egitim_sections set archived_at = now() where id = 'e2000000-0000-4000-8000-000000000012';
select tests.as_user(tests.uid('supervisor'));
select tests.check('B arşivli: onay C yi açar', egitim_mentor_tamam('e7000000-0000-4000-8000-000000000001', 'e2000000-0000-4000-8000-000000000011'), 'acildi');
select tests.reset();
select tests.check('B için satır yok, C açıldı', (select string_agg(section_id::text, ',' order by section_id) from egitim_section_progress where assignment_id = 'e7000000-0000-4000-8000-000000000001'), 'e2000000-0000-4000-8000-000000000011,e2000000-0000-4000-8000-000000000013');
update egitim_sections set archived_at = null where id = 'e2000000-0000-4000-8000-000000000012';
select pg_temp.m1_sifirla();

-- ===== Sırası gelmeyen ama yayında olan bölüm açılmaz =====
update egitim_sections set published_at = null where id = 'e2000000-0000-4000-8000-000000000012';
select tests.as_user(tests.uid('supervisor'));
select tests.check('B yayında değil: onay hazirlaniyor', egitim_mentor_tamam('e7000000-0000-4000-8000-000000000001', 'e2000000-0000-4000-8000-000000000011'), 'hazirlaniyor');
select tests.reset();
select egitim_yayin_sonrasi('e2000000-0000-4000-8000-000000000013', array['e2000000-0000-4000-8000-000000000024']::uuid[]);
select tests.check('sıradaki B yayınlanmadan C açılmaz', (select count(*) from egitim_section_progress where assignment_id = 'e7000000-0000-4000-8000-000000000001' and section_id <> 'e2000000-0000-4000-8000-000000000011'), 0);
update egitim_sections set published_at = now() where id = 'e2000000-0000-4000-8000-000000000012';
select egitim_yayin_sonrasi('e2000000-0000-4000-8000-000000000012', '{}'::uuid[]);
select tests.check('B yayınlanınca yalnızca B açılır', (select string_agg(section_id::text, ',' order by section_id) from egitim_section_progress where assignment_id = 'e7000000-0000-4000-8000-000000000001' and section_id <> 'e2000000-0000-4000-8000-000000000011'), 'e2000000-0000-4000-8000-000000000012');
select pg_temp.m1_sifirla();

-- ===== Bölüm sırası değişince: bitmiş bölümler bitmiş kalır, sıradaki "satırı olmayan ilk bölüm" olur =====
-- B açık ve testi geçilmiş; A onaylı. Yeni bir bölüm D (sıra 0, yayında) A'nın önüne eklenir.
insert into egitim_sections (id, program_id, title, sort_order, target_days, test_size, published_at) values
  ('e2000000-0000-4000-8000-000000000014', 'e2000000-0000-4000-8000-000000000001', 'Bölüm D', 0, 4, 10, now());
insert into egitim_subsections (id, section_id, title, sort_order, blocks) values
  ('e2000000-0000-4000-8000-000000000025', 'e2000000-0000-4000-8000-000000000014', 'D1', 1, '[{"type":"text","text":"ders d1"}]');
update egitim_section_progress set mentor_ok_at = now(), mentor_ok_by = tests.uid('supervisor') where assignment_id = 'e7000000-0000-4000-8000-000000000001';
insert into egitim_section_progress (assignment_id, section_id, opened_at, due_on, test_passed_at) values
  ('e7000000-0000-4000-8000-000000000001', 'e2000000-0000-4000-8000-000000000012', now() - interval '1 day', tests.bugun() + 6, now());
select tests.as_user(tests.uid('supervisor'));
select tests.check('B onayı: satırı olmayan ilk bölüm D açılır (C değil)', egitim_mentor_tamam('e7000000-0000-4000-8000-000000000001', 'e2000000-0000-4000-8000-000000000012'), 'acildi');
select tests.reset();
select tests.check('D açıldı, C açılmadı', (select string_agg(section_id::text, ',' order by section_id) from egitim_section_progress where assignment_id = 'e7000000-0000-4000-8000-000000000001' and mentor_ok_at is null), 'e2000000-0000-4000-8000-000000000014');
select tests.check('A ve B onaylı kaldı', (select count(*) from egitim_section_progress where assignment_id = 'e7000000-0000-4000-8000-000000000001' and mentor_ok_at is not null), 2);
delete from egitim_section_progress where assignment_id = 'e7000000-0000-4000-8000-000000000001' and section_id = 'e2000000-0000-4000-8000-000000000014';
delete from egitim_subsections where id = 'e2000000-0000-4000-8000-000000000025';
delete from egitim_sections where id = 'e2000000-0000-4000-8000-000000000014';
select pg_temp.m1_sifirla();

-- ===== Mentor listesi =====
select tests.as_user(tests.uid('supervisor'));
select tests.check('mentor yalnızca kendi aktif personelini görür (M1, M2)', (select string_agg(e ->> 'assignment_id', ',' order by e ->> 'assignment_id') from jsonb_array_elements(egitim_mentor_listesi()) e),
  'e7000000-0000-4000-8000-000000000001,e7000000-0000-4000-8000-000000000002');
select tests.check('M1: mentor onayı bekliyor, son puan 90', (select (e ->> 'durum') || '/' || (e ->> 'puan') || '/' || (e ->> 'geciken') from jsonb_array_elements(egitim_mentor_listesi()) e where e ->> 'assignment_id' = 'e7000000-0000-4000-8000-000000000001'), 'mentor_bekliyor/90/false');
select tests.check('M2: devam, süresi geçmiş: geciken, puan yok', (select (e ->> 'durum') || '/' || (e ->> 'geciken') || '/' || coalesce(e ->> 'puan', 'yok') from jsonb_array_elements(egitim_mentor_listesi()) e where e ->> 'assignment_id' = 'e7000000-0000-4000-8000-000000000002'), 'devam/true/yok');
select tests.check('kişi ve bölüm bilgisi', (select (e -> 'kisi' ->> 'ad') || '/' || (e -> 'kisi' ->> 'grup') || '/' || (e -> 'bolum' ->> 'baslik') from jsonb_array_elements(egitim_mentor_listesi()) e where e ->> 'assignment_id' = 'e7000000-0000-4000-8000-000000000001'), 'Resepsiyonist Deneme/receptionist/Bölüm A');
select tests.check('mentorlu atamada mentor_yok false', (select count(*) from jsonb_array_elements(egitim_mentor_listesi()) e where (e ->> 'mentor_yok')::boolean), 0);
select tests.as_user(tests.uid2('sleader'));
select tests.check('yedek mentor yalnızca M1 görür', (select string_agg(e ->> 'assignment_id', ',') from jsonb_array_elements(egitim_mentor_listesi()) e), 'e7000000-0000-4000-8000-000000000001');
select tests.as_user(tests.uid2('super2'));
select tests.check('atanmamış mentor boş liste görür', jsonb_array_length(egitim_mentor_listesi()), 0);
select tests.as_user(tests.uid('staff'));
select tests.check('personel boş liste görür', jsonb_array_length(egitim_mentor_listesi()), 0);
select tests.as_user(tests.uid('inactive'));
select tests.check('pasif kullanıcı boş liste görür', jsonb_array_length(egitim_mentor_listesi()), 0);
select tests.as_user(tests.uid('admin'));
select tests.check('Yönetici tüm açık ve aktif atamaları görür (M1, M2, M3; pasif M4 yok)', (select string_agg(right(e ->> 'assignment_id', 1), ',' order by e ->> 'assignment_id') from jsonb_array_elements(egitim_mentor_listesi()) e), '1,2,3');
select tests.check('mentorsuz atama: mentor_yok true', (select (e ->> 'mentor_yok') from jsonb_array_elements(egitim_mentor_listesi()) e where e ->> 'assignment_id' = 'e7000000-0000-4000-8000-000000000003'), 'true');
select tests.as_user(tests.uid('manager'));
select tests.check('Manager de tümünü görür', jsonb_array_length(egitim_mentor_listesi()), 3);
select tests.reset();

-- Mentor grubunu kaybederse: listesi boş, yedeği olmayan atama mentor_yok olur
update profiles set user_group = 'receptionist' where id = tests.uid('supervisor');
select tests.as_user(tests.uid('supervisor'));
select tests.check('mentor grubunu kaybedince liste boş', jsonb_array_length(egitim_mentor_listesi()), 0);
select tests.fails('mentor grubunu kaybedince onaylayamaz', $$select egitim_mentor_tamam('e7000000-0000-4000-8000-000000000001', 'e2000000-0000-4000-8000-000000000011')$$, '42501');
select tests.as_user(tests.uid('admin'));
select tests.check('M2 (yedeksiz) mentor_yok true', (select (e ->> 'mentor_yok') from jsonb_array_elements(egitim_mentor_listesi()) e where e ->> 'assignment_id' = 'e7000000-0000-4000-8000-000000000002'), 'true');
select tests.check('M1 yedek sleader ile mentor_yok false', (select (e ->> 'mentor_yok') from jsonb_array_elements(egitim_mentor_listesi()) e where e ->> 'assignment_id' = 'e7000000-0000-4000-8000-000000000001'), 'false');
select tests.reset();
update profiles set user_group = 'supervisor' where id = tests.uid('supervisor');

-- Pasif hale gelen kişi listeden çıkar; kapatılan atama listede yok
update profiles set active = false where id = tests.uid2('staff2');
update egitim_assignments set closed_at = now(), closed_reason = 'iptal' where id = 'e7000000-0000-4000-8000-000000000003';
select tests.as_user(tests.uid('admin'));
select tests.check('pasif kişi ve kapalı atama listede yok', (select string_agg(right(e ->> 'assignment_id', 1), ',') from jsonb_array_elements(egitim_mentor_listesi()) e), '1');
select tests.reset();
update profiles set active = true where id = tests.uid2('staff2');
update egitim_assignments set closed_at = null, closed_reason = null where id = 'e7000000-0000-4000-8000-000000000003';

-- ===== Yayın sonrası kuralları =====
-- M1: A'yı bitirdi (onaylı, B açık)   M2: A1 tamam, test geçilmedi   M3: testi geçti (A'da)   M4: testi geçti (pasif)
-- Kapalı (tamamlandı) bir atama da var: bellboy
update egitim_section_progress set mentor_ok_at = now(), mentor_ok_by = tests.uid('supervisor') where assignment_id = 'e7000000-0000-4000-8000-000000000001' and section_id = 'e2000000-0000-4000-8000-000000000011';
insert into egitim_section_progress (assignment_id, section_id, opened_at, due_on) values
  ('e7000000-0000-4000-8000-000000000001', 'e2000000-0000-4000-8000-000000000012', now(), tests.bugun() + 7);
insert into egitim_assignments (id, profile_id, program_id, mentor_id, start_date, closed_at, closed_reason) values
  ('e7000000-0000-4000-8000-000000000005', tests.uid2('bellboy'), 'e2000000-0000-4000-8000-000000000001', null, tests.bugun() - 9, now(), 'tamamlandi');
insert into egitim_section_progress (assignment_id, section_id, opened_at, due_on, test_passed_at, mentor_ok_at, mentor_ok_by) values
  ('e7000000-0000-4000-8000-000000000005', 'e2000000-0000-4000-8000-000000000011', now() - interval '9 days', tests.bugun() - 4, now() - interval '5 days', now() - interval '4 days', tests.uid('supervisor'));
-- A'ya iki yeni alt bölüm: n0 (A1'in önünde) ve n3 (A2'nin arkasında)
insert into egitim_subsections (id, section_id, title, sort_order, blocks) values
  ('e2000000-0000-4000-8000-0000000000a0', 'e2000000-0000-4000-8000-000000000011', 'A0 yeni', 0, '[{"type":"text","text":"yeni 0"}]'),
  ('e2000000-0000-4000-8000-0000000000a3', 'e2000000-0000-4000-8000-000000000011', 'A3 yeni', 3, '[{"type":"text","text":"yeni 3"}]');
select egitim_yayin_sonrasi('e2000000-0000-4000-8000-000000000011', array['e2000000-0000-4000-8000-0000000000a0', 'e2000000-0000-4000-8000-0000000000a3']::uuid[]);
create temp table yayin as select assignment_id::text as a, right(subsection_id::text, 2) as ss, excluded from egitim_subsection_progress where subsection_id in ('e2000000-0000-4000-8000-0000000000a0', 'e2000000-0000-4000-8000-0000000000a3');
grant select on yayin to public;
select tests.check('bitiren (M1): iki yeni alt bölüm de excluded', (select string_agg(ss || ':' || excluded::text, ',' order by ss) from yayin where a = 'e7000000-0000-4000-8000-000000000001'), 'a0:true,a3:true');
select tests.check('geride kalan (M2): önündeki yeni alt bölüm excluded, sondaki zorunlu (satır yok)', (select coalesce(string_agg(ss || ':' || excluded::text, ',' order by ss), 'yok') from yayin where a = 'e7000000-0000-4000-8000-000000000002'), 'a0:true');
select tests.check('testi geçen (M3): ikisi de excluded', (select string_agg(ss || ':' || excluded::text, ',' order by ss) from yayin where a = 'e7000000-0000-4000-8000-000000000003'), 'a0:true,a3:true');
select tests.check('testi geçen pasif kişi (M4) de işaretlenir', (select count(*) from yayin where a = 'e7000000-0000-4000-8000-000000000004'), 2);
select tests.check('kapanmış atamaya dokunulmaz', (select count(*) from yayin where a = 'e7000000-0000-4000-8000-000000000005'), 0);
select tests.check('B bölümündeki bitirenin B alt bölümleri etkilenmez', (select count(*) from egitim_subsection_progress where assignment_id = 'e7000000-0000-4000-8000-000000000001' and subsection_id = 'e2000000-0000-4000-8000-000000000023'), 0);
select egitim_yayin_sonrasi('e2000000-0000-4000-8000-000000000011', array['e2000000-0000-4000-8000-0000000000a0', 'e2000000-0000-4000-8000-0000000000a3']::uuid[]);
select tests.check('kanca tekrar çalışınca satır çoğalmaz', (select count(*) from egitim_subsection_progress where subsection_id in ('e2000000-0000-4000-8000-0000000000a0', 'e2000000-0000-4000-8000-0000000000a3')), 7);
select tests.as_user(tests.uid2('staff2'));
select tests.check('geride kalan zorunlu görür: A1, A2, A3 (A0 yok)', (select string_agg(x ->> 'baslik', ',' order by x ->> 'baslik') from jsonb_array_elements(egitim_alt_bolumler('e7000000-0000-4000-8000-000000000002', 'e2000000-0000-4000-8000-000000000011') -> 'alt_bolumler') x), 'A1,A2,A3 yeni');
select tests.reset();
-- Testi açık olan (M2 bir test başlatmış sayılsın) da ilerisini atlamış sayılır
insert into egitim_tests (assignment_id, section_id, attempt_no) values ('e7000000-0000-4000-8000-000000000002', 'e2000000-0000-4000-8000-000000000011', 1);
insert into egitim_subsections (id, section_id, title, sort_order, blocks) values
  ('e2000000-0000-4000-8000-0000000000a4', 'e2000000-0000-4000-8000-000000000011', 'A4 yeni', 4, '[{"type":"text","text":"yeni 4"}]');
select egitim_yayin_sonrasi('e2000000-0000-4000-8000-000000000011', array['e2000000-0000-4000-8000-0000000000a4']::uuid[]);
select tests.check('açık testi olan kişide yeni alt bölüm excluded', (select excluded::text from egitim_subsection_progress where assignment_id = 'e7000000-0000-4000-8000-000000000002' and subsection_id = 'e2000000-0000-4000-8000-0000000000a4'), 'true');
delete from egitim_tests where assignment_id = 'e7000000-0000-4000-8000-000000000002';
-- Sonradan atanan herkes için yeni alt bölümler zorunlu
insert into profiles (id, full_name, role, user_group, active) values ('aaaaaaaa-0000-0000-0000-00000000000d', 'Resepsiyonist Dört', 'receptionist', 'receptionist', true);
select tests.as_user(tests.uid('admin'));
select egitim_ata('aaaaaaaa-0000-0000-0000-00000000000d', tests.bugun(), null, null);
select tests.as_user('aaaaaaaa-0000-0000-0000-00000000000d');
select tests.check('sonradan başlayan: tüm alt bölümler zorunlu', (select jsonb_array_length(egitim_alt_bolumler((egitim_benim() ->> 'assignment_id')::uuid, 'e2000000-0000-4000-8000-000000000011') -> 'alt_bolumler')), 5);
select tests.reset();
