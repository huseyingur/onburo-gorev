-- Eğitim Aşama 2: bölüm testi (egitim_test_baslat, egitim_test_gonder). Geçme notu 80; sorular veritabanında çekilir; doğru cevap dönmez.
\i test/sql/egitim_kurulum.inc.sql

create function pg_temp.anahtarlar(j jsonb) returns setof text language plpgsql as $$
declare k text; v jsonb; e jsonb;
begin
  if jsonb_typeof(j) = 'object' then
    for k, v in select * from jsonb_each(j) loop
      return next k;
      return query select * from pg_temp.anahtarlar(v);
    end loop;
  elsif jsonb_typeof(j) = 'array' then
    for e in select * from jsonb_array_elements(j) loop
      return query select * from pg_temp.anahtarlar(e);
    end loop;
  end if;
end $$;
grant execute on function pg_temp.anahtarlar(jsonb) to public;

-- Testteki tüm soruları doğru, p_yanlis listesindekileri yanlış cevaplayan cevap listesi (doğruyu egitim_cevap bilir; personel bilmez)
create function pg_temp.cevaplar(p_test uuid, p_yanlis uuid[] default '{}') returns jsonb language sql security definer as $$
  select coalesce(jsonb_agg(jsonb_build_object('soru_id', i.question_id,
    'secenek_id', case when i.question_id = any (p_yanlis) then c.yanlis else c.dogru end) order by i.position), '[]'::jsonb)
  from egitim_test_items i join egitim_cevap c on c.question_id = i.question_id where i.test_id = p_test $$;
grant execute on function pg_temp.cevaplar(uuid, uuid[]) to public;
-- İlk k konumdaki soru doğru, kalanı yanlış
create function pg_temp.k_dogru(p_test uuid, k int) returns jsonb language sql security definer as $$
  select coalesce(jsonb_agg(jsonb_build_object('soru_id', i.question_id,
    'secenek_id', case when i.position <= k then c.dogru else c.yanlis end) order by i.position), '[]'::jsonb)
  from egitim_test_items i join egitim_cevap c on c.question_id = i.question_id where i.test_id = p_test $$;
grant execute on function pg_temp.k_dogru(uuid, int) to public;
-- E1'i başlangıç durumuna döndürür: testler silinir, alt bölümler tamamlanmış (tur 1), bölüm testi geçilmemiş
create function pg_temp.sifirla() returns void language sql security definer as $$
  delete from egitim_test_items;
  delete from egitim_tests;
  update egitim_section_progress set test_passed_at = null, mentor_ok_at = null, mentor_ok_by = null where assignment_id = 'e6000000-0000-4000-8000-000000000001';
  update egitim_subsection_progress set round = 1, completed_at = now(), excluded = false where assignment_id = 'e6000000-0000-4000-8000-000000000001' $$;
grant execute on function pg_temp.sifirla() to public;

-- ===== Veri =====
-- E1 staff   : A bölümü açık, iki alt bölüm de tamamlandı (test hazır)
-- E2 staff2  : A bölümü açık, hiçbir alt bölüm bitmedi
-- E3 staff3  : A bölümü yarın açılacak
-- E4 bellboy : iptal edilmiş
insert into egitim_assignments (id, profile_id, program_id, mentor_id, start_date, closed_at, closed_reason) values
  ('e6000000-0000-4000-8000-000000000001', tests.uid('staff'),    'e2000000-0000-4000-8000-000000000001', tests.uid('supervisor'), tests.bugun() - 1, null, null),
  ('e6000000-0000-4000-8000-000000000002', tests.uid2('staff2'),  'e2000000-0000-4000-8000-000000000001', null, tests.bugun() - 1, null, null),
  ('e6000000-0000-4000-8000-000000000003', tests.uid2('staff3'),  'e2000000-0000-4000-8000-000000000001', null, tests.bugun() + 1, null, null),
  ('e6000000-0000-4000-8000-000000000004', tests.uid2('bellboy'), 'e2000000-0000-4000-8000-000000000001', null, tests.bugun() - 9, now() - interval '1 day', 'iptal');
insert into egitim_section_progress (assignment_id, section_id, opened_at, due_on) values
  ('e6000000-0000-4000-8000-000000000001', 'e2000000-0000-4000-8000-000000000011', now() - interval '1 day', tests.bugun() + 4),
  ('e6000000-0000-4000-8000-000000000002', 'e2000000-0000-4000-8000-000000000011', now() - interval '1 day', tests.bugun() + 4),
  ('e6000000-0000-4000-8000-000000000003', 'e2000000-0000-4000-8000-000000000011', now() + interval '1 day', tests.bugun() + 6),
  ('e6000000-0000-4000-8000-000000000004', 'e2000000-0000-4000-8000-000000000011', now() - interval '9 days', tests.bugun() - 4);
