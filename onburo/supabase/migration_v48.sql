-- v48: Vardiya kanal sorumluluğu (WhatsApp grupları ve e-posta): ağırlığa göre otomatik dağıtım, üstüne alma, değişiklik kaydı.
-- Supabase > SQL Editor'de bir kez çalıştırın. Kodu yayınlamadan ÖNCE çalıştırılmalı.
begin;

create table public.duty_channels (
  id uuid primary key default gen_random_uuid(),
  name text not null check (length(trim(name)) > 0),
  kind text not null check (kind in ('whatsapp','mail')),
  weight int not null default 1 check (weight between 1 and 10),
  active boolean not null default true,       -- kanal silinmez, pasife alınır (geçmiş korunur)
  sort int not null default 0,
  created_at timestamptz not null default now()
);

-- Her gün + vardiya + kanal için tek sorumlu. user_id boş = "sorumlusu yok".
create table public.duty_assignments (
  duty_date date not null,                    -- vardiya günü (C: ertesi sabaha sarkar)
  shift text not null check (shift in ('A','B','C')),
  channel_id uuid not null references public.duty_channels(id),
  user_id uuid references public.profiles(id) on delete set null,
  source text not null default 'auto' check (source in ('auto','self')),
  assigned_at timestamptz not null default now(),
  primary key (duty_date, shift, channel_id)
);

-- Sorumlu değişiklikleri: üstüne alma ve başlamış vardiyada sistemin yaptığı devir
create table public.duty_log (
  id bigint generated always as identity primary key,
  duty_date date not null,
  shift text not null,
  channel_id uuid not null references public.duty_channels(id),
  from_user uuid references public.profiles(id) on delete set null,
  to_user uuid references public.profiles(id) on delete set null,
  source text not null check (source in ('auto','self')),
  at timestamptz not null default now()
);
create index on public.duty_log (duty_date, shift);

alter table public.duty_channels enable row level security;
alter table public.duty_assignments enable row level security;
alter table public.duty_log enable row level security;
revoke all on public.duty_channels, public.duty_assignments, public.duty_log from anon, authenticated;
grant select, insert, update on public.duty_channels to authenticated;
grant select on public.duty_assignments, public.duty_log to authenticated;   -- yazma yalnızca fonksiyonlarla
grant all on public.duty_channels, public.duty_assignments, public.duty_log to service_role;

create policy duty_channels_read on public.duty_channels for select to authenticated using (public.my_role() is not null);
create policy duty_channels_insert on public.duty_channels for insert to authenticated with check (public.my_role() in ('admin','supervisor'));
create policy duty_channels_update on public.duty_channels for update to authenticated
  using (public.my_role() in ('admin','supervisor')) with check (public.my_role() in ('admin','supervisor'));
create policy duty_assignments_read on public.duty_assignments for select to authenticated using (public.my_role() is not null);
create policy duty_log_read on public.duty_log for select to authenticated using (public.my_role() is not null);

create trigger audit_duty_channels after insert or update or delete on public.duty_channels for each row execute function public.audit_row();

