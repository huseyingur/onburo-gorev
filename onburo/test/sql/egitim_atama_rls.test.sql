-- Eğitim Aşama 2: atama ve ilerleme tabloları. Kim neyi okur (kişi kendini, mentor ve yedek kendi personelini, Yönetici + Manager hepsini),
-- cevaplar ve test soruları yalnızca editor okur, tarayıcıdan hiçbir yazma yok, tablo kısıtları ve erişim yardımcılarının dönüş değerleri.
\i test/sql/egitim_kurulum.inc.sql

-- ===== Veri (postgres olarak; işlevler sonraki görevlerde gelir, burada doğrudan insert) =====
-- AS1 staff   | mentor supervisor, yedek sleader | A bölümü dün açıldı, A1 bitti, A2 sürüyor, açık test
-- AS2 staff2  | mentor super2                    | A bölümü yarın açılacak (başlangıç ileride)
-- AS3 staff3  | mentorsuz                        | A bölümü açık, A1 "excluded"
-- AS4 istaff (pasif kişi) | imentor (pasif mentor) | A bölümü açık
-- AS5 bellboy | mentor supervisor                | TAMAMLANDI: A onaylı, B testi geçti ama onaysız
-- AS6 staff   | iptal edilmiş eski atama         | A bölümü satırı var
insert into egitim_assignments (id, profile_id, program_id, mentor_id, backup_mentor_id, start_date, closed_at, closed_reason) values
  ('e3000000-0000-4000-8000-000000000001', tests.uid('staff'),   'e2000000-0000-4000-8000-000000000001', tests.uid('supervisor'), tests.uid2('sleader'), tests.bugun() - 1, null, null),
  ('e3000000-0000-4000-8000-000000000002', tests.uid2('staff2'), 'e2000000-0000-4000-8000-000000000001', tests.uid2('super2'),    null,                   tests.bugun() + 1, null, null),
  ('e3000000-0000-4000-8000-000000000003', tests.uid2('staff3'), 'e2000000-0000-4000-8000-000000000001', null,                    null,                   tests.bugun() - 1, null, null),
  ('e3000000-0000-4000-8000-000000000004', tests.uid2('istaff'), 'e2000000-0000-4000-8000-000000000001', tests.uid2('imentor'),   null,                   tests.bugun() - 1, null, null),
  ('e3000000-0000-4000-8000-000000000005', tests.uid2('bellboy'),'e2000000-0000-4000-8000-000000000001', tests.uid('supervisor'), null,                   tests.bugun() - 30, now() - interval '1 day', 'tamamlandi'),
  ('e3000000-0000-4000-8000-000000000006', tests.uid('staff'),   'e2000000-0000-4000-8000-000000000001', null,                    null,                   tests.bugun() - 90, now() - interval '60 days', 'iptal');

insert into egitim_section_progress (assignment_id, section_id, opened_at, due_on, test_passed_at, mentor_ok_at, mentor_ok_by) values
  ('e3000000-0000-4000-8000-000000000001', 'e2000000-0000-4000-8000-000000000011', now() - interval '1 day',  tests.bugun() + 4, null, null, null),
  ('e3000000-0000-4000-8000-000000000002', 'e2000000-0000-4000-8000-000000000011', now() + interval '1 day',  tests.bugun() + 6, null, null, null),
  ('e3000000-0000-4000-8000-000000000003', 'e2000000-0000-4000-8000-000000000011', now() - interval '1 day',  tests.bugun() + 4, null, null, null),
  ('e3000000-0000-4000-8000-000000000004', 'e2000000-0000-4000-8000-000000000011', now() - interval '1 day',  tests.bugun() + 4, null, null, null),
  ('e3000000-0000-4000-8000-000000000005', 'e2000000-0000-4000-8000-000000000011', now() - interval '30 days', tests.bugun() - 25, now() - interval '28 days', now() - interval '27 days', tests.uid('supervisor')),
  ('e3000000-0000-4000-8000-000000000005', 'e2000000-0000-4000-8000-000000000012', now() - interval '27 days', tests.bugun() - 20, now() - interval '2 days', null, null),
  ('e3000000-0000-4000-8000-000000000006', 'e2000000-0000-4000-8000-000000000011', now() - interval '90 days', tests.bugun() - 85, null, null, null);

