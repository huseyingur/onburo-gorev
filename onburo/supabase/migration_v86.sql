-- v86: Envanter takibi (ürünler, haftalık sayım, talep, teslim, belge, görev bağlantısı).
-- Supabase > SQL Editor'de bir kez çalıştırın. SIRA: önce bu SQL, HEMEN ardından deploy (cron yeni `link` sütununa yazar).
begin;

-- Envanterdeki yeri: 'yonetim' | departman | null (pasif, gr ve kort envanteri göremez)
create function public.env_ekip() returns text language sql stable security definer set search_path = public as $$
  select case when role in ('admin','supervisor') then 'yonetim' else my_team() end
  from profiles where id = auth.uid() and active and user_group not in ('gr','kort') $$;
revoke execute on function public.env_ekip() from public, anon;
grant execute on function public.env_ekip() to authenticated, service_role;

-- Ürün listesi. Silinmez; kullanılmayan ürün aktif = false yapılır
create table public.env_urun (
  id uuid primary key default gen_random_uuid(),
  ad text not null unique check (length(trim(ad)) > 0),
  paket int not null default 1 check (paket > 0),
  tur text not null check (tur in ('yogunluk','sabit')),
  ekipler text[] not null default '{resepsiyon}'
    check (cardinality(ekipler) > 0 and ekipler <@ array['resepsiyon','bellboy_buggy','rezidans']),
  minimum int not null default 0 check (minimum >= 0),
  talep_miktari int check (talep_miktari > 0),
  kisi_basi numeric not null default 1 check (kisi_basi > 0),
  aktif boolean not null default true,
  constraint env_urun_sabit_check check (tur <> 'sabit' or talep_miktari is not null),
  constraint env_urun_talep_check check (talep_miktari % paket = 0)
);

-- Haftalık sayım. hafta = malların kullanılacağı haftanın pazartesisi
create table public.env_sayim (
  hafta date not null check (extract(isodow from hafta) = 1),
  ekip text not null check (ekip in ('resepsiyon','bellboy_buggy','rezidans')),
  created_by uuid default auth.uid() references public.profiles(id) on delete set null,
  created_at timestamptz not null default now(),
  primary key (hafta, ekip)
);
create table public.env_sayim_satir (
  hafta date not null,
  ekip text not null,
  urun_id uuid not null references public.env_urun(id),
  adet int not null check (adet >= 0),
  primary key (hafta, ekip, urun_id),
  foreign key (hafta, ekip) references public.env_sayim (hafta, ekip) on delete cascade
);

-- Depo talebi ('haftalik' haftada bir, 'ek' plan dışı) ve teslimi; yalnız aşağıdaki işlevlerle yazılır
create table public.env_talep (
  id uuid primary key default gen_random_uuid(),
  hafta date not null check (extract(isodow from hafta) = 1),
  tur text not null check (tur in ('haftalik','ek')),
  giris int check (giris >= 0),
  pay int check (pay >= 0),
  created_by uuid default auth.uid() references public.profiles(id) on delete set null,
  created_at timestamptz not null default now(),
  teslim_at timestamptz,
  teslim_by uuid references public.profiles(id) on delete set null,
  belge_path text
);
create unique index env_talep_haftalik on public.env_talep (hafta) where tur = 'haftalik';
create table public.env_talep_satir (
  talep_id uuid not null references public.env_talep(id) on delete cascade,
  urun_id uuid not null references public.env_urun(id),
  talep int not null check (talep >= 0),
  gelen int check (gelen >= 0),
  primary key (talep_id, urun_id)
);

alter table public.env_urun enable row level security;
alter table public.env_sayim enable row level security;
alter table public.env_sayim_satir enable row level security;
revoke all on public.env_urun, public.env_sayim, public.env_sayim_satir from public, anon, authenticated;
grant select, insert, update on public.env_urun to authenticated;
grant select on public.env_sayim, public.env_sayim_satir to authenticated;
grant all on public.env_urun, public.env_sayim, public.env_sayim_satir to service_role;

