-- v65: Misafir&Takip kategorisi ve misafir talebi özelliği kaldırıldı. Mevcut görevler Operasyon kategorisine taşınır.
-- Uygulama sırası: ÖNCE bu SQL, SONRA deploy.
begin;

do $$ declare v_old int; v_new int; begin
  select id into v_new from public.categories where name = 'Operasyon';
  if v_new is null then raise exception '"Operasyon" kategorisi bulunamadı; görevler taşınamaz.'; end if;
  select id into v_old from public.categories where name = 'Misafir&Takip';
  if v_old is null then return; end if;
  update public.tasks set category_id = v_new where category_id = v_old;
  update public.templates set category_id = v_new where category_id = v_old;
  update public.task_presets set category_id = v_new where category_id = v_old;
  delete from public.categories where id = v_old;
end $$;

-- v51'in görev okuma kuralından misafir&takip koşulu çıkar
drop policy if exists mod_tasks_read on public.tasks;
create policy mod_tasks_read on public.tasks as restrictive for select to authenticated using (
  (select my_role()) in ('admin','supervisor') or has_perm('vardiya','view') or assignee = auth.uid() or created_by = auth.uid() or task_mine(id)
  or (group_id is not null and has_perm('gruplar','view')));

commit;
