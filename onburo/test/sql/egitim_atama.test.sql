-- Eğitim Aşama 2: atama işlevleri (egitim_ata, egitim_toplu_ata, egitim_atama_degistir, egitim_atama_kapat) ve arşiv engelleri.
-- Hepsi yalnızca Yönetici ve Manager (wiki_is_editor); kurallar veritabanında uygulanır.
\i test/sql/egitim_kurulum.inc.sql

-- Ek içerik: yayınlanmış bölümü olmayan bir süpervizör programı
insert into egitim_programs (id, user_group, name) values ('e2000000-0000-4000-8000-000000000003', 'supervisor', 'Süpervizör (yayında bölüm yok)');
insert into egitim_sections (id, program_id, title, sort_order, published_at) values
  ('e2000000-0000-4000-8000-0000000000b1', 'e2000000-0000-4000-8000-000000000003', 'Yayınlanmamış', 1, null);

-- ===== Yetki: Yönetici ve Manager dışında kimse çağıramaz =====
create temp table fn (name text, sql text);
grant select on fn to public;
insert into fn values
  ('egitim_ata', $$select egitim_ata(tests.uid2('staff3'), tests.bugun(), null, null)$$),
  ('egitim_toplu_ata', $$select egitim_toplu_ata('receptionist', tests.bugun())$$),
  ('egitim_atama_degistir', $$select egitim_atama_degistir('99999999-0000-4000-8000-000000000000', null, null)$$),
  ('egitim_atama_kapat', $$select egitim_atama_kapat('99999999-0000-4000-8000-000000000000')$$);
select tests.as_user(tests.uid('staff'));
select tests.denied('personel ' || name || ' çağıramaz', sql) from fn;
select tests.as_user(tests.uid('supervisor'));
select tests.denied('süpervizör ' || name || ' çağıramaz', sql) from fn;
select tests.as_user(tests.uid('inactive'));
select tests.denied('pasif yönetici ' || name || ' çağıramaz', sql) from fn;
select tests.as_anon();
select tests.denied('anon ' || name || ' çağıramaz', sql) from fn;
select tests.as_user(tests.uid('admin'));
select tests.denied('yönetici bile egitim_bolum_arsiv_engeli çağıramaz (iç kanca)', $$select egitim_bolum_arsiv_engeli('e2000000-0000-4000-8000-000000000011')$$);
select tests.denied('yönetici bile egitim_program_arsiv_engeli çağıramaz (iç kanca)', $$select egitim_program_arsiv_engeli('e2000000-0000-4000-8000-000000000001')$$);

