-- Eğitim Aşama 2: öğrenme işlevleri (egitim_benim, egitim_alt_bolumler, egitim_ders, egitim_soru_sonraki, egitim_soru_cevapla).
-- Personel tarafı: doğru cevap tarayıcıya yalnızca yanlış cevaptan sonra, o sorunun doğru seçeneği olarak gider.
\i test/sql/egitim_kurulum.inc.sql

-- jsonb içindeki tüm anahtarlar (sızıntı denetimi için)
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

-- ===== Veri =====
-- E1 staff   : A bölümü dün açıldı, hiçbir şey yapılmadı (mentor supervisor)
-- E2 staff2  : A bölümü yarın açılacak
-- E3 staff3  : iptal edilmiş
-- E4 bellboy : tamamlanmış (A ve B onaylı)
insert into egitim_assignments (id, profile_id, program_id, mentor_id, start_date, closed_at, closed_reason) values
  ('e5000000-0000-4000-8000-000000000001', tests.uid('staff'),    'e2000000-0000-4000-8000-000000000001', tests.uid('supervisor'), tests.bugun() - 1, null, null),
  ('e5000000-0000-4000-8000-000000000002', tests.uid2('staff2'),  'e2000000-0000-4000-8000-000000000001', null, tests.bugun() + 1, null, null),
  ('e5000000-0000-4000-8000-000000000003', tests.uid2('staff3'),  'e2000000-0000-4000-8000-000000000001', null, tests.bugun() - 20, now() - interval '5 days', 'iptal'),
  ('e5000000-0000-4000-8000-000000000004', tests.uid2('bellboy'), 'e2000000-0000-4000-8000-000000000001', tests.uid('supervisor'), tests.bugun() - 30, now() - interval '1 day', 'tamamlandi');
insert into egitim_section_progress (assignment_id, section_id, opened_at, due_on, test_passed_at, mentor_ok_at, mentor_ok_by) values
  ('e5000000-0000-4000-8000-000000000001', 'e2000000-0000-4000-8000-000000000011', now() - interval '1 day', tests.bugun() + 4, null, null, null),
  ('e5000000-0000-4000-8000-000000000002', 'e2000000-0000-4000-8000-000000000011', now() + interval '1 day', tests.bugun() + 6, null, null, null),
  ('e5000000-0000-4000-8000-000000000003', 'e2000000-0000-4000-8000-000000000011', now() - interval '20 days', tests.bugun() - 15, null, null, null),
  ('e5000000-0000-4000-8000-000000000004', 'e2000000-0000-4000-8000-000000000011', now() - interval '30 days', tests.bugun() - 25, now() - interval '28 days', now() - interval '27 days', tests.uid('supervisor')),
  ('e5000000-0000-4000-8000-000000000004', 'e2000000-0000-4000-8000-000000000012', now() - interval '27 days', tests.bugun() - 20, now() - interval '3 days', now() - interval '2 days', tests.uid('supervisor'));
insert into egitim_subsection_progress (assignment_id, subsection_id, round, completed_at) values
  ('e5000000-0000-4000-8000-000000000004', 'e2000000-0000-4000-8000-000000000021', 1, now() - interval '29 days'),
  ('e5000000-0000-4000-8000-000000000004', 'e2000000-0000-4000-8000-000000000022', 1, now() - interval '28 days'),
  ('e5000000-0000-4000-8000-000000000004', 'e2000000-0000-4000-8000-000000000023', 1, now() - interval '4 days');

-- ===== Yetki: tarayıcı rolleri =====
select tests.as_anon();
select tests.denied('anon egitim_benim çağıramaz', $$select egitim_benim()$$);
select tests.denied('anon egitim_ders çağıramaz', $$select egitim_ders('e5000000-0000-4000-8000-000000000001', 'e2000000-0000-4000-8000-000000000021')$$);
select tests.denied('anon egitim_soru_sonraki çağıramaz', $$select egitim_soru_sonraki('e5000000-0000-4000-8000-000000000001', 'e2000000-0000-4000-8000-000000000021')$$);
select tests.denied('anon egitim_soru_cevapla çağıramaz', $$select egitim_soru_cevapla('e5000000-0000-4000-8000-000000000001', 'e2000000-0000-4000-8000-000000000031', 'a')$$);
select tests.denied('anon egitim_alt_bolumler çağıramaz', $$select egitim_alt_bolumler('e5000000-0000-4000-8000-000000000001', 'e2000000-0000-4000-8000-000000000011')$$);
select tests.as_user(tests.uid('inactive'));
select tests.check('pasif kullanıcı egitim_benim null', (select egitim_benim()) is null, true);
select tests.as_user(tests.uid('supervisor'));
select tests.check('ataması olmayan kişi için egitim_benim null', (select egitim_benim()) is null, true);
select tests.fails('ataması olmayan kişi başkasının atamasını açamaz', $$select egitim_ders('e5000000-0000-4000-8000-000000000001', 'e2000000-0000-4000-8000-000000000021')$$, 'P0001');

