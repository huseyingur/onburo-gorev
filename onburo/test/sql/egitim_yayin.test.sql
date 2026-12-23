-- Eğitim: egitim_yayinla (taslağı doğrular, canlı tablolara yazar, taslağı siler) ve yayın sonrası kancası.
select tests.reset();

-- ===== Yardımcılar =====
-- Geçerli bir taslak gövdesi: n_sub alt bölüm × n_q soru (hepsi yalnızca-testte değil), her soruda 3 seçenek, doğru 'a'
create function pg_temp.govde(n_sub int default 3, n_q int default 4, tsize int default 10, title text default 'Yayın bölümü') returns jsonb
language sql as $$
  select jsonb_build_object('title', title, 'target_days', 6, 'test_size', tsize, 'subsections', coalesce((
    select jsonb_agg(jsonb_build_object(
      'id', '50000000-0000-4000-8000-' || lpad(i::text, 12, '0'),
      'title', 'Alt bölüm ' || i,
      'blocks', jsonb_build_array(jsonb_build_object('type', 'heading', 'text', 'Başlık ' || i), jsonb_build_object('type', 'text', 'text', 'gizli ders metni ' || i)),
      'questions', coalesce((select jsonb_agg(jsonb_build_object(
          'id', '60000000-0000-4000-8000-' || lpad((i * 100 + j)::text, 12, '0'),
          'text', 'Soru ' || i || '.' || j,
          'options', jsonb_build_array(jsonb_build_object('id', 'a', 'text', 'Doğru ' || i || j), jsonb_build_object('id', 'b', 'text', 'Yanlış bir ' || i || j), jsonb_build_object('id', 'c', 'text', 'Yanlış iki ' || i || j)),
          'correct', 'a', 'test_only', false) order by j) from generate_series(1, n_q) j), '[]'::jsonb)
    ) order by i) from generate_series(1, n_sub) i), '[]'::jsonb)) $$;
-- Taslağı verilen gövdeyle yazıp yayınlamayı dener; hata iletisini döner (hata yoksa 'hata yok'; hata olursa yazma da geri alınır)
create function pg_temp.yayin_hata(sec uuid, body jsonb) returns text language plpgsql as $$
declare st timestamptz;
begin
  update egitim_drafts set body = yayin_hata.body where section_id = sec;
  select updated_at into st from egitim_drafts where section_id = sec;
  perform egitim_yayinla(sec, st);
  return 'hata yok';
exception when others then return sqlerrm;
end $$;
create function pg_temp.hata(q text) returns text language plpgsql as $$
begin execute q; return 'hata yok'; exception when others then return sqlerrm; end $$;
create function pg_temp.damga(sec uuid) returns timestamptz language sql as $$ select updated_at from egitim_drafts where section_id = sec $$;

-- Yayın sonrası kancası kaydı (v71 gerçek davranışı getirecek)
create table hook_log (n serial, section_id uuid, yeni uuid[]);
create or replace function public.egitim_yayin_sonrasi(p_section uuid, p_new_subsections uuid[]) returns void language plpgsql as $$
begin insert into hook_log (section_id, yeni) values (p_section, p_new_subsections); end $$;

-- ===== Kurulum: iki bölüm (işlevlerle) =====
select tests.as_user(tests.uid('admin'));
create temp table k as select egitim_program_olustur('receptionist') as p;
create temp table s (s1 uuid, s2 uuid);
insert into s (s1) select egitim_bolum_olustur((select p from k), 'Birinci');
update s set s2 = egitim_bolum_olustur((select p from k), 'İkinci');
grant select on k, s to public;  -- diğer roller de okuyabilsin

-- ===== Yetki =====
select tests.as_user(tests.uid('staff'));
select tests.denied('personel yayınlayamaz', format($$select egitim_yayinla(%L, now())$$, (select s1 from s)));
select tests.as_user(tests.uid('supervisor'));
select tests.denied('süpervizör yayınlayamaz', format($$select egitim_yayinla(%L, now())$$, (select s1 from s)));
select tests.as_user(tests.uid('inactive'));
select tests.denied('pasif yönetici yayınlayamaz', format($$select egitim_yayinla(%L, now())$$, (select s1 from s)));
select tests.as_anon();
select tests.denied('anon yayınlayamaz', format($$select egitim_yayinla(%L, now())$$, (select s1 from s)));
select tests.as_user(tests.uid('admin'));
select tests.denied('kanca tarayıcıdan çağrılamaz', format($$select egitim_yayin_sonrasi(%L, '{}')$$, (select s1 from s)));

