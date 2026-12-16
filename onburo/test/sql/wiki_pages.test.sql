-- wiki_pages / wiki_drafts / wiki_page_versions / wiki_publish yetki ve davranış denemeleri.
-- run.sh bu dosyayı `begin; … rollback;` içinde çalıştırır. Denetim satırı denemeleri wiki_pages_audit.test.sql'dedir (Görev 3).
select tests.reset();

-- Tohum (süper kullanıcı olarak): yayında iki sayfa, arşivde bir sayfa, acil kategorisinde sort_order 3'te bir sayfa
insert into wiki_pages (id, category, title, blocks, sort_order, published_at, published_by) values
  ('11111111-0000-0000-0000-000000000001', 'prosedur', 'Yayındaki',  '[{"type":"text","text":"a"}]', 0, '2026-01-01T10:00:00Z', tests.uid('admin')),
  ('11111111-0000-0000-0000-000000000002', 'prosedur', 'Arşivdeki',  '[{"type":"text","text":"b"}]', 1, '2026-01-01T10:00:00Z', tests.uid('admin')),
  ('11111111-0000-0000-0000-000000000003', 'acil',     'Acil sayfa', '[{"type":"text","text":"c"}]', 3, '2026-01-01T10:00:00Z', tests.uid('admin'));
update wiki_pages set archived_at = now() where id = '11111111-0000-0000-0000-000000000002';

-- ===== Test grubu 1: okuma =====
select tests.as_user(tests.uid('staff'));
select tests.check('personel yayındaki sayfayı görür', (select count(*) from wiki_pages where id = '11111111-0000-0000-0000-000000000001'), 1);
select tests.check('personel arşivdeki sayfayı görmez', (select count(*) from wiki_pages where id = '11111111-0000-0000-0000-000000000002'), 0);
select tests.as_user(tests.uid('supervisor'));
select tests.check('süpervizör yayındakini görür', (select count(*) from wiki_pages where id = '11111111-0000-0000-0000-000000000001'), 1);
select tests.check('süpervizör arşivdekini görmez', (select count(*) from wiki_pages where id = '11111111-0000-0000-0000-000000000002'), 0);
select tests.as_user(tests.uid('admin'));
select tests.check('yönetici yayındakini görür', (select count(*) from wiki_pages where id = '11111111-0000-0000-0000-000000000001'), 1);
select tests.check('yönetici arşivdekini görür', (select count(*) from wiki_pages where id = '11111111-0000-0000-0000-000000000002'), 1);
select tests.as_user(tests.uid('manager'));
select tests.check('manager yayındakini görür', (select count(*) from wiki_pages where id = '11111111-0000-0000-0000-000000000001'), 1);
select tests.check('manager arşivdekini görür', (select count(*) from wiki_pages where id = '11111111-0000-0000-0000-000000000002'), 1);
select tests.as_user(tests.uid('inactive'));
select tests.check('pasif yönetici hiçbir sayfa görmez', (select count(*) from wiki_pages), 0);
select tests.as_anon();
select tests.denied('anon sayfaları okuyamaz', 'select count(*) from wiki_pages');
select tests.reset();

-- ===== Test grubu 2: wiki_pages yazma =====
select tests.as_user(tests.uid('staff'));
select tests.denied('personel sayfa ekleyemez', $$insert into wiki_pages (category, title, blocks) values ('prosedur', 'x', '[]')$$);
select tests.denied('personel sayfa silemez', $$delete from wiki_pages where id = '11111111-0000-0000-0000-000000000001'$$);
select tests.denied('personel title güncelleyemez', $$update wiki_pages set title = 'x' where id = '11111111-0000-0000-0000-000000000001'$$);
select tests.check('personelin archived_at güncellemesi 0 satır etkiler', tests.affected($$update wiki_pages set archived_at = now() where id = '11111111-0000-0000-0000-000000000001'$$), 0);
select tests.check('personelin sort_order güncellemesi 0 satır etkiler', tests.affected($$update wiki_pages set sort_order = 9 where id = '11111111-0000-0000-0000-000000000001'$$), 0);
select tests.as_user(tests.uid('admin'));
select tests.denied('yönetici title güncelleyemez (yalnız wiki_publish)', $$update wiki_pages set title = 'x' where id = '11111111-0000-0000-0000-000000000001'$$);
select tests.denied('yönetici blocks güncelleyemez', $$update wiki_pages set blocks = '[]' where id = '11111111-0000-0000-0000-000000000001'$$);
select tests.denied('yönetici sayfa ekleyemez', $$insert into wiki_pages (category, title, blocks) values ('prosedur', 'x', '[]')$$);
select tests.denied('yönetici sayfa silemez', $$delete from wiki_pages where id = '11111111-0000-0000-0000-000000000001'$$);
select tests.check('yönetici sort_order güncelleyebilir', tests.affected($$update wiki_pages set sort_order = 5 where id = '11111111-0000-0000-0000-000000000001'$$), 1);
select tests.check('yönetici archived_at güncelleyebilir', tests.affected($$update wiki_pages set archived_at = now() where id = '11111111-0000-0000-0000-000000000003'$$), 1);
select tests.check('yönetici arşivden çıkarabilir', tests.affected($$update wiki_pages set archived_at = null where id = '11111111-0000-0000-0000-000000000003'$$), 1);
select tests.as_user(tests.uid('manager'));
select tests.check('manager sort_order güncelleyebilir', tests.affected($$update wiki_pages set sort_order = 0 where id = '11111111-0000-0000-0000-000000000001'$$), 1);
select tests.reset();