-- ===== Başkasının ataması =====
select tests.as_user(tests.uid2('staff2'));
select tests.check('başkasının ataması: egitim_alt_bolumler iletisi', pg_temp.hata($$select egitim_alt_bolumler('e5000000-0000-4000-8000-000000000001', 'e2000000-0000-4000-8000-000000000011')$$), 'Atama bulunamadı.');
select tests.check('başkasının ataması: egitim_ders iletisi', pg_temp.hata($$select egitim_ders('e5000000-0000-4000-8000-000000000001', 'e2000000-0000-4000-8000-000000000021')$$), 'Atama bulunamadı.');
select tests.check('başkasının ataması: egitim_soru_sonraki iletisi', pg_temp.hata($$select egitim_soru_sonraki('e5000000-0000-4000-8000-000000000001', 'e2000000-0000-4000-8000-000000000021')$$), 'Atama bulunamadı.');
select tests.check('başkasının ataması: egitim_soru_cevapla iletisi', pg_temp.hata($$select egitim_soru_cevapla('e5000000-0000-4000-8000-000000000001', 'e2000000-0000-4000-8000-000000000031', 'a')$$), 'Atama bulunamadı.');
select tests.check('olmayan atama aynı iletiyi verir (varlığı sızdırmaz)', pg_temp.hata($$select egitim_ders('99999999-0000-4000-8000-000000000000', 'e2000000-0000-4000-8000-000000000021')$$), 'Atama bulunamadı.');
select tests.as_user(tests.uid('admin'));
select tests.check('yönetici de başkasının atamasında öğrenme işlevlerini çalıştıramaz', pg_temp.hata($$select egitim_soru_sonraki('e5000000-0000-4000-8000-000000000001', 'e2000000-0000-4000-8000-000000000021')$$), 'Atama bulunamadı.');

-- ===== Başlangıcı gelmemiş atama =====
select tests.as_user(tests.uid2('staff2'));
select tests.check('başlangıç gelmedi: ders açılmaz', pg_temp.hata($$select egitim_ders('e5000000-0000-4000-8000-000000000002', 'e2000000-0000-4000-8000-000000000021')$$), 'Bu bölüm henüz açılmadı.');
select tests.check('başlangıç gelmedi: soru gelmez', pg_temp.hata($$select egitim_soru_sonraki('e5000000-0000-4000-8000-000000000002', 'e2000000-0000-4000-8000-000000000021')$$), 'Bu bölüm henüz açılmadı.');
select tests.check('başlangıç gelmedi: bölüm açılmaz', pg_temp.hata($$select egitim_alt_bolumler('e5000000-0000-4000-8000-000000000002', 'e2000000-0000-4000-8000-000000000011')$$), 'Bu bölüm henüz açılmadı.');
select tests.check('başlangıç gelmedi: bölüm kilitli, açılış günü yazılı', (select (b ->> 'durum') || '/' || (b ->> 'acilis') from egitim_benim() r, jsonb_array_elements(r -> 'bolumler') b where b ->> 'id' = 'e2000000-0000-4000-8000-000000000011'), 'kilitli/' || (select (tests.bugun() + 1)::text));

-- ===== İptal edilen atama =====
select tests.as_user(tests.uid2('staff3'));
select tests.check('iptal: egitim_benim durumu', (select egitim_benim() ->> 'durum'), 'iptal');
select tests.check('iptal: bölüm listesi boş', (select jsonb_array_length(egitim_benim() -> 'bolumler')), 0);
select tests.check('iptal: ders açılmaz', pg_temp.hata($$select egitim_ders('e5000000-0000-4000-8000-000000000003', 'e2000000-0000-4000-8000-000000000021')$$), 'Bu atama kapatıldı.');
select tests.check('iptal: soru gelmez', pg_temp.hata($$select egitim_soru_sonraki('e5000000-0000-4000-8000-000000000003', 'e2000000-0000-4000-8000-000000000021')$$), 'Bu atama kapatıldı.');
select tests.check('iptal: cevap verilemez', pg_temp.hata($$select egitim_soru_cevapla('e5000000-0000-4000-8000-000000000003', 'e2000000-0000-4000-8000-000000000031', 'a')$$), 'Bu atama kapatıldı.');
select tests.check('iptal: bölüm açılmaz', pg_temp.hata($$select egitim_alt_bolumler('e5000000-0000-4000-8000-000000000003', 'e2000000-0000-4000-8000-000000000011')$$), 'Bu atama kapatıldı.');

-- ===== Tamamlanmış atama: dersler salt okunur =====
select tests.as_user(tests.uid2('bellboy'));
select tests.check('tamamlanmış: durum', (select egitim_benim() ->> 'durum'), 'tamamlandi');
select tests.check('tamamlanmış: yalnızca satırı olan 2 bölüm, ikisi tamamlandı', (select count(*) from jsonb_array_elements(egitim_benim() -> 'bolumler') b where b ->> 'durum' = 'tamamlandi'), 2);
select tests.check('tamamlanmış: ders açılır', (select egitim_ders('e5000000-0000-4000-8000-000000000004', 'e2000000-0000-4000-8000-000000000021') ->> 'baslik'), 'A1');
select tests.check('tamamlanmış: soru gelmez', pg_temp.hata($$select egitim_soru_sonraki('e5000000-0000-4000-8000-000000000004', 'e2000000-0000-4000-8000-000000000021')$$), 'Bu atama kapatıldı.');
select tests.check('tamamlanmış: cevap verilemez', pg_temp.hata($$select egitim_soru_cevapla('e5000000-0000-4000-8000-000000000004', 'e2000000-0000-4000-8000-000000000031', 'a')$$), 'Bu atama kapatıldı.');
select tests.check('tamamlanmış: bölüm sayfası açılır, test geçti', (select egitim_alt_bolumler('e5000000-0000-4000-8000-000000000004', 'e2000000-0000-4000-8000-000000000011') -> 'test' ->> 'durum'), 'gecti');

