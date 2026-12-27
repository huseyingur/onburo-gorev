-- Eğitim Aşama 3: rapor (egitim_rapor), menü rozeti (egitim_rozet) ve tek yerde durum / gecikme hesabı (egitim_durum_hesapla, egitim_geciken_mi)
\i test/sql/egitim_kurulum.inc.sql

-- Kişi / durum (hepsi Resepsiyonist programı P'de; kurulumdaki bölümler A (5 gün), B (7 gün), C (yayında değil))
-- R1 staff   : A'da test geçildi, onay yok, süre 3 gün önce doldu  -> mentor_bekliyor (geciken DEĞİL)   mentor supervisor, yedek sleader
-- R2 staff2  : A'da testsiz, süre dün doldu                          -> geciken                          mentor supervisor
-- R3 staff3  : A'da, süre 2 gün sonra                                -> devam                            mentor imentor (PASİF) -> mentor_yok
-- R4 istaff  : PASİF kişi                                            -> raporda yok
-- R5 bellboy : A başlangıcı 2 gün sonra                              -> baslamadi                        mentorsuz -> mentor_yok
-- R6 sleader : A ve B onaylı, sıradaki C yayında değil               -> hazirlaniyor                     mentor supervisor
-- R7 super2  : tüm bölümler onaylı, atama 'tamamlandi' ile kapalı   -> tamamlandi                        mentor supervisor
-- R8 supervisor : ataması 'iptal' ile kapatılmış                     -> raporda yok
-- R9 staff   : R1'den önce tamamlanıp kapanmış eski atama            -> kişi tek satır, açık atama (R1) görünür
insert into egitim_assignments (id, profile_id, program_id, mentor_id, backup_mentor_id, start_date, closed_at, closed_reason) values
  ('e8000000-0000-4000-8000-000000000001', tests.uid('staff'),     'e2000000-0000-4000-8000-000000000001', tests.uid('supervisor'), tests.uid2('sleader'), tests.bugun() - 6, null, null),
  ('e8000000-0000-4000-8000-000000000002', tests.uid2('staff2'),   'e2000000-0000-4000-8000-000000000001', tests.uid('supervisor'), null, tests.bugun() - 6, null, null),
  ('e8000000-0000-4000-8000-000000000003', tests.uid2('staff3'),   'e2000000-0000-4000-8000-000000000001', tests.uid2('imentor'), null, tests.bugun() - 3, null, null),
  ('e8000000-0000-4000-8000-000000000004', tests.uid2('istaff'),   'e2000000-0000-4000-8000-000000000001', tests.uid('supervisor'), null, tests.bugun() - 3, null, null),
  ('e8000000-0000-4000-8000-000000000005', tests.uid2('bellboy'),  'e2000000-0000-4000-8000-000000000001', null, null, tests.bugun() + 2, null, null),
  ('e8000000-0000-4000-8000-000000000006', tests.uid2('sleader'),  'e2000000-0000-4000-8000-000000000001', tests.uid('supervisor'), null, tests.bugun() - 20, null, null),
  ('e8000000-0000-4000-8000-000000000007', tests.uid2('super2'),   'e2000000-0000-4000-8000-000000000001', tests.uid('supervisor'), null, tests.bugun() - 30, now() - interval '2 days', 'tamamlandi'),
  ('e8000000-0000-4000-8000-000000000008', tests.uid('supervisor'), 'e2000000-0000-4000-8000-000000000001', null, null, tests.bugun() - 5, now() - interval '1 day', 'iptal'),
  ('e8000000-0000-4000-8000-000000000009', tests.uid('staff'),     'e2000000-0000-4000-8000-000000000001', null, null, tests.bugun() - 60, now() - interval '20 days', 'tamamlandi');
insert into egitim_section_progress (assignment_id, section_id, opened_at, due_on, test_passed_at, mentor_ok_at, mentor_ok_by) values
  ('e8000000-0000-4000-8000-000000000001', 'e2000000-0000-4000-8000-000000000011', now() - interval '6 days', tests.bugun() - 3, now() - interval '1 day', null, null),
  ('e8000000-0000-4000-8000-000000000002', 'e2000000-0000-4000-8000-000000000011', now() - interval '6 days', tests.bugun() - 1, null, null, null),
  ('e8000000-0000-4000-8000-000000000003', 'e2000000-0000-4000-8000-000000000011', now() - interval '3 days', tests.bugun() + 2, null, null, null),
  ('e8000000-0000-4000-8000-000000000004', 'e2000000-0000-4000-8000-000000000011', now() - interval '3 days', tests.bugun() - 2, null, null, null),
  ('e8000000-0000-4000-8000-000000000005', 'e2000000-0000-4000-8000-000000000011', now() + interval '2 days', tests.bugun() + 7, null, null, null),
  ('e8000000-0000-4000-8000-000000000006', 'e2000000-0000-4000-8000-000000000011', now() - interval '20 days', tests.bugun() - 15, now() - interval '18 days', now() - interval '17 days', tests.uid('supervisor')),
  ('e8000000-0000-4000-8000-000000000006', 'e2000000-0000-4000-8000-000000000012', now() - interval '17 days', tests.bugun() - 10, now() - interval '12 days', now() - interval '11 days', tests.uid('supervisor')),
  ('e8000000-0000-4000-8000-000000000007', 'e2000000-0000-4000-8000-000000000011', now() - interval '30 days', tests.bugun() - 25, now() - interval '28 days', now() - interval '27 days', tests.uid('supervisor')),
  ('e8000000-0000-4000-8000-000000000007', 'e2000000-0000-4000-8000-000000000012', now() - interval '27 days', tests.bugun() - 20, now() - interval '5 days', now() - interval '2 days', tests.uid('supervisor')),
  ('e8000000-0000-4000-8000-000000000009', 'e2000000-0000-4000-8000-000000000011', now() - interval '60 days', tests.bugun() - 55, now() - interval '50 days', now() - interval '45 days', tests.uid('admin'));
insert into egitim_tests (assignment_id, section_id, attempt_no, started_at, submitted_at, score, passed, repeat_subsections) values
  ('e8000000-0000-4000-8000-000000000001', 'e2000000-0000-4000-8000-000000000011', 1, now() - interval '2 days', now() - interval '2 days', 60, false, '{}'),
  ('e8000000-0000-4000-8000-000000000001', 'e2000000-0000-4000-8000-000000000011', 2, now() - interval '1 day', now() - interval '1 day', 90, true, '{}');

-- Arşivli bir bölüm (sıra 0): bölüm sırasını ve toplamı etkilemez
insert into egitim_sections (id, program_id, title, sort_order, target_days, test_size, published_at, archived_at) values
  ('e2000000-0000-4000-8000-000000000014', 'e2000000-0000-4000-8000-000000000001', 'Bölüm Arşiv', 0, 3, 10, now(), now());

-- Yardımcılar (çağıran rolle çalışır)
create function pg_temp.satir(p uuid, k text) returns text language sql stable as $$
  select r ->> k from jsonb_array_elements(egitim_rapor()) r where r ->> 'profile_id' = p::text $$;
create function pg_temp.bolum(p uuid, k text) returns text language sql stable as $$
  select r -> 'bolum' ->> k from jsonb_array_elements(egitim_rapor()) r where r ->> 'profile_id' = p::text $$;
create function pg_temp.sayi() returns bigint language sql stable as $$ select jsonb_array_length(egitim_rapor()) $$;
create function pg_temp.adlar() returns text language sql stable as $$
  select coalesce(string_agg(r ->> 'ad', ' | ' order by n), '') from jsonb_array_elements(egitim_rapor()) with ordinality as t(r, n) $$;
grant execute on function pg_temp.satir(uuid, text), pg_temp.bolum(uuid, text), pg_temp.sayi(), pg_temp.adlar() to public;

-- ===== Yetki =====
select tests.as_anon();
select tests.denied('anon egitim_rapor çağıramaz', $$select egitim_rapor()$$);
select tests.denied('anon egitim_rozet çağıramaz', $$select egitim_rozet()$$);
select tests.as_user(tests.uid('staff'));
select tests.denied('personel egitim_durum_hesapla çağıramaz (iç işlev)', $$select egitim_durum_hesapla('e8000000-0000-4000-8000-000000000001')$$);
select tests.denied('personel egitim_geciken_mi çağıramaz (iç işlev)', $$select egitim_geciken_mi('devam', current_date)$$);
select tests.check('mentor olmayan personel raporda hiçbir şey görmez', pg_temp.sayi(), 0);
select tests.as_user(tests.uid2('imentor'));
select tests.check('pasif kullanıcı boş döner', pg_temp.sayi(), 0);
select tests.check('pasif kullanıcının rozeti 0', egitim_rozet(), 0);

-- ===== Yönetici: tüm rapor =====
select tests.as_user(tests.uid('admin'));
select tests.check('Yönetici: pasif, iptal ve eski atama dışında 6 satır (kişi başına bir)', pg_temp.sayi(), 6);
select tests.check('R1 mentor onayı bekliyor', pg_temp.satir(tests.uid('staff'), 'durum'), 'mentor_bekliyor');
select tests.check('R1: onay bekleyen geçmiş tarihte bile geciken değil', pg_temp.satir(tests.uid('staff'), 'geciken'), 'false');
select tests.check('R1 son testin puanı', pg_temp.satir(tests.uid('staff'), 'puan'), '90');
select tests.check('R2 geciken', pg_temp.satir(tests.uid2('staff2'), 'durum'), 'geciken');
select tests.check('R2 geciken bayrağı', pg_temp.satir(tests.uid2('staff2'), 'geciken'), 'true');
select tests.check('R2 testsiz: puan yok', coalesce(pg_temp.satir(tests.uid2('staff2'), 'puan'), 'yok'), 'yok');
select tests.check('R3 devam (süre dolmadı)', pg_temp.satir(tests.uid2('staff3'), 'durum'), 'devam');
select tests.check('R3 geciken değil', pg_temp.satir(tests.uid2('staff3'), 'geciken'), 'false');
select tests.check('R4 pasif kişi raporda yok', (select count(*) from jsonb_array_elements(egitim_rapor()) r where r ->> 'profile_id' = tests.uid2('istaff')::text), 0);
select tests.check('R5 başlangıcı gelmemiş', pg_temp.satir(tests.uid2('bellboy'), 'durum'), 'baslamadi');
select tests.check('R5 geciken değil', pg_temp.satir(tests.uid2('bellboy'), 'geciken'), 'false');
select tests.check('R6 sıradaki bölüm hazırlanıyor', pg_temp.satir(tests.uid2('sleader'), 'durum'), 'hazirlaniyor');
select tests.check('R6 bölüm yok', coalesce(pg_temp.bolum(tests.uid2('sleader'), 'id'), 'yok'), 'yok');
select tests.check('R7 tamamlandı', pg_temp.satir(tests.uid2('super2'), 'durum'), 'tamamlandi');
select tests.check('R7 bölüm ve tarih yok', coalesce(pg_temp.bolum(tests.uid2('super2'), 'id'), 'yok') || '/' || coalesce(pg_temp.satir(tests.uid2('super2'), 'due_on'), 'yok'), 'yok/yok');
select tests.check('R8 iptal raporda yok', (select count(*) from jsonb_array_elements(egitim_rapor()) r where r ->> 'profile_id' = tests.uid('supervisor')::text), 0);
select tests.check('R9 eski atama: kişi tek satır', (select count(*) from jsonb_array_elements(egitim_rapor()) r where r ->> 'profile_id' = tests.uid('staff')::text), 1);
select tests.check('R9 eski atama: açık atama görünür', pg_temp.satir(tests.uid('staff'), 'assignment_id'), 'e8000000-0000-4000-8000-000000000001');

-- Bölüm bilgisi: başlık, sıra ve toplam (arşivlenmemiş bölüm sayısı)
select tests.check('R1 bölüm başlığı', pg_temp.bolum(tests.uid('staff'), 'baslik'), 'Bölüm A');
select tests.check('R1 bölüm sırası', pg_temp.bolum(tests.uid('staff'), 'sira'), '1');
select tests.check('R1 bölüm toplamı', pg_temp.bolum(tests.uid('staff'), 'toplam'), '3');
select tests.check('R1 hedef tarih', pg_temp.satir(tests.uid('staff'), 'due_on'), (tests.bugun() - 3)::text);

-- Kişi, program, mentor
select tests.check('R1 ad ve grup', pg_temp.satir(tests.uid('staff'), 'ad') || '/' || pg_temp.satir(tests.uid('staff'), 'grup'), 'Resepsiyonist Deneme/receptionist');
select tests.check('R1 program adı', pg_temp.satir(tests.uid('staff'), 'program'), 'ÖRNEK Resepsiyonist');
select tests.check('R1 mentor ve yedek adı', pg_temp.satir(tests.uid('staff'), 'mentor_ad') || '/' || pg_temp.satir(tests.uid('staff'), 'yedek_ad'), 'Süpervizör Deneme/Shift Leader Deneme');
select tests.check('R1 mentor var', pg_temp.satir(tests.uid('staff'), 'mentor_yok'), 'false');
select tests.check('R3 mentoru pasif: mentor_yok', pg_temp.satir(tests.uid2('staff3'), 'mentor_yok'), 'true');
select tests.check('R5 mentorsuz: mentor_yok', pg_temp.satir(tests.uid2('bellboy'), 'mentor_yok'), 'true');
select tests.check('kapalı atamada mentor_yok yok (uyarı anlamsız)', pg_temp.satir(tests.uid2('super2'), 'mentor_yok'), 'false');

-- Sıralama: önce mentor onayı bekleyenler, sonra gecikenler, sonra devam edenler, sonra diğerleri
select tests.check('sıralama: onay bekleyen, geciken, devam; diğerleri sonda',
  (select string_agg(r ->> 'durum', ',' order by n) from jsonb_array_elements(egitim_rapor()) with ordinality as t(r, n) where n <= 3), 'mentor_bekliyor,geciken,devam');
select tests.check('sıralama: ilk üç dışındakiler diğerleri',
  (select count(*) from jsonb_array_elements(egitim_rapor()) with ordinality as t(r, n) where n > 3 and r ->> 'durum' in ('baslamadi', 'hazirlaniyor', 'tamamlandi')), 3);
select tests.as_user(tests.uid('manager'));
select tests.check('Manager de tüm raporu görür', pg_temp.sayi(), 6);

-- ===== Mentor: yalnızca kendi personeli =====
select tests.as_user(tests.uid('supervisor'));
select tests.check('mentor (süpervizör) yalnızca kendi personelini görür: R1, R2, R6, R7', pg_temp.sayi(), 4);
select tests.check('mentor R1, R2, R6 ve R7 satırlarını görür',
  (select count(*) from jsonb_array_elements(egitim_rapor()) r where r ->> 'assignment_id' in
    ('e8000000-0000-4000-8000-000000000001', 'e8000000-0000-4000-8000-000000000002', 'e8000000-0000-4000-8000-000000000006', 'e8000000-0000-4000-8000-000000000007')), 4);
select tests.check('mentor başkasının personelini görmez (R3, R5)', (select count(*) from jsonb_array_elements(egitim_rapor()) r where r ->> 'profile_id' in (tests.uid2('staff3')::text, tests.uid2('bellboy')::text)), 0);
select tests.as_user(tests.uid2('sleader'));
select tests.check('yedek mentor yalnızca yedek olduğu atamayı görür (kendi ataması R6 görünmez)', pg_temp.adlar(), 'Resepsiyonist Deneme');
select tests.as_user(tests.uid2('super2'));
select tests.check('mentoru olmayan mentor-grubu kişisi boş görür (kendi ataması dahil değil)', pg_temp.sayi(), 0);
select tests.as_user(tests.uid2('staff2'));
select tests.check('personel boş görür', pg_temp.sayi(), 0);

-- mentor_yok: yedek mentor aktif ve mentor olabiliyorsa uyarı yok
select tests.reset();
update egitim_assignments set backup_mentor_id = tests.uid2('sleader') where id = 'e8000000-0000-4000-8000-000000000003';
select tests.as_user(tests.uid('admin'));
select tests.check('mentor pasif ama yedek aktif: mentor_yok değil', pg_temp.satir(tests.uid2('staff3'), 'mentor_yok'), 'false');
select tests.reset();
update egitim_assignments set backup_mentor_id = null where id = 'e8000000-0000-4000-8000-000000000003';

-- ===== Rozet =====
select tests.as_user(tests.uid('staff'));
select tests.check('personel rozeti: onay bekleyen kişi geciken değil, 0', egitim_rozet(), 0);
select tests.as_user(tests.uid2('staff2'));
select tests.check('personel rozeti: geciken bölüm 1', egitim_rozet(), 1);
select tests.as_user(tests.uid2('staff3'));
select tests.check('personel rozeti: devam eden 0', egitim_rozet(), 0);
select tests.as_user(tests.uid2('bellboy'));
select tests.check('başlamamış personelin rozeti 0', egitim_rozet(), 0);
select tests.as_user(tests.uid('supervisor'));
select tests.check('mentor rozeti: onay bekleyen mentee sayısı (R1)', egitim_rozet(), 1);
select tests.as_user(tests.uid2('sleader'));
select tests.check('yedek mentor rozeti: R1 onay bekliyor', egitim_rozet(), 1);
select tests.as_user(tests.uid2('super2'));
select tests.check('tamamlamış ve mentoru olmayan kişinin rozeti 0', egitim_rozet(), 0);
select tests.as_user(tests.uid('admin'));
select tests.check('Yönetici rozeti 0', egitim_rozet(), 0);
select tests.as_user(tests.uid('manager'));
select tests.check('Manager rozeti 0', egitim_rozet(), 0);

-- Pasif kişi onay bekliyor olsa da mentorun rozetine girmez
select tests.reset();
update egitim_section_progress set test_passed_at = now() where assignment_id = 'e8000000-0000-4000-8000-000000000004';
select tests.as_user(tests.uid('supervisor'));
select tests.check('pasif kişi onay bekliyor: mentor rozeti yine 1', egitim_rozet(), 1);
select tests.reset();
update egitim_section_progress set test_passed_at = null where assignment_id = 'e8000000-0000-4000-8000-000000000004';

-- Yönetici / Manager onay bekleyen bir personelin mentoru olsa bile rozet görmez
select tests.reset();
update egitim_assignments set mentor_id = tests.uid('admin'), backup_mentor_id = null where id = 'e8000000-0000-4000-8000-000000000001';
select tests.as_user(tests.uid('admin'));
select tests.check('Yönetici mentor olsa da rozeti 0', egitim_rozet(), 0);
select tests.reset();
update egitim_assignments set mentor_id = tests.uid('supervisor'), backup_mentor_id = tests.uid2('sleader') where id = 'e8000000-0000-4000-8000-000000000001';

-- Hem personel hem mentor: ikisi toplanır (R6'yı gecikmiş devam eden yap: sleader hem geciken personel hem R1'in yedek mentoru)
select tests.reset();
delete from egitim_section_progress where assignment_id = 'e8000000-0000-4000-8000-000000000006';
insert into egitim_section_progress (assignment_id, section_id, opened_at, due_on) values
  ('e8000000-0000-4000-8000-000000000006', 'e2000000-0000-4000-8000-000000000011', now() - interval '9 days', tests.bugun() - 4);
select tests.as_user(tests.uid2('sleader'));
select tests.check('geciken personel + onay bekleyen mentee: rozet 2', egitim_rozet(), 2);
select tests.as_user(tests.uid('admin'));
select tests.check('R6 artık geciken', pg_temp.satir(tests.uid2('sleader'), 'durum'), 'geciken');
select tests.check('geciken satırın bölümü', pg_temp.bolum(tests.uid2('sleader'), 'baslik'), 'Bölüm A');

-- ===== Gecikme tek kuraldır: bugün dolan bölüm geciken değildir, dün dolan geciken =====
select tests.reset();
update egitim_section_progress set due_on = tests.bugun() where assignment_id = 'e8000000-0000-4000-8000-000000000002';
select tests.as_user(tests.uid('admin'));
select tests.check('hedef tarih bugün: henüz geciken değil', pg_temp.satir(tests.uid2('staff2'), 'durum'), 'devam');
select tests.reset();
update egitim_section_progress set due_on = tests.bugun() - 1 where assignment_id = 'e8000000-0000-4000-8000-000000000002';
select tests.as_user(tests.uid('admin'));
select tests.check('hedef tarih dün: geciken', pg_temp.satir(tests.uid2('staff2'), 'durum'), 'geciken');

-- ===== Pasif kişi, iptal, kişi sonradan pasifleşirse =====
select tests.reset();
update profiles set active = false where id = tests.uid2('staff3');
select tests.as_user(tests.uid('admin'));
select tests.check('kişi pasifleşince raporda yok', (select count(*) from jsonb_array_elements(egitim_rapor()) r where r ->> 'profile_id' = tests.uid2('staff3')::text), 0);
select tests.reset();
update profiles set active = true where id = tests.uid2('staff3');
update egitim_assignments set closed_at = now(), closed_reason = 'iptal' where id = 'e8000000-0000-4000-8000-000000000003';
select tests.as_user(tests.uid('admin'));
select tests.check('atama iptal edilince raporda yok', (select count(*) from jsonb_array_elements(egitim_rapor()) r where r ->> 'profile_id' = tests.uid2('staff3')::text), 0);

-- ===== Mentor artık mentor grubunda değilse satır görünmez =====
select tests.reset();
update profiles set user_group = 'receptionist' where id = tests.uid('supervisor');
select tests.as_user(tests.uid('supervisor'));
select tests.check('mentor grubundan çıkan eski mentor raporu göremez', pg_temp.sayi(), 0);
select tests.check('mentor grubundan çıkan eski mentorun rozeti yalnızca kendi durumu', egitim_rozet(), 0);
select tests.reset();
update profiles set user_group = 'supervisor' where id = tests.uid('supervisor');

-- ===== Yardımcı işlev (iç): tek hesap =====
select tests.reset();
select tests.check('durum_hesapla: geciken', egitim_durum_hesapla('e8000000-0000-4000-8000-000000000002') ->> 'durum', 'geciken');
select tests.check('durum_hesapla: ham bölüm durumu devam', egitim_durum_hesapla('e8000000-0000-4000-8000-000000000002') ->> 'bolum_durumu', 'devam');
select tests.check('durum_hesapla: mentor_bekliyor', egitim_durum_hesapla('e8000000-0000-4000-8000-000000000001') ->> 'durum', 'mentor_bekliyor');
select tests.check('durum_hesapla: iptal', egitim_durum_hesapla('e8000000-0000-4000-8000-000000000008') ->> 'durum', 'iptal');
select tests.check('durum_hesapla: tamamlandi', egitim_durum_hesapla('e8000000-0000-4000-8000-000000000007') ->> 'durum', 'tamamlandi');
select tests.check('durum_hesapla: olmayan atama boş', coalesce(egitim_durum_hesapla('99999999-0000-4000-8000-000000000000') ->> 'durum', 'yok'), 'yok');
select tests.check('geciken_mi: devam ve geçmiş tarih', egitim_geciken_mi('devam', tests.bugun() - 1), true);
select tests.check('geciken_mi: devam ve bugün', egitim_geciken_mi('devam', tests.bugun()), false);
select tests.check('geciken_mi: onay bekleyen asla', egitim_geciken_mi('mentor_bekliyor', tests.bugun() - 30), false);
select tests.check('geciken_mi: tarih yok', egitim_geciken_mi('devam', null), false);

-- ===== Aşama 2 işlevleri aynı hesabı kullanır: egitim_benim ve egitim_mentor_listesi rapor ile çelişmez =====
select tests.as_user(tests.uid2('staff2'));
select tests.check('egitim_benim: geciken bayrağı rapor ile aynı', (select (b ->> 'geciken')::boolean from jsonb_array_elements(egitim_benim() -> 'bolumler') b limit 1), true);
select tests.as_user(tests.uid('supervisor'));
select tests.reset();
select tests.as_user(tests.uid('admin'));
select tests.check('egitim_mentor_listesi: geciken ve rapor aynı kişiyi geciken sayar',
  (select (m ->> 'geciken')::boolean from jsonb_array_elements(egitim_mentor_listesi()) m where m -> 'kisi' ->> 'id' = tests.uid2('staff2')::text), true);
select tests.reset();
