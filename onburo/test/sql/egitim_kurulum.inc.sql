-- Eğitim Aşama 2 testlerinin ortak kurulumu. Her test dosyası başında `\i test/sql/egitim_kurulum.inc.sql` ile çağırır
-- (run.sh yalnızca *.test.sql dosyalarını çalıştırır; bu dosya kendi başına çalışmaz). postgres olarak çalışır, doğrudan insert eder
-- (yayın doğrulamalarından geçmez); test dosyasının işleminde durur ve geri alınır.
--
-- Kişiler (stub.sql'dekilere ek): tests.uid2(...)
--   sleader   Shift Leader (mentor olabilir)          staff2   ikinci resepsiyonist     staff3   üçüncü resepsiyonist
--   super2    ikinci süpervizör (mentor olabilir)     imentor  PASİF süpervizör         istaff   PASİF resepsiyonist
--   bellboy   Bellboy (programı bu kurulumda yok)
-- İçerik: resepsiyonist programı P (e2000000-...-01), üç bölüm:
--   SA ...11 (sıra 1, 5 gün, test 10, yayında): A1 ...21 (4 soru + 1 yalnızca testte), A2 ...22 (4 soru + 1 yalnızca testte)  -> havuz tam 10
--   SB ...12 (sıra 2, 7 gün, test 10, yayında): B1 ...23 (3 soru)
--   SC ...13 (sıra 3, 3 gün, test 10, YAYINDA DEĞİL): C1 ...24 (1 soru)
-- Her sorunun seçenekleri a, b, c; doğru seçenek sırayla a, b, c, a ... Doğru ve yanlış seçenekler egitim_cevap geçici tablosunda
-- (testler tarayıcının bilmediği bilgiyi buradan alır).
select tests.reset();

insert into public.profiles (id, full_name, role, user_group, active) values
  ('aaaaaaaa-0000-0000-0000-000000000006', 'Shift Leader Deneme', 'supervisor',   'shift_leader', true),
  ('aaaaaaaa-0000-0000-0000-000000000007', 'Resepsiyonist İki',   'receptionist', 'receptionist', true),
  ('aaaaaaaa-0000-0000-0000-000000000008', 'Pasif Süpervizör',    'supervisor',   'supervisor',   false),
  ('aaaaaaaa-0000-0000-0000-000000000009', 'Resepsiyonist Üç',    'receptionist', 'receptionist', true),
  ('aaaaaaaa-0000-0000-0000-00000000000a', 'Pasif Resepsiyonist', 'receptionist', 'receptionist', false),
  ('aaaaaaaa-0000-0000-0000-00000000000b', 'Bellboy Deneme',      'receptionist', 'bellboy',      true),
  ('aaaaaaaa-0000-0000-0000-00000000000c', 'Süpervizör İki',      'supervisor',   'supervisor',   true);

create function tests.uid2(who text) returns uuid language sql immutable as $$
  select case who
    when 'sleader' then 'aaaaaaaa-0000-0000-0000-000000000006'::uuid
    when 'staff2' then 'aaaaaaaa-0000-0000-0000-000000000007'::uuid
    when 'imentor' then 'aaaaaaaa-0000-0000-0000-000000000008'::uuid
    when 'staff3' then 'aaaaaaaa-0000-0000-0000-000000000009'::uuid
    when 'istaff' then 'aaaaaaaa-0000-0000-0000-00000000000a'::uuid
    when 'bellboy' then 'aaaaaaaa-0000-0000-0000-00000000000b'::uuid
    when 'super2' then 'aaaaaaaa-0000-0000-0000-00000000000c'::uuid
    else tests.uid(who)
  end $$;

-- Bugün (Europe/Nicosia), atama kuralıyla aynı tanım
create function tests.bugun() returns date language sql stable as $$
  select (now() at time zone 'Europe/Nicosia')::date $$;

insert into egitim_programs (id, user_group, name) values
  ('e2000000-0000-4000-8000-000000000001', 'receptionist', 'ÖRNEK Resepsiyonist');
insert into egitim_sections (id, program_id, title, sort_order, target_days, test_size, published_at) values
  ('e2000000-0000-4000-8000-000000000011', 'e2000000-0000-4000-8000-000000000001', 'Bölüm A', 1, 5, 10, now()),
  ('e2000000-0000-4000-8000-000000000012', 'e2000000-0000-4000-8000-000000000001', 'Bölüm B', 2, 7, 10, now()),
  ('e2000000-0000-4000-8000-000000000013', 'e2000000-0000-4000-8000-000000000001', 'Bölüm C', 3, 3, 10, null);
insert into egitim_subsections (id, section_id, title, sort_order, blocks) values
  ('e2000000-0000-4000-8000-000000000021', 'e2000000-0000-4000-8000-000000000011', 'A1', 1, '[{"type":"text","text":"ders a1"}]'),
  ('e2000000-0000-4000-8000-000000000022', 'e2000000-0000-4000-8000-000000000011', 'A2', 2, '[{"type":"text","text":"ders a2"}]'),
  ('e2000000-0000-4000-8000-000000000023', 'e2000000-0000-4000-8000-000000000012', 'B1', 1, '[{"type":"text","text":"ders b1"}]'),
  ('e2000000-0000-4000-8000-000000000024', 'e2000000-0000-4000-8000-000000000013', 'C1', 1, '[{"type":"text","text":"ders c1"}]');

-- (kimlik, alt bölüm, sıra, yalnızca testte, doğru seçenek)
insert into egitim_questions (id, subsection_id, body, options, correct_option, test_only, sort_order)
select ('e2000000-0000-4000-8000-0000000000' || q.k)::uuid, ('e2000000-0000-4000-8000-0000000000' || q.ss)::uuid,
       'Soru ' || q.k || '?',
       '[{"id":"a","text":"Seçenek A"},{"id":"b","text":"Seçenek B"},{"id":"c","text":"Seçenek C"}]'::jsonb,
       q.dogru, q.tonly, q.ord
from (values
  ('31', '21', 1, false, 'a'), ('32', '21', 2, false, 'b'), ('33', '21', 3, false, 'c'), ('34', '21', 4, false, 'a'), ('35', '21', 5, true, 'b'),
  ('36', '22', 1, false, 'c'), ('37', '22', 2, false, 'a'), ('38', '22', 3, false, 'b'), ('39', '22', 4, false, 'c'), ('3a', '22', 5, true, 'a'),
  ('3b', '23', 1, false, 'b'), ('3c', '23', 2, false, 'c'), ('3d', '23', 3, false, 'a'),
  ('3e', '24', 1, false, 'b')
) as q(k, ss, ord, tonly, dogru);

create temp table egitim_cevap as
  select id as question_id, correct_option as dogru, case correct_option when 'a' then 'b' else 'a' end as yanlis from egitim_questions;
grant select on egitim_cevap to public;

-- İşlevin hata metnini döndürür (hata yoksa 'hata yok')
create function pg_temp.hata(q text) returns text language plpgsql as $$
begin execute q; return 'hata yok'; exception when others then return sqlerrm; end $$;
grant execute on function pg_temp.hata(text) to public;