insert into egitim_subsection_progress (assignment_id, subsection_id, round, completed_at) values
  ('e6000000-0000-4000-8000-000000000001', 'e2000000-0000-4000-8000-000000000021', 1, now() - interval '12 hours'),
  ('e6000000-0000-4000-8000-000000000001', 'e2000000-0000-4000-8000-000000000022', 1, now() - interval '6 hours'),
  ('e6000000-0000-4000-8000-000000000002', 'e2000000-0000-4000-8000-000000000021', 1, now() - interval '6 hours'),
  ('e6000000-0000-4000-8000-000000000004', 'e2000000-0000-4000-8000-000000000021', 1, now() - interval '6 hours'),
  ('e6000000-0000-4000-8000-000000000004', 'e2000000-0000-4000-8000-000000000022', 1, now() - interval '6 hours');

-- ===== Yetki ve sahiplik =====
select tests.as_anon();
select tests.denied('anon egitim_test_baslat çağıramaz', $$select egitim_test_baslat('e6000000-0000-4000-8000-000000000001', 'e2000000-0000-4000-8000-000000000011')$$);
select tests.denied('anon egitim_test_gonder çağıramaz', $$select egitim_test_gonder('e4000000-0000-4000-8000-000000000001', '[]')$$);
select tests.as_user(tests.uid2('staff2'));
select tests.check('başkasının ataması için test başlatılamaz', pg_temp.hata($$select egitim_test_baslat('e6000000-0000-4000-8000-000000000001', 'e2000000-0000-4000-8000-000000000011')$$), 'Atama bulunamadı.');
select tests.check('olmayan test gönderilemez', pg_temp.hata($$select egitim_test_gonder('99999999-0000-4000-8000-000000000000', '[]')$$), 'Test bulunamadı.');

-- ===== Başlatma kuralları =====
select tests.check('alt bölümler bitmeden test başlamaz', pg_temp.hata($$select egitim_test_baslat('e6000000-0000-4000-8000-000000000002', 'e2000000-0000-4000-8000-000000000011')$$), 'Önce tüm alt bölümleri tamamlayın.');
select tests.as_user(tests.uid2('staff3'));
select tests.check('başlangıcı gelmemiş atamada test başlamaz', pg_temp.hata($$select egitim_test_baslat('e6000000-0000-4000-8000-000000000003', 'e2000000-0000-4000-8000-000000000011')$$), 'Bu bölüm henüz açılmadı.');
select tests.as_user(tests.uid2('bellboy'));
select tests.check('iptal edilmiş atamada test başlamaz', pg_temp.hata($$select egitim_test_baslat('e6000000-0000-4000-8000-000000000004', 'e2000000-0000-4000-8000-000000000011')$$), 'Bu atama kapatıldı.');
select tests.as_user(tests.uid('staff'));
select tests.check('açılmamış bölümün testi başlamaz (B)', pg_temp.hata($$select egitim_test_baslat('e6000000-0000-4000-8000-000000000001', 'e2000000-0000-4000-8000-000000000012')$$), 'Bu bölüm henüz açılmadı.');
select tests.check('atamanın programında olmayan bölüm', pg_temp.hata($$select egitim_test_baslat('e6000000-0000-4000-8000-000000000001', '99999999-0000-4000-8000-000000000000')$$), 'Bölüm bulunamadı.');
select tests.check('test hazır görünür', (select egitim_alt_bolumler('e6000000-0000-4000-8000-000000000001', 'e2000000-0000-4000-8000-000000000011') -> 'test' ->> 'durum'), 'hazir');