-- O gün vardiyada olan resepsiyonistler. Vardiya eşlemesi apply_plan_assignments ile aynı:
-- plan saatleri A / B / C ile kesiştirilir, en çok örtüşen (eşitlikte erken) vardiya.
create function public.duty_pool(p_date date) returns table (uid uuid, shift text)
language sql stable security definer set search_path = public as $$
  select distinct on (iv.staff_id) iv.uid, w.code
  from (
    select s.id as staff_id, s.profile_id as uid,
           (p_date + a.start_offset) + a.start_time as s_at,
           (p_date + b.end_offset) + b.end_time as e_at
    from staff_plan sp
    join staff s on s.id = sp.staff_id and s.active
    join profiles pr on pr.id = s.profile_id and pr.active and pr.user_group = 'receptionist'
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
revoke execute on function public.duty_pool(date) from public, anon, authenticated;

-- Otomatik dağıtım. Tekrar tekrar çağrılabilir; yalnızca değişen satırları yazar.
--  * En ağır kanaldan başlanır; kanal, o vardiyada toplam ağırlığı en az olana gider.
--  * Eşitlikte son 30 günde bu kanalı en az alan, sonra toplam ağırlığı en az olan (ağır kanal hep aynı kişiye düşmesin).
--  * Başlamamış vardiya: otomatik atamalar yeniden hesaplanır (plan / ağırlık değişikliği yansır).
--  * Başlamış vardiya: mevcut sorumlu yerinde kalır; yalnızca boş ya da plandan çıkanın kanalı dağıtılır.
--  * Üstüne alınan kanal (self), kişi vardiyada olduğu sürece değişmez. Biten vardiyaya dokunulmaz.
-- p_from / p_to boşsa: şu anki operasyon günü .. bugün. En çok 15 gün.
create function public.apply_channel_assignments(p_from date default null, p_to date default null) returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  v_now timestamp := now() at time zone 'Europe/Nicosia';
  v_day date; sh record; ch record; old record;
  v_pool uuid[]; loads jsonb; v_pick uuid; v_started boolean;
  n_changed int := 0; n_rows int;
begin
  if auth.uid() is not null and my_role() is null then raise exception 'Hesap pasif.'; end if;
  p_from := coalesce(p_from, (v_now - interval '8 hours')::date);
  p_to := coalesce(p_to, v_now::date);
  if p_to < p_from or p_to - p_from > 14 then raise exception 'Tarih aralığı geçersiz.'; end if;

  perform pg_advisory_xact_lock(hashtext('duty_assignments'));

  for v_day in select g::date from generate_series(p_from::timestamp, p_to::timestamp, interval '1 day') g loop
    for sh in select * from shift_types where code in ('A','B','C') order by sort loop
      continue when (v_day + sh.end_offset) + sh.end_time <= v_now;
      v_started := (v_day + sh.start_offset) + sh.start_time <= v_now;
      v_pool := array(select p.uid from duty_pool(v_day) p where p.shift = sh.code);

      -- pasife alınan kanallar listeden düşer
      delete from duty_assignments d using duty_channels c
        where c.id = d.channel_id and not c.active and d.duty_date = v_day and d.shift = sh.code;

      -- yerinde kalacak atamaların yükü
      select coalesce(jsonb_object_agg(k.user_id::text, k.w), '{}'::jsonb) into loads
      from (
        select d.user_id, sum(c.weight) as w from duty_assignments d join duty_channels c on c.id = d.channel_id
        where d.duty_date = v_day and d.shift = sh.code and d.user_id = any (v_pool) and (d.source = 'self' or v_started)
        group by d.user_id
      ) k;

      for ch in select * from duty_channels where active order by weight desc, sort, name, id loop
        select d.user_id, d.source into old from duty_assignments d
          where d.duty_date = v_day and d.shift = sh.code and d.channel_id = ch.id;
        continue when old.user_id = any (v_pool) and (old.source = 'self' or v_started);

        v_pick := null;
        select u into v_pick
        from unnest(v_pool) u
        left join lateral (
          select count(*) filter (where d.channel_id = ch.id) as same, coalesce(sum(c.weight), 0) as total
          from duty_assignments d join duty_channels c on c.id = d.channel_id
          where d.user_id = u and d.duty_date >= v_day - 30 and d.duty_date < v_day
        ) h on true
        order by coalesce((loads ->> u::text)::int, 0), h.same, h.total, md5(u::text || v_day::text || sh.code || ch.id::text)
        limit 1;

        if v_pick is not null then
          loads := jsonb_set(loads, array[v_pick::text], to_jsonb(coalesce((loads ->> v_pick::text)::int, 0) + ch.weight));
        end if;

        insert into duty_assignments as d (duty_date, shift, channel_id, user_id, source)
          values (v_day, sh.code, ch.id, v_pick, 'auto')
          on conflict (duty_date, shift, channel_id) do update
            set user_id = excluded.user_id, source = 'auto', assigned_at = now()
            where d.user_id is distinct from excluded.user_id or d.source <> 'auto';
        get diagnostics n_rows = row_count;
        n_changed := n_changed + n_rows;

        if v_started and old.user_id is not null and old.user_id is distinct from v_pick then
          insert into duty_log (duty_date, shift, channel_id, from_user, to_user, source)
            values (v_day, sh.code, ch.id, old.user_id, v_pick, 'auto');
        end if;
      end loop;
    end loop;
  end loop;
  return jsonb_build_object('changed', n_changed);
end $$;
revoke execute on function public.apply_channel_assignments(date, date) from public, anon;
grant execute on function public.apply_channel_assignments(date, date) to authenticated, service_role;

-- Kanalı üstüne al. Yalnızca o vardiyada planlı resepsiyonist. Diğer kanallar yeniden dağıtılmaz; bırakma yoktur.
create function public.claim_channel(p_channel uuid, p_date date, p_shift text) returns void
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
    raise exception 'Yalnızca bu vardiyada planlı resepsiyonistler kanal alabilir.'; end if;

  select user_id into v_old from duty_assignments where duty_date = p_date and shift = p_shift and channel_id = p_channel;
  insert into duty_assignments (duty_date, shift, channel_id, user_id, source)
    values (p_date, p_shift, p_channel, auth.uid(), 'self')
    on conflict (duty_date, shift, channel_id) do update set user_id = excluded.user_id, source = 'self', assigned_at = now();
  if v_old is distinct from auth.uid() then
    insert into duty_log (duty_date, shift, channel_id, from_user, to_user, source)
      values (p_date, p_shift, p_channel, v_old, auth.uid(), 'self');
  end if;
end $$;
revoke execute on function public.claim_channel(uuid, date, text) from public, anon;
grant execute on function public.claim_channel(uuid, date, text) to authenticated;

alter publication supabase_realtime add table public.duty_channels, public.duty_assignments, public.duty_log;
commit;
