-- v51: rol yetkileri tüm bölümlerde, veritabanında da uygulanır. v50'den sonra, kodu yayınlamadan ÖNCE bir kez çalıştırın.
-- Sorun olursa: rollback_v51.sql
begin;
alter table public.role_permissions drop constraint role_permissions_module_check;
alter table public.role_permissions add constraint role_permissions_module_check
  check (module in ('gorevlerim','vardiya','vardiya_plani','bilgilendirmeler','gruplar','checkin','devir','operasyon','kort'));

-- Eksik satırlar bugünkü davranışla tamamlanır (var olan ayarlar korunur)
insert into public.role_permissions (user_group, module, can_view, can_add, can_edit, can_delete)
select g, m,
  m <> 'kort' or g in ('supervisor','rezidans'),
  m = 'devir' or (g = 'supervisor' and m in ('vardiya','gruplar','bilgilendirmeler')),
  g = 'supervisor' and m in ('vardiya','gruplar','bilgilendirmeler'),
  m = 'devir' or (g = 'supervisor' and m in ('vardiya','gruplar','bilgilendirmeler'))
from unnest(array['supervisor','receptionist','santralist','rezidans','bellboy','bellcaptain','buggy','trainee']) g
cross join unnest(array['vardiya','vardiya_plani','bilgilendirmeler','gruplar','devir','operasyon','kort']) m
on conflict (user_group, module) do nothing;

-- "restrictive" kurallar var olan kuralları yalnızca daraltır
create policy mod_devir_read on public.handover_notes as restrictive for select to authenticated using (has_perm('devir','view'));
create policy mod_devir_add on public.handover_notes as restrictive for insert to authenticated with check (has_perm('devir','add'));
create policy mod_devir_del on public.handover_notes as restrictive for delete to authenticated using (has_perm('devir','delete'));
create policy mod_bilgi_read on public.announcements as restrictive for select to authenticated using (has_perm('bilgilendirmeler','view'));
create policy mod_bilgi_files on public.announcement_files as restrictive for select to authenticated using (has_perm('bilgilendirmeler','view'));
create policy mod_plan_read on public.staff_plan as restrictive for select to authenticated using ((select my_role()) in ('admin','supervisor') or has_perm('vardiya_plani','view'));
create policy mod_stats_read on public.daily_stats as restrictive for select to authenticated using ((select my_role()) in ('admin','supervisor') or has_perm('vardiya_plani','view'));
create policy mod_groups_read on public.beo_groups as restrictive for select to authenticated using ((select my_role()) in ('admin','supervisor') or has_perm('gruplar','view') or has_perm('operasyon','view'));

-- Vardiya Görevleri kapalıysa kişi yalnızca kendisiyle ilgili görevleri, misafir taleplerini ve (yetkisi varsa) grup görevlerini görür
create function public.task_mine(t uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from task_items i where i.task_id = t and i.assignee = auth.uid())
      or exists (select 1 from cash_handovers h where h.task_id = t and (h.giver = auth.uid() or h.receiver = auth.uid()))
$$;
revoke execute on function public.task_mine(uuid) from public, anon;
grant execute on function public.task_mine(uuid) to authenticated;
create policy mod_tasks_read on public.tasks as restrictive for select to authenticated using (
  (select my_role()) in ('admin','supervisor') or has_perm('vardiya','view') or assignee = auth.uid() or created_by = auth.uid() or task_mine(id)
  or category_id = (select id from categories where name = 'Misafir&Takip')
  or (group_id is not null and has_perm('gruplar','view')));

do $$ declare t text; begin
  foreach t in array array['court_apartments','court_reservations','court_log'] loop
    if to_regclass('public.' || t) is not null then
      execute format('create policy mod_kort on public.%I as restrictive for all to authenticated using (has_perm(''kort'',''view'')) with check (has_perm(''kort'',''view''))', t);
    end if;
  end loop;
end $$;
commit;
