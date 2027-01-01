-- v88: sayım kaydında "başkası araya kaydetti" denetimi
\i test/sql/envanter_kur.sql
\! bash test/sql/kontrol_hazirla.sh /tmp/v88.sql 86 88
\i /tmp/v88.sql

select set_config('t.h', date_trunc('week', (now() at time zone 'Europe/Nicosia')::date + 1)::date::text, false);
insert into env_urun (id, ad, tur, ekipler) values ('e0000000-0000-0000-0000-000000000001', 'Bileklik', 'yogunluk', '{resepsiyon}');
create function tests.kaydet(adet int, kontrol boolean, onceki timestamptz) returns text language sql as $$
  select format('select env_sayim_kaydet(%L, %L, %L, %L, %L)', current_setting('t.h'), 'resepsiyon',
    format('[{"urun_id":"e0000000-0000-0000-0000-000000000001","adet":%s}]', adet), kontrol, onceki) $$;
create function tests.adet() returns text language sql security definer as $$ select adet::text from env_sayim_satir $$;

select tests.as_user(tests.uid('staff'));
select tests.check('kayıt yokken kontrollü kayıt geçer', tests.affected(tests.kaydet(10, true, null)), 1);
select tests.reset();
update env_sayim set created_at = '2000-01-01 10:00:00.123456+00';
select tests.as_user(tests.uid('staff'));
select tests.fails('kayıt yok sanılırken kayıt varsa durur', tests.kaydet(20, true, null), 'EN409');
select tests.fails('eski sayıma dayanan kayıt durur', tests.kaydet(20, true, '1999-01-01+00'), 'EN409');
select tests.check('durunca sayım değişmez', tests.adet(), '10');
select tests.check('güncel sayıma dayanan kayıt geçer', tests.affected(tests.kaydet(30, true, '2000-01-01 10:00:00.123456+00')), 1);
select tests.check('yeni değer yazıldı', tests.adet(), '30');
select tests.check('onay sonrası üzerine yazılır', tests.affected(tests.kaydet(40, false, null)), 1);
select tests.check('eski istemci (3 parametre) çalışır',
  tests.affected(format($$select env_sayim_kaydet(%L, 'resepsiyon', '[{"urun_id":"e0000000-0000-0000-0000-000000000001","adet":50}]')$$, current_setting('t.h'))), 1);
select tests.check('işlev yeni kayıt zamanını döner', (select env_sayim_kaydet(current_setting('t.h')::date, 'resepsiyon',
  '[{"urun_id":"e0000000-0000-0000-0000-000000000001","adet":60}]') = (select created_at from env_sayim)), true);
select tests.reset();
