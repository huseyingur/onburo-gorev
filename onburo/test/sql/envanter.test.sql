-- v86: envanter ürünleri, haftalık sayım ve görev bağlantısı
\i test/sql/envanter_kur.sql
\! bash test/sql/kontrol_hazirla.sh /tmp/envanter.sql 86
\i /tmp/envanter.sql

-- Tarihler bugüne göre: hafta = yarının haftası (bugün pazarsa gelecek hafta), böylece bugün de yarın da pencerenin içinde
select set_config('t.d', (now() at time zone 'Europe/Nicosia')::date::text, false);
select set_config('t.h', date_trunc('week', current_setting('t.d')::date + 1)::date::text, false);
create function tests.d() returns date language sql stable as $$ select current_setting('t.d')::date $$;
create function tests.h() returns date language sql stable as $$ select current_setting('t.h')::date $$;

-- Ürün listesi: yalnız yönetim yazar, silme yok
select tests.as_user(tests.uid('supervisor'));
insert into env_urun (id, ad, tur, ekipler) values
  ('e0000000-0000-0000-0000-000000000001', 'Bileklik', 'yogunluk', '{resepsiyon,bellboy_buggy}'),
  ('e0000000-0000-0000-0000-000000000002', 'Kalem', 'yogunluk', '{resepsiyon}'),
  ('e0000000-0000-0000-0000-000000000004', 'Terlik', 'yogunluk', '{rezidans}');
insert into env_urun (id, ad, tur, ekipler, paket, minimum, talep_miktari) values
  ('e0000000-0000-0000-0000-000000000003', 'Çakmak', 'sabit', '{bellboy_buggy}', 50, 50, 200);
insert into env_urun (id, ad, tur, aktif) values ('e0000000-0000-0000-0000-000000000005', 'Eski ürün', 'yogunluk', false);
select tests.check('varsayılanlar', (select paket || ' ' || minimum || ' ' || kisi_basi || ' ' || ekipler::text from env_urun where ad = 'Eski ürün'), '1 0 1 {resepsiyon}');
select tests.fails('aynı ad iki kez olmaz', $$insert into env_urun (ad, tur) values ('Kalem', 'yogunluk')$$, '23505');
select tests.fails('sabit üründe talep miktarı zorunlu', $$insert into env_urun (ad, tur) values ('x', 'sabit')$$, '23514');
select tests.fails('talep miktarı paket katı olmalı', $$insert into env_urun (ad, tur, paket, talep_miktari) values ('x', 'sabit', 50, 75)$$, '23514');
select tests.fails('ekip boş olamaz', $$insert into env_urun (ad, tur, ekipler) values ('x', 'yogunluk', '{}')$$, '23514');
select tests.fails('bilinmeyen ekip olmaz', $$insert into env_urun (ad, tur, ekipler) values ('x', 'yogunluk', '{spa}')$$, '23514');
select tests.fails('paket sıfır olmaz', $$insert into env_urun (ad, tur, paket) values ('x', 'yogunluk', 0)$$, '23514');
select tests.fails('minimum eksi olmaz', $$insert into env_urun (ad, tur, minimum) values ('x', 'yogunluk', -1)$$, '23514');
select tests.fails('kişi başı sıfır olmaz', $$insert into env_urun (ad, tur, kisi_basi) values ('x', 'yogunluk', 0)$$, '23514');
select tests.check('yönetim günceller', tests.affected($$update env_urun set minimum = 5 where ad = 'Kalem'$$), 1);
select tests.denied('ürün silinmez', $$delete from env_urun$$);
select tests.reset();

-- Görevler
insert into tasks (title, due_date, link) values
  ('bugün', tests.d(), 'sayim:resepsiyon'),
  ('pazar', tests.h() - 1, 'sayim:resepsiyon'),
  ('yarın', tests.d() + 1, 'sayim:resepsiyon'),
  ('eski', tests.h() - 2, 'sayim:resepsiyon'),
  ('alt açık', tests.d(), 'sayim:resepsiyon'),
  ('alt tamam', tests.d(), 'sayim:resepsiyon'),
  ('başka ekip', tests.d(), 'sayim:rezidans'),
  ('bağlantısız', tests.d(), null);