-- ===== Başlatma: soru çekimi =====
create temp table b1 as select egitim_test_baslat('e6000000-0000-4000-8000-000000000001', 'e2000000-0000-4000-8000-000000000011') as r;
select tests.check('havuz 10 = test_size 10: 10 soru çekildi', (select jsonb_array_length(r -> 'sorular') from b1), 10);
select tests.check('her soruda 3 seçenek', (select count(*) from b1, jsonb_array_elements(r -> 'sorular') s where jsonb_array_length(s -> 'secenekler') = 3), 10);
select tests.check('başlatma çıktısında doğru cevap anahtarı yok', (select count(*) from b1, pg_temp.anahtarlar(r) k where k ~* 'correct|dogru|answer|cevap'), 0);
select tests.check('başlatma çıktısı yalnızca test_id ve sorular içerir', (select string_agg(k, ',' order by k) from b1, jsonb_object_keys(r) k), 'sorular,test_id');
select tests.check('test durumu açık deneme', (select egitim_alt_bolumler('e6000000-0000-4000-8000-000000000001', 'e2000000-0000-4000-8000-000000000011') -> 'test' ->> 'durum'), 'acik_deneme');
-- Aynı kişi ikinci kez başlatırsa aynı testi ve aynı soru sırasını alır
create temp table b1b as select egitim_test_baslat('e6000000-0000-4000-8000-000000000001', 'e2000000-0000-4000-8000-000000000011') as r;
select tests.check('ikinci başlatma aynı test', (select (select r ->> 'test_id' from b1) = (select r ->> 'test_id' from b1b)), true);
select tests.check('ikinci başlatma aynı sorular aynı sırada', (select (select jsonb_agg(s ->> 'id') from b1, jsonb_array_elements(r -> 'sorular') s) = (select jsonb_agg(s ->> 'id') from b1b, jsonb_array_elements(r -> 'sorular') s)), true);
select tests.check('ikinci başlatma aynı seçenek sırası', (select (select r -> 'sorular' from b1) = (select r -> 'sorular' from b1b)), true);
select tests.reset();
select tests.check('tek deneme yazıldı', (select count(*) from egitim_tests where assignment_id = 'e6000000-0000-4000-8000-000000000001'), 1);
select tests.check('10 test sorusu, konumlar 1..10', (select count(*) from egitim_test_items where test_id = (select (r ->> 'test_id')::uuid from b1) and position between 1 and 10), 10);
select tests.check('yalnızca testte olan sorular havuzda (35 ve 3a çekildi)', (select count(*) from egitim_test_items where test_id = (select (r ->> 'test_id')::uuid from b1) and question_id in ('e2000000-0000-4000-8000-000000000035', 'e2000000-0000-4000-8000-00000000003a')), 2);
select tests.check('seçenek sırası her soruda 3 kimliğin permütasyonu', (select count(*) from egitim_test_items i where i.test_id = (select (r ->> 'test_id')::uuid from b1)
  and (select string_agg(x, ',' order by x) from jsonb_array_elements_text(i.option_order) x) = 'a,b,c'), 10);
select tests.check('doğru cevap yok: chosen ve correct boş', (select count(*) from egitim_test_items where test_id = (select (r ->> 'test_id')::uuid from b1) and (chosen_option is not null or correct is not null)), 0);
select tests.check('deneme numarası 1, gönderilmedi', (select attempt_no::text || '/' || (submitted_at is null)::text from egitim_tests where id = (select (r ->> 'test_id')::uuid from b1)), '1/true');

-- ===== Gönderme: doğrulama =====
select tests.as_user(tests.uid('staff'));
select tests.check('yabancı soru kimliği reddedilir', pg_temp.hata(format($$select egitim_test_gonder(%L, '[{"soru_id":"e2000000-0000-4000-8000-00000000003b","secenek_id":"a"}]')$$, (select r ->> 'test_id' from b1))), 'Cevaplar bu teste ait değil.');
select tests.check('aynı soru iki kez cevaplanamaz', pg_temp.hata(format($$select egitim_test_gonder(%L, %L)$$, (select r ->> 'test_id' from b1),
  (select jsonb_build_array(jsonb_build_object('soru_id', s ->> 'id', 'secenek_id', 'a'), jsonb_build_object('soru_id', s ->> 'id', 'secenek_id', 'b')) from b1, jsonb_array_elements(r -> 'sorular') s limit 1)::text)), 'Cevaplar geçersiz.');
select tests.check('soruda olmayan seçenek reddedilir', pg_temp.hata(format($$select egitim_test_gonder(%L, %L)$$, (select r ->> 'test_id' from b1),
  (select jsonb_build_array(jsonb_build_object('soru_id', s ->> 'id', 'secenek_id', 'z')) from b1, jsonb_array_elements(r -> 'sorular') s limit 1)::text)), 'Geçersiz seçenek.');
select tests.check('dizi olmayan cevap reddedilir', pg_temp.hata(format($$select egitim_test_gonder(%L, '{"a":1}')$$, (select r ->> 'test_id' from b1))), 'Cevaplar geçersiz.');
select tests.check('null cevap reddedilir', pg_temp.hata(format($$select egitim_test_gonder(%L, null)$$, (select r ->> 'test_id' from b1))), 'Cevaplar geçersiz.');
select tests.check('soru kimliği olmayan öğe reddedilir', pg_temp.hata(format($$select egitim_test_gonder(%L, '[{"secenek_id":"a"}]')$$, (select r ->> 'test_id' from b1))), 'Cevaplar geçersiz.');
select tests.check('uuid olmayan soru kimliği reddedilir', pg_temp.hata(format($$select egitim_test_gonder(%L, '[{"soru_id":"x","secenek_id":"a"}]')$$, (select r ->> 'test_id' from b1))), 'Cevaplar geçersiz.');
select tests.as_user(tests.uid2('staff2'));
select tests.check('başkasının testini gönderemez', pg_temp.hata(format($$select egitim_test_gonder(%L, '[]')$$, (select r ->> 'test_id' from b1))), 'Test bulunamadı.');
select tests.reset();
select tests.check('reddedilen gönderimler testi değiştirmedi', (select (submitted_at is null)::text from egitim_tests where id = (select (r ->> 'test_id')::uuid from b1)), 'true');