-- ===== Ders: içerik ve sızıntı =====
select tests.as_user(tests.uid('staff'));
select tests.check('ders: başlık ve bölüm', (select (egitim_ders('e5000000-0000-4000-8000-000000000001', 'e2000000-0000-4000-8000-000000000021') ->> 'baslik') || '/' || (egitim_ders('e5000000-0000-4000-8000-000000000001', 'e2000000-0000-4000-8000-000000000021') ->> 'bolum_id')), 'A1/e2000000-0000-4000-8000-000000000011');
select tests.check('ders: bloklar döner', (select egitim_ders('e5000000-0000-4000-8000-000000000001', 'e2000000-0000-4000-8000-000000000021') -> 'bloklar' -> 0 ->> 'text'), 'ders a1');
select tests.check('ders çıktısında doğru cevap anahtarı yok', (select count(*) from pg_temp.anahtarlar(egitim_ders('e5000000-0000-4000-8000-000000000001', 'e2000000-0000-4000-8000-000000000021')) k where k ~* 'correct|dogru|dogru_secenek|answer|cevap'), 0);
select tests.check('sırada olmayan alt bölümün dersi açılmaz (A2, A1 bitmedi)', pg_temp.hata($$select egitim_ders('e5000000-0000-4000-8000-000000000001', 'e2000000-0000-4000-8000-000000000022')$$), 'Önce önceki alt bölümü tamamlayın.');
select tests.check('sırada olmayan alt bölümün sorusu gelmez', pg_temp.hata($$select egitim_soru_sonraki('e5000000-0000-4000-8000-000000000001', 'e2000000-0000-4000-8000-000000000022')$$), 'Önce önceki alt bölümü tamamlayın.');
select tests.check('sırada olmayan alt bölüme cevap verilemez', pg_temp.hata($$select egitim_soru_cevapla('e5000000-0000-4000-8000-000000000001', 'e2000000-0000-4000-8000-000000000036', 'a')$$), 'Önce önceki alt bölümü tamamlayın.');
select tests.check('kilitli bölümün dersi açılmaz (B1)', pg_temp.hata($$select egitim_ders('e5000000-0000-4000-8000-000000000001', 'e2000000-0000-4000-8000-000000000023')$$), 'Bu bölüm henüz açılmadı.');
select tests.check('kilitli bölümün sorusu gelmez (B1)', pg_temp.hata($$select egitim_soru_sonraki('e5000000-0000-4000-8000-000000000001', 'e2000000-0000-4000-8000-000000000023')$$), 'Bu bölüm henüz açılmadı.');
select tests.check('kilitli bölüm sayfası açılmaz (B)', pg_temp.hata($$select egitim_alt_bolumler('e5000000-0000-4000-8000-000000000001', 'e2000000-0000-4000-8000-000000000012')$$), 'Bu bölüm henüz açılmadı.');
select tests.check('yayınlanmamış bölümün dersi açılmaz (C1)', pg_temp.hata($$select egitim_ders('e5000000-0000-4000-8000-000000000001', 'e2000000-0000-4000-8000-000000000024')$$), 'Bu bölüm henüz açılmadı.');
select tests.check('olmayan alt bölüm', pg_temp.hata($$select egitim_ders('e5000000-0000-4000-8000-000000000001', '99999999-0000-4000-8000-000000000000')$$), 'Ders bulunamadı.');

-- ===== egitim_benim: durumlar =====
select tests.check('benim: atama kimliği', (select egitim_benim() ->> 'assignment_id'), 'e5000000-0000-4000-8000-000000000001');
select tests.check('benim: durum devam', (select egitim_benim() ->> 'durum'), 'devam');
select tests.check('benim: program adı', (select egitim_benim() ->> 'program'), 'ÖRNEK Resepsiyonist');
select tests.check('benim: mentor adı', (select egitim_benim() -> 'mentor' ->> 'ad'), 'Süpervizör Deneme');
select tests.check('benim: yedek yok', (select egitim_benim() -> 'yedek') is null or (select egitim_benim() -> 'yedek') = 'null'::jsonb, true);
select tests.check('benim: yayında olan 2 bölüm listelenir (A, B)', (select jsonb_array_length(egitim_benim() -> 'bolumler')), 2);
select tests.check('benim: yayınlanmamış C personele hiç görünmez', (select count(*) from egitim_benim() r, jsonb_array_elements(r -> 'bolumler') b where b ->> 'id' = 'e2000000-0000-4000-8000-000000000013'), 0);
select tests.check('benim: A devam ediyor', (select b ->> 'durum' from egitim_benim() r, jsonb_array_elements(r -> 'bolumler') b where b ->> 'id' = 'e2000000-0000-4000-8000-000000000011'), 'devam');
select tests.check('benim: B kilitli', (select b ->> 'durum' from egitim_benim() r, jsonb_array_elements(r -> 'bolumler') b where b ->> 'id' = 'e2000000-0000-4000-8000-000000000012'), 'kilitli');
select tests.check('benim: A alt bölüm sayısı 2, tamamlanan 0', (select (b ->> 'alt_bolum_sayisi') || '/' || (b ->> 'tamamlanan') from egitim_benim() r, jsonb_array_elements(r -> 'bolumler') b where b ->> 'id' = 'e2000000-0000-4000-8000-000000000011'), '2/0');
select tests.check('benim: A kalan gün 4, geciken değil', (select (b ->> 'kalan_gun') || '/' || (b ->> 'geciken') from egitim_benim() r, jsonb_array_elements(r -> 'bolumler') b where b ->> 'id' = 'e2000000-0000-4000-8000-000000000011'), '4/false');
select tests.check('benim çıktısında doğru cevap anahtarı yok', (select count(*) from pg_temp.anahtarlar(egitim_benim()) k where k ~* 'correct|dogru_secenek'), 0);