insert into egitim_subsection_progress (assignment_id, subsection_id, round, completed_at, excluded) values
  ('e3000000-0000-4000-8000-000000000001', 'e2000000-0000-4000-8000-000000000021', 1, now() - interval '12 hours', false),
  ('e3000000-0000-4000-8000-000000000001', 'e2000000-0000-4000-8000-000000000022', 1, null, false),
  ('e3000000-0000-4000-8000-000000000003', 'e2000000-0000-4000-8000-000000000021', 1, null, true),
  ('e3000000-0000-4000-8000-000000000005', 'e2000000-0000-4000-8000-000000000021', 1, now() - interval '29 days', false);

insert into egitim_answers (assignment_id, question_id, round, option_id, correct) values
  ('e3000000-0000-4000-8000-000000000001', 'e2000000-0000-4000-8000-000000000031', 1, 'b', false),
  ('e3000000-0000-4000-8000-000000000001', 'e2000000-0000-4000-8000-000000000031', 1, 'a', true),
  ('e3000000-0000-4000-8000-000000000001', 'e2000000-0000-4000-8000-000000000032', 1, 'b', true);

insert into egitim_tests (id, assignment_id, section_id, attempt_no, started_at, submitted_at, score, passed, repeat_subsections) values
  ('e4000000-0000-4000-8000-000000000001', 'e3000000-0000-4000-8000-000000000001', 'e2000000-0000-4000-8000-000000000011', 1, now() - interval '2 hours', null, null, null, '{}'),
  ('e4000000-0000-4000-8000-000000000002', 'e3000000-0000-4000-8000-000000000005', 'e2000000-0000-4000-8000-000000000011', 1, now() - interval '29 days', now() - interval '28 days', 90, true, '{}');
insert into egitim_test_items (test_id, question_id, position, option_order, chosen_option, correct) values
  ('e4000000-0000-4000-8000-000000000001', 'e2000000-0000-4000-8000-000000000031', 1, '["c","a","b"]', null, null),
  ('e4000000-0000-4000-8000-000000000002', 'e2000000-0000-4000-8000-000000000031', 1, '["a","b","c"]', 'a', true);

-- ===== Tablo kısıtları (postgres olarak) =====
select tests.reset();
select tests.fails('aynı kişide ikinci açık atama (23505)',
  $$insert into egitim_assignments (profile_id, program_id, start_date) values (tests.uid('staff'), 'e2000000-0000-4000-8000-000000000001', tests.bugun())$$, '23505');
select tests.check('yalnızca kapalı ataması olan kişiye yeni açık atama eklenebilir',
  tests.affected($$insert into egitim_assignments (profile_id, program_id, start_date) values (tests.uid2('bellboy'), 'e2000000-0000-4000-8000-000000000001', tests.bugun())$$), 1);
delete from egitim_assignments where profile_id = tests.uid2('bellboy') and closed_at is null;
select tests.fails('kişi kendi mentoru olamaz (23514)',
  $$insert into egitim_assignments (profile_id, program_id, mentor_id, start_date) values (tests.uid('supervisor'), 'e2000000-0000-4000-8000-000000000001', tests.uid('supervisor'), tests.bugun())$$, '23514');
select tests.fails('yedek mentor asıl mentörle aynı olamaz (23514)',
  $$insert into egitim_assignments (profile_id, program_id, mentor_id, backup_mentor_id, start_date) values (tests.uid2('super2'), 'e2000000-0000-4000-8000-000000000001', tests.uid('supervisor'), tests.uid('supervisor'), tests.bugun())$$, '23514');
select tests.fails('yedek mentor kişinin kendisi olamaz (23514)',
  $$insert into egitim_assignments (profile_id, program_id, mentor_id, backup_mentor_id, start_date) values (tests.uid2('super2'), 'e2000000-0000-4000-8000-000000000001', tests.uid('supervisor'), tests.uid2('super2'), tests.bugun())$$, '23514');
select tests.fails('mentor olmadan yedek mentor olmaz (23514)',
  $$insert into egitim_assignments (profile_id, program_id, backup_mentor_id, start_date) values (tests.uid2('super2'), 'e2000000-0000-4000-8000-000000000001', tests.uid('supervisor'), tests.bugun())$$, '23514');
select tests.fails('geçersiz kapanış nedeni (23514)',
  $$update egitim_assignments set closed_at = now(), closed_reason = 'x' where id = 'e3000000-0000-4000-8000-000000000003'$$, '23514');
