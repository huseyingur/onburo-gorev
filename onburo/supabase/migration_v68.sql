-- ===== v68: İletişim görevleri supervisor, manager ve admin'e otomatik atanmaz (migration_v68.sql ile aynı) =====
-- UYGULAMA SIRASI: yalnızca SQL (Supabase SQL Editor); deploy gerekmez.
-- apply_plan_assignments: İletişim kategorisindeki (ada göre, v56 gibi) görev ve maddeler user_group'u
-- supervisor / manager / admin olan kişiye verilmez. shift_leader etkilenmez. Elle atama engellenmez.
-- Daha önce sistemin bu kişilere verdiği İletişim atamaları bir sonraki çalıştırmada (plan yayını, 07:00 cron
-- ya da "Görevleri şimdi yeniden ata") temizlenir ya da uygun kişiye verilir. Diğer kurallar v67 ile aynıdır.
create or replace function apply_plan_assignments(p_from date default null, p_to date default null) returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  cfg assign_settings%rowtype;
  v_now timestamp := now() at time zone 'Europe/Nicosia';
  v_day date; pool jsonb; work jsonb; loads jsonb; tgt jsonb;
  r record; v_pick uuid; v_new uuid; v_key text; v_uid text;
  n_days int := 0; n_tasks int := 0; n_items int := 0; n_kept int := 0; n_cleared int := 0; n_none int := 0;
