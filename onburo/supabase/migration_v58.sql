-- v58: İzin kayıtları personele bağlanır (hesabı olmayanlar da), yönetici doğrudan onaylı izin girer,
--      çalışanlar "Resmi izin" (R.I) talep edemez.
-- Uygulama sırası: önce bu SQL, sonra deploy (eski arayüz yeni sütunları yok sayar, bozulmaz).

begin;

-- 1) Personel bağlantısı: hesabı olmayan personel (bellboy, buggy…) için user_id boş kalabilir
alter table leave_requests add column staff_id uuid references staff(id) on delete cascade;
alter table leave_requests alter column user_id drop not null;
update leave_requests r set staff_id = s.id from staff s where s.profile_id = r.user_id and r.staff_id is null;
alter table leave_requests add constraint leave_requests_who_check check (user_id is not null or staff_id is not null);
create index on leave_requests (staff_id);

-- 2) Koruma tetikleyicisi: çakışma kontrolü personele göre; yönetici kaydı geçmiş tarihli olabilir
create or replace function guard_leave() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if tg_op = 'INSERT' then
    if new.staff_id is null and new.user_id is not null then
      select id into new.staff_id from staff where profile_id = new.user_id limit 1;
    end if;
    if new.status = 'pending' and new.date_from < (now() at time zone 'Europe/Nicosia')::date then
      raise exception 'Geçmiş tarih için talep açılamaz.';
    end if;
    perform pg_advisory_xact_lock(hashtext(coalesce(new.staff_id, new.user_id)::text));
    if exists (select 1 from leave_requests r
               where r.status in ('pending','approved')
                 and ((new.staff_id is not null and r.staff_id = new.staff_id) or (new.user_id is not null and r.user_id = new.user_id))
                 and r.date_from <= new.date_to and r.date_to >= new.date_from) then
      raise exception 'Bu tarihler için bekleyen veya onaylı bir kayıt zaten var.';
    end if;
  elsif new.status is distinct from old.status then
    if old.status = 'cancelled' then raise exception 'Geri çekilen talep değiştirilemez.'; end if;
    if new.status = 'cancelled' then new.decided_by := null; new.decided_at := null;
    else new.decided_by := auth.uid(); new.decided_at := now(); end if;
  end if;
  return new;
end $$;
revoke execute on function guard_leave() from public, anon, authenticated;

-- 3) Çalışan talebinde R.I yok (UI ile birlikte DB de engeller; yönetici girişi RPC ile yapılır)
drop policy leave_insert on leave_requests;
create policy leave_insert on leave_requests for insert to authenticated
  with check (my_role() is not null and user_id = auth.uid() and status = 'pending' and code <> 'R.I');

-- 4) Yönetici girişi: doğrudan onaylı izin (admin / manager)
create function add_manual_leave(p_staff uuid, p_code text, p_from date, p_to date, p_note text default null)
returns uuid language plpgsql security definer set search_path = public as $$
declare v_profile uuid; v_id uuid;
begin
  if my_role() is distinct from 'admin' then raise exception 'Bu işlem için yetkiniz yok.'; end if;
  select profile_id into v_profile from staff where id = p_staff;
  if not found then raise exception 'Personel bulunamadı.'; end if;
  insert into leave_requests (user_id, staff_id, code, date_from, date_to, note, status, decided_by, decided_at)
  values (v_profile, p_staff, p_code, p_from, coalesce(p_to, p_from), nullif(trim(p_note), ''), 'approved', auth.uid(), now())
  returning id into v_id;
  return v_id;
end $$;
revoke execute on function add_manual_leave(uuid, text, date, date, text) from public, anon;
grant execute on function add_manual_leave(uuid, text, date, date, text) to authenticated;

commit;
