-- v86: envanter ürünleri, haftalık sayım, talep, teslim, belge ve görev bağlantısı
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

-- Geçmiş hafta: yönetim dışı yalnız içinde bulunulan sayım haftasını ya da bir öncekini kaydeder
create function tests.terlik() returns text language sql immutable as $$
  select '[{"urun_id":"e0000000-0000-0000-0000-000000000004","adet":3}]' $$;
select tests.as_user(tests.kisi(7));
select env_sayim_kaydet(tests.h() - 7, 'rezidans', tests.terlik()::jsonb);
select tests.check('personel önceki haftayı kaydeder', (select count(*) from env_sayim where hafta = tests.h() - 7), 1);
select tests.fails('personel iki hafta öncesini kaydedemez', tests.say('rezidans', tests.terlik(), tests.h() - 14), 'P0001');
select tests.fails('personel gelecek haftayı kaydedemez', tests.say('rezidans', tests.terlik(), tests.h() + 7), 'P0001');
select tests.reset();
select tests.as_user(tests.uid('supervisor'));
select env_sayim_kaydet(tests.h() - 14, 'rezidans', tests.terlik()::jsonb);
select tests.check('yönetim eski haftayı kaydeder', (select count(*) from env_sayim where hafta = tests.h() - 14), 1);
select tests.reset();

-- Talep
insert into tasks (title, due_date, link) values ('talep görevi', tests.d(), 'talep'), ('teslim görevi', tests.d(), 'teslim');
create function tests.ac(p_satirlar text, p_tur text default 'haftalik', p_hafta date default tests.h()) returns text language sql stable as $$
  select format('select env_talep_ac(%L, %L, 1200, 300, %L)', p_hafta, p_tur, p_satirlar) $$;
-- Bileklik 1500, Kalem 0 (atlanır), Çakmak 200 (paket 50)
create function tests.istek() returns text language sql immutable as $$
  select '[{"urun_id":"e0000000-0000-0000-0000-000000000001","talep":1500},{"urun_id":"e0000000-0000-0000-0000-000000000002","talep":0},{"urun_id":"e0000000-0000-0000-0000-000000000003","talep":200}]' $$;
create function tests.durum(p_title text) returns text language sql stable as $$ select status from tasks where title = p_title $$;

select tests.as_user(tests.uid('staff'));
select tests.denied('resepsiyonist talep açamaz', tests.ac(tests.istek()));
select tests.reset();
select tests.as_user(tests.kisi(6));
select tests.denied('bellboy talep açamaz', tests.ac(tests.istek()));
select tests.reset();

select tests.as_user(tests.uid('supervisor'));
select tests.fails('bilinmeyen tür', tests.ac(tests.istek(), 'aylik'), 'P0001');
select tests.fails('talep haftası pazartesi olmalı', tests.ac(tests.istek(), 'haftalik', tests.h() + 1), 'P0001');
select tests.fails('boş talep', tests.ac('[]'), 'P0001');
select tests.fails('hepsi sıfır', tests.ac('[{"urun_id":"e0000000-0000-0000-0000-000000000002","talep":0}]'), 'P0001');
select tests.fails('paket katı olmayan talep', tests.ac(replace(tests.istek(), ':200', ':75')), 'P0001');
select tests.fails('eksi talep', tests.ac(replace(tests.istek(), ':200', ':-50')), 'P0001');
select tests.fails('pasif ürün talebi', tests.ac('[{"urun_id":"e0000000-0000-0000-0000-000000000005","talep":1}]'), 'P0001');
select tests.fails('aynı ürün iki satır', tests.ac(replace(tests.istek(), ']', ',{"urun_id":"e0000000-0000-0000-0000-000000000001","talep":1}]')), 'P0001');
select tests.denied('talep tablosuna doğrudan yazılamaz', format($$insert into env_talep (hafta, tur) values (%L, 'ek')$$, tests.h()));
select tests.check('hatalı talepler kayıt bırakmaz', (select count(*) from env_talep), 0);

-- İptal edilen talep silinir, hafta yeniden açılabilir
select set_config('t.iptal', env_talep_ac(tests.h(), 'haftalik', 1200, 300, tests.istek()::jsonb)::text, false);
select env_talep_iptal(current_setting('t.iptal')::uuid);
select tests.check('iptal satırlarıyla siler', (select count(*) from env_talep) + (select count(*) from env_talep_satir), 0);
select tests.fails('olmayan talep iptal edilemez', format('select env_talep_iptal(%L)', current_setting('t.iptal')), 'P0001');

