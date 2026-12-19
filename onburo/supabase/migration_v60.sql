-- v60: Görev derecesi ve rol gücü kaldırıldı. Yerine görev başına "hangi kullanıcı grupları yapabilir" seçimi gelir.
--      allowed_groups boş (null) = herkes yapabilir. Yönetici, Manager, Süpervizör ve Shift Leader her zaman yapabilir.
--      Eski derecelerin hepsi "herkes" olur. level ve profiles.power sütunları şimdilik duruyor, hiçbir kural onları kullanmaz
--      (doğrulamadan sonra bir sonraki sürümde silinir). Ekip (audience) seçimi ayrı kalır: yalnızca görünürlüğü belirler.
-- Uygulama sırası: ÖNCE bu SQL, SONRA deploy (yeni arayüz allowed_groups sütununu bekler).

begin;

alter table tasks add column allowed_groups text[]
  check (allowed_groups is null or (cardinality(allowed_groups) > 0 and allowed_groups <@ array['receptionist','santralist','rezidans','bellboy','bellcaptain','buggy','trainee','gr']));
alter table templates add column allowed_groups text[]
  check (allowed_groups is null or (cardinality(allowed_groups) > 0 and allowed_groups <@ array['receptionist','santralist','rezidans','bellboy','bellcaptain','buggy','trainee','gr']));
alter table task_presets add column allowed_groups text[]
  check (allowed_groups is null or (cardinality(allowed_groups) > 0 and allowed_groups <@ array['receptionist','santralist','rezidans','bellboy','bellcaptain','buggy','trainee','gr']));

-- Bir grup, görevin izin verilen gruplarında mı? Boş liste = herkes; admin ve supervisor rolleri (Manager, Shift Leader dahil) hep uygun.
create function group_ok(p_group text, p_role text, p_groups text[]) returns boolean language sql immutable as $$
  select coalesce(cardinality(p_groups), 0) = 0 or p_role in ('admin', 'supervisor') or p_group = any (p_groups) $$;
revoke execute on function group_ok(text, text, text[]) from public, anon, authenticated;

create function can_do(uid uuid, p_groups text[]) returns boolean language sql stable security definer set search_path = public as $$
  select coalesce((select group_ok(user_group, role, p_groups) from profiles where id = uid), false) $$;
revoke execute on function can_do(uuid, text[]) from public, anon, authenticated;

-- Atama kontrolü. Sistem (auth.uid() boş, ör. cron) uygun olmayan atamayı hata yerine atamasız bırakır.
create or replace function check_task_assignee() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if new.assignee is not null and (tg_op = 'INSERT' or new.assignee is distinct from old.assignee or new.allowed_groups is distinct from old.allowed_groups)
     and not can_do(new.assignee, new.allowed_groups) then
    if auth.uid() is null then new.assignee := null;
    else raise exception 'Bu görevi seçilen kullanıcının grubu yapamaz; ona atanamaz.';
    end if;
  end if;
  return new;
end $$;
drop trigger tasks_check_assignee on tasks;
create trigger tasks_check_assignee before insert or update of assignee, allowed_groups on tasks for each row execute function check_task_assignee();

create or replace function check_item_assignee() returns trigger language plpgsql security definer set search_path = public as $$
declare grp text[];
begin
  if new.assignee is not null and (tg_op = 'INSERT' or new.assignee is distinct from old.assignee) then
    select allowed_groups into grp from tasks where id = new.task_id;
    if not can_do(new.assignee, grp) then
      if auth.uid() is null then new.assignee := null;
      else raise exception 'Bu görevi seçilen kullanıcının grubu yapamaz; maddeye atanamaz.';
      end if;
    end if;
  end if;
  return new;
end $$;

