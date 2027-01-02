-- Eğitim Aşama 4 (v88), şema: egitim_assignments.kind / section_id / reason, egitim_sections.repeat_months, egitim_tekrar_isaretleri
\i test/sql/egitim_kurulum.inc.sql

-- ===== Varsayılan: kind verilmezse 'program' =====
insert into egitim_assignments (id, profile_id, program_id, start_date)
  values ('e9000000-0000-4000-8000-000000000001', tests.uid('staff'), 'e2000000-0000-4000-8000-000000000001', tests.bugun());
select tests.check('kind verilmezse program olur',
  (select kind || '/' || coalesce(section_id::text, '-') || '/' || coalesce(reason, '-') from egitim_assignments where id = 'e9000000-0000-4000-8000-000000000001'),
  'program/-/-');

-- ===== Alan kuralları (23514) =====
select tests.fails('tekrar: bölüm yoksa reddedilir',
  $q$insert into egitim_assignments (profile_id, program_id, start_date, kind, reason)
     values (tests.uid2('staff2'), 'e2000000-0000-4000-8000-000000000001', tests.bugun(), 'tekrar', 'periyot')$q$, '23514');
select tests.fails('tekrar: neden yoksa reddedilir',
  $q$insert into egitim_assignments (profile_id, program_id, start_date, kind, section_id)
     values (tests.uid2('staff2'), 'e2000000-0000-4000-8000-000000000001', tests.bugun(), 'tekrar', 'e2000000-0000-4000-8000-000000000011')$q$, '23514');
select tests.fails('tekrar: bilinmeyen neden reddedilir',
  $q$insert into egitim_assignments (profile_id, program_id, start_date, kind, section_id, reason)
     values (tests.uid2('staff2'), 'e2000000-0000-4000-8000-000000000001', tests.bugun(), 'tekrar', 'e2000000-0000-4000-8000-000000000011', 'baska')$q$, '23514');
select tests.fails('tekrar: mentor dolu olamaz',
  $q$insert into egitim_assignments (profile_id, program_id, start_date, kind, section_id, reason, mentor_id)
     values (tests.uid2('staff2'), 'e2000000-0000-4000-8000-000000000001', tests.bugun(), 'tekrar', 'e2000000-0000-4000-8000-000000000011', 'periyot', tests.uid('supervisor'))$q$, '23514');
select tests.fails('program: bölüm dolu olamaz',
  $q$insert into egitim_assignments (profile_id, program_id, start_date, kind, section_id)
     values (tests.uid2('staff2'), 'e2000000-0000-4000-8000-000000000001', tests.bugun(), 'program', 'e2000000-0000-4000-8000-000000000011')$q$, '23514');
select tests.fails('program: neden dolu olamaz',
  $q$insert into egitim_assignments (profile_id, program_id, start_date, kind, reason)
     values (tests.uid2('staff2'), 'e2000000-0000-4000-8000-000000000001', tests.bugun(), 'program', 'periyot')$q$, '23514');
select tests.fails('bilinmeyen tür reddedilir',
  $q$insert into egitim_assignments (profile_id, program_id, start_date, kind)
     values (tests.uid2('staff2'), 'e2000000-0000-4000-8000-000000000001', tests.bugun(), 'x')$q$, '23514');

-- ===== Tekillik: açık program başka, açık tekrar başka =====
select tests.fails('aynı kişiye ikinci açık program (eski kural sürer)',
  $q$insert into egitim_assignments (profile_id, program_id, start_date)
     values (tests.uid('staff'), 'e2000000-0000-4000-8000-000000000001', tests.bugun())$q$, '23505');
insert into egitim_assignments (id, profile_id, program_id, start_date, kind, section_id, reason)
  values ('e9000000-0000-4000-8000-000000000002', tests.uid('staff'), 'e2000000-0000-4000-8000-000000000001', tests.bugun(), 'tekrar', 'e2000000-0000-4000-8000-000000000011', 'periyot');
select tests.check('açık program varken açık tekrar serbest',
  (select count(*) from egitim_assignments where profile_id = tests.uid('staff') and closed_at is null), 2);
select tests.fails('aynı kişi ve bölüm için ikinci açık tekrar',
  $q$insert into egitim_assignments (profile_id, program_id, start_date, kind, section_id, reason)
     values (tests.uid('staff'), 'e2000000-0000-4000-8000-000000000001', tests.bugun(), 'tekrar', 'e2000000-0000-4000-8000-000000000011', 'okunmali')$q$, '23505');
insert into egitim_assignments (id, profile_id, program_id, start_date, kind, section_id, reason)
  values ('e9000000-0000-4000-8000-000000000003', tests.uid('staff'), 'e2000000-0000-4000-8000-000000000001', tests.bugun(), 'tekrar', 'e2000000-0000-4000-8000-000000000012', 'periyot');
select tests.check('farklı bölümler için iki açık tekrar serbest',
  (select count(*) from egitim_assignments where profile_id = tests.uid('staff') and kind = 'tekrar' and closed_at is null), 2);
update egitim_assignments set closed_at = now(), closed_reason = 'tamamlandi' where id = 'e9000000-0000-4000-8000-000000000002';
insert into egitim_assignments (id, profile_id, program_id, start_date, kind, section_id, reason)
  values ('e9000000-0000-4000-8000-000000000004', tests.uid('staff'), 'e2000000-0000-4000-8000-000000000001', tests.bugun(), 'tekrar', 'e2000000-0000-4000-8000-000000000011', 'periyot');
select tests.check('kapalı tekrardan sonra aynı bölüm için yeni açık tekrar serbest',
  (select count(*) from egitim_assignments where profile_id = tests.uid('staff') and kind = 'tekrar' and section_id = 'e2000000-0000-4000-8000-000000000011'), 2);

