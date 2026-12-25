-- Eğitim (içerik): tablolar, doğrulayıcılar, RLS, sütun yetkileri, taslak damgası ve içeriksiz denetim.
-- Personel ve süpervizör beş içerik tablosunu da okuyamaz (doğru cevaplar orada); hiçbir rol tarayıcıdan içerik tablolarına yazamaz.
select tests.reset();

-- ===== Kurulum (postgres olarak; RLS atlanır) =====
insert into egitim_programs (id, user_group, name) values
  ('e0000000-0000-4000-8000-000000000001', 'receptionist', 'Resepsiyonist programı');
insert into egitim_sections (id, program_id, title, sort_order) values
  ('e0000000-0000-4000-8000-000000000011', 'e0000000-0000-4000-8000-000000000001', 'Birinci bölüm', 1);
insert into egitim_subsections (id, section_id, title, sort_order, blocks) values
  ('e0000000-0000-4000-8000-000000000021', 'e0000000-0000-4000-8000-000000000011', 'Alt bölüm', 1, '[{"type":"text","text":"gizli ders metni"}]');
insert into egitim_questions (id, subsection_id, body, options, correct_option, sort_order) values
  ('e0000000-0000-4000-8000-000000000031', 'e0000000-0000-4000-8000-000000000021', 'gizli soru metni',
   '[{"id":"a","text":"Doğru şık"},{"id":"b","text":"Yanlış şık"}]', 'a', 1);
insert into egitim_drafts (section_id, body) values
  ('e0000000-0000-4000-8000-000000000011', '{"title":"Birinci bölüm","target_days":7,"test_size":10,"subsections":[]}');

-- ===== Okuma =====
select tests.as_user(tests.uid('staff'));
select tests.check('personel egitim_programs okuyamaz', (select count(*) from egitim_programs), 0);
select tests.check('personel egitim_sections okuyamaz', (select count(*) from egitim_sections), 0);
select tests.check('personel egitim_subsections okuyamaz', (select count(*) from egitim_subsections), 0);
select tests.check('personel egitim_questions okuyamaz', (select count(*) from egitim_questions), 0);
select tests.check('personel egitim_drafts okuyamaz', (select count(*) from egitim_drafts), 0);
select tests.as_user(tests.uid('supervisor'));
select tests.check('süpervizör egitim_programs okuyamaz', (select count(*) from egitim_programs), 0);
select tests.check('süpervizör egitim_sections okuyamaz', (select count(*) from egitim_sections), 0);
select tests.check('süpervizör egitim_subsections okuyamaz', (select count(*) from egitim_subsections), 0);
select tests.check('süpervizör egitim_questions okuyamaz', (select count(*) from egitim_questions), 0);
select tests.check('süpervizör egitim_drafts okuyamaz', (select count(*) from egitim_drafts), 0);
select tests.as_user(tests.uid('inactive'));
select tests.check('pasif yönetici egitim_questions okuyamaz', (select count(*) from egitim_questions), 0);
select tests.check('pasif yönetici egitim_drafts okuyamaz', (select count(*) from egitim_drafts), 0);
select tests.as_anon();
select tests.denied('anon egitim_programs okuyamaz', 'select count(*) from egitim_programs');
select tests.denied('anon egitim_sections okuyamaz', 'select count(*) from egitim_sections');
select tests.denied('anon egitim_subsections okuyamaz', 'select count(*) from egitim_subsections');
select tests.denied('anon egitim_questions okuyamaz', 'select count(*) from egitim_questions');
select tests.denied('anon egitim_drafts okuyamaz', 'select count(*) from egitim_drafts');
select tests.as_user(tests.uid('admin'));
select tests.check('yönetici programları okur', (select count(*) from egitim_programs), 1);
select tests.check('yönetici bölümleri okur', (select count(*) from egitim_sections), 1);
select tests.check('yönetici alt bölümleri okur', (select count(*) from egitim_subsections), 1);
select tests.check('yönetici soruları okur', (select count(*) from egitim_questions), 1);
select tests.check('yönetici taslakları okur', (select count(*) from egitim_drafts), 1);
select tests.as_user(tests.uid('manager'));
select tests.check('manager programları okur', (select count(*) from egitim_programs), 1);
select tests.check('manager soruları okur', (select count(*) from egitim_questions), 1);
select tests.check('manager taslakları okur', (select count(*) from egitim_drafts), 1);

