-- v86: Envanter takibi (ürünler, haftalık sayım, görev bağlantısı).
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

alter table public.env_urun enable row level security;
alter table public.env_sayim enable row level security;
alter table public.env_sayim_satir enable row level security;
revoke all on public.env_urun, public.env_sayim, public.env_sayim_satir from public, anon, authenticated;
grant select, insert, update on public.env_urun to authenticated;
grant select on public.env_sayim, public.env_sayim_satir to authenticated;
grant all on public.env_urun, public.env_sayim, public.env_sayim_satir to service_role;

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
      update tasks set status = 'done' where id = v_id;
    exception when raise_exception then null;
    end;
  end loop;
end $$;
revoke execute on function public.env_gorev_tamamla(text, date) from public, anon, authenticated;

-- Departman sayımı: ekibin tüm aktif ürünleri gelmeli (0 geçerli, boş değil). Yeniden kayıt öncekinin yerine geçer
create function public.env_sayim_kaydet(p_hafta date, p_ekip text, p_satirlar jsonb) returns void
language plpgsql security definer set search_path = public as $$
declare v_ekip text := env_ekip();
begin
  if p_ekip is null or p_ekip not in ('resepsiyon','bellboy_buggy','rezidans') then raise exception 'Departman seçin.'; end if;
  if v_ekip is null or v_ekip not in ('yonetim', p_ekip) then
    raise exception 'Bu departmanın sayımını kaydetme yetkiniz yok.' using errcode = '42501';
  end if;
  if p_hafta is null or extract(isodow from p_hafta) <> 1 then raise exception 'Hafta pazartesi günü olmalı.'; end if;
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

commit;
