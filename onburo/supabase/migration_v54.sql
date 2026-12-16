-- v54: Santralist grubuna Kort Rezervasyon yetkisi. Önce bu SQL'i SQL Editor'de çalıştırın, sonra kodu yayınlayın.
-- (Canlı Supabase'de zaten uygulandıysa tekrar çalıştırmak zararsızdır: idempotent.)
-- Not: court_* tabloları ve court_group() bu repoda yok (yalnızca canlı veritabanında); bu yüzden schema.sql'e eklenmedi.
begin;

-- court_save / court_set_status / court_delete bu fonksiyonla yetki denetler
create or replace function public.court_can()
returns boolean
language sql
stable security definer
set search_path to 'public'
as $function$
  select coalesce(court_group() in ('rezidans','santralist','supervisor','manager','admin'), false)
$function$;

-- v51'in mod_kort (restrictive) politikası has_perm('kort','view') ister: Rezidans gibi yalnızca görüntüleme
insert into public.role_permissions (user_group, module, can_view, can_add, can_edit, can_delete)
values ('santralist', 'kort', true, false, false, false)
on conflict (user_group, module) do update set can_view = true;

commit;