-- ===== Yazma: tarayıcıdan içerik tablolarına hiç yazılamaz (yönetici dahil) =====
select tests.as_user(tests.uid('admin'));
select tests.denied('yönetici egitim_programs insert edemez', $$insert into egitim_programs (user_group) values ('santralist')$$);
select tests.denied('yönetici egitim_programs update edemez', $$update egitim_programs set name = 'x'$$);
select tests.denied('yönetici egitim_programs silemez', $$delete from egitim_programs$$);
select tests.denied('yönetici egitim_sections insert edemez', $$insert into egitim_sections (program_id, title) values ('e0000000-0000-4000-8000-000000000001', 'x')$$);
select tests.denied('yönetici egitim_sections update edemez', $$update egitim_sections set title = 'x'$$);
select tests.denied('yönetici egitim_sections silemez', $$delete from egitim_sections$$);
select tests.denied('yönetici egitim_subsections insert edemez', $$insert into egitim_subsections (section_id, title) values ('e0000000-0000-4000-8000-000000000011', 'x')$$);
select tests.denied('yönetici egitim_subsections update edemez', $$update egitim_subsections set title = 'x'$$);
select tests.denied('yönetici egitim_subsections silemez', $$delete from egitim_subsections$$);
select tests.denied('yönetici egitim_questions insert edemez', $$insert into egitim_questions (subsection_id, body, options, correct_option) values ('e0000000-0000-4000-8000-000000000021', 'x', '[{"id":"a","text":"1"},{"id":"b","text":"2"}]', 'a')$$);
select tests.denied('yönetici egitim_questions update edemez (doğru cevap değişmez)', $$update egitim_questions set correct_option = 'b'$$);
select tests.denied('yönetici egitim_questions silemez', $$delete from egitim_questions$$);
select tests.denied('yönetici egitim_drafts insert edemez (taslağı işlev açar)', $$insert into egitim_drafts (section_id, body) values ('e0000000-0000-4000-8000-000000000011', '{"title":"","target_days":7,"test_size":10,"subsections":[]}')$$);
select tests.denied('yönetici egitim_drafts silemez (yayın siler)', $$delete from egitim_drafts$$);
select tests.denied('yönetici taslağın section_id değerini değiştiremez', $$update egitim_drafts set section_id = 'e0000000-0000-4000-8000-000000000099'$$);
select tests.denied('yönetici taslağın updated_at değerini yazamaz', $$update egitim_drafts set updated_at = now()$$);
select tests.denied('yönetici taslağın updated_by değerini yazamaz', format($$update egitim_drafts set updated_by = %L$$, tests.uid('manager')));
select tests.as_user(tests.uid('manager'));
select tests.denied('manager de egitim_questions yazamaz', $$update egitim_questions set body = 'x'$$);

-- ===== Taslak güncelleme (tek izin verilen tarayıcı yazması: body, yalnızca Yönetici ve Manager) =====
select tests.as_user(tests.uid('staff'));
select tests.check('personel taslak güncelleyemez (0 satır)', tests.affected($$update egitim_drafts set body = '{"title":"x","target_days":7,"test_size":10,"subsections":[]}'$$), 0);
select tests.as_user(tests.uid('supervisor'));
select tests.check('süpervizör taslak güncelleyemez (0 satır)', tests.affected($$update egitim_drafts set body = '{"title":"x","target_days":7,"test_size":10,"subsections":[]}'$$), 0);
select tests.as_user(tests.uid('inactive'));
select tests.check('pasif yönetici taslak güncelleyemez (0 satır)', tests.affected($$update egitim_drafts set body = '{"title":"x","target_days":7,"test_size":10,"subsections":[]}'$$), 0);
select tests.as_anon();
select tests.denied('anon taslak güncelleyemez', $$update egitim_drafts set body = '{"title":"x","target_days":7,"test_size":10,"subsections":[]}'$$);
select tests.as_user(tests.uid('admin'));
create temp table d0 as select updated_at from egitim_drafts;
select tests.check('yönetici taslak gövdesini günceller', tests.affected($$update egitim_drafts set body = '{"title":"Yeni ad","target_days":9,"test_size":12,"subsections":[]}'$$), 1);
select tests.check('updated_at ilk güncellemede ilerler', (select updated_at > (select updated_at from d0) from egitim_drafts), true);
create temp table d1 as select updated_at from egitim_drafts;
select tests.as_user(tests.uid('manager'));
select tests.check('manager taslak gövdesini günceller', tests.affected($$update egitim_drafts set body = '{"title":"Yeni ad 2","target_days":9,"test_size":12,"subsections":[]}'$$), 1);
select tests.check('updated_at her güncellemede ilerler (aynı işlemde bile)', (select updated_at > (select updated_at from d1) from egitim_drafts), true);
select tests.check('updated_by güncelleyeni yazar', (select updated_by = tests.uid('manager') from egitim_drafts), true);
select tests.fails('geçersiz taslak gövdesi (test_size 9) reddedilir', $$update egitim_drafts set body = '{"title":"x","target_days":7,"test_size":9,"subsections":[]}'$$, '23514');
select tests.fails('geçersiz taslak gövdesi (bilinmeyen blok türü) reddedilir', $$update egitim_drafts set body = '{"title":"x","target_days":7,"test_size":10,"subsections":[{"id":"aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa","title":"a","blocks":[{"type":"bilinmeyen"}],"questions":[]}]}'$$, '23514');
select tests.reset();

