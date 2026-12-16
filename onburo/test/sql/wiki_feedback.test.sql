-- wiki_feedback: "Bu bilgi yanlış / anlamadım" bildirimleri. Personel ekler ama okuyamaz; yalnızca Yönetici ve Manager okur ve çözer.
select tests.reset();

insert into wiki_pages (id, category, title, blocks, sort_order, published_by) values
  ('11111111-0000-0000-0000-000000000001', 'prosedur', 'Yayındaki', '[{"type":"text","text":"a"}]', 0, tests.uid('admin')),
  ('11111111-0000-0000-0000-000000000002', 'prosedur', 'Arşivdeki', '[{"type":"text","text":"b"}]', 1, tests.uid('admin'));
update wiki_pages set archived_at = now() where id = '11111111-0000-0000-0000-000000000002';

-- ===== Ekleme =====
select tests.as_user(tests.uid('staff'));
select tests.check('personel bildirim ekler', tests.affected($$insert into wiki_feedback (page_id, kind, note) values ('11111111-0000-0000-0000-000000000001', 'yanlis', 'Saat yanlış yazılmış')$$), 1);
select tests.check('not yazılmazsa boş olur', tests.affected($$insert into wiki_feedback (page_id, kind) values ('11111111-0000-0000-0000-000000000001', 'anlamadim')$$), 1);
select tests.denied('arşivli sayfaya bildirim eklenemez', $$insert into wiki_feedback (page_id, kind, note) values ('11111111-0000-0000-0000-000000000002', 'yanlis', 'x')$$);
select tests.fails('kind x geçersiz', $$insert into wiki_feedback (page_id, kind, note) values ('11111111-0000-0000-0000-000000000001', 'x', 'x')$$, '23514');
select tests.fails('1001 karakterlik not geçersiz', format($$insert into wiki_feedback (page_id, kind, note) values ('11111111-0000-0000-0000-000000000001', 'yanlis', %L)$$, repeat('a', 1001)), '23514');
select tests.check('1000 karakterlik not geçerli', tests.affected(format($$insert into wiki_feedback (page_id, kind, note) values ('11111111-0000-0000-0000-000000000001', 'yanlis', %L)$$, repeat('a', 1000))), 1);
select tests.denied('başkasının kimliğiyle ekleme olmaz (created_by yazılamaz)', format($$insert into wiki_feedback (page_id, kind, created_by) values ('11111111-0000-0000-0000-000000000001', 'yanlis', %L)$$, tests.uid('admin')));
select tests.denied('personel resolved_at ile ekleyemez', $$insert into wiki_feedback (page_id, kind, resolved_at) values ('11111111-0000-0000-0000-000000000001', 'yanlis', now())$$);
select tests.fails('olmayan sayfaya bildirim eklenemez', $$insert into wiki_feedback (page_id, kind) values ('99999999-0000-0000-0000-000000000009', 'yanlis')$$, '42501');

-- ===== Okuma =====
select tests.check('personel kendi bildirimini bile okuyamaz', (select count(*) from wiki_feedback), 0);
select tests.check('personel bildirimi güncelleyemez (0 satır)', tests.affected($$update wiki_feedback set resolved_at = now()$$), 0);
select tests.denied('personel bildirim silemez', $$delete from wiki_feedback$$);
select tests.denied('personel note güncelleyemez', $$update wiki_feedback set note = 'x'$$);
select tests.as_user(tests.uid('supervisor'));
select tests.check('süpervizör bildirimleri okuyamaz', (select count(*) from wiki_feedback), 0);
select tests.as_user(tests.uid('inactive'));
select tests.denied('pasif yönetici bildirim ekleyemez', $$insert into wiki_feedback (page_id, kind) values ('11111111-0000-0000-0000-000000000001', 'yanlis')$$);
select tests.check('pasif yönetici bildirimleri okuyamaz', (select count(*) from wiki_feedback), 0);
select tests.as_anon();
select tests.denied('anon bildirim ekleyemez', $$insert into wiki_feedback (page_id, kind) values ('11111111-0000-0000-0000-000000000001', 'yanlis')$$);
select tests.denied('anon bildirim okuyamaz', 'select count(*) from wiki_feedback');

select tests.as_user(tests.uid('manager'));
select tests.check('manager üç bildirimi okur', (select count(*) from wiki_feedback), 3);
select tests.as_user(tests.uid('admin'));
select tests.check('yönetici üç bildirimi okur', (select count(*) from wiki_feedback), 3);
select tests.check('created_by bildirimi gönderen olur', (select count(*) from wiki_feedback where created_by = tests.uid('staff')), 3);
select tests.check('boş not ""', (select count(*) from wiki_feedback where kind = 'anlamadim' and note = ''), 1);

-- ===== Çözme =====
select tests.check('yönetici çözüldü yazar', tests.affected($$update wiki_feedback set resolved_at = now() where kind = 'anlamadim'$$), 1);
select tests.check('resolved_by çözen olur', (select resolved_by = tests.uid('admin') from wiki_feedback where kind = 'anlamadim'), true);
select tests.as_user(tests.uid('manager'));
select tests.check('çözülmüşü yeniden işaretlemek resolved_by değiştirmez', (select tests.affected($$update wiki_feedback set resolved_at = resolved_at where kind = 'anlamadim'$$)), 1);
select tests.check('resolved_by korunur', (select resolved_by = tests.uid('admin') from wiki_feedback where kind = 'anlamadim'), true);
select tests.check('çözümü geri alınca resolved_by da temizlenir', tests.affected($$update wiki_feedback set resolved_at = null where kind = 'anlamadim'$$), 1);
select tests.check('resolved_by temizlendi', (select resolved_by is null from wiki_feedback where kind = 'anlamadim'), true);
select tests.denied('yönetici note güncelleyemez', $$update wiki_feedback set note = 'x'$$);
select tests.denied('yönetici resolved_by yazamaz', format($$update wiki_feedback set resolved_by = %L$$, tests.uid('admin')));
select tests.denied('yönetici bildirim silemez', $$delete from wiki_feedback$$);
select tests.reset();
