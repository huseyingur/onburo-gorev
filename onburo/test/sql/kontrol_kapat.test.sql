-- v83: kontroller tamamlanmadan vardiya devredilemez
\i test/sql/kontrol_kur.sql
\! bash test/sql/kontrol_hazirla.sh /tmp/kontrol_kapat_once.sql 81 82
\i /tmp/kontrol_kapat_once.sql
-- v55'in devir parçalarının yerine geçen kısa karşılıklar (v83 yalnızca devir_ver ve devir_onizleme'yi yeniden yazar)
create table shift_closings (id uuid primary key default gen_random_uuid(), duty_date date, shift text, status text default 'bekliyor', giver uuid, cash_path text, snapshot jsonb);
create function public.devir_durum(p_date date, p_shift text) returns jsonb language sql stable as $$ select '{"checklist":[],"tasks":[],"notes":[]}'::jsonb $$;
create function public.devir_acik_checklist(d jsonb) returns int language sql immutable as $$ select 0 $$;
create function public.devir_kimlik(p_user uuid) returns void language plpgsql as $$ begin perform set_config('request.jwt.claim.sub', p_user::text, true); end $$;
-- Geçişten önceki kayıt: gün ve vardiya oluşturulma anından doldurulur
insert into kb_sessions (id, created_by, created_at, status) values ('20000000-0000-0000-0000-0000000000aa', tests.uid('staff'), '2026-12-10 05:00+02', 'iptal');
\! bash test/sql/kontrol_hazirla.sh /tmp/kontrol_kapat.sql 83
\i /tmp/kontrol_kapat.sql

create function tests.an(p text) returns text language sql as $$ select gun::text || ' ' || vardiya from vardiya_an((p::timestamp) at time zone 'Europe/Nicosia') $$;
select tests.check('07:59 önceki günün C vardiyası', tests.an('2026-12-20 07:59'), '2026-12-19 C');
select tests.check('08:00 A', tests.an('2026-12-20 08:00'), '2026-12-20 A');
select tests.check('16:00 B', tests.an('2026-12-20 16:00'), '2026-12-20 B');
select tests.check('gece yarısı önceki günün C vardiyası', tests.an('2026-12-20 00:00'), '2026-12-19 C');
select tests.check('eski kayıt doldurulur', (select vardiya_gunu::text || ' ' || vardiya from kb_sessions where id = '20000000-0000-0000-0000-0000000000aa'), '2026-12-09 C');

-- eksikler: 'tur:neden' listesi
create function tests.eksik(d date, s text) returns text language sql as $$
  select coalesce(string_agg((x->>'tur') || ':' || (x->>'neden'), ',' order by x->>'tur'), '') from jsonb_array_elements(kontrol_eksikleri(d, s)) x $$;

select tests.check('geçişten önce başlayan vardiyada eksik yok', tests.eksik('2026-12-20', 'A'), '');
update checkin_settings set value = '"2000-01-01T00:00:00Z"' where key = 'zorunlu_baslangic';
select tests.check('A: üç kontrol de eksik', tests.eksik('2026-12-20', 'A'), 'eksik:yapilmadi,kayit:yapilmadi,voucher:yapilmadi');
select tests.check('B de zorunlu', tests.eksik('2026-12-20', 'B'), 'eksik:yapilmadi,kayit:yapilmadi,voucher:yapilmadi');
select tests.check('C zorunlu değil', tests.eksik('2026-12-20', 'C'), '');

insert into kb_sessions (created_by, status, vardiya_gunu, vardiya) values (tests.uid('staff'), 'bekliyor', '2026-12-20', 'A');
insert into checkin_reports (created_by, status, vardiya_gunu, vardiya) values (tests.uid('staff'), 'onaylandi', '2026-12-20', 'A');
insert into eb_sessions (created_by, status, items, vardiya_gunu, vardiya) values (tests.uid('staff'), 'iptal', '[]', '2026-12-20', 'A');
select tests.check('gönderilen ve onaylanan tamam, iptal sayılmaz', tests.eksik('2026-12-20', 'A'), 'eksik:yapilmadi');
insert into kb_sessions (created_by, status, vardiya_gunu, vardiya) values (tests.uid('staff'), 'geri', '2026-12-20', 'A');
insert into checkin_reports (created_by, status, vardiya_gunu, vardiya) values (tests.uid('staff'), 'acik', '2026-12-20', 'C');
select tests.check('geri gönderilen kayıt, gönderilmiş başkası olsa da engeller', tests.eksik('2026-12-20', 'A'), 'eksik:yapilmadi,kayit:acik');
select tests.check('C: başlatılıp bitirilmemiş kontrol engeller', tests.eksik('2026-12-20', 'C'), 'voucher:acik');
select tests.check('önceki vardiyanın geri kaydı sonrakini engellemez', tests.eksik('2026-12-21', 'C'), '');

