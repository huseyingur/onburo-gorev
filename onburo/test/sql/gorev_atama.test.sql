-- v91: assign_new_task. Küçük tablolar + schema.sql'deki gerçek görev korumaları (işlem geri alınır)
select tests.reset();

create table categories (id int primary key, name text, mgr_only boolean not null default false);
create table shift_types (code text primary key, start_offset int, start_time time, end_offset int, end_time time);
create table staff (id uuid primary key default gen_random_uuid(), profile_id uuid, department text, active boolean not null default true, sort_order int);
create table staff_plan (staff_id uuid, plan_date date, start_code text, end_code text, absence_code text);
create table leave_requests (staff_id uuid, user_id uuid, date_from date, date_to date, status text);
create table assign_settings (id int primary key, enabled boolean, departments text[]);
create table tasks (
  id uuid primary key default gen_random_uuid(), title text not null, description text, category_id int, shift text,
  assignee uuid, auto_assigned boolean not null default false, due_date date, due_at timestamptz, template_id uuid,
  kind text not null default 'normal', group_id uuid, rule_id uuid, allowed_groups text[], audience text[], link text,
  status text not null default 'open', created_by uuid default auth.uid(), created_at timestamptz not null default now(), completed_by uuid, completed_at timestamptz
);
create table task_items (id uuid primary key default gen_random_uuid(), task_id uuid references tasks(id), assignee uuid, done boolean not null default false);
create table cash_handovers (task_id uuid, giver uuid, receiver uuid);
grant select, insert, update on tasks, task_items, cash_handovers to authenticated;
create function public.can_do(u uuid, g text[]) returns boolean language sql stable as $$ select true $$;

-- schema.sql'deki SON tanımlar
\! for f in group_ok flag_auto_assign guard_task_update guard_task_others; do awk -v f="$f" 'tolower($0) ~ ("^create (or replace )?function (public\\.)?" f "\\(") { b=""; on=1 } on { b = b $0 "\n"; if ($0 ~ /end \$\$;|\) \$\$;/) { on=0; last=b } } END { printf "%s", last }' supabase/schema.sql; done > /tmp/v91_defs.sql; sed -n '/^begin;/,/^commit;/p' supabase/migration_v91.sql | sed '1d;$d' > /tmp/v91.sql
\i /tmp/v91_defs.sql
\i /tmp/v91.sql
create trigger tasks_flag_auto before insert or update on tasks for each row execute function flag_auto_assign();
create trigger tasks_guard before update on tasks for each row execute function guard_task_update();
create trigger tasks_guard_others before update on tasks for each row execute function guard_task_others();

insert into profiles (id, full_name, role, user_group) values
  ('aaaaaaaa-0000-0000-0000-000000000006', 'Bellboy Deneme', 'receptionist', 'bellboy');
insert into shift_types values ('A', 0, '08:00', 0, '16:00'), ('B', 0, '16:00', 1, '00:00'), ('C', 1, '00:00', 1, '08:00');
insert into categories values (1, 'Operasyon', false), (2, 'Yönetim', true);
insert into assign_settings values (1, true, array['Resepsiyon']);
insert into staff (profile_id, department, sort_order) values
  (tests.uid('staff'), 'Resepsiyon', 1), ('aaaaaaaa-0000-0000-0000-000000000006', 'Resepsiyon', 2), (tests.uid('admin'), 'Resepsiyon', 0);
-- yarın herkes A vardiyasında
insert into staff_plan select id, current_date + 1, 'A', 'A', null from staff;

create function public.yeni(baslik text, aud text[] default null, kat int default 1, vardiya text default 'A') returns uuid language sql as $$
  insert into tasks (title, category_id, shift, due_date, audience) values (baslik, kat, vardiya, current_date + 1, aud) returning id $$;

select tests.as_user(tests.uid('staff'));
select tests.check('resepsiyonistin açtığı görev kendi departmanından birine atanır',
  assign_new_task(yeni('r1', array['resepsiyon']))::text, tests.uid('staff')::text);
select tests.check('atama otomatik olarak işaretlenir', (select auto_assigned from tasks where title = 'r1'), true);
select tests.check('departman bellboy ise bellboy seçilir (daha yüklü olmasa da)',
  assign_new_task(yeni('b1', array['bellboy_buggy']))::text, 'aaaaaaaa-0000-0000-0000-000000000006');
select tests.check('departman yoksa en az yüklü kişi, yönetici asla', assign_new_task(yeni('h1'))::text, tests.uid('staff')::text);
select tests.check('sonraki görev diğer kişiye', assign_new_task(yeni('h2'))::text, 'aaaaaaaa-0000-0000-0000-000000000006');
select tests.check('yönetim kategorisi resepsiyoniste atanmaz', assign_new_task(yeni('y1', null, 2)) is null, true);
select tests.check('vardiyada planlı kimse yoksa boş kalır', assign_new_task(yeni('n1', null, 1, 'B')) is null, true);
select tests.check('departmanda kimse yoksa boş kalır', assign_new_task(yeni('z1', array['rezidans'])) is null, true);
select tests.check('atanmış görev yeniden atanmaz', assign_new_task((select id from tasks where title = 'r1')) is null, true);
select tests.fails('atama sonrası resepsiyonist yasağı sürer', $$update tasks set title = 'x' where title = 'r1'$$, 'P0001');

select tests.reset();
insert into tasks (title, category_id, shift, due_date, created_by) values ('baska', 1, 'A', current_date + 1, tests.uid('supervisor'));
select tests.as_user(tests.uid('staff'));
select tests.fails('resepsiyonist başkasının görevini atayamaz', $$select assign_new_task((select id from tasks where title = 'baska'))$$, 'P0001');
select tests.reset();
insert into tasks (title, category_id, shift, due_date, created_by, created_at) values ('eski', 1, 'A', current_date + 1, tests.uid('supervisor'), now() - interval '1 hour');
select tests.as_user(tests.uid('supervisor'));
select tests.check('eski görev dağıtılmaz', assign_new_task((select id from tasks where title = 'eski')) is null, true);
select tests.check('yeni görevini açan süpervizör atayabilir', assign_new_task((select id from tasks where title = 'baska')) is not null, true);
select tests.reset();
update tasks set assignee = null where title = 'baska';
update assign_settings set enabled = false;
select tests.as_user(tests.uid('supervisor'));
select tests.check('ayar kapalıyken atama yapılmaz', assign_new_task((select id from tasks where title = 'baska')) is null, true);
