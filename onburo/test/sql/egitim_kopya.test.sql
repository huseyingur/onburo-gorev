-- Eğitim: egitim_program_kopyala — bir pozisyonun YAYINLANMIŞ içeriğini başka pozisyonun taslaklarına yeni kimliklerle kopyalar.
select tests.reset();

-- ===== Kaynak: Resepsiyonist programı (postgres olarak) =====
insert into egitim_programs (id, user_group, name) values ('e3000000-0000-4000-8000-000000000001', 'receptionist', 'Kaynak program');
insert into egitim_sections (id, program_id, title, sort_order, target_days, test_size, published_at) values
  ('e3000000-0000-4000-8000-0000000000a1', 'e3000000-0000-4000-8000-000000000001', 'A bölümü', 1, 4, 11, now()),
  ('e3000000-0000-4000-8000-0000000000b1', 'e3000000-0000-4000-8000-000000000001', 'B bölümü (yayınsız)', 2, 7, 10, null),
  ('e3000000-0000-4000-8000-0000000000c1', 'e3000000-0000-4000-8000-000000000001', 'C bölümü', 3, 9, 15, now()),
  ('e3000000-0000-4000-8000-0000000000d1', 'e3000000-0000-4000-8000-000000000001', 'D bölümü (arşivli)', 4, 7, 10, now());
update egitim_sections set archived_at = now() where id = 'e3000000-0000-4000-8000-0000000000d1';
insert into egitim_subsections (id, section_id, title, sort_order, blocks) values
  ('e3000000-0000-4000-8000-0000000000a2', 'e3000000-0000-4000-8000-0000000000a1', 'A ikinci', 2, '[{"type":"text","text":"A ikinci metin"}]'),
  ('e3000000-0000-4000-8000-0000000000a3', 'e3000000-0000-4000-8000-0000000000a1', 'A birinci', 1, '[{"type":"text","text":"A birinci metin"},{"type":"image","path":"aaaa1111-0000-4000-8000-00000000000a.jpg","caption":"Foto"}]'),
  ('e3000000-0000-4000-8000-0000000000a4', 'e3000000-0000-4000-8000-0000000000a1', 'A arşivli', 3, '[{"type":"text","text":"arşivli"}]'),
  ('e3000000-0000-4000-8000-0000000000c2', 'e3000000-0000-4000-8000-0000000000c1', 'C tek', 1, '[{"type":"steps","items":["bir","iki"]}]');
update egitim_subsections set archived_at = now() where id = 'e3000000-0000-4000-8000-0000000000a4';
insert into egitim_questions (id, subsection_id, body, options, correct_option, test_only, sort_order) values
  ('e3000000-0000-4000-8000-0000000000a5', 'e3000000-0000-4000-8000-0000000000a3', 'A1 soru 2', '[{"id":"a","text":"x"},{"id":"b","text":"y"}]', 'b', false, 2),
  ('e3000000-0000-4000-8000-0000000000a6', 'e3000000-0000-4000-8000-0000000000a3', 'A1 soru 1 (yalnızca testte)', '[{"id":"p","text":"x"},{"id":"q","text":"y"},{"id":"r","text":"z"}]', 'p', true, 1),
  ('e3000000-0000-4000-8000-0000000000a7', 'e3000000-0000-4000-8000-0000000000a3', 'A1 arşivli soru', '[{"id":"a","text":"x"},{"id":"b","text":"y"}]', 'a', false, 3),
  ('e3000000-0000-4000-8000-0000000000a8', 'e3000000-0000-4000-8000-0000000000a2', 'A2 soru', '[{"id":"a","text":"x"},{"id":"b","text":"y"}]', 'a', false, 1),
  ('e3000000-0000-4000-8000-0000000000c3', 'e3000000-0000-4000-8000-0000000000c2', 'C soru', '[{"id":"a","text":"x"},{"id":"b","text":"y"}]', 'a', false, 1);