-- ===== Eksiklik denetimi: her madde ayrı =====
update egitim_drafts set body = pg_temp.govde() where section_id = (select s1 from s);
select tests.check('geçerli gövde yayına hazır (taslak kuralı)', egitim_valid_taslak(pg_temp.govde()), true);
select tests.check('bölüm başlığı boş', pg_temp.yayin_hata((select s1 from s), jsonb_set(pg_temp.govde(), '{title}', '"  "')), 'Yayınlanamadı:' || E'\n' || 'Bölüm başlığı boş.');
select tests.check('alt bölüm yok', pg_temp.yayin_hata((select s1 from s), pg_temp.govde(0)) like '%En az bir alt bölüm%', true);
select tests.check('alt bölüm başlığı boş', pg_temp.yayin_hata((select s1 from s), jsonb_set(pg_temp.govde(), '{subsections,1,title}', '""')) like '%Alt bölüm 2: başlık boş%', true);
select tests.check('ders bloğunda metin veya adım yok', pg_temp.yayin_hata((select s1 from s), jsonb_set(pg_temp.govde(), '{subsections,0,blocks}', '[{"type":"heading","text":"Yalnız başlık"}]')) like '%Alt bölüm 1: dersin en az bir metin veya adımlar bloğu olmalı%', true);
select tests.check('ders bloğu hiç yok', pg_temp.yayin_hata((select s1 from s), jsonb_set(pg_temp.govde(), '{subsections,0,blocks}', '[]')) like '%metin veya adımlar bloğu%', true);
select tests.check('2 soru yetmez (yalnızca testte olmayan)', pg_temp.yayin_hata((select s1 from s), pg_temp.govde(3, 2, 10)) like '%sayısı 3 ile 5 arasında olmalı (şimdi 2)%', true);
select tests.check('6 soru fazla', pg_temp.yayin_hata((select s1 from s), pg_temp.govde(3, 6, 10)) like '%sayısı 3 ile 5 arasında olmalı (şimdi 6)%', true);
select tests.check('yalnızca testte olan sorular alt bölüm sayısına girmez', pg_temp.yayin_hata((select s1 from s),
  jsonb_set(pg_temp.govde(3, 3, 10), '{subsections,0,questions}', (select jsonb_agg(jsonb_set(q, '{test_only}', 'true')) from jsonb_array_elements(pg_temp.govde(3, 5, 10) -> 'subsections' -> 0 -> 'questions') q))) like '%Alt bölüm 1: yalnızca testte olmayan soru sayısı 3 ile 5 arasında olmalı (şimdi 0)%', true);
