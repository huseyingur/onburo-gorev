-- v85: Personel "Ayrıldı" ile kullanıcı "Pasif" birlikte yürür.
--  * Kart ayrıldı -> bağlı hesap pasif ve girişe kapalı (ekrandan da Excel yüklemesinden de).
--  * Kart ekrandan "Aktif et" -> hesap açılır. Excel yüklemesi kartı açar ama girişi AÇMAZ.
--  * Kullanıcı ekranından pasif / aktif -> bağlı kart ayrıldı / aktif.
--  * Yönetici hesabını yalnız yönetici etkiler; kimse kendi kartıyla kendi hesabını kapatamaz.
-- UYGULAMA SIRASI: Supabase > SQL Editor'de bir kez çalıştırın. Aynı dosya mevcut uyumsuz kayıtları KAPALIYA eşitler.
-- Önce kimlerin etkileneceğini görmek için yalnız şu sorguyu çalıştırın:
--   select s.full_name, s.active as kart_aktif, p.active as hesap_aktif from staff s join profiles p on p.id = s.profile_id
--   where s.active <> p.active and p.role <> 'admin' order by 1;
begin;

-- Hesabı açar / kapatır: profil ve giriş engeli. Yalnızca aşağıdaki tetikleyiciler çağırır
create or replace function public.hesap_ac_kapat(p_id uuid, p_active boolean) returns void
language plpgsql security definer set search_path = public as $$
begin
  update profiles set active = p_active where id = p_id and active <> p_active;
  update auth.users set banned_until = case when p_active then null else now() + interval '100 years' end where id = p_id;
end $$;
revoke execute on function public.hesap_ac_kapat(uuid, boolean) from public, anon, authenticated;

-- Mevcut uyumsuz kayıtlar (yönetici hesaplarına dokunulmaz)
select public.hesap_ac_kapat(p.id, false) from public.staff s join public.profiles p on p.id = s.profile_id
  where not s.active and p.active and p.role <> 'admin';
update public.staff s set active = false from public.profiles p
  where p.id = s.profile_id and s.active and not p.active and p.role <> 'admin';

create or replace function public.staff_hesap_esitle() returns trigger
language plpgsql security definer set search_path = public as $$
declare v_role text; v_active boolean;
begin
  select role, active into v_role, v_active from profiles where id = new.profile_id;
  if v_active is null or v_active = new.active then return null; end if;
  if auth.uid() is not null then
    if new.profile_id = auth.uid() then raise exception 'Kendi hesabınızı kapatamazsınız.'; end if;
    if v_role = 'admin' and coalesce(my_role(), '') <> 'admin' then raise exception 'Yönetici hesabına bağlı personeli yalnızca yönetici değiştirebilir.'; end if;
  end if;
  perform hesap_ac_kapat(new.profile_id, new.active);
  return null;
end $$;
revoke execute on function public.staff_hesap_esitle() from public, anon, authenticated;

drop trigger if exists staff_hesap_kapat on public.staff;
create trigger staff_hesap_kapat after update of active, profile_id on public.staff for each row
  when (not new.active and (old.active or new.profile_id is distinct from old.profile_id))
  execute function public.staff_hesap_esitle();
-- Yalnız tarayıcıdan yapılan güncelleme açar: Excel yüklemesi (security definer) current_user olarak işlev sahibidir
drop trigger if exists staff_hesap_ac on public.staff;
create trigger staff_hesap_ac after update of active on public.staff for each row
  when (new.active and not old.active and current_user = 'authenticated')
  execute function public.staff_hesap_esitle();

create or replace function public.profil_kart_esitle() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  update staff set active = new.active where profile_id = new.id and active <> new.active;
  return null;
end $$;
revoke execute on function public.profil_kart_esitle() from public, anon, authenticated;
drop trigger if exists profil_kart on public.profiles;
create trigger profil_kart after update of active on public.profiles for each row
  when (old.active is distinct from new.active) execute function public.profil_kart_esitle();

commit;