-- ===== egitim_ata: reddedilen durumlar =====
select tests.as_user(tests.uid('admin'));
select tests.fails('geçmiş başlangıç tarihi reddedilir', $$select egitim_ata(tests.uid2('staff2'), tests.bugun() - 1, null, null)$$, 'P0001');
select tests.check('geçmiş tarih iletisi', pg_temp.hata($$select egitim_ata(tests.uid2('staff2'), tests.bugun() - 1, null, null)$$), 'Başlangıç tarihi bugünden önce olamaz.');
select tests.fails('boş başlangıç tarihi reddedilir', $$select egitim_ata(tests.uid2('staff2'), null, null, null)$$, 'P0001');
select tests.fails('olmayan kişi reddedilir', $$select egitim_ata('99999999-0000-4000-8000-000000000000', tests.bugun(), null, null)$$, 'P0001');
select tests.fails('boş kişi reddedilir', $$select egitim_ata(null, tests.bugun(), null, null)$$, 'P0001');
select tests.fails('pasif kişiye atama yapılamaz', $$select egitim_ata(tests.uid2('istaff'), tests.bugun(), null, null)$$, 'P0001');
select tests.check('pasif kişi iletisi', pg_temp.hata($$select egitim_ata(tests.uid2('istaff'), tests.bugun(), null, null)$$), 'Pasif kişiye atama yapılamaz.');
select tests.fails('programı olmayan pozisyon (bellboy) reddedilir', $$select egitim_ata(tests.uid2('bellboy'), tests.bugun(), null, null)$$, 'P0001');
select tests.check('program yok iletisi', pg_temp.hata($$select egitim_ata(tests.uid2('bellboy'), tests.bugun(), null, null)$$), 'Bu pozisyon için program yok.');
select tests.fails('yayınlanmış bölümü olmayan program reddedilir (süpervizör)', $$select egitim_ata(tests.uid2('super2'), tests.bugun(), null, null)$$, 'P0001');
select tests.check('yayında bölüm yok iletisi', pg_temp.hata($$select egitim_ata(tests.uid2('super2'), tests.bugun(), null, null)$$), 'Programın ilk bölümü yayınlanmadan atama yapılamaz.');
select tests.fails('mentor resepsiyonist grubundan olamaz', $$select egitim_ata(tests.uid2('staff2'), tests.bugun(), tests.uid2('staff3'), null)$$, 'P0001');
select tests.check('mentor grubu iletisi', pg_temp.hata($$select egitim_ata(tests.uid2('staff2'), tests.bugun(), tests.uid2('staff3'), null)$$), 'Mentor Süpervizör, Shift Leader, Yönetici veya Manager olmalı.');
select tests.fails('pasif mentor reddedilir', $$select egitim_ata(tests.uid2('staff2'), tests.bugun(), tests.uid2('imentor'), null)$$, 'P0001');
select tests.fails('olmayan mentor reddedilir', $$select egitim_ata(tests.uid2('staff2'), tests.bugun(), '99999999-0000-4000-8000-000000000000', null)$$, 'P0001');
select tests.fails('resepsiyonist kendini mentor yapamaz', $$select egitim_ata(tests.uid2('staff2'), tests.bugun(), tests.uid2('staff2'), null)$$, 'P0001');
select tests.fails('yedek mentor asıl mentörle aynı olamaz', $$select egitim_ata(tests.uid2('staff2'), tests.bugun(), tests.uid('supervisor'), tests.uid('supervisor'))$$, 'P0001');
select tests.check('yedek = mentor iletisi', pg_temp.hata($$select egitim_ata(tests.uid2('staff2'), tests.bugun(), tests.uid('supervisor'), tests.uid('supervisor'))$$), 'Yedek mentor asıl mentordan farklı olmalı.');
select tests.fails('mentor olmadan yedek mentor reddedilir', $$select egitim_ata(tests.uid2('staff2'), tests.bugun(), null, tests.uid('supervisor'))$$, 'P0001');
select tests.fails('yedek mentor da mentör grubundan olmalı', $$select egitim_ata(tests.uid2('staff2'), tests.bugun(), tests.uid('supervisor'), tests.uid2('staff3'))$$, 'P0001');
select tests.fails('pasif yedek mentor reddedilir', $$select egitim_ata(tests.uid2('staff2'), tests.bugun(), tests.uid('supervisor'), tests.uid2('imentor'))$$, 'P0001');
select tests.check('reddedilen çağrılar hiçbir atama bırakmadı', (select count(*) from egitim_assignments), 0);

