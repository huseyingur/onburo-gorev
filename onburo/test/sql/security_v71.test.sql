-- v71 güvenlik testleri. Canlı tabloların yalnızca gereken sütunlarıyla küçük kopyaları kurulur (işlem geri alınır).
select tests.reset();
create table login_attempts (id bigint generated always as identity primary key, key text not null, at timestamptz not null default now());
alter table login_attempts enable row level security;
revoke all on login_attempts from anon, authenticated;
create table tasks (id uuid primary key, title text, kind text not null default 'normal', status text not null default 'open',
  created_by uuid, created_at timestamptz not null default now(), cancelled_by uuid, cancelled_at timestamptz);
create table cash_handovers (task_id uuid primary key references tasks(id), giver uuid, receiver uuid, report_path text);
alter table cash_handovers enable row level security;
create policy cash_read on cash_handovers for select to authenticated using (true);
create table eb_sessions (id uuid primary key, created_by uuid, created_at timestamptz not null default now(), kontrol_tarihi date, items jsonb, guncel jsonb);
\i supabase/migration_v71.sql
create trigger audit_cash after insert or update on cash_handovers for each row execute function audit_row();

insert into tasks (id, title, kind, status) values
  ('22222222-0000-0000-0000-000000000001', 'Açık kasa', 'cash_handover', 'open'),
  ('22222222-0000-0000-0000-000000000002', 'Biten kasa', 'cash_handover', 'done');
insert into cash_handovers values
  ('22222222-0000-0000-0000-000000000001', tests.uid('staff'), tests.uid('admin'), 'a.jpg'),
  ('22222222-0000-0000-0000-000000000002', tests.uid('staff'), tests.uid('admin'), 'b.jpg');

-- G1
select tests.check('ilk 5 deneme kabul edilir', (select count(*) from generate_series(1,5) g where pin_attempt(array['u:x'], array[5]) is not null), 5);
select tests.check('6. deneme reddedilir', pin_attempt(array['u:x'], array[5]) is null, true);
select tests.check('reddedilen deneme kaydedilmez', (select count(*) from login_attempts where key = 'u:x'), 5);
select tests.check('anahtarlardan biri doluysa reddedilir', pin_attempt(array['u:y','u:x'], array[5,5]) is null, true);
select tests.as_user(tests.uid('staff'));
select tests.denied('personel pin_attempt çağıramaz', $$select pin_attempt(array['u:z'], array[5])$$);

-- G2
select tests.check('devreden açık görevin kaydını düzeltir', tests.affected($$update cash_handovers set report_path = 'c.jpg' where task_id = '22222222-0000-0000-0000-000000000001'$$), 1);
select tests.check('devreden biten görevin kaydını değiştiremez', tests.affected($$update cash_handovers set report_path = 'd.jpg' where task_id = '22222222-0000-0000-0000-000000000002'$$), 0);
select tests.as_user(tests.uid('supervisor'));
select tests.check('süpervizör biten kaydı düzeltir', tests.affected($$update cash_handovers set report_path = 'e.jpg' where task_id = '22222222-0000-0000-0000-000000000002'$$), 1);
select tests.reset();
select tests.check('fotoğraf yolu değişikliği denetime girer', (select count(*) from audit_log where table_name = 'cash_handovers' and action = 'UPDATE' and details ? 'report_path'), 2);

-- G5
grant select, insert, update on tasks, eb_sessions to authenticated;
select tests.as_user(tests.uid('staff'));
insert into tasks (id, title, created_by, created_at) values ('22222222-0000-0000-0000-000000000003', 'Sahte', tests.uid('admin'), '2000-01-01');
select tests.check('oluşturan oturumdaki kullanıcıdır', (select created_by = tests.uid('staff') and created_at > now() - interval '1 minute' from tasks where id = '22222222-0000-0000-0000-000000000003'), true);
update tasks set status = 'cancelled', cancelled_by = tests.uid('admin') where id = '22222222-0000-0000-0000-000000000003';
select tests.check('iptal eden oturumdaki kullanıcıdır', (select cancelled_by = tests.uid('staff') from tasks where id = '22222222-0000-0000-0000-000000000003'), true);
select tests.reset();
insert into eb_sessions (id, created_by, items) values ('33333333-0000-0000-0000-000000000001', tests.uid('admin'), '[1]');
select tests.as_user(tests.uid('staff'));
update eb_sessions set items = '[]', created_by = tests.uid('staff') where id = '33333333-0000-0000-0000-000000000001';
select tests.check('liste ve oluşturan değişmez', (select items = '[1]'::jsonb and created_by = tests.uid('admin') from eb_sessions), true);

-- G10
select tests.denied('personel truncate edemez', $$truncate eb_sessions$$);