select tests.check('soru metni boş', pg_temp.yayin_hata((select s1 from s), jsonb_set(pg_temp.govde(), '{subsections,0,questions,2,text}', '" "')) like '%Alt bölüm 1, soru 3: soru metni boş%', true);
select tests.check('1 seçenek yetmez', pg_temp.yayin_hata((select s1 from s), jsonb_set(pg_temp.govde(), '{subsections,2,questions,0,options}', '[{"id":"a","text":"tek"}]')) like '%Alt bölüm 3, soru 1: seçenek sayısı 2 ile 5 arasında olmalı%', true);
select tests.check('seçenek metni boş', pg_temp.yayin_hata((select s1 from s), jsonb_set(pg_temp.govde(), '{subsections,0,questions,0,options,1,text}', '""')) like '%Alt bölüm 1, soru 1: seçenek metni boş%', true);
select tests.check('seçenek metinleri tekrarlı', pg_temp.yayin_hata((select s1 from s), jsonb_set(pg_temp.govde(), '{subsections,0,questions,0,options,1,text}', '"Doğru 11"')) like '%Alt bölüm 1, soru 1: seçenek metinleri tekrarlı%', true);
select tests.check('doğru seçenek yok (null)', pg_temp.yayin_hata((select s1 from s), jsonb_set(pg_temp.govde(), '{subsections,0,questions,0,correct}', 'null')) like '%Alt bölüm 1, soru 1: doğru seçenek seçilmemiş veya seçenekler arasında yok%', true);
select tests.check('doğru seçenek seçeneklerde yok', pg_temp.yayin_hata((select s1 from s), jsonb_set(pg_temp.govde(), '{subsections,0,questions,0,correct}', '"z"')) like '%doğru seçenek seçilmemiş veya seçenekler arasında yok%', true);
select tests.check('seçenek kimlikleri tekrarlı', pg_temp.yayin_hata((select s1 from s), jsonb_set(pg_temp.govde(), '{subsections,0,questions,0,options,1,id}', '"a"')) like '%Alt bölüm 1, soru 1: seçenek kimlikleri tekrarlı%', true);
select tests.check('alt bölüm kimlikleri tekrarlı', pg_temp.yayin_hata((select s1 from s), jsonb_set(pg_temp.govde(), '{subsections,1,id}', '"50000000-0000-4000-8000-000000000001"')) like '%Kimlikler tekrarlı%', true);
select tests.check('soru kimlikleri tekrarlı', pg_temp.yayin_hata((select s1 from s), jsonb_set(pg_temp.govde(), '{subsections,0,questions,1,id}', '"60000000-0000-4000-8000-000000000101"')) like '%Kimlikler tekrarlı%', true);
select tests.check('havuz test sayısından küçük', pg_temp.yayin_hata((select s1 from s), pg_temp.govde(3, 3, 10)) like '%Soru havuzu (9) test soru sayısından (10) az%', true);
select tests.check('havuz 15 isteyen testte 12 soru yetmez', pg_temp.yayin_hata((select s1 from s), pg_temp.govde(3, 4, 15)) like '%Soru havuzu (12) test soru sayısından (15) az%', true);
select tests.check('hata sonrası taslak aynen durur (geri alındı)', (select body = pg_temp.govde() from egitim_drafts where section_id = (select s1 from s)), true);
select tests.check('hiçbir şey yayınlanmadı', (select count(*) from egitim_subsections), 0);
select tests.check('bölüm hâlâ yayınlanmamış', (select published_at is null from egitim_sections where id = (select s1 from s)), true);
-- Hepsi birden bozuk taslak: tek iletide toplanır
select tests.check('tüm eksikler tek iletide toplanır', (select
    m like '%Bölüm başlığı boş%' and m like '%Alt bölüm 1: başlık boş%' and m like '%metin veya adımlar bloğu%'
    and m like '%sayısı 3 ile 5 arasında olmalı (şimdi 2)%' and m like '%soru metni boş%' and m like '%seçenek sayısı 2 ile 5%' and m like '%Soru havuzu%'
  from (select pg_temp.yayin_hata((select s1 from s), jsonb_build_object('title', '', 'target_days', 7, 'test_size', 10, 'subsections', jsonb_build_array(
      jsonb_build_object('id', '50000000-0000-4000-8000-000000000001', 'title', '', 'blocks', '[]'::jsonb, 'questions', jsonb_build_array(
        jsonb_build_object('id', '60000000-0000-4000-8000-000000000101', 'text', '', 'options', '[{"id":"a","text":"x"}]'::jsonb, 'correct', 'a', 'test_only', false),
        jsonb_build_object('id', '60000000-0000-4000-8000-000000000102', 'text', 'q', 'options', '[{"id":"a","text":"x"},{"id":"b","text":"y"}]'::jsonb, 'correct', 'a', 'test_only', false)))))) as m) x), true);

-- ===== Geçerli taslak yayınlanır =====
select tests.fails('yanlış damga reddedilir', format($$select egitim_yayinla(%L, now() - interval '1 hour')$$, (select s1 from s)), 'P0001');
select tests.check('yanlış damga iletisi', pg_temp.hata(format($$select egitim_yayinla(%L, now() - interval '1 hour')$$, (select s1 from s))), 'Taslak değişmiş; sayfayı yenileyin.');
select tests.fails('null damga reddedilir', format($$select egitim_yayinla(%L, null)$$, (select s1 from s)), 'P0001');
select tests.fails('olmayan bölüm yayınlanamaz', $$select egitim_yayinla('e2000000-0000-4000-8000-000000000099', now())$$, 'P0001');
select tests.check('yanlış damga hiçbir şey yazmadı', (select count(*) from egitim_subsections), 0);

