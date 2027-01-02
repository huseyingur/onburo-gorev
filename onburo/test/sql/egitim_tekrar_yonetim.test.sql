-- Eğitim Aşama 4 (v88), G3: yönetici işlevleri — egitim_tekrar_ayarla / _onizle / _isaretle / _isareti_iptal ve program kopyalamada tekrar aralığı.
-- Hepsi yalnızca Yönetici ve Manager (wiki_is_editor); yetki denetimi her iş kuralı denetiminden ÖNCE yapılır.
-- Not: test tek işlemde çalıştığından now() sabittir; tamamlanmalar bilerek geçmişe konur, işaretler now() ile atılır.
\i test/sql/egitim_kurulum.inc.sql

-- ===== Kurulum (postgres) =====
create function pg_temp.bitir(p_kisi uuid, p_bolum text, p_zaman timestamptz) returns void language plpgsql as $$
declare a uuid := gen_random_uuid();
begin
  insert into egitim_assignments (id, profile_id, program_id, start_date, closed_at, closed_reason)
    values (a, p_kisi, 'e2000000-0000-4000-8000-000000000001', (p_zaman at time zone 'Europe/Nicosia')::date - 10, p_zaman + interval '1 hour', 'tamamlandi');
  insert into egitim_section_progress (assignment_id, section_id, opened_at, due_on, test_passed_at, mentor_ok_at, mentor_ok_by)
    values (a, ('e2000000-0000-4000-8000-0000000000' || p_bolum)::uuid, p_zaman - interval '10 days', ((p_zaman - interval '5 days') at time zone 'Europe/Nicosia')::date,
            p_zaman - interval '1 hour', p_zaman, tests.uid('supervisor'));
end $$;
-- Bir kişinin bir bölümdeki durumu ('guncel' ... ya da 'satır yok')
create function pg_temp.d(p_kisi uuid, p_bolum text) returns text language sql as $$
  select coalesce((select durum from egitim_tekrar_durumlari(p_kisi, ('e2000000-0000-4000-8000-0000000000' || p_bolum)::uuid)), 'satır yok') $$;
grant execute on function pg_temp.d(uuid, text) to public;

-- Arşivli bölüm (yayınlanmış ama arşivde)
insert into egitim_sections (id, program_id, title, sort_order, target_days, test_size, published_at, archived_at) values
  ('e2000000-0000-4000-8000-000000000014', 'e2000000-0000-4000-8000-000000000001', 'Arşivli bölüm', 0, 3, 10, now(), now());

-- Bölüm A (...11, hedef 5 gün): üç kişi bitirmiş. güncel (10 gün önce), yaklaşan (12 aylık vadesine 10 gün var), dolan (13 ay önce).
select pg_temp.bitir(tests.uid('staff'),   '11', now() - interval '10 days');
select pg_temp.bitir(tests.uid2('staff2'), '11', (((tests.bugun() - interval '12 months' + interval '10 days')::date)::timestamp + interval '12 hours') at time zone 'Europe/Nicosia');
select pg_temp.bitir(tests.uid2('staff3'), '11', (((tests.bugun() - interval '13 months')::date)::timestamp + interval '12 hours') at time zone 'Europe/Nicosia');
-- Testi geçmiş ama mentor onayı bekleyen kişi: henüz tamamlanması yok
insert into profiles (id, full_name, role, user_group, active) values ('bbbbbbbb-0000-4000-8000-000000000001', 'Onay Bekleyen', 'receptionist', 'receptionist', true);
insert into egitim_assignments (id, profile_id, program_id, start_date) values
  ('e9300000-0000-4000-8000-000000000001', 'bbbbbbbb-0000-4000-8000-000000000001', 'e2000000-0000-4000-8000-000000000001', tests.bugun() - 20);
insert into egitim_section_progress (assignment_id, section_id, opened_at, due_on, test_passed_at) values
  ('e9300000-0000-4000-8000-000000000001', 'e2000000-0000-4000-8000-000000000011', now() - interval '15 days', tests.bugun() - 10, now() - interval '2 days');

-- ===== Yetki =====
-- Kişi / bölüm kimlikleri bilerek yok: yetkisiz çağıran iş kuralı hatasına bile ulaşmamalı (42501), yetkili ulaşmalı.
create temp table fn (name text, sql text, beklenen text);
grant select on fn to public;
insert into fn values
  ('egitim_tekrar_ayarla',        $$select egitim_tekrar_ayarla('99999999-0000-4000-8000-000000000000', 12)$$, 'Bölüm bulunamadı.'),
  ('egitim_tekrar_onizle',        $$select egitim_tekrar_onizle('99999999-0000-4000-8000-000000000000', 12)$$, 'Bölüm bulunamadı.'),
  ('egitim_tekrar_isaretle',      $$select egitim_tekrar_isaretle('99999999-0000-4000-8000-000000000000', 'deneme')$$, 'Bölüm yayında değil.'),
  ('egitim_tekrar_isareti_iptal', $$select egitim_tekrar_isareti_iptal('99999999-0000-4000-8000-000000000000')$$, 'İşaret bulunamadı.');