-- Geçişten önce açılmış, bitirilmemiş kayıt devri engellemez
update checkin_settings set value = '"2026-12-22T00:00:00Z"' where key = 'zorunlu_baslangic';
insert into kb_sessions (created_by, created_at, status, vardiya_gunu, vardiya) values (tests.uid('staff'), '2026-12-21 09:00+02', 'acik', '2026-12-23', 'C');
select tests.check('geçişten önce açılmış kayıt engellemez', tests.eksik('2026-12-23', 'C'), '');
update checkin_settings set value = '"2000-01-01T00:00:00Z"' where key = 'zorunlu_baslangic';

select tests.as_user(tests.uid('staff'));
select tests.fails('personel kontrol atlayamaz', $$select kontrol_atla('2026-12-20', 'A', 'eksik', 'liste gelmedi')$$, 'P0001');
select tests.denied('atlama tabloya doğrudan yazılamaz', $$insert into kontrol_atlama (duty_date, shift, tur, sebep) values ('2026-12-20', 'A', 'eksik', 'x')$$);
insert into eb_sessions (items) values ('[]');
select tests.check('yeni kayıt içinde bulunulan vardiyayı alır', (select vardiya_gunu::text || vardiya from eb_sessions where status = 'acik'), (select gun::text || vardiya from vardiya_an(now())));
select voucher_kaydet(null, '2026-12-20', '{}', '[]', '2026-12-18', 'B');
select tests.check('voucher seçilen gün ve vardiyaya yazılır', (select count(*) from checkin_reports where vardiya_gunu = '2026-12-18' and vardiya = 'B'), 1);
select tests.reset();

select tests.as_user(tests.uid('supervisor'));
select tests.fails('sebepsiz atlanamaz', $$select kontrol_atla('2026-12-20', 'A', 'eksik', '  ')$$, 'P0001');
select kontrol_atla('2026-12-20', 'A', 'eksik', 'liste gelmedi');
select tests.reset();
select tests.check('atlanan kontrol eksikten düşer', tests.eksik('2026-12-20', 'A'), 'kayit:acik');

-- devir_ver: kontrol şartı kasa formundan önce denetlenir
create function tests.hata(sql text) returns text language plpgsql as $$
begin execute sql; return ''; exception when others then return sqlerrm; end $$;
select tests.check('eksik varken devredilemez', tests.hata($$select devir_ver(tests.uid('staff'), (now() at time zone 'Europe/Nicosia')::date - 1, 'A', null, '{}')$$), 'Kontroller tamamlanmadan vardiya devredilemez.');
insert into storage.buckets (id, name) values ('kasa-raporlari', 'kasa-raporlari') on conflict do nothing;
insert into storage.objects (bucket_id, name) values ('kasa-raporlari', 'devir/t.jpg');
select set_config('t.d', ((now() at time zone 'Europe/Nicosia')::date - 1)::text, false);
select tests.as_user(tests.uid('supervisor'));
select kontrol_atla(current_setting('t.d')::date, 'A', t, 'sistem arızası') from unnest(array['kayit','voucher','eksik']) t;
select tests.reset();
select devir_ver(tests.uid('staff'), current_setting('t.d')::date, 'A', 'devir/t.jpg', '{}');
select tests.check('atlamalar imzalanan listede saklanır', (select jsonb_array_length(snapshot -> 'atlamalar') from shift_closings), 3);
select tests.check('atlayanın adı ve sebebi yazılır', (select (snapshot -> 'atlamalar' -> 0 ->> 'who') || ' / ' || (snapshot -> 'atlamalar' -> 0 ->> 'sebep') from shift_closings), 'Süpervizör Deneme / sistem arızası');
select tests.as_user(tests.uid('admin'));
select tests.check('önizlemede kontrol listesi var', jsonb_typeof(devir_onizleme('2026-12-20', 'A') -> 'kontroller'), 'array');
select tests.reset();

-- Geçiş anı arayüzden değiştirilemez / silinemez (yoksa zorunlu kontroller sessizce kapanır)
select tests.as_user(tests.uid('supervisor'));
delete from checkin_settings where key = 'zorunlu_baslangic';
update checkin_settings set value = '"2099-01-01T00:00:00Z"' where key = 'zorunlu_baslangic';
update checkin_settings set value = '{"kayit":["A"]}' where key = 'zorunlu_kontroller';
select tests.reset();
select tests.check('süpervizör geçiş anını silemez / değiştiremez', (select value #>> '{}' from checkin_settings where key = 'zorunlu_baslangic'), '2000-01-01T00:00:00Z');
select tests.check('süpervizör zorunlu kontrolleri değiştirebilir', (select (value -> 'kayit')::text from checkin_settings where key = 'zorunlu_kontroller'), '["A"]');
