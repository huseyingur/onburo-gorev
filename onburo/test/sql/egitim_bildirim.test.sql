-- Eğitim Aşama 2: ders bildirimi (wiki_feedback.subsection_id) ve ders fotoğraflarının personel tarafından okunması (egitim-foto)
\i test/sql/egitim_kurulum.inc.sql

-- Q1 staff   : A bölümü açık, hiçbir alt bölüm bitmedi (yalnızca A1 sırada)
-- Q2 staff2  : iptal edilmiş atama
-- Q3 staff3  : A yarın açılacak
-- Q4 bellboy : tamamlanmış atama (A onaylı, B hiç açılmadı)
insert into egitim_assignments (id, profile_id, program_id, mentor_id, start_date, closed_at, closed_reason) values
  ('e8000000-0000-4000-8000-000000000001', tests.uid('staff'),    'e2000000-0000-4000-8000-000000000001', null, tests.bugun() - 1, null, null),
  ('e8000000-0000-4000-8000-000000000002', tests.uid2('staff2'),  'e2000000-0000-4000-8000-000000000001', null, tests.bugun() - 3, now(), 'iptal'),
  ('e8000000-0000-4000-8000-000000000003', tests.uid2('staff3'),  'e2000000-0000-4000-8000-000000000001', null, tests.bugun() + 1, null, null),
  ('e8000000-0000-4000-8000-000000000004', tests.uid2('bellboy'), 'e2000000-0000-4000-8000-000000000001', null, tests.bugun() - 9, now(), 'tamamlandi');
insert into egitim_section_progress (assignment_id, section_id, opened_at, due_on, test_passed_at, mentor_ok_at, mentor_ok_by) values
  ('e8000000-0000-4000-8000-000000000001', 'e2000000-0000-4000-8000-000000000011', now() - interval '1 day', tests.bugun() + 4, null, null, null),
  ('e8000000-0000-4000-8000-000000000002', 'e2000000-0000-4000-8000-000000000011', now() - interval '3 days', tests.bugun() + 2, null, null, null),
  ('e8000000-0000-4000-8000-000000000003', 'e2000000-0000-4000-8000-000000000011', now() + interval '1 day', tests.bugun() + 6, null, null, null),
  ('e8000000-0000-4000-8000-000000000004', 'e2000000-0000-4000-8000-000000000011', now() - interval '9 days', tests.bugun() - 4, now() - interval '5 days', now() - interval '4 days', tests.uid('supervisor'));

-- Fotoğraflı dersler: X1 A1'de, X2 A2'de, X3 B1'de, X4 C1'de (bölüm yayında değil), X6 arşivli alt bölümde; X5 hiçbir derste yok
insert into egitim_subsections (id, section_id, title, sort_order, blocks, archived_at) values
  ('e2000000-0000-4000-8000-0000000000a9', 'e2000000-0000-4000-8000-000000000011', 'A9 arşivli', 9, '[{"type":"image","path":"bbbb2222-0000-4000-8000-000000000006.jpg","alt":"x"}]', now());
update egitim_subsections set blocks = '[{"type":"text","text":"a1"},{"type":"image","path":"bbbb2222-0000-4000-8000-000000000001.jpg","alt":"x"}]' where id = 'e2000000-0000-4000-8000-000000000021';
update egitim_subsections set blocks = '[{"type":"image","path":"bbbb2222-0000-4000-8000-000000000002.jpg","alt":"x"}]' where id = 'e2000000-0000-4000-8000-000000000022';
update egitim_subsections set blocks = '[{"type":"image","path":"bbbb2222-0000-4000-8000-000000000003.jpg","alt":"x"}]' where id = 'e2000000-0000-4000-8000-000000000023';
update egitim_subsections set blocks = '[{"type":"image","path":"bbbb2222-0000-4000-8000-000000000004.jpg","alt":"x"}]' where id = 'e2000000-0000-4000-8000-000000000024';
insert into storage.objects (bucket_id, name) values
  ('egitim-foto', 'bbbb2222-0000-4000-8000-000000000001.jpg'),
  ('egitim-foto', 'bbbb2222-0000-4000-8000-000000000002.jpg'),
  ('egitim-foto', 'bbbb2222-0000-4000-8000-000000000003.jpg'),
  ('egitim-foto', 'bbbb2222-0000-4000-8000-000000000004.jpg'),
  ('egitim-foto', 'bbbb2222-0000-4000-8000-000000000005.jpg'),
  ('egitim-foto', 'bbbb2222-0000-4000-8000-000000000006.jpg'),
  ('wiki-foto',   'bbbb2222-0000-4000-8000-000000000001.jpg');