-- ===== Pozisyon kısıtları (program) =====
select tests.fails('trainee için program olmaz', $$insert into egitim_programs (user_group) values ('trainee')$$, '23514');
select tests.fails('admin için program olmaz', $$insert into egitim_programs (user_group) values ('admin')$$, '23514');
select tests.fails('manager için program olmaz', $$insert into egitim_programs (user_group) values ('manager')$$, '23514');
select tests.fails('gr için program olmaz', $$insert into egitim_programs (user_group) values ('gr')$$, '23514');
select tests.fails('kort için program olmaz', $$insert into egitim_programs (user_group) values ('kort')$$, '23514');
select tests.fails('bilinmeyen pozisyon için program olmaz', $$insert into egitim_programs (user_group) values ('x')$$, '23514');
select tests.check('santralist programı kabul', tests.affected($$insert into egitim_programs (user_group) values ('santralist')$$), 1);
select tests.check('supervisor programı kabul', tests.affected($$insert into egitim_programs (user_group) values ('supervisor')$$), 1);
select tests.check('shift_leader programı kabul', tests.affected($$insert into egitim_programs (user_group) values ('shift_leader')$$), 1);
select tests.check('rezidans programı kabul', tests.affected($$insert into egitim_programs (user_group) values ('rezidans')$$), 1);
select tests.check('bellboy programı kabul', tests.affected($$insert into egitim_programs (user_group) values ('bellboy')$$), 1);
select tests.check('bellcaptain programı kabul', tests.affected($$insert into egitim_programs (user_group) values ('bellcaptain')$$), 1);
select tests.check('buggy programı kabul', tests.affected($$insert into egitim_programs (user_group) values ('buggy')$$), 1);
select tests.fails('aynı pozisyonda ikinci açık program 23505', $$insert into egitim_programs (user_group) values ('receptionist')$$, '23505');
update egitim_programs set archived_at = now() where id = 'e0000000-0000-4000-8000-000000000001';
select tests.check('arşivlendikten sonra aynı pozisyona yeni program kabul', tests.affected($$insert into egitim_programs (user_group) values ('receptionist')$$), 1);
select tests.fails('program adı 121 karakter olamaz', format($$insert into egitim_programs (user_group, name) values ('bellboy', %L)$$, repeat('a', 121)), '23514');

-- ===== Bölüm kısıtları =====
select tests.fails('test_size 9 reddedilir', $$insert into egitim_sections (program_id, title, test_size) values ('e0000000-0000-4000-8000-000000000001', 'b', 9)$$, '23514');
select tests.fails('test_size 16 reddedilir', $$insert into egitim_sections (program_id, title, test_size) values ('e0000000-0000-4000-8000-000000000001', 'b', 16)$$, '23514');
select tests.check('test_size 10 kabul', tests.affected($$insert into egitim_sections (program_id, title, test_size) values ('e0000000-0000-4000-8000-000000000001', 'b10', 10)$$), 1);
select tests.check('test_size 15 kabul', tests.affected($$insert into egitim_sections (program_id, title, test_size) values ('e0000000-0000-4000-8000-000000000001', 'b15', 15)$$), 1);
select tests.fails('target_days 0 reddedilir', $$insert into egitim_sections (program_id, title, target_days) values ('e0000000-0000-4000-8000-000000000001', 'b', 0)$$, '23514');
select tests.fails('target_days 366 reddedilir', $$insert into egitim_sections (program_id, title, target_days) values ('e0000000-0000-4000-8000-000000000001', 'b', 366)$$, '23514');
select tests.check('target_days 1 kabul', tests.affected($$insert into egitim_sections (program_id, title, target_days) values ('e0000000-0000-4000-8000-000000000001', 'g1', 1)$$), 1);
select tests.check('target_days 365 kabul', tests.affected($$insert into egitim_sections (program_id, title, target_days) values ('e0000000-0000-4000-8000-000000000001', 'g365', 365)$$), 1);
select tests.check('varsayılanlar: 7 gün, test 10, yayınlanmamış', (select target_days = 7 and test_size = 10 and published_at is null from egitim_sections where id = 'e0000000-0000-4000-8000-000000000011'), true);
select tests.fails('bölüm başlığı boş olamaz', $$insert into egitim_sections (program_id, title) values ('e0000000-0000-4000-8000-000000000001', '')$$, '23514');
select tests.fails('bölüm başlığı 121 karakter olamaz', format($$insert into egitim_sections (program_id, title) values ('e0000000-0000-4000-8000-000000000001', %L)$$, repeat('a', 121)), '23514');
select tests.fails('olmayan programa bölüm eklenemez', $$insert into egitim_sections (program_id, title) values ('e0000000-0000-4000-8000-000000000099', 'x')$$, '23503');