-- ===== Eksik cevap yanlış sayılır; hiç cevap yok: 0 puan =====
select tests.as_user(tests.uid('staff'));
create temp table g0 as select egitim_test_gonder((select r ->> 'test_id' from b1)::uuid, '[]') as r;
select tests.check('hiç cevap yok: puan 0', (select r ->> 'puan' from g0), '0');
select tests.check('hiç cevap yok: geçmedi', (select r ->> 'gecti' from g0), 'false');
select tests.check('hiç cevap yok: iki alt bölüm de tekrar', (select jsonb_array_length(r -> 'tekrar') from g0), 2);
select tests.check('sonuçta doğru cevap anahtarı yok', (select count(*) from g0, pg_temp.anahtarlar(r) k where k ~* 'correct|dogru|answer|cevap'), 0);
select tests.check('sonuç yalnızca puan, gecti, tekrar', (select string_agg(k, ',' order by k) from g0, jsonb_object_keys(r) k), 'gecti,puan,tekrar');
select tests.check('çift gönderim reddedilir', pg_temp.hata(format($$select egitim_test_gonder(%L, '[]')$$, (select r ->> 'test_id' from b1))), 'Bu test zaten gönderildi.');
select tests.reset();
select tests.check('puan ve geçti yazıldı', (select score::text || '/' || passed::text from egitim_tests where id = (select (r ->> 'test_id')::uuid from b1)), '0/false');
select tests.check('eksik cevaplar yanlış yazıldı', (select count(*) from egitim_test_items where test_id = (select (r ->> 'test_id')::uuid from b1) and correct is false and chosen_option is null), 10);
select tests.check('her iki alt bölüm tekrara alındı: tur 2, tamamlanmamış', (select count(*) from egitim_subsection_progress where assignment_id = 'e6000000-0000-4000-8000-000000000001' and round = 2 and completed_at is null), 2);
select tests.check('tekrar listesi testte saklandı (2 alt bölüm)', (select cardinality(repeat_subsections) from egitim_tests where id = (select (r ->> 'test_id')::uuid from b1)), 2);
select tests.check('bölüm testi geçilmedi', (select test_passed_at is null from egitim_section_progress where assignment_id = 'e6000000-0000-4000-8000-000000000001'), true);