begin
  if auth.uid() is not null and coalesce(my_role(), '') not in ('admin', 'supervisor') then
    raise exception 'Bu işlem için yetkiniz yok.';
  end if;
  select * into cfg from assign_settings where id = 1;
  if not found or not cfg.enabled then return jsonb_build_object('enabled', false); end if;

  p_from := coalesce(p_from, ((v_now - interval '8 hours'))::date);
  p_to := coalesce(p_to, v_now::date);
  if p_to < p_from or p_to - p_from > 14 then raise exception 'Tarih aralığı geçersiz.'; end if;

  perform pg_advisory_xact_lock(hashtext('apply_plan_assignments'));
  perform set_config('app.auto_assign', '1', true);

  for v_day in select g::date from generate_series(p_from::timestamp, p_to::timestamp, interval '1 day') g loop
    n_days := n_days + 1;

    -- 1) O gün çalışan kişiler ve en çok örtüştükleri vardiya
    select coalesce(jsonb_agg(jsonb_build_object('uid', pk.uid, 'shift', pk.shift, 'grp', pk.grp, 'role', pk.role, 'ord', pk.sort_order, 's_at', pk.s_at)), '[]'::jsonb)
      into pool
    from (
      select distinct on (ov.staff_id) ov.staff_id, ov.uid, ov.sort_order, ov.role, ov.grp, ov.shift, ov.s_at
      from (
        select iv.staff_id, iv.uid, iv.sort_order, iv.role, iv.grp, iv.s_at, w.code as shift,
               extract(epoch from least(iv.e_at, (v_day + w.end_offset) + w.end_time)
                                - greatest(iv.s_at, (v_day + w.start_offset) + w.start_time)) as secs
        from (
          select s.id as staff_id, s.profile_id as uid, s.sort_order, pr.role,
                 pr.user_group as grp,
                 (v_day + a.start_offset) + a.start_time as s_at,
                 (v_day + b.end_offset) + b.end_time as e_at
          from staff_plan sp
          join staff s on s.id = sp.staff_id and s.active and s.profile_id is not null and s.department = any (cfg.departments)
          join profiles pr on pr.id = s.profile_id and pr.active
          join shift_types a on a.code = sp.start_code
          join shift_types b on b.code = sp.end_code
          where sp.plan_date = v_day and sp.absence_code is null
            and not exists (select 1 from leave_requests lr   -- v67: onaylı izinli kişi havuza girmez (plan satırı yazılmaz)
                            where lr.status = 'approved' and v_day between lr.date_from and lr.date_to
                              and (lr.staff_id = s.id or (lr.staff_id is null and lr.user_id = s.profile_id)))
        ) iv
        cross join shift_types w
        where w.code in ('A', 'B', 'C')
      ) ov
      where ov.secs > 0
      order by ov.staff_id, ov.secs desc, ov.shift
    ) pk;

    -- 2) İşlenecek görevler ve maddeler (zor olandan kolaya, süreye göre sıralı)
    select coalesce(jsonb_agg(to_jsonb(z) order by z.ord), '[]'::jsonb)
      into work
    from (
      select w.*, (row_number() over (order by coalesce(cardinality(w.grps), 99), w.due_at nulls last, w.title, w.kind, w.sort, w.id))::int as ord
      from (
        select 't' as kind, x.id, x.shift, x.allowed_groups as grps, coalesce(k.mgr_only, false) as mgr_only,
               coalesce(k.name ~ '^\s*[iİ][lL][eE][tT][iİ][sşSŞ][iİ][mM]', false) as contact,
               x.assignee, x.auto_assigned as auto, x.due_at, x.title, 0 as sort
        from tasks x
        join shift_types sh on sh.code = x.shift
        left join categories k on k.id = x.category_id
        where x.due_date = v_day and x.status = 'open' and x.template_id is not null and x.group_id is null
          and (v_day + sh.end_offset) + sh.end_time > v_now
        union all
        select 'i', i.id, x.shift, x.allowed_groups, coalesce(k.mgr_only, false), coalesce(k.name ~ '^\s*[iİ][lL][eE][tT][iİ][sşSŞ][iİ][mM]', false), i.assignee, i.auto_assigned, x.due_at, x.title, i.sort
        from task_items i
        join tasks x on x.id = i.task_id
        join shift_types sh on sh.code = x.shift
        left join categories k on k.id = x.category_id
        where x.due_date = v_day and x.status = 'open' and x.template_id is not null and x.group_id is null
          and not i.done and (v_day + sh.end_offset) + sh.end_time > v_now
      ) w
    ) z;

    -- 3) O günkü mevcut yük: iptal edilmemiş tüm atanmış görevler ve maddeler (elle atananlar ve tamamlananlar dahil)
    select coalesce(jsonb_object_agg(l.uid::text, l.n), '{}'::jsonb)
      into loads
    from (
      select u.uid, count(*) as n
      from (
        select x.assignee as uid from tasks x
        where x.due_date = v_day and x.status <> 'cancelled' and x.assignee is not null
        union all
        select i.assignee from task_items i join tasks x on x.id = i.task_id
        where x.due_date = v_day and x.status <> 'cancelled' and i.assignee is not null
      ) u
      group by u.uid
    ) l;

    tgt := '{}'::jsonb;

    -- 4) Sistemin önceki ataması hâlâ geçerliyse kalır; geçersizse yük düşer ve yeniden seçilecek
    for r in select q.kind, q.id, q.shift, q.grps, q.mgr_only, q.contact, q.assignee, q.due_at
             from jsonb_to_recordset(work) as q(kind text, id uuid, shift text, grps text[], mgr_only boolean, contact boolean, assignee uuid, auto boolean, due_at timestamptz)
             where q.auto and q.assignee is not null loop
      if exists (select 1 from jsonb_to_recordset(pool) as c(uid uuid, shift text, grp text, role text, ord int, s_at timestamp)
                 where c.uid = r.assignee and c.shift = r.shift and group_ok(c.grp, c.role, r.grps) and not (r.mgr_only and c.role = 'receptionist')
                 and not (r.contact and c.grp in ('supervisor', 'manager', 'admin'))   -- v68: İletişim görevi yönetime atanmaz
                 and (r.due_at is null or (c.s_at at time zone 'Europe/Nicosia') < r.due_at)) then
        tgt := tgt || jsonb_build_object(r.kind || ':' || r.id::text, r.assignee);
      else
        v_uid := r.assignee::text;
        loads := jsonb_set(loads, array[v_uid], to_jsonb(greatest(coalesce((loads ->> v_uid)::int, 0) - 1, 0)), true);
      end if;
    end loop;

    -- 5) Atanmamış (ya da yeniden seçilecek) her satır için en az yüklü uygun kişi
    for r in select q.kind, q.id, q.shift, q.grps, q.mgr_only, q.contact, q.due_at
             from jsonb_to_recordset(work) as q(kind text, id uuid, shift text, grps text[], mgr_only boolean, contact boolean, assignee uuid, auto boolean, ord int, due_at timestamptz)
             where (q.assignee is null or q.auto)
             order by q.ord loop
      v_key := r.kind || ':' || r.id::text;
      if tgt ? v_key then continue; end if;
      v_pick := null;
      select c.uid into v_pick
      from jsonb_to_recordset(pool) as c(uid uuid, shift text, grp text, role text, ord int, s_at timestamp)
      where c.shift = r.shift and group_ok(c.grp, c.role, r.grps) and not (r.mgr_only and c.role = 'receptionist')
        and not (r.contact and c.grp in ('supervisor', 'manager', 'admin'))   -- v68
        and (r.due_at is null or (c.s_at at time zone 'Europe/Nicosia') < r.due_at)
      order by coalesce((loads ->> c.uid::text)::int, 0), c.ord, c.uid
      limit 1;
      tgt := tgt || jsonb_build_object(v_key, v_pick);
      if v_pick is not null then
        v_uid := v_pick::text;
        loads := jsonb_set(loads, array[v_uid], to_jsonb(coalesce((loads ->> v_uid)::int, 0) + 1), true);
      end if;
    end loop;

    -- 6) Yalnızca değişenler yazılır
    for r in select q.kind, q.id, q.assignee, q.auto
             from jsonb_to_recordset(work) as q(kind text, id uuid, assignee uuid, auto boolean)
             where tgt ? (q.kind || ':' || q.id::text) loop
      v_new := (tgt ->> (r.kind || ':' || r.id::text))::uuid;
      if v_new is null then
        if r.auto then
          if r.kind = 't' then update tasks set assignee = null, auto_assigned = false where id = r.id;
          else update task_items set assignee = null, auto_assigned = false where id = r.id; end if;
          n_cleared := n_cleared + 1;
        else
          n_none := n_none + 1;
        end if;
      elsif r.auto and r.assignee = v_new then
        n_kept := n_kept + 1;
      else
        if r.kind = 't' then
          update tasks set assignee = v_new, auto_assigned = true where id = r.id;
          n_tasks := n_tasks + 1;
        else
          update task_items set assignee = v_new, auto_assigned = true where id = r.id;
          n_items := n_items + 1;
        end if;
      end if;
    end loop;
  end loop;

  perform set_config('app.auto_assign', '', true);
  return jsonb_build_object('enabled', true, 'days', n_days, 'tasks', n_tasks, 'items', n_items,
                            'kept', n_kept, 'cleared', n_cleared, 'unassigned', n_none);
end $$;

-- Doğrulama (yalnızca okur): İletişim görevlerinde otomatik atanmış yönetici kalmadı mı? Sonuç 0 satır olmalı.
-- select t.id, t.due_date, p.full_name, p.user_group from tasks t join categories k on k.id = t.category_id
--   join profiles p on p.id = t.assignee
--  where t.auto_assigned and t.status = 'open' and k.name ~ '^\s*[iİ][lL][eE][tT][iİ][sşSŞ][iİ][mM]' and p.user_group in ('supervisor','manager','admin');

