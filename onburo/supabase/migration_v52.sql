-- v52: GR kullanıcı grubu. v51'den sonra, kodu yayınlamadan ÖNCE SQL Editor'de bir kez çalıştırın.
begin;
alter table public.profiles drop constraint profiles_user_group_check;
alter table public.profiles add constraint profiles_user_group_check
  check (user_group in ('admin','manager','supervisor','receptionist','santralist','rezidans','bellboy','bellcaptain','buggy','trainee','gr'));
alter table public.role_permissions drop constraint role_permissions_user_group_check;
alter table public.role_permissions add constraint role_permissions_user_group_check
  check (user_group in ('supervisor','receptionist','santralist','rezidans','bellboy','bellcaptain','buggy','trainee','gr'));

-- GR: Haftalık Operasyon, Grup Operasyonları ve Duyuru Merkezi (yalnızca görüntüleme)
insert into public.role_permissions (user_group, module, can_view, can_add, can_edit, can_delete)
select 'gr', m, m in ('operasyon','gruplar','bilgilendirmeler'), false, false, false
from unnest(array['vardiya','vardiya_plani','bilgilendirmeler','gruplar','checkin','devir','operasyon','kort']) m;
commit;