-- ===== egitim_ata: başarılı =====
create temp table a1 as select egitim_ata(tests.uid('staff'), tests.bugun() + 3, tests.uid('supervisor'), tests.uid2('sleader')) as id;
select tests.check('atama oluştu', (select count(*) from egitim_assignments where id = (select id from a1) and profile_id = tests.uid('staff') and closed_at is null), 1);
select tests.check('atama kişinin pozisyonunun programına bağlı', (select program_id::text from egitim_assignments where id = (select id from a1)), 'e2000000-0000-4000-8000-000000000001');
select tests.check('mentor ve yedek yazıldı', (select (mentor_id = tests.uid('supervisor') and backup_mentor_id = tests.uid2('sleader'))::text from egitim_assignments where id = (select id from a1)), 'true');
select tests.check('yalnızca ilk bölümün satırı açıldı', (select count(*) from egitim_section_progress where assignment_id = (select id from a1)), 1);
select tests.check('ilk bölüm A', (select section_id::text from egitim_section_progress where assignment_id = (select id from a1)), 'e2000000-0000-4000-8000-000000000011');
select tests.check('açılış zamanı başlangıç günü gece yarısı (Nicosia)', (select opened_at = ((tests.bugun() + 3)::timestamp at time zone 'Europe/Nicosia') from egitim_section_progress where assignment_id = (select id from a1)), true);
select tests.check('hedef tarih = başlangıç + hedef gün (5)', (select due_on = tests.bugun() + 3 + 5 from egitim_section_progress where assignment_id = (select id from a1)), true);
select tests.reset();
select tests.check('başlangıcı ileride atamada bölüm henüz açık değil', (select egitim_bolum_acik((select id from a1), 'e2000000-0000-4000-8000-000000000011')), false);
select tests.as_user(tests.uid('admin'));
select tests.fails('aynı kişiye ikinci açık atama (çift çağrı) reddedilir, tek atama kalır', $$select egitim_ata(tests.uid('staff'), tests.bugun(), null, null)$$, 'P0001');
select tests.check('çift atama iletisi', pg_temp.hata($$select egitim_ata(tests.uid('staff'), tests.bugun(), null, null)$$), 'Kişinin zaten açık bir ataması var.');
select tests.check('kişide tek açık atama var', (select count(*) from egitim_assignments where profile_id = tests.uid('staff') and closed_at is null), 1);
create temp table a2 as select egitim_ata(tests.uid2('staff2'), tests.bugun(), null, null) as id;
select tests.reset();
select tests.check('bugün başlayan atamada bölüm açık (iç yardımcı)', (select egitim_bolum_acik((select id from a2), 'e2000000-0000-4000-8000-000000000011')), true);
select tests.check('mentorsuz atama olabilir', (select mentor_id is null and backup_mentor_id is null from egitim_assignments where id = (select id from a2)), true);
select tests.as_user(tests.uid('manager'));
select tests.check('manager atama yapar', (select count(*) from (select egitim_ata(tests.uid2('staff3'), tests.bugun(), tests.uid('manager'), null)) x), 1);
select tests.reset();
select tests.check('atama denetim kaydına düştü', (select count(*) from audit_log where table_name = 'egitim_assignments' and action = 'INSERT'), 3);

-- ===== Toplu atama =====
select tests.as_user(tests.uid('admin'));
select tests.fails('toplu atama geçmiş tarihle reddedilir', $$select egitim_toplu_ata('receptionist', tests.bugun() - 1)$$, 'P0001');
select tests.fails('toplu atama: programı olmayan pozisyon reddedilir', $$select egitim_toplu_ata('bellboy', tests.bugun())$$, 'P0001');
select tests.fails('toplu atama: bilinmeyen pozisyon reddedilir', $$select egitim_toplu_ata('xyz', tests.bugun())$$, 'P0001');
select tests.fails('toplu atama: yayında bölümü olmayan program reddedilir', $$select egitim_toplu_ata('supervisor', tests.bugun())$$, 'P0001');
-- Bu noktada resepsiyonist grubunda: staff (açık atama), staff2 (açık atama), staff3 (açık atama), istaff (pasif); hepsi atlanır
create temp table t0 as select egitim_toplu_ata('receptionist', tests.bugun() + 1) as r;
select tests.check('hepsi atlandı: atanan 0', (select (r ->> 'atanan')::int from t0), 0);
select tests.check('3 açık atama + 1 pasif = 4 atlanan', (select jsonb_array_length(r -> 'atlanan') from t0), 4);
select tests.check('pasif kişi nedeniyle listelendi', (select (select a ->> 'neden' from jsonb_array_elements(r -> 'atlanan') a where a ->> 'id' = tests.uid2('istaff')::text) from t0), 'Pasif kişi');
select tests.check('açık atamalı kişi nedeniyle listelendi', (select (select a ->> 'neden' from jsonb_array_elements(r -> 'atlanan') a where a ->> 'id' = tests.uid('staff')::text) from t0), 'Açık ataması var');
select tests.check('atlananda ad var', (select (select a ->> 'ad' from jsonb_array_elements(r -> 'atlanan') a where a ->> 'id' = tests.uid('staff')::text) from t0), 'Resepsiyonist Deneme');
-- İki kişiyi kapat: kapatılanlar yeniden atanır; pasif ve açıklar atlanır
select egitim_atama_kapat((select id from a2));
select egitim_atama_kapat((select id from egitim_assignments where profile_id = tests.uid2('staff3') and closed_at is null));
create temp table t1 as select egitim_toplu_ata('receptionist', tests.bugun() + 1) as r;
select tests.check('kapatılan iki kişi yeniden atandı', (select (r ->> 'atanan')::int from t1), 2);
select tests.check('atlananlar: açık atamalı (staff) ve pasif', (select jsonb_array_length(r -> 'atlanan') from t1), 2);
select tests.check('toplu atama mentorsuz', (select count(*) from egitim_assignments where profile_id in (tests.uid2('staff2'), tests.uid2('staff3')) and closed_at is null and mentor_id is null and backup_mentor_id is null), 2);
select tests.check('toplu atamanın ilk bölümü yarın açılacak', (select count(*) from egitim_section_progress sp join egitim_assignments a on a.id = sp.assignment_id
  where a.profile_id in (tests.uid2('staff2'), tests.uid2('staff3')) and a.closed_at is null and sp.opened_at = ((tests.bugun() + 1)::timestamp at time zone 'Europe/Nicosia')), 2);