select tests.as_user(tests.uid('staff'));
select tests.denied('resepsiyonist ' || name || ' çağıramaz', sql) from fn;
select tests.as_user(tests.uid('supervisor'));
select tests.denied('süpervizör ' || name || ' çağıramaz', sql) from fn;
select tests.as_user(tests.uid2('sleader'));
select tests.denied('Shift Leader ' || name || ' çağıramaz', sql) from fn;
select tests.as_user(tests.uid('inactive'));
select tests.denied('pasif yönetici ' || name || ' çağıramaz', sql) from fn;
select tests.as_anon();
select tests.denied('anon ' || name || ' çağıramaz', sql) from fn;
select tests.as_user(tests.uid('admin'));
select tests.check('Yönetici ' || name || ' yetki kapısından geçer (iş kuralı hatası alır)', pg_temp.hata(sql), beklenen) from fn;
select tests.as_user(tests.uid('manager'));
select tests.check('Manager ' || name || ' yetki kapısından geçer (iş kuralı hatası alır)', pg_temp.hata(sql), beklenen) from fn;
select tests.reset();

-- ===== egitim_tekrar_ayarla =====
select count(*) as audit_once from audit_log where table_name = 'egitim_sections' and action = 'UPDATE' and row_id = 'e2000000-0000-4000-8000-000000000011' and details ? 'repeat_months' \gset
select tests.as_user(tests.uid('admin'));
select tests.check('ayarla: boş değer aralığı kaldırır (başlangıçta boş)', (select repeat_months is null from egitim_sections where id = 'e2000000-0000-4000-8000-000000000011'), true);
select egitim_tekrar_ayarla('e2000000-0000-4000-8000-000000000011', 12);
select tests.check('ayarla: 12 yazılır ve okunur', (select repeat_months::bigint from egitim_sections where id = 'e2000000-0000-4000-8000-000000000011'), 12);
select tests.reset();
select tests.check('ayarla: denetim kaydı oluşur',
  (select count(*) from audit_log where table_name = 'egitim_sections' and action = 'UPDATE' and row_id = 'e2000000-0000-4000-8000-000000000011' and details ? 'repeat_months') - :audit_once, 1);
select tests.as_user(tests.uid('admin'));
select egitim_tekrar_ayarla('e2000000-0000-4000-8000-000000000011', 1);
select tests.check('ayarla: alt sınır 1 kabul', (select repeat_months::bigint from egitim_sections where id = 'e2000000-0000-4000-8000-000000000011'), 1);
select egitim_tekrar_ayarla('e2000000-0000-4000-8000-000000000011', 60);
select tests.check('ayarla: üst sınır 60 kabul', (select repeat_months::bigint from egitim_sections where id = 'e2000000-0000-4000-8000-000000000011'), 60);
select tests.check('ayarla: 0 reddedilir', pg_temp.hata($$select egitim_tekrar_ayarla('e2000000-0000-4000-8000-000000000011', 0)$$), 'Tekrar aralığı 1 ile 60 ay arasında olmalı.');
select tests.check('ayarla: 61 reddedilir', pg_temp.hata($$select egitim_tekrar_ayarla('e2000000-0000-4000-8000-000000000011', 61)$$), 'Tekrar aralığı 1 ile 60 ay arasında olmalı.');
select tests.check('ayarla: eksi değer reddedilir', pg_temp.hata($$select egitim_tekrar_ayarla('e2000000-0000-4000-8000-000000000011', -3)$$), 'Tekrar aralığı 1 ile 60 ay arasında olmalı.');
select tests.check('ayarla: reddedilen değer kaydı değiştirmez', (select repeat_months::bigint from egitim_sections where id = 'e2000000-0000-4000-8000-000000000011'), 60);
select tests.check('ayarla: arşivli bölüm bulunamaz', pg_temp.hata($$select egitim_tekrar_ayarla('e2000000-0000-4000-8000-000000000014', 12)$$), 'Bölüm bulunamadı.');
select tests.check('ayarla: olmayan bölüm bulunamaz', pg_temp.hata($$select egitim_tekrar_ayarla('99999999-0000-4000-8000-000000000000', 12)$$), 'Bölüm bulunamadı.');
select tests.check('ayarla: boş bölüm kimliği bulunamaz', pg_temp.hata($$select egitim_tekrar_ayarla(null, 12)$$), 'Bölüm bulunamadı.');
select tests.check('ayarla: arşivli bölümün aralığı değişmedi', (select repeat_months is null from egitim_sections where id = 'e2000000-0000-4000-8000-000000000014'), true);
select egitim_tekrar_ayarla('e2000000-0000-4000-8000-000000000011', null);
select tests.check('ayarla: boş değer aralığı kaldırır', (select repeat_months is null from egitim_sections where id = 'e2000000-0000-4000-8000-000000000011'), true);
select tests.as_user(tests.uid('manager'));
select egitim_tekrar_ayarla('e2000000-0000-4000-8000-000000000011', 6);
select tests.check('ayarla: Manager de yazabilir', (select repeat_months::bigint from egitim_sections where id = 'e2000000-0000-4000-8000-000000000011'), 6);
select tests.reset();