-- ===== Alt bölüm kısıtları =====
select tests.fails('alt bölüm başlığı boş olamaz', $$insert into egitim_subsections (section_id, title) values ('e0000000-0000-4000-8000-000000000011', '')$$, '23514');
select tests.fails('ders bloğu geçersiz (bilinmeyen tür) reddedilir', $$insert into egitim_subsections (section_id, title, blocks) values ('e0000000-0000-4000-8000-000000000011', 'x', '[{"type":"bilinmeyen"}]')$$, '23514');
select tests.fails('ders bloğu geçersiz (video http) reddedilir', $$insert into egitim_subsections (section_id, title, blocks) values ('e0000000-0000-4000-8000-000000000011', 'x', '[{"type":"video","url":"http://example.com/v"}]')$$, '23514');
select tests.check('geçerli bloklar kabul', tests.affected($$insert into egitim_subsections (section_id, title, blocks) values ('e0000000-0000-4000-8000-000000000011', 'ok', '[{"type":"heading","text":"Başlık"},{"type":"text","text":"Metin"},{"type":"steps","items":["bir","iki"]},{"type":"video","url":"https://example.com/v"}]')$$), 1);

-- ===== Soru ve seçenek kısıtları =====
select tests.fails('soru metni boş olamaz', $$insert into egitim_questions (subsection_id, body, options, correct_option) values ('e0000000-0000-4000-8000-000000000021', '', '[{"id":"a","text":"1"},{"id":"b","text":"2"}]', 'a')$$, '23514');
select tests.fails('soru metni 501 karakter olamaz', format($$insert into egitim_questions (subsection_id, body, options, correct_option) values ('e0000000-0000-4000-8000-000000000021', %L, '[{"id":"a","text":"1"},{"id":"b","text":"2"}]', 'a')$$, repeat('a', 501)), '23514');
select tests.fails('1 seçenek reddedilir', $$insert into egitim_questions (subsection_id, body, options, correct_option) values ('e0000000-0000-4000-8000-000000000021', 'x', '[{"id":"a","text":"1"}]', 'a')$$, '23514');
select tests.fails('6 seçenek reddedilir', $$insert into egitim_questions (subsection_id, body, options, correct_option) values ('e0000000-0000-4000-8000-000000000021', 'x', '[{"id":"a","text":"1"},{"id":"b","text":"2"},{"id":"c","text":"3"},{"id":"d","text":"4"},{"id":"e","text":"5"},{"id":"f","text":"6"}]', 'a')$$, '23514');
select tests.fails('tekrarlanan seçenek kimliği reddedilir', $$insert into egitim_questions (subsection_id, body, options, correct_option) values ('e0000000-0000-4000-8000-000000000021', 'x', '[{"id":"a","text":"1"},{"id":"a","text":"2"}]', 'a')$$, '23514');
select tests.fails('doğru seçenek seçenekler arasında değilse reddedilir', $$insert into egitim_questions (subsection_id, body, options, correct_option) values ('e0000000-0000-4000-8000-000000000021', 'x', '[{"id":"a","text":"1"},{"id":"b","text":"2"}]', 'c')$$, '23514');
select tests.check('2 seçenek kabul', tests.affected($$insert into egitim_questions (subsection_id, body, options, correct_option) values ('e0000000-0000-4000-8000-000000000021', 'iki', '[{"id":"a","text":"1"},{"id":"b","text":"2"}]', 'b')$$), 1);
select tests.check('5 seçenek kabul', tests.affected($$insert into egitim_questions (subsection_id, body, options, correct_option, test_only) values ('e0000000-0000-4000-8000-000000000021', 'beş', '[{"id":"a","text":"1"},{"id":"b","text":"2"},{"id":"c","text":"3"},{"id":"d","text":"4"},{"id":"e","text":"5"}]', 'e', true)$$), 1);
select tests.check('test_only varsayılanı false', (select not test_only from egitim_questions where id = 'e0000000-0000-4000-8000-000000000031'), true);

