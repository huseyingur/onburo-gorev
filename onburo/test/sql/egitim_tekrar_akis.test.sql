-- Eğitim Aşama 4 (v88), G4: personel işlevleri — egitim_tekrarlarim, egitim_tekrar_basla ve testi geçince tekrarın kapanması (egitim_test_gonder).
-- Ders, soru ve test işlevleri DEĞİŞMEDEN tekrar atamasında da çalışır: öğrenme zinciri A ve sırası 2 olan B bölümü için baştan sona koşulur.
-- Not: test tek işlemde çalıştığından now() sabittir; tamamlanmalar geçmişe konur, işaret ve test geçişi now() ile yazılır.
\i test/sql/egitim_kurulum.inc.sql

-- ===== Yardımcılar =====
create function pg_temp.k(n int) returns uuid language sql immutable as $$
  select ('bbbbbbbb-0000-4000-8000-0000000000' || lpad(n::text, 2, '0'))::uuid $$;
grant execute on function pg_temp.k(int) to public;
create function pg_temp.bitir(p_kisi uuid, p_bolum text, p_zaman timestamptz) returns void language plpgsql as $$
declare a uuid := gen_random_uuid();
begin
  insert into egitim_assignments (id, profile_id, program_id, start_date, closed_at, closed_reason)
    values (a, p_kisi, 'e2000000-0000-4000-8000-000000000001', (p_zaman at time zone 'Europe/Nicosia')::date - 10, p_zaman + interval '1 hour', 'tamamlandi');
  insert into egitim_section_progress (assignment_id, section_id, opened_at, due_on, test_passed_at, mentor_ok_at, mentor_ok_by)
    values (a, ('e2000000-0000-4000-8000-0000000000' || p_bolum)::uuid, p_zaman - interval '10 days', ((p_zaman - interval '5 days') at time zone 'Europe/Nicosia')::date,
            p_zaman - interval '1 hour', p_zaman, tests.uid('supervisor'));
end $$;
-- Bir gün sonrası öğlen (Nicosia) anı
create function pg_temp.oglen(p_gun date) returns timestamptz language sql immutable as $$
  select (p_gun::timestamp + interval '12 hours') at time zone 'Europe/Nicosia' $$;
-- Alt bölümün tüm zorunlu sorularını doğru cevaplar (çağıranın kimliğiyle); sorulan soru sayısını döner
create function pg_temp.ogren(p_atama uuid, p_alt uuid) returns int language plpgsql as $$
declare s jsonb; n int := 0; q uuid; c text;
begin
  loop
    s := egitim_soru_sonraki(p_atama, p_alt);
    exit when s ? 'bitti';
    q := (s -> 'soru' ->> 'id')::uuid;
    select dogru into c from egitim_cevap where question_id = q;
    perform egitim_soru_cevapla(p_atama, q, c);
    n := n + 1;
    exit when n > 30;
  end loop;
  return n;
end $$;
grant execute on function pg_temp.ogren(uuid, uuid) to public;
-- Testteki tüm soruları doğru (p_dogru) ya da hepsini yanlış cevaplayan cevap listesi
create function pg_temp.cevaplar(p_test uuid, p_dogru boolean default true) returns jsonb language sql security definer as $$
  select coalesce(jsonb_agg(jsonb_build_object('soru_id', i.question_id, 'secenek_id', case when p_dogru then c.dogru else c.yanlis end) order by i.position), '[]'::jsonb)
  from egitim_test_items i join egitim_cevap c on c.question_id = i.question_id where i.test_id = p_test $$;
grant execute on function pg_temp.cevaplar(uuid, boolean) to public;
-- Sonuç jsonb'sinin anahtarları (sıralı, virgüllü)
create function pg_temp.anahtarlar(j jsonb) returns text language sql as $$
  select string_agg(k, ',' order by k) from jsonb_object_keys(j) k $$;