select tests.fails('neden olmadan kapanış (23514)',
  $$update egitim_assignments set closed_at = now() where id = 'e3000000-0000-4000-8000-000000000003'$$, '23514');
select tests.fails('kapanış zamanı olmadan neden (23514)',
  $$update egitim_assignments set closed_reason = 'iptal' where id = 'e3000000-0000-4000-8000-000000000003'$$, '23514');
select tests.fails('aynı atamada aynı bölüm ikinci kez açılamaz (23505)',
  $$insert into egitim_section_progress (assignment_id, section_id, opened_at, due_on) values ('e3000000-0000-4000-8000-000000000001', 'e2000000-0000-4000-8000-000000000011', now(), tests.bugun())$$, '23505');
select tests.fails('test geçmeden mentor onayı olmaz (23514)',
  $$update egitim_section_progress set mentor_ok_at = now(), mentor_ok_by = tests.uid('supervisor') where assignment_id = 'e3000000-0000-4000-8000-000000000001'$$, '23514');
select tests.fails('onay zamanı ve onaylayan birlikte dolar (23514)',
  $$update egitim_section_progress set mentor_ok_at = now() where assignment_id = 'e3000000-0000-4000-8000-000000000005' and section_id = 'e2000000-0000-4000-8000-000000000012'$$, '23514');
select tests.fails('aynı alt bölüm için ikinci ilerleme satırı olmaz (23505)',
  $$insert into egitim_subsection_progress (assignment_id, subsection_id) values ('e3000000-0000-4000-8000-000000000001', 'e2000000-0000-4000-8000-000000000021')$$, '23505');
select tests.fails('excluded satır tamamlanmış olamaz (23514)',
  $$update egitim_subsection_progress set completed_at = now() where assignment_id = 'e3000000-0000-4000-8000-000000000003'$$, '23514');
select tests.fails('tur 0 olamaz (23514)',
  $$update egitim_subsection_progress set round = 0 where assignment_id = 'e3000000-0000-4000-8000-000000000001' and subsection_id = 'e2000000-0000-4000-8000-000000000021'$$, '23514');
select tests.fails('aynı bölümde ikinci açık test olmaz (23505)',
  $$insert into egitim_tests (assignment_id, section_id, attempt_no) values ('e3000000-0000-4000-8000-000000000001', 'e2000000-0000-4000-8000-000000000011', 2)$$, '23505');
select tests.fails('gönderilmiş test puansız olamaz (23514)',
  $$update egitim_tests set submitted_at = now() where id = 'e4000000-0000-4000-8000-000000000001'$$, '23514');
select tests.fails('puan 0-100 dışında olamaz (23514)',
  $$update egitim_tests set submitted_at = now(), score = 101, passed = true where id = 'e4000000-0000-4000-8000-000000000001'$$, '23514');
select tests.fails('aynı test ve soru ikinci kez eklenemez (23505)',
  $$insert into egitim_test_items (test_id, question_id, position, option_order) values ('e4000000-0000-4000-8000-000000000001', 'e2000000-0000-4000-8000-000000000031', 2, '["a"]')$$, '23505');
select tests.fails('aynı test ve konum ikinci kez eklenemez (23505)',
  $$insert into egitim_test_items (test_id, question_id, position, option_order) values ('e4000000-0000-4000-8000-000000000001', 'e2000000-0000-4000-8000-000000000032', 1, '["a"]')$$, '23505');

-- ===== Okuma: kişi =====
select tests.as_user(tests.uid('staff'));
select tests.check('personel yalnızca kendi atamalarını görür (açık + eski iptal)', (select count(*) from egitim_assignments where profile_id = tests.uid('staff')), 2);
select tests.check('personel başkasının atamasını görmez', (select count(*) from egitim_assignments where profile_id <> tests.uid('staff')), 0);
select tests.check('personel kendi bölüm ilerlemesini görür', (select count(*) from egitim_section_progress), 2);
select tests.check('personel başkasının bölüm ilerlemesini görmez', (select count(*) from egitim_section_progress where assignment_id not in ('e3000000-0000-4000-8000-000000000001', 'e3000000-0000-4000-8000-000000000006')), 0);
select tests.check('personel kendi alt bölüm ilerlemesini görür', (select count(*) from egitim_subsection_progress), 2);
select tests.check('personel kendi test denemesini görür', (select count(*) from egitim_tests), 1);
select tests.check('personel kendi cevaplarını bile okuyamaz', (select count(*) from egitim_answers), 0);
select tests.check('personel test sorularını okuyamaz', (select count(*) from egitim_test_items), 0);
select tests.as_user(tests.uid2('staff2'));
select tests.check('ikinci personel yalnızca kendi atamasını görür', (select count(*) from egitim_assignments), 1);
select tests.check('ikinci personel başkasının testini görmez', (select count(*) from egitim_tests), 0);