-- ===== egitim_alt_bolumler =====
select tests.check('bölüm: durum devam', (select egitim_alt_bolumler('e5000000-0000-4000-8000-000000000001', 'e2000000-0000-4000-8000-000000000011') -> 'bolum' ->> 'durum'), 'devam');
select tests.check('bölüm: iki alt bölüm, yalnızca zorunlu', (select jsonb_array_length(egitim_alt_bolumler('e5000000-0000-4000-8000-000000000001', 'e2000000-0000-4000-8000-000000000011') -> 'alt_bolumler')), 2);
select tests.check('bölüm: A1 açık, A2 kilitli', (select string_agg(a ->> 'durum', ',' order by a ->> 'baslik') from jsonb_array_elements(egitim_alt_bolumler('e5000000-0000-4000-8000-000000000001', 'e2000000-0000-4000-8000-000000000011') -> 'alt_bolumler') a), 'acik,kilitli');
select tests.check('bölüm: A1 soru sayısı 4 (yalnızca testte olan sayılmaz), doğru 0', (select (a ->> 'soru') || '/' || (a ->> 'dogru') from jsonb_array_elements(egitim_alt_bolumler('e5000000-0000-4000-8000-000000000001', 'e2000000-0000-4000-8000-000000000011') -> 'alt_bolumler') a where a ->> 'baslik' = 'A1'), '4/0');
select tests.check('bölüm: test kilitli (alt bölümler bitmedi)', (select egitim_alt_bolumler('e5000000-0000-4000-8000-000000000001', 'e2000000-0000-4000-8000-000000000011') -> 'test' ->> 'durum'), 'kilitli');
select tests.check('bölüm çıktısında doğru cevap anahtarı yok', (select count(*) from pg_temp.anahtarlar(egitim_alt_bolumler('e5000000-0000-4000-8000-000000000001', 'e2000000-0000-4000-8000-000000000011')) k where k ~* 'correct|dogru_secenek'), 0);

-- ===== Soru akışı: A1 =====
create temp table s1 as select egitim_soru_sonraki('e5000000-0000-4000-8000-000000000001', 'e2000000-0000-4000-8000-000000000021') as r;
select tests.check('ilk soru sıradaki (Soru 31)', (select r -> 'soru' ->> 'id' from s1), 'e2000000-0000-4000-8000-000000000031');
select tests.check('ilk soruda kalan 4, toplam 4', (select (r ->> 'kalan') || '/' || (r ->> 'toplam') from s1), '4/4');
select tests.check('soru metni ve 3 seçenek', (select (r -> 'soru' ->> 'metin') || '/' || jsonb_array_length(r -> 'soru' -> 'secenekler') from s1), 'Soru 31?/3');
select tests.check('seçeneklerin yalnızca kimlik ve metin alanı var', (select count(*) from s1, jsonb_array_elements(r -> 'soru' -> 'secenekler') o, jsonb_object_keys(o) k where k not in ('id', 'metin')), 0);
select tests.check('soru çıktısında doğru cevap anahtarı yok', (select count(*) from s1, pg_temp.anahtarlar(r) k where k ~* 'correct|dogru|answer|cevap'), 0);
select tests.check('seçenek kimlikleri a, b, c', (select string_agg(o ->> 'id', ',' order by o ->> 'id') from s1, jsonb_array_elements(r -> 'soru' -> 'secenekler') o), 'a,b,c');
-- Seçenek sırası her çağrıda karışır: 40 çağrıda en az iki farklı sıra görülür
create temp table siralar (s text);
do $$ begin
  for i in 1..40 loop
    insert into siralar select string_agg(o ->> 'id', '') from jsonb_array_elements(egitim_soru_sonraki('e5000000-0000-4000-8000-000000000001', 'e2000000-0000-4000-8000-000000000021') -> 'soru' -> 'secenekler') o;
  end loop;
end $$;
select tests.check('seçenek sırası karıştırılır', (select count(distinct s) > 1 from siralar), true);

