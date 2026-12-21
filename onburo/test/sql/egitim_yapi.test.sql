-- Eğitim: program ve bölüm işlevleri (oluştur, sırala, arşivle, taslak aç). Hepsi yalnızca Yönetici ve Manager (wiki_is_editor).
select tests.reset();

-- ===== Kurulum: yayınlanmış bir bölüm (postgres olarak, doğrudan insert) =====
insert into egitim_programs (id, user_group, name) values ('e1000000-0000-4000-8000-000000000001', 'supervisor', 'Süpervizör programı');
insert into egitim_sections (id, program_id, title, sort_order, target_days, test_size, published_at) values
  ('e1000000-0000-4000-8000-000000000011', 'e1000000-0000-4000-8000-000000000001', 'Yayında bölüm', 1, 5, 12, now());
insert into egitim_subsections (id, section_id, title, sort_order, blocks) values
  ('e1000000-0000-4000-8000-000000000021', 'e1000000-0000-4000-8000-000000000011', 'İkinci alt bölüm', 2, '[{"type":"text","text":"ders ikisi"}]'),
  ('e1000000-0000-4000-8000-000000000022', 'e1000000-0000-4000-8000-000000000011', 'Birinci alt bölüm', 1, '[{"type":"heading","text":"Başlık"},{"type":"text","text":"ders biri"}]'),
  ('e1000000-0000-4000-8000-000000000023', 'e1000000-0000-4000-8000-000000000011', 'Arşivli alt bölüm', 3, '[]');
update egitim_subsections set archived_at = now() - interval '1 day' where id = 'e1000000-0000-4000-8000-000000000023';
insert into egitim_questions (id, subsection_id, body, options, correct_option, test_only, sort_order) values
  ('e1000000-0000-4000-8000-000000000031', 'e1000000-0000-4000-8000-000000000022', 'Birinci soru?', '[{"id":"a","text":"A"},{"id":"b","text":"B"}]', 'b', false, 2),
  ('e1000000-0000-4000-8000-000000000032', 'e1000000-0000-4000-8000-000000000022', 'Yalnızca testte?', '[{"id":"x","text":"X"},{"id":"y","text":"Y"},{"id":"z","text":"Z"}]', 'x', true, 1),
  ('e1000000-0000-4000-8000-000000000033', 'e1000000-0000-4000-8000-000000000022', 'Arşivli soru?', '[{"id":"a","text":"A"},{"id":"b","text":"B"}]', 'a', false, 3),
  ('e1000000-0000-4000-8000-000000000034', 'e1000000-0000-4000-8000-000000000021', 'İkinci alt bölüm sorusu?', '[{"id":"a","text":"A"},{"id":"b","text":"B"}]', 'a', false, 1);
update egitim_questions set archived_at = now() where id = 'e1000000-0000-4000-8000-000000000033';

-- İşlevin hata metnini döndüren yardımcı (hata yoksa 'hata yok')
create function pg_temp.hata(q text) returns text language plpgsql as $$
begin execute q; return 'hata yok'; exception when others then return sqlerrm; end $$;
grant execute on function pg_temp.hata(text) to public;

-- ===== Yetki: Yönetici ve Manager dışında kimse hiçbir işlevi çağıramaz =====
create temp table fn (name text, sql text);
grant select on fn to public;
insert into fn values
  ('egitim_program_olustur', $$select egitim_program_olustur('receptionist')$$),
  ('egitim_program_arsivle', $$select egitim_program_arsivle('e1000000-0000-4000-8000-000000000001')$$),
  ('egitim_bolum_olustur', $$select egitim_bolum_olustur('e1000000-0000-4000-8000-000000000001', 'x')$$),
  ('egitim_bolum_sirala', $$select egitim_bolum_sirala('e1000000-0000-4000-8000-000000000001', array['e1000000-0000-4000-8000-000000000011']::uuid[])$$),
  ('egitim_bolum_arsivle', $$select egitim_bolum_arsivle('e1000000-0000-4000-8000-000000000011')$$),
  ('egitim_taslak_ac', $$select egitim_taslak_ac('e1000000-0000-4000-8000-000000000011')$$);
