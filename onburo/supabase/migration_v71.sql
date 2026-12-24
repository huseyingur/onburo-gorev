-- v71: performans. Uygulama bu dosya çalıştırılmadan da çalışır. Sıra: v70'ten sonra. Tekrar çalıştırmak zararsızdır.
-- P1) RLS kurallarındaki my_role(), has_perm(), auth.uid() … çağrıları satır başına değil sorgu başına bir kez çalışır: (select …)
-- P3) Kanal ataması plan / kanal / izin değişince veritabanında tazelenir (ekran açılışına bağlı kalmaz)
-- P7) Sık süzülen sütunlara indeks

do $$
declare
  p record; q text; w text; ddl text;
  wrap constant text := '(my_role\(\)|my_team\(\)|my_user_group\(\)|auth\.uid\(\)|has_perm\(''[a-z_]+''::text, ''[a-z_]+''::text\))';
  -- önceden sarılmış çağrılar önce açılır ki iç içe (select (select …)) oluşmasın
  unwrap constant text := '\( SELECT (my_role\(\)|my_team\(\)|my_user_group\(\)|auth\.uid\(\)|has_perm\(''[a-z_]+''::text, ''[a-z_]+''::text\)) AS [a-z_]+\)';
begin
  for p in select tablename, policyname, qual, with_check from pg_policies
           where schemaname = 'public' and tablename not like 'court\_%' loop
    q := regexp_replace(regexp_replace(p.qual, unwrap, '\1', 'g'), wrap, '(select \1)', 'g');
    w := regexp_replace(regexp_replace(p.with_check, unwrap, '\1', 'g'), wrap, '(select \1)', 'g');
    continue when coalesce(q, '') !~ wrap and coalesce(w, '') !~ wrap;
    ddl := format('alter policy %I on public.%I', p.policyname, p.tablename);
    if q is not null then ddl := ddl || ' using (' || q || ')'; end if;
    if w is not null then ddl := ddl || ' with check (' || w || ')'; end if;
    execute ddl;
  end loop;
end $$;

-- Ertelenmiş tetikleyici: işlem sonunda, işlem başına bir kez, yalnız bugün ve yarın için.
-- Atama hatası plan yüklemeyi / izin onayını asla geri almaz.
create or replace function public.refresh_duty_assignments() returns trigger
language plpgsql security definer set search_path = public as $$
declare v_from date := ((now() at time zone 'Europe/Nicosia') - interval '8 hours')::date;
begin
  if current_setting('app.duty_tx', true) = txid_current()::text then return null; end if;
  perform set_config('app.duty_tx', txid_current()::text, true);
  begin
    perform apply_channel_assignments(v_from, v_from + 1);
  exception when others then
    raise warning 'Kanal ataması tazelenemedi: %', sqlerrm;
  end;
  return null;
end $$;
revoke execute on function public.refresh_duty_assignments() from public, anon, authenticated;

do $$
declare t text;
begin
  foreach t in array array['staff_plan', 'duty_channels', 'leave_requests'] loop
    execute format('drop trigger if exists refresh_duty on public.%I', t);
    execute format('create constraint trigger refresh_duty after insert or update or delete on public.%I deferrable initially deferred for each row execute function public.refresh_duty_assignments()', t);
  end loop;
end $$;

create index if not exists task_notes_task_idx on public.task_notes (task_id, created_at);
create index if not exists tasks_open_idx on public.tasks (due_date, shift) where status = 'open';
create index if not exists tasks_done_at_idx on public.tasks (completed_at) where status = 'done';
