-- v88: envanter ekranları canlı yenilenir; aynı sayıma iki kişi yazarsa ikincisine sorulur.
-- Supabase > SQL Editor'de bir kez çalıştırın. Önce v86 çalışmış olmalı. SIRA: önce bu SQL, sonra deploy.
begin;

drop function public.env_sayim_kaydet(date, text, jsonb);
create function public.env_sayim_kaydet(p_hafta date, p_ekip text, p_satirlar jsonb,
  p_kontrol boolean default false, p_onceki timestamptz default null) returns timestamptz
language plpgsql security definer set search_path = public as $$
declare v_ekip text := env_ekip();
  v_an timestamptz;
  v_hafta date := date_trunc('week', (now() at time zone 'Europe/Nicosia')::date + 1)::date; -- lib/envanter/hesap.js envHafta
begin
  if p_ekip is null or p_ekip not in ('resepsiyon','bellboy_buggy','rezidans') then raise exception 'Departman seçin.'; end if;
  if v_ekip is null or v_ekip not in ('yonetim', p_ekip) then
    raise exception 'Bu departmanın sayımını kaydetme yetkiniz yok.' using errcode = '42501';
  end if;
  if p_hafta is null or extract(isodow from p_hafta) <> 1 then raise exception 'Hafta pazartesi günü olmalı.'; end if;
  -- Talep açma ile aynı haftada yarışmasın
  perform pg_advisory_xact_lock(hashtext('env_hafta'), p_hafta - date '2000-01-01');
  if v_ekip <> 'yonetim' then
    if p_hafta not in (v_hafta, v_hafta - 7) then
      raise exception 'Yalnız bu haftanın ya da bir önceki haftanın sayımını kaydedebilirsiniz.';
    end if;
    if exists (select 1 from env_talep where hafta = p_hafta and tur = 'haftalik') then
      raise exception 'Bu haftanın talebi açıldı; sayımı yalnız yönetim değiştirebilir.';
    end if;
  end if;
  if jsonb_typeof(p_satirlar) is distinct from 'array' or jsonb_array_length(p_satirlar) = 0 then
    raise exception 'Sayım boş.';
  end if;
  if exists (select 1 from jsonb_array_elements(p_satirlar) x where coalesce(x ->> 'adet', '') !~ '^[0-9]{1,9}$') then
    raise exception 'Her ürün için adet yazın (yoksa 0).';
  end if;
  if exists (select 1 from env_urun u where u.aktif and p_ekip = any (u.ekipler)
       and not exists (select 1 from jsonb_array_elements(p_satirlar) x where x ->> 'urun_id' = u.id::text)) then
    raise exception 'Tüm ürünleri sayın (yoksa 0 yazın).';
  end if;
  if exists (select 1 from jsonb_array_elements(p_satirlar) x
       where not exists (select 1 from env_urun u where u.aktif and p_ekip = any (u.ekipler) and u.id::text = x ->> 'urun_id'))
     or (select count(*) <> count(distinct x ->> 'urun_id') from jsonb_array_elements(p_satirlar) x) then
    raise exception 'Ürün listesi değişti. Sayfayı yenileyip tekrar sayın.';
  end if;

  -- p_onceki: ekranın dayandığı kaydın zamanı (kayıt yoksa null). Arada başkası kaydettiyse dur, ekran sorar
  if p_kontrol and (select created_at from env_sayim where hafta = p_hafta and ekip = p_ekip) is distinct from p_onceki then
    raise exception 'Bu sayımı siz yazarken başkası kaydetti.' using errcode = 'EN409';
  end if;

  insert into env_sayim (hafta, ekip, created_by) values (p_hafta, p_ekip, auth.uid())
    on conflict (hafta, ekip) do update set created_by = excluded.created_by, created_at = now()
    returning created_at into v_an;
  delete from env_sayim_satir where hafta = p_hafta and ekip = p_ekip;
  insert into env_sayim_satir (hafta, ekip, urun_id, adet)
    select p_hafta, p_ekip, (x ->> 'urun_id')::uuid, (x ->> 'adet')::int from jsonb_array_elements(p_satirlar) x;

  perform env_gorev_tamamla('sayim:' || p_ekip, p_hafta);
  return v_an;
end $$;
revoke execute on function public.env_sayim_kaydet(date, text, jsonb, boolean, timestamptz) from public, anon;
grant execute on function public.env_sayim_kaydet(date, text, jsonb, boolean, timestamptz) to authenticated, service_role;

do $$
declare t text;
begin
  if not exists (select 1 from pg_publication where pubname = 'supabase_realtime') then return; end if;
  foreach t in array array['env_urun','env_sayim','env_talep'] loop
    if not exists (select 1 from pg_publication_tables where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = t) then
      execute format('alter publication supabase_realtime add table public.%I', t);
    end if;
  end loop;
end $$;

commit;
