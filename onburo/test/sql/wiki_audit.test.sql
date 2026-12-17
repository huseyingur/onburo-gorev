-- Denetim: wiki_pages değişiklikleri audit_log'a düşer, AMA sayfa içeriği (blocks) audit_log'a yazılmaz:
-- audit_log'u süpervizör de okur (v19), oysa arşivli ve eski sürüm içeriği yalnızca Yönetici + Manager içindir (wiki_page_versions).
-- wiki_drafts, wiki_feedback ve wiki_page_versions denetim satırı üretmez.
select tests.reset();

insert into wiki_pages (id, category, title, blocks, sort_order, published_by) values
  ('11111111-0000-0000-0000-000000000001', 'prosedur', 'Yayındaki', '[{"type":"text","text":"eski içerik"}]', 0, tests.uid('admin'));
delete from audit_log;

select tests.as_user(tests.uid('admin'));
insert into wiki_drafts (page_id, category, title, blocks) values ('11111111-0000-0000-0000-000000000001', 'prosedur', 'Yenilenmiş', '[{"type":"text","text":"yeni içerik"}]');
create temp table d1 as select id, updated_at from wiki_drafts where page_id = '11111111-0000-0000-0000-000000000001';
create temp table r1 as select wiki_publish((select id from d1), (select updated_at from d1)) as page_id;

select tests.check('yayın wiki_pages için tek denetim satırı yazar', (select count(*) from audit_log where table_name = 'wiki_pages' and action = 'UPDATE' and row_id = '11111111-0000-0000-0000-000000000001'), 1);
select tests.check('içerik değişti notu düşer', (select details ->> 'blocks' from audit_log where table_name = 'wiki_pages' and action = 'UPDATE'), 'değişti');
select tests.check('başlık değişikliği [eski, yeni] olarak kalır', (select details -> 'title' = '["Yayındaki","Yenilenmiş"]'::jsonb from audit_log where table_name = 'wiki_pages' and action = 'UPDATE'), true);
select tests.check('denetim satırında eski içerik yok', (select count(*) from audit_log where details::text like '%eski içerik%'), 0);
select tests.check('denetim satırında yeni içerik yok', (select count(*) from audit_log where details::text like '%yeni içerik%'), 0);
select tests.check('denetim satırı başlığı etiket olarak tutar', (select label from audit_log where table_name = 'wiki_pages' and action = 'UPDATE'), 'Yenilenmiş');
select tests.check('denetim satırı eyleyeni yazar', (select actor = tests.uid('admin') and actor_name = 'Yönetici Deneme' from audit_log where table_name = 'wiki_pages' and action = 'UPDATE'), true);

-- Yeni sayfa yayını INSERT satırı yazar (içerik yok, blok sayısı var)
insert into wiki_drafts (category, title, blocks) values ('otel', 'Yeni', '[{"type":"text","text":"gizli metin"}]');
create temp table d2 as select id, updated_at from wiki_drafts where title = 'Yeni';
create temp table r2 as select wiki_publish((select id from d2), (select updated_at from d2)) as page_id;
select tests.check('yeni sayfa INSERT satırı yazar', (select count(*) from audit_log where table_name = 'wiki_pages' and action = 'INSERT' and label = 'Yeni'), 1);
select tests.check('INSERT satırı blok sayısını yazar', (select details ->> 'blocks' from audit_log where table_name = 'wiki_pages' and action = 'INSERT' and label = 'Yeni'), '1 blok');
select tests.check('INSERT satırında içerik yok', (select count(*) from audit_log where details::text like '%gizli metin%'), 0);

-- Arşivleme ve sıra değişikliği (audit_log'u temizlemek için postgres olarak, sonra yine yönetici)
select tests.reset();
delete from audit_log;
select tests.as_user(tests.uid('admin'));
select tests.check('arşivleme', tests.affected($$update wiki_pages set archived_at = now() where id = '11111111-0000-0000-0000-000000000001'$$), 1);
select tests.check('arşivleme denetim satırı archived_at içerir', (select count(*) from audit_log where table_name = 'wiki_pages' and action = 'UPDATE' and details ? 'archived_at' and not (details ? 'blocks')), 1);
select tests.check('sıra değişikliği', tests.affected($$update wiki_pages set sort_order = 7 where id = '11111111-0000-0000-0000-000000000001'$$), 1);
select tests.check('sıra değişikliği denetim satırı sort_order içerir', (select count(*) from audit_log where table_name = 'wiki_pages' and details ? 'sort_order'), 1);

-- Taslak, bildirim ve sürüm tabloları denetlenmez
insert into wiki_drafts (category, title, blocks) values ('nasil', 'Denetlenmez', '[]');
update wiki_drafts set title = 'Denetlenmez 2' where title = 'Denetlenmez';
delete from wiki_drafts where title = 'Denetlenmez 2';
select tests.as_user(tests.uid('staff'));
insert into wiki_feedback (page_id, kind, note) values ((select page_id from r2), 'yanlis', 'x');
select tests.as_user(tests.uid('admin'));
select tests.check('wiki_drafts, wiki_feedback ve wiki_page_versions denetim satırı üretmez', (select count(*) from audit_log where table_name in ('wiki_drafts', 'wiki_feedback', 'wiki_page_versions')), 0);
select tests.check('yönetici denetim kaydını okur', (select count(*) from audit_log where table_name = 'wiki_pages') > 0, true);

-- Süpervizör audit_log'u okuyabilir (v19); wiki satırlarında içerik olmadığı için sızıntı yok
select tests.reset();
select tests.as_user(tests.uid('supervisor'));
select tests.check('süpervizör wiki denetim satırlarını görebilir ama içerik göremez', (select count(*) from audit_log where table_name = 'wiki_pages' and details::text ~ '"type"|gizli metin|içerik') , 0);
select tests.as_user(tests.uid('staff'));
select tests.check('personel denetim kaydını okuyamaz', (select count(*) from audit_log), 0);
select tests.reset();