-- Yalnızca testte olan soru cevaplanamaz
select tests.check('yalnızca testte olan soru cevaplanamaz', pg_temp.hata($$select egitim_soru_cevapla('e5000000-0000-4000-8000-000000000001', 'e2000000-0000-4000-8000-000000000035', 'b')$$), 'Bu soru yalnızca testte sorulur.');
select tests.check('başka alt bölümün sorusu cevaplanamaz (bu alt bölümde değil: A2 sorusu, A1 bitmeden)', pg_temp.hata($$select egitim_soru_cevapla('e5000000-0000-4000-8000-000000000001', 'e2000000-0000-4000-8000-000000000036', 'a')$$), 'Önce önceki alt bölümü tamamlayın.');
select tests.check('olmayan soru', pg_temp.hata($$select egitim_soru_cevapla('e5000000-0000-4000-8000-000000000001', '99999999-0000-4000-8000-000000000000', 'a')$$), 'Soru bulunamadı.');
select tests.check('soruda olmayan seçenek', pg_temp.hata($$select egitim_soru_cevapla('e5000000-0000-4000-8000-000000000001', 'e2000000-0000-4000-8000-000000000031', 'z')$$), 'Geçersiz seçenek.');
select tests.check('boş seçenek', pg_temp.hata($$select egitim_soru_cevapla('e5000000-0000-4000-8000-000000000001', 'e2000000-0000-4000-8000-000000000031', null)$$), 'Geçersiz seçenek.');

-- Soru 31'e YANLIŞ cevap: doğru seçenek açıklanır, soru bitmez
create temp table c1 as select egitim_soru_cevapla('e5000000-0000-4000-8000-000000000001', 'e2000000-0000-4000-8000-000000000031',
  (select yanlis from egitim_cevap where question_id = 'e2000000-0000-4000-8000-000000000031')) as r;
select tests.check('yanlış cevap: dogru false', (select r ->> 'dogru' from c1), 'false');
select tests.check('yanlış cevap: doğru seçenek açıklanır', (select r ->> 'dogru_secenek' from c1), (select dogru from egitim_cevap where question_id = 'e2000000-0000-4000-8000-000000000031'));
select tests.check('yanlış cevap: alt bölüm bitmedi', (select r ->> 'alt_bolum_bitti' from c1), 'false');
-- Sıradaki: yanlış yapılan en sona kalır, önce hiç cevaplanmamışlar
select tests.check('yanlış soru hemen tekrar gelmez: sıradaki Soru 32', (select egitim_soru_sonraki('e5000000-0000-4000-8000-000000000001', 'e2000000-0000-4000-8000-000000000021') -> 'soru' ->> 'id'), 'e2000000-0000-4000-8000-000000000032');
-- Soru 32 doğru
create temp table c2 as select egitim_soru_cevapla('e5000000-0000-4000-8000-000000000001', 'e2000000-0000-4000-8000-000000000032',
  (select dogru from egitim_cevap where question_id = 'e2000000-0000-4000-8000-000000000032')) as r;
select tests.check('doğru cevap: dogru true', (select r ->> 'dogru' from c2), 'true');
select tests.check('doğru cevapta doğru seçenek açıklanmaz', (select (r -> 'dogru_secenek') is null or (r -> 'dogru_secenek') = 'null'::jsonb from c2), true);
select tests.check('doğru cevap sonrası kalan 3', (select egitim_soru_sonraki('e5000000-0000-4000-8000-000000000001', 'e2000000-0000-4000-8000-000000000021') ->> 'kalan'), '3');
-- Aynı soruya ikinci (çift tıklama) doğru cevap: ikinci kayıt yazılmaz
select tests.check('aynı soruya ikinci cevap kaydedilmez ama değerlendirilir', (select egitim_soru_cevapla('e5000000-0000-4000-8000-000000000001', 'e2000000-0000-4000-8000-000000000032', (select dogru from egitim_cevap where question_id = 'e2000000-0000-4000-8000-000000000032')) ->> 'dogru'), 'true');
select tests.check('doğru bilinen soruya yanlış ikinci cevap yanlış sayılır', (select egitim_soru_cevapla('e5000000-0000-4000-8000-000000000001', 'e2000000-0000-4000-8000-000000000032', (select yanlis from egitim_cevap where question_id = 'e2000000-0000-4000-8000-000000000032')) ->> 'dogru'), 'false');
-- Soru 33'e de yanlış: iki yanlış var; en eski yanlış (31) önce gelir, yine de hiç cevaplanmamış 34 önce
select tests.check('Soru 33 yanlış', (select egitim_soru_cevapla('e5000000-0000-4000-8000-000000000001', 'e2000000-0000-4000-8000-000000000033', (select yanlis from egitim_cevap where question_id = 'e2000000-0000-4000-8000-000000000033')) ->> 'dogru'), 'false');
select tests.check('hiç cevaplanmamış 34, yanlışlardan önce gelir', (select egitim_soru_sonraki('e5000000-0000-4000-8000-000000000001', 'e2000000-0000-4000-8000-000000000021') -> 'soru' ->> 'id'), 'e2000000-0000-4000-8000-000000000034');
select tests.check('Soru 34 doğru', (select egitim_soru_cevapla('e5000000-0000-4000-8000-000000000001', 'e2000000-0000-4000-8000-000000000034', (select dogru from egitim_cevap where question_id = 'e2000000-0000-4000-8000-000000000034')) ->> 'dogru'), 'true');
select tests.check('yalnızca yanlışlar kaldı: en eski yanlış (31) gelir', (select egitim_soru_sonraki('e5000000-0000-4000-8000-000000000001', 'e2000000-0000-4000-8000-000000000021') -> 'soru' ->> 'id'), 'e2000000-0000-4000-8000-000000000031');
select tests.check('kalan 2', (select egitim_soru_sonraki('e5000000-0000-4000-8000-000000000001', 'e2000000-0000-4000-8000-000000000021') ->> 'kalan'), '2');
-- 31 yine yanlış: tekrar sona (33 öne geçer)
select tests.check('Soru 31 yine yanlış', (select egitim_soru_cevapla('e5000000-0000-4000-8000-000000000001', 'e2000000-0000-4000-8000-000000000031', (select yanlis from egitim_cevap where question_id = 'e2000000-0000-4000-8000-000000000031')) ->> 'dogru'), 'false');
select tests.check('ikinci yanlıştan sonra sıra 33 (en eski yanlış)', (select egitim_soru_sonraki('e5000000-0000-4000-8000-000000000001', 'e2000000-0000-4000-8000-000000000021') -> 'soru' ->> 'id'), 'e2000000-0000-4000-8000-000000000033');
select tests.check('bölüm sayfası: A1 doğru sayısı 2', (select (a ->> 'dogru') from jsonb_array_elements(egitim_alt_bolumler('e5000000-0000-4000-8000-000000000001', 'e2000000-0000-4000-8000-000000000011') -> 'alt_bolumler') a where a ->> 'baslik' = 'A1'), '2');
select tests.check('Soru 33 doğru', (select egitim_soru_cevapla('e5000000-0000-4000-8000-000000000001', 'e2000000-0000-4000-8000-000000000033', (select dogru from egitim_cevap where question_id = 'e2000000-0000-4000-8000-000000000033')) ->> 'alt_bolum_bitti'), 'false');
-- Tek kalan yanlış soru hemen gelir (Soru 31); doğru cevap alt bölümü bitirir
select tests.check('tek kalan soru 31', (select egitim_soru_sonraki('e5000000-0000-4000-8000-000000000001', 'e2000000-0000-4000-8000-000000000021') -> 'soru' ->> 'id'), 'e2000000-0000-4000-8000-000000000031');
select tests.check('Soru 31 doğru: alt bölüm bitti', (select egitim_soru_cevapla('e5000000-0000-4000-8000-000000000001', 'e2000000-0000-4000-8000-000000000031', (select dogru from egitim_cevap where question_id = 'e2000000-0000-4000-8000-000000000031')) ->> 'alt_bolum_bitti'), 'true');
select tests.check('bittikten sonra egitim_soru_sonraki bitti döner', (select egitim_soru_sonraki('e5000000-0000-4000-8000-000000000001', 'e2000000-0000-4000-8000-000000000021') ->> 'bitti'), 'true');