-- egitim_valid_secenekler doğrudan
select tests.check('seçenekler: geçerli 2 seçenek', egitim_valid_secenekler('[{"id":"a","text":"x"},{"id":"b","text":"y"}]', 'a'), true);
select tests.check('seçenekler: fazladan anahtar yok sayılır', egitim_valid_secenekler('[{"id":"a","text":"x","k":1},{"id":"b","text":"y"}]', 'b'), true);
select tests.check('seçenekler: 300 karakterlik metin kabul', egitim_valid_secenekler(jsonb_build_array(jsonb_build_object('id','a','text',repeat('ş',300)), jsonb_build_object('id','b','text','y')), 'a'), true);
select tests.check('seçenekler: 301 karakterlik metin red', egitim_valid_secenekler(jsonb_build_array(jsonb_build_object('id','a','text',repeat('ş',301)), jsonb_build_object('id','b','text','y')), 'a'), false);
select tests.check('seçenekler: boş metin red', egitim_valid_secenekler('[{"id":"a","text":""},{"id":"b","text":"y"}]', 'a'), false);
select tests.check('seçenekler: boş kimlik red', egitim_valid_secenekler('[{"id":"","text":"x"},{"id":"b","text":"y"}]', 'b'), false);
select tests.check('seçenekler: 20 karakterlik kimlik kabul', egitim_valid_secenekler(jsonb_build_array(jsonb_build_object('id',repeat('k',20),'text','x'), jsonb_build_object('id','b','text','y')), repeat('k',20)), true);
select tests.check('seçenekler: 21 karakterlik kimlik red', egitim_valid_secenekler(jsonb_build_array(jsonb_build_object('id',repeat('k',21),'text','x'), jsonb_build_object('id','b','text','y')), 'b'), false);
select tests.check('seçenekler: dizi değil red', egitim_valid_secenekler('{"id":"a","text":"x"}', 'a'), false);
select tests.check('seçenekler: null red', egitim_valid_secenekler(null, 'a'), false);
select tests.check('seçenekler: doğru seçenek null red', egitim_valid_secenekler('[{"id":"a","text":"x"},{"id":"b","text":"y"}]', null), false);
select tests.check('seçenekler: öğe nesne değil red', egitim_valid_secenekler('["a","b"]', 'a'), false);
select tests.check('seçenekler: kimlik metin değil red', egitim_valid_secenekler('[{"id":1,"text":"x"},{"id":2,"text":"y"}]', '1'), false);
select tests.check('seçenekler: metin metin değil red', egitim_valid_secenekler('[{"id":"a","text":5},{"id":"b","text":"y"}]', 'a'), false);

-- ===== egitim_valid_taslak: geçerli ve geçersiz örnekler =====
create temp table base as select $j$
{"title":"Bölüm","target_days":7,"test_size":10,"subsections":[
  {"id":"aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa","title":"Alt","blocks":[{"type":"text","text":"Metin"}],
   "questions":[{"id":"bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb","text":"Soru?","options":[{"id":"a","text":"Evet"},{"id":"b","text":"Hayır"}],"correct":"a","test_only":false}]}]}
$j$::jsonb as b;

create temp table tc (name text, body jsonb, ok boolean);
insert into tc select 'geçerli boş taslak', '{"title":"","target_days":7,"test_size":10,"subsections":[]}'::jsonb, true;
insert into tc select 'geçerli dolu taslak', b, true from base;
insert into tc select 'eksik soru (seçenek yok, doğru null, metin boş) taslakta geçerli',
  jsonb_set(b, '{subsections,0,questions}', '[{"id":"cccccccc-cccc-4ccc-8ccc-cccccccccccc","text":"","options":[],"correct":null,"test_only":true}]'), true from base;
insert into tc select '30 alt bölüm geçerli',
  jsonb_set(b, '{subsections}', (select jsonb_agg(jsonb_build_object('id', '00000000-0000-4000-8000-' || lpad(i::text, 12, '0'), 'title', 'a' || i, 'blocks', '[]'::jsonb, 'questions', '[]'::jsonb)) from generate_series(1, 30) i)), true from base;
