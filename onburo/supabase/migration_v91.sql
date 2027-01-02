-- v91: elle açılan ve "Atanmamış" bırakılan yeni görev, vardiya planındaki uygun kişiye atanır (assign_new_task).
-- UYGULAMA SIRASI: kodu yayınlamadan ÖNCE çalıştırın. Yeni tablo yok; mevcut görevlere dokunmaz. İki kez çalıştırılabilir.
-- Havuz kuralları apply_plan_assignments (v73) ile aynıdır; ikisini birlikte güncelleyin.
-- Atama yalnızca görev açılırken bir kez yapılır: plan sonradan değişirse ya da yayınlanırsa bu görevler yeniden dağıtılmaz.
-- Ek kural: görevin departmanı (audience) seçiliyse yalnızca o departmandan kişi seçilir.
begin;

create or replace function public.assign_new_task(p_task uuid) returns uuid
language plpgsql security definer set search_path = public as $$
declare
  cfg assign_settings%rowtype;
  t tasks%rowtype;
  v_mgr boolean; v_contact boolean; v_trace boolean; v_end timestamp; v_pick uuid;
  v_now timestamp := now() at time zone 'Europe/Nicosia';
begin
  if auth.uid() is null or my_role() is null then raise exception 'Bu işlem için yetkiniz yok.'; end if;
  perform pg_advisory_xact_lock(hashtext('apply_plan_assignments'));

  select * into t from tasks where id = p_task for update;
  if not found then return null; end if;
  -- yalnızca çağıranın az önce açtığı görev: eski ya da elle "Atanmamış" yapılan görevler bu yolla dağıtılamaz
  if t.created_by is distinct from auth.uid() then raise exception 'Bu işlem için yetkiniz yok.'; end if;
  if t.created_at < now() - interval '5 minutes' then return null; end if;

  select * into cfg from assign_settings where id = 1;
  if not found or not cfg.enabled then return null; end if;

  -- yalnızca elle açılmış, açık, sahipsiz, alt maddesiz görev
  if t.status <> 'open' or t.assignee is not null or t.kind <> 'normal'
     or t.template_id is not null or t.group_id is not null or t.rule_id is not null
     or exists (select 1 from task_items i where i.task_id = t.id) then
    return null;
  end if;

  select coalesce(k.mgr_only, false), coalesce(k.name ~ '^\s*[iİ][lL][eE][tT][iİ][sşSŞ][iİ][mM]', false), coalesce(k.name = 'Trace', false)
    into v_mgr, v_contact, v_trace
  from (select 1) x left join categories k on k.id = t.category_id;
  if v_trace then return null; end if;

  select (t.due_date + sh.end_offset) + sh.end_time into v_end from shift_types sh where sh.code = t.shift;
  if v_end is null or v_end <= v_now then return null; end if;

  select c.uid into v_pick
  from (
    select distinct on (ov.staff_id) ov.staff_id, ov.uid, ov.sort_order, ov.role, ov.grp, ov.shift, ov.s_at
    from (
      select iv.staff_id, iv.uid, iv.sort_order, iv.role, iv.grp, iv.s_at, w.code as shift,
             extract(epoch from least(iv.e_at, (t.due_date + w.end_offset) + w.end_time)
                              - greatest(iv.s_at, (t.due_date + w.start_offset) + w.start_time)) as secs
      from (
        select s.id as staff_id, s.profile_id as uid, s.sort_order, pr.role, pr.user_group as grp,
               (t.due_date + a.start_offset) + a.start_time as s_at,
               (t.due_date + b.end_offset) + b.end_time as e_at
        from staff_plan sp
        join staff s on s.id = sp.staff_id and s.active and s.profile_id is not null and s.department = any (cfg.departments)
        join profiles pr on pr.id = s.profile_id and pr.active and pr.user_group is distinct from 'admin'
        join shift_types a on a.code = sp.start_code
        join shift_types b on b.code = sp.end_code
        where sp.plan_date = t.due_date and sp.absence_code is null
          and not exists (select 1 from leave_requests lr
                          where lr.status = 'approved' and t.due_date between lr.date_from and lr.date_to
                            and (lr.staff_id = s.id or (lr.staff_id is null and lr.user_id = s.profile_id)))
      ) iv
      cross join shift_types w
      where w.code in ('A', 'B', 'C')
    ) ov
    where ov.secs > 0
    order by ov.staff_id, ov.secs desc, ov.shift
  ) c
  where c.shift = t.shift
    and group_ok(c.grp, c.role, t.allowed_groups)
    and not (v_mgr and c.role = 'receptionist')
    and not (v_contact and c.grp in ('supervisor', 'manager', 'admin'))
    and (t.due_at is null or (c.s_at at time zone 'Europe/Nicosia') < t.due_at)
    and (coalesce(cardinality(t.audience), 0) = 0 or t.audience && array[case
          when c.grp in ('receptionist', 'santralist', 'trainee', 'shift_leader') then 'resepsiyon'
          when c.grp in ('bellboy', 'bellcaptain', 'buggy') then 'bellboy_buggy'
          when c.grp = 'rezidans' then 'rezidans' end])
  order by (select count(*) from tasks x where x.due_date = t.due_date and x.status <> 'cancelled' and x.assignee = c.uid)
         + (select count(*) from task_items i join tasks x on x.id = i.task_id
            where x.due_date = t.due_date and x.status <> 'cancelled' and i.assignee = c.uid),
           c.sort_order, c.uid
  limit 1;
  if v_pick is null then return null; end if;

  perform set_config('app.auto_assign', '1', true);
  -- guard_task_update resepsiyonistin atama yapmasını engeller; buradaki tek yazma atama olduğu için
  -- grup üretimindeki işaret (v87) yalnızca bu güncelleme süresince kullanılır
  perform set_config('app.group_gen', '1', true);
  update tasks set assignee = v_pick, auto_assigned = true where id = t.id;
  perform set_config('app.group_gen', '', true);
  perform set_config('app.auto_assign', '', true);
  return v_pick;
end $$;
revoke execute on function public.assign_new_task(uuid) from public, anon;
grant execute on function public.assign_new_task(uuid) to authenticated, service_role;

commit;