-- Kalınca alt bölümler tamamlanmadan yeni test başlamaz; tekrar edilen alt bölümler yeni turda cevaplanır
select tests.as_user(tests.uid('staff'));
select tests.check('kaldıktan sonra yeni test, tekrar bitmeden başlamaz', pg_temp.hata($$select egitim_test_baslat('e6000000-0000-4000-8000-000000000001', 'e2000000-0000-4000-8000-000000000011')$$), 'Önce tüm alt bölümleri tamamlayın.');
select tests.check('test durumu kilitli, son puan 0, tekrar 2', (select (t ->> 'durum') || '/' || (t ->> 'son_puan') || '/' || jsonb_array_length(t -> 'tekrar') from (select egitim_alt_bolumler('e6000000-0000-4000-8000-000000000001', 'e2000000-0000-4000-8000-000000000011') -> 'test' as t) x), 'kilitli/0/2');
select tests.check('tur 2 soruları yeniden sorulur (A1 kalan 4)', (select egitim_soru_sonraki('e6000000-0000-4000-8000-000000000001', 'e2000000-0000-4000-8000-000000000021') ->> 'kalan'), '4');
select tests.check('A1 tur 2: soru 31', (select egitim_soru_cevapla('e6000000-0000-4000-8000-000000000001', 'e2000000-0000-4000-8000-000000000031', 'a') ->> 'dogru'), 'true');
select tests.check('A1 tur 2: soru 32', (select egitim_soru_cevapla('e6000000-0000-4000-8000-000000000001', 'e2000000-0000-4000-8000-000000000032', 'b') ->> 'dogru'), 'true');
select tests.check('A1 tur 2: soru 33', (select egitim_soru_cevapla('e6000000-0000-4000-8000-000000000001', 'e2000000-0000-4000-8000-000000000033', 'c') ->> 'dogru'), 'true');
select tests.check('A1 tur 2 bitti', (select egitim_soru_cevapla('e6000000-0000-4000-8000-000000000001', 'e2000000-0000-4000-8000-000000000034', 'a') ->> 'alt_bolum_bitti'), 'true');
select tests.check('A2 tur 2: 36', (select egitim_soru_cevapla('e6000000-0000-4000-8000-000000000001', 'e2000000-0000-4000-8000-000000000036', 'c') ->> 'dogru'), 'true');
select tests.check('A2 tur 2: 37', (select egitim_soru_cevapla('e6000000-0000-4000-8000-000000000001', 'e2000000-0000-4000-8000-000000000037', 'a') ->> 'dogru'), 'true');
select tests.check('A2 tur 2: 38', (select egitim_soru_cevapla('e6000000-0000-4000-8000-000000000001', 'e2000000-0000-4000-8000-000000000038', 'b') ->> 'dogru'), 'true');
select tests.check('A2 tur 2 bitti', (select egitim_soru_cevapla('e6000000-0000-4000-8000-000000000001', 'e2000000-0000-4000-8000-000000000039', 'c') ->> 'alt_bolum_bitti'), 'true');
create temp table b2 as select egitim_test_baslat('e6000000-0000-4000-8000-000000000001', 'e2000000-0000-4000-8000-000000000011') as r;
select tests.check('tekrardan sonra yeni test açılır (farklı kimlik)', (select (select r ->> 'test_id' from b2) <> (select r ->> 'test_id' from b1)), true);
select tests.reset();
select tests.check('yeni deneme numarası 2', (select attempt_no from egitim_tests where id = (select (r ->> 'test_id')::uuid from b2)), 2);
select tests.check('eski test olduğu gibi duruyor (gönderilmiş, 0 puan)', (select score::text || '/' || (submitted_at is not null)::text from egitim_tests where id = (select (r ->> 'test_id')::uuid from b1)), '0/true');
select tests.check('tur 2 cevapları round 2 ile yazıldı', (select count(*) from egitim_answers where assignment_id = 'e6000000-0000-4000-8000-000000000001' and round = 2 and correct), 8);

-- ===== Sonuç sınırları: 10 soruda 8 doğru geçer, 7 doğru kalır =====
select pg_temp.sifirla();
select tests.as_user(tests.uid('staff'));
create temp table k1 as select egitim_test_baslat('e6000000-0000-4000-8000-000000000001', 'e2000000-0000-4000-8000-000000000011') as r;
create temp table k1g as select egitim_test_gonder((select r ->> 'test_id' from k1)::uuid, pg_temp.k_dogru((select r ->> 'test_id' from k1)::uuid, 7)) as r;
select tests.check('10 soruda 7 doğru: 70, kalır', (select (r ->> 'puan') || '/' || (r ->> 'gecti') from k1g), '70/false');
select tests.check('kalınca yalnızca yanlışların alt bölümleri tekrar: en az 1, en çok 2', (select jsonb_array_length(r -> 'tekrar') between 1 and 2 from k1g), true);
select tests.reset();
select pg_temp.sifirla();
select tests.as_user(tests.uid('staff'));
create temp table k2 as select egitim_test_baslat('e6000000-0000-4000-8000-000000000001', 'e2000000-0000-4000-8000-000000000011') as r;
create temp table k2g as select egitim_test_gonder((select r ->> 'test_id' from k2)::uuid, pg_temp.k_dogru((select r ->> 'test_id' from k2)::uuid, 8)) as r;
select tests.check('10 soruda 8 doğru: 80, geçer', (select (r ->> 'puan') || '/' || (r ->> 'gecti') from k2g), '80/true');
select tests.check('geçince tekrar listesi boş', (select jsonb_array_length(r -> 'tekrar') from k2g), 0);
select tests.check('geçince bölüm: mentor_bekliyor', (select b ->> 'durum' from egitim_benim() r, jsonb_array_elements(r -> 'bolumler') b where b ->> 'id' = 'e2000000-0000-4000-8000-000000000011'), 'mentor_bekliyor');
select tests.check('test durumu gecti, son puan 80', (select (t ->> 'durum') || '/' || (t ->> 'son_puan') from (select egitim_alt_bolumler('e6000000-0000-4000-8000-000000000001', 'e2000000-0000-4000-8000-000000000011') -> 'test' as t) x), 'gecti/80');
select tests.check('geçildikten sonra yeni test başlatılamaz', pg_temp.hata($$select egitim_test_baslat('e6000000-0000-4000-8000-000000000001', 'e2000000-0000-4000-8000-000000000011')$$), 'Bu bölümün testi zaten geçildi.');
select tests.check('geçilen test tekrar gönderilemez', pg_temp.hata(format($$select egitim_test_gonder(%L, '[]')$$, (select r ->> 'test_id' from k2))), 'Bu test zaten gönderildi.');
select tests.reset();
select tests.check('test_passed_at yazıldı', (select test_passed_at is not null from egitim_section_progress where assignment_id = 'e6000000-0000-4000-8000-000000000001'), true);
select tests.check('geçilen testte alt bölümler tamamlanmış kaldı', (select count(*) from egitim_subsection_progress where assignment_id = 'e6000000-0000-4000-8000-000000000001' and completed_at is not null and round = 1), 2);
select tests.check('test_passed_at denetim kaydına düştü', (select count(*) from audit_log where table_name = 'egitim_section_progress' and action = 'UPDATE' and details ? 'test_passed_at'), 1);
-- Geçmiş hedef tarihte bile testi geçen geciken sayılmaz
update egitim_section_progress set due_on = tests.bugun() - 3 where assignment_id = 'e6000000-0000-4000-8000-000000000001';
select tests.as_user(tests.uid('staff'));
select tests.check('testi geçip mentor onayı bekleyen geciken sayılmaz (due_on geçmiş)', (select (b ->> 'durum') || '/' || (b ->> 'geciken') from egitim_benim() r, jsonb_array_elements(r -> 'bolumler') b where b ->> 'id' = 'e2000000-0000-4000-8000-000000000011'), 'mentor_bekliyor/false');
-- Mentor onayladıysa yeni test başlatılamaz
select tests.reset();
update egitim_section_progress set mentor_ok_at = now(), mentor_ok_by = tests.uid('supervisor') where assignment_id = 'e6000000-0000-4000-8000-000000000001';
select tests.as_user(tests.uid('staff'));
select tests.check('mentor onaylı bölümde yeni test başlatılamaz', pg_temp.hata($$select egitim_test_baslat('e6000000-0000-4000-8000-000000000001', 'e2000000-0000-4000-8000-000000000011')$$), 'Bu bölüm tamamlandı.');

