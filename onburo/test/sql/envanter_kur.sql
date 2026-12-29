-- Envanter SQL testlerinin düzeneği: stub.sql üzerine görev tablolarının ve my_team()'in küçük karşılıkları (işlem geri alınır)
select tests.reset();

create table templates (id uuid primary key default gen_random_uuid(), title text not null default '');
create table tasks (
  id uuid primary key default gen_random_uuid(),
  title text not null,
  due_date date not null,
  status text not null default 'open' check (status in ('open','done','cancelled')),
  korumali boolean not null default false
);
create table task_items (
  id uuid primary key default gen_random_uuid(),
  task_id uuid not null references tasks(id),
  done boolean not null default false
);
grant select, insert, update, delete on templates, tasks, task_items to authenticated;

-- Canlıdaki görev korumalarının yerine: korumalı görev tamamlanamaz
create function public.test_gorev_koruma() returns trigger language plpgsql as $$
begin
  if new.korumali and new.status = 'done' then raise exception 'Bu görevi grubunuz yapamaz; siz tamamlayamazsınız.'; end if;
  return new;
end $$;
create trigger tasks_guard before update on tasks for each row execute function test_gorev_koruma();

-- migration_v45 ile aynı tanım
create function my_team() returns text language sql stable security definer set search_path = public as $$
  select coalesce((
    select case
      when user_group = 'rezidans' then 'rezidans'
      when user_group in ('bellboy','bellcaptain','buggy') then 'bellboy_buggy'
      else 'resepsiyon' end
    from profiles where id = auth.uid()), 'resepsiyon') $$;
revoke execute on function my_team() from public, anon;
grant execute on function my_team() to authenticated, service_role;

insert into profiles (id, full_name, role, user_group) values
  ('aaaaaaaa-0000-0000-0000-000000000006', 'Bellboy Deneme',  'receptionist', 'bellboy'),
  ('aaaaaaaa-0000-0000-0000-000000000007', 'Rezidans Deneme', 'receptionist', 'rezidans'),
  ('aaaaaaaa-0000-0000-0000-000000000008', 'GR Deneme',       'receptionist', 'gr'),
  ('aaaaaaaa-0000-0000-0000-000000000009', 'Kort Deneme',     'receptionist', 'kort');
create function tests.kisi(n int) returns uuid language sql immutable as $$
  select ('aaaaaaaa-0000-0000-0000-00000000000' || n)::uuid $$;
