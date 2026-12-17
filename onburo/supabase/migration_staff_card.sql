-- Personel kartı: kişisel veriler staff tablosunda DEĞİL, yalnızca admin rolüne açık bu tabloda tutulur.
-- (Rol 'admin' olan hem 'admin' hem 'manager' kullanıcı gruplarını kapsar; supervisor göremez.)
create table staff_private (
  staff_id uuid primary key references staff(id) on delete cascade,
  phone text, email text, housing text, birth_date date, notes text,
  updated_by uuid, updated_at timestamptz not null default now()
);
alter table staff_private enable row level security;
grant select, insert, update, delete on staff_private to authenticated;
create policy staff_private_admin on staff_private for all to authenticated
  using (my_role() = 'admin') with check (my_role() = 'admin');

create function staff_private_touch() returns trigger language plpgsql as $$
begin new.updated_at := now(); new.updated_by := auth.uid(); return new; end $$;
create trigger staff_private_touch before insert or update on staff_private
  for each row execute function staff_private_touch();
