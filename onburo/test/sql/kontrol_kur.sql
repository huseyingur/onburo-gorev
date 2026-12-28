-- Vardiya kontrolleri SQL testlerinin ortak düzeneği: canlıdaki yetki tablosu + kontrol migration'ları (işlem geri alınır)
select tests.reset();
create table role_permissions (
  user_group text not null constraint role_permissions_user_group_check check (user_group in ('supervisor','receptionist','santralist','rezidans','bellboy','bellcaptain','buggy','trainee')),
  module text not null constraint role_permissions_module_check check (module in ('gorevlerim')),
  can_view boolean not null default false, can_add boolean not null default false,
  can_edit boolean not null default false, can_delete boolean not null default false,
  primary key (user_group, module));
grant select on role_permissions to authenticated;
create function public.has_perm(m text, act text) returns boolean
language sql stable security definer set search_path = public as $$
  select coalesce((
    select p.user_group in ('admin','manager') or coalesce(case act
      when 'view' then r.can_view when 'add' then r.can_add
      when 'edit' then r.can_edit when 'delete' then r.can_delete end, false)
    from profiles p
    left join role_permissions r on r.user_group = p.user_group and r.module = m
    where p.id = auth.uid() and p.active), false)
$$;
grant execute on function has_perm(text,text) to authenticated;
\! bash test/sql/kontrol_hazirla.sh /tmp/kontrol_temel.sql 46 47 69 73
\i /tmp/kontrol_temel.sql