select set_config('t.talep', env_talep_ac(tests.h(), 'haftalik', 1200, 300, tests.istek()::jsonb)::text, false);
select tests.check('sıfır satır atlanır', (select string_agg(talep::text, ',' order by urun_id) from env_talep_satir), '1500,200');
select tests.check('talep bilgisi', (select tur || ' ' || giris || ' ' || pay || ' ' || (created_by = tests.uid('supervisor')) || ' ' || (teslim_at is null) from env_talep), 'haftalik 1200 300 true true');
select tests.fails('ikinci haftalık talep', tests.ac(tests.istek()), 'P0001');
select set_config('t.ek', env_talep_ac(tests.h(), 'ek', null, null, '[{"urun_id":"e0000000-0000-0000-0000-000000000002","talep":7}]')::text, false);
select tests.check('ek talep geçer', (select count(*) from env_talep), 2);
select tests.reset();
select tests.check('haftalık talep talep görevini tamamlar', tests.durum('talep görevi'), 'done');
select tests.check('talep teslim görevine dokunmaz', tests.durum('teslim görevi'), 'open');

-- Talep açılınca personel sayımı kilitlenir
select tests.as_user(tests.kisi(7));
select tests.fails('talep sonrası personel sayımı değiştiremez', tests.say('rezidans', tests.terlik()), 'P0001');
select env_sayim_kaydet(tests.h() - 7, 'rezidans', tests.terlik()::jsonb);
select tests.check('rezidans talep göremez', (select count(*) from env_talep) + (select count(*) from env_talep_satir), 0);
select tests.reset();
select tests.as_user(tests.uid('supervisor'));
select env_sayim_kaydet(tests.h(), 'rezidans', tests.terlik()::jsonb);
select tests.reset();
select tests.as_user(tests.uid('staff'));
select tests.check('resepsiyonist talep göremez', (select count(*) from env_talep) + (select count(*) from env_talep_satir), 0);
select tests.denied('resepsiyonist iptal edemez', format('select env_talep_iptal(%L)', current_setting('t.talep')));
select tests.denied('resepsiyonist teslim alamaz', format($$select env_teslim_al(%L, '[]', 'x')$$, current_setting('t.talep')));
select tests.denied('resepsiyonist belge yükleyemez', $$insert into storage.objects (bucket_id, name) values ('envanter-belge', 'x/a.jpg')$$);
select tests.reset();

-- Teslim ve belge
select tests.check('depo özel, 5 MB, jpeg ve pdf', (select public::text || ' ' || file_size_limit || ' ' || allowed_mime_types::text from storage.buckets where id = 'envanter-belge'), 'false 5242880 {image/jpeg,application/pdf}');
create function tests.al(p_belge text, p_satirlar text default '[{"urun_id":"e0000000-0000-0000-0000-000000000001","gelen":1499},{"urun_id":"e0000000-0000-0000-0000-000000000003","gelen":0}]') returns text language sql stable as $$
  select format('select env_teslim_al(%L, %L, %L)', current_setting('t.talep'), p_satirlar, p_belge) $$;
create function tests.belge() returns text language sql stable as $$ select current_setting('t.talep') || '/belge.pdf' $$;

select tests.as_user(tests.kisi(6));
select tests.check('bellboy talebi görür', (select count(*) from env_talep) + (select count(*) from env_talep_satir), 5);
select tests.denied('bellboy iptal edemez', format('select env_talep_iptal(%L)', current_setting('t.talep')));
select tests.fails('belgesiz teslim', tests.al(null), 'P0001');
select tests.fails('depoda olmayan belge', tests.al(tests.belge()), 'P0001');
insert into storage.objects (bucket_id, name) values ('envanter-belge', tests.belge()), ('envanter-belge', current_setting('t.ek') || '/ek.jpg');
select tests.fails('başka talebin belgesi', tests.al(current_setting('t.ek') || '/ek.jpg'), 'P0001');
select tests.fails('eksik teslim satırı', tests.al(tests.belge(), '[{"urun_id":"e0000000-0000-0000-0000-000000000001","gelen":1}]'), 'P0001');
select tests.fails('boş bırakılan gelen', tests.al(tests.belge(), '[{"urun_id":"e0000000-0000-0000-0000-000000000001","gelen":1},{"urun_id":"e0000000-0000-0000-0000-000000000003","gelen":""}]'), 'P0001');
select tests.fails('talepte olmayan ürün', tests.al(tests.belge(), '[{"urun_id":"e0000000-0000-0000-0000-000000000001","gelen":1},{"urun_id":"e0000000-0000-0000-0000-000000000003","gelen":1},{"urun_id":"e0000000-0000-0000-0000-000000000002","gelen":1}]'), 'P0001');
select tests.fails('olmayan talep teslim alınamaz', format($$select env_teslim_al(%L, '[]', 'x')$$, current_setting('t.iptal')), 'P0001');
select env_teslim_al(current_setting('t.talep')::uuid, '[{"urun_id":"e0000000-0000-0000-0000-000000000001","gelen":1499},{"urun_id":"e0000000-0000-0000-0000-000000000003","gelen":0}]', tests.belge());
select tests.check('gelen kaydedilir (paket katı şartı yok)', (select string_agg(gelen::text, ',' order by urun_id) from env_talep_satir where talep_id = current_setting('t.talep')::uuid), '1499,0');
select tests.check('teslim eden ve belge', (select (teslim_at is not null) and teslim_by = tests.kisi(6) and belge_path = tests.belge() from env_talep where id = current_setting('t.talep')::uuid), true);
select tests.fails('ikinci teslim', tests.al(tests.belge()), 'P0001');
select tests.reset();
select tests.check('haftalık teslim teslim görevini tamamlar', tests.durum('teslim görevi'), 'done');

