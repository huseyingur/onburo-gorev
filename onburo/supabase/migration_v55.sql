-- v55: Vardiya kapatma / devir kaydı (iki PIN imzalı), devir takibi, açık devir notları ve "Shift Leader" grubu.
-- v54'ten (santralist kort) sonra, kodu yayınlamadan ÖNCE SQL Editor'de bir kez çalıştırın.
begin;

-- 1) Shift Leader: yetkileri Süpervizör ile aynı başlar (modül yetkileri Rol yetkileri sayfasından değiştirilebilir)
alter table public.profiles drop constraint profiles_user_group_check;
alter table public.profiles add constraint profiles_user_group_check
  check (user_group in ('admin','manager','supervisor','shift_leader','receptionist','santralist','rezidans','bellboy','bellcaptain','buggy','trainee','gr'));
alter table public.role_permissions drop constraint role_permissions_user_group_check;
alter table public.role_permissions add constraint role_permissions_user_group_check
  check (user_group in ('supervisor','shift_leader','receptionist','santralist','rezidans','bellboy','bellcaptain','buggy','trainee','gr'));
alter table public.role_permissions drop constraint role_permissions_module_check;
alter table public.role_permissions add constraint role_permissions_module_check
  check (module in ('gorevlerim','vardiya','vardiya_plani','bilgilendirmeler','gruplar','checkin','devir','operasyon','kort','vardiya_kapat','devir_takip'));

-- Yeni modüller: kapatma/devralma Süpervizör ve Resepsiyonist, takip yalnızca Süpervizör (Yönetici/Manager her zaman)
insert into public.role_permissions (user_group, module, can_view, can_add, can_edit, can_delete)
select g, m, case m when 'vardiya_kapat' then g in ('supervisor','receptionist') else g = 'supervisor' end, false, false, false
from unnest(array['supervisor','receptionist','santralist','rezidans','bellboy','bellcaptain','buggy','trainee','gr']) g
cross join unnest(array['vardiya_kapat','devir_takip']) m
on conflict (user_group, module) do nothing;

insert into public.role_permissions (user_group, module, can_view, can_add, can_edit, can_delete)
select 'shift_leader', module, can_view, can_add, can_edit, can_delete from public.role_permissions where user_group = 'supervisor'
on conflict (user_group, module) do nothing;

-- 2) Devir notları "kapatılana kadar açık". İki günden eski notlar kapalı sayılır
alter table public.handover_notes add column closed_at timestamptz, add column closed_by uuid references public.profiles(id) on delete set null;
update public.handover_notes set closed_at = now() where created_at < now() - interval '48 hours';

create function public.devir_notu_kapat(p_id uuid) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not has_perm('devir','add') then raise exception 'Not kapatma yetkiniz yok.'; end if;
  update handover_notes set closed_at = now(), closed_by = auth.uid()
    where id = p_id and closed_at is null and (my_role() in ('admin','supervisor') or department = my_team());
  if not found then raise exception 'Not bulunamadı veya zaten kapatılmış.'; end if;
end $$;
revoke execute on function public.devir_notu_kapat(uuid) from public, anon;
grant execute on function public.devir_notu_kapat(uuid) to authenticated;

-- 3) Vardiya kapanış kaydı
create table public.shift_closings (
  id uuid primary key default gen_random_uuid(),
  duty_date date not null,                    -- vardiya günü (C: ertesi sabaha sarkar)
  shift text not null check (shift in ('A','B','C')),
  status text not null default 'bekliyor' check (status in ('bekliyor','kapali','iade')),
  giver uuid not null references public.profiles(id),
  giver_at timestamptz not null default now(),
  receiver uuid references public.profiles(id),
  receiver_at timestamptz,
  cash_path text not null,
  snapshot jsonb not null,                    -- imzalandığı andaki liste; sonradan değişmez
  rejected_by uuid references public.profiles(id),
  rejected_at timestamptz,
  reject_reason text,
  check (status <> 'kapali' or (receiver is not null and receiver <> giver))
);
-- Bir vardiyanın iade edilmemiş tek kaydı olur
create unique index shift_closings_one on public.shift_closings (duty_date, shift) where status <> 'iade';
create index on public.shift_closings (duty_date desc, shift);

alter table public.shift_closings enable row level security;
revoke all on public.shift_closings from anon, authenticated;
grant select on public.shift_closings to authenticated;       -- yazma yalnızca fonksiyonlarla
grant all on public.shift_closings to service_role;
create policy shift_closings_read on public.shift_closings for select to authenticated
  using (has_perm('devir_takip','view') or has_perm('vardiya_kapat','view'));
alter publication supabase_realtime add table public.shift_closings;

-- Vardiyanın güncel durumu (resepsiyon): checklist, devredilecek görevler, açık notlar. Yalnızca diğer fonksiyonlar çağırır
create function public.devir_durum(p_date date, p_shift text) returns jsonb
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
revoke execute on function public.devir_durum(date, text) from public, anon, authenticated;