update egitim_questions set archived_at = now() where id = 'e3000000-0000-4000-8000-0000000000a7';
-- Yayınlanmamış B bölümünün açık taslağı kopyalanmamalı
insert into egitim_drafts (section_id, body) values ('e3000000-0000-4000-8000-0000000000b1', '{"title":"B taslağı gizli","target_days":7,"test_size":10,"subsections":[]}');
-- A bölümünün açık taslağı (canlıdan farklı): kopya canlıdan yapılır, taslaktan değil
insert into egitim_drafts (section_id, body) values ('e3000000-0000-4000-8000-0000000000a1', '{"title":"A taslak başlığı","target_days":4,"test_size":11,"subsections":[]}');

-- Diğer pozisyonlar için hazırlık
insert into egitim_programs (id, user_group) values ('e3000000-0000-4000-8000-000000000002', 'bellboy');            -- boş hedef (bölümsüz)
insert into egitim_programs (id, user_group) values ('e3000000-0000-4000-8000-000000000003', 'buggy');              -- yalnızca arşivli bölümlü hedef
insert into egitim_sections (id, program_id, title, sort_order, archived_at) values ('e3000000-0000-4000-8000-0000000000e1', 'e3000000-0000-4000-8000-000000000003', 'Eski arşivli', 1, now());
insert into egitim_programs (id, user_group) values ('e3000000-0000-4000-8000-000000000004', 'rezidans');           -- yayınlanmış bölümü olmayan kaynak
insert into egitim_sections (program_id, title, sort_order) values ('e3000000-0000-4000-8000-000000000004', 'Yalnız yayınsız', 1);
insert into egitim_programs (id, user_group) values ('e3000000-0000-4000-8000-000000000005', 'bellcaptain');        -- dolu hedef
insert into egitim_sections (program_id, title, sort_order) values ('e3000000-0000-4000-8000-000000000005', 'Dolu hedefin bölümü', 1);

-- ===== Yetki =====
create temp table fn (name text, sql text);
grant select on fn to public;
insert into fn values ('egitim_program_kopyala', $$select egitim_program_kopyala('receptionist', 'santralist')$$);
select tests.as_user(tests.uid('staff'));
select tests.denied('personel kopyalayamaz', sql) from fn;
select tests.as_user(tests.uid('supervisor'));
select tests.denied('süpervizör kopyalayamaz', sql) from fn;
select tests.as_user(tests.uid('inactive'));
select tests.denied('pasif yönetici kopyalayamaz', sql) from fn;
select tests.as_anon();
select tests.denied('anon kopyalayamaz', sql) from fn;
select tests.reset();
select tests.check('yetkisiz çağrılar hiçbir program eklemedi', (select count(*) from egitim_programs), 5);

-- ===== Hatalı kopyalar (hiçbir şey eklenmez) =====
select tests.as_user(tests.uid('admin'));
select tests.fails('aynı pozisyondan aynı pozisyona kopyalanamaz', $$select egitim_program_kopyala('receptionist', 'receptionist')$$, 'P0001');
select tests.fails('kaynak programı olmayan pozisyondan kopyalanamaz', $$select egitim_program_kopyala('santralist', 'supervisor')$$, 'P0001');
select tests.fails('yayınlanmış bölümü olmayan kaynak kopyalanamaz', $$select egitim_program_kopyala('rezidans', 'santralist')$$, 'P0001');
select tests.fails('hedef pozisyon geçersizse hata (trainee)', $$select egitim_program_kopyala('receptionist', 'trainee')$$, 'P0001');
select tests.fails('hedef pozisyon geçersizse hata (admin)', $$select egitim_program_kopyala('receptionist', 'admin')$$, 'P0001');
select tests.fails('null hedef reddedilir', $$select egitim_program_kopyala('receptionist', null)$$, 'P0001');
select tests.fails('null kaynak reddedilir', $$select egitim_program_kopyala(null, 'santralist')$$, 'P0001');
select tests.fails('dolu hedefe kopyalanamaz (üzerine yazma yok)', $$select egitim_program_kopyala('receptionist', 'bellcaptain')$$, 'P0001');
select tests.check('hatalı kopyalar program eklemedi', (select count(*) from egitim_programs), 5);
select tests.check('dolu hedefin bölümü aynen duruyor', (select count(*) from egitim_sections where program_id = 'e3000000-0000-4000-8000-000000000005'), 1);

