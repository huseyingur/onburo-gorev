-- egitim-foto deposu: özel, 2 MB, yalnızca JPEG. 1. aşamada yalnızca Yönetici ve Manager okur, yükler ve siler (personel yok).
select tests.reset();

select tests.check('depo özel, 2 MB, yalnızca jpeg', (select public::text || '/' || file_size_limit || '/' || array_to_string(allowed_mime_types, ',') from storage.buckets where id = 'egitim-foto'), 'false/2097152/image/jpeg');

insert into storage.objects (bucket_id, name) values
  ('egitim-foto', 'bbbb1111-0000-4000-8000-00000000000a.jpg'),
  ('egitim-foto', 'bbbb1111-0000-4000-8000-00000000000b.jpg'),
  ('wiki-foto', 'bbbb1111-0000-4000-8000-00000000000a.jpg');
insert into storage.buckets (id, name) values ('baska-depo', 'baska-depo');
insert into storage.objects (bucket_id, name) values ('baska-depo', 'bbbb1111-0000-4000-8000-00000000000a.jpg');

select tests.as_user(tests.uid('staff'));
select tests.check('personel egitim-foto okuyamaz', (select count(*) from storage.objects where bucket_id = 'egitim-foto'), 0);
select tests.denied('personel egitim-foto yükleyemez', $$insert into storage.objects (bucket_id, name) values ('egitim-foto', 'bbbb1111-0000-4000-8000-0000000000ee.jpg')$$);
select tests.check('personel egitim-foto silemez (0 satır)', tests.affected($$delete from storage.objects where bucket_id = 'egitim-foto'$$), 0);
select tests.as_user(tests.uid('supervisor'));
select tests.check('süpervizör egitim-foto okuyamaz', (select count(*) from storage.objects where bucket_id = 'egitim-foto'), 0);
select tests.denied('süpervizör egitim-foto yükleyemez', $$insert into storage.objects (bucket_id, name) values ('egitim-foto', 'bbbb1111-0000-4000-8000-0000000000ee.jpg')$$);
select tests.check('süpervizör egitim-foto silemez (0 satır)', tests.affected($$delete from storage.objects where bucket_id = 'egitim-foto'$$), 0);
select tests.as_user(tests.uid('inactive'));
select tests.check('pasif yönetici egitim-foto okuyamaz', (select count(*) from storage.objects where bucket_id = 'egitim-foto'), 0);
select tests.denied('pasif yönetici egitim-foto yükleyemez', $$insert into storage.objects (bucket_id, name) values ('egitim-foto', 'bbbb1111-0000-4000-8000-0000000000ee.jpg')$$);
select tests.as_anon();
select tests.check('anon egitim-foto okuyamaz', (select count(*) from storage.objects where bucket_id = 'egitim-foto'), 0);
select tests.denied('anon egitim-foto yükleyemez', $$insert into storage.objects (bucket_id, name) values ('egitim-foto', 'bbbb1111-0000-4000-8000-0000000000ee.jpg')$$);

select tests.as_user(tests.uid('admin'));
select tests.check('yönetici egitim-foto nesnelerini okur', (select count(*) from storage.objects where bucket_id = 'egitim-foto'), 2);
select tests.check('yönetici yalnızca kendi deposunu görür (başka depo ve wiki-foto karışmaz)', (select count(*) from storage.objects where bucket_id <> 'egitim-foto' and bucket_id <> 'wiki-foto'), 0);
select tests.check('yönetici egitim-foto yükler', tests.affected($$insert into storage.objects (bucket_id, name) values ('egitim-foto', 'bbbb1111-0000-4000-8000-0000000000ee.jpg')$$), 1);
select tests.denied('yönetici başka depoya yükleyemez', $$insert into storage.objects (bucket_id, name) values ('baska-depo', 'x.jpg')$$);
select tests.check('yönetici egitim-foto siler', tests.affected($$delete from storage.objects where bucket_id = 'egitim-foto' and name = 'bbbb1111-0000-4000-8000-0000000000ee.jpg'$$), 1);
select tests.check('yönetici başka depodaki nesneyi silemez (0 satır)', tests.affected($$delete from storage.objects where bucket_id = 'baska-depo'$$), 0);
select tests.as_user(tests.uid('manager'));
select tests.check('manager egitim-foto yükler', tests.affected($$insert into storage.objects (bucket_id, name) values ('egitim-foto', 'bbbb1111-0000-4000-8000-0000000000ef.jpg')$$), 1);
select tests.check('manager egitim-foto okur', (select count(*) from storage.objects where bucket_id = 'egitim-foto'), 3);
select tests.reset();

-- Politikalar: her biri kendi depoyu açıkça süzer; wiki-foto politikaları değişmeden kalır
select tests.check('3 egitim_foto_* politikası var', (select count(*) from pg_policies where schemaname = 'storage' and tablename = 'objects' and policyname like 'egitim\_foto\_%'), 3);
select tests.check('her egitim_foto_* politikası egitim-foto depoyu süzer ve wiki-foto içermez', (select count(*) from pg_policies where schemaname = 'storage' and tablename = 'objects' and policyname like 'egitim\_foto\_%' and coalesce(qual, '') || coalesce(with_check, '') like '%egitim-foto%' and coalesce(qual, '') || coalesce(with_check, '') not like '%wiki-foto%'), 3);
select tests.check('3 wiki_foto_* politikası değişmeden duruyor', (select count(*) from pg_policies where schemaname = 'storage' and tablename = 'objects' and policyname like 'wiki\_foto\_%' and coalesce(qual, '') || coalesce(with_check, '') like '%wiki-foto%' and coalesce(qual, '') || coalesce(with_check, '') not like '%egitim-foto%'), 3);
select tests.check('wiki_foto_read hâlâ sayfa blokları üzerinden okur', (select qual like '%wiki_pages%' from pg_policies where schemaname = 'storage' and policyname = 'wiki_foto_read'), true);