insert into wiki_pages (id, category, title, blocks, sort_order, published_by) values
  ('11111111-0000-0000-0000-000000000001', 'prosedur', 'Yayındaki', '[{"type":"text","text":"a"}]', 0, tests.uid('admin')),
  ('11111111-0000-0000-0000-000000000002', 'prosedur', 'Arşivdeki', '[{"type":"text","text":"b"}]', 1, tests.uid('admin'));
update wiki_pages set archived_at = now() where id = '11111111-0000-0000-0000-000000000002';

-- ===== Ders bildirimi: ekleme =====
select tests.as_user(tests.uid('staff'));
select tests.check('personel açık dersine bildirim ekler', tests.affected($$insert into wiki_feedback (subsection_id, kind, note) values ('e2000000-0000-4000-8000-000000000021', 'yanlis', 'Saat yanlış')$$), 1);
select tests.check('not yazılmazsa boş olur', tests.affected($$insert into wiki_feedback (subsection_id, kind) values ('e2000000-0000-4000-8000-000000000021', 'anlamadim')$$), 1);
select tests.denied('sırası gelmemiş derse bildirim eklenemez (A2)', $$insert into wiki_feedback (subsection_id, kind) values ('e2000000-0000-4000-8000-000000000022', 'yanlis')$$);
select tests.denied('açılmamış bölümün dersine bildirim eklenemez (B1)', $$insert into wiki_feedback (subsection_id, kind) values ('e2000000-0000-4000-8000-000000000023', 'yanlis')$$);
select tests.denied('yayında olmayan bölümün dersine bildirim eklenemez (C1)', $$insert into wiki_feedback (subsection_id, kind) values ('e2000000-0000-4000-8000-000000000024', 'yanlis')$$);
select tests.denied('arşivli alt bölüme bildirim eklenemez', $$insert into wiki_feedback (subsection_id, kind) values ('e2000000-0000-4000-8000-0000000000a9', 'yanlis')$$);
select tests.fails('olmayan derse bildirim eklenemez', $$insert into wiki_feedback (subsection_id, kind) values ('99999999-0000-0000-0000-000000000009', 'yanlis')$$, '42501');
select tests.fails('kind x geçersiz', $$insert into wiki_feedback (subsection_id, kind) values ('e2000000-0000-4000-8000-000000000021', 'x')$$, '23514');
select tests.fails('1001 karakterlik not geçersiz', format($$insert into wiki_feedback (subsection_id, kind, note) values ('e2000000-0000-4000-8000-000000000021', 'yanlis', %L)$$, repeat('a', 1001)), '23514');
select tests.denied('başkasının kimliğiyle ekleme olmaz', format($$insert into wiki_feedback (subsection_id, kind, created_by) values ('e2000000-0000-4000-8000-000000000021', 'yanlis', %L)$$, tests.uid('admin')));
select tests.denied('personel resolved_at ile ekleyemez', $$insert into wiki_feedback (subsection_id, kind, resolved_at) values ('e2000000-0000-4000-8000-000000000021', 'yanlis', now())$$);
select tests.fails('ders ve sayfa birlikte verilemez', $$insert into wiki_feedback (page_id, subsection_id, kind) values ('11111111-0000-0000-0000-000000000001', 'e2000000-0000-4000-8000-000000000021', 'yanlis')$$, '23514');
select tests.fails('ders de sayfa da yoksa reddedilir (personel: satır güvenliği)', $$insert into wiki_feedback (kind) values ('yanlis')$$, '42501');
-- Sayfa bildirimi eskisi gibi çalışır
select tests.check('sayfa bildirimi hâlâ eklenir', tests.affected($$insert into wiki_feedback (page_id, kind, note) values ('11111111-0000-0000-0000-000000000001', 'yanlis', 'x')$$), 1);
select tests.denied('arşivli sayfaya bildirim hâlâ eklenemez', $$insert into wiki_feedback (page_id, kind) values ('11111111-0000-0000-0000-000000000002', 'yanlis')$$);