-- ===== Hedefte program yok: kurulur =====
create temp table c1 as select egitim_program_kopyala('receptionist', 'santralist') as p;
select tests.check('hedef program kurulur', (select count(*) from egitim_programs where id = (select p from c1) and user_group = 'santralist' and archived_at is null), 1);
select tests.check('yalnızca yayınlanmış ve arşivsiz bölümler kopyalanır (2)', (select count(*) from egitim_sections where program_id = (select p from c1)), 2);
select tests.check('bölümler aynı sırada, 1 ve 2 numaralı', (select string_agg(title || ':' || sort_order, ',' order by sort_order) from egitim_sections where program_id = (select p from c1)), 'A bölümü:1,C bölümü:2');
select tests.check('hedef gün ve test sayısı kopyalanır', (select string_agg(target_days || '/' || test_size, ',' order by sort_order) from egitim_sections where program_id = (select p from c1)), '4/11,9/15');
select tests.check('kopyalar yayınlanmamıştır', (select count(*) from egitim_sections where program_id = (select p from c1) and published_at is null), 2);
select tests.check('bölüm kimlikleri yenidir', (select count(*) from egitim_sections where program_id = (select p from c1) and id::text like 'e3000000-%'), 0);
select tests.check('her kopya bölümün taslağı var', (select count(*) from egitim_drafts d join egitim_sections s on s.id = d.section_id where s.program_id = (select p from c1)), 2);
select tests.check('taslaklar canlı içerikten kurulur (taslak başlığından değil)', (select body ->> 'title' from egitim_drafts d join egitim_sections s on s.id = d.section_id where s.program_id = (select p from c1) and s.title = 'A bölümü'), 'A bölümü');
select tests.check('A taslağında 2 canlı alt bölüm, sıralı (arşivli yok)', (select string_agg(x ->> 'title', ',' order by o) from egitim_drafts d join egitim_sections s on s.id = d.section_id, jsonb_array_elements(d.body -> 'subsections') with ordinality t(x, o) where s.program_id = (select p from c1) and s.title = 'A bölümü'), 'A birinci,A ikinci');
select tests.check('birinci alt bölümde 2 canlı soru (arşivli yok), sıralı', (select string_agg(q ->> 'text', ',' order by qo) from egitim_drafts d join egitim_sections s on s.id = d.section_id, jsonb_array_elements(d.body -> 'subsections' -> 0 -> 'questions') with ordinality t(q, qo) where s.program_id = (select p from c1) and s.title = 'A bölümü'), 'A1 soru 1 (yalnızca testte),A1 soru 2');
select tests.check('soru alanları kopyalanır (doğru cevap, yalnızca testte, seçenekler)', (select (q ->> 'correct') = 'p' and (q ->> 'test_only')::boolean and jsonb_array_length(q -> 'options') = 3 from egitim_drafts d join egitim_sections s on s.id = d.section_id, jsonb_array_elements(d.body -> 'subsections' -> 0 -> 'questions') q where s.program_id = (select p from c1) and s.title = 'A bölümü' and (q ->> 'text') like 'A1 soru 1%'), true);
select tests.check('fotoğraf yolu paylaşılır (aynı dosya)', (select d.body -> 'subsections' -> 0 -> 'blocks' -> 1 ->> 'path' = 'aaaa1111-0000-4000-8000-00000000000a.jpg' from egitim_drafts d join egitim_sections s on s.id = d.section_id where s.program_id = (select p from c1) and s.title = 'A bölümü'), true);
select tests.check('alt bölüm ve soru kimlikleri yeniden üretilir (kaynakla ortak kimlik yok)', (select count(*) from egitim_drafts d join egitim_sections s on s.id = d.section_id, jsonb_array_elements(d.body -> 'subsections') x
    where s.program_id = (select p from c1) and ((x ->> 'id')::uuid in (select id from egitim_subsections) or exists (select 1 from jsonb_array_elements(x -> 'questions') q where (q ->> 'id')::uuid in (select id from egitim_questions)))), 0);