-- Sonraki alt bölüm açıldı
select tests.check('A2 dersi artık açılır', (select egitim_ders('e5000000-0000-4000-8000-000000000001', 'e2000000-0000-4000-8000-000000000022') ->> 'baslik'), 'A2');
select tests.check('bölüm: A1 tamamlandı, A2 açık', (select string_agg(a ->> 'durum', ',' order by a ->> 'baslik') from jsonb_array_elements(egitim_alt_bolumler('e5000000-0000-4000-8000-000000000001', 'e2000000-0000-4000-8000-000000000011') -> 'alt_bolumler') a), 'tamamlandi,acik');
select tests.check('benim: A tamamlanan alt bölüm 1', (select (b ->> 'tamamlanan') from egitim_benim() r, jsonb_array_elements(r -> 'bolumler') b where b ->> 'id' = 'e2000000-0000-4000-8000-000000000011'), '1');

-- Kayıtlar (postgres olarak)
select tests.reset();
select tests.check('cevap kayıtları: 31 için 3 (yanlış, yanlış, doğru)', (select count(*) from egitim_answers where assignment_id = 'e5000000-0000-4000-8000-000000000001' and question_id = 'e2000000-0000-4000-8000-000000000031'), 3);
select tests.check('32 için tek kayıt (çift tıklama yazılmadı; yanlış ikinci cevap da yazılmadı)', (select count(*) from egitim_answers where assignment_id = 'e5000000-0000-4000-8000-000000000001' and question_id = 'e2000000-0000-4000-8000-000000000032'), 1);
select tests.check('yalnızca testte olan soru için kayıt yok', (select count(*) from egitim_answers where question_id = 'e2000000-0000-4000-8000-000000000035'), 0);
select tests.check('kayıtlı correct değeri doğru seçeneğe göre', (select count(*) from egitim_answers a join egitim_questions q on q.id = a.question_id where (a.option_id = q.correct_option) <> a.correct), 0);
select tests.check('A1 tamamlandı damgası yazıldı, tur 1', (select (completed_at is not null)::text || '/' || round from egitim_subsection_progress where assignment_id = 'e5000000-0000-4000-8000-000000000001' and subsection_id = 'e2000000-0000-4000-8000-000000000021'), 'true/1');

