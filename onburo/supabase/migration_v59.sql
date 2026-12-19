-- v59: İzin kayıtlarını salt okunur görme.
--      Supervisor (Shift Leader hariç): tüm ekiplerin (Resepsiyon, Rezidans, Bell & Buggy) izin kayıtları.
--      Bellcaptain: Bell & Buggy ekibinin izin kayıtları. Karar verme ve ekleme yetkisi yalnızca admin / manager'da kalır.
-- Önce v58 uygulanmış olmalı. Uygulama sırası: önce bu SQL, sonra deploy (eski arayüz yalnızca kendi kayıtlarını gösterir, bozulmaz).

begin;

create function my_user_group() returns text language sql stable security definer set search_path = public as $$
  select user_group from profiles where id = auth.uid() and active $$;
revoke execute on function my_user_group() from public, anon;
grant execute on function my_user_group() to authenticated, service_role;

-- Bir izin kaydının sahibi hangi ekipte? lib/shiftgen.js teamOf() varsayılanıyla aynı mantık
-- (hesap grubu, unvan ve departman); departmandaki "Rezidans" ve unvandaki BELL / BUGGY / INCHARGE / SANTRAL aranır.
-- Vardiya üretici ayarındaki kişi başı elle takım seçimi burada kullanılmaz.
create function leave_team(p_staff uuid, p_user uuid) returns text language sql stable security definer set search_path = public as $$
  select case
    when q.g in ('bellboy','bellcaptain','buggy') or q.t ~* 'buggy' then 'bellboy_buggy'
    when q.t ~* 'santral' then 'resepsiyon'
    when q.g = 'rezidans' or lower(btrim(q.d)) = 'rezidans' then 'rezidans'
    when q.t ~* 'bell|incharge' then 'bellboy_buggy'
    else 'resepsiyon' end
  from (
    select (select p.user_group from profiles p where p.id = coalesce(p_user, s.profile_id)) as g,
           coalesce(s.title, '') as t, coalesce(s.department, '') as d
    from (select 1) one left join staff s on s.id = p_staff
  ) q $$;
revoke execute on function leave_team(uuid, uuid) from public, anon;
grant execute on function leave_team(uuid, uuid) to authenticated, service_role;

drop policy leave_read on leave_requests;
create policy leave_read on leave_requests for select to authenticated
  using (my_role() is not null and (
    user_id = auth.uid()
    or my_role() = 'admin'
    or my_user_group() = 'supervisor'
    or (my_user_group() = 'bellcaptain' and leave_team(staff_id, user_id) = 'bellboy_buggy')
  ));

commit;
