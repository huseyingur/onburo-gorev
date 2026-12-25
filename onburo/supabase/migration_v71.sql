-- v71: güvenlik sertleştirme (G1, G2, G5, G10).
-- UYGULAMA SIRASI: önce bu SQL, sonra kod. Kod bu SQL çalışmadan da açılır (eski sayaca döner).

-- G1: PIN denemesi sayımı ve kaydı tek kilit altında. Dönen: eklenen kayıtların id'leri; sınır dolmuşsa null.
create or replace function pin_attempt(p_keys text[], p_limits int[]) returns bigint[]
language plpgsql security definer set search_path = public as $$
declare k text; ids bigint[] := '{}'; new_id bigint; i int;
begin
  -- kilitler her zaman aynı sırada alınır (kilitlenme olmasın)
  for k in select x from unnest(p_keys) x order by x loop
    perform pg_advisory_xact_lock(hashtext('pin:' || k));
  end loop;
  for i in 1 .. array_length(p_keys, 1) loop
    if (select count(*) from login_attempts where key = p_keys[i] and at >= clock_timestamp() - interval '15 minutes') >= p_limits[i] then
      return null;
    end if;
  end loop;
  foreach k in array p_keys loop
    insert into login_attempts (key, at) values (k, clock_timestamp()) returning id into new_id;
    ids := ids || new_id;
  end loop;
  return ids;
end $$;
revoke execute on function pin_attempt(text[], int[]) from public, anon, authenticated;
grant execute on function pin_attempt(text[], int[]) to service_role;

-- G2: tamamlanmış kasa devrini yalnızca yönetici ve süpervizör değiştirebilir
drop policy if exists cash_write on cash_handovers;
create policy cash_write on cash_handovers for insert to authenticated with check (
  my_role() is not null
  and exists (select 1 from tasks t where t.id = cash_handovers.task_id and t.kind = 'cash_handover'
    and (my_role() in ('admin','supervisor') or (t.status <> 'done' and (giver = auth.uid() or receiver = auth.uid())))));
drop policy if exists cash_edit on cash_handovers;
create policy cash_edit on cash_handovers for update to authenticated
  using (my_role() in ('admin','supervisor') or ((giver = auth.uid() or receiver = auth.uid())
    and exists (select 1 from tasks t where t.id = cash_handovers.task_id and t.status <> 'done')))
  with check (my_role() in ('admin','supervisor') or ((giver = auth.uid() or receiver = auth.uid())
    and exists (select 1 from tasks t where t.id = cash_handovers.task_id and t.status <> 'done')));

-- G2: kasa raporu yolu artık denetim kaydına girer ('report_path' atlanan alanlardan çıkarıldı)
create or replace function public.audit_row() returns trigger language plpgsql security definer set search_path = public as $$
declare o jsonb; n jsonb; d jsonb; src jsonb; k text; rid uuid; nm text; lbl text; tt text;
  sys boolean := coalesce(current_setting('app.auto_assign', true), '') = '1';
  skip text[] := array['completed_at','completed_by','cancelled_at','cancelled_by','created_at','created_by','updated_at','updated_by','archived_by','email','notify_email'];
begin
  o := case when tg_op in ('UPDATE','DELETE') then to_jsonb(old) end;
  n := case when tg_op in ('INSERT','UPDATE') then to_jsonb(new) end;
  src := coalesce(n, o);
  if tg_op = 'UPDATE' then
    d := '{}'::jsonb;
    for k in select jsonb_object_keys(n) loop
      if k <> all(skip) and (n -> k) is distinct from (o -> k) then
        d := d || jsonb_build_object(k, jsonb_build_array(o -> k, n -> k));
      end if;
    end loop;
    if d = '{}'::jsonb then return null; end if;
  else
    d := src - skip;
  end if;
  begin rid := coalesce(src ->> 'id', src ->> 'task_id')::uuid; exception when others then rid := null; end;
  lbl := coalesce(src ->> 'title', src ->> 'name', src ->> 'label', src ->> 'full_name');
  if tg_table_name in ('task_items','cash_handovers') then
    select title into tt from tasks where id = (src ->> 'task_id')::uuid;
    lbl := coalesce(lbl || ' — ', '') || coalesce(tt, '');
  end if;
  if sys then nm := 'Sistem (vardiya planı)';
  else select full_name into nm from profiles where id = auth.uid();
  end if;
  insert into audit_log(actor, actor_name, action, table_name, row_id, label, details)
    values (case when sys then null else auth.uid() end, nm, tg_op, tg_table_name, rid, lbl, d);
  return null;
end $$;

-- G5: oluşturma ve iptal damgaları sunucuda doldurulur (tarayıcıdan gelen değere güvenilmez)
create or replace function stamp_task_meta() returns trigger language plpgsql set search_path = public as $$
begin
  if auth.uid() is null then return new; end if;            -- cron / sunucu işleri
  if tg_op = 'INSERT' then
    if pg_trigger_depth() = 1 and new.created_by is not null then new.created_by := auth.uid(); end if;
    new.created_at := now();
    if new.status = 'cancelled' then new.cancelled_by := auth.uid(); new.cancelled_at := now();
    else new.cancelled_by := null; new.cancelled_at := null; end if;
    return new;
  end if;
  new.created_at := old.created_at;
  -- profil silinirken created_by / cancelled_by boşaltılabilir
  if new.created_by is not null then new.created_by := old.created_by; end if;
  if new.status <> 'cancelled' then new.cancelled_by := null; new.cancelled_at := null;
  elsif old.status is distinct from 'cancelled' then new.cancelled_by := auth.uid(); new.cancelled_at := now();
  else
    if new.cancelled_by is not null then new.cancelled_by := old.cancelled_by; end if;
    new.cancelled_at := old.cancelled_at;
  end if;
  return new;
end $$;
revoke execute on function stamp_task_meta() from public, anon, authenticated;
drop trigger if exists tasks_stamp_meta on tasks;      -- ad sırası: tasks_stamp'ten sonra çalışır
create trigger tasks_stamp_meta before insert or update on tasks for each row execute function stamp_task_meta();

-- G5: eksik bilgi oturumunda oluşturan, tarih ve liste sonradan değiştirilemez
create or replace function guard_eb_session() returns trigger language plpgsql set search_path = public as $$
begin
  if auth.uid() is not null then
    new.created_at := old.created_at; new.kontrol_tarihi := old.kontrol_tarihi; new.items := old.items;
    if new.created_by is not null then new.created_by := old.created_by; end if;
  end if;
  return new;
end $$;
revoke execute on function guard_eb_session() from public, anon, authenticated;
drop trigger if exists eb_sessions_guard on eb_sessions;
create trigger eb_sessions_guard before update on eb_sessions for each row execute function guard_eb_session();

-- G10: REST üzerinden kullanılmayan tablo yetkileri geri alınır
revoke truncate, trigger, references on all tables in schema public from anon, authenticated;
alter default privileges in schema public revoke truncate, trigger, references on tables from anon, authenticated;

-- G10: search_path'i sabit olmayan fonksiyonlar sabitlenir (Kort fonksiyonlarına dokunulmaz)
do $$
declare f record;
begin
  for f in
    select p.oid::regprocedure as sig from pg_proc p
    join pg_namespace n on n.oid = p.pronamespace
    where n.nspname = 'public' and p.prokind = 'f' and p.proconfig is null and p.proname not like 'court%'
      and not exists (select 1 from pg_depend d where d.objid = p.oid and d.deptype = 'e')
  loop
    execute format('alter function %s set search_path = public', f.sig);
  end loop;
end $$;