select tests.check('toplu atama başka pozisyona dokunmaz (bellboy)', (select count(*) from egitim_assignments where profile_id = tests.uid2('bellboy')), 0);

-- ===== Kapatma ve yeniden atama =====
select tests.check('kapatılan atama iptal olarak kapandı', (select closed_reason from egitim_assignments where id = (select id from a2)), 'iptal');
select tests.check('kapatılan atamanın kapanış zamanı var', (select closed_at is not null from egitim_assignments where id = (select id from a2)), true);
select tests.fails('zaten kapalı atama tekrar kapatılamaz', format($$select egitim_atama_kapat(%L)$$, (select id from a2)), 'P0001');
select tests.fails('olmayan atama kapatılamaz', $$select egitim_atama_kapat('99999999-0000-4000-8000-000000000000')$$, 'P0001');
select tests.fails('kapalı atama değiştirilemez', format($$select egitim_atama_degistir(%L, null, null)$$, (select id from a2)), 'P0001');

-- ===== Mentor değiştirme =====
select egitim_atama_degistir((select id from a1), tests.uid2('super2'), null);
select tests.check('mentor değişti, yedek boşaldı', (select (mentor_id = tests.uid2('super2') and backup_mentor_id is null)::text from egitim_assignments where id = (select id from a1)), 'true');
select egitim_atama_degistir((select id from a1), tests.uid('supervisor'), tests.uid2('sleader'));
select tests.check('mentor ve yedek yeniden yazıldı', (select (mentor_id = tests.uid('supervisor') and backup_mentor_id = tests.uid2('sleader'))::text from egitim_assignments where id = (select id from a1)), 'true');
select tests.fails('değiştirirken mentor resepsiyonist olamaz', format($$select egitim_atama_degistir(%L, %L, null)$$, (select id from a1), tests.uid2('staff3')), 'P0001');
select tests.fails('değiştirirken yedek = mentor olamaz', format($$select egitim_atama_degistir(%L, %L, %L)$$, (select id from a1), tests.uid('supervisor'), tests.uid('supervisor')), 'P0001');
select tests.fails('değiştirirken yedek mentor mentorsuz olamaz', format($$select egitim_atama_degistir(%L, null, %L)$$, (select id from a1), tests.uid('supervisor')), 'P0001');
select egitim_atama_degistir((select id from a1), null, null);
select tests.check('mentor boşaltılabilir', (select (mentor_id is null and backup_mentor_id is null)::text from egitim_assignments where id = (select id from a1)), 'true');
select tests.check('değiştirme denetlenir', (select count(*) from audit_log where table_name = 'egitim_assignments' and action = 'UPDATE' and details ? 'mentor_id'), 3);