-- ===== egitim_tekrar_onizle (A kayıtlı aralığı 6 ay) =====
select tests.as_user(tests.uid('admin'));
select egitim_tekrar_onizle('e2000000-0000-4000-8000-000000000011', 12) as o12 \gset
select tests.check('önizle 12 ay: bitiren', (:'o12'::jsonb)->>'bitiren', '3');
select tests.check('önizle 12 ay: güncel', (:'o12'::jsonb)->>'guncel', '1');
select tests.check('önizle 12 ay: yaklaşan', (:'o12'::jsonb)->>'yaklasan', '1');
select tests.check('önizle 12 ay: dolan', (:'o12'::jsonb)->>'dolan', '1');
select tests.check('önizle 12 ay: okunmalı', (:'o12'::jsonb)->>'okunmali', '0');
select egitim_tekrar_onizle('e2000000-0000-4000-8000-000000000011', 3) as o3 \gset
select tests.check('önizle 3 ay: güncel', (:'o3'::jsonb)->>'guncel', '1');
select tests.check('önizle 3 ay: yaklaşan', (:'o3'::jsonb)->>'yaklasan', '0');
select tests.check('önizle 3 ay: dolan', (:'o3'::jsonb)->>'dolan', '2');
select egitim_tekrar_onizle('e2000000-0000-4000-8000-000000000011', null) as o0 \gset
select tests.check('önizle aralıksız: hepsi güncel, bitiren aynı', ((:'o0'::jsonb)->>'bitiren') || '/' || ((:'o0'::jsonb)->>'guncel'), '3/3');
select tests.check('önizleme kayıtlı aralığı değiştirmez', (select repeat_months::bigint from egitim_sections where id = 'e2000000-0000-4000-8000-000000000011'), 6);
select tests.check('önizleme işaret yazmaz', (select count(*) from egitim_tekrar_isaretleri), 0);
select tests.check('önizleme atama yazmaz', (select count(*) from egitim_assignments where kind = 'tekrar'), 0);
select tests.check('önizle: 61 reddedilir', pg_temp.hata($$select egitim_tekrar_onizle('e2000000-0000-4000-8000-000000000011', 61)$$), 'Tekrar aralığı 1 ile 60 ay arasında olmalı.');
select tests.check('önizle: arşivli bölüm bulunamaz', pg_temp.hata($$select egitim_tekrar_onizle('e2000000-0000-4000-8000-000000000014', 12)$$), 'Bölüm bulunamadı.');
select tests.as_user(tests.uid('manager'));
select tests.check('önizle: Manager de görür', (egitim_tekrar_onizle('e2000000-0000-4000-8000-000000000011', 12))->>'bitiren', '3');
select tests.reset();