-- Başka kişiler
select tests.as_user(tests.uid2('staff2'));
select tests.denied('iptal edilmiş atamadaki kişi bildirim ekleyemez', $$insert into wiki_feedback (subsection_id, kind) values ('e2000000-0000-4000-8000-000000000021', 'yanlis')$$);
select tests.as_user(tests.uid2('staff3'));
select tests.denied('bölümü henüz açılmamış kişi bildirim ekleyemez', $$insert into wiki_feedback (subsection_id, kind) values ('e2000000-0000-4000-8000-000000000021', 'yanlis')$$);
select tests.as_user(tests.uid2('bellboy'));
select tests.check('tamamlanmış atamadaki kişi onaylı bölümün dersine bildirim ekler', tests.affected($$insert into wiki_feedback (subsection_id, kind) values ('e2000000-0000-4000-8000-000000000022', 'anlamadim')$$), 1);
select tests.denied('tamamlanmış atamada açılmamış bölüm yine kapalı (B1)', $$insert into wiki_feedback (subsection_id, kind) values ('e2000000-0000-4000-8000-000000000023', 'yanlis')$$);
select tests.as_user(tests.uid('supervisor'));
select tests.denied('ataması olmayan süpervizör ders bildirimi ekleyemez', $$insert into wiki_feedback (subsection_id, kind) values ('e2000000-0000-4000-8000-000000000021', 'yanlis')$$);
select tests.as_user(tests.uid('admin'));
select tests.denied('ataması olmayan yönetici ders bildirimi ekleyemez (dersi öğrenme akışında görmez)', $$insert into wiki_feedback (subsection_id, kind) values ('e2000000-0000-4000-8000-000000000021', 'yanlis')$$);
select tests.as_user(tests.uid('inactive'));
select tests.denied('pasif kullanıcı ders bildirimi ekleyemez', $$insert into wiki_feedback (subsection_id, kind) values ('e2000000-0000-4000-8000-000000000021', 'yanlis')$$);
select tests.as_anon();
select tests.denied('anon ders bildirimi ekleyemez', $$insert into wiki_feedback (subsection_id, kind) values ('e2000000-0000-4000-8000-000000000021', 'yanlis')$$);

-- Tablo kuralı: ikisi de boş veya ikisi de dolu satır hiçbir rolle yazılamaz
select tests.reset();
select tests.fails('tablo kuralı: ikisi de boş', $$insert into wiki_feedback (kind, created_by) values ('yanlis', 'aaaaaaaa-0000-0000-0000-000000000001')$$, '23514');
select tests.fails('tablo kuralı: ikisi de dolu', $$insert into wiki_feedback (page_id, subsection_id, kind, created_by) values ('11111111-0000-0000-0000-000000000001', 'e2000000-0000-4000-8000-000000000021', 'yanlis', 'aaaaaaaa-0000-0000-0000-000000000001')$$, '23514');

-- ===== Okuma ve çözme: yalnızca Yönetici + Manager =====
select tests.as_user(tests.uid('staff'));
select tests.check('personel kendi bildirimini okuyamaz', (select count(*) from wiki_feedback), 0);
select tests.as_user(tests.uid('supervisor'));
select tests.check('süpervizör bildirimleri okuyamaz', (select count(*) from wiki_feedback), 0);
select tests.as_user(tests.uid('admin'));
select tests.check('yönetici ders bildirimlerini okur (3 ders + 1 sayfa)', (select count(*) from wiki_feedback), 4);
select tests.check('ders bildirimi kaynağı alt bölümdür, sayfa boştur', (select count(*) from wiki_feedback where subsection_id is not null and page_id is null), 3);
select tests.check('yönetici ders bildirimini çözer', tests.affected($$update wiki_feedback set resolved_at = now() where subsection_id = 'e2000000-0000-4000-8000-000000000022'$$), 1);
select tests.check('çözen kişi veritabanından yazıldı', (select resolved_by::text from wiki_feedback where subsection_id = 'e2000000-0000-4000-8000-000000000022'), tests.uid('admin')::text);
select tests.reset();
-- Alt bölüm silinirse bildirimi de gider
insert into egitim_subsections (id, section_id, title, sort_order, blocks) values ('e2000000-0000-4000-8000-0000000000b9', 'e2000000-0000-4000-8000-000000000011', 'Geçici', 8, '[]');
insert into wiki_feedback (subsection_id, kind, created_by) values ('e2000000-0000-4000-8000-0000000000b9', 'yanlis', tests.uid('staff'));
delete from egitim_subsections where id = 'e2000000-0000-4000-8000-0000000000b9';
select tests.check('alt bölüm silinince bildirimi de silinir', (select count(*) from wiki_feedback where subsection_id = 'e2000000-0000-4000-8000-0000000000b9'), 0);

