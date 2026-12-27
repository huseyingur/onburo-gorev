-- v77: elle silme kapalı, üç kontrol türünde ortak iptal
\i test/sql/kontrol_kur.sql
\! bash test/sql/kontrol_hazirla.sh /tmp/kontrol_yeni.sql 77
\i /tmp/kontrol_yeni.sql

select tests.as_user(tests.uid('staff'));
insert into checkin_reports (id) values ('10000000-0000-0000-0000-000000000001');
insert into checkin_reports (id) values ('10000000-0000-0000-0000-000000000002');
insert into kb_sessions (id) values ('20000000-0000-0000-0000-000000000001');
insert into eb_sessions (id) values ('30000000-0000-0000-0000-000000000001');
select onaya_gonder('voucher', '10000000-0000-0000-0000-000000000002');
select tests.denied('personel taslak raporu silemez', $$delete from checkin_reports where id = '10000000-0000-0000-0000-000000000001'$$);
select tests.denied('personel onay bekleyen raporu silemez', $$delete from checkin_reports where id = '10000000-0000-0000-0000-000000000002'$$);
select tests.fails('personel iptal edemez', $$select kontrol_iptal('voucher', '10000000-0000-0000-0000-000000000001', 'x')$$, 'P0001');

select tests.as_user(tests.uid('supervisor'));
select tests.denied('süpervizör de elle silemez', $$delete from kb_sessions$$);
select tests.denied('eksik oturumu silinemez', $$delete from eb_sessions$$);
select tests.fails('sebepsiz iptal yok', $$select kontrol_iptal('voucher', '10000000-0000-0000-0000-000000000001', '  ')$$, 'P0001');
select tests.fails('onay bekleyen iptal edilemez', $$select kontrol_iptal('voucher', '10000000-0000-0000-0000-000000000002', 'yanlış')$$, 'P0001');
select kontrol_iptal('voucher', '10000000-0000-0000-0000-000000000001', 'yanlış dosya');
select kontrol_iptal('kayit', '20000000-0000-0000-0000-000000000001', 'yanlış dosya');
select kontrol_iptal('eksik', '30000000-0000-0000-0000-000000000001', 'yanlış dosya');
select tests.check('voucher iptal oldu', (select status from checkin_reports where id = '10000000-0000-0000-0000-000000000001'), 'iptal');
select tests.check('kayıt iptal oldu', (select status from kb_sessions), 'iptal');
select tests.check('eksik iptal oldu', (select status from eb_sessions), 'iptal');
