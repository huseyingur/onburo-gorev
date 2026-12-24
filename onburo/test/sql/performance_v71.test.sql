-- v71: RLS sarmalama davranışı değiştirmez, tekrar çalıştırılabilir; kanal ataması tetikleyicisi planı bozmaz
select tests.reset();
create table task_notes (id serial, task_id uuid, created_at timestamptz default now());
create table tasks (id serial, due_date date, shift text, status text, completed_at timestamptz);
create table staff_plan (id serial, plan_date date);
create table duty_channels (id serial, name text);
create table leave_requests (id serial);
create table notes (owner uuid, body text);
alter table notes enable row level security;
create policy own on notes for select to authenticated using (owner = auth.uid() or my_role() = 'admin');
create policy own_add on notes for insert to authenticated with check (owner = auth.uid());
grant select, insert on notes to authenticated;
create table duty_calls (d1 date, d2 date);
create function apply_channel_assignments(p_from date, p_to date) returns jsonb language sql as
  $$ insert into duty_calls values (p_from, p_to); select '{}'::jsonb $$;
\i supabase/migration_v71.sql
\i supabase/migration_v71.sql

select tests.check('çağrılar (select …) içine alındı', (select count(*) from pg_policies where tablename = 'notes' and coalesce(qual, with_check) like '%( SELECT auth.uid() AS uid)%'), 2);
select tests.check('iç içe sarma oluşmaz', (select count(*) from pg_policies where coalesce(qual, '') || coalesce(with_check, '') like '%SELECT ( SELECT%'), 0);
insert into notes values (tests.uid('staff'), 'a'), (tests.uid('admin'), 'b');
select tests.as_user(tests.uid('staff'));
select tests.check('personel yalnız kendi satırını görür', (select count(*) from notes), 1);
select tests.denied('başkası adına ekleyemez', format($$insert into notes values (%L, 'x')$$, tests.uid('admin')));
select tests.as_user(tests.uid('admin'));
select tests.check('yönetici hepsini görür', (select count(*) from notes), 2);
select tests.reset();

insert into staff_plan (plan_date) select current_date from generate_series(1, 20);
insert into duty_channels (name) values ('x');
set constraints all immediate;
select tests.check('işlem başına tek dağıtım', (select count(*) from duty_calls), 1);