update egitim_drafts set body = pg_temp.govde(4, 4, 10, '  Yayında birinci ') where section_id = (select s1 from s);
select egitim_yayinla((select s1 from s), pg_temp.damga((select s1 from s)));
select tests.check('bölüm başlığı (kırpılmış), gün ve test sayısı yazılır', (select title = 'Yayında birinci' and target_days = 6 and test_size = 10 from egitim_sections where id = (select s1 from s)), true);
select tests.check('ilk yayında published_at yazılır', (select published_at is not null from egitim_sections where id = (select s1 from s)), true);
select tests.check('4 alt bölüm oluşur', (select count(*) from egitim_subsections where section_id = (select s1 from s) and archived_at is null), 4);
select tests.check('alt bölümler konuma göre sıralanır', (select string_agg(title, ',' order by sort_order) from egitim_subsections where section_id = (select s1 from s)), 'Alt bölüm 1,Alt bölüm 2,Alt bölüm 3,Alt bölüm 4');
select tests.check('16 soru oluşur, sıra alt bölüm içinde 1..4', (select count(*) = 16 and min(sort_order) = 1 and max(sort_order) = 4 from egitim_questions), true);
select tests.check('ders blokları yazılır', (select jsonb_array_length(blocks) = 2 and blocks -> 1 ->> 'text' = 'gizli ders metni 1' from egitim_subsections where id = '50000000-0000-4000-8000-000000000001'), true);
select tests.check('doğru seçenek ve seçenekler yazılır', (select correct_option = 'a' and options = '[{"id":"a","text":"Doğru 11"},{"id":"b","text":"Yanlış bir 11"},{"id":"c","text":"Yanlış iki 11"}]'::jsonb from egitim_questions where id = '60000000-0000-4000-8000-000000000101'), true);
select tests.check('yayından sonra taslak satırı yok', (select count(*) from egitim_drafts where section_id = (select s1 from s)), 0);
select tests.check('kanca ilk yayında 4 yeni alt bölümle çağrıldı', (select cardinality(yeni) = 4 and yeni @> array['50000000-0000-4000-8000-000000000001', '50000000-0000-4000-8000-000000000004']::uuid[] from hook_log where n = 1), true);
select tests.check('denetimde ders metni ve cevap yok', (select count(*) from audit_log where details::text like '%gizli ders%' or details::text like '%Doğru 11%'), 0);
select tests.check('bölüm yayını denetim satırı yazar', (select count(*) from audit_log where table_name = 'egitim_sections' and action = 'UPDATE' and details ? 'published_at'), 1);
create temp table pub as select published_at from egitim_sections where id = (select s1 from s);
create temp table ids1 as select array_agg(id order by id) as a from egitim_subsections;
create temp table qids1 as select array_agg(id order by id) as a from egitim_questions;

-- ===== İkinci yayın: kimlikler korunur, satırlar çoğalmaz =====
select egitim_taslak_ac((select s1 from s));
select tests.check('taslak canlıdan kurulur (4 alt bölüm)', (select jsonb_array_length(body -> 'subsections') from egitim_drafts where section_id = (select s1 from s)), 4);
select tests.check('canlıdan kurulan taslak yeniden yayına hazır', pg_temp.yayin_hata((select s1 from s), (select body from egitim_drafts where section_id = (select s1 from s))), 'hata yok');
select tests.check('ikinci yayında alt bölüm kimlikleri korunur', (select array_agg(id order by id) = (select a from ids1) from egitim_subsections), true);
select tests.check('ikinci yayında soru kimlikleri korunur', (select array_agg(id order by id) = (select a from qids1) from egitim_questions), true);
select tests.check('ikinci yayında published_at korunur', (select published_at = (select published_at from pub) from egitim_sections where id = (select s1 from s)), true);
select tests.check('kanca ikinci yayında yeni alt bölümsüz çağrıldı', (select cardinality(yeni) = 0 from hook_log where n = 2), true);