-- ===== Tur: test kalınca tekrara alınan alt bölüm (round 2) soruları yeni turda yeniden sorulur =====
update egitim_subsection_progress set round = 2, completed_at = null where assignment_id = 'e5000000-0000-4000-8000-000000000001' and subsection_id = 'e2000000-0000-4000-8000-000000000021';
select tests.as_user(tests.uid('staff'));
select tests.check('tur 2: tüm sorular yeniden sorulur (kalan 4)', (select egitim_soru_sonraki('e5000000-0000-4000-8000-000000000001', 'e2000000-0000-4000-8000-000000000021') ->> 'kalan'), '4');
select tests.check('tur 2: ilk soru yine 31', (select egitim_soru_sonraki('e5000000-0000-4000-8000-000000000001', 'e2000000-0000-4000-8000-000000000021') -> 'soru' ->> 'id'), 'e2000000-0000-4000-8000-000000000031');
select tests.check('tur 2: tekrara alınan alt bölümün sonrası (A2) kilitli değil, çünkü A2 zaten tamamlanmadı ve A1 tamamlanmadı → sırada değil', pg_temp.hata($$select egitim_ders('e5000000-0000-4000-8000-000000000001', 'e2000000-0000-4000-8000-000000000022')$$), 'Önce önceki alt bölümü tamamlayın.');
select tests.check('tur 2: soru doğru cevaplanır ve tur 2 olarak yazılır', (select egitim_soru_cevapla('e5000000-0000-4000-8000-000000000001', 'e2000000-0000-4000-8000-000000000031', (select dogru from egitim_cevap where question_id = 'e2000000-0000-4000-8000-000000000031')) ->> 'dogru'), 'true');
select tests.reset();
select tests.check('tur 2 cevabı round 2 ile kaydedildi', (select count(*) from egitim_answers where assignment_id = 'e5000000-0000-4000-8000-000000000001' and question_id = 'e2000000-0000-4000-8000-000000000031' and round = 2 and correct), 1);
update egitim_subsection_progress set round = 1, completed_at = now() where assignment_id = 'e5000000-0000-4000-8000-000000000001' and subsection_id = 'e2000000-0000-4000-8000-000000000021';

-- ===== Alt bölümde zorunlu soru kalmamışsa (soru arşivlendi) alt bölüm bitmiş sayılır =====
update egitim_subsection_progress set completed_at = null where assignment_id = 'e5000000-0000-4000-8000-000000000001' and subsection_id = 'e2000000-0000-4000-8000-000000000021';
delete from egitim_answers where assignment_id = 'e5000000-0000-4000-8000-000000000001' and question_id <> 'e2000000-0000-4000-8000-000000000031';
update egitim_questions set archived_at = now() where id in ('e2000000-0000-4000-8000-000000000032', 'e2000000-0000-4000-8000-000000000033', 'e2000000-0000-4000-8000-000000000034');
select tests.as_user(tests.uid('staff'));
select tests.check('soru arşivlenince kalan yalnızca doğru bilinmiş soru: alt bölüm bitti sayılır', (select egitim_soru_sonraki('e5000000-0000-4000-8000-000000000001', 'e2000000-0000-4000-8000-000000000021') ->> 'bitti'), 'true');
select tests.reset();
select tests.check('arşiv sonrası tamamlanma damgası yazıldı', (select completed_at is not null from egitim_subsection_progress where assignment_id = 'e5000000-0000-4000-8000-000000000001' and subsection_id = 'e2000000-0000-4000-8000-000000000021'), true);
update egitim_questions set archived_at = null where id in ('e2000000-0000-4000-8000-000000000032', 'e2000000-0000-4000-8000-000000000033', 'e2000000-0000-4000-8000-000000000034');

-- ===== A2'yi bitir; test hazır =====
select tests.as_user(tests.uid('staff'));
select tests.check('A2 sorularını doğru cevapla (36)', (select egitim_soru_cevapla('e5000000-0000-4000-8000-000000000001', 'e2000000-0000-4000-8000-000000000036', 'c') ->> 'dogru'), 'true');
select tests.check('A2 (37)', (select egitim_soru_cevapla('e5000000-0000-4000-8000-000000000001', 'e2000000-0000-4000-8000-000000000037', 'a') ->> 'dogru'), 'true');
select tests.check('A2 (38)', (select egitim_soru_cevapla('e5000000-0000-4000-8000-000000000001', 'e2000000-0000-4000-8000-000000000038', 'b') ->> 'dogru'), 'true');
select tests.check('A2 (39) son soru: bitti', (select egitim_soru_cevapla('e5000000-0000-4000-8000-000000000001', 'e2000000-0000-4000-8000-000000000039', 'c') ->> 'alt_bolum_bitti'), 'true');
select tests.check('tüm alt bölümler bitince test hazır', (select egitim_alt_bolumler('e5000000-0000-4000-8000-000000000001', 'e2000000-0000-4000-8000-000000000011') -> 'test' ->> 'durum'), 'hazir');
select tests.check('benim: A hâlâ devam (test geçilmedi, bölüm bitmedi)', (select b ->> 'durum' from egitim_benim() r, jsonb_array_elements(r -> 'bolumler') b where b ->> 'id' = 'e2000000-0000-4000-8000-000000000011'), 'devam');