-- ===== Okuma: mentor ve yedek =====
select tests.as_user(tests.uid('supervisor'));
select tests.check('mentor kendi personelinin atamalarını görür (AS1 ve tamamlanmış AS5)', (select count(*) from egitim_assignments), 2);
select tests.check('mentor başka mentorun personelini görmez', (select count(*) from egitim_assignments where id in ('e3000000-0000-4000-8000-000000000002', 'e3000000-0000-4000-8000-000000000003', 'e3000000-0000-4000-8000-000000000004')), 0);
select tests.check('mentor personelinin bölüm ilerlemesini görür', (select count(*) from egitim_section_progress), 3);
select tests.check('mentor alt bölüm ilerlemesini görür', (select count(*) from egitim_subsection_progress), 3);
select tests.check('mentor test puanını görür', (select count(*) from egitim_tests), 2);
select tests.check('mentor cevapları görmez', (select count(*) from egitim_answers), 0);
select tests.check('mentor test sorularını görmez', (select count(*) from egitim_test_items), 0);
select tests.as_user(tests.uid2('sleader'));
select tests.check('yedek mentor (shift leader) atamayı görür', (select count(*) from egitim_assignments), 1);
select tests.check('yedek mentor ilerlemeyi görür', (select count(*) from egitim_section_progress), 1);
select tests.check('yedek mentor cevapları görmez', (select count(*) from egitim_answers), 0);
select tests.as_user(tests.uid2('super2'));
select tests.check('ikinci mentor yalnızca kendi personelini görür', (select count(*) from egitim_assignments), 1);
select tests.check('ikinci mentor başkasının ilerlemesini görmez', (select count(*) from egitim_section_progress where assignment_id <> 'e3000000-0000-4000-8000-000000000002'), 0);
select tests.check('ikinci mentor başkasının testini görmez', (select count(*) from egitim_tests), 0);

-- ===== Okuma: pasif kişiler, anon =====
select tests.as_user(tests.uid2('istaff'));
select tests.check('pasif kişi kendi atamasını okuyamaz', (select count(*) from egitim_assignments), 0);
select tests.check('pasif kişi ilerlemesini okuyamaz', (select count(*) from egitim_section_progress), 0);
select tests.as_user(tests.uid2('imentor'));
select tests.check('pasif mentor personelini okuyamaz', (select count(*) from egitim_assignments), 0);
select tests.as_user(tests.uid('inactive'));
select tests.check('pasif yönetici hiçbir atamayı okuyamaz', (select count(*) from egitim_assignments), 0);
select tests.check('pasif yönetici cevapları okuyamaz', (select count(*) from egitim_answers), 0);
select tests.as_anon();
select tests.denied('anon atamaları okuyamaz', $$select count(*) from egitim_assignments$$);
select tests.denied('anon ilerlemeyi okuyamaz', $$select count(*) from egitim_section_progress$$);
select tests.denied('anon cevapları okuyamaz', $$select count(*) from egitim_answers$$);

-- ===== Okuma: Yönetici ve Manager =====
select tests.as_user(tests.uid('admin'));
select tests.check('yönetici tüm atamaları görür', (select count(*) from egitim_assignments), 6);
select tests.check('yönetici tüm bölüm ilerlemelerini görür', (select count(*) from egitim_section_progress), 7);
select tests.check('yönetici tüm alt bölüm ilerlemelerini görür', (select count(*) from egitim_subsection_progress), 4);
select tests.check('yönetici testleri görür', (select count(*) from egitim_tests), 2);
select tests.check('yönetici cevapları görür', (select count(*) from egitim_answers), 3);
select tests.check('yönetici test sorularını görür', (select count(*) from egitim_test_items), 2);
select tests.as_user(tests.uid('manager'));
select tests.check('manager tüm atamaları görür', (select count(*) from egitim_assignments), 6);
select tests.check('manager cevapları görür', (select count(*) from egitim_answers), 3);