-- ===== Çıkarma, taşıma, geri ekleme (İnceleme odağı 2) =====
-- 4. alt bölüm taslaktan çıkar; 1. alt bölümün ilk sorusu 2. alt bölümün sonuna taşınır
select egitim_taslak_ac((select s1 from s));
update egitim_drafts set body = (
    select jsonb_set(jsonb_set(jsonb_set(x, '{subsections}', (x -> 'subsections') - 3),
        '{subsections,1,questions}', (x #> '{subsections,1,questions}') || (x #> '{subsections,0,questions,0}')),
        '{subsections,0,questions}', (x #> '{subsections,0,questions}') - 0)
    from (select body as x from egitim_drafts where section_id = (select s1 from s)) b)
  where section_id = (select s1 from s);
select egitim_yayinla((select s1 from s), pg_temp.damga((select s1 from s)));
select tests.check('çıkarılan alt bölüm arşivlenir (silinmez)', (select archived_at is not null from egitim_subsections where id = '50000000-0000-4000-8000-000000000004'), true);
select tests.check('çıkarılan alt bölümün soruları arşivlenir', (select count(*) from egitim_questions where subsection_id = '50000000-0000-4000-8000-000000000004' and archived_at is null), 0);
select tests.check('arşivli alt bölüm satırı silinmedi', (select count(*) from egitim_subsections), 4);
select tests.check('kalan alt bölümler arşivsiz', (select count(*) from egitim_subsections where archived_at is null), 3);
select tests.check('taşınan soru aynı satır kimliğiyle yeni alt bölümde', (select subsection_id = '50000000-0000-4000-8000-000000000002' and archived_at is null and sort_order = 5 from egitim_questions where id = '60000000-0000-4000-8000-000000000101'), true);
select tests.check('soru satırı sayısı çoğalmadı', (select count(*) from egitim_questions), 16);
select tests.check('1. alt bölümde 3 canlı soru kaldı', (select count(*) from egitim_questions where subsection_id = '50000000-0000-4000-8000-000000000001' and archived_at is null), 3);
select tests.check('kanca taşıma yayınında yeni alt bölüm bildirmedi', (select cardinality(yeni) = 0 from hook_log where n = 3), true);
-- geri ekleme (aynı kimlik): arşiv kalkar; kanca geri gelen alt bölümü "yeni" olarak bildirir
select egitim_taslak_ac((select s1 from s));
update egitim_drafts set body = jsonb_set(body, '{subsections}', (body -> 'subsections') || (pg_temp.govde(4, 4, 10) -> 'subsections' -> 3)) where section_id = (select s1 from s);
select egitim_yayinla((select s1 from s), pg_temp.damga((select s1 from s)));
select tests.check('geri eklenen alt bölümün arşivi kalkar', (select archived_at is null from egitim_subsections where id = '50000000-0000-4000-8000-000000000004'), true);
select tests.check('geri eklenen soruların arşivi kalkar', (select count(*) from egitim_questions where subsection_id = '50000000-0000-4000-8000-000000000004' and archived_at is null), 4);
select tests.check('kanca geri eklenen alt bölümü yeni olarak bildirir', (select yeni = array['50000000-0000-4000-8000-000000000004']::uuid[] from hook_log where n = 4), true);
select tests.check('geri eklenen alt bölüm dördüncü sırada', (select sort_order from egitim_subsections where id = '50000000-0000-4000-8000-000000000004'), 4);
select tests.check('soru satırları hâlâ 16', (select count(*) from egitim_questions), 16);

-- ===== Başka bölümün kimliği =====
select tests.check('başka bölümün alt bölüm kimliği reddedilir', pg_temp.yayin_hata((select s2 from s), pg_temp.govde(3, 4, 10, 'İkinci')) like '%Bir alt bölüm kimliği başka bir bölümde kullanılıyor%', true);
select tests.check('başka bölümün soru kimliği reddedilir', pg_temp.yayin_hata((select s2 from s),
  jsonb_set(pg_temp.govde(3, 4, 10, 'İkinci'), '{subsections}', (select jsonb_agg(jsonb_set(x, '{id}', to_jsonb('70000000-0000-4000-8000-' || lpad(o::text, 12, '0')))) from jsonb_array_elements(pg_temp.govde(3, 4, 10, 'İkinci') -> 'subsections') with ordinality t(x, o)))) like '%Bir soru kimliği başka bir bölümde kullanılıyor%', true);
select tests.check('çakışma ikinci bölümü yayınlamadı', (select published_at is null from egitim_sections where id = (select s2 from s)), true);
select tests.check('çakışma birinci bölümün satırlarını bozmadı', (select count(*) from egitim_subsections where section_id = (select s1 from s) and archived_at is null), 4);
-- Arşivli bölüm yayınlanamaz; manager de yayınlar
select tests.reset();
update egitim_sections set archived_at = now() where id = (select s2 from s);
select tests.as_user(tests.uid('manager'));
select tests.fails('arşivli bölüm yayınlanamaz', format($$select egitim_yayinla(%L, now())$$, (select s2 from s)), 'P0001');
select egitim_taslak_ac((select s1 from s));
select tests.check('manager de yayınlar', pg_temp.yayin_hata((select s1 from s), (select body from egitim_drafts where section_id = (select s1 from s))), 'hata yok');
select tests.reset();
