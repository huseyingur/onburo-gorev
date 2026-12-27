-- v73: onay kuralı, Yöneticiye otomatik atama yok, Trace / Takip.
-- Sıra: ÖNCE bu SQL (Supabase SQL Editor), SONRA uygulama yayını. v72'den sonra. Tekrar çalıştırmak zararsızdır.

begin;

-- 1) Onay
create or replace function public.onay_karar(p_tur text, p_id uuid, p_onay boolean, p_not text default '') returns void
language plpgsql security definer set search_path = public as $$
declare v_status text; v_who uuid[]; v_me int;
begin
  if my_role() is null or not has_perm('checkin','view') then raise exception 'Bu işlem için yetkiniz yok.'; end if;
  if p_tur = 'kayit' then
    select status, array[created_by, submitted_by] into v_status, v_who from kb_sessions where id = p_id for update;
    v_who := v_who || array(select distinct created_by from kb_entries where session_id = p_id);
  elsif p_tur = 'eksik' then
    select status, array[created_by, submitted_by] into v_status, v_who from eb_sessions where id = p_id for update;
    v_who := v_who || array(select distinct updated_by from eb_entries where session_id = p_id and updated_by is not null);
  elsif p_tur = 'voucher' then
    select status, array[created_by, submitted_by] into v_status, v_who from checkin_reports where id = p_id for update;
  end if;
  if v_status is distinct from 'bekliyor' then raise exception 'Bu kayıt onay beklemiyor.'; end if;
  v_me := onay_sira(auth.uid());
  -- v73: Shift Leader, Süpervizör, Manager, Yönetici onaylar; kendi kontrolünü yalnızca Yönetici onaylayabilir
  if v_me < 2 then raise exception 'Bu raporu yalnızca Shift Leader, Süpervizör, Manager veya Yönetici onaylayabilir.'; end if;
  if auth.uid() = any(v_who) and not exists (select 1 from profiles where id = auth.uid() and user_group = 'admin') then
    raise exception 'Kendi kontrolünüzü onaylayamazsınız.'; end if;
  if not p_onay and btrim(coalesce(p_not,'')) = '' then raise exception 'Geri gönderme sebebini yazın.'; end if;
  if p_tur = 'kayit' then
    update kb_sessions set status = case when p_onay then 'onaylandi' else 'geri' end,
      decided_by = auth.uid(), decided_at = now(), durum_notu = btrim(coalesce(p_not,'')) where id = p_id;
  elsif p_tur = 'eksik' then
    -- Geri gönderilen oturumda eski doğrulama silinir; düzeltmeden sonra güncel rapor yeniden yüklenir
    update eb_sessions set status = case when p_onay then 'onaylandi' else 'geri' end, guncel = case when p_onay then guncel else null end,
      decided_by = auth.uid(), decided_at = now(), durum_notu = btrim(coalesce(p_not,'')) where id = p_id;
  else
    update checkin_reports set status = case when p_onay then 'onaylandi' else 'geri' end,
      decided_by = auth.uid(), decided_at = now(), durum_notu = btrim(coalesce(p_not,'')) where id = p_id;
  end if;
end $$;

-- 2) Otomatik atama: Yönetici havuza girmez (Manager ve diğerleri aynı)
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
          join profiles pr on pr.id = s.profile_id and pr.active and pr.user_group is distinct from 'admin'   -- v73: Yöneticiye görev atanmaz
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

-- 3) Trace / Takip: kişiye atanmaz, bitiş saati yok, departmanı audience alanında tek değer
insert into public.categories (name) values ('Trace') on conflict (name) do nothing;
alter table public.tasks add column if not exists start_at timestamptz;

create or replace function public.trace_kategori() returns int language sql stable security definer set search_path = public as $$
  select id from categories where name = 'Trace' $$;
revoke execute on function public.trace_kategori() from public, anon;
grant execute on function public.trace_kategori() to authenticated, service_role;