insert into tc select '60 soru geçerli',
  jsonb_set(b, '{subsections,0,questions}', (select jsonb_agg(jsonb_build_object('id', '00000000-0000-4000-8000-' || lpad(i::text, 12, '0'), 'text', 's' || i, 'options', '[]'::jsonb, 'correct', null, 'test_only', false)) from generate_series(1, 60) i)), true from base;
insert into tc select 'başlık 120 karakter geçerli', jsonb_set(b, '{title}', to_jsonb(repeat('ş', 120))), true from base;
insert into tc select 'target_days 1 geçerli', jsonb_set(b, '{target_days}', '1'), true from base;
insert into tc select 'target_days 365 geçerli', jsonb_set(b, '{target_days}', '365'), true from base;
insert into tc select 'test_size 15 geçerli', jsonb_set(b, '{test_size}', '15'), true from base;
insert into tc select 'seçenek 300 karakter geçerli', jsonb_set(b, '{subsections,0,questions,0,options,0,text}', to_jsonb(repeat('ş', 300))), true from base;

insert into tc select 'null gövde', null, false;
insert into tc select 'dizi gövde', '[]'::jsonb, false;
insert into tc select 'subsections yok', b - 'subsections', false from base;
insert into tc select 'subsections dizi değil', jsonb_set(b, '{subsections}', '{}'), false from base;
insert into tc select '31 alt bölüm',
  jsonb_set(b, '{subsections}', (select jsonb_agg(jsonb_build_object('id', '00000000-0000-4000-8000-' || lpad(i::text, 12, '0'), 'title', 'a' || i, 'blocks', '[]'::jsonb, 'questions', '[]'::jsonb)) from generate_series(1, 31) i)), false from base;
insert into tc select '61 soru',
  jsonb_set(b, '{subsections,0,questions}', (select jsonb_agg(jsonb_build_object('id', '00000000-0000-4000-8000-' || lpad(i::text, 12, '0'), 'text', 's' || i, 'options', '[]'::jsonb, 'correct', null, 'test_only', false)) from generate_series(1, 61) i)), false from base;
insert into tc select 'alt bölüm kimliği uuid değil', jsonb_set(b, '{subsections,0,id}', '"abc"'), false from base;
insert into tc select 'alt bölüm kimliği büyük harfli uuid', jsonb_set(b, '{subsections,0,id}', '"AAAAAAAA-AAAA-4AAA-8AAA-AAAAAAAAAAAA"'), false from base;
insert into tc select 'alt bölüm kimliği sayı', jsonb_set(b, '{subsections,0,id}', '5'), false from base;
insert into tc select 'soru kimliği uuid değil', jsonb_set(b, '{subsections,0,questions,0,id}', '"q1"'), false from base;
insert into tc select '6 seçenek',
  jsonb_set(b, '{subsections,0,questions,0,options}', (select jsonb_agg(jsonb_build_object('id', 'o' || i, 'text', 'x')) from generate_series(1, 6) i)), false from base;
