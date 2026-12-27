-- v78: voucher kontrolü oturum olarak kaydedilir; açık satır için sebep zorunlu
\i test/sql/kontrol_kur.sql
\! bash test/sql/kontrol_hazirla.sh /tmp/kontrol_yeni.sql 77 78
\i /tmp/kontrol_yeni.sql

select tests.as_user(tests.uid('staff'));
select set_config('t.v', voucher_kaydet(null, '2026-12-27', '{}', '[{"sira":0,"durum":"ok","oda_no":"101"},{"sira":1,"durum":"err","oda_no":"102"},{"sira":2,"durum":"warn","oda_no":"103","takip_durumu":"duzeltildi"}]')::text, false);
select tests.check('yeni voucher kontrolü açıktır', (select status from checkin_reports), 'acik');
select tests.check('satırlar yazılır', (select count(*) from checkin_report_rows), 3);
select tests.denied('satır tabloya doğrudan eklenemez', $$insert into checkin_report_rows (report_id, durum) values (current_setting('t.v')::uuid, 'ok')$$);
select tests.fails('sebepsiz açık satır gönderilemez', $$select onaya_gonder('voucher', current_setting('t.v')::uuid)$$, 'P0001');
select voucher_kaydet(current_setting('t.v')::uuid, '2026-12-27', '{}', '[{"sira":0,"durum":"err","oda_no":"102","note":"acenteye yazıldı"}]');
select tests.check('yeniden yükleme satırları değiştirir', (select count(*) from checkin_report_rows), 1);
select onaya_gonder('voucher', current_setting('t.v')::uuid);
select tests.check('notu olan açık satır geçer', (select status from checkin_reports), 'bekliyor');
select tests.fails('onay beklerken yeniden yüklenemez', $$select voucher_kaydet(current_setting('t.v')::uuid, '2026-12-27', '{}', '[]')$$, 'P0001');
select tests.check('onay beklerken takip değişmez', tests.affected($$update checkin_report_rows set note = 'y'$$), 0);
select set_config('t.o', voucher_kaydet(null, '2026-12-27', '{}', '[{"sira":0,"durum":"ok"}]')::text, false);
select onaya_gonder('voucher', current_setting('t.o')::uuid);
select tests.check('açık satırı olmayan sebep sormadan gider', (select status from checkin_reports where id = current_setting('t.o')::uuid), 'bekliyor');

insert into eb_sessions (id, items) values ('30000000-0000-0000-0000-000000000001', '[{"key":"a"},{"key":"b"}]');
insert into eb_entries (session_id, satir_key, neden) values ('30000000-0000-0000-0000-000000000001', 'a', 'odada yok');
select tests.fails('nedeni boş kişi varken eksik bilgi gönderilemez', $$select onaya_gonder('eksik', '30000000-0000-0000-0000-000000000001')$$, 'P0001');
insert into eb_entries (session_id, satir_key, neden) values ('30000000-0000-0000-0000-000000000001', 'b', 'yarın gelecek');
select onaya_gonder('eksik', '30000000-0000-0000-0000-000000000001');
select tests.check('tüm nedenler yazılınca gider', (select status from eb_sessions), 'bekliyor');

insert into kb_sessions (id, pms) values ('20000000-0000-0000-0000-000000000001', '[{"room_no":"101"}]');
select onaya_gonder('kayit', '20000000-0000-0000-0000-000000000001');
select tests.check('onaysız oda kayıt belgesini engellemez', (select status from kb_sessions), 'bekliyor');