create or replace function check_template_assignee() returns trigger language plpgsql security definer set search_path = public as $$
declare grp text[];
begin
  if new.assignee is null then return new; end if;
  if tg_table_name = 'template_items' then
    if tg_op = 'UPDATE' and new.assignee is not distinct from old.assignee then return new; end if;
    select allowed_groups into grp from templates where id = new.template_id;
  else
    if tg_op = 'UPDATE' and new.assignee is not distinct from old.assignee and new.allowed_groups is not distinct from old.allowed_groups then return new; end if;
    grp := new.allowed_groups;
  end if;
  if not can_do(new.assignee, grp) then
    raise exception 'Bu görevi seçilen kullanıcının grubu yapamaz; ona atanamaz.';
  end if;
  return new;
end $$;
drop trigger templates_check_assignee on templates;
create trigger templates_check_assignee before insert or update of assignee, allowed_groups on templates for each row execute function check_template_assignee();
drop trigger presets_check_assignee on task_presets;
create trigger presets_check_assignee before insert or update of assignee, allowed_groups on task_presets for each row execute function check_template_assignee();

create or replace function copy_template_items() returns trigger language plpgsql security definer set search_path = public as $$
begin
  insert into task_items(task_id, label, assignee, sort)
    select new.id, label, case when assignee is not null and can_do(assignee, new.allowed_groups) then assignee end, sort
    from template_items where template_id = new.template_id;
  return new;
end $$;

-- Tamamlama korumaları: grup kontrolü (derece kontrolü kalktı)
create or replace function public.guard_task_update() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is not null and my_role() is null then raise exception 'Hesap pasif.'; end if;
  if my_role() = 'receptionist' then
    if new.title is distinct from old.title or new.description is distinct from old.description
       or new.category_id is distinct from old.category_id or new.shift is distinct from old.shift
       or new.assignee is distinct from old.assignee or new.due_date is distinct from old.due_date
       or new.due_at is distinct from old.due_at or new.template_id is distinct from old.template_id
       or new.kind is distinct from old.kind or new.group_id is distinct from old.group_id
       or new.rule_id is distinct from old.rule_id or new.allowed_groups is distinct from old.allowed_groups then
      raise exception 'Resepsiyonistler görev bilgilerini değiştiremez.';
    end if;
    if old.status = 'cancelled' and new.status is distinct from old.status then
      raise exception 'İptal edilen görevi yalnızca yönetici veya süpervizör yeniden açabilir.';
    end if;
  end if;
  if new.status = 'done' and old.status is distinct from 'done' then
    if auth.uid() is not null and not can_do(auth.uid(), new.allowed_groups) then
      raise exception 'Bu görevi grubunuz yapamaz; siz tamamlayamazsınız.';
    end if;
    if exists (select 1 from task_items i where i.task_id = new.id and not i.done) then
      raise exception 'Önce tüm alt maddeler tamamlanmalı.';
    end if;
  end if;
  if new.kind = 'cash_handover' and new.status = 'done' and old.status is distinct from 'done'
     and not exists (select 1 from cash_handovers h where h.task_id = new.id) then
    raise exception 'Kasa devri için devreden, alan ve kasa raporu girilmeli.';
  end if;
  return new;
end $$;

create or replace function guard_item_update() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if my_role() = 'receptionist' and (new.task_id is distinct from old.task_id or new.label is distinct from old.label
     or new.assignee is distinct from old.assignee or new.sort is distinct from old.sort) then
    raise exception 'Resepsiyonistler alt madde bilgilerini değiştiremez.';
  end if;
  if new.done is distinct from old.done and auth.uid() is not null
     and not can_do(auth.uid(), (select allowed_groups from tasks where id = new.task_id)) then
    raise exception 'Bu görevi grubunuz yapamaz; maddeyi işaretleyemezsiniz.';
  end if;
  return new;
end $$;

