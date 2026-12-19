-- v64: Görev yapabilecek gruplar: yönetim rolleri de seçilebilir; Trainee, GR ve Kort'a görev atanmaz. v63'ten sonra, kodu yayınlamadan ÖNCE bir kez çalıştırın.
begin;
-- 1) Kural: liste boşsa trainee/gr/kort dışındaki herkes; doluysa yalnızca listedeki gruplar (yönetim rolleri için istisna yok)
create or replace function group_ok(p_group text, p_role text, p_groups text[]) returns boolean language sql immutable as $$
  select p_group not in ('trainee','gr','kort')
     and (coalesce(cardinality(p_groups), 0) = 0 or p_group = any (p_groups)) $$;

-- 2) Trainee, GR ve Kort kullanıcılarına atanmış açık görev ve şablon atamaları kalkar
update public.tasks set assignee = null where status = 'open' and assignee in (select id from public.profiles where user_group in ('trainee','gr','kort'));
update public.task_items set assignee = null where not done and assignee in (select id from public.profiles where user_group in ('trainee','gr','kort'));
update public.templates set assignee = null where assignee in (select id from public.profiles where user_group in ('trainee','gr','kort'));
update public.template_items set assignee = null where assignee in (select id from public.profiles where user_group in ('trainee','gr','kort'));
update public.task_presets set assignee = null where assignee in (select id from public.profiles where user_group in ('trainee','gr','kort'));

-- 3) Listelere yönetim rolleri de girebilir
do $$ declare r record; begin
  for r in select conrelid::regclass as t, conname from pg_constraint
           where contype = 'c' and conrelid in ('public.tasks'::regclass, 'public.templates'::regclass, 'public.task_presets'::regclass)
             and pg_get_constraintdef(oid) like '%allowed_groups%' loop
    execute format('alter table %s drop constraint %I', r.t, r.conname);
  end loop;
end $$;
alter table public.tasks add constraint tasks_allowed_groups_check
  check (allowed_groups is null or (cardinality(allowed_groups) > 0 and allowed_groups <@ array['admin','manager','supervisor','shift_leader','receptionist','santralist','rezidans','bellboy','bellcaptain','buggy','trainee','gr']));
alter table public.templates add constraint templates_allowed_groups_check
  check (allowed_groups is null or (cardinality(allowed_groups) > 0 and allowed_groups <@ array['admin','manager','supervisor','shift_leader','receptionist','santralist','rezidans','bellboy','bellcaptain','buggy','trainee','gr']));
alter table public.task_presets add constraint task_presets_allowed_groups_check
  check (allowed_groups is null or (cardinality(allowed_groups) > 0 and allowed_groups <@ array['admin','manager','supervisor','shift_leader','receptionist','santralist','rezidans','bellboy','bellcaptain','buggy','trainee','gr']));

-- 4) Mevcut listelerde bugüne kadar "her zaman yapabilen" yönetim rolleri açıkça eklenir (davranış değişmesin)
update public.tasks set allowed_groups = (select array_agg(distinct x) from unnest(allowed_groups || array['admin','manager','supervisor','shift_leader']) x)
  where allowed_groups is not null and status = 'open';
update public.templates set allowed_groups = (select array_agg(distinct x) from unnest(allowed_groups || array['admin','manager','supervisor','shift_leader']) x) where allowed_groups is not null;
update public.task_presets set allowed_groups = (select array_agg(distinct x) from unnest(allowed_groups || array['admin','manager','supervisor','shift_leader']) x) where allowed_groups is not null;

-- 5) Görevler Trainee, GR ve Kort için kapalı: Vardiya Görevleri sayfası kapanır (Rol yetkileri'nden geri açılabilir)
update public.role_permissions set can_view = false, can_add = false, can_edit = false, can_delete = false
  where user_group in ('trainee','gr','kort') and module = 'vardiya';
commit;