insert into tc select '301 karakterlik seçenek', jsonb_set(b, '{subsections,0,questions,0,options,0,text}', to_jsonb(repeat('ş', 301))), false from base;
insert into tc select '21 karakterlik seçenek kimliği', jsonb_set(b, '{subsections,0,questions,0,options,0,id}', to_jsonb(repeat('k', 21))), false from base;
insert into tc select 'seçenek kimliği boş', jsonb_set(b, '{subsections,0,questions,0,options,0,id}', '""'), false from base;
insert into tc select 'seçenekler dizi değil', jsonb_set(b, '{subsections,0,questions,0,options}', '"x"'), false from base;
insert into tc select 'doğru cevap sayı', jsonb_set(b, '{subsections,0,questions,0,correct}', '1'), false from base;
insert into tc select 'doğru cevap 21 karakter', jsonb_set(b, '{subsections,0,questions,0,correct}', to_jsonb(repeat('k', 21))), false from base;
insert into tc select 'test_only boolean değil', jsonb_set(b, '{subsections,0,questions,0,test_only}', '"evet"'), false from base;
insert into tc select 'test_only yok', jsonb_set(b, '{subsections}', (select jsonb_agg(jsonb_set(s, '{questions}', (select jsonb_agg(q - 'test_only') from jsonb_array_elements(s -> 'questions') q))) from jsonb_array_elements(b -> 'subsections') s)), false from base;
insert into tc select 'soru metni 501 karakter', jsonb_set(b, '{subsections,0,questions,0,text}', to_jsonb(repeat('ş', 501))), false from base;
insert into tc select 'soru metni sayı', jsonb_set(b, '{subsections,0,questions,0,text}', '5'), false from base;
insert into tc select 'başlık 121 karakter', jsonb_set(b, '{title}', to_jsonb(repeat('ş', 121))), false from base;
insert into tc select 'başlık yok', b - 'title', false from base;
insert into tc select 'alt bölüm başlığı 121 karakter', jsonb_set(b, '{subsections,0,title}', to_jsonb(repeat('ş', 121))), false from base;
insert into tc select 'test_size 9', jsonb_set(b, '{test_size}', '9'), false from base;
insert into tc select 'test_size 16', jsonb_set(b, '{test_size}', '16'), false from base;
insert into tc select 'test_size metin', jsonb_set(b, '{test_size}', '"10"'), false from base;
insert into tc select 'test_size kesirli', jsonb_set(b, '{test_size}', '10.5'), false from base;
insert into tc select 'test_size yok', b - 'test_size', false from base;
insert into tc select 'target_days 0', jsonb_set(b, '{target_days}', '0'), false from base;
insert into tc select 'target_days 366', jsonb_set(b, '{target_days}', '366'), false from base;
insert into tc select 'target_days metin', jsonb_set(b, '{target_days}', '"7"'), false from base;
insert into tc select 'bilinmeyen blok türü', jsonb_set(b, '{subsections,0,blocks}', '[{"type":"bilinmeyen"}]'), false from base;
insert into tc select 'boş metin bloğu', jsonb_set(b, '{subsections,0,blocks}', '[{"type":"text","text":""}]'), false from base;
insert into tc select 'blocks dizi değil', jsonb_set(b, '{subsections,0,blocks}', '{}'), false from base;
insert into tc select 'alt bölüm nesne değil', jsonb_set(b, '{subsections}', '["x"]'), false from base;
insert into tc select 'soru nesne değil', jsonb_set(b, '{subsections,0,questions}', '["x"]'), false from base;
insert into tc select 'seçenek nesne değil', jsonb_set(b, '{subsections,0,questions,0,options}', '["x"]'), false from base;

select tests.check('egitim_valid_taslak: ' || name, egitim_valid_taslak(body), ok) from tc order by ok desc, name;

-- Taslak boyutu: 1 MiB üstü tabloya girmez (3 alt bölüm × 100 blok × 5000 karakter ≈ 1,5 MB). Gövde yapı olarak geçerlidir;
-- reddeden boyut sınırıdır.
create temp table big as
  select jsonb_build_object('title', '', 'target_days', 7, 'test_size', 10, 'subsections',
    (select jsonb_agg(jsonb_build_object('id', '00000000-0000-4000-8000-' || lpad(i::text, 12, '0'), 'title', 'a', 'questions', '[]'::jsonb,
       'blocks', (select jsonb_agg(jsonb_build_object('type', 'text', 'text', repeat('a', 5000))) from generate_series(1, 100))))
     from generate_series(1, 3) i)) as b;
select tests.check('büyük taslak yapı olarak geçerli', egitim_valid_taslak((select b from big)), true);
select tests.check('büyük taslak 1 MiB üstünde', (select octet_length(b::text) > 1048576 from big), true);
select tests.fails('1 MiB üstü taslak tabloya girmez',
  format($$insert into egitim_drafts (section_id, body) select id, %L::jsonb from egitim_sections where title = 'b10'$$, (select b::text from big)),
  '23514');

-- ===== Bölüm başına en çok bir taslak =====
select tests.fails('aynı bölüm için ikinci taslak 23505', $$insert into egitim_drafts (section_id, body) values ('e0000000-0000-4000-8000-000000000011', '{"title":"","target_days":7,"test_size":10,"subsections":[]}')$$, '23505');