-- ===== Test grubu 3: wiki_drafts =====
insert into wiki_drafts (id, page_id, category, title, blocks, created_by) values
  ('22222222-0000-0000-0000-000000000001', '11111111-0000-0000-0000-000000000001', 'prosedur', 'Taslak başlık', '[{"type":"text","text":"yeni"}]', tests.uid('admin'));

select tests.as_user(tests.uid('staff'));
select tests.check('personel taslak göremez', (select count(*) from wiki_drafts), 0);
select tests.denied('personel taslak ekleyemez', $$insert into wiki_drafts (category, title) values ('nasil', 'x')$$);
select tests.check('personelin taslak güncellemesi 0 satır etkiler', tests.affected($$update wiki_drafts set title = 'x'$$), 0);
select tests.check('personelin taslak silmesi 0 satır etkiler', tests.affected($$delete from wiki_drafts$$), 0);
select tests.as_user(tests.uid('supervisor'));
select tests.check('süpervizör taslak göremez', (select count(*) from wiki_drafts), 0);
select tests.as_user(tests.uid('inactive'));
select tests.check('pasif yönetici taslak göremez', (select count(*) from wiki_drafts), 0);
select tests.as_anon();
select tests.denied('anon taslak okuyamaz', 'select count(*) from wiki_drafts');

select tests.as_user(tests.uid('admin'));
select tests.check('yönetici taslağı okur', (select count(*) from wiki_drafts), 1);
select tests.check('yönetici yeni taslak ekler', tests.affected($$insert into wiki_drafts (category, title, blocks) values ('nasil', 'varsayılan', '[{"type":"text","text":"x"}]')$$), 1);
select tests.check('page_id boş birden fazla taslak serbest', tests.affected($$insert into wiki_drafts (category, title, blocks) values ('nasil', 'ikinci boş', '[]')$$), 1);
select tests.check('blocks verilmezse [] olur', (select blocks::text from wiki_drafts where title = 'ikinci boş'), '[]');
select tests.check('source varsayılanı boş', (select source from wiki_drafts where title = 'ikinci boş'), '');
select tests.check('created_by çağıran olur', (select created_by = tests.uid('admin') from wiki_drafts where title = 'ikinci boş'), true);
select tests.fails('aynı sayfa için ikinci taslak', $$insert into wiki_drafts (page_id, category, title) values ('11111111-0000-0000-0000-000000000001', 'prosedur', 'x')$$, '23505');
select tests.fails('geçersiz blok (javascript: video) taslağa yazılamaz', $$insert into wiki_drafts (category, title, blocks) values ('nasil', 'x', '[{"type":"video","url":"javascript:alert(1)"}]')$$, '23514');
select tests.fails('geçersiz blok güncellemesi', $$update wiki_drafts set blocks = '[{"type":"script"}]' where title = 'ikinci boş'$$, '23514');
select tests.fails('geçersiz kategori', $$insert into wiki_drafts (category, title) values ('baska', 'x')$$, '23514');
select tests.fails('120 karakterden uzun başlık', format($$insert into wiki_drafts (category, title) values ('nasil', %L)$$, repeat('a', 121)), '23514');
select tests.denied('yönetici source ekleyemez', $$insert into wiki_drafts (category, title, source) values ('nasil', 'x', 'yapay zekâ')$$);
select tests.denied('yönetici source güncelleyemez', $$update wiki_drafts set source = 'x' where title = 'ikinci boş'$$);
select tests.denied('yönetici created_by yazamaz', $$insert into wiki_drafts (category, title, created_by) values ('nasil', 'x', null)$$);