select tests.as_user(tests.uid('staff'));
select tests.denied('personel ' || name || ' çağıramaz', sql) from fn;
select tests.as_user(tests.uid('supervisor'));
select tests.denied('süpervizör ' || name || ' çağıramaz', sql) from fn;
select tests.as_user(tests.uid('inactive'));
select tests.denied('pasif yönetici ' || name || ' çağıramaz', sql) from fn;
select tests.as_anon();
select tests.denied('anon ' || name || ' çağıramaz', sql) from fn;
-- İç kancalar hiçbir tarayıcı rolüne açık değil
select tests.as_user(tests.uid('admin'));
select tests.denied('yönetici bile egitim_bolum_arsiv_engeli çağıramaz (iç kanca)', $$select egitim_bolum_arsiv_engeli('e1000000-0000-4000-8000-000000000011')$$);
select tests.denied('yönetici bile egitim_program_arsiv_engeli çağıramaz (iç kanca)', $$select egitim_program_arsiv_engeli('e1000000-0000-4000-8000-000000000001')$$);
select tests.reset();
select tests.check('kanca bölüm için v69''da null döner', (select egitim_bolum_arsiv_engeli('e1000000-0000-4000-8000-000000000011') is null), true);
select tests.check('kanca program için v69''da null döner', (select egitim_program_arsiv_engeli('e1000000-0000-4000-8000-000000000001') is null), true);

-- ===== egitim_program_olustur =====
select tests.as_user(tests.uid('admin'));
create temp table pr as select egitim_program_olustur('receptionist') as id;
select tests.check('program oluşturulur', (select count(*) from egitim_programs where id = (select id from pr) and user_group = 'receptionist' and archived_at is null), 1);
select tests.check('program adı varsayılan boş', (select name from egitim_programs where id = (select id from pr)), '');
select tests.fails('aynı pozisyonda ikinci açık program reddedilir', $$select egitim_program_olustur('receptionist')$$, 'P0001');
select tests.fails('trainee için program reddedilir', $$select egitim_program_olustur('trainee')$$, 'P0001');
select tests.fails('admin için program reddedilir', $$select egitim_program_olustur('admin')$$, 'P0001');
select tests.fails('bilinmeyen pozisyon reddedilir', $$select egitim_program_olustur('xyz')$$, 'P0001');
select tests.fails('null pozisyon reddedilir', $$select egitim_program_olustur(null)$$, 'P0001');
select tests.as_user(tests.uid('manager'));
create temp table pr2 as select egitim_program_olustur('santralist', '  Santralist adı  ') as id;
select tests.check('manager de program oluşturur; ad kırpılır', (select name from egitim_programs where id = (select id from pr2)), 'Santralist adı');
select tests.fails('program adı 121 karakter reddedilir', format($$select egitim_program_olustur('bellboy', %L)$$, repeat('a', 121)), 'P0001');