-- ===== 13 soruluk test: 11 doğru %85 geçer, 10 doğru %77 kalır =====
select tests.reset();
select pg_temp.sifirla();
insert into egitim_questions (id, subsection_id, body, options, correct_option, test_only, sort_order) values
  ('e2000000-0000-4000-8000-0000000000c1', 'e2000000-0000-4000-8000-000000000022', 'Ek soru 1?', '[{"id":"a","text":"A"},{"id":"b","text":"B"},{"id":"c","text":"C"}]', 'a', true, 6),
  ('e2000000-0000-4000-8000-0000000000c2', 'e2000000-0000-4000-8000-000000000022', 'Ek soru 2?', '[{"id":"a","text":"A"},{"id":"b","text":"B"},{"id":"c","text":"C"}]', 'b', true, 7),
  ('e2000000-0000-4000-8000-0000000000c3', 'e2000000-0000-4000-8000-000000000022', 'Ek soru 3?', '[{"id":"a","text":"A"},{"id":"b","text":"B"},{"id":"c","text":"C"}]', 'c', true, 8);
insert into egitim_cevap values
  ('e2000000-0000-4000-8000-0000000000c1', 'a', 'b'), ('e2000000-0000-4000-8000-0000000000c2', 'b', 'a'), ('e2000000-0000-4000-8000-0000000000c3', 'c', 'a');
update egitim_sections set test_size = 13 where id = 'e2000000-0000-4000-8000-000000000011';
select tests.as_user(tests.uid('staff'));
create temp table m1 as select egitim_test_baslat('e6000000-0000-4000-8000-000000000001', 'e2000000-0000-4000-8000-000000000011') as r;
select tests.check('havuz 13, test_size 13: 13 soru', (select jsonb_array_length(r -> 'sorular') from m1), 13);
create temp table m1g as select egitim_test_gonder((select r ->> 'test_id' from m1)::uuid, pg_temp.k_dogru((select r ->> 'test_id' from m1)::uuid, 11)) as r;
select tests.check('13 soruda 11 doğru: 85, geçer', (select (r ->> 'puan') || '/' || (r ->> 'gecti') from m1g), '85/true');
select tests.reset();
select pg_temp.sifirla();
select tests.as_user(tests.uid('staff'));
create temp table m2 as select egitim_test_baslat('e6000000-0000-4000-8000-000000000001', 'e2000000-0000-4000-8000-000000000011') as r;
create temp table m2g as select egitim_test_gonder((select r ->> 'test_id' from m2)::uuid, pg_temp.k_dogru((select r ->> 'test_id' from m2)::uuid, 10)) as r;
select tests.check('13 soruda 10 doğru: 77, kalır', (select (r ->> 'puan') || '/' || (r ->> 'gecti') from m2g), '77/false');