-- ===== Tarayıcıdan hiçbir yazma yok =====
select tests.reset();
create temp table yaz (ad text, sql text);
grant select on yaz to public;
insert into yaz values
  ('atama ekle', $$insert into egitim_assignments (profile_id, program_id, start_date) values (tests.uid2('super2'), 'e2000000-0000-4000-8000-000000000001', tests.bugun())$$),
  ('atama güncelle', $$update egitim_assignments set mentor_id = null$$),
  ('atama sil', $$delete from egitim_assignments$$),
  ('bölüm ilerlemesi ekle', $$insert into egitim_section_progress (assignment_id, section_id, opened_at, due_on) values ('e3000000-0000-4000-8000-000000000003', 'e2000000-0000-4000-8000-000000000012', now(), tests.bugun())$$),
  ('bölüm ilerlemesi güncelle (onay)', $$update egitim_section_progress set mentor_ok_at = now()$$),
  ('bölüm ilerlemesi güncelle (test geçti)', $$update egitim_section_progress set test_passed_at = now()$$),
  ('bölüm ilerlemesi sil', $$delete from egitim_section_progress$$),
  ('alt bölüm ilerlemesi ekle', $$insert into egitim_subsection_progress (assignment_id, subsection_id) values ('e3000000-0000-4000-8000-000000000003', 'e2000000-0000-4000-8000-000000000022')$$),
  ('alt bölüm ilerlemesi güncelle', $$update egitim_subsection_progress set completed_at = now()$$),
  ('alt bölüm ilerlemesi sil', $$delete from egitim_subsection_progress$$),
  ('cevap ekle', $$insert into egitim_answers (assignment_id, question_id, round, option_id, correct) values ('e3000000-0000-4000-8000-000000000001', 'e2000000-0000-4000-8000-000000000033', 1, 'c', true)$$),
  ('cevap güncelle', $$update egitim_answers set correct = true$$),
  ('cevap sil', $$delete from egitim_answers$$),
  ('test ekle', $$insert into egitim_tests (assignment_id, section_id, attempt_no) values ('e3000000-0000-4000-8000-000000000003', 'e2000000-0000-4000-8000-000000000011', 1)$$),
  ('test güncelle (puan)', $$update egitim_tests set score = 100, passed = true, submitted_at = now()$$),
  ('test sil', $$delete from egitim_tests$$),
  ('test sorusu ekle', $$insert into egitim_test_items (test_id, question_id, position, option_order) values ('e4000000-0000-4000-8000-000000000001', 'e2000000-0000-4000-8000-000000000033', 9, '["a"]')$$),
  ('test sorusu güncelle', $$update egitim_test_items set correct = true$$),
  ('test sorusu sil', $$delete from egitim_test_items$$);
select tests.as_user(tests.uid('staff'));
select tests.denied('personel: ' || ad, sql) from yaz;
select tests.as_user(tests.uid('supervisor'));
select tests.denied('mentor: ' || ad, sql) from yaz;
select tests.as_user(tests.uid('admin'));
select tests.denied('yönetici (tarayıcıdan): ' || ad, sql) from yaz;
select tests.as_anon();
select tests.denied('anon: ' || ad, sql) from yaz;
select tests.reset();
select tests.check('yazma denemeleri hiçbir şeyi değiştirmedi', (select count(*) from egitim_assignments), 6);

-- ===== Yardımcılar: egitim_alt_bolum_erisimi (postgres olarak) =====
select tests.reset();
create function pg_temp.erisim(a text, s text) returns text language sql as $$
  select egitim_alt_bolum_erisimi(a::uuid, s::uuid) $$;
