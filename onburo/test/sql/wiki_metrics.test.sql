-- supabase/wiki_metrics.sql migration değildir ama şemaya bağlıdır: sütun adı değişirse ölçüm sorguları sessizce bozulmasın.
-- Dosya olduğu gibi (postgres olarak, SQL Editor'deki gibi) çalıştırılır; ON_ERROR_STOP herhangi bir hatada testi düşürür.
-- Sonuçlar burada doğrulanmaz (çıktı /dev/null'a gider); yalnızca sorguların çalıştığı ve veri bırakmadığı denetlenir.
select tests.reset();

insert into wiki_pages (id, category, title, blocks, sort_order, published_by, published_at) values
  ('22222222-0000-0000-0000-000000000001', 'prosedur', 'Eski sayfa', '[{"type":"text","text":"a"}]', 0, tests.uid('admin'), now() - interval '100 days'),
  ('22222222-0000-0000-0000-000000000002', 'acil', 'Yeni sayfa', '[{"type":"text","text":"b"}]', 1, tests.uid('admin'), now()),
  ('22222222-0000-0000-0000-000000000003', 'nasil', 'Arşivdeki eski', '[{"type":"text","text":"c"}]', 2, tests.uid('admin'), now() - interval '200 days');
update wiki_pages set archived_at = now() where id = '22222222-0000-0000-0000-000000000003';

insert into wiki_feedback (page_id, kind, note, created_by, created_at, resolved_at) values
  ('22222222-0000-0000-0000-000000000001', 'yanlis', '', tests.uid('staff'), now() - interval '10 days', null),
  ('22222222-0000-0000-0000-000000000001', 'anlamadim', 'x', tests.uid('staff'), now() - interval '8 days', now() - interval '6 days'),
  ('22222222-0000-0000-0000-000000000002', 'yanlis', 'y', tests.uid('staff'), now() - interval '4 days', now() - interval '1 day');

select count(*) as sayfa_once from wiki_pages \gset
select count(*) as bildirim_once from wiki_feedback \gset

\o /dev/null
\i supabase/wiki_metrics.sql
\o

select tests.check('ölçüm sorguları sayfa satırı değiştirmez', (select count(*) from wiki_pages), :sayfa_once);
select tests.check('ölçüm sorguları bildirim satırı değiştirmez', (select count(*) from wiki_feedback), :bildirim_once);
