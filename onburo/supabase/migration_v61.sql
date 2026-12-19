-- v61: "İletişim" kategorisi yalnızca Yönetici ve Manager'a görünür (Süpervizör ve Shift Leader dahil diğerleri göremez).
-- Uygulama sırası: ÖNCE bu SQL, SONRA deploy.
begin;

alter table public.categories add column if not exists admin_only boolean not null default false;

create or replace function public.cat_visible(cat int) returns boolean
language sql stable security definer set search_path = public as $$
  select my_role() is not null and (
    my_role() = 'admin'
    or cat is null
    or not exists (select 1 from categories c where c.id = cat
                   and (c.admin_only or (c.mgr_only and my_role() <> 'supervisor')))) $$;

do $$ declare n int; begin
  update public.categories set mgr_only = true, admin_only = true where name = 'İletişim';
  get diagnostics n = row_count;
  if n = 0 then raise exception '"İletişim" adında kategori bulunamadı. Adı kontrol edin: select id, name from categories;'; end if;
end $$;

commit;