grant execute on function pg_temp.erisim(text, text) to public;
select tests.check('olmayan atama: atama_yok', (select pg_temp.erisim('99999999-0000-4000-8000-000000000000', 'e2000000-0000-4000-8000-000000000021')), 'atama_yok');
select tests.check('olmayan alt bölüm: atama_yok', (select pg_temp.erisim('e3000000-0000-4000-8000-000000000001', '99999999-0000-4000-8000-000000000000')), 'atama_yok');
select tests.check('iptal edilmiş atama: atama_kapali', (select pg_temp.erisim('e3000000-0000-4000-8000-000000000006', 'e2000000-0000-4000-8000-000000000021')), 'atama_kapali');
select tests.check('bölümü açılmamış atama: kilitli_bolum', (select pg_temp.erisim('e3000000-0000-4000-8000-000000000001', 'e2000000-0000-4000-8000-000000000023')), 'kilitli_bolum');
select tests.check('başlangıcı ileride atama: kilitli_bolum', (select pg_temp.erisim('e3000000-0000-4000-8000-000000000002', 'e2000000-0000-4000-8000-000000000021')), 'kilitli_bolum');
select tests.check('yayınlanmamış bölümün dersi: kilitli_bolum (satır yok)', (select pg_temp.erisim('e3000000-0000-4000-8000-000000000001', 'e2000000-0000-4000-8000-000000000024')), 'kilitli_bolum');
select tests.check('ilk alt bölüm: ok', (select pg_temp.erisim('e3000000-0000-4000-8000-000000000003', 'e2000000-0000-4000-8000-000000000022')), 'ok'); -- A1 excluded olduğu için A2 de ilk zorunlu alt bölüm
select tests.check('tamamlanmış alt bölüm: ok', (select pg_temp.erisim('e3000000-0000-4000-8000-000000000001', 'e2000000-0000-4000-8000-000000000021')), 'ok');
select tests.check('öncekini bitirmiş kişide ikinci alt bölüm: ok', (select pg_temp.erisim('e3000000-0000-4000-8000-000000000001', 'e2000000-0000-4000-8000-000000000022')), 'ok');
select tests.check('excluded alt bölüm: excluded', (select pg_temp.erisim('e3000000-0000-4000-8000-000000000003', 'e2000000-0000-4000-8000-000000000021')), 'excluded');
select tests.check('tamamlanmış atamada onaylı bölümün dersi: ok', (select pg_temp.erisim('e3000000-0000-4000-8000-000000000005', 'e2000000-0000-4000-8000-000000000021')), 'ok');
select tests.check('tamamlanmış atamada onaysız bölümün dersi: atama_kapali', (select pg_temp.erisim('e3000000-0000-4000-8000-000000000005', 'e2000000-0000-4000-8000-000000000023')), 'atama_kapali');
-- Başka programın alt bölümü
insert into egitim_programs (id, user_group, name) values ('e2000000-0000-4000-8000-000000000002', 'supervisor', 'Başka program');
insert into egitim_sections (id, program_id, title, sort_order, published_at) values ('e2000000-0000-4000-8000-0000000000a1', 'e2000000-0000-4000-8000-000000000002', 'Başka', 1, now());
insert into egitim_subsections (id, section_id, title, sort_order) values ('e2000000-0000-4000-8000-0000000000a2', 'e2000000-0000-4000-8000-0000000000a1', 'Başka alt', 1);
select tests.check('atamanın programında olmayan alt bölüm: atama_yok', (select pg_temp.erisim('e3000000-0000-4000-8000-000000000001', 'e2000000-0000-4000-8000-0000000000a2')), 'atama_yok');
-- Sırada olmayan: A1'i bitirmemiş kişi (AS4: pasif kişi satırı yok); AS3'te A1 excluded olduğundan yeni bir kişi gerekir → AS4 (A1 için satır yok)
select tests.check('önceki alt bölüm bitmemiş: sirada_degil', (select pg_temp.erisim('e3000000-0000-4000-8000-000000000004', 'e2000000-0000-4000-8000-000000000022')), 'sirada_degil');
select tests.check('bitmemiş ilk alt bölüm: ok', (select pg_temp.erisim('e3000000-0000-4000-8000-000000000004', 'e2000000-0000-4000-8000-000000000021')), 'ok');
update egitim_subsections set archived_at = now() where id = 'e2000000-0000-4000-8000-000000000021';
select tests.check('arşivlenmiş alt bölüm: excluded', (select pg_temp.erisim('e3000000-0000-4000-8000-000000000004', 'e2000000-0000-4000-8000-000000000021')), 'excluded');
select tests.check('arşivli alt bölüm sırayı tıkamaz: A2 ok', (select pg_temp.erisim('e3000000-0000-4000-8000-000000000004', 'e2000000-0000-4000-8000-000000000022')), 'ok');
update egitim_subsections set archived_at = null where id = 'e2000000-0000-4000-8000-000000000021';