-- ===== egitim_bolum_olustur =====
select tests.as_user(tests.uid('admin'));
create temp table bo (b1 uuid, b2 uuid, b3 uuid);
insert into bo (b1) select egitim_bolum_olustur((select id from pr), '  Birinci  ');
update bo set b2 = egitim_bolum_olustur((select id from pr), 'İkinci');
update bo set b3 = egitim_bolum_olustur((select id from pr), 'Üçüncü');
select tests.check('bölümler 1, 2, 3 sırasıyla oluşur', (select string_agg(title || ':' || sort_order, ',' order by sort_order) from egitim_sections where program_id = (select id from pr)), 'Birinci:1,İkinci:2,Üçüncü:3');
select tests.check('bölüm yayınlanmamış ve varsayılan 7 gün, test 10', (select count(*) from egitim_sections where program_id = (select id from pr) and published_at is null and target_days = 7 and test_size = 10), 3);
select tests.check('her bölüm için boş taslak oluşur', (select count(*) from egitim_drafts where section_id in (select b1 from bo union all select b2 from bo union all select b3 from bo)), 3);
select tests.check('taslak gövdesi başlık ve varsayılanları taşır', (select body = '{"title":"Birinci","target_days":7,"test_size":10,"subsections":[]}'::jsonb from egitim_drafts where section_id = (select b1 from bo)), true);
select tests.check('taslağı oluşturan yazılır', (select updated_by = tests.uid('admin') from egitim_drafts where section_id = (select b1 from bo)), true);
select tests.fails('boş başlık reddedilir', format($$select egitim_bolum_olustur(%L, '   ')$$, (select id from pr)), 'P0001');
select tests.fails('121 karakterlik başlık reddedilir', format($$select egitim_bolum_olustur(%L, %L)$$, (select id from pr), repeat('a', 121)), 'P0001');
select tests.fails('null başlık reddedilir', format($$select egitim_bolum_olustur(%L, null)$$, (select id from pr)), 'P0001');
select tests.fails('olmayan programa bölüm eklenemez', $$select egitim_bolum_olustur('e1000000-0000-4000-8000-000000000099', 'x')$$, 'P0001');
select tests.check('hatalı çağrılar bölüm sayısını değiştirmedi', (select count(*) from egitim_sections where program_id = (select id from pr)), 3);

-- ===== egitim_bolum_sirala =====
select tests.fails('eksik kimlikle sıralama reddedilir', format($$select egitim_bolum_sirala(%L, array[%L, %L]::uuid[])$$, (select id from pr), (select b1 from bo), (select b2 from bo)), 'P0001');
select tests.fails('fazla kimlikle sıralama reddedilir', format($$select egitim_bolum_sirala(%L, array[%L, %L, %L, %L]::uuid[])$$, (select id from pr), (select b1 from bo), (select b2 from bo), (select b3 from bo), 'e1000000-0000-4000-8000-000000000011'), 'P0001');
select tests.fails('tekrarlı kimlikle sıralama reddedilir', format($$select egitim_bolum_sirala(%L, array[%L, %L, %L, %L]::uuid[])$$, (select id from pr), (select b1 from bo), (select b2 from bo), (select b3 from bo), (select b3 from bo)), 'P0001');
select tests.fails('başka programın bölümüyle sıralama reddedilir', format($$select egitim_bolum_sirala(%L, array[%L, %L, %L]::uuid[])$$, (select id from pr), (select b1 from bo), (select b2 from bo), 'e1000000-0000-4000-8000-000000000011'), 'P0001');
select tests.fails('null dizi reddedilir', format($$select egitim_bolum_sirala(%L, null)$$, (select id from pr)), 'P0001');
select tests.check('reddedilen sıralama sırayı değiştirmedi', (select string_agg(title, ',' order by sort_order) from egitim_sections where program_id = (select id from pr)), 'Birinci,İkinci,Üçüncü');
select egitim_bolum_sirala((select id from pr), array[(select b3 from bo), (select b1 from bo), (select b2 from bo)]);
select tests.check('geçerli sıralama sort_order günceller', (select string_agg(title || ':' || sort_order, ',' order by sort_order) from egitim_sections where program_id = (select id from pr)), 'Üçüncü:1,Birinci:2,İkinci:3');