insert into tasks (title, due_date, link, korumali) values ('korumalı', tests.d(), 'sayim:resepsiyon', true);
insert into tasks (title, due_date, link, status) values ('iptal', tests.d(), 'sayim:resepsiyon', 'cancelled');
insert into task_items (task_id, done) select id, false from tasks where title = 'alt açık';
insert into task_items (task_id, done) select id, true from tasks where title = 'alt tamam';
select tests.fails('bilinmeyen görev bağlantısı', $$insert into tasks (title, due_date, link) values ('x', current_date, 'sayim:spa')$$, '23514');
select tests.fails('bilinmeyen şablon bağlantısı', $$insert into templates (link) values ('x')$$, '23514');
select tests.check('LINKLER anahtarlarının hepsi geçerli', tests.affected($$insert into templates (link) values ('sayim:resepsiyon'),('sayim:bellboy_buggy'),('sayim:rezidans'),('talep'),('teslim')$$), 5);

-- env_ekip
create function tests.ekip(u uuid) returns text language plpgsql as $$
declare r text;
begin perform tests.as_user(u); r := coalesce(env_ekip(), 'yok'); perform tests.reset(); return r; end $$;
select tests.check('yönetim', tests.ekip(tests.uid('admin')) || tests.ekip(tests.uid('manager')) || tests.ekip(tests.uid('supervisor')), 'yonetimyonetimyonetim');
select tests.check('resepsiyon', tests.ekip(tests.uid('staff')), 'resepsiyon');
select tests.check('bellboy', tests.ekip(tests.kisi(6)), 'bellboy_buggy');
select tests.check('rezidans', tests.ekip(tests.kisi(7)), 'rezidans');
select tests.check('gr, kort, pasif', tests.ekip(tests.kisi(8)) || tests.ekip(tests.kisi(9)) || tests.ekip(tests.uid('inactive')), 'yokyokyok');

-- Sayım
create function tests.say(p_ekip text, p_satirlar text, p_hafta date default tests.h()) returns text language sql stable as $$
  select format('select env_sayim_kaydet(%L, %L, %L)', p_hafta, p_ekip, p_satirlar) $$;
create function tests.tam() returns text language sql immutable as $$
  select '[{"urun_id":"e0000000-0000-0000-0000-000000000001","adet":500},{"urun_id":"e0000000-0000-0000-0000-000000000002","adet":0}]' $$;