-- ===== Yardımcılar: egitim_bolum_acik, egitim_mentor_olabilir =====
select tests.check('bölüm açık (satır var, zaman geçti)', (select egitim_bolum_acik('e3000000-0000-4000-8000-000000000001', 'e2000000-0000-4000-8000-000000000011')), true);
select tests.check('bölüm kapalı (satır yok)', (select egitim_bolum_acik('e3000000-0000-4000-8000-000000000001', 'e2000000-0000-4000-8000-000000000012')), false);
select tests.check('bölüm kapalı (başlangıç ileride)', (select egitim_bolum_acik('e3000000-0000-4000-8000-000000000002', 'e2000000-0000-4000-8000-000000000011')), false);
select tests.check('süpervizör mentor olabilir', (select egitim_mentor_olabilir(tests.uid('supervisor'))), true);
select tests.check('shift leader mentor olabilir', (select egitim_mentor_olabilir(tests.uid2('sleader'))), true);
select tests.check('yönetici mentor olabilir', (select egitim_mentor_olabilir(tests.uid('admin'))), true);
select tests.check('manager mentor olabilir', (select egitim_mentor_olabilir(tests.uid('manager'))), true);
select tests.check('resepsiyonist mentor olamaz', (select egitim_mentor_olabilir(tests.uid('staff'))), false);
select tests.check('pasif süpervizör mentor olamaz', (select egitim_mentor_olabilir(tests.uid2('imentor'))), false);
select tests.check('olmayan kişi mentor olamaz', (select egitim_mentor_olabilir('99999999-0000-4000-8000-000000000000')), false);
select tests.check('boş kişi mentor olamaz', (select egitim_mentor_olabilir(null)), false);

-- ===== Yardımcılar: egitim_ders_gorebilir (çağıranın kendi atamaları üzerinden) =====
select tests.as_user(tests.uid('staff'));
select tests.check('personel açık dersi görebilir (A1)', (select egitim_ders_gorebilir('e2000000-0000-4000-8000-000000000021')), true);
select tests.check('personel sıradaki dersi görebilir (A2, A1 bitti)', (select egitim_ders_gorebilir('e2000000-0000-4000-8000-000000000022')), true);
select tests.check('personel kilitli bölümün dersini göremez (B1)', (select egitim_ders_gorebilir('e2000000-0000-4000-8000-000000000023')), false);
select tests.check('personel yayınlanmamış bölümün dersini göremez (C1)', (select egitim_ders_gorebilir('e2000000-0000-4000-8000-000000000024')), false);
select tests.check('personel başka programın dersini göremez', (select egitim_ders_gorebilir('e2000000-0000-4000-8000-0000000000a2')), false);
select tests.as_user(tests.uid2('staff3'));
select tests.check('excluded ders görünmez', (select egitim_ders_gorebilir('e2000000-0000-4000-8000-000000000021')), false);
select tests.check('excluded sonrası ilk zorunlu ders görünür', (select egitim_ders_gorebilir('e2000000-0000-4000-8000-000000000022')), true);
select tests.as_user(tests.uid2('staff2'));
select tests.check('başlangıcı ileride olan kişi dersi göremez', (select egitim_ders_gorebilir('e2000000-0000-4000-8000-000000000021')), false);
select tests.as_user(tests.uid2('bellboy'));
select tests.check('tamamlanmış atamada onaylı bölümün dersi görünür', (select egitim_ders_gorebilir('e2000000-0000-4000-8000-000000000021')), true);
select tests.check('tamamlanmış atamada onaysız bölümün dersi görünmez', (select egitim_ders_gorebilir('e2000000-0000-4000-8000-000000000023')), false);
select tests.as_user(tests.uid('supervisor'));
select tests.check('ataması olmayan mentor dersi göremez', (select egitim_ders_gorebilir('e2000000-0000-4000-8000-000000000021')), false);
select tests.as_user(tests.uid2('istaff'));
select tests.check('pasif kişi dersi göremez', (select egitim_ders_gorebilir('e2000000-0000-4000-8000-000000000021')), false);
select tests.as_anon();
select tests.denied('anon egitim_ders_gorebilir çağıramaz', $$select egitim_ders_gorebilir('e2000000-0000-4000-8000-000000000021')$$);

-- ===== İç yardımcılar tarayıcı rollerine kapalı =====
select tests.as_user(tests.uid('admin'));
select tests.denied('yönetici egitim_alt_bolum_erisimi çağıramaz (iç)', $$select egitim_alt_bolum_erisimi('e3000000-0000-4000-8000-000000000001', 'e2000000-0000-4000-8000-000000000021')$$);
select tests.denied('yönetici egitim_bolum_acik çağıramaz (iç)', $$select egitim_bolum_acik('e3000000-0000-4000-8000-000000000001', 'e2000000-0000-4000-8000-000000000011')$$);
select tests.denied('yönetici egitim_mentor_olabilir çağıramaz (iç)', $$select egitim_mentor_olabilir(tests.uid('supervisor'))$$);