-- ===== egitim_tekrar_isaretle (A kayıtlı aralığı 12 ay) =====
select tests.as_user(tests.uid('admin'));
select egitim_tekrar_ayarla('e2000000-0000-4000-8000-000000000011', 12);
select tests.check('işaretle: yayında olmayan bölüm', pg_temp.hata($$select egitim_tekrar_isaretle('e2000000-0000-4000-8000-000000000013', 'not')$$), 'Bölüm yayında değil.');
select tests.check('işaretle: arşivli bölüm', pg_temp.hata($$select egitim_tekrar_isaretle('e2000000-0000-4000-8000-000000000014', 'not')$$), 'Bölüm yayında değil.');
select tests.check('işaretle: kimse bitirmemiş bölüm (B)', pg_temp.hata($$select egitim_tekrar_isaretle('e2000000-0000-4000-8000-000000000012', 'not')$$), 'Bu bölümü bitirmiş kimse yok.');
select tests.check('işaretle: boş not', pg_temp.hata($$select egitim_tekrar_isaretle('e2000000-0000-4000-8000-000000000011', '')$$), 'Not 1 ile 300 karakter arasında olmalı.');
select tests.check('işaretle: yalnızca boşluktan oluşan not', pg_temp.hata($$select egitim_tekrar_isaretle('e2000000-0000-4000-8000-000000000011', E'  \n ')$$), 'Not 1 ile 300 karakter arasında olmalı.');
select tests.check('işaretle: yalnızca sekme ve satır sonundan oluşan not', pg_temp.hata($$select egitim_tekrar_isaretle('e2000000-0000-4000-8000-000000000011', E'\t\r\n')$$), 'Not 1 ile 300 karakter arasında olmalı.');
select tests.check('işaretle: kırpılınca 300 karakteri aşan not (301 + boşluk) yine reddedilir', pg_temp.hata($$select egitim_tekrar_isaretle('e2000000-0000-4000-8000-000000000011', ' ' || repeat('a', 301) || E'\n')$$), 'Not 1 ile 300 karakter arasında olmalı.');
select tests.check('işaretle: boş (null) not', pg_temp.hata($$select egitim_tekrar_isaretle('e2000000-0000-4000-8000-000000000011', null)$$), 'Not 1 ile 300 karakter arasında olmalı.');
select tests.check('işaretle: 301 karakterlik not', pg_temp.hata($$select egitim_tekrar_isaretle('e2000000-0000-4000-8000-000000000011', repeat('a', 301))$$), 'Not 1 ile 300 karakter arasında olmalı.');
select tests.check('işaretle: reddedilen çağrılar işaret yazmadı', (select count(*) from egitim_tekrar_isaretleri), 0);

-- Geçerli çağrı: tam 300 karakter (sınır). Dönen sayı = bitirmiş 3 kişi; onay bekleyen sayılmaz.
select egitim_tekrar_isaretle('e2000000-0000-4000-8000-000000000011', repeat('ş', 300)) as n1 \gset
select tests.check('işaretle: dönen sayı bölümü bitiren kişi sayısıdır (onay bekleyen hariç)', :'n1', '3');
select tests.check('işaretle: bir işaret satırı eklendi', (select count(*) from egitim_tekrar_isaretleri), 1);
select tests.check('işaretle: not 300 karakter saklandı', (select char_length(note)::bigint from egitim_tekrar_isaretleri), 300);
select tests.check('işaretle: due_on = bugün + bölümün hedef günü (5)', (select due_on::text from egitim_tekrar_isaretleri), (tests.bugun() + 5)::text);
select tests.check('işaretle: işaretleyen çağıran yönetici', (select marked_by = tests.uid('admin') from egitim_tekrar_isaretleri), true);
select tests.check('işaretle: iptal alanları boş', (select cancelled_at is null and cancelled_by is null from egitim_tekrar_isaretleri), true);
select id as isaret1 from egitim_tekrar_isaretleri \gset
select tests.reset();
select tests.check('işaretten sonra güncel olan okunmalı olur', pg_temp.d(tests.uid('staff'), '11'), 'okunmali');
select tests.check('işaretten sonra yaklaşan okunmalı olur', pg_temp.d(tests.uid2('staff2'), '11'), 'okunmali');
select tests.check('işaretten sonra dolan okunmalı olur', pg_temp.d(tests.uid2('staff3'), '11'), 'okunmali');
select tests.check('testi geçmiş ama mentor onayı bekleyen kişi işaretten etkilenmez (satırı yok)', pg_temp.d('bbbbbbbb-0000-4000-8000-000000000001', '11'), 'satır yok');
select tests.check('işaretin kimliği durum satırında döner',
  (select isaret_id::text from egitim_tekrar_durumlari(tests.uid('staff'), 'e2000000-0000-4000-8000-000000000011')), :'isaret1');

