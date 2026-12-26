-- v75: Kort Rezervasyon (padel / tenis) tabloları, işlevleri ve yetkileri depoya alındı (canlı veritabanından okundu).
-- Sıra: deploy gerektirmez. Canlıda çalıştırmak GEREKMEZ (nesneler zaten var); yeni kurulumda schema.sql bunu içerir.
-- Daire listesi (court_apartments verisi) burada YOK: yedekten ya da CSV ile yüklenir.

create table if not exists public.court_apartments (
  id serial primary key,
  block text not null,
  floor text,
  apt_no text not null,
  note text,
  unique (block, apt_no)
);

create table if not exists public.court_reservations (
  id uuid primary key default gen_random_uuid(),
  court text not null check (court in ('padel','tenis')),
  date date not null,
  slot smallint not null check (slot >= 0 and slot <= 8),
  kind text not null default 'r' check (kind in ('r','b')),
  apt text not null,
  note text,
  status text not null default 'aktif' check (status in ('aktif','iptal','katilmadi')),
  by_user uuid references auth.users(id) on delete set null,
  by_username text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create unique index if not exists court_res_slot_uq on public.court_reservations (court, date, slot) where status <> 'iptal';
create index if not exists court_res_date_idx on public.court_reservations (date);
create index if not exists court_res_apt_idx on public.court_reservations (apt) where status = 'katilmadi';

create table if not exists public.court_log (
  id bigserial primary key,
  at timestamptz not null default now(),
  day date not null default ((now() at time zone 'Europe/Nicosia')::date),
  user_id uuid,
  username text,
  action text not null,
  detail text
);
create index if not exists court_log_day_idx on public.court_log (day desc, id desc);

create or replace function public.court_noshow_days() returns integer
language sql immutable as $function$ select 7 $function$;

create or replace function public.court_slot_start(p_date date, p_slot integer) returns timestamptz
language sql immutable as $function$
  select ((p_date + time '08:00' + p_slot * interval '90 minutes') at time zone 'Europe/Nicosia')
$function$;

create or replace function public.court_slot_label(p_slot integer) returns text
language sql immutable as $function$
  select to_char(time '08:00' + p_slot * interval '90 minutes', 'HH24:MI') || '-' ||
         to_char(time '08:00' + (p_slot + 1) * interval '90 minutes', 'HH24:MI')
$function$;

create or replace function public.court_desc(r public.court_reservations) returns text
language sql immutable as $function$
  select initcap(r.court) || ' ' || r.date || ' ' || court_slot_label(r.slot) || ' | ' ||
         case when r.kind = 'b' then 'Blok: ' else 'Daire: ' end || r.apt
$function$;

create or replace function public.court_write_log(p_action text, p_detail text) returns void
language plpgsql security definer set search_path = public as $function$
declare v_un text;
begin
  select username into v_un from profiles where id = auth.uid();
  insert into court_log (user_id, username, action, detail) values (auth.uid(), v_un, p_action, p_detail);
end $function$;

create or replace function public.court_group() returns text
language sql stable security definer set search_path = public as $function$
  select user_group from profiles where id = auth.uid() and active
$function$;

create or replace function public.court_can() returns boolean
language sql stable security definer set search_path = public as $function$
      select coalesce(court_group() in ('rezidans','santralist','supervisor','shift_leader','manager','admin'), false)
          or coalesce((select user_group from profiles where id = auth.uid() and active) = 'kort', false) $function$;

create or replace function public.court_admin() returns boolean
language sql stable security definer set search_path = public as $function$
  select coalesce(court_group() in ('admin','manager'), false)
$function$;

create or replace function public.court_save(p_court text, p_date date, p_slot integer, p_kind text, p_apt text, p_note text default null::text, p_force boolean default false) returns void
language plpgsql security definer set search_path = public as $function$
declare
  v_apt text := trim(coalesce(p_apt, ''));
  v_note text := nullif(left(trim(coalesce(p_note, '')), 200), '');
  v_un text; o court_reservations; n court_reservations; ns court_reservations;
  v_lim int; v_cnt int; v_list text;
begin
  if not court_can() then raise exception 'Yetkisiz'; end if;
  if p_court not in ('padel','tenis') or p_slot not between 0 and 8 or p_kind not in ('r','b') or v_apt = '' then
    raise exception 'Geçersiz veri';
  end if;
  select username into v_un from profiles where id = auth.uid();
  perform pg_advisory_xact_lock(hashtext('court|' || p_court || p_date || p_slot));

  if p_kind = 'r' then
    v_apt := upper(left(v_apt, 40));
    if not exists (select 1 from court_apartments where block || '-' || apt_no = v_apt) then
      raise exception 'Geçersiz daire. Daire listeden seçilmelidir.';
    end if;
    select * into ns from court_reservations
      where apt = v_apt and status = 'katilmadi'
        and date >= (now() at time zone 'Europe/Nicosia')::date - court_noshow_days()
      order by date desc limit 1;
    if found then
      raise exception 'Bu daire % tarihli rezervasyona katılmadığı için % gün boyunca yeni rezervasyon yapamaz.',
        to_char(ns.date, 'DD.MM.YYYY'), court_noshow_days();
    end if;
  else
    v_apt := left(v_apt, 40);
  end if;

  select * into o from court_reservations
    where court = p_court and date = p_date and slot = p_slot and status <> 'iptal' for update;

  if p_kind = 'r' and not p_force then
    v_lim := case when p_court = 'padel' then 1 else 2 end;
    select count(*), string_agg(to_char(date, 'DD.MM') || ' ' || court_slot_label(slot), ', ' order by date, slot)
      into v_cnt, v_list
      from court_reservations
      where court = p_court and kind = 'r' and apt = v_apt and status <> 'iptal'
        and date_trunc('week', date::timestamp) = date_trunc('week', p_date::timestamp)
        and (o.id is null or id <> o.id);
    if v_cnt >= v_lim then
      raise exception 'KOTA|Bu daire bu hafta % için % rezervasyon hakkını kullanmış (%). Yine de kaydetmek için tekrar “Kaydet”e basın.',
        case when p_court = 'padel' then 'padel' else 'tenis' end, v_lim, v_list;
    end if;
  end if;

  if o.id is not null then
    if o.status = 'katilmadi' and not court_admin() then
      raise exception 'Katılmadı olarak işaretli kayıt değiştirilemez.';
    end if;
    update court_reservations set kind = p_kind, apt = v_apt, note = v_note, status = 'aktif',
           by_user = auth.uid(), by_username = v_un, updated_at = now()
      where id = o.id returning * into n;
    perform court_write_log('DEĞİŞTİR', court_desc(n) || coalesce(' | Not: ' || v_note, '') ||
      ' (eski: ' || o.apt || ', durum: ' || o.status || ', kaydeden: ' || coalesce(o.by_username, '-') || ')');
  else
    insert into court_reservations (court, date, slot, kind, apt, note, by_user, by_username)
      values (p_court, p_date, p_slot, p_kind, v_apt, v_note, auth.uid(), v_un) returning * into n;
    perform court_write_log('EKLE', court_desc(n) || coalesce(' | Not: ' || v_note, ''));
  end if;
end $function$;

create or replace function public.court_set_status(p_id uuid, p_status text) returns void
language plpgsql security definer set search_path = public as $function$
declare o court_reservations; v_started boolean; v_act text; v_un text;
begin
  if not court_can() then raise exception 'Yetkisiz'; end if;
  if p_status not in ('iptal','katilmadi','aktif') then raise exception 'Geçersiz durum'; end if;
  select * into o from court_reservations where id = p_id for update;
  if not found then raise exception 'Kayıt bulunamadı'; end if;
  if o.kind <> 'r' then raise exception 'Blok kayıtları için silme kullanılır.'; end if;
  v_started := now() >= court_slot_start(o.date, o.slot);

  if p_status = 'iptal' then
    if o.status <> 'aktif' then raise exception 'Bu kayıt zaten % durumunda.', o.status; end if;
    if v_started and not court_admin() then
      raise exception 'Saati başlamış rezervasyon iptal edilemez; katılmadı olarak işaretleyin.';
    end if;
    v_act := 'İPTAL';
  elsif p_status = 'katilmadi' then
    if o.status <> 'aktif' then raise exception 'Bu kayıt zaten % durumunda.', o.status; end if;
    if not v_started then raise exception 'Rezervasyon saati henüz başlamadı.'; end if;
    v_act := 'KATILMADI';
  else
    if not court_admin() then raise exception 'Yetkisiz'; end if;
    if o.status <> 'katilmadi' then raise exception 'Yalnızca katılmadı işareti geri alınabilir.'; end if;
    v_act := 'KATILMADI GERİ ALINDI';
  end if;

  select username into v_un from profiles where id = auth.uid();
  update court_reservations set status = p_status, by_user = auth.uid(), by_username = v_un, updated_at = now()
    where id = p_id;
  perform court_write_log(v_act, court_desc(o));
end $function$;

create or replace function public.court_delete(p_id uuid) returns void
language plpgsql security definer set search_path = public as $function$
declare o court_reservations;
begin
  if not court_can() then raise exception 'Yetkisiz'; end if;
  select * into o from court_reservations where id = p_id for update;
  if not found then return; end if;
  if o.kind = 'r' and not court_admin() then raise exception 'Rezervasyon silinemez, iptal edin.'; end if;
  delete from court_reservations where id = p_id;
  perform court_write_log('SİL', court_desc(o) || ' (durum: ' || o.status || ', kaydeden: ' || coalesce(o.by_username, '-') || ')');
end $function$;

revoke execute on function public.court_write_log(text,text) from public, anon, authenticated;
revoke execute on function public.court_group(), public.court_can(), public.court_admin(),
  public.court_save(text,date,integer,text,text,text,boolean), public.court_set_status(uuid,text), public.court_delete(uuid)
  from public, anon;
grant execute on function public.court_group(), public.court_can(), public.court_admin(),
  public.court_save(text,date,integer,text,text,text,boolean), public.court_set_status(uuid,text), public.court_delete(uuid)
  to authenticated;

alter table public.court_apartments enable row level security;
alter table public.court_reservations enable row level security;
alter table public.court_log enable row level security;

drop policy if exists court_apt_sel on public.court_apartments;
create policy court_apt_sel on public.court_apartments for select to authenticated using (court_can());
drop policy if exists court_apt_adm on public.court_apartments;
create policy court_apt_adm on public.court_apartments for all to authenticated using (court_admin()) with check (court_admin());
drop policy if exists court_res_sel on public.court_reservations;
create policy court_res_sel on public.court_reservations for select to authenticated using (court_can());
drop policy if exists court_log_sel on public.court_log;
create policy court_log_sel on public.court_log for select to authenticated using (court_admin());

-- v51'deki mod_kort: schema.sql'de o bölüm tablolar yokken çalıştığı için burada yeniden kurulur
do $$
declare t text;
begin
  foreach t in array array['court_apartments','court_reservations','court_log'] loop
    execute format('drop policy if exists mod_kort on public.%I', t);
    execute format('create policy mod_kort on public.%I as restrictive for all to authenticated using (has_perm(''kort'',''view'')) with check (has_perm(''kort'',''view''))', t);
  end loop;
end $$;

revoke all on public.court_apartments, public.court_reservations, public.court_log from anon, authenticated;
grant select, insert, update, delete on public.court_apartments to authenticated;
grant select on public.court_reservations, public.court_log to authenticated;
grant all on public.court_apartments, public.court_reservations, public.court_log to service_role;
grant usage, select on sequence public.court_apartments_id_seq to authenticated, service_role;
grant usage, select on sequence public.court_log_id_seq to service_role;

-- v54: Santralist görüntüleme yetkisi
insert into public.role_permissions (user_group, module, can_view, can_add, can_edit, can_delete)
values ('santralist', 'kort', true, false, false, false)
on conflict (user_group, module) do update set can_view = true;

do $$
begin
  if exists (select 1 from pg_publication where pubname = 'supabase_realtime')
     and not exists (select 1 from pg_publication_tables where pubname = 'supabase_realtime' and tablename = 'court_reservations') then
    alter publication supabase_realtime add table public.court_reservations;
  end if;
end $$;