-- ===== Denetim: içerik audit_log'a yazılmaz =====
select tests.reset();
update egitim_programs set archived_at = now() where user_group = 'bellboy';  -- yukarıda kurulan bellboy programı yer açsın
delete from audit_log;
select set_config('request.jwt.claim.sub', tests.uid('admin')::text, false);  -- postgres olarak, ama auth.uid() = yönetici
insert into egitim_programs (id, user_group, name) values ('e0000000-0000-4000-8000-000000000002', 'bellboy', 'Bellboy programı');
insert into egitim_sections (id, program_id, title) values ('e0000000-0000-4000-8000-000000000012', 'e0000000-0000-4000-8000-000000000002', 'Denetlenen bölüm');
insert into egitim_subsections (id, section_id, title, blocks) values ('e0000000-0000-4000-8000-000000000022', 'e0000000-0000-4000-8000-000000000012', 'Denetlenen alt bölüm', '[{"type":"text","text":"ders metni sızmamalı"}]');
insert into egitim_questions (subsection_id, body, options, correct_option) values ('e0000000-0000-4000-8000-000000000022', 'denetlenmeyen soru', '[{"id":"a","text":"doğru şık sızmamalı"},{"id":"b","text":"yanlış"}]', 'a');
insert into egitim_drafts (section_id, body) values ('e0000000-0000-4000-8000-000000000012', '{"title":"Denetlenen bölüm","target_days":7,"test_size":10,"subsections":[]}');
update egitim_drafts set body = '{"title":"Denetlenen bölüm","target_days":8,"test_size":10,"subsections":[]}' where section_id = 'e0000000-0000-4000-8000-000000000012';

select tests.check('program ekleme denetim satırı yazar', (select count(*) from audit_log where table_name = 'egitim_programs' and action = 'INSERT' and label = 'Bellboy programı'), 1);
select tests.check('bölüm ekleme denetim satırı yazar', (select count(*) from audit_log where table_name = 'egitim_sections' and action = 'INSERT' and label = 'Denetlenen bölüm'), 1);
select tests.check('alt bölüm ekleme denetim satırı yazar', (select count(*) from audit_log where table_name = 'egitim_subsections' and action = 'INSERT' and label = 'Denetlenen alt bölüm'), 1);
select tests.check('alt bölüm INSERT satırı blok sayısını yazar', (select details ->> 'blocks' from audit_log where table_name = 'egitim_subsections' and action = 'INSERT'), '1 blok');
select tests.check('denetim eyleyeni yazar', (select actor = tests.uid('admin') and actor_name = 'Yönetici Deneme' from audit_log where table_name = 'egitim_programs'), true);
select tests.check('sorular denetlenmez', (select count(*) from audit_log where table_name = 'egitim_questions'), 0);
select tests.check('taslaklar denetlenmez', (select count(*) from audit_log where table_name = 'egitim_drafts'), 0);
select tests.check('denetimde ders metni yok', (select count(*) from audit_log where details::text like '%ders metni sızmamalı%'), 0);
select tests.check('denetimde soru metni yok', (select count(*) from audit_log where details::text like '%denetlenmeyen soru%' or label like '%denetlenmeyen soru%'), 0);
select tests.check('denetimde doğru şık yok', (select count(*) from audit_log where details::text like '%doğru şık sızmamalı%'), 0);
update egitim_subsections set blocks = '[{"type":"text","text":"yeni gizli ders"}]' where id = 'e0000000-0000-4000-8000-000000000022';
select tests.check('içerik değişince blocks: değişti notu düşer', (select count(*) from audit_log where table_name = 'egitim_subsections' and action = 'UPDATE' and details ->> 'blocks' = 'değişti'), 1);
select tests.check('güncelleme denetiminde yeni ders metni yok', (select count(*) from audit_log where details::text like '%yeni gizli ders%'), 0);
update egitim_sections set test_size = 12 where id = 'e0000000-0000-4000-8000-000000000012';
select tests.check('bölüm alan değişikliği [eski, yeni] olarak kalır', (select details -> 'test_size' = '[10,12]'::jsonb from audit_log where table_name = 'egitim_sections' and action = 'UPDATE'), true);
update egitim_sections set test_size = 12 where id = 'e0000000-0000-4000-8000-000000000012';
select tests.check('değişmeyen güncelleme denetim satırı üretmez', (select count(*) from audit_log where table_name = 'egitim_sections' and action = 'UPDATE'), 1);
update egitim_programs set archived_at = now() where id = 'e0000000-0000-4000-8000-000000000002';
select tests.check('arşivleme denetim satırı archived_at içerir', (select count(*) from audit_log where table_name = 'egitim_programs' and action = 'UPDATE' and details ? 'archived_at'), 1);

-- Süpervizör audit_log'u okur (v19): satırlarda içerik olmadığı için sızıntı yok
select tests.as_user(tests.uid('supervisor'));
select tests.check('süpervizör eğitim denetim satırlarını görür ama içerik göremez',
  (select count(*) from audit_log where table_name like 'egitim_%' and details::text ~ 'sızmamalı|gizli|options|correct'), 0);
select tests.reset();
