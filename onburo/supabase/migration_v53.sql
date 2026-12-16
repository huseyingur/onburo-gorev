-- v53: santralist ve süpervizör de iletişim sorumlusu olabilir. v52'den sonra bir kez çalıştırın.
begin;
create or replace function public.duty_pool(p_date date) returns table (uid uuid, shift text)
language sql stable security definer set search_path = public as $$
  select distinct on (iv.staff_id) iv.uid, w.code
  from (
    select s.id as staff_id, s.profile_id as uid,
           (p_date + a.start_offset) + a.start_time as s_at,
           (p_date + b.end_offset) + b.end_time as e_at
    from staff_plan sp
    join staff s on s.id = sp.staff_id and s.active
    join profiles pr on pr.id = s.profile_id and pr.active and pr.user_group in ('receptionist','santralist','supervisor')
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
commit;