-- Eski updated_at ile güncelleme ikinci denemede 0 satır etkiler (tetikleyici damgayı değiştirir)
create temp table stamp as select updated_at from wiki_drafts where id = '22222222-0000-0000-0000-000000000001';
select tests.check('taslak güncellenir', tests.affected($$update wiki_drafts set title = 'Değişti' where id = '22222222-0000-0000-0000-000000000001'$$), 1);
select tests.check('güncelleme damgayı ilerletir', (select updated_at > (select updated_at from stamp) from wiki_drafts where id = '22222222-0000-0000-0000-000000000001'), true);
select tests.check('eski damgayla güncelleme 0 satır etkiler', tests.affected($$update wiki_drafts set title = 'Ezen' where id = '22222222-0000-0000-0000-000000000001' and updated_at = (select updated_at from stamp)$$), 0);
select tests.check('yönetici taslak siler', tests.affected($$delete from wiki_drafts where title = 'varsayılan'$$), 1);
select tests.reset();
drop table stamp;

-- ===== Test grubu 4: wiki_publish(taslak, beklenen_damga) =====
-- Yeni sayfa taslağı → sayfa oluşur, taslak silinir
select tests.as_user(tests.uid('admin'));
insert into wiki_drafts (category, title, blocks) values ('otel', 'Yeni sayfa', '[{"type":"heading","text":"Giriş"},{"type":"text","text":"Merhaba"}]');
create temp table d1 as select id, updated_at from wiki_drafts where title = 'Yeni sayfa';
create temp table r1 as select wiki_publish((select id from d1), (select updated_at from d1)) as page_id;
select tests.check('yeni sayfa oluşur', (select count(*) from wiki_pages where id = (select page_id from r1)), 1);
select tests.check('yeni sayfa kategorisi ve başlığı', (select category || '/' || title from wiki_pages where id = (select page_id from r1)), 'otel/Yeni sayfa');
select tests.check('yeni sayfa kategorinin başına (sort_order 0) girer', (select sort_order from wiki_pages where id = (select page_id from r1)), 0);
select tests.check('yayınlayan çağıran olur', (select published_by = tests.uid('admin') from wiki_pages where id = (select page_id from r1)), true);
select tests.check('taslak silinir', (select count(*) from wiki_drafts where id = (select id from d1)), 0);
select tests.check('ilk yayında sürüm satırı oluşmaz', (select count(*) from wiki_page_versions where page_id = (select page_id from r1)), 0);

-- Aynı kategoriye ikinci yeni sayfa sona eklenir
insert into wiki_drafts (category, title, blocks) values ('otel', 'İkinci sayfa', '[{"type":"text","text":"x"}]');
create temp table d2 as select id, updated_at from wiki_drafts where title = 'İkinci sayfa';
create temp table r2 as select wiki_publish((select id from d2), (select updated_at from d2)) as page_id;
select tests.check('ikinci yeni sayfa sona (sort_order 1) girer', (select sort_order from wiki_pages where id = (select page_id from r2)), 1);

-- Mevcut sayfa: aynı id güncellenir, eski sürüm saklanır
select tests.as_user(tests.uid('manager'));
-- Grup 3'teki tohum taslak (page_id = 1111…01) burada yayınlanır
update wiki_drafts set title = 'Yenilenmiş', blocks = '[{"type":"text","text":"yeni içerik"}]' where id = '22222222-0000-0000-0000-000000000001';
create temp table d3 as select id, updated_at from wiki_drafts where page_id = '11111111-0000-0000-0000-000000000001';
create temp table r3 as select wiki_publish((select id from d3), (select updated_at from d3)) as page_id;
select tests.check('mevcut sayfanın id si korunur', (select page_id::text from r3), '11111111-0000-0000-0000-000000000001');
select tests.check('başlık güncellenir', (select title from wiki_pages where id = '11111111-0000-0000-0000-000000000001'), 'Yenilenmiş');
select tests.check('published_at ilerler', (select published_at > '2026-01-02T00:00:00Z' from wiki_pages where id = '11111111-0000-0000-0000-000000000001'), true);
select tests.check('sort_order aynı kategoride korunur', (select sort_order from wiki_pages where id = '11111111-0000-0000-0000-000000000001'), 0);
select tests.check('taslak silinir (mevcut sayfa)', (select count(*) from wiki_drafts where id = (select id from d3)), 0);

