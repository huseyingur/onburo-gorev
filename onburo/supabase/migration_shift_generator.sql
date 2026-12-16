create table shift_gen_settings (id int primary key check (id = 1), config jsonb not null);
create table shift_drafts (week_start date primary key, grid jsonb not null);
alter table shift_gen_settings enable row level security;
alter table shift_drafts enable row level security;
grant select, insert, update on shift_gen_settings, shift_drafts to authenticated;
create policy sgs_mgr on shift_gen_settings for all to authenticated
  using (my_role() in ('admin','supervisor')) with check (my_role() in ('admin','supervisor'));
create policy sd_mgr on shift_drafts for all to authenticated
  using (my_role() in ('admin','supervisor')) with check (my_role() in ('admin','supervisor'));

create function publish_shift_draft(ws date) returns void
language plpgsql security definer set search_path = public as $$
declare g jsonb;
begin
  if coalesce(my_role(), '') not in ('admin','supervisor') then raise exception 'Yetkiniz yok'; end if;
  select grid into g from shift_drafts where week_start = ws;
  if g is null then raise exception 'Taslak bulunamadı'; end if;
  delete from staff_plan where plan_date between ws and ws + 6 and staff_id::text in (select jsonb_object_keys(g));
  insert into staff_plan (staff_id, plan_date, start_code, end_code, absence_code, block, uncertain)
  select s.key::uuid, d.key::date,
    case when v ~ '^[A-FM](-[A-FM])?$' then split_part(v, '-', 1) end,
    case when v ~ '^[A-FM](-[A-FM])?$' then coalesce(nullif(split_part(v, '-', 2), ''), v) end,
    case when v !~ '^[A-FM](-[A-FM])?$' then v end,
    nullif(d.value->>'block', ''), false
  from jsonb_each(g) s, jsonb_each(s.value) d, lateral (select d.value->>'v' as v) x
  where coalesce(v, '') <> '' and d.key::date between ws and ws + 6;
  perform apply_plan_assignments(ws, ws + 6);
end $$;
revoke all on function publish_shift_draft(date) from public, anon;
grant execute on function publish_shift_draft(date) to authenticated;