create function public.devir_onizleme(p_date date, p_shift text) returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  if not has_perm('vardiya_kapat','view') then raise exception 'Vardiya kapatma yetkiniz yok.'; end if;
  return devir_durum(p_date, p_shift);
end $$;
revoke execute on function public.devir_onizleme(date, text) from public, anon;
grant execute on function public.devir_onizleme(date, text) to authenticated;

-- İmza fonksiyonları yalnızca sunucudan (service_role) çağrılır: sunucu önce imzalayanın PIN'ini doğrular.
-- p_user o oturumun kullanıcısı gibi ayarlanır; has_perm, tetikleyiciler ve denetim kaydı onu görür.
create function public.devir_kimlik(p_user uuid) returns void
language plpgsql security definer set search_path = public as $$
begin
  perform set_config('request.jwt.claim.sub', p_user::text, true);
  perform set_config('request.jwt.claims', json_build_object('sub', p_user, 'role', 'authenticated')::text, true);
  if not has_perm('vardiya_kapat','view') then raise exception 'Vardiya kapatma / devralma yetkiniz yok.'; end if;
end $$;
revoke execute on function public.devir_kimlik(uuid) from public, anon, authenticated;

create function public.devir_acik_checklist(d jsonb) returns int language sql immutable as $$
  select count(*)::int from jsonb_array_elements(d -> 'checklist') x where x ->> 'status' = 'open' $$;
revoke execute on function public.devir_acik_checklist(jsonb) from public, anon, authenticated;