grant execute on function pg_temp.anahtarlar(jsonb) to public;
-- Bir kişinin bölümdeki durumu (postgres olarak): 'son_tamamlanma durum' ya da 'satır yok'
create function pg_temp.d(p_kisi uuid, p_bolum text) returns text language sql as $$
  select coalesce((select son_tamamlanma || ' ' || durum from egitim_tekrar_durumlari(p_kisi, ('e2000000-0000-4000-8000-0000000000' || p_bolum)::uuid)), 'satır yok') $$;
grant execute on function pg_temp.d(uuid, text) to public;

-- ===== Kurulum (postgres) =====
-- A (...11): 12 ay, hedef 5 gün. B (...12): 1 ay, hedef 7 gün, SIRA 2. C (...13): yayında değil, 12 ay.
update egitim_sections set repeat_months = 12 where id in ('e2000000-0000-4000-8000-000000000011', 'e2000000-0000-4000-8000-000000000013');
update egitim_sections set repeat_months = 1 where id = 'e2000000-0000-4000-8000-000000000012';
insert into profiles (id, full_name, role, user_group, active)
  select pg_temp.k(n), 'Tekrar Akış ' || n, 'receptionist', 'receptionist', true from generate_series(1, 9) n;
update profiles set active = false where id = pg_temp.k(6);
update profiles set user_group = 'bellboy' where id = pg_temp.k(7);