-- ===== Çekilen soru sayısı = min(test_size, havuz); asla havuz dışı =====
select tests.reset();
select pg_temp.sifirla();
update egitim_sections set test_size = 10 where id = 'e2000000-0000-4000-8000-000000000011';
-- Havuz 13 (10 zorunlu-testte karışık), test_size 10: 20 denemede çekilen küme en az iki farklı olur ve hep havuzun içindedir
create temp table kumeler (k text, disarida int);
select set_config('request.jwt.claim.sub', tests.uid('staff')::text, false);
do $$
declare t uuid; i int;
begin
  for i in 1..20 loop
    t := (egitim_test_baslat('e6000000-0000-4000-8000-000000000001', 'e2000000-0000-4000-8000-000000000011') ->> 'test_id')::uuid;
    insert into kumeler select string_agg(question_id::text, ',' order by question_id),
      count(*) filter (where question_id not in (select id from egitim_questions where subsection_id in
        ('e2000000-0000-4000-8000-000000000021', 'e2000000-0000-4000-8000-000000000022') and archived_at is null))
      from egitim_test_items where test_id = t;
    perform pg_temp.sifirla();
  end loop;
end $$;
select tests.check('çekilen sorular hep havuzun içinde', (select sum(disarida) from kumeler), 0);
select tests.check('her denemede 10 soru', (select count(*) from kumeler where array_length(string_to_array(k, ','), 1) = 10), 20);
select tests.check('çekilen küme her seferinde aynı değil (rastgele)', (select count(distinct k) > 1 from kumeler), true);
select tests.reset();
-- test_size havuzdan büyükse havuzun tamamı
update egitim_sections set test_size = 15 where id = 'e2000000-0000-4000-8000-000000000011';
select tests.as_user(tests.uid('staff'));
select tests.check('test_size 15 > havuz 13: 13 soru', (select jsonb_array_length(egitim_test_baslat('e6000000-0000-4000-8000-000000000001', 'e2000000-0000-4000-8000-000000000011') -> 'sorular')), 13);
select tests.reset();
select pg_temp.sifirla();
-- Arşivli sorular havuza girmez: 6 soru arşivlenince havuz 7
update egitim_questions set archived_at = now() where id in ('e2000000-0000-4000-8000-000000000031', 'e2000000-0000-4000-8000-000000000032', 'e2000000-0000-4000-8000-000000000033',
  'e2000000-0000-4000-8000-000000000036', 'e2000000-0000-4000-8000-000000000037', 'e2000000-0000-4000-8000-000000000038');
select tests.as_user(tests.uid('staff'));
select tests.check('havuz 7 (arşivli sorular yok): 7 soru', (select jsonb_array_length(egitim_test_baslat('e6000000-0000-4000-8000-000000000001', 'e2000000-0000-4000-8000-000000000011') -> 'sorular')), 7);
select tests.reset();
select pg_temp.sifirla();
update egitim_questions set archived_at = null where id in ('e2000000-0000-4000-8000-000000000031', 'e2000000-0000-4000-8000-000000000032', 'e2000000-0000-4000-8000-000000000033',
  'e2000000-0000-4000-8000-000000000036', 'e2000000-0000-4000-8000-000000000037', 'e2000000-0000-4000-8000-000000000038');
-- excluded alt bölümün soruları çekilmez
update egitim_subsection_progress set excluded = true, completed_at = null where assignment_id = 'e6000000-0000-4000-8000-000000000001' and subsection_id = 'e2000000-0000-4000-8000-000000000022';
select tests.as_user(tests.uid('staff'));
create temp table x1 as select egitim_test_baslat('e6000000-0000-4000-8000-000000000001', 'e2000000-0000-4000-8000-000000000011') as r;
select tests.check('excluded alt bölüm varken yalnızca A1 soruları (5)', (select jsonb_array_length(r -> 'sorular') from x1), 5);
select tests.reset();
select tests.check('çekilen sorulardan hiçbiri excluded alt bölümden değil', (select count(*) from egitim_test_items i join egitim_questions q on q.id = i.question_id
  where i.test_id = (select (r ->> 'test_id')::uuid from x1) and q.subsection_id = 'e2000000-0000-4000-8000-000000000022'), 0);
select pg_temp.sifirla();
update egitim_sections set test_size = 10 where id = 'e2000000-0000-4000-8000-000000000011';

