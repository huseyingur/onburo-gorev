-- v62: "Kort" kullanıcı grubu: yalnızca Kort Rezervasyon sayfasını görür.
-- v61'den sonra, kodu yayınlamadan ÖNCE SQL Editor'de bir kez çalıştırın.
begin;

alter table public.profiles drop constraint profiles_user_group_check;
alter table public.profiles add constraint profiles_user_group_check
  check (user_group in ('admin','manager','supervisor','shift_leader','receptionist','santralist','rezidans','bellboy','bellcaptain','buggy','trainee','gr','kort'));
alter table public.role_permissions drop constraint role_permissions_user_group_check;
alter table public.role_permissions add constraint role_permissions_user_group_check
  check (user_group in ('supervisor','shift_leader','receptionist','santralist','rezidans','bellboy','bellcaptain','buggy','trainee','gr','kort'));

-- Yalnızca Kort Rezervasyon (görüntüleme) açık; diğer her şey kapalı
insert into public.role_permissions (user_group, module, can_view, can_add, can_edit, can_delete)
select 'kort', m, m = 'kort', false, false, false
from unnest(array['vardiya','vardiya_plani','bilgilendirmeler','gruplar','checkin','devir','operasyon','kort','vardiya_kapat','devir_takip']) m
on conflict (user_group, module) do update set can_view = (excluded.module = 'kort');

commit;

-- court_group() ve court_* tabloları yalnızca canlı veritabanında olduğu için bu bölüm schema.sql'e eklenmedi (bkz. v54, v55).
-- court_can() kullanıcının grubunu doğrudan profiles'tan da okur; böylece court_group() nasıl çalışırsa çalışsın "kort" grubu geçer.
begin;
do $do$ begin
  if to_regprocedure('public.court_group()') is not null then
    create or replace function public.court_can() returns boolean
    language sql stable security definer set search_path = public as $$
      select coalesce(court_group() in ('rezidans','santralist','supervisor','shift_leader','manager','admin'), false)
          or coalesce((select user_group from profiles where id = auth.uid() and active) = 'kort', false) $$;
  end if;
end $do$;
commit;