-- ===== egitim_tekrar_isareti_iptal =====
select tests.as_user(tests.uid('admin'));
select egitim_tekrar_isareti_iptal(:'isaret1');
select tests.check('geri alma: satır silinmedi', (select count(*) from egitim_tekrar_isaretleri where id = :'isaret1'), 1);
select tests.check('geri alma: iptal eden ve zaman yazıldı', (select cancelled_by = tests.uid('admin') and cancelled_at is not null from egitim_tekrar_isaretleri where id = :'isaret1'), true);
select tests.check('geri alma: ikinci iptal reddedilir', pg_temp.hata(format($$select egitim_tekrar_isareti_iptal(%L)$$, :'isaret1')), 'İşaret zaten geri alınmış.');
select tests.check('geri alma: olmayan işaret bulunamaz', pg_temp.hata($$select egitim_tekrar_isareti_iptal('99999999-0000-4000-8000-000000000000')$$), 'İşaret bulunamadı.');
select tests.check('geri alma: boş kimlik bulunamaz', pg_temp.hata($$select egitim_tekrar_isareti_iptal(null)$$), 'İşaret bulunamadı.');
select tests.reset();
select tests.check('geri alma sonrası okunmalı kalkar (güncel)', pg_temp.d(tests.uid('staff'), '11'), 'guncel');
select tests.check('geri alma sonrası okunmalı kalkar (yaklaşan)', pg_temp.d(tests.uid2('staff2'), '11'), 'yaklasiyor' );
select tests.check('geri alma sonrası okunmalı kalkar (dolan)', pg_temp.d(tests.uid2('staff3'), '11'), 'doldu');

-- İkinci işaret: not kırpılır; başlamış tekrar geri almadan etkilenmez; Manager geri alabilir.
select tests.as_user(tests.uid('admin'));
select egitim_tekrar_isaretle('e2000000-0000-4000-8000-000000000011', E'  Giriş prosedürü değişti.  ') as n2 \gset
select tests.check('ikinci işaret: sayı yine 3', :'n2', '3');
select id as isaret2 from egitim_tekrar_isaretleri where cancelled_at is null \gset
select tests.check('ikinci işaret: not kırpılarak saklanır', (select note from egitim_tekrar_isaretleri where id = :'isaret2'), 'Giriş prosedürü değişti.');
select tests.reset();
-- staff2 bu işaret yüzünden tekrara başlamış sayılsın (Aşama 4'ün G4 işlevi henüz yok: doğrudan kayıt)
insert into egitim_assignments (id, profile_id, program_id, start_date, kind, section_id, reason)
  values ('e9300000-0000-4000-8000-000000000002', tests.uid2('staff2'), 'e2000000-0000-4000-8000-000000000001', tests.bugun(), 'tekrar', 'e2000000-0000-4000-8000-000000000011', 'okunmali');
insert into egitim_section_progress (assignment_id, section_id, opened_at, due_on) values
  ('e9300000-0000-4000-8000-000000000002', 'e2000000-0000-4000-8000-000000000011', now(), tests.bugun() + 5);
select tests.as_user(tests.uid('manager'));
select egitim_tekrar_isareti_iptal(:'isaret2');
select tests.check('Manager geri alabilir', (select cancelled_by = tests.uid('manager') from egitim_tekrar_isaretleri where id = :'isaret2'), true);
select tests.reset();
select tests.check('başlamış tekrar geri almadan etkilenmez (hâlâ açık)', (select count(*) from egitim_assignments where id = 'e9300000-0000-4000-8000-000000000002' and closed_at is null), 1);
select tests.check('geri alınan işaretin satırı duruyor (toplam 2)', (select count(*) from egitim_tekrar_isaretleri), 2);

-- ===== egitim_program_kopyala: tekrar aralığı kopyalanır, işaretler kopyalanmaz =====
update egitim_sections set repeat_months = 12 where id = 'e2000000-0000-4000-8000-000000000011';
update egitim_sections set repeat_months = 1 where id = 'e2000000-0000-4000-8000-000000000012';
update egitim_sections set repeat_months = 9 where id = 'e2000000-0000-4000-8000-000000000013';   -- yayında değil: kopyalanmaz
select tests.as_user(tests.uid('admin'));
select egitim_program_kopyala('receptionist', 'bellboy') as hedef \gset
select tests.reset();
select tests.check('kopya: yalnızca yayındaki, arşivsiz iki bölüm gelir', (select count(*) from egitim_sections where program_id = :'hedef'), 2);
select tests.check('kopya: tekrar aralığı kaynakla aynı (sıra: A, B)', (select string_agg(repeat_months::text, ',' order by sort_order) from egitim_sections where program_id = :'hedef'), '12,1');
select tests.check('kopya: hedefte işaret satırı yok', (select count(*) from egitim_tekrar_isaretleri where section_id in (select id from egitim_sections where program_id = :'hedef')), 0);
select tests.check('kopya: kaynaktaki işaretler yerinde', (select count(*) from egitim_tekrar_isaretleri where section_id = 'e2000000-0000-4000-8000-000000000011'), 2);
select tests.check('kopya: kaynağın aralığı değişmedi', (select repeat_months::bigint from egitim_sections where id = 'e2000000-0000-4000-8000-000000000011'), 12);