-- ===== egitim_sections.repeat_months =====
select tests.fails('repeat_months 0 reddedilir', $q$update egitim_sections set repeat_months = 0 where id = 'e2000000-0000-4000-8000-000000000011'$q$, '23514');
select tests.fails('repeat_months 61 reddedilir', $q$update egitim_sections set repeat_months = 61 where id = 'e2000000-0000-4000-8000-000000000011'$q$, '23514');
update egitim_sections set repeat_months = 1 where id = 'e2000000-0000-4000-8000-000000000011';
update egitim_sections set repeat_months = 60 where id = 'e2000000-0000-4000-8000-000000000011';
select tests.check('repeat_months varsayılan boş', (select repeat_months is null from egitim_sections where id = 'e2000000-0000-4000-8000-000000000012'), true);
update egitim_sections set repeat_months = 12 where id = 'e2000000-0000-4000-8000-000000000011';
select tests.check('repeat_months değişikliği denetim kaydına yazılır',
  (select count(*) from audit_log where table_name = 'egitim_sections' and action = 'UPDATE' and row_id = 'e2000000-0000-4000-8000-000000000011' and details ? 'repeat_months'), 3);
update egitim_sections set repeat_months = null where id = 'e2000000-0000-4000-8000-000000000011';

-- ===== egitim_tekrar_isaretleri =====
select tests.fails('işaret: boş not reddedilir',
  $q$insert into egitim_tekrar_isaretleri (section_id, marked_by, note, due_on)
     values ('e2000000-0000-4000-8000-000000000011', tests.uid('admin'), '', tests.bugun())$q$, '23514');
select tests.fails('işaret: 301 karakterlik not reddedilir',
  $q$insert into egitim_tekrar_isaretleri (section_id, marked_by, note, due_on)
     values ('e2000000-0000-4000-8000-000000000011', tests.uid('admin'), repeat('a', 301), tests.bugun())$q$, '23514');
select tests.fails('işaret: iptal zamanı ve iptal eden birlikte olmalı',
  $q$insert into egitim_tekrar_isaretleri (section_id, marked_by, note, due_on, cancelled_at)
     values ('e2000000-0000-4000-8000-000000000011', tests.uid('admin'), 'not', tests.bugun(), now())$q$, '23514');
insert into egitim_tekrar_isaretleri (id, section_id, marked_by, note, due_on)
  values ('e9100000-0000-4000-8000-000000000001', 'e2000000-0000-4000-8000-000000000011', tests.uid('admin'), repeat('a', 300), tests.bugun() + 5);
select tests.check('işaret: 300 karakterlik not kabul edilir',
  (select char_length(note) from egitim_tekrar_isaretleri where id = 'e9100000-0000-4000-8000-000000000001'), 300);

-- Okuma: yalnızca Yönetici ve Manager
select tests.as_user(tests.uid('admin'));
select tests.check('işaret: Yönetici okur', (select count(*) from egitim_tekrar_isaretleri), 1);
select tests.reset(); select tests.as_user(tests.uid('manager'));
select tests.check('işaret: Manager okur', (select count(*) from egitim_tekrar_isaretleri), 1);
select tests.reset(); select tests.as_user(tests.uid('supervisor'));
select tests.check('işaret: süpervizör göremez', (select count(*) from egitim_tekrar_isaretleri), 0);
select tests.reset(); select tests.as_user(tests.uid('staff'));
select tests.check('işaret: resepsiyonist göremez', (select count(*) from egitim_tekrar_isaretleri), 0);
select tests.denied('işaret: tarayıcıdan insert yok (resepsiyonist)',
  $q$insert into egitim_tekrar_isaretleri (section_id, marked_by, note, due_on) values ('e2000000-0000-4000-8000-000000000011', tests.uid('staff'), 'x', tests.bugun())$q$);
select tests.reset(); select tests.as_user(tests.uid('admin'));
select tests.denied('işaret: tarayıcıdan insert yok (Yönetici)',
  $q$insert into egitim_tekrar_isaretleri (section_id, marked_by, note, due_on) values ('e2000000-0000-4000-8000-000000000011', tests.uid('admin'), 'x', tests.bugun())$q$);
select tests.denied('işaret: tarayıcıdan update yok (Yönetici)', $q$update egitim_tekrar_isaretleri set note = 'y'$q$);
select tests.denied('işaret: tarayıcıdan delete yok (Yönetici)', $q$delete from egitim_tekrar_isaretleri$q$);
select tests.reset(); select tests.as_anon();
select tests.denied('işaret: anon okuyamaz', $q$select count(*) from egitim_tekrar_isaretleri$q$);
select tests.reset();

-- Açık yetkiler ve RLS
select tests.check('işaret tablosunda RLS açık', (select relrowsecurity from pg_class where oid = 'public.egitim_tekrar_isaretleri'::regclass), true);
select tests.check('authenticated yazamaz', has_table_privilege('authenticated', 'public.egitim_tekrar_isaretleri', 'insert, update, delete'), false);
select tests.check('authenticated okuyabilir (RLS süzer)', has_table_privilege('authenticated', 'public.egitim_tekrar_isaretleri', 'select'), true);
select tests.check('anon hiçbir şey yapamaz', has_table_privilege('anon', 'public.egitim_tekrar_isaretleri', 'select, insert, update, delete'), false);
select tests.check('service_role tam yetkili', has_table_privilege('service_role', 'public.egitim_tekrar_isaretleri', 'select') and has_table_privilege('service_role', 'public.egitim_tekrar_isaretleri', 'insert') and has_table_privilege('service_role', 'public.egitim_tekrar_isaretleri', 'update') and has_table_privilege('service_role', 'public.egitim_tekrar_isaretleri', 'delete'), true);
