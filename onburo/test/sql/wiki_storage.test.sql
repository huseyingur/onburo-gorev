-- wiki-foto deposu: personel yalnızca YAYINDAKİ ve arşivsiz sayfalarda kullanılan fotoğrafları okur.
select tests.reset();

select tests.check('depo özel, 2 MB, yalnızca jpeg', (select public::text || '/' || file_size_limit || '/' || array_to_string(allowed_mime_types, ',') from storage.buckets where id = 'wiki-foto'), 'false/2097152/image/jpeg');

-- Sayfalar: biri yayında (foto A), biri arşivde (foto B). Foto C yalnızca taslakta, foto D hiçbir yerde.
insert into wiki_pages (id, category, title, blocks, sort_order, published_by) values
  ('11111111-0000-0000-0000-000000000001', 'prosedur', 'Yayındaki', '[{"type":"image","path":"aaaa1111-0000-4000-8000-00000000000a.jpg","caption":"A"}]', 0, tests.uid('admin')),
  ('11111111-0000-0000-0000-000000000002', 'prosedur', 'Arşivdeki', '[{"type":"image","path":"aaaa1111-0000-4000-8000-00000000000b.jpg","caption":"B"}]', 1, tests.uid('admin'));
update wiki_pages set archived_at = now() where id = '11111111-0000-0000-0000-000000000002';
insert into wiki_drafts (category, title, blocks, created_by) values
  ('nasil', 'Taslak', '[{"type":"image","path":"aaaa1111-0000-4000-8000-00000000000c.jpg","caption":"C"}]', tests.uid('admin'));
insert into storage.objects (bucket_id, name) values
  ('wiki-foto', 'aaaa1111-0000-4000-8000-00000000000a.jpg'),
  ('wiki-foto', 'aaaa1111-0000-4000-8000-00000000000b.jpg'),
  ('wiki-foto', 'aaaa1111-0000-4000-8000-00000000000c.jpg'),
  ('wiki-foto', 'aaaa1111-0000-4000-8000-00000000000d.jpg');
-- Başka bir depodaki aynı adlı nesneye wiki politikası dokunmamalı
insert into storage.buckets (id, name) values ('baska-depo', 'baska-depo');
insert into storage.objects (bucket_id, name) values ('baska-depo', 'aaaa1111-0000-4000-8000-00000000000a.jpg');

select tests.as_user(tests.uid('staff'));
select tests.check('personel yayındaki sayfanın fotoğrafını okur', (select count(*) from storage.objects where bucket_id = 'wiki-foto' and name = 'aaaa1111-0000-4000-8000-00000000000a.jpg'), 1);
select tests.check('personel arşivli sayfanın fotoğrafını okuyamaz', (select count(*) from storage.objects where bucket_id = 'wiki-foto' and name = 'aaaa1111-0000-4000-8000-00000000000b.jpg'), 0);
select tests.check('personel yalnız taslaktaki fotoğrafı okuyamaz', (select count(*) from storage.objects where bucket_id = 'wiki-foto' and name = 'aaaa1111-0000-4000-8000-00000000000c.jpg'), 0);
select tests.check('personel hiçbir sayfada olmayan fotoğrafı okuyamaz', (select count(*) from storage.objects where bucket_id = 'wiki-foto' and name = 'aaaa1111-0000-4000-8000-00000000000d.jpg'), 0);
select tests.check('wiki politikası başka depoya dokunmaz', (select count(*) from storage.objects where bucket_id = 'baska-depo'), 0);
select tests.denied('personel fotoğraf yükleyemez', $$insert into storage.objects (bucket_id, name) values ('wiki-foto', 'aaaa1111-0000-4000-8000-0000000000ee.jpg')$$);
select tests.check('personel fotoğraf silemez (0 satır)', tests.affected($$delete from storage.objects where bucket_id = 'wiki-foto'$$), 0);
select tests.as_user(tests.uid('supervisor'));
select tests.check('süpervizör yayındaki fotoğrafı okur', (select count(*) from storage.objects where bucket_id = 'wiki-foto'), 1);
select tests.denied('süpervizör fotoğraf yükleyemez', $$insert into storage.objects (bucket_id, name) values ('wiki-foto', 'aaaa1111-0000-4000-8000-0000000000ee.jpg')$$);
select tests.as_user(tests.uid('inactive'));
select tests.check('pasif yönetici fotoğraf okuyamaz', (select count(*) from storage.objects where bucket_id = 'wiki-foto'), 0);
select tests.as_anon();
select tests.check('anon fotoğraf okuyamaz', (select count(*) from storage.objects where bucket_id = 'wiki-foto'), 0);
select tests.denied('anon fotoğraf yükleyemez', $$insert into storage.objects (bucket_id, name) values ('wiki-foto', 'aaaa1111-0000-4000-8000-0000000000ee.jpg')$$);

select tests.as_user(tests.uid('admin'));
select tests.check('yönetici dört fotoğrafı da okur', (select count(*) from storage.objects where bucket_id = 'wiki-foto'), 4);
select tests.check('yönetici fotoğraf yükler', tests.affected($$insert into storage.objects (bucket_id, name) values ('wiki-foto', 'aaaa1111-0000-4000-8000-0000000000ee.jpg')$$), 1);
select tests.denied('yönetici başka depoya wiki politikasıyla yükleyemez', $$insert into storage.objects (bucket_id, name) values ('baska-depo', 'x.jpg')$$);
select tests.check('yönetici fotoğraf siler', tests.affected($$delete from storage.objects where bucket_id = 'wiki-foto' and name = 'aaaa1111-0000-4000-8000-0000000000ee.jpg'$$), 1);
select tests.as_user(tests.uid('manager'));
select tests.check('manager fotoğraf yükler', tests.affected($$insert into storage.objects (bucket_id, name) values ('wiki-foto', 'aaaa1111-0000-4000-8000-0000000000ef.jpg')$$), 1);
select tests.reset();