select tests.as_user(tests.uid('staff'));
select tests.check('personel aktif / pasif tüm ürünleri okur', (select count(*) from env_urun), 5);
select tests.denied('personel ürün ekleyemez', $$insert into env_urun (ad, tur) values ('x', 'yogunluk')$$);
select tests.check('personel ürün değiştiremez', tests.affected($$update env_urun set minimum = 9$$), 0);
select tests.denied('sayım tablosuna doğrudan yazılamaz', format($$insert into env_sayim (hafta, ekip) values (%L, 'resepsiyon')$$, tests.h()));
select tests.denied('sayım satırına doğrudan yazılamaz', format($$insert into env_sayim_satir values (%L, 'resepsiyon', 'e0000000-0000-0000-0000-000000000001', 1)$$, tests.h()));
select tests.denied('görev tamamlama istemciye kapalı', $$select env_gorev_tamamla('talep', current_date)$$);
select tests.denied('rezidans sayımını kaydedemez', tests.say('rezidans', '[{"urun_id":"e0000000-0000-0000-0000-000000000004","adet":1}]'));
select tests.fails('ekipsiz sayım olmaz', format($$select env_sayim_kaydet(%L, null, '[]')$$, tests.h()), 'P0001');
select tests.fails('hafta pazartesi olmalı', tests.say('resepsiyon', tests.tam(), tests.h() + 1), 'P0001');
select tests.fails('boş sayım', tests.say('resepsiyon', '[]'), 'P0001');
select tests.fails('eksik ürün', tests.say('resepsiyon', '[{"urun_id":"e0000000-0000-0000-0000-000000000001","adet":500}]'), 'P0001');
select tests.fails('boş bırakılan adet', tests.say('resepsiyon', replace(tests.tam(), '"adet":0', '"adet":null')), 'P0001');
select tests.fails('boş yazı adet', tests.say('resepsiyon', replace(tests.tam(), '"adet":0', '"adet":""')), 'P0001');
select tests.fails('eksi adet', tests.say('resepsiyon', replace(tests.tam(), '"adet":0', '"adet":-1')), 'P0001');
select tests.fails('kesirli adet', tests.say('resepsiyon', replace(tests.tam(), '"adet":0', '"adet":1.5')), 'P0001');
select tests.fails('başka ekibin ürünü', tests.say('resepsiyon', replace(tests.tam(), ']', ',{"urun_id":"e0000000-0000-0000-0000-000000000004","adet":1}]')), 'P0001');
select tests.fails('aynı ürün iki kez', tests.say('resepsiyon', replace(tests.tam(), ']', ',{"urun_id":"e0000000-0000-0000-0000-000000000001","adet":1}]')), 'P0001');
select tests.check('hatalı denemeler kayıt bırakmaz', (select count(*) from env_sayim), 0);
select env_sayim_kaydet(tests.h(), 'resepsiyon', tests.tam()::jsonb);
select tests.check('sıfır adet geçerli', (select string_agg(adet::text, ',' order by urun_id) from env_sayim_satir), '500,0');
select tests.check('sayan kaydedilir', (select created_by = tests.uid('staff') from env_sayim), true);
select env_sayim_kaydet(tests.h(), 'resepsiyon', replace(tests.tam(), '500', '400')::jsonb);
select tests.check('yeniden kayıt öncekinin yerine geçer', (select string_agg(adet::text, ',' order by urun_id) from env_sayim_satir), '400,0');
select tests.reset();

select tests.check('tamamlanan görevler', (select string_agg(title, ',' order by title collate "C") from tasks where status = 'done'), 'alt tamam,bugün,pazar');
select tests.check('diğerleri açık kalır', (select count(*) from tasks where status = 'open'), 6);

select tests.as_user(tests.kisi(7));
select tests.check('rezidans resepsiyon sayımını okuyamaz', (select count(*) from env_sayim) + (select count(*) from env_sayim_satir), 0);
select tests.denied('rezidans resepsiyon sayımını kaydedemez', tests.say('resepsiyon', tests.tam()));
select env_sayim_kaydet(tests.h(), 'rezidans', '[{"urun_id":"e0000000-0000-0000-0000-000000000004","adet":3}]');
select tests.check('kendi sayımını okur', (select count(*) from env_sayim_satir), 1);
select tests.reset();

select tests.as_user(tests.uid('supervisor'));
select tests.check('yönetim hepsini okur', (select count(*) from env_sayim), 2);
select env_sayim_kaydet(tests.h(), 'bellboy_buggy', '[{"urun_id":"e0000000-0000-0000-0000-000000000001","adet":1},{"urun_id":"e0000000-0000-0000-0000-000000000003","adet":2}]');
select tests.check('yönetim her ekip için kaydeder', (select count(*) from env_sayim), 3);
select tests.reset();

select tests.as_user(tests.kisi(8));
select tests.check('gr ürün ve sayım okuyamaz', (select count(*) from env_urun) + (select count(*) from env_sayim), 0);
select tests.denied('gr sayım kaydedemez', tests.say('resepsiyon', tests.tam()));
select tests.reset();
select tests.as_anon();
select tests.denied('oturumsuz okuyamaz', $$select * from env_urun$$);
select tests.denied('oturumsuz kaydedemez', $$select env_sayim_kaydet(current_date, 'resepsiyon', '[]')$$);
select tests.reset();