-- ===== Durum türetme: mentor bekliyor, geciken, hazırlanıyor =====
select tests.reset();
update egitim_section_progress set due_on = tests.bugun() - 2 where assignment_id = 'e5000000-0000-4000-8000-000000000001';
select tests.as_user(tests.uid('staff'));
select tests.check('geciken: due_on geçmiş, devam ediyor', (select (b ->> 'geciken') || '/' || (b ->> 'kalan_gun') from egitim_benim() r, jsonb_array_elements(r -> 'bolumler') b where b ->> 'id' = 'e2000000-0000-4000-8000-000000000011'), 'true/-2');
select tests.reset();
update egitim_section_progress set test_passed_at = now() where assignment_id = 'e5000000-0000-4000-8000-000000000001';
select tests.as_user(tests.uid('staff'));
select tests.check('testi geçen geciken sayılmaz: mentor_bekliyor', (select (b ->> 'durum') || '/' || (b ->> 'geciken') from egitim_benim() r, jsonb_array_elements(r -> 'bolumler') b where b ->> 'id' = 'e2000000-0000-4000-8000-000000000011'), 'mentor_bekliyor/false');
select tests.check('mentor bekliyorken B hâlâ kilitli', (select b ->> 'durum' from egitim_benim() r, jsonb_array_elements(r -> 'bolumler') b where b ->> 'id' = 'e2000000-0000-4000-8000-000000000012'), 'kilitli');
select tests.check('bölüm test durumu: gecti', (select egitim_alt_bolumler('e5000000-0000-4000-8000-000000000001', 'e2000000-0000-4000-8000-000000000011') -> 'test' ->> 'durum'), 'gecti');
select tests.reset();
update egitim_section_progress set mentor_ok_at = now(), mentor_ok_by = tests.uid('supervisor') where assignment_id = 'e5000000-0000-4000-8000-000000000001';
select tests.as_user(tests.uid('staff'));
select tests.check('onaylanınca A tamamlandı', (select b ->> 'durum' from egitim_benim() r, jsonb_array_elements(r -> 'bolumler') b where b ->> 'id' = 'e2000000-0000-4000-8000-000000000011'), 'tamamlandi');
select tests.check('onaylı ama sonraki satırı açılmamış B (yayında): kilitli', (select b ->> 'durum' from egitim_benim() r, jsonb_array_elements(r -> 'bolumler') b where b ->> 'id' = 'e2000000-0000-4000-8000-000000000012'), 'kilitli');
select tests.reset();
insert into egitim_section_progress (assignment_id, section_id, opened_at, due_on, test_passed_at, mentor_ok_at, mentor_ok_by)
  values ('e5000000-0000-4000-8000-000000000001', 'e2000000-0000-4000-8000-000000000012', now(), tests.bugun() + 7, now(), now(), tests.uid('supervisor'));
select tests.as_user(tests.uid('staff'));
select tests.check('A ve B onaylı, C yayınlanmamış: C hazırlanıyor', (select b ->> 'durum' from egitim_benim() r, jsonb_array_elements(r -> 'bolumler') b where b ->> 'id' = 'e2000000-0000-4000-8000-000000000013'), 'hazirlaniyor');
select tests.check('hazırlanıyor bölümün başlığı sızmaz', (select (b -> 'baslik') is null or (b -> 'baslik') = 'null'::jsonb from egitim_benim() r, jsonb_array_elements(r -> 'bolumler') b where b ->> 'id' = 'e2000000-0000-4000-8000-000000000013'), true);
select tests.check('hazırlanıyor bölümün alt bölüm sayısı sızmaz (0)', (select b ->> 'alt_bolum_sayisi' from egitim_benim() r, jsonb_array_elements(r -> 'bolumler') b where b ->> 'id' = 'e2000000-0000-4000-8000-000000000013'), '0');
select tests.reset();
update egitim_sections set published_at = now() where id = 'e2000000-0000-4000-8000-000000000013';
select tests.as_user(tests.uid('staff'));
select tests.check('C yayınlanınca ama satırı açılmamışken kilitli', (select b ->> 'durum' from egitim_benim() r, jsonb_array_elements(r -> 'bolumler') b where b ->> 'id' = 'e2000000-0000-4000-8000-000000000013'), 'kilitli');
select tests.reset();
update egitim_sections set published_at = null where id = 'e2000000-0000-4000-8000-000000000013';

-- ===== Excluded alt bölüm görünmez ve sayılmaz =====
update egitim_subsection_progress set completed_at = null where assignment_id = 'e5000000-0000-4000-8000-000000000004' and subsection_id = 'e2000000-0000-4000-8000-000000000022';
select tests.check('hazırlık: excluded satırı yazılabilir (tamamlanmamış)', tests.affected($$update egitim_subsection_progress set excluded = true where assignment_id = 'e5000000-0000-4000-8000-000000000004' and subsection_id = 'e2000000-0000-4000-8000-000000000022'$$), 1);
select tests.as_user(tests.uid2('bellboy'));
select tests.check('excluded alt bölüm bölüm listesinde yok', (select jsonb_array_length(egitim_alt_bolumler('e5000000-0000-4000-8000-000000000004', 'e2000000-0000-4000-8000-000000000011') -> 'alt_bolumler')), 1);
select tests.check('excluded alt bölümün dersi açılmaz', pg_temp.hata($$select egitim_ders('e5000000-0000-4000-8000-000000000004', 'e2000000-0000-4000-8000-000000000022')$$), 'Bu alt bölüm size atanmadı.');
select tests.check('excluded alt bölüm sayıda yok (alt_bolum_sayisi 1)', (select (b ->> 'alt_bolum_sayisi') from egitim_benim() r, jsonb_array_elements(r -> 'bolumler') b where b ->> 'id' = 'e2000000-0000-4000-8000-000000000011'), '1');