-- Devreden imzası
create function public.devir_ver(p_user uuid, p_date date, p_shift text, p_cash text, p_reasons jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare d jsonb; v_tasks jsonb; v_id uuid; v_now timestamp := now() at time zone 'Europe/Nicosia';
begin
  perform devir_kimlik(p_user);
  perform pg_advisory_xact_lock(hashtext('shift_closings'));
  if p_shift not in ('A','B','C') then raise exception 'Vardiya geçersiz.'; end if;
  if v_now < p_date + (case p_shift when 'A' then interval '8 hours' when 'B' then interval '16 hours' else interval '24 hours' end) then
    raise exception 'Bu vardiya henüz başlamadı.'; end if;
  if p_date < v_now::date - 3 then raise exception 'Üç günden eski vardiya kapatılamaz.'; end if;
  if exists (select 1 from shift_closings where duty_date = p_date and shift = p_shift and status <> 'iade') then
    raise exception 'Bu vardiya için devir zaten yapılmış.'; end if;

  d := devir_durum(p_date, p_shift);
  if devir_acik_checklist(d) > 0 then raise exception 'Açık checklist maddesi var: % görev tamamlanmadan vardiya kapatılamaz.', devir_acik_checklist(d); end if;
  if p_cash is null or p_cash not like 'devir/%'
     or not exists (select 1 from storage.objects where bucket_id = 'kasa-raporlari' and name = p_cash) then
    raise exception 'Kasa formu fotoğrafı yüklenmeden devredilemez.'; end if;
  if exists (select 1 from jsonb_array_elements(d -> 'tasks') x where length(trim(coalesce(p_reasons ->> (x ->> 'id'), ''))) < 3) then
    raise exception 'Devredilen her görev için sebep yazın (en az 3 harf).'; end if;

  select coalesce(jsonb_agg(x || jsonb_build_object('reason', trim(p_reasons ->> (x ->> 'id'))) order by n), '[]'::jsonb)
    into v_tasks from jsonb_array_elements(d -> 'tasks') with ordinality as e(x, n);
  insert into shift_closings (duty_date, shift, giver, cash_path, snapshot)
    values (p_date, p_shift, p_user, p_cash, jsonb_set(d, '{tasks}', v_tasks)) returning id into v_id;
  return v_id;
end $$;
revoke execute on function public.devir_ver(uuid, date, text, text, jsonb) from public, anon, authenticated;
grant execute on function public.devir_ver(uuid, date, text, text, jsonb) to service_role;

-- Devralan imzası: vardiya kapanır, vardiyanın açık "Kasa devri" görevleri de tamamlanır
create function public.devir_al(p_user uuid, p_id uuid) returns void
language plpgsql security definer set search_path = public as $$
declare r shift_closings%rowtype; v_task uuid;
begin
  perform devir_kimlik(p_user);
  select * into r from shift_closings where id = p_id for update;
  if not found or r.status <> 'bekliyor' then raise exception 'Bekleyen devir bulunamadı.'; end if;
  if r.giver = p_user then raise exception 'Devreden ve devralan aynı kişi olamaz.'; end if;
  if devir_acik_checklist(devir_durum(r.duty_date, r.shift)) > 0 then
    raise exception 'Devirden sonra açık checklist maddesi oluştu; tamamlanmadan vardiya kapatılamaz.'; end if;

  update shift_closings set status = 'kapali', receiver = p_user, receiver_at = now() where id = p_id;
  for v_task in select id from tasks where kind = 'cash_handover' and status = 'open' and due_date = r.duty_date and shift = r.shift loop
    insert into cash_handovers (task_id, giver, receiver, report_path, created_by) values (v_task, r.giver, p_user, r.cash_path, p_user)
      on conflict (task_id) do update set giver = excluded.giver, receiver = excluded.receiver, report_path = excluded.report_path;
    update tasks set status = 'done' where id = v_task;
  end loop;
end $$;
revoke execute on function public.devir_al(uuid, uuid) from public, anon, authenticated;
grant execute on function public.devir_al(uuid, uuid) to service_role;

-- İade: kasa tutmuyorsa vb. Kayıt saklanır, devreden yeniden devreder
create function public.devir_iade(p_user uuid, p_id uuid, p_reason text) returns void
language plpgsql security definer set search_path = public as $$
begin
  perform devir_kimlik(p_user);
  if length(trim(coalesce(p_reason, ''))) < 3 then raise exception 'İade sebebini yazın.'; end if;
  update shift_closings set status = 'iade', rejected_by = p_user, rejected_at = now(), reject_reason = trim(p_reason)
    where id = p_id and status = 'bekliyor';
  if not found then raise exception 'Bekleyen devir bulunamadı.'; end if;
end $$;
revoke execute on function public.devir_iade(uuid, uuid, text) from public, anon, authenticated;
grant execute on function public.devir_iade(uuid, uuid, text) to service_role;

-- 4) Shift Leader da iletişim sorumlusu olabilir (v53'teki fonksiyonlar, gruba eklenerek)
create or replace function public.duty_pool(p_date date) returns table (uid uuid, shift text)
language sql stable security definer set search_path = public as $$
  select distinct on (iv.staff_id) iv.uid, w.code
  from (
    select s.id as staff_id, s.profile_id as uid,
           (p_date + a.start_offset) + a.start_time as s_at,
           (p_date + b.end_offset) + b.end_time as e_at
    from staff_plan sp
    join staff s on s.id = sp.staff_id and s.active
    join profiles pr on pr.id = s.profile_id and pr.active and pr.user_group in ('receptionist','santralist','supervisor','shift_leader')
    join shift_types a on a.code = sp.start_code
    join shift_types b on b.code = sp.end_code
    where sp.plan_date = p_date and sp.absence_code is null
  ) iv
  join shift_types w on w.code in ('A','B','C')
  where least(iv.e_at, (p_date + w.end_offset) + w.end_time) > greatest(iv.s_at, (p_date + w.start_offset) + w.start_time)
  order by iv.staff_id,
           least(iv.e_at, (p_date + w.end_offset) + w.end_time) - greatest(iv.s_at, (p_date + w.start_offset) + w.start_time) desc,
           w.code
$$;

create or replace function public.claim_channel(p_channel uuid, p_date date, p_shift text) returns void
language plpgsql security definer set search_path = public as $$
declare sh shift_types%rowtype; v_old uuid;
begin
  if my_role() is null then raise exception 'Bu işlem için yetkiniz yok.'; end if;
  perform pg_advisory_xact_lock(hashtext('duty_assignments'));

  select * into sh from shift_types where code = p_shift and code in ('A','B','C');
  if not found then raise exception 'Vardiya geçersiz.'; end if;
  if (p_date + sh.end_offset) + sh.end_time <= now() at time zone 'Europe/Nicosia' then raise exception 'Bu vardiya bitmiş.'; end if;
  if not exists (select 1 from duty_channels where id = p_channel and active) then raise exception 'Kanal bulunamadı.'; end if;
  if not exists (select 1 from duty_pool(p_date) p where p.uid = auth.uid() and p.shift = p_shift) then
    raise exception 'Yalnızca bu vardiyada planlı resepsiyonist, santralist ve süpervizörler kanal alabilir.'; end if;

  select user_id into v_old from duty_assignments where duty_date = p_date and shift = p_shift and channel_id = p_channel;
  insert into duty_assignments (duty_date, shift, channel_id, user_id, source)
    values (p_date, p_shift, p_channel, auth.uid(), 'self')
    on conflict (duty_date, shift, channel_id) do update set user_id = excluded.user_id, source = 'self', assigned_at = now();
  if v_old is distinct from auth.uid() then
    insert into duty_log (duty_date, shift, channel_id, from_user, to_user, source)
      values (p_date, p_shift, p_channel, v_old, auth.uid(), 'self');
  end if;
end $$;
-- 5) Kort Rezervasyon: Shift Leader, Süpervizör gibi yetkili (v54'teki court_can, gruba eklenerek).
-- court_group() yalnızca canlı veritabanında olduğu için fonksiyon yoksa atlanır; schema.sql'e eklenmedi.
do $do$ begin
  if to_regprocedure('public.court_group()') is not null then
    create or replace function public.court_can() returns boolean
    language sql stable security definer set search_path = public as $$
      select coalesce(court_group() in ('rezidans','santralist','supervisor','shift_leader','manager','admin'), false) $$;
  end if;
end $do$;
commit;
