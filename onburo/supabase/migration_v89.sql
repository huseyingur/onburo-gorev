-- v89: envanter yetki ve veri düzeltmeleri (link ekleme, belge deposu, ürün denetim kaydı, eksi giriş, talep iptali, şablon linki).
-- Supabase > SQL Editor'de bir kez çalıştırın. Önce v86 çalışmış olmalı. SIRA: önce bu SQL, sonra deploy.
begin;

-- Resepsiyonist yeni göreve bağlantı ekleyemez (şablondan üretim cron / yönetimle, security definer işlevler etkilenmez)
create policy tasks_insert_link on public.tasks as restrictive for insert to authenticated
  with check (link is null or (select public.my_role()) is distinct from 'receptionist');

-- "Hızlı şablon" da bağlantıyı saklar
alter table public.task_presets add column link text
  constraint task_presets_link_check check (link in ('sayim:resepsiyon','sayim:bellboy_buggy','sayim:rezidans','talep','teslim'));

-- Belge deposu her durumda gizli; yükleme yalnız teslim bekleyen talebin klasörüne
update storage.buckets set public = false where id = 'envanter-belge';
drop policy envanter_belge_insert on storage.objects;
create policy envanter_belge_insert on storage.objects for insert to authenticated
  with check (bucket_id = 'envanter-belge' and (select public.env_ekip()) in ('yonetim','bellboy_buggy')
    and exists (select 1 from public.env_talep t where t.teslim_at is null and t.id::text = split_part(objects.name, '/', 1)));

-- Ürün değişiklikleri denetim kaydına (etiket için `ad` alanı eklendi)
create or replace function public.audit_row() returns trigger language plpgsql security definer set search_path = public as $$
declare o jsonb; n jsonb; d jsonb; src jsonb; k text; rid uuid; nm text; lbl text; tt text;
  sys boolean := coalesce(current_setting('app.auto_assign', true), '') = '1';
  skip text[] := array['completed_at','completed_by','cancelled_at','cancelled_by','created_at','created_by','updated_at','updated_by','archived_by','email','notify_email'];
begin
  o := case when tg_op in ('UPDATE','DELETE') then to_jsonb(old) end;
  n := case when tg_op in ('INSERT','UPDATE') then to_jsonb(new) end;
  src := coalesce(n, o);
  if tg_op = 'UPDATE' then
    d := '{}'::jsonb;
    for k in select jsonb_object_keys(n) loop
      if k <> all(skip) and (n -> k) is distinct from (o -> k) then
        d := d || jsonb_build_object(k, jsonb_build_array(o -> k, n -> k));
      end if;
    end loop;
    if d = '{}'::jsonb then return null; end if;
  else
    d := src - skip;
  end if;
  begin rid := coalesce(src ->> 'id', src ->> 'task_id')::uuid; exception when others then rid := null; end;
  lbl := coalesce(src ->> 'title', src ->> 'name', src ->> 'label', src ->> 'full_name', src ->> 'ad');
  if tg_table_name in ('task_items','cash_handovers') then
    select title into tt from tasks where id = (src ->> 'task_id')::uuid;
    lbl := coalesce(lbl || ' — ', '') || coalesce(tt, '');
  end if;
  if sys then nm := 'Sistem (vardiya planı)';
  else select full_name into nm from profiles where id = auth.uid();
  end if;
  insert into audit_log(actor, actor_name, action, table_name, row_id, label, details)
    values (case when sys then null else auth.uid() end, nm, tg_op, tg_table_name, rid, lbl, d);
  return null;
end $$;
create trigger audit_env_urun after insert or update or delete on public.env_urun for each row execute function public.audit_row();

create or replace function public.env_talep_ac(p_hafta date, p_tur text, p_giris int, p_pay int, p_satirlar jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare v_id uuid;
begin
  if env_ekip() is distinct from 'yonetim' then
    raise exception 'Talebi yalnız yönetim açabilir.' using errcode = '42501';
  end if;
  if p_hafta is null or extract(isodow from p_hafta) <> 1 then raise exception 'Hafta pazartesi günü olmalı.'; end if;
  if p_tur is null or p_tur not in ('haftalik','ek') then raise exception 'Talep türü geçersiz.'; end if;
  if coalesce(p_giris, 0) < 0 or coalesce(p_pay, 0) < 0 then raise exception 'Beklenen giriş ve pay eksi olamaz.'; end if;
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

create or replace function public.env_talep_iptal(p_id uuid) returns void
language plpgsql security definer set search_path = public as $$
declare v env_talep%rowtype;
begin
  if env_ekip() is distinct from 'yonetim' then
    raise exception 'Talebi yalnız yönetim iptal edebilir.' using errcode = '42501';
  end if;
  delete from env_talep where id = p_id and teslim_at is null returning * into v;
  if not found then raise exception 'Talep bulunamadı ya da teslim alınmış.'; end if;
  -- Bu talebin tamamladığı görevler (damga = talebin açıldığı işlem anı) yeniden açılır; elle tamamlananlar kalır
  if v.tur = 'haftalik' then
    update tasks set status = 'open' where link = 'talep' and status = 'done' and completed_at = v.created_at;
  end if;
end $$;

commit;