alter table public.env_talep enable row level security;
alter table public.env_talep_satir enable row level security;
revoke all on public.env_talep, public.env_talep_satir from public, anon, authenticated;
grant select on public.env_talep, public.env_talep_satir to authenticated;
grant all on public.env_talep, public.env_talep_satir to service_role;
create policy env_talep_read on public.env_talep for select to authenticated using ((select env_ekip()) in ('yonetim','bellboy_buggy'));
create policy env_talep_satir_read on public.env_talep_satir for select to authenticated using ((select env_ekip()) in ('yonetim','bellboy_buggy'));

create policy env_urun_read on public.env_urun for select to authenticated using ((select env_ekip()) is not null);
create policy env_urun_insert on public.env_urun for insert to authenticated with check ((select env_ekip()) = 'yonetim');
create policy env_urun_update on public.env_urun for update to authenticated
  using ((select env_ekip()) = 'yonetim') with check ((select env_ekip()) = 'yonetim');
-- Sayımlar: yönetim hepsini, departman yalnız kendisininkini okur; yazma yalnız env_sayim_kaydet ile
create policy env_sayim_read on public.env_sayim for select to authenticated using ((select env_ekip()) in ('yonetim', ekip));
create policy env_sayim_satir_read on public.env_sayim_satir for select to authenticated using ((select env_ekip()) in ('yonetim', ekip));

-- Görev bağlantısı; değerler lib/envanter/link.js içindeki LINKLER anahtarları
alter table public.tasks add column link text
  constraint tasks_link_check check (link in ('sayim:resepsiyon','sayim:bellboy_buggy','sayim:rezidans','talep','teslim'));
alter table public.templates add column link text
  constraint templates_link_check check (link in ('sayim:resepsiyon','sayim:bellboy_buggy','sayim:rezidans','talep','teslim'));

-- Resepsiyonist görevin bağlantısını da değiştiremez (v60 tanımı + link)
create or replace function public.guard_task_update() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is not null and my_role() is null then raise exception 'Hesap pasif.'; end if;
  if my_role() = 'receptionist' then
    if new.title is distinct from old.title or new.description is distinct from old.description
       or new.category_id is distinct from old.category_id or new.shift is distinct from old.shift
       or new.assignee is distinct from old.assignee or new.due_date is distinct from old.due_date
       or new.due_at is distinct from old.due_at or new.template_id is distinct from old.template_id
       or new.kind is distinct from old.kind or new.group_id is distinct from old.group_id
       or new.rule_id is distinct from old.rule_id or new.allowed_groups is distinct from old.allowed_groups
       or new.link is distinct from old.link then
      raise exception 'Resepsiyonistler görev bilgilerini değiştiremez.';
    end if;
    if old.status = 'cancelled' and new.status is distinct from old.status then
      raise exception 'İptal edilen görevi yalnızca yönetici veya süpervizör yeniden açabilir.';
    end if;
  end if;
  if new.status = 'done' and old.status is distinct from 'done' then
    if auth.uid() is not null and not can_do(auth.uid(), new.allowed_groups) then
      raise exception 'Bu görevi grubunuz yapamaz; siz tamamlayamazsınız.';
    end if;
    if exists (select 1 from task_items i where i.task_id = new.id and not i.done) then
      raise exception 'Önce tüm alt maddeler tamamlanmalı.';
    end if;
  end if;
  if new.kind = 'cash_handover' and new.status = 'done' and old.status is distinct from 'done'
     and not exists (select 1 from cash_handovers h where h.task_id = new.id) then
    raise exception 'Kasa devri için devreden, alan ve kasa raporu girilmeli.';
  end if;
  return new;
end $$;

-- İşi yapılan haftanın bağlantılı görevlerini tamamlar (hafta öncesindeki pazar dahil, ileri tarihliler hariç).
-- Yalnız envanter işlevleri çağırır. Görev korumaları reddederse o görev açık kalır, asıl kayıt bozulmaz
create function public.env_gorev_tamamla(p_link text, p_hafta date) returns void
language plpgsql security definer set search_path = public as $$
declare v_id uuid;
begin
  for v_id in
    select t.id from tasks t
    where t.link = p_link and t.status = 'open'
      and t.due_date between p_hafta - 1 and least(p_hafta + 6, (now() at time zone 'Europe/Nicosia')::date)
      and not exists (select 1 from task_items i where i.task_id = t.id and not i.done)
  loop
    begin
      -- Liste okunduktan sonra iptal edilen / tamamlanan göreve dokunulmaz
      update tasks set status = 'done' where id = v_id and status = 'open';
    exception when raise_exception then null;
    end;
  end loop;