-- ===== Ders fotoğrafları =====
select tests.as_user(tests.uid('staff'));
select tests.check('personel yalnızca görebildiği dersin fotoğrafını okur (X1)', (select string_agg(right(name, 6), ',' order by name) from storage.objects where bucket_id = 'egitim-foto'), '01.jpg');
select tests.reset();
insert into egitim_subsection_progress (assignment_id, subsection_id, completed_at) values ('e8000000-0000-4000-8000-000000000001', 'e2000000-0000-4000-8000-000000000021', now());
select tests.as_user(tests.uid('staff'));
select tests.check('A1 bitince A2 fotoğrafı da okunur (X1, X2); kilitli bölüm, yayında olmayan bölüm, arşivli ve kullanılmayan yok', (select string_agg(right(name, 6), ',' order by name) from storage.objects where bucket_id = 'egitim-foto'), '01.jpg,02.jpg');
select tests.check('wiki-foto etkilenmez (aynı adlı sayfasız nesne okunmaz)', (select count(*) from storage.objects where bucket_id = 'wiki-foto'), 0);
select tests.denied('personel egitim-foto yükleyemez', $$insert into storage.objects (bucket_id, name) values ('egitim-foto', 'bbbb2222-0000-4000-8000-0000000000ee.jpg')$$);
select tests.check('personel egitim-foto silemez (0 satır)', tests.affected($$delete from storage.objects where bucket_id = 'egitim-foto'$$), 0);
select tests.as_user(tests.uid2('staff2'));
select tests.check('iptal edilmiş atama: fotoğraf yok', (select count(*) from storage.objects where bucket_id = 'egitim-foto'), 0);
select tests.as_user(tests.uid2('staff3'));
select tests.check('bölümü henüz açılmamış kişi: fotoğraf yok', (select count(*) from storage.objects where bucket_id = 'egitim-foto'), 0);
select tests.as_user(tests.uid2('bellboy'));
select tests.check('tamamlanmış atama: onaylı bölümün fotoğrafları (X1, X2)', (select string_agg(right(name, 6), ',' order by name) from storage.objects where bucket_id = 'egitim-foto'), '01.jpg,02.jpg');
select tests.as_user(tests.uid('supervisor'));
select tests.check('ataması olmayan süpervizör fotoğraf okuyamaz', (select count(*) from storage.objects where bucket_id = 'egitim-foto'), 0);
select tests.as_user(tests.uid('inactive'));
select tests.check('pasif yönetici fotoğraf okuyamaz', (select count(*) from storage.objects where bucket_id = 'egitim-foto'), 0);
select tests.as_anon();
select tests.check('anon fotoğraf okuyamaz', (select count(*) from storage.objects where bucket_id = 'egitim-foto'), 0);
select tests.as_user(tests.uid('admin'));
select tests.check('yönetici tüm egitim-foto nesnelerini okur', (select count(*) from storage.objects where bucket_id = 'egitim-foto'), 6);
select tests.as_user(tests.uid('manager'));
select tests.check('manager tüm egitim-foto nesnelerini okur', (select count(*) from storage.objects where bucket_id = 'egitim-foto'), 6);
select tests.reset();
-- Taslakta olan ama yayında olmayan fotoğraf: alt bölümün yayınlanmış içeriği değişince okunur olanlar da değişir
update egitim_subsections set blocks = '[{"type":"text","text":"a1 yeni"}]' where id = 'e2000000-0000-4000-8000-000000000021';
select tests.as_user(tests.uid('staff'));
select tests.check('içerikten çıkan fotoğraf artık okunmaz', (select string_agg(right(name, 6), ',' order by name) from storage.objects where bucket_id = 'egitim-foto'), '02.jpg');
select tests.reset();

-- Politika: tek okuma politikası, yalnızca egitim-foto
select tests.check('egitim_foto_okuma politikası tek ve egitim-foto ile sınırlı', (select count(*) from pg_policies where schemaname = 'storage' and tablename = 'objects' and policyname = 'egitim_foto_okuma' and qual like '%egitim-foto%' and qual like '%egitim_foto_okunabilir%'), 1);
select tests.check('wiki_foto_read değişmedi', (select count(*) from pg_policies where schemaname = 'storage' and tablename = 'objects' and policyname = 'wiki_foto_read' and qual not like '%egitim%'), 1);
select tests.as_anon();
select tests.denied('anon egitim_foto_okunabilir çağıramaz', $$select egitim_foto_okunabilir('bbbb2222-0000-4000-8000-000000000001.jpg')$$);
select tests.reset();