-- Otomatik atama: derece / rol gücü yerine izin verilen gruplar
-- Vardiya planına göre otomatik atama.
--  * Kimler: staff.active, uygulama hesabı (profile_id) bağlı ve aktif, bölümü ayarlardaki listede, o gün izinli değil.
--  * Vardiya eşlemesi: kişinin plan saatleri (ör. D 12-20, E 09-18, M 18-02) A / B / C pencereleriyle kesiştirilir;
--    en çok örtüşen vardiya seçilir, eşitlikte erken vardiya. Kişi günde tek vardiyaya sayılır.
--  * Ne: şablondan üretilmiş (template_id dolu, grup değil), açık görevler ve açık görevlerin tamamlanmamış alt maddeleri.
--    Yalnızca atanmamış olanlar ya da sistemin kendi atadıkları (auto_assigned) işlenir. Elle atanana dokunulmaz.
--  * Seçim: o günkü yükü (görev + alt madde) en az olan; kişinin grubu görevin izin verilen gruplarında (boşsa herkes; yönetici / süpervizör hep uygun); yönetime özel kategori resepsiyoniste verilmez.
--    Eşitlikte personel sırası.
--  * Kararlılık: sistemin önceki ataması geçerliyse (kişi hâlâ o vardiyada ve yetkili) yerinde kalır; yeniden dağıtılmaz.
--  * Bitmiş vardiyaların görevlerine dokunulmaz.
-- p_from / p_to boşsa: şu anki operasyon günü (08:00'e kadar dünün C vardiyası sürer) .. bugün. En çok 15 gün.
-- Çağıranlar: admin / süpervizör (arayüz) ve service_role (cron).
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
    select coalesce(jsonb_agg(jsonb_build_object('uid', pk.uid, 'shift', pk.shift, 'grp', pk.grp, 'role', pk.role, 'ord', pk.sort_order)), '[]'::jsonb)
      into pool
    from (
      select distinct on (ov.staff_id) ov.staff_id, ov.uid, ov.sort_order, ov.role, ov.grp, ov.shift
      from (
        select iv.staff_id, iv.uid, iv.sort_order, iv.role, iv.grp, w.code as shift,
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
               x.assignee, x.auto_assigned as auto, x.due_at, x.title, 0 as sort
        from tasks x
        join shift_types sh on sh.code = x.shift
        left join categories k on k.id = x.category_id
        where x.due_date = v_day and x.status = 'open' and x.template_id is not null and x.group_id is null
          and (v_day + sh.end_offset) + sh.end_time > v_now
        union all
        select 'i', i.id, x.shift, x.allowed_groups, coalesce(k.mgr_only, false), i.assignee, i.auto_assigned, x.due_at, x.title, i.sort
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
    for r in select q.kind, q.id, q.shift, q.grps, q.mgr_only, q.assignee
             from jsonb_to_recordset(work) as q(kind text, id uuid, shift text, grps text[], mgr_only boolean, assignee uuid, auto boolean)
             where q.auto and q.assignee is not null loop
      if exists (select 1 from jsonb_to_recordset(pool) as c(uid uuid, shift text, grp text, role text, ord int)
                 where c.uid = r.assignee and c.shift = r.shift and group_ok(c.grp, c.role, r.grps) and not (r.mgr_only and c.role = 'receptionist')) then
        tgt := tgt || jsonb_build_object(r.kind || ':' || r.id::text, r.assignee);
      else
        v_uid := r.assignee::text;
        loads := jsonb_set(loads, array[v_uid], to_jsonb(greatest(coalesce((loads ->> v_uid)::int, 0) - 1, 0)), true);
      end if;
    end loop;

    -- 5) Atanmamış (ya da yeniden seçilecek) her satır için en az yüklü uygun kişi
    for r in select q.kind, q.id, q.shift, q.grps, q.mgr_only
             from jsonb_to_recordset(work) as q(kind text, id uuid, shift text, grps text[], mgr_only boolean, assignee uuid, auto boolean, ord int)
             where (q.assignee is null or q.auto)
             order by q.ord loop
      v_key := r.kind || ':' || r.id::text;
      if tgt ? v_key then continue; end if;
      v_pick := null;
      select c.uid into v_pick
      from jsonb_to_recordset(pool) as c(uid uuid, shift text, grp text, role text, ord int)
      where c.shift = r.shift and group_ok(c.grp, c.role, r.grps) and not (r.mgr_only and c.role = 'receptionist')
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

commit;