-- ===== egitim_bolum_arsivle =====
-- (İnceleme odağı 3) arşivli bölüm sıraya girmez, sıra kaymaz
select egitim_bolum_arsivle((select b1 from bo));
select tests.check('bölüm arşivlenir', (select archived_at is not null from egitim_sections where id = (select b1 from bo)), true);
select tests.check('arşivlenen bölümün taslağı silinir', (select count(*) from egitim_drafts where section_id = (select b1 from bo)), 0);
select tests.check('diğer bölümlerin taslağı durur', (select count(*) from egitim_drafts where section_id in ((select b2 from bo), (select b3 from bo))), 2);
select tests.fails('arşivli bölüm tekrar arşivlenemez', format($$select egitim_bolum_arsivle(%L)$$, (select b1 from bo)), 'P0001');
select tests.fails('olmayan bölüm arşivlenemez', $$select egitim_bolum_arsivle('e1000000-0000-4000-8000-000000000099')$$, 'P0001');
select tests.fails('arşivli bölüm sıralamaya girerse reddedilir', format($$select egitim_bolum_sirala(%L, array[%L, %L, %L]::uuid[])$$, (select id from pr), (select b3 from bo), (select b1 from bo), (select b2 from bo)), 'P0001');
select egitim_bolum_sirala((select id from pr), array[(select b2 from bo), (select b3 from bo)]);
select tests.check('arşivli olmayanlar tam kümeyle sıralanır', (select string_agg(title || ':' || sort_order, ',' order by sort_order) from egitim_sections where program_id = (select id from pr) and archived_at is null), 'İkinci:1,Üçüncü:2');
select tests.check('arşivli bölümün sort_order değeri değişmez', (select sort_order from egitim_sections where id = (select b1 from bo)), 2);
-- Yayınlı bölüm: alt bölüm ve sorular birlikte kapanır
select tests.reset();
select tests.as_user(tests.uid('manager'));
select egitim_bolum_arsivle('e1000000-0000-4000-8000-000000000011');
select tests.check('yayınlı bölüm arşivlenir', (select archived_at is not null from egitim_sections where id = 'e1000000-0000-4000-8000-000000000011'), true);
select tests.check('bölümün tüm alt bölümleri kapanır', (select count(*) from egitim_subsections where section_id = 'e1000000-0000-4000-8000-000000000011' and archived_at is null), 0);
select tests.check('alt bölümlerin tüm soruları kapanır', (select count(*) from egitim_questions where subsection_id in ('e1000000-0000-4000-8000-000000000021', 'e1000000-0000-4000-8000-000000000022') and archived_at is null), 0);
select tests.check('zaten arşivli alt bölümün tarihi korunur (üzerine yazılmaz)', (select archived_at = now() - interval '1 day' from egitim_subsections where id = 'e1000000-0000-4000-8000-000000000023'), true);