-- Ek talep hiçbir görevi tamamlamaz
insert into tasks (title, due_date, link) values ('talep görevi 2', tests.d(), 'talep'), ('teslim görevi 2', tests.d(), 'teslim');
select tests.as_user(tests.uid('supervisor'));
select env_talep_ac(tests.h(), 'ek', null, null, '[{"urun_id":"e0000000-0000-0000-0000-000000000002","talep":1}]');
select env_teslim_al(current_setting('t.ek')::uuid, '[{"urun_id":"e0000000-0000-0000-0000-000000000002","gelen":9}]', current_setting('t.ek') || '/ek.jpg');
select tests.fails('teslim alınan iptal edilemez', format('select env_talep_iptal(%L)', current_setting('t.talep')), 'P0001');
select tests.check('yönetim belgeleri okur', (select count(*) from storage.objects where bucket_id = 'envanter-belge'), 2);
select tests.reset();
select tests.check('ek talep ve teslimi görev tamamlamaz', tests.durum('talep görevi 2') || tests.durum('teslim görevi 2'), 'openopen');

select tests.as_user(tests.uid('staff'));
select tests.check('resepsiyonist belge okuyamaz', (select count(*) from storage.objects where bucket_id = 'envanter-belge'), 0);
select tests.reset();
select tests.as_user(tests.kisi(8));
select tests.check('gr talep ve belge okuyamaz', (select count(*) from env_talep) + (select count(*) from storage.objects where bucket_id = 'envanter-belge'), 0);
select tests.reset();
select tests.as_anon();
select tests.denied('oturumsuz talep açamaz', $$select env_talep_ac(current_date, 'ek', 0, 0, '[]')$$);
select tests.denied('oturumsuz iptal edemez', $$select env_talep_iptal(gen_random_uuid())$$);
select tests.denied('oturumsuz teslim alamaz', $$select env_teslim_al(gen_random_uuid(), '[]', 'x')$$);
select tests.reset();

-- Tamamlama sırasında başka bir işlemin iptal ettiği görev "tamam" yapılmaz
-- (tetikleyici, döngü görev listesini okuduktan sonraki iptali taklit eder)
create function public.test_yaris() returns trigger language plpgsql as $$
begin
  if new.status = 'done' and new.title like 'yarış%' then
    update tasks set status = 'cancelled' where title like 'yarış%' and id <> new.id and status = 'open';
  end if;
  return new;
end $$;
create trigger tasks_yaris before update on tasks for each row execute function test_yaris();
insert into tasks (title, due_date, link) values ('yarış 1', tests.d(), 'sayim:rezidans'), ('yarış 2', tests.d(), 'sayim:rezidans');
select tests.as_user(tests.uid('supervisor'));
select env_sayim_kaydet(tests.h(), 'rezidans', tests.terlik()::jsonb);
select tests.reset();
select tests.check('iptal edilen görev tamamlanmaz', (select string_agg(status, ',' order by status) from tasks where title like 'yarış%'), 'cancelled,done');
drop trigger tasks_yaris on tasks;

-- Gerçek guard_task_update (v86 tanımı): resepsiyonist görevin bağlantısını değiştiremez
alter table tasks add column description text, add column category_id uuid, add column shift text, add column assignee uuid,
  add column due_at timestamptz, add column template_id uuid, add column kind text, add column group_id uuid,
  add column rule_id uuid, add column allowed_groups text[];
create table cash_handovers (task_id uuid);
create function can_do(uuid, text[]) returns boolean language sql stable as $$ select true $$;
drop trigger tasks_guard on tasks;
create trigger tasks_guard before update on tasks for each row execute function guard_task_update();
insert into tasks (title, due_date, link) values ('koruma', tests.d(), 'talep');
select tests.as_user(tests.uid('staff'));
select tests.fails('resepsiyonist bağlantıyı değiştiremez', $$update tasks set link = 'teslim' where title = 'koruma'$$, 'P0001');
select tests.fails('resepsiyonist bağlantıyı silemez', $$update tasks set link = null where title = 'koruma'$$, 'P0001');
select tests.check('resepsiyonist görevi yine tamamlar', tests.affected($$update tasks set status = 'done' where title = 'koruma'$$), 1);
select tests.reset();
select tests.as_user(tests.uid('supervisor'));
select tests.check('yönetim bağlantıyı değiştirir', tests.affected($$update tasks set link = 'teslim' where title = 'koruma'$$), 1);
select tests.reset();