-- ===== Test grubu 5: wiki_page_versions =====
select tests.check('ikinci yayında tek sürüm satırı oluşur', (select count(*) from wiki_page_versions where page_id = '11111111-0000-0000-0000-000000000001'), 1);
select tests.check('sürüm eski başlığı tutar', (select title from wiki_page_versions where page_id = '11111111-0000-0000-0000-000000000001'), 'Yayındaki');
select tests.check('sürüm eski içeriği tutar', (select blocks::text from wiki_page_versions where page_id = '11111111-0000-0000-0000-000000000001'), '[{"text": "a", "type": "text"}]');
select tests.check('sürüm eski kategoriyi tutar', (select category from wiki_page_versions where page_id = '11111111-0000-0000-0000-000000000001'), 'prosedur');
select tests.check('sürüm eski yayın tarihini tutar', (select published_at = '2026-01-01T10:00:00Z' from wiki_page_versions where page_id = '11111111-0000-0000-0000-000000000001'), true);
select tests.check('sürüm eski yayınlayanı tutar', (select published_by = tests.uid('admin') from wiki_page_versions where page_id = '11111111-0000-0000-0000-000000000001'), true);
select tests.check('sürümün değiştirme zamanı ve değiştireni yazılır', (select replaced_at is not null and replaced_by = tests.uid('manager') from wiki_page_versions where page_id = '11111111-0000-0000-0000-000000000001'), true);

-- Üçüncü yayın: ikinci sürüm eklenir, ilki değişmez
insert into wiki_drafts (page_id, category, title, blocks) values ('11111111-0000-0000-0000-000000000001', 'prosedur', 'Üçüncü', '[{"type":"text","text":"üç"}]');
create temp table d4 as select id, updated_at from wiki_drafts where page_id = '11111111-0000-0000-0000-000000000001';
create temp table r4 as select wiki_publish((select id from d4), (select updated_at from d4)) as page_id;
select tests.check('üçüncü yayında ikinci sürüm eklenir', (select count(*) from wiki_page_versions where page_id = '11111111-0000-0000-0000-000000000001'), 2);
select tests.check('ilk sürüm değişmez', (select count(*) from wiki_page_versions where page_id = '11111111-0000-0000-0000-000000000001' and title = 'Yayındaki'), 1);
select tests.check('ikinci sürüm bir önceki yayını tutar', (select count(*) from wiki_page_versions where page_id = '11111111-0000-0000-0000-000000000001' and title = 'Yenilenmiş'), 1);