-- Kanca (v70'te gerçek denetim gelecek): doluysa arşivleme reddedilir ve hiçbir şey değişmez
select tests.reset();
create or replace function public.egitim_bolum_arsiv_engeli(p_section uuid) returns text language sql as $$ select '2 kişi bu bölümde'::text $$;
create or replace function public.egitim_program_arsiv_engeli(p_program uuid) returns text language sql as $$ select '3 açık atama var'::text $$;
update egitim_sections set archived_at = null where id = 'e1000000-0000-4000-8000-000000000011';
update egitim_subsections set archived_at = null where section_id = 'e1000000-0000-4000-8000-000000000011' and id <> 'e1000000-0000-4000-8000-000000000023';
update egitim_questions set archived_at = null where id <> 'e1000000-0000-4000-8000-000000000033';  -- 033 baştan beri arşivli
select tests.as_user(tests.uid('admin'));
select tests.fails('kanca doluysa bölüm arşivlenmez', $$select egitim_bolum_arsivle('e1000000-0000-4000-8000-000000000011')$$, 'P0001');
select tests.check('reddedilen arşivleme bölümü kapatmadı', (select archived_at is null from egitim_sections where id = 'e1000000-0000-4000-8000-000000000011'), true);
select tests.check('reddedilen arşivleme alt bölümleri kapatmadı', (select count(*) from egitim_subsections where section_id = 'e1000000-0000-4000-8000-000000000011' and archived_at is null), 2);
select tests.check('hata iletisi kancanın metnini taşır', pg_temp.hata($$select egitim_bolum_arsivle('e1000000-0000-4000-8000-000000000011')$$), '2 kişi bu bölümde');
select tests.fails('kanca doluysa program arşivlenmez', $$select egitim_program_arsivle('e1000000-0000-4000-8000-000000000001')$$, 'P0001');
select tests.check('reddedilen program arşivleme programı kapatmadı', (select archived_at is null from egitim_programs where id = 'e1000000-0000-4000-8000-000000000001'), true);
select tests.reset();
create or replace function public.egitim_bolum_arsiv_engeli(p_section uuid) returns text language sql as $$ select null::text $$;
create or replace function public.egitim_program_arsiv_engeli(p_program uuid) returns text language sql as $$ select null::text $$;

-- ===== egitim_program_arsivle =====
select tests.as_user(tests.uid('admin'));
select egitim_program_arsivle((select id from pr));
select tests.check('program arşivlenir', (select archived_at is not null from egitim_programs where id = (select id from pr)), true);
select tests.check('programın tüm bölümleri kapanır', (select count(*) from egitim_sections where program_id = (select id from pr) and archived_at is null), 0);
select tests.check('programın tüm taslakları silinir', (select count(*) from egitim_drafts where section_id in (select id from egitim_sections where program_id = (select id from pr))), 0);
select tests.fails('arşivli program tekrar arşivlenemez', format($$select egitim_program_arsivle(%L)$$, (select id from pr)), 'P0001');
select tests.check('arşivlenince pozisyon boşalır, yeni program kurulur', (select egitim_program_olustur('receptionist') is not null), true);
select tests.fails('arşivli programa bölüm eklenemez', format($$select egitim_bolum_olustur(%L, 'x')$$, (select id from pr)), 'P0001');

-- ===== egitim_taslak_ac =====
select tests.reset();
update egitim_programs set archived_at = null where id = 'e1000000-0000-4000-8000-000000000001';
update egitim_sections set archived_at = null where id = 'e1000000-0000-4000-8000-000000000011';
select tests.as_user(tests.uid('admin'));
create temp table ta as select egitim_taslak_ac('e1000000-0000-4000-8000-000000000011') as u;
select tests.check('taslak yayındaki bölümden kurulur', (select count(*) from egitim_drafts where section_id = 'e1000000-0000-4000-8000-000000000011'), 1);
select tests.check('dönen damga taslağın updated_at değeridir', (select updated_at = (select u from ta) from egitim_drafts where section_id = 'e1000000-0000-4000-8000-000000000011'), true);
select tests.check('taslak başlık, gün ve test sayısını taşır', (select body ->> 'title' = 'Yayında bölüm' and (body ->> 'target_days')::int = 5 and (body ->> 'test_size')::int = 12 from egitim_drafts where section_id = 'e1000000-0000-4000-8000-000000000011'), true);
select tests.check('alt bölümler sıra numarasına göre dizilir, arşivli olmayanlar gelir', (select string_agg(s ->> 'title', ',' order by ord) from egitim_drafts d, jsonb_array_elements(d.body -> 'subsections') with ordinality as t(s, ord) where d.section_id = 'e1000000-0000-4000-8000-000000000011'), 'Birinci alt bölüm,İkinci alt bölüm');
select tests.check('alt bölüm kimliği ve dersi korunur', (select (s ->> 'id') = 'e1000000-0000-4000-8000-000000000022' and s -> 'blocks' = '[{"type":"heading","text":"Başlık"},{"type":"text","text":"ders biri"}]'::jsonb from egitim_drafts d, jsonb_array_elements(d.body -> 'subsections') with ordinality as t(s, ord) where d.section_id = 'e1000000-0000-4000-8000-000000000011' and ord = 1), true);
select tests.check('sorular sıraya göre, arşivli olmadan gelir', (select string_agg(q ->> 'text', ',' order by qord) from egitim_drafts d, jsonb_array_elements(d.body -> 'subsections') as t(s), jsonb_array_elements(s -> 'questions') with ordinality as u(q, qord) where d.section_id = 'e1000000-0000-4000-8000-000000000011' and (s ->> 'id') = 'e1000000-0000-4000-8000-000000000022'), 'Yalnızca testte?,Birinci soru?');
select tests.check('soru alanları taslak biçimine çevrilir (doğru, yalnızca testte, seçenekler)', (select q = '{"id":"e1000000-0000-4000-8000-000000000032","text":"Yalnızca testte?","correct":"x","test_only":true,"options":[{"id":"x","text":"X"},{"id":"y","text":"Y"},{"id":"z","text":"Z"}]}'::jsonb
  from egitim_drafts d, jsonb_array_elements(d.body -> 'subsections') as t(s), jsonb_array_elements(s -> 'questions') as u(q) where d.section_id = 'e1000000-0000-4000-8000-000000000011' and (q ->> 'id') = 'e1000000-0000-4000-8000-000000000032'), true);
select tests.check('ikinci çağrı aynı damgayı döner ve taslağı değiştirmez', egitim_taslak_ac('e1000000-0000-4000-8000-000000000011') = (select u from ta), true);
select tests.check('hâlâ tek taslak var', (select count(*) from egitim_drafts where section_id = 'e1000000-0000-4000-8000-000000000011'), 1);
-- Var olan taslak canlıdan yeniden kurulmaz
select tests.check('yazılmış taslak korunur', tests.affected($$update egitim_drafts set body = jsonb_set(body, '{title}', '"Elle değişti"') where section_id = 'e1000000-0000-4000-8000-000000000011'$$), 1);
create temp table ta2 as select egitim_taslak_ac('e1000000-0000-4000-8000-000000000011') as u;
select tests.check('mevcut taslağın yeni damgası döner', (select u > (select u from ta) from ta2), true);
select tests.check('mevcut taslak canlıdan ezilmedi', (select body ->> 'title' from egitim_drafts where section_id = 'e1000000-0000-4000-8000-000000000011'), 'Elle değişti');
-- Boş bölümden (alt bölümsüz) taslak
select tests.reset();
insert into egitim_sections (id, program_id, title, sort_order, published_at) values
  ('e1000000-0000-4000-8000-000000000012', 'e1000000-0000-4000-8000-000000000001', 'Boş yayında', 2, now());
select tests.as_user(tests.uid('manager'));
select tests.check('alt bölümü olmayan bölümden boş taslak kurulur', (select egitim_taslak_ac('e1000000-0000-4000-8000-000000000012') is not null), true);
select tests.check('boş taslak geçerli gövdelidir', (select jsonb_array_length(body -> 'subsections') = 0 from egitim_drafts where section_id = 'e1000000-0000-4000-8000-000000000012'), true);
-- Arşivli ve olmayan bölüm
select tests.reset();
update egitim_sections set archived_at = now() where id = 'e1000000-0000-4000-8000-000000000012';
select tests.as_user(tests.uid('admin'));
select tests.fails('arşivli bölüm için taslak açılmaz', $$select egitim_taslak_ac('e1000000-0000-4000-8000-000000000012')$$, 'P0001');
select tests.fails('olmayan bölüm için taslak açılmaz', $$select egitim_taslak_ac('e1000000-0000-4000-8000-000000000099')$$, 'P0001');
-- Denetim: işlevler içerik yazmaz
select tests.reset();
select tests.check('arşivleme ve oluşturma denetim satırı yazar', (select count(*) from audit_log where table_name in ('egitim_programs', 'egitim_sections') and action in ('INSERT', 'UPDATE')) > 0, true);
select tests.check('denetim satırlarında ders metni yok', (select count(*) from audit_log where details::text like '%ders biri%' or details::text like '%ders ikisi%'), 0);
select tests.reset();
