-- v92: sayım haftası bu hafta ya da sonraki hafta
\i test/sql/envanter_kur.sql
\! bash test/sql/kontrol_hazirla.sh /tmp/v92a.sql 86 88 92
\i /tmp/v92a.sql

select set_config('t.h', date_trunc('week', now() at time zone 'Europe/Nicosia')::date::text, false);
insert into env_urun (id, ad, tur, ekipler) values ('e0000000-0000-0000-0000-000000000001', 'Bileklik', 'yogunluk', '{resepsiyon}');
insert into tasks (title, due_date, link) values ('bugünkü sayım', (now() at time zone 'Europe/Nicosia')::date, 'sayim:resepsiyon');
create function tests.kaydet(fark int) returns text language sql as $$
  select format('select env_sayim_kaydet(%L, %L, %L)', current_setting('t.h')::date + fark, 'resepsiyon',
    '[{"urun_id":"e0000000-0000-0000-0000-000000000001","adet":5}]') $$;

select tests.as_user(tests.uid('staff'));
select tests.fails('personel önceki haftayı kaydedemez', tests.kaydet(-7), 'P0001');
select tests.fails('personel iki hafta sonrasını kaydedemez', tests.kaydet(14), 'P0001');
select tests.check('sonraki hafta kaydedilir', tests.affected(tests.kaydet(7)), 1);
select tests.reset();
select tests.check('sonraki haftanın sayımı bugünkü görevi tamamlar', (select status from tasks where title = 'bugünkü sayım'), 'done');
select tests.as_user(tests.uid('staff'));
select tests.check('bu hafta da kaydedilir', tests.affected(tests.kaydet(0)), 1);
select tests.reset();