-- ===== Test sırasında soru arşivlenir veya taşınırsa test yine notlanır, eski cevaplar bozulmaz =====
select tests.as_user(tests.uid('staff'));
create temp table y1 as select egitim_test_baslat('e6000000-0000-4000-8000-000000000001', 'e2000000-0000-4000-8000-000000000011') as r;
select tests.reset();
insert into egitim_answers (assignment_id, question_id, round, option_id, correct) values ('e6000000-0000-4000-8000-000000000001', 'e2000000-0000-4000-8000-000000000031', 1, 'a', true);
create temp table once as select count(*) as n from egitim_answers;
-- çekilen iki sorudan biri arşivlenir, biri başka alt bölüme taşınır
create temp table cekilen as select i.question_id, q.subsection_id as ss from egitim_test_items i join egitim_questions q on q.id = i.question_id where i.test_id = (select (r ->> 'test_id')::uuid from y1) order by i.position limit 2;
update egitim_questions set archived_at = now() where id = (select question_id from cekilen order by question_id limit 1);
update egitim_questions set subsection_id = 'e2000000-0000-4000-8000-000000000023' where id = (select question_id from cekilen order by question_id desc limit 1);
select tests.as_user(tests.uid('staff'));
create temp table y1g as select egitim_test_gonder((select r ->> 'test_id' from y1)::uuid, pg_temp.cevaplar((select r ->> 'test_id' from y1)::uuid)) as r;
select tests.check('arşivlenen ve taşınan soru olsa da test notlanır (hepsi doğru: 100)', (select (r ->> 'puan') || '/' || (r ->> 'gecti') from y1g), '100/true');
select tests.reset();
select tests.check('eski cevap kayıtları değişmedi', (select count(*) = (select n from once) from egitim_answers), true);
select tests.check('arşivlenen sorunun kaydı doğru işaretli', (select count(*) from egitim_test_items where test_id = (select (r ->> 'test_id')::uuid from y1) and correct), 10);
select pg_temp.sifirla();
update egitim_questions q set archived_at = null, subsection_id = c.ss from cekilen c where q.id = c.question_id;

-- ===== Yanlış soru bir alt bölümde yoğunlaşınca yalnızca o alt bölüm tekrara alınır =====
select tests.as_user(tests.uid('staff'));
create temp table z1 as select egitim_test_baslat('e6000000-0000-4000-8000-000000000001', 'e2000000-0000-4000-8000-000000000011') as r;
select tests.reset();
create temp table z1g_in as select pg_temp.cevaplar((select r ->> 'test_id' from z1)::uuid,
  array(select id from egitim_questions where subsection_id = 'e2000000-0000-4000-8000-000000000022' and archived_at is null)) as c;
grant select on z1g_in to public;
select tests.as_user(tests.uid('staff'));
create temp table z1g as select egitim_test_gonder((select r ->> 'test_id' from z1)::uuid, (select c from z1g_in)) as r;
select tests.check('A2 soruları yanlış, A1 doğru: puan en çok 50, kalır', (select ((r ->> 'puan')::int <= 50 and (r ->> 'puan')::int >= 10)::text || '/' || (r ->> 'gecti') from z1g), 'true/false');
select tests.check('tekrar yalnızca A2', (select string_agg(t ->> 'baslik', ',') from z1g, jsonb_array_elements(r -> 'tekrar') t), 'A2');
select tests.reset();
select tests.check('A2 tur 2 ve tamamlanmamış', (select round::text || '/' || (completed_at is null)::text from egitim_subsection_progress where assignment_id = 'e6000000-0000-4000-8000-000000000001' and subsection_id = 'e2000000-0000-4000-8000-000000000022'), '2/true');
select tests.check('A1 tamamlanmış kaldı (tur 1)', (select round::text || '/' || (completed_at is not null)::text from egitim_subsection_progress where assignment_id = 'e6000000-0000-4000-8000-000000000001' and subsection_id = 'e2000000-0000-4000-8000-000000000021'), '1/true');

-- ===== Atama kapanırsa açık test gönderilemez =====
select pg_temp.sifirla();
select tests.as_user(tests.uid('staff'));
create temp table w1 as select egitim_test_baslat('e6000000-0000-4000-8000-000000000001', 'e2000000-0000-4000-8000-000000000011') as r;
select tests.as_user(tests.uid('admin'));
select egitim_atama_kapat('e6000000-0000-4000-8000-000000000001');
select tests.as_user(tests.uid('staff'));
select tests.check('kapatılan atamada test gönderilemez', pg_temp.hata(format($$select egitim_test_gonder(%L, '[]')$$, (select r ->> 'test_id' from w1))), 'Bu atama kapatıldı.');
select tests.check('kapatılan atamada test başlatılamaz', pg_temp.hata($$select egitim_test_baslat('e6000000-0000-4000-8000-000000000001', 'e2000000-0000-4000-8000-000000000011')$$), 'Bu atama kapatıldı.');