-- ===== egitim_mentor_gorebilir (çağıran atamadaki mentor, yedek veya editor) =====
select tests.as_user(tests.uid('supervisor'));
select tests.check('mentor kendi personelinin atamasını görebilir', (select egitim_mentor_gorebilir('e3000000-0000-4000-8000-000000000001')), true);
select tests.check('mentor başkasının atamasını göremez', (select egitim_mentor_gorebilir('e3000000-0000-4000-8000-000000000002')), false);
select tests.as_user(tests.uid2('sleader'));
select tests.check('yedek mentor görebilir', (select egitim_mentor_gorebilir('e3000000-0000-4000-8000-000000000001')), true);
select tests.as_user(tests.uid('staff'));
select tests.check('personel kendi atamasında mentor sayılmaz', (select egitim_mentor_gorebilir('e3000000-0000-4000-8000-000000000001')), false);
select tests.as_user(tests.uid('admin'));
select tests.check('editor her atamayı görebilir', (select egitim_mentor_gorebilir('e3000000-0000-4000-8000-000000000002')), true);
select tests.as_user(tests.uid2('imentor'));
select tests.check('pasif mentor göremez', (select egitim_mentor_gorebilir('e3000000-0000-4000-8000-000000000004')), false);
select tests.as_user(tests.uid('inactive'));
select tests.check('pasif yönetici göremez', (select egitim_mentor_gorebilir('e3000000-0000-4000-8000-000000000002')), false);

-- ===== Mentor grubunu kaybederse (terfi / görev değişikliği) personelini görmeye devam etmez =====
select tests.reset();
update profiles set user_group = 'receptionist', role = 'receptionist' where id = tests.uid2('super2');
select tests.as_user(tests.uid2('super2'));
select tests.check('mentörlük grubundan çıkan eski mentor atamayı okuyamaz', (select count(*) from egitim_assignments), 0);
select tests.check('mentörlük grubundan çıkan eski mentor egitim_mentor_gorebilir false', (select egitim_mentor_gorebilir('e3000000-0000-4000-8000-000000000002')), false);
select tests.reset();
update profiles set user_group = 'supervisor', role = 'supervisor' where id = tests.uid2('super2');

-- ===== Denetim: içeriksiz =====
select tests.reset();
update egitim_assignments set mentor_id = tests.uid2('super2') where id = 'e3000000-0000-4000-8000-000000000003';
select tests.check('atama değişikliği denetlenir', (select count(*) from audit_log where table_name = 'egitim_assignments' and action = 'UPDATE'), 1);
select tests.check('atama denetim etiketi kişinin adı', (select label from audit_log where table_name = 'egitim_assignments' and action = 'UPDATE'), 'Resepsiyonist Üç');
select tests.check('atama denetimi yalnızca değişen alanı yazar', (select (details ? 'mentor_id')::text || '/' || (details ? 'program_id')::text from audit_log where table_name = 'egitim_assignments' and action = 'UPDATE'), 'true/false');
update egitim_section_progress set test_passed_at = now() where assignment_id = 'e3000000-0000-4000-8000-000000000003';
select tests.check('bölüm ilerlemesi değişikliği denetlenir', (select count(*) from audit_log where table_name = 'egitim_section_progress' and action = 'UPDATE'), 1);
select tests.check('bölüm ilerlemesi etiketi kişi ve bölüm', (select label from audit_log where table_name = 'egitim_section_progress' and action = 'UPDATE'), 'Resepsiyonist Üç › Bölüm A');
-- Cevaplar, testler ve alt bölüm ilerlemesi hiç denetlenmez; denetim kaydında cevap veya puan alanı bulunmaz
select tests.check('cevap, test ve alt bölüm ilerlemesi denetlenmez', (select count(*) from audit_log where table_name in ('egitim_answers', 'egitim_tests', 'egitim_test_items', 'egitim_subsection_progress')), 0);
select tests.check('denetim kayıtlarında puan, cevap veya soru alanı yok', (select count(*) from audit_log where table_name in ('egitim_assignments', 'egitim_section_progress') and (details::text ~* 'score|correct|option|question|puan')), 0);