-- ===== Kişinin grubu değişse atama kendi programıyla sürer =====
select tests.reset();
update egitim_section_progress set opened_at = now() - interval '1 hour' where assignment_id = (select id from a1);
select tests.check('grup değişmeden ders erişimi açık', (select egitim_alt_bolum_erisimi((select id from a1), 'e2000000-0000-4000-8000-000000000021')), 'ok');
update profiles set user_group = 'bellboy' where id = tests.uid('staff');
select tests.check('grup değişse atama aynı programda kalır', (select program_id::text from egitim_assignments where id = (select id from a1)), 'e2000000-0000-4000-8000-000000000001');
select tests.check('grup değişse de ders erişimi sürer', (select egitim_alt_bolum_erisimi((select id from a1), 'e2000000-0000-4000-8000-000000000021')), 'ok');
update profiles set user_group = 'receptionist' where id = tests.uid('staff');

-- ===== Arşiv engelleri (kancalar iç kullanım: postgres olarak) =====
select tests.check('bölümde çalışan 3 kişi: kanca iletisi', (select egitim_bolum_arsiv_engeli('e2000000-0000-4000-8000-000000000011')), '3 kişi bu bölümde; önce atamaları kapatın veya bitmelerini bekleyin.');
select tests.check('henüz kimsenin ulaşmadığı bölümde engel yok', (select egitim_bolum_arsiv_engeli('e2000000-0000-4000-8000-000000000012')) is null, true);
select tests.check('programda açık atama var: kanca iletisi', (select egitim_program_arsiv_engeli('e2000000-0000-4000-8000-000000000001')), '3 kişinin açık ataması var; önce atamaları kapatın veya bitmelerini bekleyin.');
select tests.check('açık ataması olmayan programda engel yok', (select egitim_program_arsiv_engeli('e2000000-0000-4000-8000-000000000003')) is null, true);
select tests.as_user(tests.uid('admin'));
select tests.fails('açık atamalı bölüm arşivlenemez', $$select egitim_bolum_arsivle('e2000000-0000-4000-8000-000000000011')$$, 'P0001');
select tests.check('arşiv iletisi', pg_temp.hata($$select egitim_bolum_arsivle('e2000000-0000-4000-8000-000000000011')$$), '3 kişi bu bölümde; önce atamaları kapatın veya bitmelerini bekleyin.');
select tests.fails('açık atamalı program arşivlenemez', $$select egitim_program_arsivle('e2000000-0000-4000-8000-000000000001')$$, 'P0001');
select tests.check('reddedilen arşivlemede bölüm arşivlenmedi', (select archived_at is null from egitim_sections where id = 'e2000000-0000-4000-8000-000000000011'), true);
select tests.check('reddedilen arşivlemede program arşivlenmedi', (select archived_at is null from egitim_programs where id = 'e2000000-0000-4000-8000-000000000001'), true);
select tests.reset();
-- Bölümü bitirip onay alan kişi sayıdan düşer
update egitim_section_progress set test_passed_at = now(), mentor_ok_at = now(), mentor_ok_by = tests.uid('supervisor')
  where assignment_id = (select id from a1) and section_id = 'e2000000-0000-4000-8000-000000000011';