-- Kategori değişince sayfa yeni kategorinin sonuna taşınır (acil'de sort_order 3 var → 4)
insert into wiki_drafts (page_id, category, title, blocks) values ('11111111-0000-0000-0000-000000000001', 'acil', 'Acile taşındı', '[{"type":"text","text":"x"}]');
create temp table d5 as select id, updated_at from wiki_drafts where page_id = '11111111-0000-0000-0000-000000000001';
create temp table r5 as select wiki_publish((select id from d5), (select updated_at from d5)) as page_id;
select tests.check('kategori değişince yeni kategorinin sonuna taşınır', (select sort_order from wiki_pages where id = '11111111-0000-0000-0000-000000000001'), 4);
select tests.check('kategori değişince sürüm eski kategoriyi tutar', (select count(*) from wiki_page_versions where page_id = '11111111-0000-0000-0000-000000000001' and category = 'prosedur' and title = 'Üçüncü'), 1);

-- Hatalı yayınlar
select tests.as_user(tests.uid('admin'));
insert into wiki_drafts (page_id, category, title, blocks) values ('11111111-0000-0000-0000-000000000003', 'acil', 'Bayat deneme', '[{"type":"text","text":"x"}]');
create temp table d6 as select id, updated_at from wiki_drafts where page_id = '11111111-0000-0000-0000-000000000003';
update wiki_drafts set title = 'Başkası değiştirdi' where id = (select id from d6);
select tests.fails('bayat damgayla yayın hata verir', format($$select wiki_publish(%L, %L)$$, (select id from d6), (select updated_at from d6)), 'P0001');
select tests.check('bayat yayın sayfayı değiştirmez', (select title from wiki_pages where id = '11111111-0000-0000-0000-000000000003'), 'Acil sayfa');
select tests.check('bayat yayın sürüm eklemez', (select count(*) from wiki_page_versions where page_id = '11111111-0000-0000-0000-000000000003'), 0);

insert into wiki_drafts (page_id, category, title, blocks) values ('11111111-0000-0000-0000-000000000002', 'prosedur', 'Arşive taslak', '[{"type":"text","text":"x"}]');
create temp table d7 as select id, updated_at from wiki_drafts where page_id = '11111111-0000-0000-0000-000000000002';
select tests.fails('arşivli sayfanın taslağı yayınlanamaz', format($$select wiki_publish(%L, %L)$$, (select id from d7), (select updated_at from d7)), 'P0001');

insert into wiki_drafts (category, title, blocks) values ('nasil', '   ', '[{"type":"text","text":"x"}]');
create temp table d8 as select id, updated_at from wiki_drafts where category = 'nasil' and btrim(title) = '';
select tests.fails('boş başlıkla yayın hata verir', format($$select wiki_publish(%L, %L)$$, (select id from d8), (select updated_at from d8)), 'P0001');

insert into wiki_drafts (category, title, blocks) values ('nasil', 'Bloksuz', '[]');
create temp table d9 as select id, updated_at from wiki_drafts where title = 'Bloksuz';
select tests.fails('bloksuz yayın hata verir', format($$select wiki_publish(%L, %L)$$, (select id from d9), (select updated_at from d9)), 'P0001');

select tests.fails('olmayan taslak hata verir', $$select wiki_publish('99999999-0000-0000-0000-000000000009', now())$$, 'P0001');

-- Yetkisiz çağrılar
select tests.as_user(tests.uid('staff'));
select tests.fails('personel wiki_publish çağıramaz', $$select wiki_publish('99999999-0000-0000-0000-000000000009', now())$$, '42501');
select tests.as_user(tests.uid('supervisor'));
select tests.fails('süpervizör wiki_publish çağıramaz', $$select wiki_publish('99999999-0000-0000-0000-000000000009', now())$$, '42501');
select tests.as_user(tests.uid('inactive'));
select tests.fails('pasif yönetici wiki_publish çağıramaz', $$select wiki_publish('99999999-0000-0000-0000-000000000009', now())$$, '42501');
select tests.as_anon();
select tests.denied('anon wiki_publish çalıştıramaz (execute yetkisi yok)', $$select wiki_publish('99999999-0000-0000-0000-000000000009', now())$$);

-- Sürüm tablosunu kim okur, kim yazar
select tests.as_user(tests.uid('staff'));
select tests.check('personel sürümleri görmez', (select count(*) from wiki_page_versions), 0);
select tests.denied('personel sürüm ekleyemez', $$insert into wiki_page_versions (page_id, category, title, blocks) values ('11111111-0000-0000-0000-000000000001', 'acil', 'x', '[]')$$);
select tests.as_user(tests.uid('supervisor'));
select tests.check('süpervizör sürümleri görmez', (select count(*) from wiki_page_versions), 0);
select tests.as_user(tests.uid('inactive'));
select tests.check('pasif yönetici sürümleri görmez', (select count(*) from wiki_page_versions), 0);
select tests.as_anon();
select tests.denied('anon sürümleri okuyamaz', 'select count(*) from wiki_page_versions');
select tests.as_user(tests.uid('manager'));
select tests.check('manager sürümleri görür', (select count(*) > 0 from wiki_page_versions), true);
select tests.as_user(tests.uid('admin'));
select tests.check('yönetici sürümleri görür', (select count(*) > 0 from wiki_page_versions), true);
select tests.denied('yönetici sürüm ekleyemez', $$insert into wiki_page_versions (page_id, category, title, blocks) values ('11111111-0000-0000-0000-000000000001', 'acil', 'x', '[]')$$);
select tests.denied('yönetici sürüm güncelleyemez', $$update wiki_page_versions set title = 'x'$$);
select tests.denied('yönetici sürüm silemez', $$delete from wiki_page_versions$$);
select tests.reset();