select tests.check('kopya taslaklarındaki tüm kimlikler birbirinden farklı', (select count(*) = count(distinct id) from (
    select x ->> 'id' as id from egitim_drafts d, jsonb_array_elements(d.body -> 'subsections') x
    union all select q ->> 'id' from egitim_drafts d, jsonb_array_elements(d.body -> 'subsections') x, jsonb_array_elements(x -> 'questions') q) ids), true);
select tests.check('kopya taslaklar canlı tablolara yazılmaz', (select count(*) from egitim_subsections where section_id in (select id from egitim_sections where program_id = (select p from c1))), 0);
select tests.check('yayınlanmamış B bölümü kopyalanmadı', (select count(*) from egitim_sections where program_id = (select p from c1) and title like 'B %'), 0);
select tests.check('B taslağının içeriği kopyaya sızmadı', (select count(*) from egitim_drafts where body::text like '%B taslağı gizli%' and section_id in (select id from egitim_sections where program_id = (select p from c1))), 0);
select tests.check('kaynak değişmedi (bölüm sayısı)', (select count(*) from egitim_sections where program_id = 'e3000000-0000-4000-8000-000000000001'), 4);
select tests.check('kaynak değişmedi (açık taslaklar)', (select count(*) from egitim_drafts where section_id in (select id from egitim_sections where program_id = 'e3000000-0000-4000-8000-000000000001')), 2);
select tests.check('kopyadan sonra kaynak alt bölüm sayısı aynı', (select count(*) from egitim_subsections where section_id in (select id from egitim_sections where program_id = 'e3000000-0000-4000-8000-000000000001')), 4);
-- Kopya yayınlanabilir hâle gelir (içerik geçerli olduğu için havuz dışında eksik yok); egitim_valid_taslak zaten tabloya girerken sınandı
select tests.fails('aynı hedefe ikinci kopya reddedilir (artık dolu)', $$select egitim_program_kopyala('receptionist', 'santralist')$$, 'P0001');
select tests.check('ikinci kopya denemesi bölüm eklemedi', (select count(*) from egitim_sections where program_id = (select p from c1)), 2);

-- ===== Boş hedef, arşivli bölümlü hedef =====
select tests.as_user(tests.uid('manager'));
select tests.check('bölümsüz mevcut program hedef olur (aynı program kimliği)', egitim_program_kopyala('receptionist', 'bellboy') = 'e3000000-0000-4000-8000-000000000002', true);
select tests.check('bölümsüz hedefe 2 bölüm eklenir', (select count(*) from egitim_sections where program_id = 'e3000000-0000-4000-8000-000000000002'), 2);
select tests.check('yalnızca arşivli bölümlü hedef kabul edilir', egitim_program_kopyala('receptionist', 'buggy') = 'e3000000-0000-4000-8000-000000000003', true);
select tests.check('arşivli bölümlü hedefte yeni bölümler sıra 1 ve 2 ile gelir', (select string_agg(title || ':' || sort_order, ',' order by sort_order, title) from egitim_sections where program_id = 'e3000000-0000-4000-8000-000000000003' and archived_at is null), 'A bölümü:1,C bölümü:2');
select tests.check('arşivli eski bölüm arşivli kalır', (select archived_at is not null from egitim_sections where id = 'e3000000-0000-4000-8000-0000000000e1'), true);

-- ===== Denetim: içerik yazılmaz =====
select tests.reset();
select tests.check('kopya program ve bölüm denetim satırı yazar', (select count(*) from audit_log where table_name in ('egitim_programs', 'egitim_sections') and action = 'INSERT') > 0, true);
select tests.check('denetimde ders metni yok', (select count(*) from audit_log where details::text like '%birinci metin%' or details::text like '%A ikinci metin%'), 0);
select tests.reset();