select tests.check('onay alan kişi bölüm sayısından düşer (2 kişi kaldı)', (select egitim_bolum_arsiv_engeli('e2000000-0000-4000-8000-000000000011')), '2 kişi bu bölümde; önce atamaları kapatın veya bitmelerini bekleyin.');
select tests.check('onay alsa da atama açık: program sayısı 3', (select egitim_program_arsiv_engeli('e2000000-0000-4000-8000-000000000001')), '3 kişinin açık ataması var; önce atamaları kapatın veya bitmelerini bekleyin.');
select tests.as_user(tests.uid('admin'));
select egitim_atama_kapat((select id from a1));
select egitim_atama_kapat((select id from egitim_assignments where profile_id = tests.uid2('staff2') and closed_at is null));
select tests.reset();
select tests.check('kapatılan atamalar sayılmaz: bölümde 1 kişi', (select egitim_bolum_arsiv_engeli('e2000000-0000-4000-8000-000000000011')), '1 kişi bu bölümde; önce atamaları kapatın veya bitmelerini bekleyin.');
select tests.check('kapatılan atamalar sayılmaz: programda 1 kişi', (select egitim_program_arsiv_engeli('e2000000-0000-4000-8000-000000000001')), '1 kişinin açık ataması var; önce atamaları kapatın veya bitmelerini bekleyin.');
select tests.as_user(tests.uid('admin'));
select egitim_atama_kapat((select id from egitim_assignments where profile_id = tests.uid2('staff3') and closed_at is null));
select tests.reset();
select tests.check('açık atama kalmayınca bölüm engeli yok', (select egitim_bolum_arsiv_engeli('e2000000-0000-4000-8000-000000000011')) is null, true);
select tests.check('açık atama kalmayınca program engeli yok', (select egitim_program_arsiv_engeli('e2000000-0000-4000-8000-000000000001')) is null, true);
select tests.as_user(tests.uid('admin'));
select egitim_bolum_arsivle('e2000000-0000-4000-8000-000000000011');
select tests.check('açık atama kalmayınca bölüm arşivlenir', (select archived_at is not null from egitim_sections where id = 'e2000000-0000-4000-8000-000000000011'), true);
select egitim_program_arsivle('e2000000-0000-4000-8000-000000000001');
select tests.check('açık atama kalmayınca program arşivlenir', (select archived_at is not null from egitim_programs where id = 'e2000000-0000-4000-8000-000000000001'), true);
select tests.fails('arşivli programın pozisyonuna atama yapılamaz', $$select egitim_ata(tests.uid2('staff3'), tests.bugun(), null, null)$$, 'P0001');
select tests.check('arşivli program iletisi', pg_temp.hata($$select egitim_ata(tests.uid2('staff3'), tests.bugun(), null, null)$$), 'Bu pozisyon için program yok.');

-- ===== Mentör grubundaki kişinin ataması: kendi mentoru olamaz =====
select tests.reset();
update egitim_sections set published_at = now() where id = 'e2000000-0000-4000-8000-0000000000b1';
select tests.as_user(tests.uid('admin'));
select tests.fails('kişi kendi mentoru olamaz (süpervizör)', $$select egitim_ata(tests.uid2('super2'), tests.bugun(), tests.uid2('super2'), null)$$, 'P0001');
select tests.check('kendi mentoru iletisi', pg_temp.hata($$select egitim_ata(tests.uid2('super2'), tests.bugun(), tests.uid2('super2'), null)$$), 'Kişi kendi mentoru olamaz.');
select tests.fails('kişi kendi yedek mentoru olamaz (süpervizör)', $$select egitim_ata(tests.uid2('super2'), tests.bugun(), tests.uid('supervisor'), tests.uid2('super2'))$$, 'P0001');
create temp table a3 as select egitim_ata(tests.uid2('super2'), tests.bugun(), tests.uid('supervisor'), null) as id;
select tests.check('süpervizör programına atama yapıldı (yayınlanmış ilk bölüm)', (select count(*) from egitim_section_progress where assignment_id = (select id from a3) and section_id = 'e2000000-0000-4000-8000-0000000000b1'), 1);
select tests.fails('atamayı değiştirirken kişi kendi mentoru olamaz', format($$select egitim_atama_degistir(%L, %L, null)$$, (select id from a3), tests.uid2('super2')), 'P0001');
select tests.check('süpervizör ataması değiştirilemeden kaldı', (select mentor_id::text from egitim_assignments where id = (select id from a3)), tests.uid('supervisor')::text);