select pg_temp.bitir(pg_temp.k(1), '11', pg_temp.oglen((tests.bugun() + 10 - interval '12 months')::date));   -- k1: A yaklaşan (vade ~ +10 gün)
select pg_temp.bitir(pg_temp.k(2), '11', pg_temp.oglen((tests.bugun() - interval '13 months')::date));        -- k2: A dolan
select pg_temp.bitir(pg_temp.k(3), '11', now() - interval '30 days');                                          -- k3: A güncel
select pg_temp.bitir(pg_temp.k(4), '11', now() - interval '3 days');                                           -- k4: A güncel
select pg_temp.bitir(pg_temp.k(4), '13', pg_temp.oglen((tests.bugun() - interval '13 months')::date));        -- k4: yayında olmayan C (aralığı dolmuş olurdu)
select pg_temp.bitir(pg_temp.k(5), '12', pg_temp.oglen((tests.bugun() - interval '2 months')::date));         -- k5: B dolan ...
select pg_temp.bitir(pg_temp.k(5), '11', now() - interval '3 days');                                           -- ... A güncel (A'nın tekrar satırı yok)
select pg_temp.bitir(pg_temp.k(6), '11', pg_temp.oglen((tests.bugun() - interval '13 months')::date));        -- k6: pasif
select pg_temp.bitir(pg_temp.k(7), '11', pg_temp.oglen((tests.bugun() - interval '13 months')::date));        -- k7: grubu programın grubu değil
select pg_temp.bitir(pg_temp.k(8), '11', pg_temp.oglen((tests.bugun() + 10 - interval '12 months')::date));   -- k8: A yaklaşan ...
select pg_temp.bitir(pg_temp.k(8), '12', pg_temp.oglen((tests.bugun() - interval '2 months')::date));         -- ... B dolan (iki satır)
-- k9: ilk onboarding'in A bölümü (program ataması): iki alt bölüm bitti, test hazır
insert into egitim_assignments (id, profile_id, program_id, mentor_id, start_date) values
  ('e9400000-0000-4000-8000-000000000009', pg_temp.k(9), 'e2000000-0000-4000-8000-000000000001', tests.uid('supervisor'), tests.bugun() - 1);
insert into egitim_section_progress (assignment_id, section_id, opened_at, due_on) values
  ('e9400000-0000-4000-8000-000000000009', 'e2000000-0000-4000-8000-000000000011', now() - interval '1 day', tests.bugun() + 4);
insert into egitim_subsection_progress (assignment_id, subsection_id, round, completed_at) values
  ('e9400000-0000-4000-8000-000000000009', 'e2000000-0000-4000-8000-000000000021', 1, now() - interval '12 hours'),
  ('e9400000-0000-4000-8000-000000000009', 'e2000000-0000-4000-8000-000000000022', 1, now() - interval '6 hours');

-- ===== Yetki =====
select tests.as_anon();
select tests.denied('anon egitim_tekrarlarim çağıramaz', $$select egitim_tekrarlarim()$$);
select tests.denied('anon egitim_tekrar_basla çağıramaz', $$select egitim_tekrar_basla('e2000000-0000-4000-8000-000000000011')$$);

-- ===== egitim_tekrarlarim =====
select tests.as_user(tests.uid('admin'));
select tests.check('Yönetici (bitirmiş değil) boş liste alır', egitim_tekrarlarim()::text, '[]');
select tests.as_user(pg_temp.k(6));
select tests.check('pasif kişi boş liste alır', egitim_tekrarlarim()::text, '[]');
select tests.as_user(pg_temp.k(7));
select tests.check('grubu programın grubu olmayan kişi boş liste alır', egitim_tekrarlarim()::text, '[]');
select tests.as_user(pg_temp.k(4));
select tests.check('güncel satır listede görünmez', egitim_tekrarlarim()::text, '[]');
select tests.as_user(pg_temp.k(1));
select egitim_tekrarlarim() as l1 \gset
select tests.check('k1: tek satır (yalnızca kendi satırı)', jsonb_array_length(:'l1'::jsonb)::bigint, 1);
select tests.check('k1: bölüm kimliği', (:'l1'::jsonb)->0->>'section_id', 'e2000000-0000-4000-8000-000000000011');
select tests.check('k1: bölüm adı', (:'l1'::jsonb)->0->>'bolum_adi', 'Bölüm A');
select tests.check('k1: durum yaklaşıyor', (:'l1'::jsonb)->0->>'durum', 'yaklasiyor');
select tests.check('k1: vade = son tamamlanma + 12 ay',
  (:'l1'::jsonb)->0->>'vade', (((tests.bugun() + 10 - interval '12 months')::date + interval '12 months')::date)::text);
select tests.check('k1: kalan sunucuda hesaplanır (vade - bugün)',
  (:'l1'::jsonb)->0->>'kalan', ((((tests.bugun() + 10 - interval '12 months')::date + interval '12 months')::date) - tests.bugun())::text);
select tests.check('k1: son tamamlanma günü', (:'l1'::jsonb)->0->>'son_tamamlanma', ((tests.bugun() + 10 - interval '12 months')::date)::text);
select tests.check('k1: başlamamış (atama kimliği boş, basladi false)',
  ((:'l1'::jsonb)->0->>'assignment_id') is null and ((:'l1'::jsonb)->0->>'basladi') = 'false', true);
select tests.check('k1: işaret notu yalnızca okunmalıda dolu (şimdi boş)', ((:'l1'::jsonb)->0->>'isaret_notu') is null, true);
select tests.as_user(pg_temp.k(2));
select egitim_tekrarlarim() as l2 \gset
select tests.check('k2: dolan; kalan eksi (gün geçti)', (:'l2'::jsonb)->0->>'durum' || ' ' || (((:'l2'::jsonb)->0->>'kalan')::int < 0)::text, 'doldu true');
select tests.as_user(pg_temp.k(5));
select egitim_tekrarlarim() as l5 \gset
select tests.check('k5: yalnızca B satırı var (A güncel)', jsonb_array_length(:'l5'::jsonb)::bigint || ' ' || ((:'l5'::jsonb)->0->>'section_id'), '1 e2000000-0000-4000-8000-000000000012');
select tests.as_user(pg_temp.k(8));
select egitim_tekrarlarim() as l8 \gset
select tests.check('k8: iki satır; vadesi önce olan (B, dolan) ilk', jsonb_array_length(:'l8'::jsonb)::bigint || ' ' || ((:'l8'::jsonb)->0->>'bolum_adi') || ' ' || ((:'l8'::jsonb)->1->>'bolum_adi'), '2 Bölüm B Bölüm A');
select tests.reset();

-- ===== egitim_tekrar_basla: ret kuralları =====
select tests.as_user(pg_temp.k(4));
select tests.check('güncel bölümün tekrarı başlatılamaz', pg_temp.hata($$select egitim_tekrar_basla('e2000000-0000-4000-8000-000000000011')$$), 'Bu bölümün tekrarı şu an başlatılamaz.');
select tests.check('yayında olmayan bölümün tekrarı başlatılamaz', pg_temp.hata($$select egitim_tekrar_basla('e2000000-0000-4000-8000-000000000013')$$), 'Bu bölümün tekrarı şu an başlatılamaz.');
select tests.check('olmayan bölümün tekrarı başlatılamaz', pg_temp.hata($$select egitim_tekrar_basla('99999999-0000-4000-8000-000000000000')$$), 'Bu bölümün tekrarı şu an başlatılamaz.');
select tests.as_user(pg_temp.k(7));
select tests.check('grubu programın grubundan farklı kişi başlatamaz', pg_temp.hata($$select egitim_tekrar_basla('e2000000-0000-4000-8000-000000000011')$$), 'Bu bölümün tekrarı şu an başlatılamaz.');
select tests.as_user(tests.uid('admin'));
select tests.check('Yönetici (programı olmayan grup) başlatamaz', pg_temp.hata($$select egitim_tekrar_basla('e2000000-0000-4000-8000-000000000011')$$), 'Bu bölümün tekrarı şu an başlatılamaz.');
select tests.as_user(pg_temp.k(6));
select tests.denied('pasif kişi başlatamaz', $$select egitim_tekrar_basla('e2000000-0000-4000-8000-000000000011')$$);
select tests.reset();
select tests.check('reddedilen çağrılar atama yazmadı', (select count(*) from egitim_assignments where kind = 'tekrar'), 0);

-- ===== egitim_tekrar_basla: yaklaşan (k1) ve dolan (k2) =====
select tests.as_user(pg_temp.k(1));
select egitim_tekrar_basla('e2000000-0000-4000-8000-000000000011') as aid1 \gset
select egitim_tekrar_basla('e2000000-0000-4000-8000-000000000011') as aid1b \gset
select tests.check('ikinci çağrı aynı kimliği döner', :'aid1b', :'aid1');
select tests.as_user(pg_temp.k(2));
select egitim_tekrar_basla('e2000000-0000-4000-8000-000000000011') as aid2 \gset
select tests.reset();
select tests.check('k1: atama satırı: tekrar / periyot / kendisi / bölüm / program / mentorsuz / bugün başladı',
  (select kind || ' ' || reason || ' ' || (profile_id = pg_temp.k(1))::text || ' ' || (section_id = 'e2000000-0000-4000-8000-000000000011')::text || ' '
          || (program_id = 'e2000000-0000-4000-8000-000000000001')::text || ' ' || (mentor_id is null and backup_mentor_id is null)::text || ' '
          || (start_date = tests.bugun())::text || ' ' || (closed_at is null)::text
     from egitim_assignments where id = :'aid1'), 'tekrar periyot true true true true true true');
select tests.check('k1: bölüm ilerlemesi: şimdi açıldı, hedef = bugün + 5 gün, test ve onay boş',
  (select (opened_at = now())::text || ' ' || (due_on = tests.bugun() + 5)::text || ' ' || (test_passed_at is null and mentor_ok_at is null)::text
     from egitim_section_progress where assignment_id = :'aid1' and section_id = 'e2000000-0000-4000-8000-000000000011'), 'true true true');
select tests.check('k1: açık tekrar sayısı 1', (select count(*) from egitim_assignments where profile_id = pg_temp.k(1) and kind = 'tekrar' and closed_at is null), 1);
select tests.check('k2: dolan için neden periyot', (select reason from egitim_assignments where id = :'aid2'), 'periyot');
select tests.as_user(pg_temp.k(1));
select egitim_tekrarlarim() as l1b \gset
select tests.check('k1: başlanan tekrar listede: atama kimliği dolu, basladi true, durum aynı',
  ((:'l1b'::jsonb)->0->>'assignment_id') || ' ' || ((:'l1b'::jsonb)->0->>'basladi') || ' ' || ((:'l1b'::jsonb)->0->>'durum'), :'aid1' || ' true yaklasiyor');

-- ===== Öğrenme zinciri: A bölümü (k1) =====
select egitim_alt_bolumler(:'aid1', 'e2000000-0000-4000-8000-000000000011') as ab \gset
select tests.check('A: bölüm durumu devam', (:'ab'::jsonb)->'bolum'->>'durum', 'devam');
select tests.check('A: ilk alt bölüm açık, ikincisi kilitli', ((:'ab'::jsonb)->'alt_bolumler'->0->>'durum') || ' ' || ((:'ab'::jsonb)->'alt_bolumler'->1->>'durum'), 'acik kilitli');
select tests.check('A: test henüz kilitli', (:'ab'::jsonb)->'test'->>'durum', 'kilitli');
select tests.check('A: ders açılır (A1)', egitim_ders(:'aid1', 'e2000000-0000-4000-8000-000000000021')->>'baslik', 'A1');
select tests.check('A: sırası gelmeyen ders açılmaz (A2)', pg_temp.hata(format($$select egitim_ders(%L, 'e2000000-0000-4000-8000-000000000022')$$, :'aid1')), 'Önce önceki alt bölümü tamamlayın.');
select tests.check('A: A1 soruları (4 zorunlu) doğru cevaplanır', pg_temp.ogren(:'aid1', 'e2000000-0000-4000-8000-000000000021')::bigint, 4);
select tests.check('A: A2 soruları (4 zorunlu) doğru cevaplanır', pg_temp.ogren(:'aid1', 'e2000000-0000-4000-8000-000000000022')::bigint, 4);
select tests.check('A: test hazır', egitim_alt_bolumler(:'aid1', 'e2000000-0000-4000-8000-000000000011')->'test'->>'durum', 'hazir');
select egitim_test_baslat(:'aid1', 'e2000000-0000-4000-8000-000000000011') as tb1 \gset
select (:'tb1'::jsonb)->>'test_id' as tid1 \gset
select tests.check('A: 10 soruluk test (havuz 10)', jsonb_array_length((:'tb1'::jsonb)->'sorular')::bigint, 10);
select egitim_test_gonder(:'tid1', pg_temp.cevaplar(:'tid1')) as r1 \gset
select tests.check('A: test geçildi, puan 100', ((:'r1'::jsonb)->>'gecti') || ' ' || ((:'r1'::jsonb)->>'puan'), 'true 100');
select tests.check('A: tekrar bitti', (:'r1'::jsonb)->>'tekrar_bitti', 'true');
select tests.check('A: sonraki tekrar = test günü + 12 ay', (:'r1'::jsonb)->>'sonraki_tekrar', ((tests.bugun() + interval '12 months')::date)::text);
select tests.check('A: tekrar sonucunun anahtarları', pg_temp.anahtarlar(:'r1'::jsonb), 'gecti,puan,sonraki_tekrar,tekrar,tekrar_bitti');
select tests.check('A: kapanmış tekrarın dersi açılamaz', pg_temp.hata(format($$select egitim_ders(%L, 'e2000000-0000-4000-8000-000000000021')$$, :'aid1')), 'Bu atama kapatıldı.');
select tests.check('A: kapanmış tekrarda test başlatılamaz', pg_temp.hata(format($$select egitim_test_baslat(%L, 'e2000000-0000-4000-8000-000000000011')$$, :'aid1')), 'Bu atama kapatıldı.');
select tests.check('A: kapanmış tekrarda soru cevaplanamaz', pg_temp.hata(format($$select egitim_soru_sonraki(%L, 'e2000000-0000-4000-8000-000000000021')$$, :'aid1')), 'Bu atama kapatıldı.');
select tests.check('A: bitirilen tekrar listeden çıkar', egitim_tekrarlarim()::text, '[]');
select tests.reset();
select tests.check('A: atama tamamlandı olarak kapandı',
  (select closed_reason || ' ' || (closed_at = now())::text from egitim_assignments where id = :'aid1'), 'tamamlandi true');
select tests.check('A: bölüm testi geçildi damgası yazıldı, mentor onayı yok',
  (select (test_passed_at = now())::text || ' ' || (mentor_ok_at is null)::text from egitim_section_progress where assignment_id = :'aid1'), 'true true');
select tests.check('A: durum güncel; son tamamlanma bugün', pg_temp.d(pg_temp.k(1), '11'), tests.bugun()::text || ' guncel');

-- ===== Test kalındı (k2) =====
select tests.as_user(pg_temp.k(2));
select pg_temp.ogren(:'aid2', 'e2000000-0000-4000-8000-000000000021');
select pg_temp.ogren(:'aid2', 'e2000000-0000-4000-8000-000000000022');
select egitim_test_baslat(:'aid2', 'e2000000-0000-4000-8000-000000000011') as tb2 \gset
select (:'tb2'::jsonb)->>'test_id' as tid2 \gset
select egitim_test_gonder(:'tid2', pg_temp.cevaplar(:'tid2', false)) as r2 \gset
select tests.check('kalındı: sonuç gecti false, puan 0', ((:'r2'::jsonb)->>'gecti') || ' ' || ((:'r2'::jsonb)->>'puan'), 'false 0');
select tests.check('kalındı: tekrar_bitti yok, tekrar listesi var', pg_temp.anahtarlar(:'r2'::jsonb) || ' ' || (jsonb_array_length((:'r2'::jsonb)->'tekrar') > 0)::text, 'gecti,puan,tekrar true');
select tests.check('kalındı: bölüm ilerlemesinde test_passed_at boş', (select test_passed_at is null from egitim_section_progress where assignment_id = :'aid2'), true);
select tests.reset();
select tests.check('kalındı: atama açık kalır', (select closed_at is null and closed_reason is null from egitim_assignments where id = :'aid2'), true);
select tests.check('kalındı: hatalı alt bölümler tekrara alındı (tur 2, tamamlanma boş)',
  (select count(*) from egitim_subsection_progress where assignment_id = :'aid2' and round = 2 and completed_at is null), 2);
select tests.as_user(pg_temp.k(2));
select egitim_tekrarlarim() as l2b \gset
select tests.check('kalındı: tekrar listede, başlamış, durum dolan', ((:'l2b'::jsonb)->0->>'basladi') || ' ' || ((:'l2b'::jsonb)->0->>'durum'), 'true doldu');
select tests.reset();

-- ===== Sırası 2 olan B bölümünün tekrarı (k5): A'nın tekrar satırı yokken de kilit çıkmamalı =====
select tests.as_user(pg_temp.k(5));
select egitim_tekrar_basla('e2000000-0000-4000-8000-000000000012') as aid5 \gset
select egitim_alt_bolumler(:'aid5', 'e2000000-0000-4000-8000-000000000012') as ab5 \gset
select tests.check('B: bölüm durumu devam (kilitli değil)', (:'ab5'::jsonb)->'bolum'->>'durum', 'devam');
select tests.check('B: tek alt bölüm açık', jsonb_array_length((:'ab5'::jsonb)->'alt_bolumler')::bigint || ' ' || ((:'ab5'::jsonb)->'alt_bolumler'->0->>'durum'), '1 acik');
select tests.check('B: ders açılır', egitim_ders(:'aid5', 'e2000000-0000-4000-8000-000000000023')->>'baslik', 'B1');
select tests.check('B: B1 soruları (3 zorunlu) doğru cevaplanır', pg_temp.ogren(:'aid5', 'e2000000-0000-4000-8000-000000000023')::bigint, 3);
select egitim_test_baslat(:'aid5', 'e2000000-0000-4000-8000-000000000012') as tb5 \gset
select (:'tb5'::jsonb)->>'test_id' as tid5 \gset
select tests.check('B: 3 soruluk test (havuz 3)', jsonb_array_length((:'tb5'::jsonb)->'sorular')::bigint, 3);
select egitim_test_gonder(:'tid5', pg_temp.cevaplar(:'tid5')) as r5 \gset
select tests.check('B: geçildi, tekrar bitti', ((:'r5'::jsonb)->>'gecti') || ' ' || ((:'r5'::jsonb)->>'tekrar_bitti'), 'true true');
select tests.check('B: sonraki tekrar = test günü + 1 ay', (:'r5'::jsonb)->>'sonraki_tekrar', ((tests.bugun() + interval '1 month')::date)::text);
select tests.reset();
select tests.check('B: hedef = bugün + 7 gün (bölümün hedef günü)', (select due_on::text from egitim_section_progress where assignment_id = :'aid5'), (tests.bugun() + 7)::text);
select tests.check('B: durum güncel, son tamamlanma bugün', pg_temp.d(pg_temp.k(5), '12'), tests.bugun()::text || ' guncel');

-- ===== Program ataması sonucu değişmedi (k9) =====
select tests.as_user(pg_temp.k(9));
select egitim_test_baslat('e9400000-0000-4000-8000-000000000009', 'e2000000-0000-4000-8000-000000000011') as tb9 \gset
select (:'tb9'::jsonb)->>'test_id' as tid9 \gset
select egitim_test_gonder(:'tid9', pg_temp.cevaplar(:'tid9')) as r9 \gset
select tests.check('program: geçildi', (:'r9'::jsonb)->>'gecti', 'true');
select tests.check('program: sonuç anahtarları tam puan, gecti, tekrar (tekrar_bitti / sonraki_tekrar yok)', pg_temp.anahtarlar(:'r9'::jsonb), 'gecti,puan,tekrar');
select tests.reset();
select tests.check('program: atama kapanmaz (mentor onayı bekler)', (select closed_at is null from egitim_assignments where id = 'e9400000-0000-4000-8000-000000000009'), true);

-- ===== İşaret (en sonda: işaret bölümü bitirmiş HERKESİ etkiler) =====
insert into egitim_tekrar_isaretleri (section_id, marked_by, note, due_on) values
  ('e2000000-0000-4000-8000-000000000011', tests.uid('admin'), 'Giriş prosedürü değişti. <b>Yeni adımı</b> okuyun.', tests.bugun() + 5);
select tests.as_user(pg_temp.k(3));
select egitim_tekrarlarim() as l3 \gset
select tests.check('k3: işaretlenince güncel olan okunmalı olur; not dolu', ((:'l3'::jsonb)->0->>'durum') || ' ' || ((:'l3'::jsonb)->0->>'isaret_notu'),
  'okunmali Giriş prosedürü değişti. <b>Yeni adımı</b> okuyun.');
select tests.check('k3: vade = işaret hedefi, kalan 5', ((:'l3'::jsonb)->0->>'vade') || ' ' || ((:'l3'::jsonb)->0->>'kalan'), (tests.bugun() + 5)::text || ' 5');
select egitim_tekrar_basla('e2000000-0000-4000-8000-000000000011') as aid3 \gset
select tests.reset();
select tests.check('k3: okunmalı için neden okunmali', (select reason from egitim_assignments where id = :'aid3'), 'okunmali');
-- Aralık kaldırılmışsa sonraki tekrar yoktur
update egitim_sections set repeat_months = null where id = 'e2000000-0000-4000-8000-000000000011';
select tests.as_user(pg_temp.k(3));
select pg_temp.ogren(:'aid3', 'e2000000-0000-4000-8000-000000000021');
select pg_temp.ogren(:'aid3', 'e2000000-0000-4000-8000-000000000022');
select egitim_test_baslat(:'aid3', 'e2000000-0000-4000-8000-000000000011') as tb3 \gset
select (:'tb3'::jsonb)->>'test_id' as tid3 \gset
select egitim_test_gonder(:'tid3', pg_temp.cevaplar(:'tid3')) as r3 \gset
select tests.check('k3: aralıksız bölümde tekrar biter, sonraki_tekrar anahtarı var ama boş (null)',
  ((:'r3'::jsonb)->>'tekrar_bitti') || ' ' || ((:'r3'::jsonb) ? 'sonraki_tekrar')::text || ' ' || ((:'r3'::jsonb)->'sonraki_tekrar' = 'null'::jsonb)::text, 'true true true');
select tests.reset();
select tests.check('k3: tamamlayınca güncel (işaret artık geçerli değil)', pg_temp.d(pg_temp.k(3), '11'), tests.bugun()::text || ' guncel');
