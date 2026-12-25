-- Eğitim: ÖRNEK Resepsiyonist içeriği (supabase/ornek/ornek_resepsiyonist.sql, migration değildir, yalnızca test dalı için).
-- Üretilmiş dosya hatasız çalışır, yayın kurallarını sağlar, ikinci çalıştırma zararsızdır, başka etkin program varken eklenmez.
select tests.reset();
set client_min_messages = warning;
create function pg_temp.hata(q text) returns text language plpgsql as $$
begin execute q; return 'hata yok'; exception when others then return sqlerrm; end $$;

-- ===== Resepsiyonist için başka bir etkin program varken eklenmez =====
insert into egitim_programs (id, user_group, name) values ('e8000000-0000-4000-8000-000000000001', 'receptionist', 'Gerçek program');
\set ornek_sql `cat supabase/ornek/ornek_resepsiyonist.sql`
select tests.fails('etkin program varken ÖRNEK içerik eklenmez', :'ornek_sql', 'P0001');
select tests.check('hata iletisi açıklayıcı', pg_temp.hata(:'ornek_sql') like 'Bu pozisyon için etkin bir program zaten var%', true);
select tests.check('hiçbir ÖRNEK satırı eklenmedi', (select count(*) from egitim_sections) + (select count(*) from egitim_subsections) + (select count(*) from egitim_questions), 0);
select tests.check('gerçek program dokunulmadı', (select count(*) from egitim_programs), 1);
update egitim_programs set archived_at = now() where id = 'e8000000-0000-4000-8000-000000000001';

-- ===== Arşivli program engel değildir; dosya bir kez çalışır =====
\i supabase/ornek/ornek_resepsiyonist.sql
select tests.check('ÖRNEK program kuruldu: Resepsiyonist, etkin, adı ÖRNEK ile başlar', (select count(*) from egitim_programs where user_group = 'receptionist' and archived_at is null and name like 'ÖRNEK%'), 1);
select tests.check('2 bölüm, ikisi de yayında', (select count(*) from egitim_sections where published_at is not null and archived_at is null), 2);
select tests.check('5 alt bölüm', (select count(*) from egitim_subsections), 5);
select tests.check('24 soru', (select count(*) from egitim_questions), 24);
select tests.check('7 yalnızca-testte sorusu', (select count(*) from egitim_questions where test_only), 7);
select tests.check('bölüm başlıklarının hepsi ÖRNEK ile başlar', (select count(*) from egitim_sections where title not like 'ÖRNEK%'), 0);
select tests.check('alt bölüm başlıklarının hepsi ÖRNEK ile başlar', (select count(*) from egitim_subsections where title not like 'ÖRNEK%'), 0);
select tests.check('her dersin ilk bloğu ÖRNEK uyarısıdır', (select count(*) from egitim_subsections where blocks -> 0 ->> 'type' = 'warning' and blocks -> 0 ->> 'text' like 'ÖRNEK%'), 5);
select tests.check('her bölümün soru havuzu test sayısını karşılar', (select bool_and((select count(*) from egitim_questions q join egitim_subsections a on a.id = q.subsection_id where a.section_id = s.id) >= s.test_size) from egitim_sections s), true);
select tests.check('bölüm sıraları 1 ve 2', (select string_agg(sort_order::text, ',' order by sort_order) from egitim_sections), '1,2');

-- ===== İkinci çalıştırma zararsızdır =====
create temp table once as select (select count(*) from egitim_programs) p, (select count(*) from egitim_sections) s, (select count(*) from egitim_subsections) a, (select count(*) from egitim_questions) q;
\i supabase/ornek/ornek_resepsiyonist.sql
create temp table sonra as select (select count(*) from egitim_programs) p, (select count(*) from egitim_sections) s, (select count(*) from egitim_subsections) a, (select count(*) from egitim_questions) q;
select tests.check('ikinci çalıştırma satır sayılarını değiştirmedi', (select count(*) from once o join sonra n on (o.p, o.s, o.a, o.q) = (n.p, n.s, n.a, n.q)), 1);

-- ===== Canlı içerikten kurulan taslak yayın kurallarını geçer (SQL tarafında da eksiksiz) =====
create function pg_temp.yayin_hata(sec uuid) returns text language plpgsql as $$
declare st timestamptz;
begin
  perform egitim_taslak_ac(sec);
  select updated_at into st from egitim_drafts where section_id = sec;
  perform egitim_yayinla(sec, st);
  return 'hata yok';
exception when others then return sqlerrm;
end $$;
select tests.as_user(tests.uid('admin'));
select tests.check('1. bölüm yeniden yayınlanabilir (eksik yok)', pg_temp.yayin_hata((select id from egitim_sections where sort_order = 1 and archived_at is null)), 'hata yok');
select tests.check('2. bölüm yeniden yayınlanabilir (eksik yok)', pg_temp.yayin_hata((select id from egitim_sections where sort_order = 2 and archived_at is null)), 'hata yok');
select tests.reset();
select tests.check('yeniden yayından sonra da 24 soru, 5 alt bölüm', (select count(*) from egitim_questions) * 100 + (select count(*) from egitim_subsections), 2405);