end $$;
revoke execute on function public.env_gorev_tamamla(text, date) from public, anon, authenticated;

-- Departman sayımı: ekibin tüm aktif ürünleri gelmeli (0 geçerli, boş değil). Yeniden kayıt öncekinin yerine geçer
create function public.env_sayim_kaydet(p_hafta date, p_ekip text, p_satirlar jsonb) returns void
language plpgsql security definer set search_path = public as $$
declare v_ekip text := env_ekip();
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

  insert into env_sayim (hafta, ekip, created_by) values (p_hafta, p_ekip, auth.uid())
    on conflict (hafta, ekip) do update set created_by = excluded.created_by, created_at = now();
  delete from env_sayim_satir where hafta = p_hafta and ekip = p_ekip;
  insert into env_sayim_satir (hafta, ekip, urun_id, adet)
    select p_hafta, p_ekip, (x ->> 'urun_id')::uuid, (x ->> 'adet')::int from jsonb_array_elements(p_satirlar) x;

  perform env_gorev_tamamla('sayim:' || p_ekip, p_hafta);
end $$;
revoke execute on function public.env_sayim_kaydet(date, text, jsonb) from public, anon;
grant execute on function public.env_sayim_kaydet(date, text, jsonb) to authenticated, service_role;

-- Talep açar (yalnız yönetim). Miktarlar paket katı olmalı; 0 satırlar atlanır
create function public.env_talep_ac(p_hafta date, p_tur text, p_giris int, p_pay int, p_satirlar jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare v_id uuid;
begin
  if env_ekip() is distinct from 'yonetim' then
    raise exception 'Talebi yalnız yönetim açabilir.' using errcode = '42501';
  end if;
  if p_hafta is null or extract(isodow from p_hafta) <> 1 then raise exception 'Hafta pazartesi günü olmalı.'; end if;
  if p_tur is null or p_tur not in ('haftalik','ek') then raise exception 'Talep türü geçersiz.'; end if;
  if jsonb_typeof(p_satirlar) is distinct from 'array'
     or exists (select 1 from jsonb_array_elements(p_satirlar) x where coalesce(x ->> 'talep', '') !~ '^[0-9]{1,9}$') then
    raise exception 'Talep miktarları geçersiz.';
  end if;
  if exists (select 1 from jsonb_array_elements(p_satirlar) x
       where not exists (select 1 from env_urun u where u.aktif and u.id::text = x ->> 'urun_id'))
     or (select count(*) <> count(distinct x ->> 'urun_id') from jsonb_array_elements(p_satirlar) x) then
    raise exception 'Ürün listesi değişti. Sayfayı yenileyip tekrar deneyin.';
  end if;
  if exists (select 1 from jsonb_array_elements(p_satirlar) x join env_urun u on u.id::text = x ->> 'urun_id'
       where (x ->> 'talep')::int % u.paket <> 0) then
    raise exception 'Talep miktarı paket adedinin katı olmalı.';
  end if;
  if not exists (select 1 from jsonb_array_elements(p_satirlar) x where (x ->> 'talep')::int > 0) then
    raise exception 'Talep boş.';
  end if;

  perform pg_advisory_xact_lock(hashtext('env_hafta'), p_hafta - date '2000-01-01');
  if p_tur = 'haftalik' and exists (select 1 from env_talep where hafta = p_hafta and tur = 'haftalik') then
    raise exception 'Bu haftanın talebi zaten açıldı.';
  end if;
  insert into env_talep (hafta, tur, giris, pay, created_by) values (p_hafta, p_tur, p_giris, p_pay, auth.uid())
    returning id into v_id;
  insert into env_talep_satir (talep_id, urun_id, talep)
    select v_id, (x ->> 'urun_id')::uuid, (x ->> 'talep')::int from jsonb_array_elements(p_satirlar) x
    where (x ->> 'talep')::int > 0;

  if p_tur = 'haftalik' then perform env_gorev_tamamla('talep', p_hafta); end if;
  return v_id;
end $$;
revoke execute on function public.env_talep_ac(date, text, int, int, jsonb) from public, anon;
grant execute on function public.env_talep_ac(date, text, int, int, jsonb) to authenticated, service_role;

-- Yanlış açılan talep, teslim alınmadıysa silinir (yalnız yönetim)
create function public.env_talep_iptal(p_id uuid) returns void
language plpgsql security definer set search_path = public as $$
begin
  if env_ekip() is distinct from 'yonetim' then
    raise exception 'Talebi yalnız yönetim iptal edebilir.' using errcode = '42501';
  end if;
  delete from env_talep where id = p_id and teslim_at is null;
  if not found then raise exception 'Talep bulunamadı ya da teslim alınmış.'; end if;
end $$;
revoke execute on function public.env_talep_iptal(uuid) from public, anon;
grant execute on function public.env_talep_iptal(uuid) to authenticated, service_role;

-- Teslim alma (yönetim veya bellteam, bir kez): her satır için gelen adet ve depoya yüklenmiş imzalı belge
create function public.env_teslim_al(p_id uuid, p_satirlar jsonb, p_belge text) returns void
language plpgsql security definer set search_path = public as $$
declare v_talep env_talep%rowtype;
begin
  if coalesce(env_ekip(), '') not in ('yonetim','bellboy_buggy') then
    raise exception 'Teslim alma yetkiniz yok.' using errcode = '42501';
  end if;
  select * into v_talep from env_talep where id = p_id for update;
  if not found then raise exception 'Talep bulunamadı.'; end if;
  if v_talep.teslim_at is not null then raise exception 'Bu talep zaten teslim alındı.'; end if;
  if jsonb_typeof(p_satirlar) is distinct from 'array'
     or exists (select 1 from jsonb_array_elements(p_satirlar) x where coalesce(x ->> 'gelen', '') !~ '^[0-9]{1,9}$') then
    raise exception 'Her ürün için gelen adedi yazın (gelmediyse 0).';
  end if;
  if exists (select 1 from env_talep_satir s where s.talep_id = p_id
       and not exists (select 1 from jsonb_array_elements(p_satirlar) x where x ->> 'urun_id' = s.urun_id::text))
     or exists (select 1 from jsonb_array_elements(p_satirlar) x
       where not exists (select 1 from env_talep_satir s where s.talep_id = p_id and s.urun_id::text = x ->> 'urun_id'))
     or (select count(*) <> count(distinct x ->> 'urun_id') from jsonb_array_elements(p_satirlar) x) then
    raise exception 'Teslim satırları taleple uyuşmuyor. Sayfayı yenileyip tekrar deneyin.';
  end if;
  if p_belge is null or not starts_with(p_belge, p_id::text || '/')
     or not exists (select 1 from storage.objects where bucket_id = 'envanter-belge' and name = p_belge) then
    raise exception 'İmzalı teslim belgesi yüklenmeden teslim alınamaz.';
  end if;

  update env_talep_satir s set gelen = (x ->> 'gelen')::int
    from jsonb_array_elements(p_satirlar) x where s.talep_id = p_id and s.urun_id::text = x ->> 'urun_id';
  update env_talep set teslim_at = now(), teslim_by = auth.uid(), belge_path = p_belge where id = p_id;

  if v_talep.tur = 'haftalik' then perform env_gorev_tamamla('teslim', v_talep.hafta); end if;
end $$;
revoke execute on function public.env_teslim_al(uuid, jsonb, text) from public, anon;
grant execute on function public.env_teslim_al(uuid, jsonb, text) to authenticated, service_role;

-- İmzalı teslim belgesi deposu: özel, en çok 5 MB, JPEG veya PDF. Yalnız yönetim ve bellteam okur / yükler; silme yok
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('envanter-belge', 'envanter-belge', false, 5242880, array['image/jpeg','application/pdf'])
on conflict (id) do nothing;
create policy envanter_belge_read on storage.objects for select to authenticated
  using (bucket_id = 'envanter-belge' and (select public.env_ekip()) in ('yonetim','bellboy_buggy'));
create policy envanter_belge_insert on storage.objects for insert to authenticated
  with check (bucket_id = 'envanter-belge' and (select public.env_ekip()) in ('yonetim','bellboy_buggy'));

commit;