create or replace function public.guard_trace() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if new.category_id is distinct from trace_kategori() then
    if tg_op = 'UPDATE' and old.category_id = trace_kategori() then raise exception 'Takip kaydının kategorisi değiştirilemez.'; end if;
    return new;
  end if;
  if new.assignee is not null then raise exception 'Takip kaydı kişiye atanmaz.'; end if;
  if new.due_at is not null then raise exception 'Takip kaydının bitiş saati olmaz.'; end if;
  if new.template_id is not null or new.group_id is not null or new.kind <> 'normal' then
    raise exception 'Takip kaydı tekrarlayan, grup veya kasa görevi olamaz.'; end if;
  if coalesce(cardinality(new.audience), 0) <> 1 then raise exception 'Takip kaydı için tek departman seçin.'; end if;
  if auth.uid() is not null and coalesce(my_role(), '') not in ('admin','supervisor') and new.audience[1] <> my_team() then
    raise exception 'Yalnızca kendi departmanınız için takip girebilirsiniz.'; end if;
  return new;
end $$;
revoke execute on function public.guard_trace() from public, anon, authenticated;
drop trigger if exists tasks_trace on public.tasks;
create trigger tasks_trace before insert or update on public.tasks for each row execute function public.guard_trace();

-- Takibi yalnızca kendi departmanı görür; Süpervizör, Shift Leader, Manager, Yönetici hepsini görür
drop policy if exists trace_read on public.tasks;
create policy trace_read on public.tasks as restrictive for select to authenticated using (
  category_id is distinct from (select trace_kategori()) or (select my_role()) in ('admin','supervisor') or (select my_team()) = any(audience));
-- Vardiya Görevleri yetkisi olmayan gruplar da departmanının takibini görür
drop policy if exists mod_tasks_read on public.tasks;
create policy mod_tasks_read on public.tasks as restrictive for select to authenticated using (
  (select my_role()) in ('admin','supervisor') or (select has_perm('vardiya','view')) or assignee = (select auth.uid()) or created_by = (select auth.uid())
  or task_mine(id) or category_id = (select trace_kategori()) or (group_id is not null and (select has_perm('gruplar','view'))));

-- Takipler vardiya devrine girmez
create or replace function public.devir_durum(p_date date, p_shift text) returns jsonb
language sql stable security definer set search_path = public as $$
  with son as (  -- vardiyanın bitiş anı
    select (case p_shift when 'A' then p_date + time '16:00' when 'B' then (p_date + 1) + time '00:00' else (p_date + 1) + time '08:00' end)
           at time zone 'Europe/Nicosia' as at
  ), t as (
    select t.*, coalesce(k.name, '') as cat, p.full_name as who
    from tasks t
    left join categories k on k.id = t.category_id
    left join profiles p on p.id = t.assignee
    where t.kind <> 'cash_handover' and not coalesce(k.mgr_only, false)
      and coalesce(k.name, '') <> 'Trace'   -- v73: takipler devre girmez
      and coalesce(k.name, '') !~ '^\s*[iİ][lL][eE][tT][iİ][sşSŞ][iİ][mM]'   -- İletişim kategorisi devre girmez
      and (t.audience is null or 'resepsiyon' = any(t.audience))
      and (t.audience is not null or p.id is null or p.user_group not in ('rezidans','bellboy','bellcaptain','buggy'))
  )
  select jsonb_build_object(
    'checklist', coalesce((select jsonb_agg(jsonb_build_object(
        'id', t.id, 'title', t.title, 'status', t.status, 'who', t.who,
        'done_by', (select full_name from profiles where id = t.completed_by), 'done_at', t.completed_at,
        'cancel_reason', t.cancel_reason,
        'items', coalesce((select jsonb_agg(jsonb_build_object('label', i.label, 'done', i.done) order by i.sort) from task_items i where i.task_id = t.id), '[]'::jsonb)
      ) order by t.title) from t where t.cat = 'Checklist' and t.due_date = p_date and t.shift = p_shift), '[]'::jsonb),
    'tasks', coalesce((select jsonb_agg(jsonb_build_object(
        'id', t.id, 'title', t.title, 'shift', t.shift, 'due_date', t.due_date, 'due_at', t.due_at, 'who', t.who, 'category', t.cat
      ) order by t.due_at nulls last, t.title) from t, son
      where t.cat <> 'Checklist' and t.status = 'open' and ((t.due_date = p_date and t.shift = p_shift) or t.due_date < p_date or t.due_at <= son.at)), '[]'::jsonb),
    'notes', coalesce((select jsonb_agg(jsonb_build_object(
        'id', n.id, 'body', n.body, 'from_shift', n.from_shift, 'author', (select full_name from profiles where id = n.created_by), 'created_at', n.created_at
      ) order by n.created_at) from handover_notes n where n.department = 'resepsiyon' and n.closed_at is null), '[]'::jsonb)
  )
$$;

commit;
