-- PROJECT.md "Bilgi Merkezi: yanlış yayını geri alma" tarifi: SQL Editor'de (postgres olarak) çalıştırılan üç adım gerçekten çalışır.
-- Tarif değişirse PROJECT.md ile bu dosya birlikte değişmelidir.
select tests.reset();

insert into wiki_pages (id, category, title, blocks, sort_order, published_by) values
  ('33333333-0000-0000-0000-000000000001', 'prosedur', 'Doğru başlık', '[{"type":"text","text":"doğru"}]', 4, tests.uid('admin'));

-- Yönetici yanlış içerikle yeniden yayınlar → doğru sürüm wiki_page_versions'a girer
select tests.as_user(tests.uid('admin'));
insert into wiki_drafts (page_id, category, title, blocks) values
  ('33333333-0000-0000-0000-000000000001', 'prosedur', 'Yanlış başlık', '[{"type":"text","text":"yanlış"}]');
create temp table dr as select id, updated_at from wiki_drafts where title = 'Yanlış başlık';
create temp table pr as select wiki_publish((select id from dr), (select updated_at from dr)) as page_id;
select tests.check('yanlış yayın sayfaya yazıldı', (select title from wiki_pages where id = (select page_id from pr)), 'Yanlış başlık');
select tests.check('doğru sürüm saklandı', (select count(*) from wiki_page_versions where page_id = (select page_id from pr) and title = 'Doğru başlık'), 1);

-- Geri alma (SQL Editor = postgres)
select tests.reset();
-- Adım 1: sürümleri listele
select tests.check('adım 1: sürüm listesi tek satır', (select count(*) from wiki_page_versions v join wiki_pages p on p.id = v.page_id where p.title = 'Yanlış başlık'), 1);
create temp table secilen as
  select v.id from wiki_page_versions v where v.page_id = '33333333-0000-0000-0000-000000000001' order by v.replaced_at desc limit 1;
-- Adım 2: yanlış hâli kaybetmemek için sayfanın şimdiki hâlini sürümlere kopyala
insert into wiki_page_versions (page_id, category, title, blocks, published_at, published_by)
  select id, category, title, blocks, published_at, published_by from wiki_pages where id = '33333333-0000-0000-0000-000000000001';
-- Adım 3: seçilen sürümü sayfaya yaz
update wiki_pages p
  set category = v.category, title = v.title, blocks = v.blocks, published_at = now(), updated_at = now()
  from wiki_page_versions v
  where v.id = (select id from secilen) and p.id = v.page_id;

select tests.check('geri alma: başlık döndü', (select title from wiki_pages where id = '33333333-0000-0000-0000-000000000001'), 'Doğru başlık');
select tests.check('geri alma: içerik döndü', (select blocks->0->>'text' from wiki_pages where id = '33333333-0000-0000-0000-000000000001'), 'doğru');
select tests.check('geri alma: sıra değişmedi', (select sort_order from wiki_pages where id = '33333333-0000-0000-0000-000000000001'), 4);
select tests.check('geri alma: yanlış hâl de sürümlerde durur', (select count(*) from wiki_page_versions where page_id = '33333333-0000-0000-0000-000000000001' and title = 'Yanlış başlık'), 1);
