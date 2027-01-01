-- v87: grup görevleri üretilirken (app.group_gen) resepsiyonist alan yasağı atlanır; diğer korumalar kalır
select tests.reset();

create table tasks (
  id uuid primary key default gen_random_uuid(),
  title text not null, description text, category_id int, shift text, assignee uuid,
  due_date date, due_at timestamptz, template_id uuid, kind text not null default 'normal',
  group_id uuid, rule_id uuid, allowed_groups text[] not null default '{}', link text,
  status text not null default 'open'
);
create table task_items (id uuid primary key default gen_random_uuid(), task_id uuid references tasks(id), done boolean not null default false);
create table cash_handovers (task_id uuid);
grant select, insert, update on tasks, task_items, cash_handovers to authenticated;
create function public.can_do(u uuid, g text[]) returns boolean language sql stable as $$ select coalesce(cardinality(g), 0) = 0 $$;

\! bash test/sql/kontrol_hazirla.sh /tmp/v87.sql 87
\i /tmp/v87.sql
create trigger tasks_guard before update on tasks for each row execute function guard_task_update();

insert into tasks (title) values ('Grup A: Karşılama'), ('alt açık');
insert into tasks (title, status) values ('iptal', 'cancelled');
insert into task_items (task_id) select id from tasks where title = 'alt açık';

select tests.as_user(tests.uid('staff'));
select tests.fails('işaret yokken resepsiyonist başlık değiştiremez', $$update tasks set title = 'x' where title = 'Grup A: Karşılama'$$, 'P0001');
select set_config('app.group_gen', '', false);
select tests.fails('boş işaret yasağı kaldırmaz', $$update tasks set title = 'x' where title = 'Grup A: Karşılama'$$, 'P0001');
select set_config('app.group_gen', '1', false);
select tests.check('grup üretiminde başlık güncellenir', tests.affected($$update tasks set title = 'Grup B: Karşılama' where title = 'Grup A: Karşılama'$$), 1);
select tests.fails('grup üretiminde de alt maddesi açık görev tamamlanmaz', $$update tasks set status = 'done' where title = 'alt açık'$$, 'P0001');
select tests.fails('grup üretiminde de iptal edilen görev açılmaz', $$update tasks set status = 'open' where title = 'iptal'$$, 'P0001');
select tests.as_user(tests.uid('inactive'));
select tests.fails('grup üretiminde de pasif hesap reddedilir', $$update tasks set title = 'y' where title = 'Grup B: Karşılama'$$, 'P0001');
select set_config('app.group_gen', '', false);
select tests.reset();
