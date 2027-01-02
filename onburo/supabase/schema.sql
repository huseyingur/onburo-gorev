-- Güncel şema (v1 … v57, vardiya üretici, personel kartı). Yeni kurulum için Supabase > SQL Editor'de baştan sona çalıştırın.
-- Bu dosyada YOK (bilinçli): v33–v38 (eğitim modülü; v39 ile kaldırıldı, tekrar eklenmez), v54 (içeriği v75 bölümünde),
--   v49 ve v50 için ayrı migration dosyası yoktur; SQL'leri yalnızca bu dosyadadır.
-- v29–v32, v57, vardiya üretici ve personel kartı bölümleri dosyanın SONUNDA (en alttaki "sonradan eklenen bölümler" başlığı).
-- Sonraki değişiklikler migration_vN.sql dosyalarıyla yapılır; her biri burada da ilgili bölüme eklenir.
create table profiles (
  id uuid primary key references auth.users on delete cascade,
  full_name text not null default '',
  email text,
  role text not null default 'receptionist' check (role in ('admin','supervisor','receptionist')),
  active boolean not null default true,
  username text,
  notify_email text
);
create unique index profiles_username_key on profiles (lower(username));

create table categories (id serial primary key, name text not null unique);
insert into categories(name) values ('Operasyon'),('Misafir İlişkileri'),('İdari');

create table templates (
  id uuid primary key default gen_random_uuid(),
  title text not null, description text,
  category_id int references categories(id),
  shift text not null check (shift in ('A','B','C')),
  assignee uuid references profiles(id),
  recurrence text not null check (recurrence in ('daily','weekly','monthly_first','monthly_last')),
  weekdays int[] not null default '{1,2,3,4,5,6,7}',  -- 1=Pzt ... 7=Paz
  active boolean not null default true,
  due_time time
);
create table tasks (
  id uuid primary key default gen_random_uuid(),
  title text not null, description text,
  category_id int references categories(id),
  shift text not null check (shift in ('A','B','C')),
  assignee uuid references profiles(id),
  due_date date not null,
  due_at timestamptz,
  status text not null default 'open' check (status in ('open','done','cancelled')),
  completed_at timestamptz,
  cancel_reason text,
  cancelled_at timestamptz,
  cancelled_by uuid references profiles(id),
  template_id uuid references templates(id) on delete set null,
  created_by uuid references profiles(id) default auth.uid(),
  created_at timestamptz not null default now(),
  unique (template_id, due_date),
  constraint tasks_cancel_reason_check check (status <> 'cancelled' or length(trim(coalesce(cancel_reason, ''))) >= 3)
);
create index on tasks (due_date, shift);
create index on tasks (assignee, due_date);

create table task_presets (
  id uuid primary key default gen_random_uuid(),
  name text not null, title text not null, description text,
  category_id int references categories(id),
  shift text check (shift in ('A','B','C')),
  assignee uuid references profiles(id),
  due_n int,
  due_unit text check (due_unit in ('saat','gün')),
  created_by uuid references profiles(id) default auth.uid(),
  created_at timestamptz not null default now()
);
create table task_notes (
  id uuid primary key default gen_random_uuid(),
  task_id uuid not null references tasks(id),
  author uuid not null references profiles(id) default auth.uid(),
  body text not null check (length(trim(body)) > 0),
  created_at timestamptz not null default now()
);

-- Yeni kullanici eklenince profil olustur
create function handle_new_user() returns trigger language plpgsql security definer set search_path = public as $$
begin
  insert into profiles(id, email, full_name) values (new.id, new.email, coalesce(new.raw_user_meta_data->>'full_name',''));
  return new;
end $$;
create trigger on_auth_user_created after insert on auth.users for each row execute function handle_new_user();

create function my_role() returns text language sql stable security definer set search_path = public as $$
  select role from profiles where id = auth.uid() and active $$;

-- Resepsiyonistler görev bilgilerini değiştiremez; pasif kullanıcılar hiçbir şey yapamaz
create function guard_task_update() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is not null and my_role() is null then
    raise exception 'Hesap pasif.';
  end if;
  if my_role() = 'receptionist' then
    if new.title is distinct from old.title or new.description is distinct from old.description
       or new.category_id is distinct from old.category_id or new.shift is distinct from old.shift
       or new.assignee is distinct from old.assignee or new.due_date is distinct from old.due_date
       or new.due_at is distinct from old.due_at or new.template_id is distinct from old.template_id then
      raise exception 'Resepsiyonistler görev bilgilerini değiştiremez.';
    end if;
    if old.status = 'cancelled' and new.status is distinct from old.status then
      raise exception 'İptal edilen görevi yalnızca yönetici veya süpervizör yeniden açabilir.';
    end if;
  end if;
  return new;
end $$;
create trigger tasks_guard before update on tasks for each row execute function guard_task_update();

revoke execute on function guard_task_update(), handle_new_user() from public, anon, authenticated;
revoke execute on function my_role() from public, anon;
grant execute on function my_role() to authenticated;

alter table profiles enable row level security;
alter table categories enable row level security;
alter table templates enable row level security;
alter table tasks enable row level security;
alter table task_presets enable row level security;
alter table task_notes enable row level security;

create policy "profiles_read" on profiles for select to authenticated using (true);
create policy "profiles_admin" on profiles for update to authenticated using (my_role()='admin');
create policy "cat_read" on categories for select to authenticated using (true);
create policy "cat_admin" on categories for all to authenticated using (my_role()='admin') with check (my_role()='admin');
create policy "tpl_manage" on templates for all to authenticated
  using (my_role() in ('admin','supervisor')) with check (my_role() in ('admin','supervisor'));
create policy "presets_manage" on task_presets for all to authenticated
  using (my_role() in ('admin','supervisor')) with check (my_role() in ('admin','supervisor'));
create policy "tasks_read" on tasks for select to authenticated
  using (my_role() is not null and (my_role() in ('admin','supervisor') or assignee = auth.uid()));
create policy "tasks_insert" on tasks for insert to authenticated with check (my_role() in ('admin','supervisor'));
create policy "tasks_update" on tasks for update to authenticated
  using (my_role() is not null and (my_role() in ('admin','supervisor') or assignee = auth.uid()))
  with check (my_role() is not null and (my_role() in ('admin','supervisor') or assignee = auth.uid()));
create policy "tasks_delete" on tasks for delete to authenticated using (my_role() in ('admin','supervisor'));
create policy "notes_read" on task_notes for select to authenticated
  using (exists (select 1 from tasks t where t.id = task_notes.task_id));
create policy "notes_insert" on task_notes for insert to authenticated
  with check (my_role() is not null and author = auth.uid() and exists (
    select 1 from tasks t where t.id = task_notes.task_id
      and (t.assignee = auth.uid() or my_role() in ('admin','supervisor'))));

-- ILK ADMIN: kullaniciyi Authentication > Users'tan ekledikten sonra:
-- update profiles set role='admin', full_name='Adiniz Soyadiniz' where email='sizin@mailiniz.com';

-- ===== v5: profil iletişim alanları yalnızca sunucudan okunur =====
revoke select on public.profiles from anon, authenticated;
grant select (id, full_name, username, role, active) on public.profiles to authenticated;
-- Canlı yenileme (v4)
alter publication supabase_realtime add table public.tasks, public.task_notes;

-- ===== v6: checklist, yönetime özel kategori, kasa devri (migration_v6.sql ile aynı) =====
-- v6: Checklist alt maddeleri, yönetime özel kategori, kasa devri (devreden / alan / JPEG rapor).
-- UYGULAMA SIRASI: önce bu SQL, hemen ardından yeni kodun deploy'u. Eski kod bu SQL ile çalışmaya devam eder
-- (yeni sütunlar varsayılanlı, yeni tablolar isteğe bağlı), ancak Yönetim kategorisindeki görevleri atanmamış kullanıcı göremez.

-- 1) Kategoriler: yönetime özel işareti + yeni kategoriler
alter table categories add column if not exists mgr_only boolean not null default false;
insert into categories(name, mgr_only) values ('Yönetim', true), ('Checklist', false) on conflict (name) do nothing;

-- 2) Görev türü (normal / kasa devri)
alter table templates add column if not exists kind text not null default 'normal' check (kind in ('normal','cash_handover'));
alter table tasks add column if not exists kind text not null default 'normal' check (kind in ('normal','cash_handover'));

-- 3) Alt maddeler (şablonda tanımlanır, görev üretilince kopyalanır)
create table template_items (
  id uuid primary key default gen_random_uuid(),
  template_id uuid not null references templates(id) on delete cascade,
  label text not null check (length(trim(label)) > 0),
  assignee uuid references profiles(id) on delete set null,
  sort int not null default 0
);
create table task_items (
  id uuid primary key default gen_random_uuid(),
  task_id uuid not null references tasks(id) on delete cascade,
  label text not null check (length(trim(label)) > 0),
  assignee uuid references profiles(id) on delete set null,
  sort int not null default 0,
  done boolean not null default false
);
create index on template_items (template_id);
create index on task_items (task_id);
create index on task_items (assignee);

-- 4) Kasa devri kaydı
create table cash_handovers (
  task_id uuid primary key references tasks(id) on delete cascade,
  giver uuid not null references profiles(id),
  receiver uuid not null references profiles(id),
  report_path text not null,
  created_by uuid references profiles(id) default auth.uid(),
  created_at timestamptz not null default now(),
  check (giver <> receiver)
);

-- Bu projede yeni tablolara Data API yetkisi otomatik verilmez: açıkça verin (satır erişimini RLS sınırlar)
revoke all on template_items, task_items, cash_handovers from anon;
grant select, insert, update, delete on template_items, task_items, cash_handovers to authenticated;
grant all on template_items, task_items, cash_handovers to service_role;

-- 5) Yardımcı fonksiyonlar
-- Kategori bu kullanıcıya görünür mü? (yönetime özel kategoriyi yalnızca admin/süpervizör görür)
create function cat_visible(cat int) returns boolean language sql stable security definer set search_path = public as $$
  select my_role() is not null and (
    my_role() in ('admin','supervisor')
    or cat is null
    or not exists (select 1 from categories c where c.id = cat and c.mgr_only)) $$;
revoke execute on function cat_visible(int) from public, anon;
grant execute on function cat_visible(int) to authenticated;

-- Şablondan görev üretilince alt maddeleri kopyala (cron ve istemci aynı yolu kullanır)
create function copy_template_items() returns trigger language plpgsql security definer set search_path = public as $$
begin
  insert into task_items(task_id, label, assignee, sort)
    select new.id, label, assignee, sort from template_items where template_id = new.template_id;
  return new;
end $$;
revoke execute on function copy_template_items() from public, anon, authenticated;
create trigger tasks_copy_items after insert on tasks for each row when (new.template_id is not null) execute function copy_template_items();

-- 6) Görev koruması: tür değişmez (resepsiyonist), kasa devri kayıt olmadan tamamlanamaz
create or replace function public.guard_task_update() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is not null and my_role() is null then
    raise exception 'Hesap pasif.';
  end if;
  if my_role() = 'receptionist' then
    if new.title is distinct from old.title or new.description is distinct from old.description
       or new.category_id is distinct from old.category_id or new.shift is distinct from old.shift
       or new.assignee is distinct from old.assignee or new.due_date is distinct from old.due_date
       or new.due_at is distinct from old.due_at or new.template_id is distinct from old.template_id
       or new.kind is distinct from old.kind then
      raise exception 'Resepsiyonistler görev bilgilerini değiştiremez.';
    end if;
    if old.status = 'cancelled' and new.status is distinct from old.status then
      raise exception 'İptal edilen görevi yalnızca yönetici veya süpervizör yeniden açabilir.';
    end if;
  end if;
  if new.kind = 'cash_handover' and new.status = 'done' and old.status is distinct from 'done'
     and not exists (select 1 from cash_handovers h where h.task_id = new.id) then
    raise exception 'Kasa devri için devreden, alan ve kasa raporu girilmeli.';
  end if;
  return new;
end $$;

-- Alt madde koruması: resepsiyonist yalnızca "done" alanını değiştirebilir
create function guard_item_update() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if my_role() = 'receptionist' and (new.task_id is distinct from old.task_id or new.label is distinct from old.label
     or new.assignee is distinct from old.assignee or new.sort is distinct from old.sort) then
    raise exception 'Resepsiyonistler alt madde bilgilerini değiştiremez.';
  end if;
  return new;
end $$;
revoke execute on function guard_item_update() from public, anon, authenticated;
create trigger task_items_guard before update on task_items for each row execute function guard_item_update();

-- 7) RLS: herkes her görevi görür (yönetime özel kategori hariç)
alter table template_items enable row level security;
alter table task_items enable row level security;
alter table cash_handovers enable row level security;

drop policy tasks_read on tasks;
create policy tasks_read on tasks for select to authenticated using (cat_visible(category_id));

drop policy tasks_update on tasks;
create policy tasks_update on tasks for update to authenticated
  using (cat_visible(category_id) and (
    my_role() in ('admin','supervisor') or assignee = auth.uid()
    or exists (select 1 from task_items i where i.task_id = tasks.id and i.assignee = auth.uid())
    or exists (select 1 from cash_handovers h where h.task_id = tasks.id and (h.giver = auth.uid() or h.receiver = auth.uid()))))
  with check (cat_visible(category_id) and (
    my_role() in ('admin','supervisor') or assignee = auth.uid()
    or exists (select 1 from task_items i where i.task_id = tasks.id and i.assignee = auth.uid())
    or exists (select 1 from cash_handovers h where h.task_id = tasks.id and (h.giver = auth.uid() or h.receiver = auth.uid()))));

create policy "tpl_items_manage" on template_items for all to authenticated
  using (my_role() in ('admin','supervisor')) with check (my_role() in ('admin','supervisor'));

create policy "items_read" on task_items for select to authenticated
  using (exists (select 1 from tasks t where t.id = task_items.task_id));
create policy "items_manage" on task_items for all to authenticated
  using (my_role() in ('admin','supervisor')) with check (my_role() in ('admin','supervisor'));
create policy "items_tick" on task_items for update to authenticated
  using (my_role() is not null and assignee = auth.uid() and exists (select 1 from tasks t where t.id = task_items.task_id))
  with check (assignee = auth.uid());

create policy "cash_read" on cash_handovers for select to authenticated
  using (exists (select 1 from tasks t where t.id = cash_handovers.task_id));
create policy "cash_write" on cash_handovers for insert to authenticated
  with check (my_role() is not null and exists (select 1 from tasks t where t.id = cash_handovers.task_id and t.kind = 'cash_handover')
    and (my_role() in ('admin','supervisor') or giver = auth.uid() or receiver = auth.uid()));
create policy "cash_edit" on cash_handovers for update to authenticated
  using (my_role() in ('admin','supervisor') or giver = auth.uid() or receiver = auth.uid())
  with check (my_role() in ('admin','supervisor') or giver = auth.uid() or receiver = auth.uid());

-- 8) Kasa raporu deposu (özel, yalnızca JPEG, en fazla 2 MB; giriş yapmış aktif herkes görür)
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('kasa-raporlari', 'kasa-raporlari', false, 2097152, array['image/jpeg'])
on conflict (id) do nothing;
create policy "kasa_rapor_read" on storage.objects for select to authenticated
  using (bucket_id = 'kasa-raporlari' and my_role() is not null);
create policy "kasa_rapor_insert" on storage.objects for insert to authenticated
  with check (bucket_id = 'kasa-raporlari' and my_role() is not null);
create policy "kasa_rapor_delete" on storage.objects for delete to authenticated
  using (bucket_id = 'kasa-raporlari' and my_role() in ('admin','supervisor'));

-- 9) Canlı yenileme
alter publication supabase_realtime add table public.task_items, public.cash_handovers;


-- ===== v8: Grup (BEO) =====

-- 1) Kategori ve tablolar
insert into categories(name, mgr_only) values ('Grup', false) on conflict (name) do nothing;

create table beo_groups (
  id uuid primary key default gen_random_uuid(),
  name text not null check (length(trim(name)) > 0),
  beo_no text,
  arrival date not null,            -- ilk misafir giriş günü
  departure date not null,          -- son misafir çıkış günü
  wristband text,                   -- bileklik rengi (sonradan doldurulur)
  note text,
  status text not null default 'active' check (status in ('active','cancelled')),
  created_by uuid references profiles(id) default auth.uid(),
  created_at timestamptz not null default now(),
  check (departure >= arrival)
);
create index on beo_groups (arrival);

create table group_rules (
  id uuid primary key default gen_random_uuid(),
  title text not null check (length(trim(title)) > 0),
  when_type text not null check (when_type in ('arrival','daily','departure')),
  offset_days int not null default 0,   -- ilk giriş / son çıkış gününe göre kayma (örn. -1: bir gün önce); "her gün" için yok sayılır
  shift text not null default 'A' check (shift in ('A','B','C')),
  assignee uuid references profiles(id) on delete set null,
  active boolean not null default true,
  sort int not null default 0
);

alter table tasks add column group_id uuid references beo_groups(id) on delete cascade;
alter table tasks add column rule_id uuid references group_rules(id) on delete set null;
create unique index tasks_group_rule_date_key on tasks (group_id, rule_id, due_date) where group_id is not null and rule_id is not null;
create index on tasks (group_id);

-- Bu projede yeni tablolara Data API yetkisi otomatik verilmez
revoke all on beo_groups, group_rules from anon;
grant select, insert, update, delete on beo_groups, group_rules to authenticated;
grant all on beo_groups, group_rules to service_role;

-- 2) Hazır kurallar (Ayarlar > Grup görev kuralları'ndan değiştirilebilir)
insert into group_rules(title, when_type, sort) values
  ('Sanal folyo oluştur', 'arrival', 1),
  ('Mutabakat dosyası oluştur', 'arrival', 2),
  ('Grup bileklik rengini belirle', 'arrival', 3),
  ('Günlük inhouse mailini gönder', 'daily', 4),
  ('Günlük mutabakat tablosunu güncelle', 'daily', 5),
  ('Mutabakatı kapat', 'departure', 6);

-- 3) Bir grup için üretilmesi gereken görevler
-- "Her gün" görevleri: ilk giriş gününden çıkış gününün bir önceki gününe kadar; geçmiş günler üretilmez.
create function group_wanted(gid uuid) returns table(rule_id uuid, title text, shift text, assignee uuid, dt date)
language sql stable security definer set search_path = public as $$
  with g as (select * from beo_groups where id = gid and status = 'active'),
       td as (select (now() at time zone 'Europe/Nicosia')::date as today)
  select r.id, r.title, r.shift, r.assignee, (g.arrival + r.offset_days) from group_rules r, g where r.active and r.when_type = 'arrival'
  union all
  select r.id, r.title, r.shift, r.assignee, (g.departure + r.offset_days) from group_rules r, g where r.active and r.when_type = 'departure'
  union all
  select r.id, r.title, r.shift, r.assignee, s::date
    from group_rules r, g, td,
         generate_series(greatest(g.arrival, td.today)::timestamp, (g.departure - 1)::timestamp, interval '1 day') s
    where r.active and r.when_type = 'daily'
$$;
revoke execute on function group_wanted(uuid) from public, anon, authenticated;

-- Görevleri üret / güncelle (güvenle tekrar çalıştırılabilir; tamamlanan ve geçmiş görevlere dokunmaz)
create function generate_group_tasks(gid uuid) returns int
language plpgsql security definer set search_path = public as $$
declare g beo_groups; cat int; n int; today date := (now() at time zone 'Europe/Nicosia')::date;
begin
  if my_role() is null or my_role() not in ('admin','supervisor') then raise exception 'Yetkisiz.'; end if;
  select * into g from beo_groups where id = gid;
  if not found then raise exception 'Grup bulunamadı.'; end if;
  select id into cat from categories where name = 'Grup';

  if g.status = 'cancelled' then
    update tasks set status = 'cancelled', cancel_reason = 'Grup iptal edildi', cancelled_at = now(), cancelled_by = auth.uid()
      where group_id = gid and rule_id is not null and status = 'open';
    return 0;
  end if;

  -- grup tekrar aktif edildiyse, iptal nedeniyle kapanan görevleri yeniden üret
  delete from tasks where group_id = gid and rule_id is not null and status = 'cancelled' and cancel_reason = 'Grup iptal edildi';

  -- tarihler / kurallar değiştiyse artık gerekmeyen (bugün ve sonrası) açık görevleri sil
  delete from tasks t where t.group_id = gid and t.rule_id is not null and t.status = 'open' and t.due_date >= today
    and not exists (select 1 from group_wanted(gid) w where w.rule_id = t.rule_id and w.dt = t.due_date);

  -- grup adı veya kural başlığı değiştiyse açık görevlerin başlığını güncelle
  update tasks t set title = g.name || ': ' || r.title from group_rules r
    where t.group_id = gid and t.rule_id = r.id and t.status = 'open' and t.title is distinct from g.name || ': ' || r.title;

  insert into tasks(title, category_id, shift, assignee, due_date, due_at, group_id, rule_id)
    select g.name || ': ' || w.title, cat, w.shift, w.assignee, w.dt,
           ((case when w.shift = 'C' then w.dt + 1 else w.dt end)::timestamp + (case w.shift when 'A' then time '16:00' when 'B' then time '23:59' else time '08:00' end)) at time zone 'Europe/Nicosia', -- C: ertesi sabah 08:00
           gid, w.rule_id
    from group_wanted(gid) w
    on conflict (group_id, rule_id, due_date) where group_id is not null and rule_id is not null do nothing;
  get diagnostics n = row_count;
  return n;
end $$;
revoke execute on function generate_group_tasks(uuid) from public, anon;
grant execute on function generate_group_tasks(uuid) to authenticated;

-- 4) Korumalar
-- Görev: resepsiyonist grup bağlantısını da değiştiremez
create or replace function public.guard_task_update() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is not null and my_role() is null then
    raise exception 'Hesap pasif.';
  end if;
  if my_role() = 'receptionist' then
    if new.title is distinct from old.title or new.description is distinct from old.description
       or new.category_id is distinct from old.category_id or new.shift is distinct from old.shift
       or new.assignee is distinct from old.assignee or new.due_date is distinct from old.due_date
       or new.due_at is distinct from old.due_at or new.template_id is distinct from old.template_id
       or new.kind is distinct from old.kind or new.group_id is distinct from old.group_id
       or new.rule_id is distinct from old.rule_id then
      raise exception 'Resepsiyonistler görev bilgilerini değiştiremez.';
    end if;
    if old.status = 'cancelled' and new.status is distinct from old.status then
      raise exception 'İptal edilen görevi yalnızca yönetici veya süpervizör yeniden açabilir.';
    end if;
  end if;
  if new.kind = 'cash_handover' and new.status = 'done' and old.status is distinct from 'done'
     and not exists (select 1 from cash_handovers h where h.task_id = new.id) then
    raise exception 'Kasa devri için devreden, alan ve kasa raporu girilmeli.';
  end if;
  return new;
end $$;

-- Grup: resepsiyonist yalnızca bileklik rengini ve notu güncelleyebilir
create function guard_group_update() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if my_role() = 'receptionist' and (new.name is distinct from old.name or new.beo_no is distinct from old.beo_no
     or new.arrival is distinct from old.arrival or new.departure is distinct from old.departure or new.status is distinct from old.status) then
    raise exception 'Resepsiyonistler yalnızca bileklik rengini ve notu güncelleyebilir.';
  end if;
  return new;
end $$;
revoke execute on function guard_group_update() from public, anon, authenticated;
create trigger beo_groups_guard before update on beo_groups for each row execute function guard_group_update();

-- 5) RLS: herkes grupları görür; ekleme/silme yönetimde; güncelleme herkeste (kısıt yukarıdaki tetikleyicide)
alter table beo_groups enable row level security;
alter table group_rules enable row level security;
create policy "groups_read" on beo_groups for select to authenticated using (my_role() is not null);
create policy "groups_insert" on beo_groups for insert to authenticated with check (my_role() in ('admin','supervisor'));
create policy "groups_update" on beo_groups for update to authenticated using (my_role() is not null) with check (my_role() is not null);
create policy "groups_delete" on beo_groups for delete to authenticated using (my_role() in ('admin','supervisor'));
create policy "rules_manage" on group_rules for all to authenticated
  using (my_role() in ('admin','supervisor')) with check (my_role() in ('admin','supervisor'));

-- 6) Canlı yenileme
alter publication supabase_realtime add table public.beo_groups;


-- ===== v9: giriş denemesi sınırı (migration_v9.sql ile aynı) =====
-- v9: Giriş denemesi sınırı (PIN kaba kuvvet koruması). Yalnızca sunucu (service_role) erişir.
-- UYGULAMA SIRASI: önce bu SQL, sonra kod. Eski kod bu tabloyu kullanmaz.
create table login_attempts (
  id bigint generated always as identity primary key,
  key text not null,                       -- 'u:<kullanıcı>' veya 'ip:<adres>'
  at timestamptz not null default now()
);
create index on login_attempts (key, at);
alter table login_attempts enable row level security;   -- politika yok: istemci erişemez
revoke all on login_attempts from anon, authenticated;
grant all on login_attempts to service_role;


-- ===== v11: Grup bilgileri, grup görevleri yalnızca yönetime =====
alter table beo_groups
  add column rooms int check (rooms is null or rooms >= 0),
  add column pax int check (pax is null or pax >= 0),
  add column sector text,
  add column company text,
  add column agency text,
  add column agency_contact_name text,
  add column agency_contact text,
  add column has_meeting boolean not null default false,
  add column meal_payer text check (meal_payer in ('agency','guest')),   -- ekstra yemekleri kim öder
  add column meal_notes text,
  add column events text;

update categories set mgr_only = true where name = 'Grup';

-- Resepsiyonist yalnızca bileklik rengi ve notu değiştirebilir (diğer tüm alanlar korumalı)
create or replace function guard_group_update() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if my_role() = 'receptionist' and (to_jsonb(new) - 'wristband' - 'note') is distinct from (to_jsonb(old) - 'wristband' - 'note') then
    raise exception 'Resepsiyonistler yalnızca bileklik rengini ve notu güncelleyebilir.';
  end if;
  return new;
end $$;

-- Üretilen görevler resepsiyonistlere atanmaz (kural sorumlusu resepsiyonistse atanmamış kalır)
create or replace function generate_group_tasks(gid uuid) returns int
language plpgsql security definer set search_path = public as $$
declare g beo_groups; cat int; n int; today date := (now() at time zone 'Europe/Nicosia')::date;
begin
  if my_role() is null or my_role() not in ('admin','supervisor') then raise exception 'Yetkisiz.'; end if;
  select * into g from beo_groups where id = gid;
  if not found then raise exception 'Grup bulunamadı.'; end if;
  select id into cat from categories where name = 'Grup';
  if g.status = 'cancelled' then
    update tasks set status = 'cancelled', cancel_reason = 'Grup iptal edildi', cancelled_at = now(), cancelled_by = auth.uid()
      where group_id = gid and rule_id is not null and status = 'open';
    return 0;
  end if;
  delete from tasks where group_id = gid and rule_id is not null and status = 'cancelled' and cancel_reason = 'Grup iptal edildi';
  delete from tasks t where t.group_id = gid and t.rule_id is not null and t.status = 'open' and t.due_date >= today
    and not exists (select 1 from group_wanted(gid) w where w.rule_id = t.rule_id and w.dt = t.due_date);
  update tasks t set title = g.name || ': ' || r.title from group_rules r
    where t.group_id = gid and t.rule_id = r.id and t.status = 'open' and t.title is distinct from g.name || ': ' || r.title;
  insert into tasks(title, category_id, shift, assignee, due_date, due_at, group_id, rule_id)
    select g.name || ': ' || w.title, cat, w.shift,
           case when exists (select 1 from profiles p where p.id = w.assignee and p.role = 'receptionist') then null else w.assignee end,
           w.dt,
           ((case when w.shift = 'C' then w.dt + 1 else w.dt end)::timestamp
             + (case w.shift when 'A' then time '16:00' when 'B' then time '23:59' else time '08:00' end)) at time zone 'Europe/Nicosia',
           gid, w.rule_id
    from group_wanted(gid) w
    on conflict (group_id, rule_id, due_date) where group_id is not null and rule_id is not null do nothing;
  get diagnostics n = row_count;
  return n;
end $$;


-- ===== v12: alt madde kuralları =====
drop policy items_tick on task_items;
create policy items_tick on task_items for update to authenticated
  using (my_role() is not null and exists (select 1 from tasks t where t.id = task_items.task_id))
  with check (my_role() is not null);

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
       or new.rule_id is distinct from old.rule_id then
      raise exception 'Resepsiyonistler görev bilgilerini değiştiremez.';
    end if;
    if old.status = 'cancelled' and new.status is distinct from old.status then
      raise exception 'İptal edilen görevi yalnızca yönetici veya süpervizör yeniden açabilir.';
    end if;
  end if;
  if new.status = 'done' and old.status is distinct from 'done'
     and exists (select 1 from task_items i where i.task_id = new.id and not i.done) then
    raise exception 'Önce tüm alt maddeler tamamlanmalı.';
  end if;
  if new.kind = 'cash_handover' and new.status = 'done' and old.status is distinct from 'done'
     and not exists (select 1 from cash_handovers h where h.task_id = new.id) then
    raise exception 'Kasa devri için devreden, alan ve kasa raporu girilmeli.';
  end if;
  return new;
end $$;

create function sync_task_from_items() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if new.done is not distinct from old.done then return new; end if;
  if new.done then
    if not exists (select 1 from task_items where task_id = new.task_id and not done) then
      update tasks set status = 'done', completed_at = now() where id = new.task_id and status = 'open' and kind = 'normal';
    end if;
  else
    update tasks set status = 'open', completed_at = null where id = new.task_id and status = 'done' and kind = 'normal';
  end if;
  return new;
end $$;
revoke execute on function sync_task_from_items() from public, anon, authenticated;
create trigger task_items_sync after update of done on task_items for each row execute function sync_task_from_items();


-- ===== v13: devir notları, denetim kaydı =====
create table handover_notes (
  id uuid primary key default gen_random_uuid(),
  from_shift text not null check (from_shift in ('A','B','C')),
  body text not null check (length(trim(body)) > 0 and length(body) <= 2000),
  created_by uuid references profiles(id) on delete set null default auth.uid(),
  created_at timestamptz not null default now()
);
create index on handover_notes (created_at desc);
revoke all on handover_notes from anon;
grant select, insert, delete on handover_notes to authenticated;
grant all on handover_notes to service_role;
alter table handover_notes enable row level security;
create policy "notes_read" on handover_notes for select to authenticated using (my_role() is not null);
create policy "notes_insert" on handover_notes for insert to authenticated with check (my_role() is not null and created_by = auth.uid());
create policy "notes_delete" on handover_notes for delete to authenticated
  using (my_role() is not null and (created_by = auth.uid() or my_role() in ('admin','supervisor')));
alter publication supabase_realtime add table public.handover_notes;

-- Denetim kaydı: tetikleyicilerle otomatik yazılır; istemci yalnızca (admin) okuyabilir, yazamaz/silemez
create table audit_log (
  id bigint generated always as identity primary key,
  at timestamptz not null default now(),
  actor uuid,
  actor_name text,
  action text not null check (action in ('INSERT','UPDATE','DELETE')),
  table_name text not null,
  row_id uuid,
  label text,
  details jsonb      -- UPDATE: {alan: [eski, yeni]}; INSERT/DELETE: satırın özeti
);
create index on audit_log (at desc);
create index on audit_log (table_name, at desc);
revoke all on audit_log from anon, authenticated;
grant select on audit_log to authenticated;
grant all on audit_log to service_role;
alter table audit_log enable row level security;
create policy "audit_read" on audit_log for select to authenticated using (my_role() = 'admin');

create function audit_row() returns trigger language plpgsql security definer set search_path = public as $$
declare o jsonb; n jsonb; d jsonb; src jsonb; k text; rid uuid; nm text; lbl text; tt text;
  skip text[] := array['completed_at','cancelled_at','cancelled_by','created_at','created_by','email','notify_email','report_path'];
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
  lbl := coalesce(src ->> 'title', src ->> 'name', src ->> 'label', src ->> 'full_name');
  if tg_table_name in ('task_items','cash_handovers') then
    select title into tt from tasks where id = (src ->> 'task_id')::uuid;
    lbl := coalesce(lbl || ' — ', '') || coalesce(tt, '');
  end if;
  select full_name into nm from profiles where id = auth.uid();
  insert into audit_log(actor, actor_name, action, table_name, row_id, label, details)
    values (auth.uid(), nm, tg_op, tg_table_name, rid, lbl, d);
  return null;
end $$;
revoke execute on function audit_row() from public, anon, authenticated;

-- Şablondan / gruptan üretilen görevlerin eklenmesi ve silinmesi kaydedilmez (gürültü); durum değişiklikleri kaydedilir
create trigger audit_tasks_ins after insert on tasks for each row when (new.template_id is null and new.group_id is null) execute function audit_row();
create trigger audit_tasks_upd after update on tasks for each row execute function audit_row();
create trigger audit_tasks_del after delete on tasks for each row when (old.template_id is null and old.group_id is null) execute function audit_row();
create trigger audit_templates after insert or update or delete on templates for each row execute function audit_row();
create trigger audit_profiles after insert or update or delete on profiles for each row execute function audit_row();
create trigger audit_groups after insert or update or delete on beo_groups for each row execute function audit_row();
create trigger audit_rules after insert or update or delete on group_rules for each row execute function audit_row();
create trigger audit_items after update on task_items for each row execute function audit_row();
create trigger audit_cash after insert or update on cash_handovers for each row execute function audit_row();


-- ===== v14: Misafir&Takip talepleri =====
update categories set name = 'Misafir&Takip' where name = 'Misafir İlişkileri';

drop policy tasks_insert on tasks;
create policy tasks_insert on tasks for insert to authenticated with check (
  my_role() in ('admin','supervisor')
  or (my_role() = 'receptionist'
      and category_id = (select id from categories where name = 'Misafir&Takip')
      and kind = 'normal' and status = 'open'
      and template_id is null and group_id is null and rule_id is null
      and created_by = auth.uid()
      and (assignee is null or exists (select 1 from profiles p where p.id = assignee and p.active and p.role in ('admin','supervisor')))));

drop policy tasks_update on tasks;
create policy tasks_update on tasks for update to authenticated
  using (cat_visible(category_id) and (
    my_role() in ('admin','supervisor') or assignee = auth.uid() or created_by = auth.uid()
    or exists (select 1 from task_items i where i.task_id = tasks.id and i.assignee = auth.uid())
    or exists (select 1 from cash_handovers h where h.task_id = tasks.id and (h.giver = auth.uid() or h.receiver = auth.uid()))))
  with check (cat_visible(category_id) and (
    my_role() in ('admin','supervisor') or assignee = auth.uid() or created_by = auth.uid()
    or exists (select 1 from task_items i where i.task_id = tasks.id and i.assignee = auth.uid())
    or exists (select 1 from cash_handovers h where h.task_id = tasks.id and (h.giver = auth.uid() or h.receiver = auth.uid()))));


-- ===== v15: talep görevleri atamasız =====
drop policy tasks_insert on tasks;
create policy tasks_insert on tasks for insert to authenticated with check (
  my_role() in ('admin','supervisor')
  or (my_role() = 'receptionist'
      and category_id = (select id from categories where name = 'Misafir&Takip')
      and kind = 'normal' and status = 'open'
      and template_id is null and group_id is null and rule_id is null
      and created_by = auth.uid()
      and assignee is null));


-- ===== v16: grup güncelleme yetkisi, replica identity =====
drop policy groups_update on beo_groups;
create policy groups_update on beo_groups for update to authenticated
  using (my_role() in ('admin','supervisor')) with check (my_role() in ('admin','supervisor'));
alter table tasks replica identity full;

-- v17: Görev derecesi (1-5), kullanıcı grupları ve rol gücü
-- Atama ve tamamlama kuralı: görev derecesi <= kullanıcının rol gücü. Yönetici her zaman 5.
-- Güç ve grup yalnızca yönetici API'si (service role) ile değişir; istemciye UPDATE yetkisi verilmez.
alter table profiles
  add column user_group text not null default 'receptionist' check (user_group in ('admin','supervisor','receptionist','santralist','trainee')),
  add column power int not null default 3 check (power between 1 and 5);
update profiles set user_group = case role when 'admin' then 'admin' when 'supervisor' then 'supervisor' else 'receptionist' end,
                    power = case role when 'receptionist' then 3 else 5 end
  where id is not null;
grant select (user_group, power) on profiles to authenticated;

alter table tasks add column level int not null default 1 check (level between 1 and 5);
alter table templates add column level int not null default 1 check (level between 1 and 5);
alter table task_presets add column level int not null default 1 check (level between 1 and 5);

create function power_of(uid uuid) returns int language sql stable security definer set search_path = public as $$
  select case when role = 'admin' then 5 else power end from profiles where id = uid $$;
revoke execute on function power_of(uuid) from public, anon, authenticated;
create function my_power() returns int language sql stable security definer set search_path = public as $$
  select case when role = 'admin' then 5 else power end from profiles where id = auth.uid() and active $$;
revoke execute on function my_power() from public, anon;
grant execute on function my_power() to authenticated;

-- Atama kontrolü. Sistem (auth.uid() boş, ör. cron) yetersiz atamayı hata yerine atamasız bırakır.
create function check_task_assignee() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if new.assignee is not null and (tg_op = 'INSERT' or new.assignee is distinct from old.assignee or new.level is distinct from old.level)
     and coalesce(power_of(new.assignee), 0) < new.level then
    if auth.uid() is null then new.assignee := null;
    else raise exception 'Bu görev (derece %) seçilen kullanıcının rol gücünden (%) yüksek; ona atanamaz.', new.level, coalesce(power_of(new.assignee), 0);
    end if;
  end if;
  return new;
end $$;
revoke execute on function check_task_assignee() from public, anon, authenticated;
create trigger tasks_check_assignee before insert or update of assignee, level on tasks for each row execute function check_task_assignee();

create function check_item_assignee() returns trigger language plpgsql security definer set search_path = public as $$
declare lvl int;
begin
  if new.assignee is not null and (tg_op = 'INSERT' or new.assignee is distinct from old.assignee) then
    select level into lvl from tasks where id = new.task_id;
    if coalesce(power_of(new.assignee), 0) < coalesce(lvl, 1) then
      if auth.uid() is null then new.assignee := null;
      else raise exception 'Bu görev (derece %) seçilen kullanıcının rol gücünden (%) yüksek; maddeye atanamaz.', lvl, coalesce(power_of(new.assignee), 0);
      end if;
    end if;
  end if;
  return new;
end $$;
revoke execute on function check_item_assignee() from public, anon, authenticated;
create trigger task_items_check_assignee before insert or update of assignee on task_items for each row execute function check_item_assignee();

create function check_template_assignee() returns trigger language plpgsql security definer set search_path = public as $$
declare lvl int;
begin
  if new.assignee is null then return new; end if;
  if tg_table_name = 'template_items' then
    if tg_op = 'UPDATE' and new.assignee is not distinct from old.assignee then return new; end if;
    select level into lvl from templates where id = new.template_id;
  else
    if tg_op = 'UPDATE' and new.assignee is not distinct from old.assignee and new.level is not distinct from old.level then return new; end if;
    lvl := new.level;
  end if;
  if coalesce(power_of(new.assignee), 0) < coalesce(lvl, 1) then
    raise exception 'Bu görev (derece %) seçilen kullanıcının rol gücünden (%) yüksek; ona atanamaz.', coalesce(lvl, 1), coalesce(power_of(new.assignee), 0);
  end if;
  return new;
end $$;
revoke execute on function check_template_assignee() from public, anon, authenticated;
create trigger templates_check_assignee before insert or update of assignee, level on templates for each row execute function check_template_assignee();
create trigger template_items_check_assignee before insert or update of assignee on template_items for each row execute function check_template_assignee();
create trigger presets_check_assignee before insert or update of assignee, level on task_presets for each row execute function check_template_assignee();

create or replace function copy_template_items() returns trigger language plpgsql security definer set search_path = public as $$
begin
  insert into task_items(task_id, label, assignee, sort)
    select new.id, label, case when assignee is not null and coalesce(power_of(assignee), 0) >= new.level then assignee end, sort
    from template_items where template_id = new.template_id;
  return new;
end $$;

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
       or new.rule_id is distinct from old.rule_id or new.level is distinct from old.level then
      raise exception 'Resepsiyonistler görev bilgilerini değiştiremez.';
    end if;
    if old.status = 'cancelled' and new.status is distinct from old.status then
      raise exception 'İptal edilen görevi yalnızca yönetici veya süpervizör yeniden açabilir.';
    end if;
  end if;
  if new.status = 'done' and old.status is distinct from 'done' then
    if auth.uid() is not null and coalesce(my_power(), 0) < new.level then
      raise exception 'Bu görev (derece %) rol gücünüzden (%) yüksek; siz tamamlayamazsınız.', new.level, coalesce(my_power(), 0);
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

create or replace function guard_item_update() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if my_role() = 'receptionist' and (new.task_id is distinct from old.task_id or new.label is distinct from old.label
     or new.assignee is distinct from old.assignee or new.sort is distinct from old.sort) then
    raise exception 'Resepsiyonistler alt madde bilgilerini değiştiremez.';
  end if;
  if new.done is distinct from old.done and auth.uid() is not null
     and coalesce(my_power(), 0) < coalesce((select level from tasks where id = new.task_id), 1) then
    raise exception 'Bu görevin derecesi rol gücünüzden yüksek; maddeyi işaretleyemezsiniz.';
  end if;
  return new;
end $$;


-- ===== v18: tamamlama yetkisi ve completed_by =====
alter table tasks add column completed_by uuid references profiles(id) on delete set null;
create index on tasks (due_date) where status = 'done';

-- completed_by denetim kaydında tekrar gösterilmez (aşağıdaki doldurma da kayıt üretmez)
create or replace function audit_row() returns trigger language plpgsql security definer set search_path = public as $$
declare o jsonb; n jsonb; d jsonb; src jsonb; k text; rid uuid; nm text; lbl text; tt text;
  skip text[] := array['completed_at','completed_by','cancelled_at','cancelled_by','created_at','created_by','email','notify_email','report_path'];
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
  lbl := coalesce(src ->> 'title', src ->> 'name', src ->> 'label', src ->> 'full_name');
  if tg_table_name in ('task_items','cash_handovers') then
    select title into tt from tasks where id = (src ->> 'task_id')::uuid;
    lbl := coalesce(lbl || ' — ', '') || coalesce(tt, '');
  end if;
  select full_name into nm from profiles where id = auth.uid();
  insert into audit_log(actor, actor_name, action, table_name, row_id, label, details)
    values (auth.uid(), nm, tg_op, tg_table_name, rid, lbl, d);
  return null;
end $$;

-- Eski kayıtlar: denetim kaydındaki son "tamamlandı" işlemini yapan kişi (damga tetikleyicisinden önce çalışmalı)
update tasks t set completed_by = a.actor
from (select distinct on (row_id) row_id, actor from audit_log
      where table_name = 'tasks' and action = 'UPDATE' and details -> 'status' ->> 1 = 'done'
      order by row_id, id desc) a
where t.id = a.row_id and t.status = 'done' and exists (select 1 from profiles p where p.id = a.actor);

-- Tamamlayan ve saat yalnızca veritabanı tarafından yazılır
create function stamp_task_completion() returns trigger language plpgsql set search_path = public as $$
begin
  if new.status <> 'done' then
    new.completed_by := null; new.completed_at := null;
  elsif tg_op = 'INSERT' or old.status is distinct from 'done' then
    new.completed_by := auth.uid(); new.completed_at := now();
  else
    new.completed_at := old.completed_at;
    -- profil silinirken completed_by boşaltılabilir
    if new.completed_by is not null then new.completed_by := old.completed_by; end if;
  end if;
  return new;
end $$;
revoke execute on function stamp_task_completion() from public, anon, authenticated;
-- Ad sırası önemli: BEFORE tetikleyicileri alfabetik çalışır (tasks_guard önce)
create trigger tasks_stamp before insert or update on tasks for each row execute function stamp_task_completion();

drop policy tasks_update on tasks;
create policy tasks_update on tasks for update to authenticated
  using (my_role() is not null and cat_visible(category_id))
  with check (my_role() is not null and cat_visible(category_id));

-- Görevle ilgisi olmayan resepsiyonist yalnızca tamamlayabilir ve kendi tamamladığını geri alabilir
create function guard_task_others() returns trigger language plpgsql security definer set search_path = public as $$
declare uid uuid := auth.uid(); free text[] := array['status','completed_at','completed_by'];
begin
  -- pg_trigger_depth() > 1: alt madde işaretlenince çalışan eşitleme tetikleyicisi
  if uid is null or my_role() is distinct from 'receptionist' or pg_trigger_depth() > 1 then return new; end if;
  if old.assignee = uid or old.created_by = uid
     or exists (select 1 from task_items i where i.task_id = old.id and i.assignee = uid)
     or exists (select 1 from cash_handovers h where h.task_id = old.id and (h.giver = uid or h.receiver = uid)) then
    return new;
  end if;
  if (to_jsonb(new) - free) is distinct from (to_jsonb(old) - free) or old.kind <> 'normal'
     or not ((old.status = 'open' and new.status = 'done')
             or (old.status = 'done' and new.status = 'open' and old.completed_by = uid)) then
    raise exception 'Bu görevde yalnızca tamamlama veya kendi tamamladığınızı geri alma yapabilirsiniz.';
  end if;
  return new;
end $$;
revoke execute on function guard_task_others() from public, anon, authenticated;
create trigger tasks_guard_others before update on tasks for each row execute function guard_task_others();


-- ===== v19: denetim süpervizöre açık =====
drop policy audit_read on audit_log;
create policy audit_read on audit_log for select to authenticated using (my_role() in ('admin','supervisor'));


-- ===== v20: bilgilendirme modülü =====

create table announcements (
  id uuid primary key default gen_random_uuid(),
  title text not null check (length(trim(title)) > 0 and length(title) <= 200),
  body text not null check (length(trim(body)) > 0 and length(body) <= 5000),
  -- Kategori şimdilik arayüzde görünmez
  category text not null default 'diger' check (category in ('uygulama','hizmet','saat','diger')),
  priority text not null default 'normal' check (priority in ('normal','acil')),
  version int not null default 1,          -- artınca herkesten yeniden onay istenir
  created_by uuid references profiles(id) on delete set null default auth.uid(),
  created_at timestamptz not null default now(),
  updated_at timestamptz,
  updated_by uuid references profiles(id) on delete set null,
  archived_at timestamptz,
  archived_by uuid references profiles(id) on delete set null
);

-- Onaylar sürüm bazında saklanır: yeniden onay istense de eski kayıtlar kalır
create table announcement_reads (
  announcement_id uuid not null references announcements(id),
  user_id uuid not null references profiles(id) default auth.uid(),  -- onay kayıtları kalıcıdır
  version int not null,
  read_at timestamptz not null default now(),
  primary key (announcement_id, user_id, version)
);

create table announcement_files (
  id uuid primary key default gen_random_uuid(),
  announcement_id uuid not null references announcements(id),
  path text not null unique,
  name text not null check (length(name) between 1 and 200),
  mime text not null check (mime in ('image/jpeg','image/png','application/pdf')),
  size int not null check (size between 1 and 5242880),
  created_at timestamptz not null default now(),
  check (split_part(path, '/', 1) = announcement_id::text)
);
create index on announcement_files (announcement_id);

-- Admin hepsini, süpervizör yalnızca kendi yazdığını yönetir
create function can_edit_announcement(aid uuid) returns boolean language sql stable security definer set search_path = public as $$
  select coalesce((select my_role() = 'admin' or (my_role() = 'supervisor' and a.created_by = auth.uid())
                   from announcements a where a.id = aid), false) $$;
revoke execute on function can_edit_announcement(uuid) from public, anon;
grant execute on function can_edit_announcement(uuid) to authenticated;

-- Yazan, zaman ve arşiv damgalarını yalnızca veritabanı yazar
create function stamp_announcement() returns trigger language plpgsql set search_path = public as $$
declare uid uuid := auth.uid();
begin
  if uid is null then return new; end if; -- sistem işlemleri (ör. profil silme)
  if tg_op = 'INSERT' then
    new.created_by := uid; new.created_at := now(); new.version := 1;
    new.updated_at := null; new.updated_by := null; new.archived_at := null; new.archived_by := null;
    return new;
  end if;
  new.id := old.id; new.created_at := old.created_at;
  if new.created_by is not null then new.created_by := old.created_by; end if;
  if new.version not in (old.version, old.version + 1) then raise exception 'Geçersiz sürüm.'; end if;
  if (new.title, new.body, new.category, new.priority, new.version) is distinct from (old.title, old.body, old.category, old.priority, old.version)
     or new.updated_at is distinct from old.updated_at then  -- yalnızca ek değiştiğinde istemci ister
    new.updated_at := now(); new.updated_by := uid;
  else
    new.updated_at := old.updated_at; new.updated_by := old.updated_by;
  end if;
  if new.archived_at is null then new.archived_by := null;
  elsif old.archived_at is null then new.archived_at := now(); new.archived_by := uid;
  else new.archived_at := old.archived_at; new.archived_by := old.archived_by;
  end if;
  return new;
end $$;
revoke execute on function stamp_announcement() from public, anon, authenticated;
create trigger announcements_stamp before insert or update on announcements for each row execute function stamp_announcement();

create function stamp_announcement_read() returns trigger language plpgsql set search_path = public as $$
begin
  new.read_at := now();
  return new;
end $$;
revoke execute on function stamp_announcement_read() from public, anon, authenticated;
create trigger announcement_reads_stamp before insert on announcement_reads for each row execute function stamp_announcement_read();

create function limit_announcement_files() returns trigger language plpgsql security definer set search_path = public as $$
begin
  perform 1 from announcements where id = new.announcement_id for update; -- aynı anda eklemede sınır aşılmasın
  if (select count(*) from announcement_files where announcement_id = new.announcement_id) >= 3 then
    raise exception 'Bir bilgilendirmeye en fazla 3 dosya eklenebilir.';
  end if;
  return new;
end $$;
revoke execute on function limit_announcement_files() from public, anon, authenticated;
create trigger announcement_files_limit before insert on announcement_files for each row execute function limit_announcement_files();

-- Yetkiler. Bilgilendirme ve onay SİLİNEMEZ (yalnızca arşiv); onay sonradan değiştirilemez.
revoke all on announcements, announcement_reads, announcement_files from anon, authenticated;
grant select, insert, update on announcements to authenticated;
grant select, insert on announcement_reads to authenticated;
grant select, insert, delete on announcement_files to authenticated;
grant all on announcements, announcement_reads, announcement_files to service_role;
alter table announcements enable row level security;
alter table announcement_reads enable row level security;
alter table announcement_files enable row level security;

create policy ann_read on announcements for select to authenticated using (my_role() is not null);
create policy ann_insert on announcements for insert to authenticated
  with check (my_role() in ('admin','supervisor') and created_by = auth.uid());
create policy ann_update on announcements for update to authenticated
  using (my_role() = 'admin' or (my_role() = 'supervisor' and created_by = auth.uid()))
  with check (my_role() = 'admin' or (my_role() = 'supervisor' and created_by = auth.uid()));

-- Herkes kendi onayını görür; yönetim herkesinkini görür
create policy reads_read on announcement_reads for select to authenticated
  using (my_role() is not null and (user_id = auth.uid() or my_role() in ('admin','supervisor')));
-- Yalnızca kendi adına, güncel sürüm için, arşivde olmayan ve kendi yazmadığı bilgilendirme
create policy reads_insert on announcement_reads for insert to authenticated
  with check (my_role() is not null and user_id = auth.uid() and exists (
    select 1 from announcements a where a.id = announcement_id and a.version = announcement_reads.version
      and a.archived_at is null and a.created_by is distinct from auth.uid()));

create policy files_read on announcement_files for select to authenticated using (my_role() is not null);
create policy files_insert on announcement_files for insert to authenticated with check (can_edit_announcement(announcement_id));
create policy files_delete on announcement_files for delete to authenticated using (can_edit_announcement(announcement_id));

-- Ek dosyalar: özel depo, JPG / PNG / PDF, en fazla 5 MB. Yol: <bilgilendirme id>/<dosya>
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('bilgilendirme-ekleri', 'bilgilendirme-ekleri', false, 5242880, array['image/jpeg','image/png','application/pdf'])
on conflict (id) do nothing;
create policy "bilgi_ek_read" on storage.objects for select to authenticated
  using (bucket_id = 'bilgilendirme-ekleri' and public.my_role() is not null);
create policy "bilgi_ek_insert" on storage.objects for insert to authenticated
  with check (bucket_id = 'bilgilendirme-ekleri' and public.my_role() in ('admin','supervisor')
    and exists (select 1 from public.announcements a where a.id::text = split_part(objects.name, '/', 1) and public.can_edit_announcement(a.id)));
create policy "bilgi_ek_delete" on storage.objects for delete to authenticated
  using (bucket_id = 'bilgilendirme-ekleri' and public.my_role() in ('admin','supervisor')
    and exists (select 1 from public.announcements a where a.id::text = split_part(objects.name, '/', 1) and public.can_edit_announcement(a.id)));

-- Denetim kaydı (güncelleme damgaları gürültü olmasın)
create or replace function audit_row() returns trigger language plpgsql security definer set search_path = public as $$
declare o jsonb; n jsonb; d jsonb; src jsonb; k text; rid uuid; nm text; lbl text; tt text;
  skip text[] := array['completed_at','completed_by','cancelled_at','cancelled_by','created_at','created_by','updated_at','updated_by','archived_by','email','notify_email','report_path'];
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
  lbl := coalesce(src ->> 'title', src ->> 'name', src ->> 'label', src ->> 'full_name');
  if tg_table_name in ('task_items','cash_handovers') then
    select title into tt from tasks where id = (src ->> 'task_id')::uuid;
    lbl := coalesce(lbl || ' — ', '') || coalesce(tt, '');
  end if;
  select full_name into nm from profiles where id = auth.uid();
  insert into audit_log(actor, actor_name, action, table_name, row_id, label, details)
    values (auth.uid(), nm, tg_op, tg_table_name, rid, lbl, d);
  return null;
end $$;
create trigger audit_announcements after insert or update on announcements for each row execute function audit_row();
create trigger audit_announcement_files after insert or delete on announcement_files for each row execute function audit_row();

-- Canlı yenileme
alter publication supabase_realtime add table public.announcements, public.announcement_reads, public.announcement_files;


-- ===== v21 + v22: vardiya planı (migration_v21.sql, migration_v22.sql ile aynı) =====
-- v21: Vardiya planı (haftalık Excel planının uygulamaya alınması)
-- Yalnızca yeni tablo ve fonksiyon ekler; mevcut verilere dokunmaz. Uygulama yayınlanmadan ÖNCE çalıştırılmalı.

-- Kişi anahtarı: Türkçe harfler sadeleşir, küçük harf, tek boşluk. lib/shiftplan.js içindeki normName() ile aynı sonucu verir.
create function norm_name(t text) returns text language sql immutable set search_path = public as $$
  select btrim(regexp_replace(lower(translate(coalesce(t, ''), 'İIıŞşĞğÜüÖöÇç', 'iiissgguuoocc')), '\s+', ' ', 'g')) $$;

-- Vardiya tipleri. Saatler Kıbrıs duvar saatidir. *_offset: 0 = plandaki günün kendisi, 1 = ertesi gün.
-- C vardiyası: Pazartesi için yazılan C, Salı 00:00-08:00 arasıdır. "A + F": A'nın başlangıcı, F'nin bitişi.
create table shift_types (
  code text primary key check (code ~ '^[A-Z]$'),
  label text not null,
  start_time time not null, start_offset int not null default 0 check (start_offset in (0, 1)),
  end_time time not null,   end_offset int not null default 0 check (end_offset in (0, 1)),
  sort int not null default 0
);
insert into shift_types (code, label, start_time, start_offset, end_time, end_offset, sort) values
  ('A', 'A vardiyası', '08:00', 0, '16:00', 0, 1),
  ('B', 'B vardiyası', '16:00', 0, '00:00', 1, 2),
  ('C', 'C vardiyası (gece)', '00:00', 1, '08:00', 1, 3),
  ('D', 'D vardiyası', '12:00', 0, '20:00', 0, 4),
  ('E', 'E vardiyası', '09:00', 0, '18:00', 0, 5),
  ('F', 'F vardiyası', '10:00', 0, '18:00', 0, 6),
  ('M', 'M vardiyası', '18:00', 0, '02:00', 1, 7);

-- Vardiya dışı durumlar
create table absence_types (
  code text primary key,
  label text not null,
  sort int not null default 0
);
insert into absence_types (code, label, sort) values
  ('OFF', 'OFF (haftalık izin)', 1),
  ('Y.I', 'Yıllık izin', 2),
  ('A.I', 'Alacak izin', 3),
  ('U.I', 'Ücretsiz izin', 4),
  ('R.I', 'Resmi izin', 5),
  ('CITY', 'Başka otelde görevli', 6);

-- Plan personeli. Uygulama hesabı olmayanlar da (ör. bellboy, buggy) listede olabilir; hesap varsa profile_id ile bağlanır.
create table staff (
  id uuid primary key default gen_random_uuid(),
  full_name text not null check (length(trim(full_name)) > 0),
  name_key text not null unique,
  title text not null default '',
  department text not null default '',
  sort_order int not null default 0,
  active boolean not null default true,
  left_on date,
  profile_id uuid unique references profiles(id) on delete set null,
  created_at timestamptz not null default now()
);

create table staff_plan (
  staff_id uuid not null references staff(id) on delete cascade,
  plan_date date not null,
  start_code text references shift_types(code),
  end_code text references shift_types(code),
  absence_code text references absence_types(code),
  block text,                                   -- yalnızca Rezidans (ve santral) satırlarında: A / B / C blok
  uncertain boolean not null default false,     -- Excel'de "?" varsa
  primary key (staff_id, plan_date),
  check ((absence_code is null) <> (start_code is null)),
  check ((start_code is null) = (end_code is null))
);
create index on staff_plan (plan_date);

-- Günlük giriş / çıkış / doluluk (Excel'in üst bloğu)
create table daily_stats (
  plan_date date primary key,
  checkin int check (checkin >= 0),
  checkout int check (checkout >= 0),
  occupied_rooms int check (occupied_rooms >= 0)
);

-- Excel'in sağındaki serbest notlar (hafta başına bir metin)
create table plan_notes (
  week_start date primary key,
  body text not null default '' check (length(body) <= 5000),
  updated_at timestamptz not null default now(),
  updated_by uuid references profiles(id) on delete set null default auth.uid()
);

-- Hangi dosya ne zaman yüklendi
create table plan_imports (
  id uuid primary key default gen_random_uuid(),
  week_start date not null,
  file_name text,
  staff_count int not null,
  row_count int not null,
  imported_by uuid references profiles(id) on delete set null default auth.uid(),
  imported_at timestamptz not null default now()
);

-- Ayrılan personel işaretlenince tarih yazılır, geri açılınca silinir
create function stamp_staff() returns trigger language plpgsql set search_path = public as $$
begin
  if new.active is false and old.active then new.left_on := (now() at time zone 'Europe/Nicosia')::date;
  elsif new.active and not old.active then new.left_on := null; end if;
  new.id := old.id; new.name_key := old.name_key; new.full_name := old.full_name; new.created_at := old.created_at;
  return new;
end $$;
revoke execute on function stamp_staff() from public, anon, authenticated;
create trigger staff_stamp before update on staff for each row execute function stamp_staff();

-- Excel yüklemesi tek işlemde (hepsi ya da hiçbiri). Yalnızca admin / süpervizör.
-- p = { file_name, weeks: [{ week_start, notes, stats: [{date, checkin, checkout, occupied}],
--        staff: [{ name, title, dept, sort, days: [{date, start, end, absence, block, uncertain}] }] }],
--       deactivate: [staff_id, ...] }
-- Yüklenen haftanın eski planı silinip dosyadakiyle değiştirilir. Dosyadaki personel yoksa eklenir, pasifse yeniden açılır.
create function import_shift_plan(p jsonb) returns jsonb language plpgsql security definer set search_path = public as $$
declare
  w jsonb; s jsonb; d jsonb; sid uuid; k text; ws date; dt date;
  n_weeks int := 0; n_staff int := 0; n_rows int := 0; n_off int := 0; wrows int; wstaff int;
begin
  if coalesce(my_role(), '') not in ('admin', 'supervisor') then raise exception 'Bu işlem için yetkiniz yok.'; end if;
  if jsonb_typeof(p -> 'weeks') is distinct from 'array' or jsonb_array_length(p -> 'weeks') = 0 then raise exception 'Yüklenecek hafta yok.'; end if;

  for w in select * from jsonb_array_elements(p -> 'weeks') loop
    ws := (w ->> 'week_start')::date;
    if extract(isodow from ws) <> 1 then raise exception '% bir Pazartesi değil.', ws; end if;
    delete from staff_plan where plan_date between ws and ws + 6;
    wrows := 0; wstaff := 0;

    for s in select * from jsonb_array_elements(coalesce(w -> 'staff', '[]'::jsonb)) loop
      k := norm_name(s ->> 'name');
      if k = '' then raise exception 'Adı boş bir personel satırı var.'; end if;
      insert into staff (full_name, name_key, title, department, sort_order, active)
      values (btrim(regexp_replace(s ->> 'name', '\s+', ' ', 'g')), k, coalesce(s ->> 'title', ''), coalesce(s ->> 'dept', ''), coalesce((s ->> 'sort')::int, 0), true)
      on conflict (name_key) do update
        set title = excluded.title, department = excluded.department, sort_order = excluded.sort_order, active = true
      returning id into sid;
      wstaff := wstaff + 1;

      -- Uygulama hesabı varsa ve ad tek bir hesapla eşleşiyorsa otomatik bağla
      update staff st set profile_id = pr.id
        from (select id from profiles where norm_name(full_name) = k) pr
        where st.id = sid and st.profile_id is null
          and (select count(*) from profiles where norm_name(full_name) = k) = 1
          and not exists (select 1 from staff x where x.profile_id = pr.id);

      for d in select * from jsonb_array_elements(coalesce(s -> 'days', '[]'::jsonb)) loop
        dt := (d ->> 'date')::date;
        if dt < ws or dt > ws + 6 then raise exception '% tarihi % haftasının dışında.', dt, ws; end if;
        insert into staff_plan (staff_id, plan_date, start_code, end_code, absence_code, block, uncertain)
        values (sid, dt, nullif(d ->> 'start', ''), nullif(d ->> 'end', ''), nullif(d ->> 'absence', ''),
                nullif(btrim(d ->> 'block'), ''), coalesce((d ->> 'uncertain')::boolean, false));
        wrows := wrows + 1;
      end loop;
    end loop;

    for d in select * from jsonb_array_elements(coalesce(w -> 'stats', '[]'::jsonb)) loop
      dt := (d ->> 'date')::date;
      if dt < ws or dt > ws + 6 then raise exception '% tarihi % haftasının dışında.', dt, ws; end if;
      insert into daily_stats (plan_date, checkin, checkout, occupied_rooms)
      values (dt, (d ->> 'checkin')::int, (d ->> 'checkout')::int, (d ->> 'occupied')::int)
      on conflict (plan_date) do update set checkin = excluded.checkin, checkout = excluded.checkout, occupied_rooms = excluded.occupied_rooms;
    end loop;

    if coalesce(btrim(w ->> 'notes'), '') <> '' then
      insert into plan_notes (week_start, body, updated_at, updated_by) values (ws, btrim(w ->> 'notes'), now(), auth.uid())
      on conflict (week_start) do update set body = excluded.body, updated_at = now(), updated_by = auth.uid();
    else
      delete from plan_notes where week_start = ws;
    end if;

    insert into plan_imports (week_start, file_name, staff_count, row_count) values (ws, left(p ->> 'file_name', 200), wstaff, wrows);
    n_weeks := n_weeks + 1; n_staff := n_staff + wstaff; n_rows := n_rows + wrows;
  end loop;

  -- Dosyada artık olmayan (ayrılan) personel
  update staff set active = false where active and id in (select value::uuid from jsonb_array_elements_text(coalesce(p -> 'deactivate', '[]'::jsonb)));
  get diagnostics n_off = row_count;

  return jsonb_build_object('weeks', n_weeks, 'staff', n_staff, 'rows', n_rows, 'deactivated', n_off);
end $$;
revoke execute on function import_shift_plan(jsonb) from public, anon;
grant execute on function import_shift_plan(jsonb) to authenticated;

-- Yetkiler: herkes okur; yazma yalnızca import_shift_plan() ile (personel bağlama/pasifleştirme dışında)
revoke all on shift_types, absence_types, staff, staff_plan, daily_stats, plan_notes, plan_imports from anon, authenticated;
grant select on shift_types, absence_types, staff, staff_plan, daily_stats, plan_notes, plan_imports to authenticated;
grant update (profile_id, active, title, department) on staff to authenticated;
grant all on shift_types, absence_types, staff, staff_plan, daily_stats, plan_notes, plan_imports to service_role;
alter table shift_types enable row level security;
alter table absence_types enable row level security;
alter table staff enable row level security;
alter table staff_plan enable row level security;
alter table daily_stats enable row level security;
alter table plan_notes enable row level security;
alter table plan_imports enable row level security;

create policy st_read on shift_types for select to authenticated using (my_role() is not null);
create policy ab_read on absence_types for select to authenticated using (my_role() is not null);
create policy staff_read on staff for select to authenticated using (my_role() is not null);
create policy staff_mgr_update on staff for update to authenticated
  using (my_role() in ('admin', 'supervisor')) with check (my_role() in ('admin', 'supervisor'));
create policy plan_read on staff_plan for select to authenticated using (my_role() is not null);
create policy stats_read on daily_stats for select to authenticated using (my_role() is not null);
-- v22: notlar yalnızca admin ve süpervizöre açık (migration_v22.sql)
create policy notes_read on plan_notes for select to authenticated using (my_role() in ('admin', 'supervisor'));
create policy imports_read on plan_imports for select to authenticated using (my_role() in ('admin', 'supervisor'));


-- ===== v23: vardiya planına göre otomatik görev atama (migration_v23.sql ile aynı) =====
-- v23: Vardiya planına göre otomatik görev atama
-- Şablondan üretilen, atanmamış görevleri ve alt maddeleri o günkü vardiya planındaki kişilere dağıtır.
-- UYGULAMA SIRASI: 1) bu SQL (Supabase > SQL Editor), 2) kodu yayınla (deploy). Eski kod yeni sütunları kullanmaz, bozulmaz.
-- Migration sonrası özellik KAPALIDIR (assign_settings.enabled = false). Vardiya planı > "Otomatik atama" ekranından açılır.

-- Sistemin atadığını elle atanandan ayırmak için işaret. Elle atama ya da atamayı kaldırma işareti kendiliğinden siler.
alter table tasks add column auto_assigned boolean not null default false;
alter table task_items add column auto_assigned boolean not null default false;

-- Tek satırlık ayar tablosu (id = 1). Yalnızca admin / süpervizör okur ve değiştirir.
create table assign_settings (
  id int primary key default 1 check (id = 1),
  enabled boolean not null default false,
  departments text[] not null default array['Resepsiyon'] check (cardinality(departments) <= 20)
);
insert into assign_settings (id) values (1);

revoke all on assign_settings from anon, authenticated;
grant select on assign_settings to authenticated;
grant update (enabled, departments) on assign_settings to authenticated;
grant all on assign_settings to service_role;
alter table assign_settings enable row level security;
create policy assign_read on assign_settings for select to authenticated using (my_role() in ('admin', 'supervisor'));
create policy assign_update on assign_settings for update to authenticated
  using (my_role() in ('admin', 'supervisor')) with check (my_role() in ('admin', 'supervisor'));
create trigger audit_assign_settings after update on assign_settings for each row execute function audit_row();

-- İşaret yalnızca apply_plan_assignments() tarafından yazılır. Diğer herkes için:
--   yeni satır => false; atanan değişirse => false; aksi halde eski değer korunur (istemci işareti açıp kapatamaz).
-- Ad sırası önemli: BEFORE tetikleyicileri alfabetik çalışır (tasks_check_assignee < tasks_flag_auto < tasks_guard).
create function flag_auto_assign() returns trigger language plpgsql set search_path = public as $$
begin
  if coalesce(current_setting('app.auto_assign', true), '') = '1' and current_user not in ('authenticated', 'anon') then
    return new;
  end if;
  if tg_op = 'INSERT' then new.auto_assigned := false;
  elsif new.assignee is distinct from old.assignee then new.auto_assigned := false;
  else new.auto_assigned := old.auto_assigned;
  end if;
  return new;
end $$;
revoke execute on function flag_auto_assign() from public, anon, authenticated;
create trigger tasks_flag_auto before insert or update on tasks for each row execute function flag_auto_assign();
create trigger task_items_flag_auto before insert or update on task_items for each row execute function flag_auto_assign();

-- Denetim kaydı: otomatik atamalar "Sistem (vardiya planı)" adıyla yazılır (v20 sürümüne tek fark: nm / actor)
create or replace function audit_row() returns trigger language plpgsql security definer set search_path = public as $$
declare o jsonb; n jsonb; d jsonb; src jsonb; k text; rid uuid; nm text; lbl text; tt text;
  sys boolean := coalesce(current_setting('app.auto_assign', true), '') = '1';
  skip text[] := array['completed_at','completed_by','cancelled_at','cancelled_by','created_at','created_by','updated_at','updated_by','archived_by','email','notify_email','report_path'];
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
  lbl := coalesce(src ->> 'title', src ->> 'name', src ->> 'label', src ->> 'full_name');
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

-- Vardiya planına göre otomatik atama.
--  * Kimler: staff.active, uygulama hesabı (profile_id) bağlı ve aktif, bölümü ayarlardaki listede, o gün izinli değil.
--  * Vardiya eşlemesi: kişinin plan saatleri (ör. D 12-20, E 09-18, M 18-02) A / B / C pencereleriyle kesiştirilir;
--    en çok örtüşen vardiya seçilir, eşitlikte erken vardiya. Kişi günde tek vardiyaya sayılır.
--  * Ne: şablondan üretilmiş (template_id dolu, grup değil), açık görevler ve açık görevlerin tamamlanmamış alt maddeleri.
--    Yalnızca atanmamış olanlar ya da sistemin kendi atadıkları (auto_assigned) işlenir. Elle atanana dokunulmaz.
--  * Seçim: o günkü yükü (görev + alt madde) en az olan; kişinin rol gücü >= görev derecesi; yönetime özel kategori resepsiyoniste verilmez.
--    Eşitlikte düşük rol gücü, sonra personel sırası.
--  * Kararlılık: sistemin önceki ataması geçerliyse (kişi hâlâ o vardiyada ve yetkili) yerinde kalır; yeniden dağıtılmaz.
--  * Bitmiş vardiyaların görevlerine dokunulmaz.
-- p_from / p_to boşsa: şu anki operasyon günü (08:00'e kadar dünün C vardiyası sürer) .. bugün. En çok 15 gün.
-- Çağıranlar: admin / süpervizör (arayüz) ve service_role (cron).
create function apply_plan_assignments(p_from date default null, p_to date default null) returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  cfg assign_settings%rowtype;
  v_now timestamp := now() at time zone 'Europe/Nicosia';
  v_day date; pool jsonb; work jsonb; loads jsonb; tgt jsonb;
  r record; v_pick uuid; v_new uuid; v_key text; v_uid text;
  n_days int := 0; n_tasks int := 0; n_items int := 0; n_kept int := 0; n_cleared int := 0; n_none int := 0;
begin
  if auth.uid() is not null and coalesce(my_role(), '') not in ('admin', 'supervisor') then
    raise exception 'Bu işlem için yetkiniz yok.';
  end if;
  select * into cfg from assign_settings where id = 1;
  if not found or not cfg.enabled then return jsonb_build_object('enabled', false); end if;

  p_from := coalesce(p_from, ((v_now - interval '8 hours'))::date);
  p_to := coalesce(p_to, v_now::date);
  if p_to < p_from or p_to - p_from > 14 then raise exception 'Tarih aralığı geçersiz.'; end if;

  perform pg_advisory_xact_lock(hashtext('apply_plan_assignments'));
  perform set_config('app.auto_assign', '1', true);

  for v_day in select g::date from generate_series(p_from::timestamp, p_to::timestamp, interval '1 day') g loop
    n_days := n_days + 1;

    -- 1) O gün çalışan kişiler ve en çok örtüştükleri vardiya
    select coalesce(jsonb_agg(jsonb_build_object('uid', pk.uid, 'shift', pk.shift, 'pw', pk.pw, 'role', pk.role, 'ord', pk.sort_order)), '[]'::jsonb)
      into pool
    from (
      select distinct on (ov.staff_id) ov.staff_id, ov.uid, ov.sort_order, ov.role, ov.pw, ov.shift
      from (
        select iv.staff_id, iv.uid, iv.sort_order, iv.role, iv.pw, w.code as shift,
               extract(epoch from least(iv.e_at, (v_day + w.end_offset) + w.end_time)
                                - greatest(iv.s_at, (v_day + w.start_offset) + w.start_time)) as secs
        from (
          select s.id as staff_id, s.profile_id as uid, s.sort_order, pr.role,
                 case when pr.role = 'admin' then 5 else pr.power end as pw,
                 (v_day + a.start_offset) + a.start_time as s_at,
                 (v_day + b.end_offset) + b.end_time as e_at
          from staff_plan sp
          join staff s on s.id = sp.staff_id and s.active and s.profile_id is not null and s.department = any (cfg.departments)
          join profiles pr on pr.id = s.profile_id and pr.active
          join shift_types a on a.code = sp.start_code
          join shift_types b on b.code = sp.end_code
          where sp.plan_date = v_day and sp.absence_code is null
        ) iv
        cross join shift_types w
        where w.code in ('A', 'B', 'C')
      ) ov
      where ov.secs > 0
      order by ov.staff_id, ov.secs desc, ov.shift
    ) pk;

    -- 2) İşlenecek görevler ve maddeler (zor olandan kolaya, süreye göre sıralı)
    select coalesce(jsonb_agg(to_jsonb(z) order by z.ord), '[]'::jsonb)
      into work
    from (
      select w.*, (row_number() over (order by w.lvl desc, w.due_at nulls last, w.title, w.kind, w.sort, w.id))::int as ord
      from (
        select 't' as kind, x.id, x.shift, x.level as lvl, coalesce(k.mgr_only, false) as mgr_only,
               x.assignee, x.auto_assigned as auto, x.due_at, x.title, 0 as sort
        from tasks x
        join shift_types sh on sh.code = x.shift
        left join categories k on k.id = x.category_id
        where x.due_date = v_day and x.status = 'open' and x.template_id is not null and x.group_id is null
          and (v_day + sh.end_offset) + sh.end_time > v_now
        union all
        select 'i', i.id, x.shift, x.level, coalesce(k.mgr_only, false), i.assignee, i.auto_assigned, x.due_at, x.title, i.sort
        from task_items i
        join tasks x on x.id = i.task_id
        join shift_types sh on sh.code = x.shift
        left join categories k on k.id = x.category_id
        where x.due_date = v_day and x.status = 'open' and x.template_id is not null and x.group_id is null
          and not i.done and (v_day + sh.end_offset) + sh.end_time > v_now
      ) w
    ) z;

    -- 3) O günkü mevcut yük: iptal edilmemiş tüm atanmış görevler ve maddeler (elle atananlar ve tamamlananlar dahil)
    select coalesce(jsonb_object_agg(l.uid::text, l.n), '{}'::jsonb)
      into loads
    from (
      select u.uid, count(*) as n
      from (
        select x.assignee as uid from tasks x
        where x.due_date = v_day and x.status <> 'cancelled' and x.assignee is not null
        union all
        select i.assignee from task_items i join tasks x on x.id = i.task_id
        where x.due_date = v_day and x.status <> 'cancelled' and i.assignee is not null
      ) u
      group by u.uid
    ) l;

    tgt := '{}'::jsonb;

    -- 4) Sistemin önceki ataması hâlâ geçerliyse kalır; geçersizse yük düşer ve yeniden seçilecek
    for r in select q.kind, q.id, q.shift, q.lvl, q.mgr_only, q.assignee
             from jsonb_to_recordset(work) as q(kind text, id uuid, shift text, lvl int, mgr_only boolean, assignee uuid, auto boolean)
             where q.auto and q.assignee is not null loop
      if exists (select 1 from jsonb_to_recordset(pool) as c(uid uuid, shift text, pw int, role text, ord int)
                 where c.uid = r.assignee and c.shift = r.shift and c.pw >= r.lvl and not (r.mgr_only and c.role = 'receptionist')) then
        tgt := tgt || jsonb_build_object(r.kind || ':' || r.id::text, r.assignee);
      else
        v_uid := r.assignee::text;
        loads := jsonb_set(loads, array[v_uid], to_jsonb(greatest(coalesce((loads ->> v_uid)::int, 0) - 1, 0)), true);
      end if;
    end loop;

    -- 5) Atanmamış (ya da yeniden seçilecek) her satır için en az yüklü uygun kişi
    for r in select q.kind, q.id, q.shift, q.lvl, q.mgr_only
             from jsonb_to_recordset(work) as q(kind text, id uuid, shift text, lvl int, mgr_only boolean, assignee uuid, auto boolean, ord int)
             where (q.assignee is null or q.auto)
             order by q.ord loop
      v_key := r.kind || ':' || r.id::text;
      if tgt ? v_key then continue; end if;
      v_pick := null;
      select c.uid into v_pick
      from jsonb_to_recordset(pool) as c(uid uuid, shift text, pw int, role text, ord int)
      where c.shift = r.shift and c.pw >= r.lvl and not (r.mgr_only and c.role = 'receptionist')
      order by coalesce((loads ->> c.uid::text)::int, 0), c.pw, c.ord, c.uid
      limit 1;
      tgt := tgt || jsonb_build_object(v_key, v_pick);
      if v_pick is not null then
        v_uid := v_pick::text;
        loads := jsonb_set(loads, array[v_uid], to_jsonb(coalesce((loads ->> v_uid)::int, 0) + 1), true);
      end if;
    end loop;

    -- 6) Yalnızca değişenler yazılır
    for r in select q.kind, q.id, q.assignee, q.auto
             from jsonb_to_recordset(work) as q(kind text, id uuid, assignee uuid, auto boolean)
             where tgt ? (q.kind || ':' || q.id::text) loop
      v_new := (tgt ->> (r.kind || ':' || r.id::text))::uuid;
      if v_new is null then
        if r.auto then
          if r.kind = 't' then update tasks set assignee = null, auto_assigned = false where id = r.id;
          else update task_items set assignee = null, auto_assigned = false where id = r.id; end if;
          n_cleared := n_cleared + 1;
        else
          n_none := n_none + 1;
        end if;
      elsif r.auto and r.assignee = v_new then
        n_kept := n_kept + 1;
      else
        if r.kind = 't' then
          update tasks set assignee = v_new, auto_assigned = true where id = r.id;
          n_tasks := n_tasks + 1;
        else
          update task_items set assignee = v_new, auto_assigned = true where id = r.id;
          n_items := n_items + 1;
        end if;
      end if;
    end loop;
  end loop;

  perform set_config('app.auto_assign', '', true);
  return jsonb_build_object('enabled', true, 'days', n_days, 'tasks', n_tasks, 'items', n_items,
                            'kept', n_kept, 'cleared', n_cleared, 'unassigned', n_none);
end $$;
revoke execute on function apply_plan_assignments(date, date) from public, anon;
grant execute on function apply_plan_assignments(date, date) to authenticated, service_role;


-- ===== v24: grup görevleri B vardiyasında =====
alter table group_rules alter column shift set default 'B';
update group_rules set shift = 'B' where shift <> 'B';


-- ===== v25: kullanıcı ayarları =====
create table user_prefs (
  user_id uuid primary key references profiles(id) on delete cascade,
  theme text not null default 'system' check (theme in ('system','light','dark')),
  bg text not null default 'default' check (bg in ('default','cream','blue','green','gray','rose')),
  font text not null default 'normal' check (font in ('normal','large')),
  start_page text not null default 'mine' check (start_page in ('mine','shift','handover'))
);
alter table user_prefs enable row level security;
revoke all on user_prefs from anon;
grant select, insert, update on user_prefs to authenticated;
grant all on user_prefs to service_role;
create policy "prefs_own" on user_prefs for all to authenticated
  using (user_id = auth.uid() and my_role() is not null)
  with check (user_id = auth.uid() and my_role() is not null);

-- v26: Yeni kullanıcı grupları + off / izin talepleri. Supabase > SQL Editor'de bir kez çalıştırın.
begin;

alter table profiles drop constraint profiles_user_group_check;
alter table profiles add constraint profiles_user_group_check
  check (user_group in ('admin','manager','supervisor','receptionist','santralist','rezidans','bellboy','buggy','trainee'));

create table leave_requests (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null default auth.uid() references profiles(id) on delete cascade,
  code text not null references absence_types(code) check (code <> 'CITY'),
  date_from date not null,
  date_to date not null,
  note text check (char_length(note) <= 300),
  status text not null default 'pending' check (status in ('pending','approved','rejected','cancelled')),
  decision_note text check (char_length(decision_note) <= 300),
  decided_by uuid references profiles(id) on delete set null,
  decided_at timestamptz,
  created_at timestamptz not null default now(),
  check (date_to >= date_from and date_to - date_from < 60)
);
create index on leave_requests (date_from, date_to);

create function guard_leave() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if tg_op = 'INSERT' then
    if new.date_from < (now() at time zone 'Europe/Nicosia')::date then raise exception 'Geçmiş tarih için talep açılamaz.'; end if;
    perform pg_advisory_xact_lock(hashtext(new.user_id::text));
    if exists (select 1 from leave_requests r where r.user_id = new.user_id and r.status in ('pending','approved')
               and r.date_from <= new.date_to and r.date_to >= new.date_from) then
      raise exception 'Bu tarihler için bekleyen veya onaylı bir talep zaten var.';
    end if;
  elsif new.status is distinct from old.status then
    if old.status = 'cancelled' then raise exception 'Geri çekilen talep değiştirilemez.'; end if;
    if new.status = 'cancelled' then new.decided_by := null; new.decided_at := null;
    else new.decided_by := auth.uid(); new.decided_at := now(); end if;
  end if;
  return new;
end $$;
revoke execute on function guard_leave() from public, anon, authenticated;
create trigger leave_guard before insert or update on leave_requests for each row execute function guard_leave();

alter table leave_requests enable row level security;
revoke all on leave_requests from anon, authenticated;
grant select on leave_requests to authenticated;
grant insert (code, date_from, date_to, note) on leave_requests to authenticated;
grant update (status, decision_note) on leave_requests to authenticated;
grant all on leave_requests to service_role;

create policy leave_read on leave_requests for select to authenticated
  using (my_role() is not null and (user_id = auth.uid() or my_role() = 'admin'));
create policy leave_insert on leave_requests for insert to authenticated
  with check (my_role() is not null and user_id = auth.uid() and status = 'pending');
create policy leave_decide on leave_requests for update to authenticated
  using (my_role() = 'admin') with check (my_role() = 'admin');
create policy leave_cancel on leave_requests for update to authenticated
  using (my_role() is not null and user_id = auth.uid() and status = 'pending')
  with check (user_id = auth.uid() and status = 'cancelled');

alter publication supabase_realtime add table leave_requests;

commit;

-- v27: Rol yetkileri tablosu (canlı veritabanına uygulandı).
create table public.role_permissions (
  user_group text not null check (user_group in
    ('supervisor','receptionist','santralist','rezidans','bellboy','buggy','trainee')),
  module text not null check (module in
    ('gorevlerim','vardiya','vardiya_plani','bilgilendirmeler','gruplar')),
  can_view boolean not null default false,
  can_add boolean not null default false,
  can_edit boolean not null default false,
  can_delete boolean not null default false,
  primary key (user_group, module),
  check (can_view or not (can_add or can_edit or can_delete))
);

alter table public.role_permissions enable row level security;
create policy rp_read on public.role_permissions for select to authenticated using (public.my_role() is not null);
create policy rp_write on public.role_permissions for all to authenticated
  using (public.my_role() = 'admin') with check (public.my_role() = 'admin');

create function public.has_perm(m text, act text) returns boolean
language sql stable security definer set search_path = public as $$
  select coalesce((
    select p.user_group in ('admin','manager') or coalesce(case act
      when 'view' then r.can_view when 'add' then r.can_add
      when 'edit' then r.can_edit when 'delete' then r.can_delete end, false)
    from profiles p
    left join role_permissions r on r.user_group = p.user_group and r.module = m
    where p.id = auth.uid() and p.active), false)
$$;
revoke execute on function public.has_perm(text, text) from public, anon;
grant execute on function public.has_perm(text, text) to authenticated;

insert into public.role_permissions (user_group, module, can_view, can_add, can_edit, can_delete)
select g, m, true,
  case when g = 'supervisor' then m <> 'vardiya_plani' else g in ('receptionist','santralist') and m in ('gorevlerim','vardiya') end,
  case when g = 'supervisor' then m <> 'vardiya_plani' else g in ('receptionist','santralist') and m in ('gorevlerim','vardiya') end,
  g = 'supervisor' and m in ('gorevlerim','vardiya','gruplar')
from unnest(array['supervisor','receptionist','santralist','rezidans','bellboy','buggy','trainee']) g
cross join unnest(array['gorevlerim','vardiya','vardiya_plani','bilgilendirmeler','gruplar']) m;

-- v28: Gruplar ve Bilgilendirme yetkileri role_permissions'a bağlanır. Supabase > SQL Editor'de bir kez çalıştırın.
begin;

update role_permissions set can_add = true, can_edit = true, can_delete = true
  where user_group = 'supervisor' and module in ('gruplar','bilgilendirmeler');

-- Gruplar
drop policy groups_insert on beo_groups;
drop policy groups_update on beo_groups;
drop policy groups_delete on beo_groups;
create policy groups_insert on beo_groups for insert to authenticated with check (has_perm('gruplar','add'));
create policy groups_update on beo_groups for update to authenticated
  using (has_perm('gruplar','edit') or has_perm('gruplar','delete'))
  with check (has_perm('gruplar','edit') or has_perm('gruplar','delete'));
create policy groups_delete on beo_groups for delete to authenticated using (has_perm('gruplar','delete'));

create or replace function guard_group_update() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is null then return new; end if;
  if new.status is distinct from old.status and not has_perm('gruplar','delete') then
    raise exception 'Grubu iptal etme / yeniden açma yetkiniz yok.';
  end if;
  if (to_jsonb(new) - 'status') is distinct from (to_jsonb(old) - 'status') and not has_perm('gruplar','edit') then
    raise exception 'Grubu değiştirme yetkiniz yok.';
  end if;
  return new;
end $$;

-- Görev üretimi: yetki kontrolü değişir; üretim sırasında resepsiyonist görev korumaları atlanır
do $do$
declare fn text; def text; patched text;
begin
  def := pg_get_functiondef('public.generate_group_tasks(uuid)'::regprocedure);
  patched := replace(def, $a$if my_role() is null or my_role() not in ('admin','supervisor') then raise exception 'Yetkisiz.'; end if;$a$,
    $b$if not (has_perm('gruplar','add') or has_perm('gruplar','edit') or has_perm('gruplar','delete')) then raise exception 'Yetkisiz.'; end if;
  perform set_config('app.group_gen', '1', true);$b$);
  if patched = def then raise exception 'generate_group_tasks beklenen biçimde değil.'; end if;
  execute patched;

  foreach fn in array array['guard_task_update','guard_task_others'] loop
    def := pg_get_functiondef(format('public.%I()', fn)::regprocedure);
    patched := regexp_replace(def, '\mbegin\M', E'begin\n  if current_setting(''app.group_gen'', true) = ''1'' then return new; end if;', '');
    if patched = def then raise exception '% güncellenemedi.', fn; end if;
    execute patched;
  end loop;
end $do$;

-- Bilgilendirme: yönetici tümünü, diğerleri yalnızca kendi yazdığını değiştirir / arşivler
drop policy ann_insert on announcements;
drop policy ann_update on announcements;
create policy ann_insert on announcements for insert to authenticated
  with check (has_perm('bilgilendirmeler','add') and created_by = auth.uid());
create policy ann_update on announcements for update to authenticated
  using (my_role() = 'admin' or (created_by = auth.uid() and (has_perm('bilgilendirmeler','edit') or has_perm('bilgilendirmeler','delete'))))
  with check (my_role() = 'admin' or (created_by = auth.uid() and (has_perm('bilgilendirmeler','edit') or has_perm('bilgilendirmeler','delete'))));

create function guard_announcement() returns trigger language plpgsql security definer set search_path = public as $$
declare meta text[] := array['archived_at','archived_by','updated_at','updated_by'];
begin
  if auth.uid() is null then return new; end if;
  if (new.archived_at is null) <> (old.archived_at is null) and not has_perm('bilgilendirmeler','delete') then
    raise exception 'Arşivleme yetkiniz yok.';
  end if;
  if ((to_jsonb(new) - meta) is distinct from (to_jsonb(old) - meta) or new.updated_at is distinct from old.updated_at)
     and not has_perm('bilgilendirmeler','edit') then
    raise exception 'Bilgilendirmeyi değiştirme yetkiniz yok.';
  end if;
  return new;
end $$;
revoke execute on function guard_announcement() from public, anon, authenticated;
-- ad sırası: announcements_stamp'tan önce çalışır
create trigger announcements_guard before update on announcements for each row execute function guard_announcement();

create or replace function can_edit_announcement(aid uuid) returns boolean language sql stable security definer set search_path = public as $$
  select coalesce((select my_role() = 'admin' or (a.created_by = auth.uid() and (has_perm('bilgilendirmeler','add') or has_perm('bilgilendirmeler','edit')))
                   from announcements a where a.id = aid), false) $$;

drop policy bilgi_ek_insert on storage.objects;
drop policy bilgi_ek_delete on storage.objects;
create policy bilgi_ek_insert on storage.objects for insert to authenticated
  with check (bucket_id = 'bilgilendirme-ekleri' and exists (select 1 from public.announcements a
    where a.id::text = split_part(objects.name, '/', 1) and public.can_edit_announcement(a.id)));
create policy bilgi_ek_delete on storage.objects for delete to authenticated
  using (bucket_id = 'bilgilendirme-ekleri' and exists (select 1 from public.announcements a
    where a.id::text = split_part(objects.name, '/', 1) and public.can_edit_announcement(a.id)));

commit;

-- ===== v40: Süpervizör rol gücü sabit 5; otomatik atama admin / manager'a görev vermez =====
-- v40: Süpervizör rol gücü sabit 5; otomatik atama admin / manager'a görev vermez.
-- Supabase > SQL Editor'de bir kez çalıştırın. Kodu yayınlamadan ÖNCE çalıştırılmalı.

-- Admin, Manager (role = 'admin') ve Süpervizör: rol gücü her zaman 5, görev derecesi sınırlamaz
create or replace function power_of(uid uuid) returns int language sql stable security definer set search_path = public as $$
  select case when role in ('admin','supervisor') then 5 else power end from profiles where id = uid $$;
create or replace function my_power() returns int language sql stable security definer set search_path = public as $$
  select case when role in ('admin','supervisor') then 5 else power end from profiles where id = auth.uid() and active $$;
update profiles set power = 5 where role in ('admin','supervisor') and power <> 5;

-- Otomatik atama havuzundan admin ve manager çıkarılır (ikisinin de role değeri 'admin').
do $do$
declare def text; patched text;
begin
  def := pg_get_functiondef('public.apply_plan_assignments(date,date)'::regprocedure);
  patched := replace(def, 'join profiles pr on pr.id = s.profile_id and pr.active',
                          $r$join profiles pr on pr.id = s.profile_id and pr.active and pr.role <> 'admin'$r$);
  if patched = def then raise exception 'apply_plan_assignments beklenen biçimde değil.'; end if;
  execute patched;
end $do$;

-- v42: Kullanım takibi (uygulama açıkken otomatik "buradayım" kaydı).
-- Supabase > SQL Editor'de bir kez çalıştırın. Kodu yayınlamadan ÖNCE çalıştırılmalı.
begin;

-- Kişi başına 5 dakikalık dilimde tek satır; 30 günden eskiler cron ile silinir
create table app_presence (
  user_id uuid not null references profiles(id) on delete cascade,
  slot timestamptz not null,
  first_seen timestamptz not null default now(),
  last_seen timestamptz not null default now(),
  primary key (user_id, slot)
);
create index on app_presence (slot);
create index on app_presence (first_seen);
alter table app_presence enable row level security;
create policy app_presence_read on app_presence for select to authenticated using (my_role() in ('admin','supervisor'));
revoke all on app_presence from anon, authenticated;
grant select on app_presence to authenticated;      -- yazma yalnızca touch_presence() ile
grant all on app_presence to service_role;

-- Kullanıcı ve saat sunucuda belirlenir; pasif hesap kayıt bırakmaz
create function touch_presence() returns void language sql security definer set search_path = public as $$
  insert into app_presence (user_id, slot)
  select id, to_timestamp(floor(extract(epoch from now()) / 300) * 300) from profiles where id = auth.uid() and active
  on conflict (user_id, slot) do update set last_seen = now()
$$;
revoke execute on function touch_presence() from public, anon;
grant execute on function touch_presence() to authenticated;

commit;

-- v43: Görev görünürlüğü (hangi gruplar görsün) ve yeni kullanıcı grubu "Bellcaptain".
alter table profiles drop constraint profiles_user_group_check;
alter table profiles add constraint profiles_user_group_check
  check (user_group in ('admin','manager','supervisor','receptionist','santralist','rezidans','bellboy','bellcaptain','buggy','trainee'));
alter table role_permissions drop constraint role_permissions_user_group_check;
alter table role_permissions add constraint role_permissions_user_group_check
  check (user_group in ('supervisor','receptionist','santralist','rezidans','bellboy','bellcaptain','buggy','trainee'));
alter table tasks add column audience text[]
  check (audience is null or (cardinality(audience) > 0 and audience <@ array['resepsiyon','bellboy_buggy','rezidans']));
alter table templates add column audience text[]
  check (audience is null or (cardinality(audience) > 0 and audience <@ array['resepsiyon','bellboy_buggy','rezidans']));

-- v44: Tekrarlayan görevde "vardiya başladıktan N dakika sonra" bitiş süresi.
alter table templates add column due_after_min int check (due_after_min is null or due_after_min between 1 and 480);


-- ===== v45: devir notları departman bazında =====

-- Kullanıcının departmanı; lib/util.js içindeki TEAMS ile aynı eşleme. Yönetim için varsayılan: resepsiyon
create function my_team() returns text language sql stable security definer set search_path = public as $$
  select coalesce((
    select case
      when user_group = 'rezidans' then 'rezidans'
      when user_group in ('bellboy','bellcaptain','buggy') then 'bellboy_buggy'
      else 'resepsiyon' end
    from profiles where id = auth.uid()), 'resepsiyon') $$;
revoke execute on function my_team() from public, anon;
grant execute on function my_team() to authenticated, service_role;

alter table handover_notes add column department text not null default 'resepsiyon'
  check (department in ('resepsiyon','rezidans','bellboy_buggy'));

-- Eski notlar, yazan kişinin şimdiki grubuna göre dağıtılır (diğerleri resepsiyonda kalır)
update handover_notes n set department = case when p.user_group = 'rezidans' then 'rezidans' else 'bellboy_buggy' end
  from profiles p where p.id = n.created_by and p.user_group in ('rezidans','bellboy','bellcaptain','buggy');

alter table handover_notes alter column department set default my_team();
create index on handover_notes (department, created_at desc);

-- Yönetici / Manager / Süpervizör hepsini, diğerleri yalnızca kendi departmanını görür, ekler, siler
drop policy "notes_read" on handover_notes;
drop policy "notes_insert" on handover_notes;
drop policy "notes_delete" on handover_notes;
create policy "notes_read" on handover_notes for select to authenticated
  using (my_role() in ('admin','supervisor') or (my_role() is not null and department = my_team()));
create policy "notes_insert" on handover_notes for insert to authenticated
  with check (created_by = auth.uid()
    and (my_role() in ('admin','supervisor') or (my_role() is not null and department = my_team())));
create policy "notes_delete" on handover_notes for delete to authenticated
  using (my_role() in ('admin','supervisor')
    or (my_role() is not null and created_by = auth.uid() and department = my_team()));


-- ===== v46: Check-in Kontrol =====

-- Yeni yetki modülü: Check-in Kontrol (Yönetici ve Manager her zaman tam yetkili; Süpervizör ve Resepsiyonist varsayılan olarak kullanır)
alter table public.role_permissions drop constraint role_permissions_module_check;
alter table public.role_permissions add constraint role_permissions_module_check
  check (module in ('gorevlerim','vardiya','vardiya_plani','bilgilendirmeler','gruplar','checkin'));
insert into public.role_permissions (user_group, module, can_view, can_add, can_edit, can_delete)
select g, 'checkin', g in ('supervisor','receptionist'), g in ('supervisor','receptionist'), g in ('supervisor','receptionist'), g = 'supervisor'
from unnest(array['supervisor','receptionist','santralist','rezidans','bellboy','bellcaptain','buggy','trainee']) g
on conflict (user_group, module) do nothing;

-- Voucher kontrolü raporları
create table public.checkin_reports (
  id uuid primary key default gen_random_uuid(),
  created_at timestamptz not null default now(),
  created_by uuid not null default auth.uid() references public.profiles(id),
  kontrol_tarihi date,
  ozet jsonb not null default '{}'
);
create index on public.checkin_reports (created_at);

create table public.checkin_report_rows (
  id uuid primary key default gen_random_uuid(),
  report_id uuid not null references public.checkin_reports(id) on delete cascade,
  sira int not null default 0,
  durum text not null check (durum in ('ok','warn','err')),
  kind text not null default 'match' check (kind in ('match','unmatched')),
  oda_no text not null default '',
  acenta text not null default '',
  voucher_no text not null default '',
  misafirler text not null default '',
  farklar jsonb not null default '[]',
  detay jsonb not null default '{}',
  takip_durumu text check (takip_durumu in ('bildirildi','duzeltildi','onaylandi')),
  note text not null default ''
);
create index on public.checkin_report_rows (report_id, sira);

-- Ayarlar: konsept eşleme (sıra önemli), oda tipi alias, küçük anahtar-değer tablosu
create table public.concept_map (
  id uuid primary key default gen_random_uuid(),
  voucher_key text not null unique,
  pms_code text not null,
  sort_order int not null default 0          -- küçük olan önce denenir; ilk eşleşen kazanır
);
create table public.room_alias (voucher_key text primary key, pms_key text not null);
create table public.checkin_settings (key text primary key, value jsonb not null);
insert into public.concept_map (voucher_key, pms_code, sort_order) values
  ('ULTRAHERSEYDAHIL','UHD',10), ('ULTRAALLINCLUSIVE','UHD',20), ('ALLINCLUSIVE','AI',30), ('HERSEYDAHIL','AI',40);
insert into public.room_alias (voucher_key, pms_key) values
  ('RESIDENCE11','RESIDENCEDELUXE11'), ('RESIDENCE10','RESIDENCESTUDIO10');   -- tahmin: PMS oda adlarıyla doğrulayın
insert into public.checkin_settings (key, value) values
  ('excluded_agencies','["INDIVIDUAL","BOOKING.COM"]'), ('retention_days','30'), ('istisna_iki_kisi','true');

-- Kayıt belgesi kontrolü: vardiya oturumları, onaylar, istisnalar
create table public.kb_sessions (
  id uuid primary key default gen_random_uuid(),
  created_at timestamptz not null default now(),
  created_by uuid not null default auth.uid() references public.profiles(id),
  kontrol_tarihi date,
  pms jsonb not null default '[]',          -- [{ room_no, guests, agency, arrival, departure }]
  status text not null default 'acik' check (status in ('acik','kapali')),
  closed_at timestamptz,
  closed_by uuid references public.profiles(id)
);
create index on public.kb_sessions (created_at);

create table public.kb_entries (
  id uuid primary key default gen_random_uuid(),
  session_id uuid not null references public.kb_sessions(id) on delete cascade,
  created_at timestamptz not null default now(),
  created_by uuid not null default auth.uid() references public.profiles(id),
  tur text not null check (tur in ('onay','istisna')),
  oda_no text not null,
  girilen_isim text not null,
  pms_isim text,
  sonuc text not null check (sonuc in ('uyumlu','benzer','farkli','listede_yok')),
  anahtar_verildi boolean,
  note text not null default '',
  durum text check (durum in ('acik','kapandi')),   -- yalnızca istisnalar için
  closed_by uuid references public.profiles(id),
  closed_at timestamptz,
  kapatma_notu text
);
create index on public.kb_entries (session_id, created_at);

alter table public.checkin_reports enable row level security;
alter table public.checkin_report_rows enable row level security;
alter table public.concept_map enable row level security;
alter table public.room_alias enable row level security;
alter table public.checkin_settings enable row level security;
alter table public.kb_sessions enable row level security;
alter table public.kb_entries enable row level security;

-- Yetkiler role_permissions 'checkin' modülünden gelir (has_perm). Ayarları yalnızca yönetici / süpervizör değiştirir.
create policy cr_read on public.checkin_reports for select to authenticated using (has_perm('checkin','view'));
create policy cr_add on public.checkin_reports for insert to authenticated with check (has_perm('checkin','add') and created_by = auth.uid());
create policy cr_del on public.checkin_reports for delete to authenticated using (has_perm('checkin','delete') or (has_perm('checkin','add') and created_by = auth.uid()));
create policy crr_read on public.checkin_report_rows for select to authenticated using (has_perm('checkin','view'));
create policy crr_add on public.checkin_report_rows for insert to authenticated
  with check (has_perm('checkin','add') and exists (select 1 from public.checkin_reports r where r.id = report_id and r.created_by = auth.uid()));
create policy crr_upd on public.checkin_report_rows for update to authenticated using (has_perm('checkin','edit')) with check (has_perm('checkin','edit'));

create policy cm_read on public.concept_map for select to authenticated using (has_perm('checkin','view'));
create policy cm_write on public.concept_map for all to authenticated using (my_role() in ('admin','supervisor')) with check (my_role() in ('admin','supervisor'));
create policy ra_read on public.room_alias for select to authenticated using (has_perm('checkin','view'));
create policy ra_write on public.room_alias for all to authenticated using (my_role() in ('admin','supervisor')) with check (my_role() in ('admin','supervisor'));
create policy cs_read on public.checkin_settings for select to authenticated using (has_perm('checkin','view'));
create policy cs_write on public.checkin_settings for all to authenticated using (my_role() in ('admin','supervisor')) with check (my_role() in ('admin','supervisor'));

create policy kbs_read on public.kb_sessions for select to authenticated using (has_perm('checkin','view'));
create policy kbs_add on public.kb_sessions for insert to authenticated with check (has_perm('checkin','add') and created_by = auth.uid());
create policy kbs_upd on public.kb_sessions for update to authenticated using (has_perm('checkin','edit')) with check (has_perm('checkin','edit'));
create policy kbs_del on public.kb_sessions for delete to authenticated using (has_perm('checkin','delete'));
create policy kbe_read on public.kb_entries for select to authenticated using (has_perm('checkin','view'));
create policy kbe_add on public.kb_entries for insert to authenticated
  with check (has_perm('checkin','add') and created_by = auth.uid() and exists (select 1 from public.kb_sessions s where s.id = session_id and s.status = 'acik'));
create policy kbe_upd on public.kb_entries for update to authenticated using (tur = 'istisna' and has_perm('checkin','edit')) with check (tur = 'istisna' and has_perm('checkin','edit'));

-- Bu proje otomatik yetki vermez: grantler açıkça yazılır (yalnızca takip / kapatma alanları güncellenebilir)
revoke all on public.checkin_reports, public.checkin_report_rows, public.concept_map, public.room_alias, public.checkin_settings, public.kb_sessions, public.kb_entries from anon, authenticated;
grant select, insert, delete on public.checkin_reports to authenticated;
grant select, insert on public.checkin_report_rows to authenticated;
grant update (takip_durumu, note) on public.checkin_report_rows to authenticated;
grant select, insert, update, delete on public.concept_map, public.room_alias, public.checkin_settings to authenticated;
grant select, insert, delete on public.kb_sessions to authenticated;
grant update (status, closed_at, closed_by) on public.kb_sessions to authenticated;
grant select, insert on public.kb_entries to authenticated;
grant update (durum, closed_by, closed_at, kapatma_notu) on public.kb_entries to authenticated;
grant all on public.checkin_reports, public.checkin_report_rows, public.concept_map, public.room_alias, public.checkin_settings, public.kb_sessions, public.kb_entries to service_role;

-- Saklama süresi (checkin_settings.retention_days, varsayılan 30 gün) dolan kayıtlar silinir; günlük cron çağırır
create function public.purge_checkin_reports() returns int language plpgsql security definer set search_path = public as $$
declare days int; n int; m int;
begin
  select coalesce((select (value #>> '{}')::int from checkin_settings where key = 'retention_days'), 30) into days;
  delete from checkin_reports where created_at < now() - make_interval(days => greatest(days, 1));
  get diagnostics n = row_count;
  delete from kb_sessions where created_at < now() - make_interval(days => greatest(days, 1));
  get diagnostics m = row_count;
  return n + m;
end $$;
revoke execute on function public.purge_checkin_reports() from public, anon, authenticated;
grant execute on function public.purge_checkin_reports() to service_role;

-- v47: Check-in Kontrol raporlarında yönetici onayı, oturum iptali ve onaylı raporlar için 1 yıl saklama.
-- Supabase > SQL Editor'de bir kez çalıştırın; HEMEN ardından yeni kodu yayınlayın (eski "Vardiyayı kapat" düğmesi bu dosyadan sonra çalışmaz).

-- Durumlar: kayıt oturumu acik → bekliyor → onaylandi | geri; acik/geri → iptal ('kapali' eski kayıtlar)
alter table public.kb_sessions drop constraint kb_sessions_status_check;
alter table public.kb_sessions add constraint kb_sessions_status_check
  check (status in ('acik','bekliyor','onaylandi','geri','iptal','kapali'));
alter table public.kb_sessions
  add column submitted_by uuid references public.profiles(id),
  add column submitted_at timestamptz,
  add column decided_by uuid references public.profiles(id),
  add column decided_at timestamptz,
  add column durum_notu text not null default '';

alter table public.checkin_reports
  add column status text not null default 'taslak' check (status in ('taslak','bekliyor','onaylandi','geri')),
  add column submitted_by uuid references public.profiles(id),
  add column submitted_at timestamptz,
  add column decided_by uuid references public.profiles(id),
  add column decided_at timestamptz,
  add column durum_notu text not null default '';

-- Onay sırası: 4 Yönetici, 3 Manager, 2 Süpervizör, 1 diğer personel (lib/onay.js ile aynı)
create function public.onay_sira(p uuid) returns int language sql stable security definer set search_path = public as $$
  select case when user_group = 'manager' then 3 when role = 'admin' then 4 when role = 'supervisor' then 2 else 1 end
  from profiles where id = p $$;
revoke execute on function public.onay_sira(uuid) from public, anon, authenticated;

-- Onaya gönder: hazırlayanın kendisi ya da süpervizör ve üstü
create function public.onaya_gonder(p_tur text, p_id uuid) returns void language plpgsql security definer set search_path = public as $$
declare v_owner uuid; v_status text;
begin
  if my_role() is null or not has_perm('checkin','add') then raise exception 'Bu işlem için yetkiniz yok.'; end if;
  if p_tur = 'kayit' then
    select created_by, status into v_owner, v_status from kb_sessions where id = p_id for update;
  elsif p_tur = 'voucher' then
    select created_by, status into v_owner, v_status from checkin_reports where id = p_id for update;
  end if;
  if v_owner is null then raise exception 'Kayıt bulunamadı.'; end if;
  if v_owner <> auth.uid() and my_role() not in ('admin','supervisor') then raise exception 'Yalnızca kendi kaydınızı onaya gönderebilirsiniz.'; end if;
  if p_tur = 'kayit' then
    if v_status not in ('acik','geri','kapali') then raise exception 'Bu oturum onaya gönderilemez.'; end if;
    if exists (select 1 from kb_entries where session_id = p_id and tur = 'istisna' and durum = 'acik') then
      raise exception 'Açık istisnalar kapatılmadan oturum bitirilemez.'; end if;
    update kb_sessions set status = 'bekliyor', submitted_by = auth.uid(), submitted_at = now(), closed_by = auth.uid(), closed_at = now(),
      decided_by = null, decided_at = null, durum_notu = '' where id = p_id;
  else
    if v_status not in ('taslak','geri') then raise exception 'Bu rapor onaya gönderilemez.'; end if;
    update checkin_reports set status = 'bekliyor', submitted_by = auth.uid(), submitted_at = now(),
      decided_by = null, decided_at = null, durum_notu = '' where id = p_id;
  end if;
end $$;

-- Onayla / geri gönder: kontrolü yapanlardan üst seviye; Yönetici kontrolünü başka bir Yönetici onaylar
create function public.onay_karar(p_tur text, p_id uuid, p_onay boolean, p_not text default '') returns void
language plpgsql security definer set search_path = public as $$
declare v_status text; v_who uuid[]; v_me int; v_max int;
begin
  if my_role() is null or not has_perm('checkin','view') then raise exception 'Bu işlem için yetkiniz yok.'; end if;
  if p_tur = 'kayit' then
    select status, array[created_by, submitted_by] into v_status, v_who from kb_sessions where id = p_id for update;
    v_who := v_who || array(select distinct created_by from kb_entries where session_id = p_id);
  elsif p_tur = 'voucher' then
    select status, array[created_by, submitted_by] into v_status, v_who from checkin_reports where id = p_id for update;
  end if;
  if v_status is distinct from 'bekliyor' then raise exception 'Bu kayıt onay beklemiyor.'; end if;
  v_me := onay_sira(auth.uid());
  select max(onay_sira(u)) into v_max from unnest(v_who) u;
  if auth.uid() = any(v_who) or v_me < 2 or not (v_me > v_max or (v_me = 4 and v_max = 4)) then
    raise exception 'Bu raporu yalnızca kontrolü yapanların üst seviyesindeki bir kullanıcı onaylayabilir.'; end if;
  if not p_onay and btrim(coalesce(p_not,'')) = '' then raise exception 'Geri gönderme sebebini yazın.'; end if;
  if p_tur = 'kayit' then
    update kb_sessions set status = case when p_onay then 'onaylandi' else 'geri' end,
      decided_by = auth.uid(), decided_at = now(), durum_notu = btrim(coalesce(p_not,'')) where id = p_id;
  else
    update checkin_reports set status = case when p_onay then 'onaylandi' else 'geri' end,
      decided_by = auth.uid(), decided_at = now(), durum_notu = btrim(coalesce(p_not,'')) where id = p_id;
  end if;
end $$;

-- Açık oturumu iptal: Yönetici, Manager, Süpervizör; sebep zorunlu, oturum silinmez
create function public.kb_iptal(p_id uuid, p_not text) returns void language plpgsql security definer set search_path = public as $$
begin
  if coalesce(my_role(),'') not in ('admin','supervisor') then raise exception 'Oturumu yalnızca yönetici, manager veya süpervizör iptal edebilir.'; end if;
  if btrim(coalesce(p_not,'')) = '' then raise exception 'İptal sebebini yazın.'; end if;
  update kb_sessions set status = 'iptal', decided_by = auth.uid(), decided_at = now(), durum_notu = btrim(p_not)
    where id = p_id and status in ('acik','geri');
  if not found then raise exception 'Yalnızca açık oturum iptal edilebilir.'; end if;
end $$;

revoke execute on function public.onaya_gonder(text,uuid), public.onay_karar(text,uuid,boolean,text), public.kb_iptal(uuid,text) from public, anon;
grant execute on function public.onaya_gonder(text,uuid), public.onay_karar(text,uuid,boolean,text), public.kb_iptal(uuid,text) to authenticated;

-- Durum yalnızca yukarıdaki fonksiyonlarla değişir
drop policy kbs_upd on public.kb_sessions;
revoke update on public.kb_sessions from authenticated;
revoke update (status, closed_at, closed_by) on public.kb_sessions from authenticated;

drop policy kbs_add on public.kb_sessions;
create policy kbs_add on public.kb_sessions for insert to authenticated
  with check (has_perm('checkin','add') and created_by = auth.uid() and status = 'acik' and submitted_by is null and decided_by is null);
drop policy cr_add on public.checkin_reports;
create policy cr_add on public.checkin_reports for insert to authenticated
  with check (has_perm('checkin','add') and created_by = auth.uid() and status = 'taslak' and submitted_by is null and decided_by is null);

-- Geri gönderilen oturum yeniden düzenlenebilir; onaylanan rapor kilitlidir ve elle silinemez
drop policy kbe_add on public.kb_entries;
create policy kbe_add on public.kb_entries for insert to authenticated
  with check (has_perm('checkin','add') and created_by = auth.uid() and exists (select 1 from public.kb_sessions s where s.id = session_id and s.status in ('acik','geri')));
drop policy kbe_upd on public.kb_entries;
create policy kbe_upd on public.kb_entries for update to authenticated
  using (tur = 'istisna' and has_perm('checkin','edit') and exists (select 1 from public.kb_sessions s where s.id = session_id and s.status in ('acik','geri')))
  with check (tur = 'istisna' and has_perm('checkin','edit'));
drop policy kbs_del on public.kb_sessions;
create policy kbs_del on public.kb_sessions for delete to authenticated using (has_perm('checkin','delete') and status <> 'onaylandi');
drop policy cr_del on public.checkin_reports;
create policy cr_del on public.checkin_reports for delete to authenticated
  using (status <> 'onaylandi' and (has_perm('checkin','delete') or (has_perm('checkin','add') and created_by = auth.uid())));
drop policy crr_upd on public.checkin_report_rows;
create policy crr_upd on public.checkin_report_rows for update to authenticated
  using (has_perm('checkin','edit') and exists (select 1 from public.checkin_reports r where r.id = report_id and r.status <> 'onaylandi'))
  with check (has_perm('checkin','edit'));
drop policy crr_add on public.checkin_report_rows;
create policy crr_add on public.checkin_report_rows for insert to authenticated
  with check (has_perm('checkin','add') and exists (select 1 from public.checkin_reports r where r.id = report_id and r.created_by = auth.uid() and r.status = 'taslak'));

-- Saklama: onaylanan / onay bekleyen 1 yıl, diğerleri ayarlardaki gün sayısı (varsayılan 30)
create or replace function public.purge_checkin_reports() returns int language plpgsql security definer set search_path = public as $$
declare days int; n int; m int;
begin
  select coalesce((select (value #>> '{}')::int from checkin_settings where key = 'retention_days'), 30) into days;
  delete from checkin_reports where created_at < now() - case when status in ('bekliyor','onaylandi') then interval '365 days' else make_interval(days => greatest(days, 1)) end;
  get diagnostics n = row_count;
  delete from kb_sessions where created_at < now() - case when status in ('bekliyor','onaylandi') then interval '365 days' else make_interval(days => greatest(days, 1)) end;
  get diagnostics m = row_count;
  return n + m;
end $$;


-- ===== v48: vardiya kanal sorumluluğu =====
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

-- ===== v49: herkes görev açabilir =====
drop policy tasks_insert on tasks;
create policy tasks_insert on tasks for insert to authenticated with check (
  my_role() in ('admin','supervisor')
  or (my_role() = 'receptionist' and cat_visible(category_id)
      and kind = 'normal' and status = 'open'
      and template_id is null and group_id is null and rule_id is null
      and created_by = auth.uid()));

-- ===== v50: elle atama ve kanal silme =====
alter table public.duty_channels add column deleted boolean not null default false;  -- silinen kanal listeden kalkar, geçmişi kalır
alter table public.duty_assignments drop constraint duty_assignments_source_check,
  add constraint duty_assignments_source_check check (source in ('auto','self','manual'));
alter table public.duty_log drop constraint duty_log_source_check,
  add constraint duty_log_source_check check (source in ('auto','self','manual'));

-- Elle atama (manual) üstüne alma gibi korunur
create or replace function public.apply_channel_assignments(p_from date default null, p_to date default null) returns jsonb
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
        where d.duty_date = v_day and d.shift = sh.code and d.user_id = any (v_pool) and (d.source in ('self','manual') or v_started)
        group by d.user_id
      ) k;

      for ch in select * from duty_channels where active order by weight desc, sort, name, id loop
        select d.user_id, d.source into old from duty_assignments d
          where d.duty_date = v_day and d.shift = sh.code and d.channel_id = ch.id;
        continue when old.user_id = any (v_pool) and (old.source in ('self','manual') or v_started);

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

-- Elle seçilebilecek kişiler: o gün o vardiyada planlı resepsiyonistler
create function public.duty_candidates(p_date date, p_shift text) returns setof uuid
language sql stable security definer set search_path = public as $$
  select p.uid from duty_pool(p_date) p where p.shift = p_shift and my_role() in ('admin','supervisor')
$$;
revoke execute on function public.duty_candidates(date, text) from public, anon;
grant execute on function public.duty_candidates(date, text) to authenticated;

-- Yönetici / süpervizör sorumluyu değiştirir. p_user boşsa kanal otomatik dağıtıma döner.
create function public.assign_channel(p_channel uuid, p_date date, p_shift text, p_user uuid) returns void
language plpgsql security definer set search_path = public as $$
declare sh shift_types%rowtype; v_old uuid;
begin
  if coalesce(my_role() not in ('admin','supervisor'), true) then raise exception 'Bu işlem için yetkiniz yok.'; end if;
  perform pg_advisory_xact_lock(hashtext('duty_assignments'));
  select * into sh from shift_types where code = p_shift and code in ('A','B','C');
  if not found then raise exception 'Vardiya geçersiz.'; end if;
  if (p_date + sh.end_offset) + sh.end_time <= now() at time zone 'Europe/Nicosia' then raise exception 'Bu vardiya bitmiş.'; end if;
  if not exists (select 1 from duty_channels where id = p_channel and active) then raise exception 'Kanal bulunamadı.'; end if;
  select user_id into v_old from duty_assignments where duty_date = p_date and shift = p_shift and channel_id = p_channel;

  if p_user is null then
    delete from duty_assignments where duty_date = p_date and shift = p_shift and channel_id = p_channel;
    perform apply_channel_assignments(p_date, p_date);
    return;
  end if;
  if not exists (select 1 from duty_pool(p_date) p where p.uid = p_user and p.shift = p_shift) then
    raise exception 'Seçilen kişi bu vardiyada planlı değil.'; end if;
  insert into duty_assignments (duty_date, shift, channel_id, user_id, source)
    values (p_date, p_shift, p_channel, p_user, 'manual')
    on conflict (duty_date, shift, channel_id) do update set user_id = excluded.user_id, source = 'manual', assigned_at = now();
  if v_old is distinct from p_user then
    insert into duty_log (duty_date, shift, channel_id, from_user, to_user, source)
      values (p_date, p_shift, p_channel, v_old, p_user, 'manual');
  end if;
end $$;
revoke execute on function public.assign_channel(uuid, date, text, uuid) from public, anon;
grant execute on function public.assign_channel(uuid, date, text, uuid) to authenticated;

-- ===== v51: modül yetkileri =====
alter table public.role_permissions drop constraint role_permissions_module_check;
alter table public.role_permissions add constraint role_permissions_module_check
  check (module in ('gorevlerim','vardiya','vardiya_plani','bilgilendirmeler','gruplar','checkin','devir','operasyon','kort'));

-- Eksik satırlar bugünkü davranışla tamamlanır (var olan ayarlar korunur)
insert into public.role_permissions (user_group, module, can_view, can_add, can_edit, can_delete)
select g, m,
  m <> 'kort' or g in ('supervisor','rezidans'),
  m = 'devir' or (g = 'supervisor' and m in ('vardiya','gruplar','bilgilendirmeler')),
  g = 'supervisor' and m in ('vardiya','gruplar','bilgilendirmeler'),
  m = 'devir' or (g = 'supervisor' and m in ('vardiya','gruplar','bilgilendirmeler'))
from unnest(array['supervisor','receptionist','santralist','rezidans','bellboy','bellcaptain','buggy','trainee']) g
cross join unnest(array['vardiya','vardiya_plani','bilgilendirmeler','gruplar','devir','operasyon','kort']) m
on conflict (user_group, module) do nothing;

-- "restrictive" kurallar var olan kuralları yalnızca daraltır
create policy mod_devir_read on public.handover_notes as restrictive for select to authenticated using (has_perm('devir','view'));
create policy mod_devir_add on public.handover_notes as restrictive for insert to authenticated with check (has_perm('devir','add'));
create policy mod_devir_del on public.handover_notes as restrictive for delete to authenticated using (has_perm('devir','delete'));
create policy mod_bilgi_read on public.announcements as restrictive for select to authenticated using (has_perm('bilgilendirmeler','view'));
create policy mod_bilgi_files on public.announcement_files as restrictive for select to authenticated using (has_perm('bilgilendirmeler','view'));
create policy mod_plan_read on public.staff_plan as restrictive for select to authenticated using ((select my_role()) in ('admin','supervisor') or has_perm('vardiya_plani','view'));
create policy mod_stats_read on public.daily_stats as restrictive for select to authenticated using ((select my_role()) in ('admin','supervisor') or has_perm('vardiya_plani','view'));
create policy mod_groups_read on public.beo_groups as restrictive for select to authenticated using ((select my_role()) in ('admin','supervisor') or has_perm('gruplar','view') or has_perm('operasyon','view'));

-- Vardiya Görevleri kapalıysa kişi yalnızca kendisiyle ilgili görevleri, misafir taleplerini ve (yetkisi varsa) grup görevlerini görür
create function public.task_mine(t uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from task_items i where i.task_id = t and i.assignee = auth.uid())
      or exists (select 1 from cash_handovers h where h.task_id = t and (h.giver = auth.uid() or h.receiver = auth.uid()))
$$;
revoke execute on function public.task_mine(uuid) from public, anon;
grant execute on function public.task_mine(uuid) to authenticated;
create policy mod_tasks_read on public.tasks as restrictive for select to authenticated using (
  (select my_role()) in ('admin','supervisor') or has_perm('vardiya','view') or assignee = auth.uid() or created_by = auth.uid() or task_mine(id)
  or category_id = (select id from categories where name = 'Misafir&Takip')
  or (group_id is not null and has_perm('gruplar','view')));

do $$ declare t text; begin
  foreach t in array array['court_apartments','court_reservations','court_log'] loop
    if to_regclass('public.' || t) is not null then
      execute format('create policy mod_kort on public.%I as restrictive for all to authenticated using (has_perm(''kort'',''view'')) with check (has_perm(''kort'',''view''))', t);
    end if;
  end loop;
end $$;

-- ===== v52: GR grubu =====
alter table public.profiles drop constraint profiles_user_group_check;
alter table public.profiles add constraint profiles_user_group_check
  check (user_group in ('admin','manager','supervisor','receptionist','santralist','rezidans','bellboy','bellcaptain','buggy','trainee','gr'));
alter table public.role_permissions drop constraint role_permissions_user_group_check;
alter table public.role_permissions add constraint role_permissions_user_group_check
  check (user_group in ('supervisor','receptionist','santralist','rezidans','bellboy','bellcaptain','buggy','trainee','gr'));

-- GR: Haftalık Operasyon, Grup Operasyonları ve Duyuru Merkezi (yalnızca görüntüleme)
insert into public.role_permissions (user_group, module, can_view, can_add, can_edit, can_delete)
select 'gr', m, m in ('operasyon','gruplar','bilgilendirmeler'), false, false, false
from unnest(array['vardiya','vardiya_plani','bilgilendirmeler','gruplar','checkin','devir','operasyon','kort']) m;

-- ===== v53: sorumlu havuzu =====
create or replace function public.duty_pool(p_date date) returns table (uid uuid, shift text)
language sql stable security definer set search_path = public as $$
  select distinct on (iv.staff_id) iv.uid, w.code
  from (
    select s.id as staff_id, s.profile_id as uid,
           (p_date + a.start_offset) + a.start_time as s_at,
           (p_date + b.end_offset) + b.end_time as e_at
    from staff_plan sp
    join staff s on s.id = sp.staff_id and s.active
    join profiles pr on pr.id = s.profile_id and pr.active and pr.user_group in ('receptionist','santralist','supervisor')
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

create or replace function public.claim_channel(p_channel uuid, p_date date, p_shift text) returns void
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
    raise exception 'Yalnızca bu vardiyada planlı resepsiyonist, santralist ve süpervizörler kanal alabilir.'; end if;

  select user_id into v_old from duty_assignments where duty_date = p_date and shift = p_shift and channel_id = p_channel;
  insert into duty_assignments (duty_date, shift, channel_id, user_id, source)
    values (p_date, p_shift, p_channel, auth.uid(), 'self')
    on conflict (duty_date, shift, channel_id) do update set user_id = excluded.user_id, source = 'self', assigned_at = now();
  if v_old is distinct from auth.uid() then
    insert into duty_log (duty_date, shift, channel_id, from_user, to_user, source)
      values (p_date, p_shift, p_channel, v_old, auth.uid(), 'self');
  end if;
end $$;

-- ===== v55: vardiya kapatma / devir, devir takibi, Shift Leader =====

-- 1) Shift Leader: yetkileri Süpervizör ile aynı başlar (modül yetkileri Rol yetkileri sayfasından değiştirilebilir)
alter table public.profiles drop constraint profiles_user_group_check;
alter table public.profiles add constraint profiles_user_group_check
  check (user_group in ('admin','manager','supervisor','shift_leader','receptionist','santralist','rezidans','bellboy','bellcaptain','buggy','trainee','gr'));
alter table public.role_permissions drop constraint role_permissions_user_group_check;
alter table public.role_permissions add constraint role_permissions_user_group_check
  check (user_group in ('supervisor','shift_leader','receptionist','santralist','rezidans','bellboy','bellcaptain','buggy','trainee','gr'));
alter table public.role_permissions drop constraint role_permissions_module_check;
alter table public.role_permissions add constraint role_permissions_module_check
  check (module in ('gorevlerim','vardiya','vardiya_plani','bilgilendirmeler','gruplar','checkin','devir','operasyon','kort','vardiya_kapat','devir_takip'));

-- Yeni modüller: kapatma/devralma Süpervizör ve Resepsiyonist, takip yalnızca Süpervizör (Yönetici/Manager her zaman)
insert into public.role_permissions (user_group, module, can_view, can_add, can_edit, can_delete)
select g, m, case m when 'vardiya_kapat' then g in ('supervisor','receptionist') else g = 'supervisor' end, false, false, false
from unnest(array['supervisor','receptionist','santralist','rezidans','bellboy','bellcaptain','buggy','trainee','gr']) g
cross join unnest(array['vardiya_kapat','devir_takip']) m
on conflict (user_group, module) do nothing;

insert into public.role_permissions (user_group, module, can_view, can_add, can_edit, can_delete)
select 'shift_leader', module, can_view, can_add, can_edit, can_delete from public.role_permissions where user_group = 'supervisor'
on conflict (user_group, module) do nothing;

-- 2) Devir notları "kapatılana kadar açık". İki günden eski notlar kapalı sayılır
alter table public.handover_notes add column closed_at timestamptz, add column closed_by uuid references public.profiles(id) on delete set null;
update public.handover_notes set closed_at = now() where created_at < now() - interval '48 hours';

create function public.devir_notu_kapat(p_id uuid) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not has_perm('devir','add') then raise exception 'Not kapatma yetkiniz yok.'; end if;
  update handover_notes set closed_at = now(), closed_by = auth.uid()
    where id = p_id and closed_at is null and (my_role() in ('admin','supervisor') or department = my_team());
  if not found then raise exception 'Not bulunamadı veya zaten kapatılmış.'; end if;
end $$;
revoke execute on function public.devir_notu_kapat(uuid) from public, anon;
grant execute on function public.devir_notu_kapat(uuid) to authenticated;

-- 3) Vardiya kapanış kaydı
create table public.shift_closings (
  id uuid primary key default gen_random_uuid(),
  duty_date date not null,                    -- vardiya günü (C: ertesi sabaha sarkar)
  shift text not null check (shift in ('A','B','C')),
  status text not null default 'bekliyor' check (status in ('bekliyor','kapali','iade')),
  giver uuid not null references public.profiles(id),
  giver_at timestamptz not null default now(),
  receiver uuid references public.profiles(id),
  receiver_at timestamptz,
  cash_path text not null,
  snapshot jsonb not null,                    -- imzalandığı andaki liste; sonradan değişmez
  rejected_by uuid references public.profiles(id),
  rejected_at timestamptz,
  reject_reason text,
  check (status <> 'kapali' or (receiver is not null and receiver <> giver))
);
-- Bir vardiyanın iade edilmemiş tek kaydı olur
create unique index shift_closings_one on public.shift_closings (duty_date, shift) where status <> 'iade';
create index on public.shift_closings (duty_date desc, shift);

alter table public.shift_closings enable row level security;
revoke all on public.shift_closings from anon, authenticated;
grant select on public.shift_closings to authenticated;       -- yazma yalnızca fonksiyonlarla
grant all on public.shift_closings to service_role;
create policy shift_closings_read on public.shift_closings for select to authenticated
  using (has_perm('devir_takip','view') or has_perm('vardiya_kapat','view'));
alter publication supabase_realtime add table public.shift_closings;

-- Vardiyanın güncel durumu (resepsiyon): checklist, devredilecek görevler, açık notlar. Yalnızca diğer fonksiyonlar çağırır
create function public.devir_durum(p_date date, p_shift text) returns jsonb
language sql stable security definer set search_path = public as $$
  with son as (  -- vardiyanın bitiş anı
    select (case p_shift when 'A' then p_date + time '16:00' when 'B' then (p_date + 1) + time '00:00' else (p_date + 1) + time '08:00' end)
           at time zone 'Europe/Nicosia' as at
  ), t as (
    select t.*, coalesce(k.name, '') as cat, p.full_name as who
    from tasks t
    left join categories k on k.id = t.category_id
    left join profiles p on p.id = t.assignee
    where t.kind <> 'cash_handover' and not coalesce(k.mgr_only, false)
      and (t.audience is null or 'resepsiyon' = any(t.audience))
      and (t.audience is not null or p.id is null or p.user_group not in ('rezidans','bellboy','bellcaptain','buggy'))
  )
  select jsonb_build_object(
    'checklist', coalesce((select jsonb_agg(jsonb_build_object(
        'id', t.id, 'title', t.title, 'status', t.status, 'who', t.who,
        'done_by', (select full_name from profiles where id = t.completed_by), 'done_at', t.completed_at,
        'cancel_reason', t.cancel_reason,
        'items', coalesce((select jsonb_agg(jsonb_build_object('label', i.label, 'done', i.done) order by i.sort) from task_items i where i.task_id = t.id), '[]'::jsonb)
      ) order by t.title) from t where t.cat = 'Checklist' and t.due_date = p_date and t.shift = p_shift), '[]'::jsonb),
    'tasks', coalesce((select jsonb_agg(jsonb_build_object(
        'id', t.id, 'title', t.title, 'shift', t.shift, 'due_date', t.due_date, 'due_at', t.due_at, 'who', t.who, 'category', t.cat
      ) order by t.due_at nulls last, t.title) from t, son
      where t.cat <> 'Checklist' and t.status = 'open' and ((t.due_date = p_date and t.shift = p_shift) or t.due_date < p_date or t.due_at <= son.at)), '[]'::jsonb),
    'notes', coalesce((select jsonb_agg(jsonb_build_object(
        'id', n.id, 'body', n.body, 'from_shift', n.from_shift, 'author', (select full_name from profiles where id = n.created_by), 'created_at', n.created_at
      ) order by n.created_at) from handover_notes n where n.department = 'resepsiyon' and n.closed_at is null), '[]'::jsonb)
  )
$$;
revoke execute on function public.devir_durum(date, text) from public, anon, authenticated;

create function public.devir_onizleme(p_date date, p_shift text) returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  if not has_perm('vardiya_kapat','view') then raise exception 'Vardiya kapatma yetkiniz yok.'; end if;
  return devir_durum(p_date, p_shift);
end $$;
revoke execute on function public.devir_onizleme(date, text) from public, anon;
grant execute on function public.devir_onizleme(date, text) to authenticated;

-- İmza fonksiyonları yalnızca sunucudan (service_role) çağrılır: sunucu önce imzalayanın PIN'ini doğrular.
-- p_user o oturumun kullanıcısı gibi ayarlanır; has_perm, tetikleyiciler ve denetim kaydı onu görür.
create function public.devir_kimlik(p_user uuid) returns void
language plpgsql security definer set search_path = public as $$
begin
  perform set_config('request.jwt.claim.sub', p_user::text, true);
  perform set_config('request.jwt.claims', json_build_object('sub', p_user, 'role', 'authenticated')::text, true);
  if not has_perm('vardiya_kapat','view') then raise exception 'Vardiya kapatma / devralma yetkiniz yok.'; end if;
end $$;
revoke execute on function public.devir_kimlik(uuid) from public, anon, authenticated;

create function public.devir_acik_checklist(d jsonb) returns int language sql immutable as $$
  select count(*)::int from jsonb_array_elements(d -> 'checklist') x where x ->> 'status' = 'open' $$;
revoke execute on function public.devir_acik_checklist(jsonb) from public, anon, authenticated;

-- Devreden imzası
create function public.devir_ver(p_user uuid, p_date date, p_shift text, p_cash text, p_reasons jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare d jsonb; v_tasks jsonb; v_id uuid; v_now timestamp := now() at time zone 'Europe/Nicosia';
begin
  perform devir_kimlik(p_user);
  perform pg_advisory_xact_lock(hashtext('shift_closings'));
  if p_shift not in ('A','B','C') then raise exception 'Vardiya geçersiz.'; end if;
  if v_now < p_date + (case p_shift when 'A' then interval '8 hours' when 'B' then interval '16 hours' else interval '24 hours' end) then
    raise exception 'Bu vardiya henüz başlamadı.'; end if;
  if p_date < v_now::date - 3 then raise exception 'Üç günden eski vardiya kapatılamaz.'; end if;
  if exists (select 1 from shift_closings where duty_date = p_date and shift = p_shift and status <> 'iade') then
    raise exception 'Bu vardiya için devir zaten yapılmış.'; end if;

  d := devir_durum(p_date, p_shift);
  if devir_acik_checklist(d) > 0 then raise exception 'Açık checklist maddesi var: % görev tamamlanmadan vardiya kapatılamaz.', devir_acik_checklist(d); end if;
  if p_cash is null or p_cash not like 'devir/%'
     or not exists (select 1 from storage.objects where bucket_id = 'kasa-raporlari' and name = p_cash) then
    raise exception 'Kasa formu fotoğrafı yüklenmeden devredilemez.'; end if;
  if exists (select 1 from jsonb_array_elements(d -> 'tasks') x where length(trim(coalesce(p_reasons ->> (x ->> 'id'), ''))) < 3) then
    raise exception 'Devredilen her görev için sebep yazın (en az 3 harf).'; end if;

  select coalesce(jsonb_agg(x || jsonb_build_object('reason', trim(p_reasons ->> (x ->> 'id'))) order by n), '[]'::jsonb)
    into v_tasks from jsonb_array_elements(d -> 'tasks') with ordinality as e(x, n);
  insert into shift_closings (duty_date, shift, giver, cash_path, snapshot)
    values (p_date, p_shift, p_user, p_cash, jsonb_set(d, '{tasks}', v_tasks)) returning id into v_id;
  return v_id;
end $$;
revoke execute on function public.devir_ver(uuid, date, text, text, jsonb) from public, anon, authenticated;
grant execute on function public.devir_ver(uuid, date, text, text, jsonb) to service_role;

-- Devralan imzası: vardiya kapanır, vardiyanın açık "Kasa devri" görevleri de tamamlanır
create function public.devir_al(p_user uuid, p_id uuid) returns void
language plpgsql security definer set search_path = public as $$
declare r shift_closings%rowtype; v_task uuid;
begin
  perform devir_kimlik(p_user);
  select * into r from shift_closings where id = p_id for update;
  if not found or r.status <> 'bekliyor' then raise exception 'Bekleyen devir bulunamadı.'; end if;
  if r.giver = p_user then raise exception 'Devreden ve devralan aynı kişi olamaz.'; end if;
  if devir_acik_checklist(devir_durum(r.duty_date, r.shift)) > 0 then
    raise exception 'Devirden sonra açık checklist maddesi oluştu; tamamlanmadan vardiya kapatılamaz.'; end if;

  update shift_closings set status = 'kapali', receiver = p_user, receiver_at = now() where id = p_id;
  for v_task in select id from tasks where kind = 'cash_handover' and status = 'open' and due_date = r.duty_date and shift = r.shift loop
    insert into cash_handovers (task_id, giver, receiver, report_path, created_by) values (v_task, r.giver, p_user, r.cash_path, p_user)
      on conflict (task_id) do update set giver = excluded.giver, receiver = excluded.receiver, report_path = excluded.report_path;
    update tasks set status = 'done' where id = v_task;
  end loop;
end $$;
revoke execute on function public.devir_al(uuid, uuid) from public, anon, authenticated;
grant execute on function public.devir_al(uuid, uuid) to service_role;

-- İade: kasa tutmuyorsa vb. Kayıt saklanır, devreden yeniden devreder
create function public.devir_iade(p_user uuid, p_id uuid, p_reason text) returns void
language plpgsql security definer set search_path = public as $$
begin
  perform devir_kimlik(p_user);
  if length(trim(coalesce(p_reason, ''))) < 3 then raise exception 'İade sebebini yazın.'; end if;
  update shift_closings set status = 'iade', rejected_by = p_user, rejected_at = now(), reject_reason = trim(p_reason)
    where id = p_id and status = 'bekliyor';
  if not found then raise exception 'Bekleyen devir bulunamadı.'; end if;
end $$;
revoke execute on function public.devir_iade(uuid, uuid, text) from public, anon, authenticated;
grant execute on function public.devir_iade(uuid, uuid, text) to service_role;

-- 4) Shift Leader da iletişim sorumlusu olabilir (v53'teki fonksiyonlar, gruba eklenerek)
create or replace function public.duty_pool(p_date date) returns table (uid uuid, shift text)
language sql stable security definer set search_path = public as $$
  select distinct on (iv.staff_id) iv.uid, w.code
  from (
    select s.id as staff_id, s.profile_id as uid,
           (p_date + a.start_offset) + a.start_time as s_at,
           (p_date + b.end_offset) + b.end_time as e_at
    from staff_plan sp
    join staff s on s.id = sp.staff_id and s.active
    join profiles pr on pr.id = s.profile_id and pr.active and pr.user_group in ('receptionist','santralist','supervisor','shift_leader')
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

create or replace function public.claim_channel(p_channel uuid, p_date date, p_shift text) returns void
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
    raise exception 'Yalnızca bu vardiyada planlı resepsiyonist, santralist ve süpervizörler kanal alabilir.'; end if;

  select user_id into v_old from duty_assignments where duty_date = p_date and shift = p_shift and channel_id = p_channel;
  insert into duty_assignments (duty_date, shift, channel_id, user_id, source)
    values (p_date, p_shift, p_channel, auth.uid(), 'self')
    on conflict (duty_date, shift, channel_id) do update set user_id = excluded.user_id, source = 'self', assigned_at = now();
  if v_old is distinct from auth.uid() then
    insert into duty_log (duty_date, shift, channel_id, from_user, to_user, source)
      values (p_date, p_shift, p_channel, v_old, auth.uid(), 'self');
  end if;
end $$;

-- ===== v56: İletişim kategorisi vardiya devrine girmez =====
create or replace function public.devir_durum(p_date date, p_shift text) returns jsonb
language sql stable security definer set search_path = public as $$
  with son as (  -- vardiyanın bitiş anı
    select (case p_shift when 'A' then p_date + time '16:00' when 'B' then (p_date + 1) + time '00:00' else (p_date + 1) + time '08:00' end)
           at time zone 'Europe/Nicosia' as at
  ), t as (
    select t.*, coalesce(k.name, '') as cat, p.full_name as who
    from tasks t
    left join categories k on k.id = t.category_id
    left join profiles p on p.id = t.assignee
    where t.kind <> 'cash_handover' and not coalesce(k.mgr_only, false)
      and coalesce(k.name, '') !~ '^\s*[iİ][lL][eE][tT][iİ][sşSŞ][iİ][mM]'   -- İletişim kategorisi devre girmez
      and (t.audience is null or 'resepsiyon' = any(t.audience))
      and (t.audience is not null or p.id is null or p.user_group not in ('rezidans','bellboy','bellcaptain','buggy'))
  )
  select jsonb_build_object(
    'checklist', coalesce((select jsonb_agg(jsonb_build_object(
        'id', t.id, 'title', t.title, 'status', t.status, 'who', t.who,
        'done_by', (select full_name from profiles where id = t.completed_by), 'done_at', t.completed_at,
        'cancel_reason', t.cancel_reason,
        'items', coalesce((select jsonb_agg(jsonb_build_object('label', i.label, 'done', i.done) order by i.sort) from task_items i where i.task_id = t.id), '[]'::jsonb)
      ) order by t.title) from t where t.cat = 'Checklist' and t.due_date = p_date and t.shift = p_shift), '[]'::jsonb),
    'tasks', coalesce((select jsonb_agg(jsonb_build_object(
        'id', t.id, 'title', t.title, 'shift', t.shift, 'due_date', t.due_date, 'due_at', t.due_at, 'who', t.who, 'category', t.cat
      ) order by t.due_at nulls last, t.title) from t, son
      where t.cat <> 'Checklist' and t.status = 'open' and ((t.due_date = p_date and t.shift = p_shift) or t.due_date < p_date or t.due_at <= son.at)), '[]'::jsonb),
    'notes', coalesce((select jsonb_agg(jsonb_build_object(
        'id', n.id, 'body', n.body, 'from_shift', n.from_shift, 'author', (select full_name from profiles where id = n.created_by), 'created_at', n.created_at
      ) order by n.created_at) from handover_notes n where n.department = 'resepsiyon' and n.closed_at is null), '[]'::jsonb)
  )
$$;


-- ===== sonradan eklenen bölümler: v29–v32, v57, v58, v59, v60, vardiya üretici, personel kartı (ilgili migration dosyalarıyla aynı) =====

-- ===== v29 + v30 + v31 + v32: Weekly Setup (rezervasyon listesi, nöbetçi müdür, etkinlik, VIP kuralları) =====

create table public.hotel_imports (
  week_start date primary key check (extract(isodow from week_start) = 1),
  file_name text not null,
  row_count int not null,
  imported_by uuid references public.profiles(id) on delete set null,
  imported_at timestamptz not null default now()
);

create table public.hotel_reservations (
  id bigint generated always as identity primary key,
  week_start date not null references public.hotel_imports(week_start) on delete cascade,
  room_no text, agency text, voucher text, guests text, vip text,
  rooms int not null default 0,
  arrival date not null, departure date not null,
  adults int not null default 0, children int not null default 0,
  rate_type text, market text, special text, rez_id text
);
create index on public.hotel_reservations (week_start);

create table public.duty_managers (
  duty_date date primary key,
  full_name text not null,
  title text, phone text
);

create table public.hotel_events (
  id uuid primary key default gen_random_uuid(),
  event_date date not null,
  venue text not null check (venue in ('Fogo','Boulvard','Skyline')),
  kind text not null default 'Konser' check (kind in ('Konser','Party','Diğer')),
  start_time time,
  title text not null check (length(trim(title)) > 0),
  created_by uuid default auth.uid() references public.profiles(id) on delete set null,
  created_at timestamptz not null default now()
);
create index on public.hotel_events (event_date);

-- Okuma: aktif personel. Yazma: yalnızca Admin ve Manager (ikisinin de role değeri 'admin').
do $$
declare t text;
begin
  foreach t in array array['hotel_imports','hotel_reservations','duty_managers','hotel_events'] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('create policy %I on public.%I for select to authenticated using (public.my_role() is not null)', t || '_read', t);
    execute format('create policy %I on public.%I for all to authenticated using (public.my_role() = ''admin'') with check (public.my_role() = ''admin'')', t || '_write', t);
  end loop;
end $$;

-- Haftanın listesi tek işlemde değiştirilir
create function public.import_reservations(p jsonb) returns int
language plpgsql security invoker set search_path = public as $$
declare ws date := (p->>'week_start')::date; n int;
begin
  if my_role() is distinct from 'admin' then raise exception 'Yetkisiz.'; end if;
  delete from hotel_imports where week_start = ws;
  insert into hotel_imports (week_start, file_name, row_count, imported_by)
    values (ws, p->>'file_name', jsonb_array_length(p->'rows'), auth.uid());
  insert into hotel_reservations (week_start, room_no, agency, voucher, guests, vip, rooms, arrival, departure, adults, children, rate_type, market, special, rez_id)
    select ws, r.room_no, r.agency, r.voucher, r.guests, r.vip, r.rooms, r.arrival, r.departure, r.adults, r.children, r.rate_type, r.market, r.special, r.rez_id
    from jsonb_to_recordset(p->'rows') as r(room_no text, agency text, voucher text, guests text, vip text, rooms int,
      arrival date, departure date, adults int, children int, rate_type text, market text, special text, rez_id text);
  get diagnostics n = row_count;
  return n;
end $$;
revoke execute on function public.import_reservations(jsonb) from public, anon;
grant execute on function public.import_reservations(jsonb) to authenticated;

alter publication supabase_realtime add table public.hotel_imports, public.duty_managers, public.hotel_events;


-- v30: otel tablolarında tablo yetkileri
grant select, insert, update, delete
  on public.hotel_imports, public.hotel_reservations, public.duty_managers, public.hotel_events
  to authenticated;

-- v31: VIP misafir kuralları
create table if not exists public.hotel_vip_rules (
  field text not null check (field in ('vip', 'special', 'voucher')),
  value text not null check (btrim(value) <> ''),
  primary key (field, value)
);
alter table public.hotel_vip_rules enable row level security;
drop policy if exists hotel_vip_rules_read on public.hotel_vip_rules;
create policy hotel_vip_rules_read on public.hotel_vip_rules for select to authenticated using (public.my_role() is not null);
drop policy if exists hotel_vip_rules_write on public.hotel_vip_rules;
create policy hotel_vip_rules_write on public.hotel_vip_rules for all to authenticated using (public.my_role() = 'admin') with check (public.my_role() = 'admin');
grant select, insert, update, delete on public.hotel_vip_rules to authenticated;

-- mevcut davranış başlangıç kuralı olarak
insert into public.hotel_vip_rules (field, value) values
  ('vip', 'VIP 1'), ('vip', 'VIP 2'), ('vip', 'VIP 3'), ('voucher', 'OGUN OZATA')
on conflict do nothing;

do $$ begin
  alter publication supabase_realtime add table public.hotel_vip_rules;
exception when duplicate_object then null; end $$;

-- v32: voucher kuralları için VIP listesinde görünen kısa etiket
alter table public.hotel_vip_rules
  add column if not exists label text not null default '' check (char_length(label) <= 3);

-- ===== v57: acente bazlı, çoklu PMS kodlu oda tipi eşleştirmesi =====
create table public.checkin_room_map (
  acente text not null default '', voucher_key text not null, label text not null, pms_codes text[] not null,
  primary key (acente, voucher_key));
alter table public.checkin_room_map enable row level security;
create policy crm_read on public.checkin_room_map for select to authenticated using (has_perm('checkin','view'));
create policy crm_write on public.checkin_room_map for all to authenticated using (my_role() in ('admin','supervisor')) with check (my_role() in ('admin','supervisor'));
insert into public.checkin_room_map values ('MTS Tur','SUPERIORROOM','SUPERIOR ROOM','{SFR,SFRS,STW,STRP}');

-- ===== vardiya üretici (migration_shift_generator.sql) =====
create table shift_gen_settings (id int primary key check (id = 1), config jsonb not null);
create table shift_drafts (week_start date primary key, grid jsonb not null);
alter table shift_gen_settings enable row level security;
alter table shift_drafts enable row level security;
grant select, insert, update on shift_gen_settings, shift_drafts to authenticated;
create policy sgs_mgr on shift_gen_settings for all to authenticated
  using (my_role() in ('admin','supervisor')) with check (my_role() in ('admin','supervisor'));
create policy sd_mgr on shift_drafts for all to authenticated
  using (my_role() in ('admin','supervisor')) with check (my_role() in ('admin','supervisor'));

create function publish_shift_draft(ws date) returns void
language plpgsql security definer set search_path = public as $$
declare g jsonb;
begin
  if coalesce(my_role(), '') not in ('admin','supervisor') then raise exception 'Yetkiniz yok'; end if;
  select grid into g from shift_drafts where week_start = ws;
  if g is null then raise exception 'Taslak bulunamadı'; end if;
  delete from staff_plan where plan_date between ws and ws + 6 and staff_id::text in (select jsonb_object_keys(g));
  insert into staff_plan (staff_id, plan_date, start_code, end_code, absence_code, block, uncertain)
  select s.key::uuid, d.key::date,
    case when v ~ '^[A-FM](-[A-FM])?$' then split_part(v, '-', 1) end,
    case when v ~ '^[A-FM](-[A-FM])?$' then coalesce(nullif(split_part(v, '-', 2), ''), v) end,
    case when v !~ '^[A-FM](-[A-FM])?$' then v end,
    nullif(d.value->>'block', ''), false
  from jsonb_each(g) s, jsonb_each(s.value) d, lateral (select d.value->>'v' as v) x
  where coalesce(v, '') <> '' and d.key::date between ws and ws + 6;
  perform apply_plan_assignments(ws, ws + 6);
end $$;
revoke all on function publish_shift_draft(date) from public, anon;
grant execute on function publish_shift_draft(date) to authenticated;

-- ===== personel kartı (migration_staff_card.sql; kişisel veriler yalnızca admin rolüne açık) =====
create table staff_private (
  staff_id uuid primary key references staff(id) on delete cascade,
  phone text, email text, housing text, birth_date date, notes text,
  updated_by uuid, updated_at timestamptz not null default now()
);
alter table staff_private enable row level security;
grant select, insert, update, delete on staff_private to authenticated;
create policy staff_private_admin on staff_private for all to authenticated
  using (my_role() = 'admin') with check (my_role() = 'admin');

create function staff_private_touch() returns trigger language plpgsql as $$
begin new.updated_at := now(); new.updated_by := auth.uid(); return new; end $$;
create trigger staff_private_touch before insert or update on staff_private
  for each row execute function staff_private_touch();

-- ===== personel işe başlama tarihi (migration_staff_hired_on.sql) =====
alter table staff add column if not exists hired_on date;

-- ===== v58: izin kayıtları personele bağlı, elle izin girişi, çalışan talebinde R.I yok =====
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


-- ===== v59: izin kayıtlarını salt okunur görme (supervisor, shift leader hariç: tüm ekipler; bellcaptain: bell & buggy) =====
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


-- ===== v60: görev derecesi / rol gücü yerine görev başına izin verilen kullanıcı grupları =====
alter table tasks add column allowed_groups text[]
  check (allowed_groups is null or (cardinality(allowed_groups) > 0 and allowed_groups <@ array['receptionist','santralist','rezidans','bellboy','bellcaptain','buggy','trainee','gr']));
alter table templates add column allowed_groups text[]
  check (allowed_groups is null or (cardinality(allowed_groups) > 0 and allowed_groups <@ array['receptionist','santralist','rezidans','bellboy','bellcaptain','buggy','trainee','gr']));
alter table task_presets add column allowed_groups text[]
  check (allowed_groups is null or (cardinality(allowed_groups) > 0 and allowed_groups <@ array['receptionist','santralist','rezidans','bellboy','bellcaptain','buggy','trainee','gr']));

-- Bir grup, görevin izin verilen gruplarında mı? Boş liste = herkes; admin ve supervisor rolleri (Manager, Shift Leader dahil) hep uygun.
create function group_ok(p_group text, p_role text, p_groups text[]) returns boolean language sql immutable as $$
  select coalesce(cardinality(p_groups), 0) = 0 or p_role in ('admin', 'supervisor') or p_group = any (p_groups) $$;
revoke execute on function group_ok(text, text, text[]) from public, anon, authenticated;

create function can_do(uid uuid, p_groups text[]) returns boolean language sql stable security definer set search_path = public as $$
  select coalesce((select group_ok(user_group, role, p_groups) from profiles where id = uid), false) $$;
revoke execute on function can_do(uuid, text[]) from public, anon, authenticated;

-- Atama kontrolü. Sistem (auth.uid() boş, ör. cron) uygun olmayan atamayı hata yerine atamasız bırakır.
create or replace function check_task_assignee() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if new.assignee is not null and (tg_op = 'INSERT' or new.assignee is distinct from old.assignee or new.allowed_groups is distinct from old.allowed_groups)
     and not can_do(new.assignee, new.allowed_groups) then
    if auth.uid() is null then new.assignee := null;
    else raise exception 'Bu görevi seçilen kullanıcının grubu yapamaz; ona atanamaz.';
    end if;
  end if;
  return new;
end $$;
drop trigger tasks_check_assignee on tasks;
create trigger tasks_check_assignee before insert or update of assignee, allowed_groups on tasks for each row execute function check_task_assignee();

create or replace function check_item_assignee() returns trigger language plpgsql security definer set search_path = public as $$
declare grp text[];
begin
  if new.assignee is not null and (tg_op = 'INSERT' or new.assignee is distinct from old.assignee) then
    select allowed_groups into grp from tasks where id = new.task_id;
    if not can_do(new.assignee, grp) then
      if auth.uid() is null then new.assignee := null;
      else raise exception 'Bu görevi seçilen kullanıcının grubu yapamaz; maddeye atanamaz.';
      end if;
    end if;
  end if;
  return new;
end $$;

create or replace function check_template_assignee() returns trigger language plpgsql security definer set search_path = public as $$
declare grp text[];
begin
  if new.assignee is null then return new; end if;
  if tg_table_name = 'template_items' then
    if tg_op = 'UPDATE' and new.assignee is not distinct from old.assignee then return new; end if;
    select allowed_groups into grp from templates where id = new.template_id;
  else
    if tg_op = 'UPDATE' and new.assignee is not distinct from old.assignee and new.allowed_groups is not distinct from old.allowed_groups then return new; end if;
    grp := new.allowed_groups;
  end if;
  if not can_do(new.assignee, grp) then
    raise exception 'Bu görevi seçilen kullanıcının grubu yapamaz; ona atanamaz.';
  end if;
  return new;
end $$;
drop trigger templates_check_assignee on templates;
create trigger templates_check_assignee before insert or update of assignee, allowed_groups on templates for each row execute function check_template_assignee();
drop trigger presets_check_assignee on task_presets;
create trigger presets_check_assignee before insert or update of assignee, allowed_groups on task_presets for each row execute function check_template_assignee();

create or replace function copy_template_items() returns trigger language plpgsql security definer set search_path = public as $$
begin
  insert into task_items(task_id, label, assignee, sort)
    select new.id, label, case when assignee is not null and can_do(assignee, new.allowed_groups) then assignee end, sort
    from template_items where template_id = new.template_id;
  return new;
end $$;

-- Tamamlama korumaları: grup kontrolü (derece kontrolü kalktı)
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
       or new.rule_id is distinct from old.rule_id or new.allowed_groups is distinct from old.allowed_groups then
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

create or replace function guard_item_update() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if my_role() = 'receptionist' and (new.task_id is distinct from old.task_id or new.label is distinct from old.label
     or new.assignee is distinct from old.assignee or new.sort is distinct from old.sort) then
    raise exception 'Resepsiyonistler alt madde bilgilerini değiştiremez.';
  end if;
  if new.done is distinct from old.done and auth.uid() is not null
     and not can_do(auth.uid(), (select allowed_groups from tasks where id = new.task_id)) then
    raise exception 'Bu görevi grubunuz yapamaz; maddeyi işaretleyemezsiniz.';
  end if;
  return new;
end $$;

-- Otomatik atama: derece / rol gücü yerine izin verilen gruplar
-- Vardiya planına göre otomatik atama.
--  * Kimler: staff.active, uygulama hesabı (profile_id) bağlı ve aktif, bölümü ayarlardaki listede, o gün izinli değil.
--  * Vardiya eşlemesi: kişinin plan saatleri (ör. D 12-20, E 09-18, M 18-02) A / B / C pencereleriyle kesiştirilir;
--    en çok örtüşen vardiya seçilir, eşitlikte erken vardiya. Kişi günde tek vardiyaya sayılır.
--  * Ne: şablondan üretilmiş (template_id dolu, grup değil), açık görevler ve açık görevlerin tamamlanmamış alt maddeleri.
--    Yalnızca atanmamış olanlar ya da sistemin kendi atadıkları (auto_assigned) işlenir. Elle atanana dokunulmaz.
--  * Seçim: o günkü yükü (görev + alt madde) en az olan; kişinin grubu görevin izin verilen gruplarında (boşsa herkes; yönetici / süpervizör hep uygun); yönetime özel kategori resepsiyoniste verilmez.
--    Eşitlikte personel sırası.
--  * Kararlılık: sistemin önceki ataması geçerliyse (kişi hâlâ o vardiyada ve yetkili) yerinde kalır; yeniden dağıtılmaz.
--  * Bitmiş vardiyaların görevlerine dokunulmaz.
-- p_from / p_to boşsa: şu anki operasyon günü (08:00'e kadar dünün C vardiyası sürer) .. bugün. En çok 15 gün.
-- Çağıranlar: admin / süpervizör (arayüz) ve service_role (cron).
create or replace function apply_plan_assignments(p_from date default null, p_to date default null) returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  cfg assign_settings%rowtype;
  v_now timestamp := now() at time zone 'Europe/Nicosia';
  v_day date; pool jsonb; work jsonb; loads jsonb; tgt jsonb;
  r record; v_pick uuid; v_new uuid; v_key text; v_uid text;
  n_days int := 0; n_tasks int := 0; n_items int := 0; n_kept int := 0; n_cleared int := 0; n_none int := 0;
begin
  if auth.uid() is not null and coalesce(my_role(), '') not in ('admin', 'supervisor') then
    raise exception 'Bu işlem için yetkiniz yok.';
  end if;
  select * into cfg from assign_settings where id = 1;
  if not found or not cfg.enabled then return jsonb_build_object('enabled', false); end if;

  p_from := coalesce(p_from, ((v_now - interval '8 hours'))::date);
  p_to := coalesce(p_to, v_now::date);
  if p_to < p_from or p_to - p_from > 14 then raise exception 'Tarih aralığı geçersiz.'; end if;

  perform pg_advisory_xact_lock(hashtext('apply_plan_assignments'));
  perform set_config('app.auto_assign', '1', true);

  for v_day in select g::date from generate_series(p_from::timestamp, p_to::timestamp, interval '1 day') g loop
    n_days := n_days + 1;

    -- 1) O gün çalışan kişiler ve en çok örtüştükleri vardiya
    select coalesce(jsonb_agg(jsonb_build_object('uid', pk.uid, 'shift', pk.shift, 'grp', pk.grp, 'role', pk.role, 'ord', pk.sort_order)), '[]'::jsonb)
      into pool
    from (
      select distinct on (ov.staff_id) ov.staff_id, ov.uid, ov.sort_order, ov.role, ov.grp, ov.shift
      from (
        select iv.staff_id, iv.uid, iv.sort_order, iv.role, iv.grp, w.code as shift,
               extract(epoch from least(iv.e_at, (v_day + w.end_offset) + w.end_time)
                                - greatest(iv.s_at, (v_day + w.start_offset) + w.start_time)) as secs
        from (
          select s.id as staff_id, s.profile_id as uid, s.sort_order, pr.role,
                 pr.user_group as grp,
                 (v_day + a.start_offset) + a.start_time as s_at,
                 (v_day + b.end_offset) + b.end_time as e_at
          from staff_plan sp
          join staff s on s.id = sp.staff_id and s.active and s.profile_id is not null and s.department = any (cfg.departments)
          join profiles pr on pr.id = s.profile_id and pr.active
          join shift_types a on a.code = sp.start_code
          join shift_types b on b.code = sp.end_code
          where sp.plan_date = v_day and sp.absence_code is null
        ) iv
        cross join shift_types w
        where w.code in ('A', 'B', 'C')
      ) ov
      where ov.secs > 0
      order by ov.staff_id, ov.secs desc, ov.shift
    ) pk;

    -- 2) İşlenecek görevler ve maddeler (zor olandan kolaya, süreye göre sıralı)
    select coalesce(jsonb_agg(to_jsonb(z) order by z.ord), '[]'::jsonb)
      into work
    from (
      select w.*, (row_number() over (order by coalesce(cardinality(w.grps), 99), w.due_at nulls last, w.title, w.kind, w.sort, w.id))::int as ord
      from (
        select 't' as kind, x.id, x.shift, x.allowed_groups as grps, coalesce(k.mgr_only, false) as mgr_only,
               x.assignee, x.auto_assigned as auto, x.due_at, x.title, 0 as sort
        from tasks x
        join shift_types sh on sh.code = x.shift
        left join categories k on k.id = x.category_id
        where x.due_date = v_day and x.status = 'open' and x.template_id is not null and x.group_id is null
          and (v_day + sh.end_offset) + sh.end_time > v_now
        union all
        select 'i', i.id, x.shift, x.allowed_groups, coalesce(k.mgr_only, false), i.assignee, i.auto_assigned, x.due_at, x.title, i.sort
        from task_items i
        join tasks x on x.id = i.task_id
        join shift_types sh on sh.code = x.shift
        left join categories k on k.id = x.category_id
        where x.due_date = v_day and x.status = 'open' and x.template_id is not null and x.group_id is null
          and not i.done and (v_day + sh.end_offset) + sh.end_time > v_now
      ) w
    ) z;

    -- 3) O günkü mevcut yük: iptal edilmemiş tüm atanmış görevler ve maddeler (elle atananlar ve tamamlananlar dahil)
    select coalesce(jsonb_object_agg(l.uid::text, l.n), '{}'::jsonb)
      into loads
    from (
      select u.uid, count(*) as n
      from (
        select x.assignee as uid from tasks x
        where x.due_date = v_day and x.status <> 'cancelled' and x.assignee is not null
        union all
        select i.assignee from task_items i join tasks x on x.id = i.task_id
        where x.due_date = v_day and x.status <> 'cancelled' and i.assignee is not null
      ) u
      group by u.uid
    ) l;

    tgt := '{}'::jsonb;

    -- 4) Sistemin önceki ataması hâlâ geçerliyse kalır; geçersizse yük düşer ve yeniden seçilecek
    for r in select q.kind, q.id, q.shift, q.grps, q.mgr_only, q.assignee
             from jsonb_to_recordset(work) as q(kind text, id uuid, shift text, grps text[], mgr_only boolean, assignee uuid, auto boolean)
             where q.auto and q.assignee is not null loop
      if exists (select 1 from jsonb_to_recordset(pool) as c(uid uuid, shift text, grp text, role text, ord int)
                 where c.uid = r.assignee and c.shift = r.shift and group_ok(c.grp, c.role, r.grps) and not (r.mgr_only and c.role = 'receptionist')) then
        tgt := tgt || jsonb_build_object(r.kind || ':' || r.id::text, r.assignee);
      else
        v_uid := r.assignee::text;
        loads := jsonb_set(loads, array[v_uid], to_jsonb(greatest(coalesce((loads ->> v_uid)::int, 0) - 1, 0)), true);
      end if;
    end loop;

    -- 5) Atanmamış (ya da yeniden seçilecek) her satır için en az yüklü uygun kişi
    for r in select q.kind, q.id, q.shift, q.grps, q.mgr_only
             from jsonb_to_recordset(work) as q(kind text, id uuid, shift text, grps text[], mgr_only boolean, assignee uuid, auto boolean, ord int)
             where (q.assignee is null or q.auto)
             order by q.ord loop
      v_key := r.kind || ':' || r.id::text;
      if tgt ? v_key then continue; end if;
      v_pick := null;
      select c.uid into v_pick
      from jsonb_to_recordset(pool) as c(uid uuid, shift text, grp text, role text, ord int)
      where c.shift = r.shift and group_ok(c.grp, c.role, r.grps) and not (r.mgr_only and c.role = 'receptionist')
      order by coalesce((loads ->> c.uid::text)::int, 0), c.ord, c.uid
      limit 1;
      tgt := tgt || jsonb_build_object(v_key, v_pick);
      if v_pick is not null then
        v_uid := v_pick::text;
        loads := jsonb_set(loads, array[v_uid], to_jsonb(coalesce((loads ->> v_uid)::int, 0) + 1), true);
      end if;
    end loop;

    -- 6) Yalnızca değişenler yazılır
    for r in select q.kind, q.id, q.assignee, q.auto
             from jsonb_to_recordset(work) as q(kind text, id uuid, assignee uuid, auto boolean)
             where tgt ? (q.kind || ':' || q.id::text) loop
      v_new := (tgt ->> (r.kind || ':' || r.id::text))::uuid;
      if v_new is null then
        if r.auto then
          if r.kind = 't' then update tasks set assignee = null, auto_assigned = false where id = r.id;
          else update task_items set assignee = null, auto_assigned = false where id = r.id; end if;
          n_cleared := n_cleared + 1;
        else
          n_none := n_none + 1;
        end if;
      elsif r.auto and r.assignee = v_new then
        n_kept := n_kept + 1;
      else
        if r.kind = 't' then
          update tasks set assignee = v_new, auto_assigned = true where id = r.id;
          n_tasks := n_tasks + 1;
        else
          update task_items set assignee = v_new, auto_assigned = true where id = r.id;
          n_items := n_items + 1;
        end if;
      end if;
    end loop;
  end loop;

  perform set_config('app.auto_assign', '', true);
  return jsonb_build_object('enabled', true, 'days', n_days, 'tasks', n_tasks, 'items', n_items,
                            'kept', n_kept, 'cleared', n_cleared, 'unassigned', n_none);
end $$;


-- ===== v61: İletişim kategorisi yalnızca Yönetici/Manager =====

alter table public.categories add column if not exists admin_only boolean not null default false;

create or replace function public.cat_visible(cat int) returns boolean
language sql stable security definer set search_path = public as $$
  select my_role() is not null and (
    my_role() = 'admin'
    or cat is null
    or not exists (select 1 from categories c where c.id = cat
                   and (c.admin_only or (c.mgr_only and my_role() <> 'supervisor')))) $$;


-- ===== v62: Kort kullanıcı grubu (court_can() güncellemesi migration_v62.sql'de) =====

alter table public.profiles drop constraint profiles_user_group_check;
alter table public.profiles add constraint profiles_user_group_check
  check (user_group in ('admin','manager','supervisor','shift_leader','receptionist','santralist','rezidans','bellboy','bellcaptain','buggy','trainee','gr','kort'));
alter table public.role_permissions drop constraint role_permissions_user_group_check;
alter table public.role_permissions add constraint role_permissions_user_group_check
  check (user_group in ('supervisor','shift_leader','receptionist','santralist','rezidans','bellboy','bellcaptain','buggy','trainee','gr','kort'));

-- Yalnızca Kort Rezervasyon (görüntüleme) açık; diğer her şey kapalı
insert into public.role_permissions (user_group, module, can_view, can_add, can_edit, can_delete)
select 'kort', m, m = 'kort', false, false, false
from unnest(array['vardiya','vardiya_plani','bilgilendirmeler','gruplar','checkin','devir','operasyon','kort','vardiya_kapat','devir_takip']) m
on conflict (user_group, module) do update set can_view = (excluded.module = 'kort');


-- ===== v63: Kort grubu görev yapamaz =====
create or replace function group_ok(p_group text, p_role text, p_groups text[]) returns boolean language sql immutable as $$
  select p_group is distinct from 'kort'
     and (coalesce(cardinality(p_groups), 0) = 0 or p_role in ('admin', 'supervisor') or p_group = any (p_groups)) $$;

-- ===== v64: görev yapabilecek gruplar =====
-- 1) Kural: liste boşsa trainee/gr/kort dışındaki herkes; doluysa yalnızca listedeki gruplar (yönetim rolleri için istisna yok)
create or replace function group_ok(p_group text, p_role text, p_groups text[]) returns boolean language sql immutable as $$
  select p_group not in ('trainee','gr','kort')
     and (coalesce(cardinality(p_groups), 0) = 0 or p_group = any (p_groups)) $$;

-- 2) Trainee, GR ve Kort kullanıcılarına atanmış açık görev ve şablon atamaları kalkar
update public.tasks set assignee = null where status = 'open' and assignee in (select id from public.profiles where user_group in ('trainee','gr','kort'));
update public.task_items set assignee = null where not done and assignee in (select id from public.profiles where user_group in ('trainee','gr','kort'));
update public.templates set assignee = null where assignee in (select id from public.profiles where user_group in ('trainee','gr','kort'));
update public.template_items set assignee = null where assignee in (select id from public.profiles where user_group in ('trainee','gr','kort'));
update public.task_presets set assignee = null where assignee in (select id from public.profiles where user_group in ('trainee','gr','kort'));

-- 3) Listelere yönetim rolleri de girebilir
do $$ declare r record; begin
  for r in select conrelid::regclass as t, conname from pg_constraint
           where contype = 'c' and conrelid in ('public.tasks'::regclass, 'public.templates'::regclass, 'public.task_presets'::regclass)
             and pg_get_constraintdef(oid) like '%allowed_groups%' loop
    execute format('alter table %s drop constraint %I', r.t, r.conname);
  end loop;
end $$;
alter table public.tasks add constraint tasks_allowed_groups_check
  check (allowed_groups is null or (cardinality(allowed_groups) > 0 and allowed_groups <@ array['admin','manager','supervisor','shift_leader','receptionist','santralist','rezidans','bellboy','bellcaptain','buggy','trainee','gr']));
alter table public.templates add constraint templates_allowed_groups_check
  check (allowed_groups is null or (cardinality(allowed_groups) > 0 and allowed_groups <@ array['admin','manager','supervisor','shift_leader','receptionist','santralist','rezidans','bellboy','bellcaptain','buggy','trainee','gr']));
alter table public.task_presets add constraint task_presets_allowed_groups_check
  check (allowed_groups is null or (cardinality(allowed_groups) > 0 and allowed_groups <@ array['admin','manager','supervisor','shift_leader','receptionist','santralist','rezidans','bellboy','bellcaptain','buggy','trainee','gr']));

-- 4) Mevcut listelerde bugüne kadar "her zaman yapabilen" yönetim rolleri açıkça eklenir (davranış değişmesin)
update public.tasks set allowed_groups = (select array_agg(distinct x) from unnest(allowed_groups || array['admin','manager','supervisor','shift_leader']) x)
  where allowed_groups is not null and status = 'open';
update public.templates set allowed_groups = (select array_agg(distinct x) from unnest(allowed_groups || array['admin','manager','supervisor','shift_leader']) x) where allowed_groups is not null;
update public.task_presets set allowed_groups = (select array_agg(distinct x) from unnest(allowed_groups || array['admin','manager','supervisor','shift_leader']) x) where allowed_groups is not null;

-- 5) Görevler Trainee, GR ve Kort için kapalı: Vardiya Görevleri sayfası kapanır (Rol yetkileri'nden geri açılabilir)
update public.role_permissions set can_view = false, can_add = false, can_edit = false, can_delete = false
  where user_group in ('trainee','gr','kort') and module = 'vardiya';

-- ===== v65: Misafir&Takip kaldırıldı =====
do $$ declare v_old int; v_new int; begin
  select id into v_new from public.categories where name = 'Operasyon';
  if v_new is null then raise exception '"Operasyon" kategorisi bulunamadı; görevler taşınamaz.'; end if;
  select id into v_old from public.categories where name = 'Misafir&Takip';
  if v_old is null then return; end if;
  update public.tasks set category_id = v_new where category_id = v_old;
  update public.templates set category_id = v_new where category_id = v_old;
  update public.task_presets set category_id = v_new where category_id = v_old;
  delete from public.categories where id = v_old;
end $$;

-- v51'in görev okuma kuralından misafir&takip koşulu çıkar
drop policy if exists mod_tasks_read on public.tasks;
create policy mod_tasks_read on public.tasks as restrictive for select to authenticated using (
  (select my_role()) in ('admin','supervisor') or has_perm('vardiya','view') or assignee = auth.uid() or created_by = auth.uid() or task_mine(id)
  or (group_id is not null and has_perm('gruplar','view')));

-- ===== v66: Bilgi Merkezi (wiki) — sayfalar, taslaklar, sürüm geçmişi, bildirimler, fotoğraf deposu =====
-- Blok doğrulaması. Aynı kurallar lib/wiki/blocks.js içinde de var (validateBlocks); ikisi test/fixtures/wiki-blocks.json
-- örnekleriyle birlikte sınanır, birini değiştirirseniz ötekini de değiştirin.
--  * Uzunluk Unicode kod noktasıyla sayılır (char_length = JS'te Array.from(s).length).
--  * Metinler boş olamaz; fazladan anahtarlar yok sayılır.
--  * Video: yalnızca https:// (büyük/küçük harf fark etmez); alan adı yalnızca ASCII harf, rakam, . : _ -;
--    kalan kısım yalnızca yazdırılabilir ASCII (boşluk ve kullanıcı:parola@ yok). `\s` bilerek kullanılmadı: PostgreSQL'de yerel ayara bağlıdır.
--  * Resim yolu: küçük harfli <uuid>.jpg (büyük/küçük harf duyarlı).
create function public.wiki_valid_blocks(b jsonb) returns boolean
language sql immutable set search_path = public as $$
  select case
    when b is null or jsonb_typeof(b) <> 'array' then false
    when jsonb_array_length(b) > 100 then false
    else coalesce((
      select bool_and(coalesce(
        case when jsonb_typeof(e) <> 'object' then false
        else case e ->> 'type'
          when 'text' then jsonb_typeof(e -> 'text') = 'string' and char_length(e ->> 'text') between 1 and 5000
          when 'warning' then jsonb_typeof(e -> 'text') = 'string' and char_length(e ->> 'text') between 1 and 5000
          when 'heading' then jsonb_typeof(e -> 'text') = 'string' and char_length(e ->> 'text') between 1 and 120
          when 'steps' then
            case when jsonb_typeof(e -> 'items') = 'array' and jsonb_array_length(e -> 'items') between 1 and 30
              then coalesce((select bool_and(coalesce(jsonb_typeof(i) = 'string' and char_length(i #>> '{}') between 1 and 500, false))
                             from jsonb_array_elements(e -> 'items') i), false)
              else false end
          when 'image' then
            jsonb_typeof(e -> 'path') = 'string'
            and (e ->> 'path') ~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\.jpg$'
            and (e -> 'caption' is null or (jsonb_typeof(e -> 'caption') = 'string' and char_length(e ->> 'caption') <= 200))
          when 'video' then
            jsonb_typeof(e -> 'url') = 'string'
            and char_length(e ->> 'url') <= 500
            and (e ->> 'url') ~* '^https://[a-z0-9.:_-]+([/?#][!-~]*)?$'
          else false
        end end, false))
      from jsonb_array_elements(b) e
    ), true)
  end $$;
-- CHECK kısıtları çağıranın yetkisiyle çalışır: authenticated çalıştırabilmeli
revoke execute on function public.wiki_valid_blocks(jsonb) from public, anon;
grant execute on function public.wiki_valid_blocks(jsonb) to authenticated, service_role;

-- Yazar: Yönetici ve Manager (ikisi de role = 'admin'). Süpervizör yalnızca okur.
create function public.wiki_is_editor() returns boolean language sql stable security definer set search_path = public as $$
  select coalesce(my_role() = 'admin', false) $$;
revoke execute on function public.wiki_is_editor() from public, anon;
grant execute on function public.wiki_is_editor() to authenticated, service_role;

-- Yayındaki sayfalar. İçerik (kategori, başlık, bloklar) tarayıcıdan yazılamaz: yalnızca wiki_publish değiştirir.
-- Tarayıcıdan yalnızca sort_order ve archived_at (Yönetici / Manager) güncellenir.
create table public.wiki_pages (
  id uuid primary key default gen_random_uuid(),
  category text not null check (category in ('acil','prosedur','nasil','gorev','otel','kalici')),
  title text not null check (char_length(title) between 1 and 120),
  blocks jsonb not null default '[]' check (wiki_valid_blocks(blocks)),
  sort_order int not null default 0,
  published_at timestamptz not null default now(),
  published_by uuid references public.profiles(id),
  updated_at timestamptz not null default now(),
  archived_at timestamptz
);
alter table public.wiki_pages enable row level security;
revoke all on public.wiki_pages from public, anon, authenticated;
grant select on public.wiki_pages to authenticated;
grant update (sort_order, archived_at) on public.wiki_pages to authenticated;
grant all on public.wiki_pages to service_role;
-- Arşivli sayfaları yalnızca Yönetici ve Manager görür
create policy wiki_pages_read on public.wiki_pages for select to authenticated
  using (my_role() is not null and (archived_at is null or wiki_is_editor()));
create policy wiki_pages_upd on public.wiki_pages for update to authenticated
  using (wiki_is_editor()) with check (wiki_is_editor());

-- Taslaklar: yalnızca Yönetici ve Manager. page_id doluysa yayındaki sayfanın düzenlenmekte olan kopyasıdır.
-- source: ileride bir yapay zekâ aracının kaynaklı taslak eklemesi için ayrıldı; tarayıcıdan (insan) yazılamaz.
create table public.wiki_drafts (
  id uuid primary key default gen_random_uuid(),
  page_id uuid unique references public.wiki_pages(id) on delete cascade,
  category text not null check (category in ('acil','prosedur','nasil','gorev','otel','kalici')),
  title text not null default '' check (char_length(title) <= 120),
  blocks jsonb not null default '[]' check (wiki_valid_blocks(blocks)),
  source text not null default '',
  created_by uuid default auth.uid() references public.profiles(id),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default clock_timestamp()
);
-- updated_at her yazışta yeni damga alır (iyimser kilit için); clock_timestamp() işlem içinde de ilerler
create function public.wiki_drafts_stamp() returns trigger language plpgsql security definer set search_path = public as $$
begin
  new.updated_at := clock_timestamp();
  return new;
end $$;
revoke execute on function public.wiki_drafts_stamp() from public, anon, authenticated;
create trigger wiki_drafts_stamp before insert or update on public.wiki_drafts
  for each row execute function public.wiki_drafts_stamp();
alter table public.wiki_drafts enable row level security;
revoke all on public.wiki_drafts from public, anon, authenticated;
grant select, delete on public.wiki_drafts to authenticated;
grant insert (page_id, category, title, blocks) on public.wiki_drafts to authenticated;
grant update (category, title, blocks) on public.wiki_drafts to authenticated;
grant all on public.wiki_drafts to service_role;
create policy wiki_drafts_read on public.wiki_drafts for select to authenticated using (wiki_is_editor());
create policy wiki_drafts_add on public.wiki_drafts for insert to authenticated with check (wiki_is_editor());
create policy wiki_drafts_upd on public.wiki_drafts for update to authenticated using (wiki_is_editor()) with check (wiki_is_editor());
create policy wiki_drafts_del on public.wiki_drafts for delete to authenticated using (wiki_is_editor());

-- Sürüm geçmişi: wiki_publish her yayında değiştirdiği sürümü buraya kopyalar. Yalnızca ekleme; ekranı yok.
-- Yanlış yayın SQL Editor'de buradan geri alınır (PROJECT.md).
create table public.wiki_page_versions (
  id uuid primary key default gen_random_uuid(),
  page_id uuid not null references public.wiki_pages(id) on delete cascade,
  category text not null,
  title text not null,
  blocks jsonb not null,
  published_at timestamptz not null,
  published_by uuid,
  replaced_at timestamptz not null default now(),
  replaced_by uuid default auth.uid()
);
create index wiki_page_versions_page on public.wiki_page_versions (page_id, replaced_at desc);
alter table public.wiki_page_versions enable row level security;
revoke all on public.wiki_page_versions from public, anon, authenticated;
grant select on public.wiki_page_versions to authenticated;
grant all on public.wiki_page_versions to service_role;
create policy wiki_page_versions_read on public.wiki_page_versions for select to authenticated using (wiki_is_editor());

-- Taslağı yayınlar. beklenen damga taslağın updated_at değerinden farklıysa taslak başka biri tarafından değişmiştir: yayınlanmaz.
-- Taslak satırı ve (varsa) sayfa satırı kilitlenir; iki yönetici aynı anda yayınlayamaz.
create function public.wiki_publish(p_draft uuid, p_expected_updated_at timestamptz) returns uuid
language plpgsql security definer set search_path = public as $$
declare d wiki_drafts%rowtype; pg wiki_pages%rowtype; pid uuid; so int; t text;
begin
  if not wiki_is_editor() then
    raise exception 'Bu işlem için yetkiniz yok.' using errcode = '42501';
  end if;
  select * into d from wiki_drafts where id = p_draft for update;
  if not found then
    raise exception 'Taslak bulunamadı.';
  end if;
  if d.updated_at is distinct from p_expected_updated_at then
    raise exception 'Taslak değişmiş; sayfayı yenileyin.';
  end if;
  t := btrim(d.title);
  if char_length(t) = 0 then
    raise exception 'Başlık boş olamaz.';
  end if;
  if jsonb_array_length(d.blocks) = 0 then
    raise exception 'Sayfada en az bir blok olmalı.';
  end if;
  if d.page_id is null then
    select coalesce(max(sort_order), -1) + 1 into so from wiki_pages where category = d.category;
    insert into wiki_pages (category, title, blocks, sort_order, published_by)
      values (d.category, t, d.blocks, so, auth.uid()) returning id into pid;
  else
    select * into pg from wiki_pages where id = d.page_id for update;
    if not found then
      raise exception 'Sayfa bulunamadı.';
    end if;
    if pg.archived_at is not null then
      raise exception 'Arşivdeki sayfa yayınlanamaz; önce arşivden çıkarın.';
    end if;
    insert into wiki_page_versions (page_id, category, title, blocks, published_at, published_by)
      values (pg.id, pg.category, pg.title, pg.blocks, pg.published_at, pg.published_by);
    if d.category = pg.category then
      so := pg.sort_order;
    else
      select coalesce(max(sort_order), -1) + 1 into so from wiki_pages where category = d.category;
    end if;
    update wiki_pages set category = d.category, title = t, blocks = d.blocks, sort_order = so,
      published_at = now(), published_by = auth.uid(), updated_at = now()
      where id = pg.id;
    pid := pg.id;
  end if;
  delete from wiki_drafts where id = d.id;
  return pid;
end $$;
revoke execute on function public.wiki_publish(uuid, timestamptz) from public, anon;
grant execute on function public.wiki_publish(uuid, timestamptz) to authenticated, service_role;

-- Bildirimler: "Bu bilgi yanlış / anlamadım". Personel ekler ama okuyamaz; yalnızca Yönetici ve Manager okur ve çözer.
-- created_by tarayıcıdan yazılamaz (sütun yetkisi yok), varsayılan auth.uid().
create table public.wiki_feedback (
  id uuid primary key default gen_random_uuid(),
  page_id uuid not null references public.wiki_pages(id) on delete cascade,
  kind text not null check (kind in ('yanlis', 'anlamadim')),
  note text not null default '' check (char_length(note) <= 1000),
  created_by uuid not null default auth.uid() references public.profiles(id),
  created_at timestamptz not null default now(),
  resolved_at timestamptz,
  resolved_by uuid references public.profiles(id)
);
create index wiki_feedback_page_idx on public.wiki_feedback (page_id);
create index wiki_feedback_open_idx on public.wiki_feedback (created_at desc) where resolved_at is null;

-- Çözüldü damgası veritabanından gelir: tarayıcı yalnızca boş / dolu arasında geçiş yapar, zamanı ve kişiyi yazamaz.
create function public.wiki_feedback_stamp() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if new.resolved_at is null then
    new.resolved_by := null;
  elsif old.resolved_at is not null then
    new.resolved_at := old.resolved_at;
    new.resolved_by := old.resolved_by;
  else
    new.resolved_at := now();
    new.resolved_by := auth.uid();
  end if;
  return new;
end $$;
revoke execute on function public.wiki_feedback_stamp() from public, anon, authenticated;
create trigger wiki_feedback_stamp before update on public.wiki_feedback
  for each row execute function public.wiki_feedback_stamp();

alter table public.wiki_feedback enable row level security;
revoke all on public.wiki_feedback from public, anon, authenticated;
grant select on public.wiki_feedback to authenticated;
grant insert (page_id, kind, note) on public.wiki_feedback to authenticated;
grant update (resolved_at) on public.wiki_feedback to authenticated;
grant all on public.wiki_feedback to service_role;
create policy wiki_feedback_add on public.wiki_feedback for insert to authenticated
  with check (my_role() is not null and created_by = auth.uid()
    and exists (select 1 from public.wiki_pages p where p.id = page_id and p.archived_at is null));
create policy wiki_feedback_read on public.wiki_feedback for select to authenticated using (wiki_is_editor());
create policy wiki_feedback_upd on public.wiki_feedback for update to authenticated
  using (wiki_is_editor()) with check (wiki_is_editor());

-- Fotoğraf deposu: özel, en çok 2 MB, yalnızca JPEG (tarayıcı yüklemeden önce sıkıştırır: lib/image.js).
-- Her politika bucket_id'yi açıkça süzer; başka depoları etkilemez.
-- Personel yalnızca arşivlenmemiş bir sayfada kullanılan fotoğrafı okur (yalnız taslakta olan görünmez); yazma ve silme yalnız Yönetici + Manager.
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('wiki-foto', 'wiki-foto', false, 2097152, array['image/jpeg'])
on conflict (id) do nothing;

create policy "wiki_foto_read" on storage.objects for select to authenticated
  using (bucket_id = 'wiki-foto' and public.my_role() is not null and (
    public.wiki_is_editor()
    or exists (
      select 1 from public.wiki_pages p
      where p.archived_at is null
        and p.blocks @> jsonb_build_array(jsonb_build_object('type', 'image', 'path', objects.name))
    )
  ));
create policy "wiki_foto_insert" on storage.objects for insert to authenticated
  with check (bucket_id = 'wiki-foto' and public.wiki_is_editor());
create policy "wiki_foto_delete" on storage.objects for delete to authenticated
  using (bucket_id = 'wiki-foto' and public.wiki_is_editor());

-- Denetim: yalnızca wiki_pages. audit_row() KULLANILMAZ: denetim kaydını süpervizör de okur (v19), oysa eski sürüm ve arşivli
-- sayfa içeriği yalnızca Yönetici + Manager içindir. Bu işlev sayfa içeriğini (blocks) audit_log'a yazmaz: içerik değişince
-- "blocks": "değişti", ekleme / silmede "blocks": "<n> blok" yazar. Eski içerik wiki_page_versions'ta (yalnız Yönetici / Manager) durur.
-- Taslak, bildirim ve sürüm tablolarına denetim tetikleyicisi bilerek konmadı.
create function public.wiki_pages_audit() returns trigger language plpgsql security definer set search_path = public as $$
declare o jsonb; n jsonb; d jsonb := '{}'::jsonb; k text; nm text;
  skip text[] := array['blocks', 'updated_at'];
begin
  o := case when tg_op in ('UPDATE', 'DELETE') then to_jsonb(old) end;
  n := case when tg_op in ('INSERT', 'UPDATE') then to_jsonb(new) end;
  if tg_op = 'UPDATE' then
    for k in select jsonb_object_keys(n) loop
      if k <> all(skip) and (n -> k) is distinct from (o -> k) then
        d := d || jsonb_build_object(k, jsonb_build_array(o -> k, n -> k));
      end if;
    end loop;
    if (n -> 'blocks') is distinct from (o -> 'blocks') then
      d := d || jsonb_build_object('blocks', 'değişti');
    end if;
    if d = '{}'::jsonb then return null; end if;
  else
    d := coalesce(n, o) - skip || jsonb_build_object('blocks', jsonb_array_length(coalesce(n, o) -> 'blocks') || ' blok');
  end if;
  select full_name into nm from profiles where id = auth.uid();
  insert into audit_log (actor, actor_name, action, table_name, row_id, label, details)
    values (auth.uid(), nm, tg_op, tg_table_name, (coalesce(n, o) ->> 'id')::uuid, coalesce(n, o) ->> 'title', d);
  return null;
end $$;
revoke execute on function public.wiki_pages_audit() from public, anon, authenticated;
create trigger audit_wiki_pages after insert or update or delete on public.wiki_pages
  for each row execute function public.wiki_pages_audit();

-- ===== v67: Görev atama sistemi kuralları + Vardiya planı yayın sonucu (migration_v67.sql ile aynı) =====
-- UYGULAMA SIRASI: önce bu SQL (Supabase SQL Editor), sonra deploy. Eski arayüz yeni SQL ile çalışmaya devam eder.
--
-- 1) apply_plan_assignments:
--    * Onaylı izin (leave_requests.status = 'approved') olan kişi o gün atama havuzuna girmez. Plan satırı yazılmaz.
--      Eşleşme staff_id ile, staff_id boşsa user_id = staff.profile_id ile yapılır.
--    * Kişi, görevin due_at saatinden önce işe başlamış olmalı (planın gerçek başlangıcı: D 12:00 ise 09:00'da biten görev ona verilmez).
--      due_at boşsa kural uygulanmaz. Uygun kimse yoksa görev atanmamış kalır (Atanmamış listesinde görünür).
--    Diğer her şey (elle atamaya dokunmama, biten vardiya, yük dengesi, grup kuralı) v60 tanımıyla aynıdır.
create or replace function apply_plan_assignments(p_from date default null, p_to date default null) returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  cfg assign_settings%rowtype;
  v_now timestamp := now() at time zone 'Europe/Nicosia';
  v_day date; pool jsonb; work jsonb; loads jsonb; tgt jsonb;
  r record; v_pick uuid; v_new uuid; v_key text; v_uid text;
  n_days int := 0; n_tasks int := 0; n_items int := 0; n_kept int := 0; n_cleared int := 0; n_none int := 0;
begin
  if auth.uid() is not null and coalesce(my_role(), '') not in ('admin', 'supervisor') then
    raise exception 'Bu işlem için yetkiniz yok.';
  end if;
  select * into cfg from assign_settings where id = 1;
  if not found or not cfg.enabled then return jsonb_build_object('enabled', false); end if;

  p_from := coalesce(p_from, ((v_now - interval '8 hours'))::date);
  p_to := coalesce(p_to, v_now::date);
  if p_to < p_from or p_to - p_from > 14 then raise exception 'Tarih aralığı geçersiz.'; end if;

  perform pg_advisory_xact_lock(hashtext('apply_plan_assignments'));
  perform set_config('app.auto_assign', '1', true);

  for v_day in select g::date from generate_series(p_from::timestamp, p_to::timestamp, interval '1 day') g loop
    n_days := n_days + 1;

    -- 1) O gün çalışan kişiler ve en çok örtüştükleri vardiya
    select coalesce(jsonb_agg(jsonb_build_object('uid', pk.uid, 'shift', pk.shift, 'grp', pk.grp, 'role', pk.role, 'ord', pk.sort_order, 's_at', pk.s_at)), '[]'::jsonb)
      into pool
    from (
      select distinct on (ov.staff_id) ov.staff_id, ov.uid, ov.sort_order, ov.role, ov.grp, ov.shift, ov.s_at
      from (
        select iv.staff_id, iv.uid, iv.sort_order, iv.role, iv.grp, iv.s_at, w.code as shift,
               extract(epoch from least(iv.e_at, (v_day + w.end_offset) + w.end_time)
                                - greatest(iv.s_at, (v_day + w.start_offset) + w.start_time)) as secs
        from (
          select s.id as staff_id, s.profile_id as uid, s.sort_order, pr.role,
                 pr.user_group as grp,
                 (v_day + a.start_offset) + a.start_time as s_at,
                 (v_day + b.end_offset) + b.end_time as e_at
          from staff_plan sp
          join staff s on s.id = sp.staff_id and s.active and s.profile_id is not null and s.department = any (cfg.departments)
          join profiles pr on pr.id = s.profile_id and pr.active
          join shift_types a on a.code = sp.start_code
          join shift_types b on b.code = sp.end_code
          where sp.plan_date = v_day and sp.absence_code is null
            and not exists (select 1 from leave_requests lr   -- v67: onaylı izinli kişi havuza girmez (plan satırı yazılmaz)
                            where lr.status = 'approved' and v_day between lr.date_from and lr.date_to
                              and (lr.staff_id = s.id or (lr.staff_id is null and lr.user_id = s.profile_id)))
        ) iv
        cross join shift_types w
        where w.code in ('A', 'B', 'C')
      ) ov
      where ov.secs > 0
      order by ov.staff_id, ov.secs desc, ov.shift
    ) pk;

    -- 2) İşlenecek görevler ve maddeler (zor olandan kolaya, süreye göre sıralı)
    select coalesce(jsonb_agg(to_jsonb(z) order by z.ord), '[]'::jsonb)
      into work
    from (
      select w.*, (row_number() over (order by coalesce(cardinality(w.grps), 99), w.due_at nulls last, w.title, w.kind, w.sort, w.id))::int as ord
      from (
        select 't' as kind, x.id, x.shift, x.allowed_groups as grps, coalesce(k.mgr_only, false) as mgr_only,
               x.assignee, x.auto_assigned as auto, x.due_at, x.title, 0 as sort
        from tasks x
        join shift_types sh on sh.code = x.shift
        left join categories k on k.id = x.category_id
        where x.due_date = v_day and x.status = 'open' and x.template_id is not null and x.group_id is null
          and (v_day + sh.end_offset) + sh.end_time > v_now
        union all
        select 'i', i.id, x.shift, x.allowed_groups, coalesce(k.mgr_only, false), i.assignee, i.auto_assigned, x.due_at, x.title, i.sort
        from task_items i
        join tasks x on x.id = i.task_id
        join shift_types sh on sh.code = x.shift
        left join categories k on k.id = x.category_id
        where x.due_date = v_day and x.status = 'open' and x.template_id is not null and x.group_id is null
          and not i.done and (v_day + sh.end_offset) + sh.end_time > v_now
      ) w
    ) z;

    -- 3) O günkü mevcut yük: iptal edilmemiş tüm atanmış görevler ve maddeler (elle atananlar ve tamamlananlar dahil)
    select coalesce(jsonb_object_agg(l.uid::text, l.n), '{}'::jsonb)
      into loads
    from (
      select u.uid, count(*) as n
      from (
        select x.assignee as uid from tasks x
        where x.due_date = v_day and x.status <> 'cancelled' and x.assignee is not null
        union all
        select i.assignee from task_items i join tasks x on x.id = i.task_id
        where x.due_date = v_day and x.status <> 'cancelled' and i.assignee is not null
      ) u
      group by u.uid
    ) l;

    tgt := '{}'::jsonb;

    -- 4) Sistemin önceki ataması hâlâ geçerliyse kalır; geçersizse yük düşer ve yeniden seçilecek
    for r in select q.kind, q.id, q.shift, q.grps, q.mgr_only, q.assignee, q.due_at
             from jsonb_to_recordset(work) as q(kind text, id uuid, shift text, grps text[], mgr_only boolean, assignee uuid, auto boolean, due_at timestamptz)
             where q.auto and q.assignee is not null loop
      if exists (select 1 from jsonb_to_recordset(pool) as c(uid uuid, shift text, grp text, role text, ord int, s_at timestamp)
                 where c.uid = r.assignee and c.shift = r.shift and group_ok(c.grp, c.role, r.grps) and not (r.mgr_only and c.role = 'receptionist')
                 and (r.due_at is null or (c.s_at at time zone 'Europe/Nicosia') < r.due_at)) then
        tgt := tgt || jsonb_build_object(r.kind || ':' || r.id::text, r.assignee);
      else
        v_uid := r.assignee::text;
        loads := jsonb_set(loads, array[v_uid], to_jsonb(greatest(coalesce((loads ->> v_uid)::int, 0) - 1, 0)), true);
      end if;
    end loop;

    -- 5) Atanmamış (ya da yeniden seçilecek) her satır için en az yüklü uygun kişi
    for r in select q.kind, q.id, q.shift, q.grps, q.mgr_only, q.due_at
             from jsonb_to_recordset(work) as q(kind text, id uuid, shift text, grps text[], mgr_only boolean, assignee uuid, auto boolean, ord int, due_at timestamptz)
             where (q.assignee is null or q.auto)
             order by q.ord loop
      v_key := r.kind || ':' || r.id::text;
      if tgt ? v_key then continue; end if;
      v_pick := null;
      select c.uid into v_pick
      from jsonb_to_recordset(pool) as c(uid uuid, shift text, grp text, role text, ord int, s_at timestamp)
      where c.shift = r.shift and group_ok(c.grp, c.role, r.grps) and not (r.mgr_only and c.role = 'receptionist')
        and (r.due_at is null or (c.s_at at time zone 'Europe/Nicosia') < r.due_at)
      order by coalesce((loads ->> c.uid::text)::int, 0), c.ord, c.uid
      limit 1;
      tgt := tgt || jsonb_build_object(v_key, v_pick);
      if v_pick is not null then
        v_uid := v_pick::text;
        loads := jsonb_set(loads, array[v_uid], to_jsonb(coalesce((loads ->> v_uid)::int, 0) + 1), true);
      end if;
    end loop;

    -- 6) Yalnızca değişenler yazılır
    for r in select q.kind, q.id, q.assignee, q.auto
             from jsonb_to_recordset(work) as q(kind text, id uuid, assignee uuid, auto boolean)
             where tgt ? (q.kind || ':' || q.id::text) loop
      v_new := (tgt ->> (r.kind || ':' || r.id::text))::uuid;
      if v_new is null then
        if r.auto then
          if r.kind = 't' then update tasks set assignee = null, auto_assigned = false where id = r.id;
          else update task_items set assignee = null, auto_assigned = false where id = r.id; end if;
          n_cleared := n_cleared + 1;
        else
          n_none := n_none + 1;
        end if;
      elsif r.auto and r.assignee = v_new then
        n_kept := n_kept + 1;
      else
        if r.kind = 't' then
          update tasks set assignee = v_new, auto_assigned = true where id = r.id;
          n_tasks := n_tasks + 1;
        else
          update task_items set assignee = v_new, auto_assigned = true where id = r.id;
          n_items := n_items + 1;
        end if;
      end if;
    end loop;
  end loop;

  perform set_config('app.auto_assign', '', true);
  return jsonb_build_object('enabled', true, 'days', n_days, 'tasks', n_tasks, 'items', n_items,
                            'kept', n_kept, 'cleared', n_cleared, 'unassigned', n_none);
end $$;

-- 2) publish_shift_draft artık apply_plan_assignments sonucunu döndürür (arayüz kaç atama yapıldığını gösterir)
drop function if exists publish_shift_draft(date);
create function publish_shift_draft(ws date) returns jsonb
language plpgsql security definer set search_path = public as $$
declare g jsonb; res jsonb;
begin
  if coalesce(my_role(), '') not in ('admin','supervisor') then raise exception 'Yetkiniz yok'; end if;
  select grid into g from shift_drafts where week_start = ws;
  if g is null then raise exception 'Taslak bulunamadı'; end if;
  delete from staff_plan where plan_date between ws and ws + 6 and staff_id::text in (select jsonb_object_keys(g));
  insert into staff_plan (staff_id, plan_date, start_code, end_code, absence_code, block, uncertain)
  select s.key::uuid, d.key::date,
    case when v ~ '^[A-FM](-[A-FM])?$' then split_part(v, '-', 1) end,
    case when v ~ '^[A-FM](-[A-FM])?$' then coalesce(nullif(split_part(v, '-', 2), ''), v) end,
    case when v !~ '^[A-FM](-[A-FM])?$' then v end,
    nullif(d.value->>'block', ''), false
  from jsonb_each(g) s, jsonb_each(s.value) d, lateral (select d.value->>'v' as v) x
  where coalesce(v, '') <> '' and d.key::date between ws and ws + 6;
  res := apply_plan_assignments(ws, ws + 6);
  return res;   -- v67: yayın sonucu arayüzde gösterilir ({"enabled": false} = görev atama sistemi kapalı)
end $$;
revoke all on function publish_shift_draft(date) from public, anon;
grant execute on function publish_shift_draft(date) to authenticated;

-- 3) İletişim görevleri vardiya bitince kendiliğinden tamamlanır
--    * İletişim kategorisi ada göre bulunur (v56 ile aynı ifade). Yalnızca açık, 'normal' türdeki görevler kapanır;
--      bitiş = görevin vardiyasının bitiş anı (A 16:00, B 24:00, C ertesi gün 08:00, Europe/Nicosia).
--    * Tamamlayan kişi boş kalır (sistem kapattı); denetim kaydında "Sistem" görünür.
--    * Tamamlanmamış alt maddesi olan görev kapanmaz (İletişim'de alt madde beklenmez; yalnızca güvenlik koşulu).
--    * Tekrar çalıştırmak zararsızdır: süresi dolmuş hepsini kapatır, bir çalışma kaçsa sonraki toplar.
create or replace function close_contact_tasks() returns int
language plpgsql security definer set search_path = public as $$
declare n int;
begin
  perform set_config('app.auto_assign', '1', true);   -- denetim kaydı "Sistem" yazsın
  with kapat as (
    update tasks t set status = 'done'
    from shift_types sh, categories k
    where sh.code = t.shift and k.id = t.category_id
      and t.status = 'open' and t.kind = 'normal'
      and k.name ~ '^\s*[iİ][lL][eE][tT][iİ][sşSŞ][iİ][mM]'
      and (((t.due_date + sh.end_offset) + sh.end_time) at time zone 'Europe/Nicosia') <= now()
      and not exists (select 1 from task_items i where i.task_id = t.id and not i.done)
    returning 1
  )
  select count(*) into n from kapat;
  perform set_config('app.auto_assign', '', true);
  return n;
end $$;
revoke execute on function close_contact_tasks() from public, anon, authenticated;
grant execute on function close_contact_tasks() to service_role;

-- 4) Zamanlama: her saat başından 1 dakika sonra (Nicosia UTC+2/+3 tam saatte olduğundan yerel saatte de aynıdır).
--    pg_cron kurulamazsa migration yine de uygulanır: Supabase > Database > Extensions > pg_cron'u açıp bu bloğu yeniden çalıştırın.
--    O zamana kadar günlük 07:00 cron'u (/api/cron) aynı fonksiyonu yedek olarak çağırır.
do $$
begin
  create extension if not exists pg_cron;
  perform cron.schedule('iletisim-kapat', '1 * * * *', 'select public.close_contact_tasks()');
exception when others then
  raise warning 'pg_cron zamanlaması kurulamadı (%). Supabase > Database > Extensions > pg_cron açıp bu bloğu yeniden çalıştırın.', sqlerrm;
end $$;

-- ===== Doğrulama (SQL Editor'da elle çalıştırın; hepsi salt okunur) =====
-- 1) Bitmiş vardiyaların ve elle atanmış görevlerin atamaları yayın öncesi / sonrası aynı olmalı. Yayından ÖNCE ve SONRA çalıştırıp çıktıları karşılaştırın:
--    select id, assignee, auto_assigned from tasks where due_date = (now() at time zone 'Europe/Nicosia')::date and template_id is not null order by id;
-- 2) Onaylı izinli kişiye (staff_id boş, yalnızca user_id'li izin dahil) bugün sistem ataması kalmamalı. Beklenen: 0 satır
--    select s.full_name, t.title from staff s
--      join leave_requests l on l.status = 'approved' and (now() at time zone 'Europe/Nicosia')::date between l.date_from and l.date_to
--           and (l.staff_id = s.id or (l.staff_id is null and l.user_id = s.profile_id))
--      join tasks t on t.assignee = s.profile_id and t.due_date = (now() at time zone 'Europe/Nicosia')::date and t.auto_assigned and t.status = 'open';
-- 3) due_at boş bir görev kuraldan muaftır; sistem ataması almış olabilir (satır çıkması normaldir, hata değildir):
--    select id, title, assignee from tasks where due_at is null and status = 'open' and auto_assigned;
-- 4) Başlangıç kuralı: planda görevin bitişinden SONRA başlayan kişiye sistem ataması olmamalı. Beklenen: 0 satır
--    select t.title, t.due_at, sp.start_code from tasks t
--      join staff s on s.profile_id = t.assignee
--      join staff_plan sp on sp.staff_id = s.id and sp.plan_date = t.due_date
--      join shift_types st on st.code = sp.start_code
--      where t.auto_assigned and t.status = 'open' and t.due_at is not null
--        and ((t.due_date + st.start_offset) + st.start_time) at time zone 'Europe/Nicosia' >= t.due_at;
-- 5) İletişim kapatma: zamanlama var ve çalışıyor mu? Beklenen: bir satır, active = true; ikinci sorguda status = 'succeeded'
--    select jobname, schedule, active from cron.job where jobname = 'iletisim-kapat';
--    select status, return_message, start_time from cron.job_run_details order by start_time desc limit 3;
--    Süresi dolmuş açık İletişim görevi kalmamalı. Beklenen: 0 satır
--    select t.id, t.title, t.shift, t.due_date from tasks t join categories k on k.id = t.category_id
--      join shift_types sh on sh.code = t.shift
--      where t.status = 'open' and t.kind = 'normal' and k.name ~ '^\s*[iİ][lL][eE][tT][iİ][sşSŞ][iİ][mM]'
--        and (((t.due_date + sh.end_offset) + sh.end_time) at time zone 'Europe/Nicosia') <= now() - interval '70 minutes';
--    Sistemin kapattığı görevlerde tamamlayan boş olmalı. Beklenen: completed_by boş, completed_at dolu
--    select id, title, completed_by, completed_at from tasks where status = 'done' and completed_by is null order by completed_at desc limit 5;


-- ===== v68: İletişim görevleri supervisor, manager ve admin'e otomatik atanmaz (migration_v68.sql ile aynı) =====
-- UYGULAMA SIRASI: yalnızca SQL (Supabase SQL Editor); deploy gerekmez.
-- apply_plan_assignments: İletişim kategorisindeki (ada göre, v56 gibi) görev ve maddeler user_group'u
-- supervisor / manager / admin olan kişiye verilmez. shift_leader etkilenmez. Elle atama engellenmez.
-- Daha önce sistemin bu kişilere verdiği İletişim atamaları bir sonraki çalıştırmada (plan yayını, 07:00 cron
-- ya da "Görevleri şimdi yeniden ata") temizlenir ya da uygun kişiye verilir. Diğer kurallar v67 ile aynıdır.
create or replace function apply_plan_assignments(p_from date default null, p_to date default null) returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  cfg assign_settings%rowtype;
  v_now timestamp := now() at time zone 'Europe/Nicosia';
  v_day date; pool jsonb; work jsonb; loads jsonb; tgt jsonb;
  r record; v_pick uuid; v_new uuid; v_key text; v_uid text;
  n_days int := 0; n_tasks int := 0; n_items int := 0; n_kept int := 0; n_cleared int := 0; n_none int := 0;
begin
  if auth.uid() is not null and coalesce(my_role(), '') not in ('admin', 'supervisor') then
    raise exception 'Bu işlem için yetkiniz yok.';
  end if;
  select * into cfg from assign_settings where id = 1;
  if not found or not cfg.enabled then return jsonb_build_object('enabled', false); end if;

  p_from := coalesce(p_from, ((v_now - interval '8 hours'))::date);
  p_to := coalesce(p_to, v_now::date);
  if p_to < p_from or p_to - p_from > 14 then raise exception 'Tarih aralığı geçersiz.'; end if;

  perform pg_advisory_xact_lock(hashtext('apply_plan_assignments'));
  perform set_config('app.auto_assign', '1', true);

  for v_day in select g::date from generate_series(p_from::timestamp, p_to::timestamp, interval '1 day') g loop
    n_days := n_days + 1;

    -- 1) O gün çalışan kişiler ve en çok örtüştükleri vardiya
    select coalesce(jsonb_agg(jsonb_build_object('uid', pk.uid, 'shift', pk.shift, 'grp', pk.grp, 'role', pk.role, 'ord', pk.sort_order, 's_at', pk.s_at)), '[]'::jsonb)
      into pool
    from (
      select distinct on (ov.staff_id) ov.staff_id, ov.uid, ov.sort_order, ov.role, ov.grp, ov.shift, ov.s_at
      from (
        select iv.staff_id, iv.uid, iv.sort_order, iv.role, iv.grp, iv.s_at, w.code as shift,
               extract(epoch from least(iv.e_at, (v_day + w.end_offset) + w.end_time)
                                - greatest(iv.s_at, (v_day + w.start_offset) + w.start_time)) as secs
        from (
          select s.id as staff_id, s.profile_id as uid, s.sort_order, pr.role,
                 pr.user_group as grp,
                 (v_day + a.start_offset) + a.start_time as s_at,
                 (v_day + b.end_offset) + b.end_time as e_at
          from staff_plan sp
          join staff s on s.id = sp.staff_id and s.active and s.profile_id is not null and s.department = any (cfg.departments)
          join profiles pr on pr.id = s.profile_id and pr.active
          join shift_types a on a.code = sp.start_code
          join shift_types b on b.code = sp.end_code
          where sp.plan_date = v_day and sp.absence_code is null
            and not exists (select 1 from leave_requests lr   -- v67: onaylı izinli kişi havuza girmez (plan satırı yazılmaz)
                            where lr.status = 'approved' and v_day between lr.date_from and lr.date_to
                              and (lr.staff_id = s.id or (lr.staff_id is null and lr.user_id = s.profile_id)))
        ) iv
        cross join shift_types w
        where w.code in ('A', 'B', 'C')
      ) ov
      where ov.secs > 0
      order by ov.staff_id, ov.secs desc, ov.shift
    ) pk;

    -- 2) İşlenecek görevler ve maddeler (zor olandan kolaya, süreye göre sıralı)
    select coalesce(jsonb_agg(to_jsonb(z) order by z.ord), '[]'::jsonb)
      into work
    from (
      select w.*, (row_number() over (order by coalesce(cardinality(w.grps), 99), w.due_at nulls last, w.title, w.kind, w.sort, w.id))::int as ord
      from (
        select 't' as kind, x.id, x.shift, x.allowed_groups as grps, coalesce(k.mgr_only, false) as mgr_only,
               coalesce(k.name ~ '^\s*[iİ][lL][eE][tT][iİ][sşSŞ][iİ][mM]', false) as contact,
               x.assignee, x.auto_assigned as auto, x.due_at, x.title, 0 as sort
        from tasks x
        join shift_types sh on sh.code = x.shift
        left join categories k on k.id = x.category_id
        where x.due_date = v_day and x.status = 'open' and x.template_id is not null and x.group_id is null
          and (v_day + sh.end_offset) + sh.end_time > v_now
        union all
        select 'i', i.id, x.shift, x.allowed_groups, coalesce(k.mgr_only, false), coalesce(k.name ~ '^\s*[iİ][lL][eE][tT][iİ][sşSŞ][iİ][mM]', false), i.assignee, i.auto_assigned, x.due_at, x.title, i.sort
        from task_items i
        join tasks x on x.id = i.task_id
        join shift_types sh on sh.code = x.shift
        left join categories k on k.id = x.category_id
        where x.due_date = v_day and x.status = 'open' and x.template_id is not null and x.group_id is null
          and not i.done and (v_day + sh.end_offset) + sh.end_time > v_now
      ) w
    ) z;

    -- 3) O günkü mevcut yük: iptal edilmemiş tüm atanmış görevler ve maddeler (elle atananlar ve tamamlananlar dahil)
    select coalesce(jsonb_object_agg(l.uid::text, l.n), '{}'::jsonb)
      into loads
    from (
      select u.uid, count(*) as n
      from (
        select x.assignee as uid from tasks x
        where x.due_date = v_day and x.status <> 'cancelled' and x.assignee is not null
        union all
        select i.assignee from task_items i join tasks x on x.id = i.task_id
        where x.due_date = v_day and x.status <> 'cancelled' and i.assignee is not null
      ) u
      group by u.uid
    ) l;

    tgt := '{}'::jsonb;

    -- 4) Sistemin önceki ataması hâlâ geçerliyse kalır; geçersizse yük düşer ve yeniden seçilecek
    for r in select q.kind, q.id, q.shift, q.grps, q.mgr_only, q.contact, q.assignee, q.due_at
             from jsonb_to_recordset(work) as q(kind text, id uuid, shift text, grps text[], mgr_only boolean, contact boolean, assignee uuid, auto boolean, due_at timestamptz)
             where q.auto and q.assignee is not null loop
      if exists (select 1 from jsonb_to_recordset(pool) as c(uid uuid, shift text, grp text, role text, ord int, s_at timestamp)
                 where c.uid = r.assignee and c.shift = r.shift and group_ok(c.grp, c.role, r.grps) and not (r.mgr_only and c.role = 'receptionist')
                 and not (r.contact and c.grp in ('supervisor', 'manager', 'admin'))   -- v68: İletişim görevi yönetime atanmaz
                 and (r.due_at is null or (c.s_at at time zone 'Europe/Nicosia') < r.due_at)) then
        tgt := tgt || jsonb_build_object(r.kind || ':' || r.id::text, r.assignee);
      else
        v_uid := r.assignee::text;
        loads := jsonb_set(loads, array[v_uid], to_jsonb(greatest(coalesce((loads ->> v_uid)::int, 0) - 1, 0)), true);
      end if;
    end loop;

    -- 5) Atanmamış (ya da yeniden seçilecek) her satır için en az yüklü uygun kişi
    for r in select q.kind, q.id, q.shift, q.grps, q.mgr_only, q.contact, q.due_at
             from jsonb_to_recordset(work) as q(kind text, id uuid, shift text, grps text[], mgr_only boolean, contact boolean, assignee uuid, auto boolean, ord int, due_at timestamptz)
             where (q.assignee is null or q.auto)
             order by q.ord loop
      v_key := r.kind || ':' || r.id::text;
      if tgt ? v_key then continue; end if;
      v_pick := null;
      select c.uid into v_pick
      from jsonb_to_recordset(pool) as c(uid uuid, shift text, grp text, role text, ord int, s_at timestamp)
      where c.shift = r.shift and group_ok(c.grp, c.role, r.grps) and not (r.mgr_only and c.role = 'receptionist')
        and not (r.contact and c.grp in ('supervisor', 'manager', 'admin'))   -- v68
        and (r.due_at is null or (c.s_at at time zone 'Europe/Nicosia') < r.due_at)
      order by coalesce((loads ->> c.uid::text)::int, 0), c.ord, c.uid
      limit 1;
      tgt := tgt || jsonb_build_object(v_key, v_pick);
      if v_pick is not null then
        v_uid := v_pick::text;
        loads := jsonb_set(loads, array[v_uid], to_jsonb(coalesce((loads ->> v_uid)::int, 0) + 1), true);
      end if;
    end loop;

    -- 6) Yalnızca değişenler yazılır
    for r in select q.kind, q.id, q.assignee, q.auto
             from jsonb_to_recordset(work) as q(kind text, id uuid, assignee uuid, auto boolean)
             where tgt ? (q.kind || ':' || q.id::text) loop
      v_new := (tgt ->> (r.kind || ':' || r.id::text))::uuid;
      if v_new is null then
        if r.auto then
          if r.kind = 't' then update tasks set assignee = null, auto_assigned = false where id = r.id;
          else update task_items set assignee = null, auto_assigned = false where id = r.id; end if;
          n_cleared := n_cleared + 1;
        else
          n_none := n_none + 1;
        end if;
      elsif r.auto and r.assignee = v_new then
        n_kept := n_kept + 1;
      else
        if r.kind = 't' then
          update tasks set assignee = v_new, auto_assigned = true where id = r.id;
          n_tasks := n_tasks + 1;
        else
          update task_items set assignee = v_new, auto_assigned = true where id = r.id;
          n_items := n_items + 1;
        end if;
      end if;
    end loop;
  end loop;

  perform set_config('app.auto_assign', '', true);
  return jsonb_build_object('enabled', true, 'days', n_days, 'tasks', n_tasks, 'items', n_items,
                            'kept', n_kept, 'cleared', n_cleared, 'unassigned', n_none);
end $$;

-- Doğrulama (yalnızca okur): İletişim görevlerinde otomatik atanmış yönetici kalmadı mı? Sonuç 0 satır olmalı.
-- select t.id, t.due_date, p.full_name, p.user_group from tasks t join categories k on k.id = t.category_id
--   join profiles p on p.id = t.assignee
--  where t.auto_assigned and t.status = 'open' and k.name ~ '^\s*[iİ][lL][eE][tT][iİ][sşSŞ][iİ][mM]' and p.user_group in ('supervisor','manager','admin');


-- ===== v69: Eksik bilgi kontrolü (migration_v69.sql ile aynı) =====
-- UYGULAMA SIRASI: önce SQL (Supabase > SQL Editor, bir kez), sonra deploy. Eski kod bu dosyadan etkilenmez.
-- Yeni oturum türü "eksik": PMS Misafir Rezervasyonları listesinde eksik kimlik / telefon takibi.
-- Durum yalnızca onaya_gonder / onay_karar / eb_iptal ile değişir (kb_sessions ile aynı kural). Kimlik ve telefon değerleri saklanmaz.
begin;

create table public.eb_sessions (
  id uuid primary key default gen_random_uuid(),
  created_at timestamptz not null default now(),
  created_by uuid not null default auth.uid() references public.profiles(id),
  kontrol_tarihi date,
  items jsonb not null default '[]',        -- [{ key, room_no, guest, agency, market, rez_id, arrival, eksik: ['kimlik','telefon'] }]
  guncel jsonb,                             -- güncel rapor doğrulaması: [{ key, sonuc: dolu|hala_eksik|bulunamadi, eksik: [] }]
  status text not null default 'acik' check (status in ('acik','bekliyor','onaylandi','geri','iptal')),
  submitted_by uuid references public.profiles(id),
  submitted_at timestamptz,
  decided_by uuid references public.profiles(id),
  decided_at timestamptz,
  durum_notu text not null default ''
);
create index on public.eb_sessions (created_at);

create table public.eb_entries (
  id uuid primary key default gen_random_uuid(),
  session_id uuid not null references public.eb_sessions(id) on delete cascade,
  satir_key text not null,
  tamamlandi boolean not null default false,
  neden text not null default '',
  updated_by uuid references public.profiles(id),
  updated_at timestamptz not null default now(),
  unique (session_id, satir_key)
);

-- İşaretleyen ve saat veritabanında damgalanır (istemci değerine güvenilmez)
create function public.eb_entries_stamp() returns trigger language plpgsql as $$
begin new.updated_by := auth.uid(); new.updated_at := now(); return new; end $$;
revoke execute on function public.eb_entries_stamp() from public, anon, authenticated;
create trigger eb_entries_stamp before insert or update on public.eb_entries for each row execute function public.eb_entries_stamp();

alter table public.eb_sessions enable row level security;
alter table public.eb_entries enable row level security;

create policy ebs_read on public.eb_sessions for select to authenticated using (has_perm('checkin','view'));
create policy ebs_add on public.eb_sessions for insert to authenticated
  with check (has_perm('checkin','add') and created_by = auth.uid() and status = 'acik' and submitted_by is null and decided_by is null);
create policy ebs_upd on public.eb_sessions for update to authenticated
  using (has_perm('checkin','add') and status in ('acik','geri')) with check (status in ('acik','geri'));
create policy ebs_del on public.eb_sessions for delete to authenticated using (has_perm('checkin','delete') and status <> 'onaylandi');
create policy ebe_read on public.eb_entries for select to authenticated using (has_perm('checkin','view'));
create policy ebe_add on public.eb_entries for insert to authenticated
  with check (has_perm('checkin','add') and exists (select 1 from public.eb_sessions s where s.id = session_id and s.status in ('acik','geri')));
create policy ebe_upd on public.eb_entries for update to authenticated
  using (has_perm('checkin','add') and exists (select 1 from public.eb_sessions s where s.id = session_id and s.status in ('acik','geri')))
  with check (has_perm('checkin','add'));

revoke all on public.eb_sessions, public.eb_entries from public, anon, authenticated;
grant select, insert, delete on public.eb_sessions to authenticated;
grant update (guncel) on public.eb_sessions to authenticated;          -- durum sütunları istemciye kapalı
grant select on public.eb_entries to authenticated;
grant insert (session_id, satir_key, tamamlandi, neden) on public.eb_entries to authenticated;
grant update (tamamlandi, neden) on public.eb_entries to authenticated;
grant all on public.eb_sessions, public.eb_entries to service_role;

-- Kontrol edilmeyecek market kodları (Rapordaki "Market" sütunu). Listede olmayan market otomatik kontrol edilir.
insert into public.checkin_settings (key, value) values ('excluded_markets', '["MICE","CASINO"]') on conflict (key) do nothing;

-- Onaya gönder: hazırlayanın kendisi ya da süpervizör ve üstü. 'eksik': Tamamlandı kaydı varsa güncel rapor doğrulaması şart.
create or replace function public.onaya_gonder(p_tur text, p_id uuid) returns void language plpgsql security definer set search_path = public as $$
declare v_owner uuid; v_status text;
begin
  if my_role() is null or not has_perm('checkin','add') then raise exception 'Bu işlem için yetkiniz yok.'; end if;
  if p_tur = 'kayit' then
    select created_by, status into v_owner, v_status from kb_sessions where id = p_id for update;
  elsif p_tur = 'eksik' then
    select created_by, status into v_owner, v_status from eb_sessions where id = p_id for update;
  elsif p_tur = 'voucher' then
    select created_by, status into v_owner, v_status from checkin_reports where id = p_id for update;
  end if;
  if v_owner is null then raise exception 'Kayıt bulunamadı.'; end if;
  if v_owner <> auth.uid() and my_role() not in ('admin','supervisor') then raise exception 'Yalnızca kendi kaydınızı onaya gönderebilirsiniz.'; end if;
  if p_tur = 'kayit' then
    if v_status not in ('acik','geri','kapali') then raise exception 'Bu oturum onaya gönderilemez.'; end if;
    if exists (select 1 from kb_entries where session_id = p_id and tur = 'istisna' and durum = 'acik') then
      raise exception 'Açık istisnalar kapatılmadan oturum bitirilemez.'; end if;
    update kb_sessions set status = 'bekliyor', submitted_by = auth.uid(), submitted_at = now(), closed_by = auth.uid(), closed_at = now(),
      decided_by = null, decided_at = null, durum_notu = '' where id = p_id;
  elsif p_tur = 'eksik' then
    if v_status not in ('acik','geri') then raise exception 'Bu oturum onaya gönderilemez.'; end if;
    -- Tamamlandı işaretli HER kayıt güncel rapor doğrulamasında (guncel) yer almalı; boş, eski veya eksik guncel kabul edilmez
    if exists (select 1 from eb_entries e where e.session_id = p_id and e.tamamlandi
        and not exists (select 1 from eb_sessions s, jsonb_array_elements(coalesce(s.guncel, '[]'::jsonb)) g where s.id = p_id and g->>'key' = e.satir_key)) then
      raise exception 'Tamamlandı işaretli her kayıt için güncel rapor doğrulaması gerekli.'; end if;
    update eb_sessions set status = 'bekliyor', submitted_by = auth.uid(), submitted_at = now(),
      decided_by = null, decided_at = null, durum_notu = '' where id = p_id;
  else
    if v_status not in ('taslak','geri') then raise exception 'Bu rapor onaya gönderilemez.'; end if;
    update checkin_reports set status = 'bekliyor', submitted_by = auth.uid(), submitted_at = now(),
      decided_by = null, decided_at = null, durum_notu = '' where id = p_id;
  end if;
end $$;

-- Onayla / geri gönder: kontrolü yapanlardan üst seviye; Yönetici kontrolünü başka bir Yönetici onaylar
create or replace function public.onay_karar(p_tur text, p_id uuid, p_onay boolean, p_not text default '') returns void
language plpgsql security definer set search_path = public as $$
declare v_status text; v_who uuid[]; v_me int; v_max int;
begin
  if my_role() is null or not has_perm('checkin','view') then raise exception 'Bu işlem için yetkiniz yok.'; end if;
  if p_tur = 'kayit' then
    select status, array[created_by, submitted_by] into v_status, v_who from kb_sessions where id = p_id for update;
    v_who := v_who || array(select distinct created_by from kb_entries where session_id = p_id);
  elsif p_tur = 'eksik' then
    select status, array[created_by, submitted_by] into v_status, v_who from eb_sessions where id = p_id for update;
    v_who := v_who || array(select distinct updated_by from eb_entries where session_id = p_id and updated_by is not null);
  elsif p_tur = 'voucher' then
    select status, array[created_by, submitted_by] into v_status, v_who from checkin_reports where id = p_id for update;
  end if;
  if v_status is distinct from 'bekliyor' then raise exception 'Bu kayıt onay beklemiyor.'; end if;
  v_me := onay_sira(auth.uid());
  select max(onay_sira(u)) into v_max from unnest(v_who) u;
  if auth.uid() = any(v_who) or v_me < 2 or not (v_me > v_max or (v_me = 4 and v_max = 4)) then
    raise exception 'Bu raporu yalnızca kontrolü yapanların üst seviyesindeki bir kullanıcı onaylayabilir.'; end if;
  if not p_onay and btrim(coalesce(p_not,'')) = '' then raise exception 'Geri gönderme sebebini yazın.'; end if;
  if p_tur = 'kayit' then
    update kb_sessions set status = case when p_onay then 'onaylandi' else 'geri' end,
      decided_by = auth.uid(), decided_at = now(), durum_notu = btrim(coalesce(p_not,'')) where id = p_id;
  elsif p_tur = 'eksik' then
    -- Geri gönderilen oturumda eski doğrulama silinir; düzeltmeden sonra güncel rapor yeniden yüklenir
    update eb_sessions set status = case when p_onay then 'onaylandi' else 'geri' end, guncel = case when p_onay then guncel else null end,
      decided_by = auth.uid(), decided_at = now(), durum_notu = btrim(coalesce(p_not,'')) where id = p_id;
  else
    update checkin_reports set status = case when p_onay then 'onaylandi' else 'geri' end,
      decided_by = auth.uid(), decided_at = now(), durum_notu = btrim(coalesce(p_not,'')) where id = p_id;
  end if;
end $$;

-- Açık oturumu iptal: Yönetici, Manager, Süpervizör; sebep zorunlu, oturum silinmez
create function public.eb_iptal(p_id uuid, p_not text) returns void language plpgsql security definer set search_path = public as $$
begin
  if coalesce(my_role(),'') not in ('admin','supervisor') then raise exception 'Oturumu yalnızca yönetici, manager veya süpervizör iptal edebilir.'; end if;
  if btrim(coalesce(p_not,'')) = '' then raise exception 'İptal sebebini yazın.'; end if;
  update eb_sessions set status = 'iptal', decided_by = auth.uid(), decided_at = now(), durum_notu = btrim(p_not)
    where id = p_id and status in ('acik','geri');
  if not found then raise exception 'Yalnızca açık oturum iptal edilebilir.'; end if;
end $$;

revoke execute on function public.onaya_gonder(text,uuid), public.onay_karar(text,uuid,boolean,text), public.eb_iptal(uuid,text) from public, anon;
grant execute on function public.onaya_gonder(text,uuid), public.onay_karar(text,uuid,boolean,text), public.eb_iptal(uuid,text) to authenticated;

-- Saklama: onaylanan / onay bekleyen 1 yıl, diğerleri ayarlardaki gün sayısı (eksik oturumlar da dahil)
create or replace function public.purge_checkin_reports() returns int language plpgsql security definer set search_path = public as $$
declare days int; n int; m int; k int;
begin
  select coalesce((select (value #>> '{}')::int from checkin_settings where key = 'retention_days'), 30) into days;
  delete from checkin_reports where created_at < now() - case when status in ('bekliyor','onaylandi') then interval '365 days' else make_interval(days => greatest(days, 1)) end;
  get diagnostics n = row_count;
  delete from kb_sessions where created_at < now() - case when status in ('bekliyor','onaylandi') then interval '365 days' else make_interval(days => greatest(days, 1)) end;
  get diagnostics m = row_count;
  delete from eb_sessions where created_at < now() - case when status in ('bekliyor','onaylandi') then interval '365 days' else make_interval(days => greatest(days, 1)) end;
  get diagnostics k = row_count;
  return n + m + k;
end $$;

commit;

-- ===== v70: Eğitim (onboarding) 1. aşama — içerik tabloları, işlevler, yayın, kopyalama, fotoğraf deposu (migration_v70.sql ile aynı) =====
-- ===== Doğrulayıcılar =====

-- Bir sorunun seçenekleri: 2–5 öğe, her öğe {id: 1–20 karakter, text: 1–300 karakter}, kimlikler tekil ve doğru seçenek
-- bu kimliklerden biri. Fazladan anahtarlar yok sayılır. Yalnızca CANLI tablo için (taslakta eksik olabilir: egitim_valid_taslak).
create function public.egitim_valid_secenekler(options jsonb, correct text) returns boolean
language sql immutable set search_path = public as $$
  select case
    when options is null or jsonb_typeof(options) <> 'array' then false
    when correct is null then false
    when jsonb_array_length(options) not between 2 and 5 then false
    else
      coalesce((
        select bool_and(coalesce(
          jsonb_typeof(e) = 'object'
          and jsonb_typeof(e -> 'id') = 'string' and char_length(e ->> 'id') between 1 and 20
          and jsonb_typeof(e -> 'text') = 'string' and char_length(e ->> 'text') between 1 and 300, false))
        from jsonb_array_elements(options) e), false)
      and (select count(distinct e ->> 'id') = jsonb_array_length(options) from jsonb_array_elements(options) e)
      and exists (select 1 from jsonb_array_elements(options) e where e ->> 'id' = correct)
  end $$;
revoke execute on function public.egitim_valid_secenekler(jsonb, text) from public, anon;
grant execute on function public.egitim_valid_secenekler(jsonb, text) to authenticated, service_role;

-- Taslak gövdesi (bir ana bölümün tamamı). Taslak EKSİK olabilir (seçenek yok, doğru cevap boş, soru metni boş ...):
-- eksiksizlik yayın anında denetlenir (egitim_yayinla). Burada yalnızca biçim ve üst sınırlar sınanır:
--   {title (≤120, boş olabilir), target_days (tam sayı 1–365), test_size (tam sayı 10–15),
--    subsections[≤30]: {id (küçük harfli uuid), title (≤120), blocks (wiki_valid_blocks),
--      questions[≤60]: {id (küçük harfli uuid), text (≤500), test_only (boolean),
--        correct (metin ≤20, null veya yok), options[≤5]: {id (≤20), text (≤300)}}}}
-- Aynı kurallar lib/egitim/taslak.js içinde de var (validateTaslak); ikisi test/fixtures/egitim-taslak.json örnekleriyle
-- birlikte sınanır, birini değiştirirseniz ötekini de değiştirin. Uzunluk Unicode kod noktasıyla sayılır (char_length).
create function public.egitim_valid_taslak(b jsonb) returns boolean
language plpgsql immutable set search_path = public as $$
declare
  s jsonb; q jsonb; o jsonb;
  uuid_re constant text := '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$';
begin
  if b is null or jsonb_typeof(b) <> 'object' then return false; end if;
  if jsonb_typeof(b -> 'title') is distinct from 'string' then return false; end if;
  if char_length(b ->> 'title') > 120 then return false; end if;
  if jsonb_typeof(b -> 'target_days') is distinct from 'number' then return false; end if;
  if (b ->> 'target_days') !~ '^[0-9]{1,3}$' then return false; end if;
  if (b ->> 'target_days')::int not between 1 and 365 then return false; end if;
  if jsonb_typeof(b -> 'test_size') is distinct from 'number' then return false; end if;
  if (b ->> 'test_size') !~ '^[0-9]{1,2}$' then return false; end if;
  if (b ->> 'test_size')::int not between 10 and 15 then return false; end if;
  if jsonb_typeof(b -> 'subsections') is distinct from 'array' then return false; end if;
  if jsonb_array_length(b -> 'subsections') > 30 then return false; end if;
  for s in select value from jsonb_array_elements(b -> 'subsections') loop
    if jsonb_typeof(s) <> 'object' then return false; end if;
    if jsonb_typeof(s -> 'id') is distinct from 'string' then return false; end if;
    if (s ->> 'id') !~ uuid_re then return false; end if;
    if jsonb_typeof(s -> 'title') is distinct from 'string' then return false; end if;
    if char_length(s ->> 'title') > 120 then return false; end if;
    if not coalesce(wiki_valid_blocks(s -> 'blocks'), false) then return false; end if;
    if jsonb_typeof(s -> 'questions') is distinct from 'array' then return false; end if;
    if jsonb_array_length(s -> 'questions') > 60 then return false; end if;
    for q in select value from jsonb_array_elements(s -> 'questions') loop
      if jsonb_typeof(q) <> 'object' then return false; end if;
      if jsonb_typeof(q -> 'id') is distinct from 'string' then return false; end if;
      if (q ->> 'id') !~ uuid_re then return false; end if;
      if jsonb_typeof(q -> 'text') is distinct from 'string' then return false; end if;
      if char_length(q ->> 'text') > 500 then return false; end if;
      if jsonb_typeof(q -> 'test_only') is distinct from 'boolean' then return false; end if;
      if q -> 'correct' is not null and jsonb_typeof(q -> 'correct') <> 'null' then
        if jsonb_typeof(q -> 'correct') <> 'string' then return false; end if;
        if char_length(q ->> 'correct') > 20 then return false; end if;
      end if;
      if jsonb_typeof(q -> 'options') is distinct from 'array' then return false; end if;
      if jsonb_array_length(q -> 'options') > 5 then return false; end if;
      for o in select value from jsonb_array_elements(q -> 'options') loop
        if jsonb_typeof(o) <> 'object' then return false; end if;
        if jsonb_typeof(o -> 'id') is distinct from 'string' then return false; end if;
        if char_length(o ->> 'id') not between 1 and 20 then return false; end if;
        if jsonb_typeof(o -> 'text') is distinct from 'string' then return false; end if;
        if char_length(o ->> 'text') > 300 then return false; end if;
      end loop;
    end loop;
  end loop;
  return true;
end $$;
revoke execute on function public.egitim_valid_taslak(jsonb) from public, anon;
grant execute on function public.egitim_valid_taslak(jsonb) to authenticated, service_role;

-- ===== İçerik tabloları (personele doğrudan kapalı: doğru cevaplar burada) =====
-- Okuma yalnızca Yönetici ve Manager (wiki_is_editor). Tarayıcıdan insert / update / delete YOK: bu tabloları yalnızca
-- aşağıdaki security definer işlevleri (program, bölüm, yayın, kopyalama) değiştirir.
-- Pozisyonlar: lib/util.js GROUPS içindeki sekiz eğitim pozisyonu (Yönetici, Manager, Trainee, GR ve Kort için program yok).

-- Pozisyon başına bir program (arşivlenmemişler arasında tekil)
create table public.egitim_programs (
  id uuid primary key default gen_random_uuid(),
  user_group text not null check (user_group in
    ('supervisor','shift_leader','receptionist','santralist','rezidans','bellboy','bellcaptain','buggy')),
  name text not null default '' check (char_length(name) <= 120),
  created_at timestamptz not null default now(),
  created_by uuid default auth.uid() references public.profiles(id),
  archived_at timestamptz
);
create unique index egitim_programs_acik_grup on public.egitim_programs (user_group) where archived_at is null;

-- Ana bölüm. published_at boşsa personele görünmez. target_days: bölüm açıldığı günden itibaren takvim günü.
create table public.egitim_sections (
  id uuid primary key default gen_random_uuid(),
  program_id uuid not null references public.egitim_programs(id),
  title text not null check (char_length(title) between 1 and 120),
  sort_order int not null default 0,
  target_days int not null default 7 check (target_days between 1 and 365),
  test_size int not null default 10 check (test_size between 10 and 15),
  published_at timestamptz,
  created_at timestamptz not null default now(),
  archived_at timestamptz
);
create index egitim_sections_program on public.egitim_sections (program_id, sort_order);

-- Alt bölüm: her alt bölüm bir derstir (ders blokları wiki_valid_blocks ile aynı doğrulamadan geçer)
create table public.egitim_subsections (
  id uuid primary key default gen_random_uuid(),
  section_id uuid not null references public.egitim_sections(id),
  title text not null check (char_length(title) between 1 and 120),
  sort_order int not null default 0,
  blocks jsonb not null default '[]' check (wiki_valid_blocks(blocks)),
  published_at timestamptz not null default now(),
  archived_at timestamptz
);
create index egitim_subsections_section on public.egitim_subsections (section_id, sort_order);

-- Soru. options: [{id, text}] (2–5), correct_option: doğru seçeneğin kimliği. test_only: alt bölümde sorulmaz, yalnızca testte çıkar.
create table public.egitim_questions (
  id uuid primary key default gen_random_uuid(),
  subsection_id uuid not null references public.egitim_subsections(id),
  body text not null check (char_length(body) between 1 and 500),
  options jsonb not null,
  correct_option text not null,
  test_only boolean not null default false,
  sort_order int not null default 0,
  archived_at timestamptz,
  constraint egitim_questions_secenekler check (egitim_valid_secenekler(options, correct_option))
);
create index egitim_questions_subsection on public.egitim_questions (subsection_id, sort_order);

-- Taslak: ana bölüm başına en çok bir tane; gövde bölümün tamamıdır (alt bölümler, dersler, sorular, doğru cevaplar).
-- updated_at her yazışta yeni damga alır (iyimser kilit, wiki_drafts gibi); updated_by son yazanı tutar. Gövde en çok 1 MiB.
create table public.egitim_drafts (
  id uuid primary key default gen_random_uuid(),
  section_id uuid not null unique references public.egitim_sections(id),
  body jsonb not null check (egitim_valid_taslak(body)) check (octet_length(body::text) <= 1048576),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default clock_timestamp(),
  updated_by uuid references public.profiles(id)
);
create function public.egitim_drafts_stamp() returns trigger language plpgsql security definer set search_path = public as $$
begin
  new.updated_at := clock_timestamp();
  new.updated_by := auth.uid();
  return new;
end $$;
revoke execute on function public.egitim_drafts_stamp() from public, anon, authenticated;
create trigger egitim_drafts_stamp before insert or update on public.egitim_drafts
  for each row execute function public.egitim_drafts_stamp();

-- ===== RLS ve yetkiler =====
alter table public.egitim_programs enable row level security;
alter table public.egitim_sections enable row level security;
alter table public.egitim_subsections enable row level security;
alter table public.egitim_questions enable row level security;
alter table public.egitim_drafts enable row level security;
revoke all on public.egitim_programs, public.egitim_sections, public.egitim_subsections, public.egitim_questions,
  public.egitim_drafts from public, anon, authenticated;
grant select on public.egitim_programs, public.egitim_sections, public.egitim_subsections, public.egitim_questions,
  public.egitim_drafts to authenticated;
-- Tarayıcıdan yazılabilen tek sütun: taslak gövdesi (section_id, updated_at, updated_by yazılamaz). Taslağı açmayı ve silmeyi işlevler yapar.
grant update (body) on public.egitim_drafts to authenticated;
grant all on public.egitim_programs, public.egitim_sections, public.egitim_subsections, public.egitim_questions,
  public.egitim_drafts to service_role;
create policy egitim_programs_read on public.egitim_programs for select to authenticated using (wiki_is_editor());
create policy egitim_sections_read on public.egitim_sections for select to authenticated using (wiki_is_editor());
create policy egitim_subsections_read on public.egitim_subsections for select to authenticated using (wiki_is_editor());
create policy egitim_questions_read on public.egitim_questions for select to authenticated using (wiki_is_editor());
create policy egitim_drafts_read on public.egitim_drafts for select to authenticated using (wiki_is_editor());
create policy egitim_drafts_upd on public.egitim_drafts for update to authenticated
  using (wiki_is_editor()) with check (wiki_is_editor());

-- ===== Denetim =====
-- Yalnızca programs, sections, subsections. audit_row() KULLANILMAZ: denetim kaydını süpervizör de okur (v19), oysa ders
-- içeriği ve doğru cevaplar yalnızca Yönetici + Manager içindir. Bu işlev ders bloklarını (blocks) audit_log'a yazmaz:
-- içerik değişince "blocks": "değişti", ekleme / silmede "blocks": "<n> blok" yazar. Sorular ve taslaklar hiç denetlenmez.
create function public.egitim_audit() returns trigger language plpgsql security definer set search_path = public as $$
declare o jsonb; n jsonb; d jsonb := '{}'::jsonb; k text; nm text; r jsonb;
  skip text[] := array['blocks', 'updated_at'];
begin
  o := case when tg_op in ('UPDATE', 'DELETE') then to_jsonb(old) end;
  n := case when tg_op in ('INSERT', 'UPDATE') then to_jsonb(new) end;
  r := coalesce(n, o);
  if tg_op = 'UPDATE' then
    for k in select jsonb_object_keys(n) loop
      if k <> all(skip) and (n -> k) is distinct from (o -> k) then
        d := d || jsonb_build_object(k, jsonb_build_array(o -> k, n -> k));
      end if;
    end loop;
    if (n -> 'blocks') is distinct from (o -> 'blocks') then
      d := d || jsonb_build_object('blocks', 'değişti');
    end if;
    if d = '{}'::jsonb then return null; end if;
  else
    d := r - skip;
    if r ? 'blocks' then
      d := d || jsonb_build_object('blocks', jsonb_array_length(r -> 'blocks') || ' blok');
    end if;
  end if;
  select full_name into nm from profiles where id = auth.uid();
  insert into audit_log (actor, actor_name, action, table_name, row_id, label, details)
    values (auth.uid(), nm, tg_op, tg_table_name, (r ->> 'id')::uuid,
            coalesce(r ->> 'title', nullif(r ->> 'name', ''), r ->> 'user_group'), d);
  return null;
end $$;
revoke execute on function public.egitim_audit() from public, anon, authenticated;
create trigger audit_egitim_programs after insert or update or delete on public.egitim_programs
  for each row execute function public.egitim_audit();
create trigger audit_egitim_sections after insert or update or delete on public.egitim_sections
  for each row execute function public.egitim_audit();
create trigger audit_egitim_subsections after insert or update or delete on public.egitim_subsections
  for each row execute function public.egitim_audit();

-- ===== Program ve bölüm işlevleri (yalnızca Yönetici ve Manager; aksi halde 42501) =====
-- Personel tabloları doğrudan değiştiremediği için program, bölüm, sıra ve arşiv işlemleri buradan yapılır.
-- Ders ve soru içeriği taslak gövdesinde yazılır, egitim_yayinla ile canlı tablolara geçer.

-- Bir pozisyon için boş program. p_group yukarıdaki egitim_programs.user_group listesinden biri olmalı (liste iki yerde: tablo kısıtı ve burası).
create function public.egitim_program_olustur(p_group text, p_name text default '') returns uuid
language plpgsql security definer set search_path = public as $$
declare pid uuid; nm text := btrim(coalesce(p_name, ''));
begin
  if not wiki_is_editor() then
    raise exception 'Bu işlem için yetkiniz yok.' using errcode = '42501';
  end if;
  if p_group is null or p_group not in ('supervisor','shift_leader','receptionist','santralist','rezidans','bellboy','bellcaptain','buggy') then
    raise exception 'Bu pozisyon için eğitim programı oluşturulamaz.';
  end if;
  if char_length(nm) > 120 then
    raise exception 'Program adı en çok 120 karakter olabilir.';
  end if;
  if exists (select 1 from egitim_programs where user_group = p_group and archived_at is null) then
    raise exception 'Bu pozisyonun zaten bir programı var.';
  end if;
  insert into egitim_programs (user_group, name) values (p_group, nm) returning id into pid;
  return pid;
end $$;
revoke execute on function public.egitim_program_olustur(text, text) from public, anon;
grant execute on function public.egitim_program_olustur(text, text) to authenticated, service_role;

-- Adıyla boş bölüm: sona eklenir, yayınlanmamıştır (personele görünmez); aynı işlemde boş taslağı açılır.
create function public.egitim_bolum_olustur(p_program uuid, p_title text) returns uuid
language plpgsql security definer set search_path = public as $$
declare pg egitim_programs%rowtype; t text := btrim(coalesce(p_title, '')); sid uuid; so int;
begin
  if not wiki_is_editor() then
    raise exception 'Bu işlem için yetkiniz yok.' using errcode = '42501';
  end if;
  select * into pg from egitim_programs where id = p_program for update;
  if not found or pg.archived_at is not null then
    raise exception 'Program bulunamadı veya arşivde.';
  end if;
  if char_length(t) = 0 then
    raise exception 'Bölüm başlığı boş olamaz.';
  end if;
  if char_length(t) > 120 then
    raise exception 'Bölüm başlığı en çok 120 karakter olabilir.';
  end if;
  select coalesce(max(sort_order), 0) + 1 into so from egitim_sections where program_id = p_program and archived_at is null;
  insert into egitim_sections (program_id, title, sort_order) values (p_program, t, so) returning id into sid;
  insert into egitim_drafts (section_id, body)
    values (sid, jsonb_build_object('title', t, 'target_days', 7, 'test_size', 10, 'subsections', '[]'::jsonb));
  return sid;
end $$;
revoke execute on function public.egitim_bolum_olustur(uuid, text) from public, anon;
grant execute on function public.egitim_bolum_olustur(uuid, text) to authenticated, service_role;

-- Bölüm sırası: dizi, programın arşivlenmemiş bölümlerinin tam kümesi olmalı (eksik, fazla, tekrarlı veya başka programın kimliği hata).
-- Arşivli bölümlerin sırası değişmez. Program satırı kilitlenir; bölüm ekleme ve sıralama birbirini beklemeden çalışmaz.
create function public.egitim_bolum_sirala(p_program uuid, p_order uuid[]) returns void
language plpgsql security definer set search_path = public as $$
declare n int;
begin
  if not wiki_is_editor() then
    raise exception 'Bu işlem için yetkiniz yok.' using errcode = '42501';
  end if;
  if p_order is null then
    raise exception 'Sıra boş olamaz.';
  end if;
  perform 1 from egitim_programs where id = p_program for update;
  if not found then
    raise exception 'Program bulunamadı.';
  end if;
  n := coalesce(array_length(p_order, 1), 0);
  if (select count(*) from egitim_sections where program_id = p_program and archived_at is null) <> n
     or (select count(distinct x) from unnest(p_order) x) <> n
     or exists (select 1 from unnest(p_order) x
                where not exists (select 1 from egitim_sections s where s.id = x and s.program_id = p_program and s.archived_at is null)) then
    raise exception 'Sıralama, programın arşivlenmemiş tüm bölümlerini tam olarak bir kez içermelidir.';
  end if;
  update egitim_sections s set sort_order = o.ord
    from unnest(p_order) with ordinality as o(id, ord) where s.id = o.id;
end $$;
revoke execute on function public.egitim_bolum_sirala(uuid, uuid[]) from public, anon;
grant execute on function public.egitim_bolum_sirala(uuid, uuid[]) to authenticated, service_role;

-- İç kancalar: arşivlemeyi engelleyecek bir neden varsa metnini döner, yoksa null. Tarayıcı rollerine KAPALI.
-- v70'te hiçbir atama olmadığı için her zaman null; v71 gövdeleri değiştirir (açık atamalı bölüm / program arşivlenmez).
create function public.egitim_bolum_arsiv_engeli(p_section uuid) returns text
language plpgsql security definer set search_path = public as $$
begin
  return null;
end $$;
revoke execute on function public.egitim_bolum_arsiv_engeli(uuid) from public, anon, authenticated;
grant execute on function public.egitim_bolum_arsiv_engeli(uuid) to service_role;
create function public.egitim_program_arsiv_engeli(p_program uuid) returns text
language plpgsql security definer set search_path = public as $$
begin
  return null;
end $$;
revoke execute on function public.egitim_program_arsiv_engeli(uuid) from public, anon, authenticated;
grant execute on function public.egitim_program_arsiv_engeli(uuid) to service_role;

-- Bölümü, alt bölümlerini ve sorularını arşivler (silmez: ilerleme kayıtları bozulmasın); taslağı silinir.
-- Önce kanca sorulur: engel varsa hiçbir şey değişmez ve kancanın metni hata olarak döner.
create function public.egitim_bolum_arsivle(p_section uuid) returns void
language plpgsql security definer set search_path = public as $$
declare sec egitim_sections%rowtype; msg text;
begin
  if not wiki_is_editor() then
    raise exception 'Bu işlem için yetkiniz yok.' using errcode = '42501';
  end if;
  select * into sec from egitim_sections where id = p_section for update;
  if not found then
    raise exception 'Bölüm bulunamadı.';
  end if;
  if sec.archived_at is not null then
    raise exception 'Bölüm zaten arşivde.';
  end if;
  msg := egitim_bolum_arsiv_engeli(p_section);
  if msg is not null then
    raise exception '%', msg;
  end if;
  update egitim_questions set archived_at = now()
    where archived_at is null and subsection_id in (select id from egitim_subsections where section_id = p_section);
  update egitim_subsections set archived_at = now() where section_id = p_section and archived_at is null;
  delete from egitim_drafts where section_id = p_section;
  update egitim_sections set archived_at = now() where id = p_section;
end $$;
revoke execute on function public.egitim_bolum_arsivle(uuid) from public, anon;
grant execute on function public.egitim_bolum_arsivle(uuid) to authenticated, service_role;

-- Programı ve tüm bölümlerini (alt bölüm, soru, taslak dahil) arşivler; pozisyonun yeni program kurmasına yer açar.
create function public.egitim_program_arsivle(p_program uuid) returns void
language plpgsql security definer set search_path = public as $$
declare pg egitim_programs%rowtype; msg text;
begin
  if not wiki_is_editor() then
    raise exception 'Bu işlem için yetkiniz yok.' using errcode = '42501';
  end if;
  select * into pg from egitim_programs where id = p_program for update;
  if not found then
    raise exception 'Program bulunamadı.';
  end if;
  if pg.archived_at is not null then
    raise exception 'Program zaten arşivde.';
  end if;
  msg := egitim_program_arsiv_engeli(p_program);
  if msg is not null then
    raise exception '%', msg;
  end if;
  update egitim_questions set archived_at = now()
    where archived_at is null and subsection_id in
      (select ss.id from egitim_subsections ss join egitim_sections s on s.id = ss.section_id where s.program_id = p_program);
  update egitim_subsections set archived_at = now()
    where archived_at is null and section_id in (select id from egitim_sections where program_id = p_program);
  delete from egitim_drafts where section_id in (select id from egitim_sections where program_id = p_program);
  update egitim_sections set archived_at = now() where program_id = p_program and archived_at is null;
  update egitim_programs set archived_at = now() where id = p_program;
end $$;
revoke execute on function public.egitim_program_arsivle(uuid) from public, anon;
grant execute on function public.egitim_program_arsivle(uuid) to authenticated, service_role;

-- Düzenleme için taslağı hazırlar: varsa onun updated_at damgasını döner (iyimser kilit için); yoksa canlı bölümün arşivlenmemiş
-- alt bölüm ve sorularından (sıra korunur) taslağı kurar ve damgasını döner. Arşivli bölüm için hata.
create function public.egitim_taslak_ac(p_section uuid) returns timestamptz
language plpgsql security definer set search_path = public as $$
declare sec egitim_sections%rowtype; d timestamptz; b jsonb;
begin
  if not wiki_is_editor() then
    raise exception 'Bu işlem için yetkiniz yok.' using errcode = '42501';
  end if;
  select * into sec from egitim_sections where id = p_section for update;
  if not found then
    raise exception 'Bölüm bulunamadı.';
  end if;
  if sec.archived_at is not null then
    raise exception 'Arşivdeki bölümün taslağı açılamaz.';
  end if;
  select updated_at into d from egitim_drafts where section_id = p_section;
  if found then
    return d;
  end if;
  b := jsonb_build_object('title', sec.title, 'target_days', sec.target_days, 'test_size', sec.test_size, 'subsections', coalesce((
    select jsonb_agg(jsonb_build_object('id', ss.id, 'title', ss.title, 'blocks', ss.blocks, 'questions', coalesce((
        select jsonb_agg(jsonb_build_object('id', q.id, 'text', q.body, 'options', q.options, 'correct', q.correct_option,
                                            'test_only', q.test_only) order by q.sort_order, q.id)
        from egitim_questions q where q.subsection_id = ss.id and q.archived_at is null), '[]'::jsonb))
      order by ss.sort_order, ss.id)
    from egitim_subsections ss where ss.section_id = p_section and ss.archived_at is null), '[]'::jsonb));
  insert into egitim_drafts (section_id, body) values (p_section, b) returning updated_at into d;
  return d;
end $$;
revoke execute on function public.egitim_taslak_ac(uuid) from public, anon;
grant execute on function public.egitim_taslak_ac(uuid) to authenticated, service_role;

-- ===== Yayın =====
-- Yayın sonrası iç kancası: ilk yayında ve her yayında çağrılır; p_new_subsections, bu yayınla CANLIYA GİREN alt bölümlerdir
-- (yeni eklenenler ve arşivden geri gelenler). v70'te hiçbir şey yapmaz; v71 gövdeyi değiştirir (devam eden atamalarda "sonradan
-- eklenen alt bölüm" işaretleri, sonraki bölümü bekleyen atamaların açılması). Tarayıcı rollerine KAPALI.
create function public.egitim_yayin_sonrasi(p_section uuid, p_new_subsections uuid[]) returns void
language plpgsql security definer set search_path = public as $$
begin
  null;
end $$;
revoke execute on function public.egitim_yayin_sonrasi(uuid, uuid[]) from public, anon, authenticated;
grant execute on function public.egitim_yayin_sonrasi(uuid, uuid[]) to service_role;

-- Bölüm taslağını yayınlar (wiki_publish gibi): beklenen damga taslağın updated_at değerinden farklıysa taslak başka biri tarafından
-- değişmiştir, yayınlanmaz. Bölüm ve taslak satırı kilitlenir; iki yönetici aynı anda yayınlayamaz.
-- Eksiksizlik denetimi tüm eksikleri toplayıp tek iletide söyler (aynı kurallar lib/egitim/taslak.js yayinHatalari içinde de var).
-- Kimliğe göre ekler veya günceller (kimlik korunur, sıra konuma göre, arşiv kalkar); taslakta olmayan canlı alt bölüm ve sorular
-- silinmez, archived_at ile kapanır (ilerleme kayıtları bozulmasın). Bir soru bölüm içinde alt bölüm değiştirebilir.
create function public.egitim_yayinla(p_section uuid, p_expected_updated_at timestamptz) returns void
language plpgsql security definer set search_path = public as $$
declare
  sec egitim_sections%rowtype; d egitim_drafts%rowtype; b jsonb;
  s jsonb; q jsonb; o jsonb; si int; qi int; so int;
  errs text[] := '{}'; pool int := 0; n int; req int; tsize int; opts jsonb;
  seen_sub uuid[] := '{}'; seen_q uuid[] := '{}'; prior_live uuid[]; newsubs uuid[];
begin
  if not wiki_is_editor() then
    raise exception 'Bu işlem için yetkiniz yok.' using errcode = '42501';
  end if;
  select * into sec from egitim_sections where id = p_section for update;
  if not found then
    raise exception 'Bölüm bulunamadı.';
  end if;
  if sec.archived_at is not null then
    raise exception 'Arşivdeki bölüm yayınlanamaz.';
  end if;
  select * into d from egitim_drafts where section_id = p_section for update;
  if not found then
    raise exception 'Taslak bulunamadı.';
  end if;
  if d.updated_at is distinct from p_expected_updated_at then
    raise exception 'Taslak değişmiş; sayfayı yenileyin.';
  end if;
  b := d.body;
  tsize := (b ->> 'test_size')::int;

  -- ----- Eksiksizlik denetimi (tüm eksikler toplanır) -----
  if char_length(btrim(b ->> 'title')) = 0 then
    errs := errs || 'Bölüm başlığı boş.'::text;
  end if;
  if jsonb_array_length(b -> 'subsections') = 0 then
    errs := errs || 'En az bir alt bölüm gerekli.'::text;
  end if;
  for s, si in select value, ordinality from jsonb_array_elements(b -> 'subsections') with ordinality loop
    seen_sub := seen_sub || (s ->> 'id')::uuid;
    if char_length(btrim(s ->> 'title')) = 0 then
      errs := errs || format('Alt bölüm %s: başlık boş.', si);
    end if;
    if not exists (select 1 from jsonb_array_elements(s -> 'blocks') e where e ->> 'type' in ('text', 'steps')) then
      errs := errs || format('Alt bölüm %s: dersin en az bir metin veya adımlar bloğu olmalı.', si);
    end if;
    select count(*) into n from jsonb_array_elements(s -> 'questions') qq where (qq ->> 'test_only')::boolean = false;
    if n < 3 or n > 5 then
      errs := errs || format('Alt bölüm %s: yalnızca testte olmayan soru sayısı 3 ile 5 arasında olmalı (şimdi %s).', si, n);
    end if;
    pool := pool + jsonb_array_length(s -> 'questions');
    for q, qi in select value, ordinality from jsonb_array_elements(s -> 'questions') with ordinality loop
      seen_q := seen_q || (q ->> 'id')::uuid;
      if char_length(btrim(q ->> 'text')) = 0 then
        errs := errs || format('Alt bölüm %s, soru %s: soru metni boş.', si, qi);
      end if;
      n := jsonb_array_length(q -> 'options');
      if n < 2 or n > 5 then
        errs := errs || format('Alt bölüm %s, soru %s: seçenek sayısı 2 ile 5 arasında olmalı (şimdi %s).', si, qi, n);
      end if;
      if exists (select 1 from jsonb_array_elements(q -> 'options') oo where char_length(btrim(oo ->> 'text')) = 0) then
        errs := errs || format('Alt bölüm %s, soru %s: seçenek metni boş.', si, qi);
      end if;
      if n > (select count(distinct btrim(oo ->> 'text')) from jsonb_array_elements(q -> 'options') oo) then
        errs := errs || format('Alt bölüm %s, soru %s: seçenek metinleri tekrarlı.', si, qi);
      end if;
      if n > (select count(distinct oo ->> 'id') from jsonb_array_elements(q -> 'options') oo) then
        errs := errs || format('Alt bölüm %s, soru %s: seçenek kimlikleri tekrarlı.', si, qi);
      end if;
      if q ->> 'correct' is null
         or not exists (select 1 from jsonb_array_elements(q -> 'options') oo where oo ->> 'id' = q ->> 'correct') then
        errs := errs || format('Alt bölüm %s, soru %s: doğru seçenek seçilmemiş veya seçenekler arasında yok.', si, qi);
      end if;
    end loop;
  end loop;
  if cardinality(seen_sub) > (select count(distinct x) from unnest(seen_sub) x)
     or cardinality(seen_q) > (select count(distinct x) from unnest(seen_q) x) then
    errs := errs || 'Kimlikler tekrarlı (alt bölüm veya soru).'::text;
  end if;
  if pool < tsize then
    errs := errs || format('Soru havuzu (%s) test soru sayısından (%s) az; en az %s soru gerekli.', pool, tsize, tsize);
  end if;
  if exists (select 1 from egitim_subsections ss where ss.id = any(seen_sub) and ss.section_id <> p_section) then
    errs := errs || 'Bir alt bölüm kimliği başka bir bölümde kullanılıyor.'::text;
  end if;
  if exists (select 1 from egitim_questions eq join egitim_subsections ss on ss.id = eq.subsection_id
             where eq.id = any(seen_q) and ss.section_id <> p_section) then
    errs := errs || 'Bir soru kimliği başka bir bölümde kullanılıyor.'::text;
  end if;
  if cardinality(errs) > 0 then
    raise exception 'Yayınlanamadı:%', E'\n' || array_to_string(errs, E'\n');
  end if;

  -- ----- Yazma -----
  prior_live := array(select id from egitim_subsections where section_id = p_section and archived_at is null);
  update egitim_sections set title = btrim(b ->> 'title'), target_days = (b ->> 'target_days')::int, test_size = tsize,
    published_at = coalesce(published_at, now()) where id = p_section;
  for s, si in select value, ordinality from jsonb_array_elements(b -> 'subsections') with ordinality loop
    insert into egitim_subsections (id, section_id, title, sort_order, blocks)
      values ((s ->> 'id')::uuid, p_section, btrim(s ->> 'title'), si, s -> 'blocks')
      on conflict (id) do update set title = excluded.title, sort_order = excluded.sort_order,
        blocks = excluded.blocks, archived_at = null;
    for q, qi in select value, ordinality from jsonb_array_elements(s -> 'questions') with ordinality loop
      opts := (select jsonb_agg(jsonb_build_object('id', oo ->> 'id', 'text', btrim(oo ->> 'text')) order by ord)
               from jsonb_array_elements(q -> 'options') with ordinality as t(oo, ord));
      insert into egitim_questions (id, subsection_id, body, options, correct_option, test_only, sort_order)
        values ((q ->> 'id')::uuid, (s ->> 'id')::uuid, btrim(q ->> 'text'), opts, q ->> 'correct', (q ->> 'test_only')::boolean, qi)
        on conflict (id) do update set subsection_id = excluded.subsection_id, body = excluded.body, options = excluded.options,
          correct_option = excluded.correct_option, test_only = excluded.test_only, sort_order = excluded.sort_order, archived_at = null;
    end loop;
  end loop;
  -- Taslakta olmayanlar archived_at ile kapanır (silinmez)
  update egitim_questions set archived_at = now()
    where archived_at is null and id <> all(seen_q)
      and subsection_id in (select id from egitim_subsections where section_id = p_section);
  update egitim_subsections set archived_at = now()
    where archived_at is null and section_id = p_section and id <> all(seen_sub);
  newsubs := array(select x from unnest(seen_sub) x where x <> all(prior_live));
  delete from egitim_drafts where id = d.id;
  perform egitim_yayin_sonrasi(p_section, newsubs);
end $$;
revoke execute on function public.egitim_yayinla(uuid, timestamptz) from public, anon;
grant execute on function public.egitim_yayinla(uuid, timestamptz) to authenticated, service_role;

-- ===== Program kopyalama =====
-- Bir pozisyonun YAYINLANMIŞ içeriğini (arşivsiz bölüm, alt bölüm ve sorular; açık taslaklar değil) başka pozisyonun taslaklarına kopyalar.
-- Kopya yeni kimliklidir (kaynakla bağ kalmaz), yayınlanmamıştır (personele görünmez) ve her bölüm için bir taslak olarak gelir.
-- Fotoğraflar kopyalanmaz: aynı dosya yolu paylaşılır (ilk sürümde fotoğraf silme yok, yol kopmaz).
-- Hedefte program yoksa kurulur; varsa ve arşivlenmemiş bölümü bulunuyorsa hata verir (üzerine yazma yok). Hedef program adı boş açılır.
create function public.egitim_program_kopyala(p_from_group text, p_to_group text) returns uuid
language plpgsql security definer set search_path = public as $$
declare src egitim_programs%rowtype; dst egitim_programs%rowtype; r egitim_sections%rowtype; sid uuid; so int := 0; b jsonb;
begin
  if not wiki_is_editor() then
    raise exception 'Bu işlem için yetkiniz yok.' using errcode = '42501';
  end if;
  if p_from_group is null or p_to_group is null then
    raise exception 'Kaynak ve hedef pozisyon seçilmeli.';
  end if;
  if p_from_group = p_to_group then
    raise exception 'Kaynak ve hedef pozisyon aynı olamaz.';
  end if;
  if p_to_group not in ('supervisor','shift_leader','receptionist','santralist','rezidans','bellboy','bellcaptain','buggy') then
    raise exception 'Bu pozisyon için eğitim programı oluşturulamaz.';
  end if;
  select * into src from egitim_programs where user_group = p_from_group and archived_at is null;
  if not found then
    raise exception 'Kaynak pozisyonun eğitim programı yok.';
  end if;
  if not exists (select 1 from egitim_sections where program_id = src.id and archived_at is null and published_at is not null) then
    raise exception 'Kaynak programda yayınlanmış bölüm yok.';
  end if;
  select * into dst from egitim_programs where user_group = p_to_group and archived_at is null for update;
  if found then
    if exists (select 1 from egitim_sections where program_id = dst.id and archived_at is null) then
      raise exception 'Hedef pozisyonun dolu bir programı var; üzerine yazılmaz.';
    end if;
  else
    insert into egitim_programs (user_group) values (p_to_group) returning * into dst;
  end if;
  for r in select * from egitim_sections
           where program_id = src.id and archived_at is null and published_at is not null order by sort_order, id loop
    so := so + 1;
    b := jsonb_build_object('title', r.title, 'target_days', r.target_days, 'test_size', r.test_size, 'subsections', coalesce((
      select jsonb_agg(jsonb_build_object('id', gen_random_uuid(), 'title', ss.title, 'blocks', ss.blocks, 'questions', coalesce((
          select jsonb_agg(jsonb_build_object('id', gen_random_uuid(), 'text', q.body, 'options', q.options, 'correct', q.correct_option,
                                              'test_only', q.test_only) order by q.sort_order, q.id)
          from egitim_questions q where q.subsection_id = ss.id and q.archived_at is null), '[]'::jsonb))
        order by ss.sort_order, ss.id)
      from egitim_subsections ss where ss.section_id = r.id and ss.archived_at is null), '[]'::jsonb));
    insert into egitim_sections (program_id, title, sort_order, target_days, test_size)
      values (dst.id, r.title, so, r.target_days, r.test_size) returning id into sid;
    insert into egitim_drafts (section_id, body) values (sid, b);
  end loop;
  return dst.id;
end $$;
revoke execute on function public.egitim_program_kopyala(text, text) from public, anon;
grant execute on function public.egitim_program_kopyala(text, text) to authenticated, service_role;

-- ===== Fotoğraf deposu =====
-- egitim-foto: özel, en çok 2 MB, yalnızca JPEG (tarayıcı yüklemeden önce sıkıştırır: lib/image.js). wiki-foto ile aynı mantık;
-- her politika bucket_id'yi açıkça süzer, başka depoları (wiki-foto dahil) etkilemez.
-- 1. aşamada yalnızca Yönetici ve Manager okur, yükler ve siler; personel okuma politikası v71'de gelir (kendi açık bölümündeki ders fotoğrafları).
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('egitim-foto', 'egitim-foto', false, 2097152, array['image/jpeg'])
on conflict (id) do nothing;

create policy "egitim_foto_okuma" on storage.objects for select to authenticated
  using (bucket_id = 'egitim-foto' and public.wiki_is_editor());
create policy "egitim_foto_ekle" on storage.objects for insert to authenticated
  with check (bucket_id = 'egitim-foto' and public.wiki_is_editor());
create policy "egitim_foto_sil" on storage.objects for delete to authenticated
  using (bucket_id = 'egitim-foto' and public.wiki_is_editor());

-- ===== v70: güvenlik sertleştirme (migration_v70.sql ile aynı) =====
-- ===== v71: güvenlik sertleştirme (G1, G2, G5, G10).
-- UYGULAMA SIRASI: önce bu SQL, sonra kod. Kod bu SQL çalışmadan da açılır (eski sayaca döner).

-- G1: PIN denemesi sayımı ve kaydı tek kilit altında. Dönen: eklenen kayıtların id'leri; sınır dolmuşsa null.
create or replace function pin_attempt(p_keys text[], p_limits int[]) returns bigint[]
language plpgsql security definer set search_path = public as $$
declare k text; ids bigint[] := '{}'; new_id bigint; i int;
begin
  -- kilitler her zaman aynı sırada alınır (kilitlenme olmasın)
  for k in select x from unnest(p_keys) x order by x loop
    perform pg_advisory_xact_lock(hashtext('pin:' || k));
  end loop;
  for i in 1 .. array_length(p_keys, 1) loop
    if (select count(*) from login_attempts where key = p_keys[i] and at >= clock_timestamp() - interval '15 minutes') >= p_limits[i] then
      return null;
    end if;
  end loop;
  foreach k in array p_keys loop
    insert into login_attempts (key, at) values (k, clock_timestamp()) returning id into new_id;
    ids := ids || new_id;
  end loop;
  return ids;
end $$;
revoke execute on function pin_attempt(text[], int[]) from public, anon, authenticated;
grant execute on function pin_attempt(text[], int[]) to service_role;

-- G2: tamamlanmış kasa devrini yalnızca yönetici ve süpervizör değiştirebilir
drop policy if exists cash_write on cash_handovers;
create policy cash_write on cash_handovers for insert to authenticated with check (
  my_role() is not null
  and exists (select 1 from tasks t where t.id = cash_handovers.task_id and t.kind = 'cash_handover'
    and (my_role() in ('admin','supervisor') or (t.status <> 'done' and (giver = auth.uid() or receiver = auth.uid())))));
drop policy if exists cash_edit on cash_handovers;
create policy cash_edit on cash_handovers for update to authenticated
  using (my_role() in ('admin','supervisor') or ((giver = auth.uid() or receiver = auth.uid())
    and exists (select 1 from tasks t where t.id = cash_handovers.task_id and t.status <> 'done')))
  with check (my_role() in ('admin','supervisor') or ((giver = auth.uid() or receiver = auth.uid())
    and exists (select 1 from tasks t where t.id = cash_handovers.task_id and t.status <> 'done')));

-- G2: kasa raporu yolu artık denetim kaydına girer ('report_path' atlanan alanlardan çıkarıldı)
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
  lbl := coalesce(src ->> 'title', src ->> 'name', src ->> 'label', src ->> 'full_name');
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

-- G5: oluşturma ve iptal damgaları sunucuda doldurulur (tarayıcıdan gelen değere güvenilmez)
create or replace function stamp_task_meta() returns trigger language plpgsql set search_path = public as $$
begin
  if auth.uid() is null then return new; end if;            -- cron / sunucu işleri
  if tg_op = 'INSERT' then
    if pg_trigger_depth() = 1 and new.created_by is not null then new.created_by := auth.uid(); end if;
    new.created_at := now();
    if new.status = 'cancelled' then new.cancelled_by := auth.uid(); new.cancelled_at := now();
    else new.cancelled_by := null; new.cancelled_at := null; end if;
    return new;
  end if;
  new.created_at := old.created_at;
  -- profil silinirken created_by / cancelled_by boşaltılabilir
  if new.created_by is not null then new.created_by := old.created_by; end if;
  if new.status <> 'cancelled' then new.cancelled_by := null; new.cancelled_at := null;
  elsif old.status is distinct from 'cancelled' then new.cancelled_by := auth.uid(); new.cancelled_at := now();
  else
    if new.cancelled_by is not null then new.cancelled_by := old.cancelled_by; end if;
    new.cancelled_at := old.cancelled_at;
  end if;
  return new;
end $$;
revoke execute on function stamp_task_meta() from public, anon, authenticated;
drop trigger if exists tasks_stamp_meta on tasks;      -- ad sırası: tasks_stamp'ten sonra çalışır
create trigger tasks_stamp_meta before insert or update on tasks for each row execute function stamp_task_meta();

-- G5: eksik bilgi oturumunda oluşturan, tarih ve liste sonradan değiştirilemez
create or replace function guard_eb_session() returns trigger language plpgsql set search_path = public as $$
begin
  if auth.uid() is not null then
    new.created_at := old.created_at; new.kontrol_tarihi := old.kontrol_tarihi; new.items := old.items;
    if new.created_by is not null then new.created_by := old.created_by; end if;
  end if;
  return new;
end $$;
revoke execute on function guard_eb_session() from public, anon, authenticated;
drop trigger if exists eb_sessions_guard on eb_sessions;
create trigger eb_sessions_guard before update on eb_sessions for each row execute function guard_eb_session();

-- G10: REST üzerinden kullanılmayan tablo yetkileri geri alınır
revoke truncate, trigger, references on all tables in schema public from anon, authenticated;
alter default privileges in schema public revoke truncate, trigger, references on tables from anon, authenticated;

-- G10: search_path'i sabit olmayan fonksiyonlar sabitlenir (Kort fonksiyonlarına dokunulmaz)
do $$
declare f record;
begin
  for f in
    select p.oid::regprocedure as sig from pg_proc p
    join pg_namespace n on n.oid = p.pronamespace
    where n.nspname = 'public' and p.prokind = 'f' and p.proconfig is null and p.proname not like 'court%'
      and not exists (select 1 from pg_depend d where d.objid = p.oid and d.deptype = 'e')
  loop
    execute format('alter function %s set search_path = public', f.sig);
  end loop;
end $$;

-- ===== v72: performans. Uygulama bu dosya çalıştırılmadan da çalışır. Sıra: v71'den sonra. Tekrar çalıştırmak zararsızdır.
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

-- task_categories: canlıda olup depoda kaydı olmayan tablo (M1). Uygulama kullanmıyor; canlı yapıdan alındı.
create table if not exists public.task_categories (
  id uuid primary key default gen_random_uuid(),
  code text not null unique,
  name text not null unique,
  sort int not null default 0,
  active boolean not null default true,
  created_at timestamptz not null default now()
);
alter table public.task_categories enable row level security;
drop policy if exists task_categories_read on public.task_categories;
create policy task_categories_read on public.task_categories for select to authenticated using (true);
grant select on public.task_categories to authenticated;

-- ===== v73: onay kuralı, otomatik atama, Trace / Takip =====
-- 1) Onay
create or replace function public.onay_karar(p_tur text, p_id uuid, p_onay boolean, p_not text default '') returns void
language plpgsql security definer set search_path = public as $$
declare v_status text; v_who uuid[]; v_me int;
begin
  if my_role() is null or not has_perm('checkin','view') then raise exception 'Bu işlem için yetkiniz yok.'; end if;
  if p_tur = 'kayit' then
    select status, array[created_by, submitted_by] into v_status, v_who from kb_sessions where id = p_id for update;
    v_who := v_who || array(select distinct created_by from kb_entries where session_id = p_id);
  elsif p_tur = 'eksik' then
    select status, array[created_by, submitted_by] into v_status, v_who from eb_sessions where id = p_id for update;
    v_who := v_who || array(select distinct updated_by from eb_entries where session_id = p_id and updated_by is not null);
  elsif p_tur = 'voucher' then
    select status, array[created_by, submitted_by] into v_status, v_who from checkin_reports where id = p_id for update;
  end if;
  if v_status is distinct from 'bekliyor' then raise exception 'Bu kayıt onay beklemiyor.'; end if;
  v_me := onay_sira(auth.uid());
  -- v73: Shift Leader, Süpervizör, Manager, Yönetici onaylar; kendi kontrolünü yalnızca Yönetici onaylayabilir
  if v_me < 2 then raise exception 'Bu raporu yalnızca Shift Leader, Süpervizör, Manager veya Yönetici onaylayabilir.'; end if;
  if auth.uid() = any(v_who) and not exists (select 1 from profiles where id = auth.uid() and user_group = 'admin') then
    raise exception 'Kendi kontrolünüzü onaylayamazsınız.'; end if;
  if not p_onay and btrim(coalesce(p_not,'')) = '' then raise exception 'Geri gönderme sebebini yazın.'; end if;
  if p_tur = 'kayit' then
    update kb_sessions set status = case when p_onay then 'onaylandi' else 'geri' end,
      decided_by = auth.uid(), decided_at = now(), durum_notu = btrim(coalesce(p_not,'')) where id = p_id;
  elsif p_tur = 'eksik' then
    -- Geri gönderilen oturumda eski doğrulama silinir; düzeltmeden sonra güncel rapor yeniden yüklenir
    update eb_sessions set status = case when p_onay then 'onaylandi' else 'geri' end, guncel = case when p_onay then guncel else null end,
      decided_by = auth.uid(), decided_at = now(), durum_notu = btrim(coalesce(p_not,'')) where id = p_id;
  else
    update checkin_reports set status = case when p_onay then 'onaylandi' else 'geri' end,
      decided_by = auth.uid(), decided_at = now(), durum_notu = btrim(coalesce(p_not,'')) where id = p_id;
  end if;
end $$;

-- 2) Otomatik atama: Yönetici havuza girmez (Manager ve diğerleri aynı)
create or replace function apply_plan_assignments(p_from date default null, p_to date default null) returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  cfg assign_settings%rowtype;
  v_now timestamp := now() at time zone 'Europe/Nicosia';
  v_day date; pool jsonb; work jsonb; loads jsonb; tgt jsonb;
  r record; v_pick uuid; v_new uuid; v_key text; v_uid text;
  n_days int := 0; n_tasks int := 0; n_items int := 0; n_kept int := 0; n_cleared int := 0; n_none int := 0;
begin
  if auth.uid() is not null and coalesce(my_role(), '') not in ('admin', 'supervisor') then
    raise exception 'Bu işlem için yetkiniz yok.';
  end if;
  select * into cfg from assign_settings where id = 1;
  if not found or not cfg.enabled then return jsonb_build_object('enabled', false); end if;

  p_from := coalesce(p_from, ((v_now - interval '8 hours'))::date);
  p_to := coalesce(p_to, v_now::date);
  if p_to < p_from or p_to - p_from > 14 then raise exception 'Tarih aralığı geçersiz.'; end if;

  perform pg_advisory_xact_lock(hashtext('apply_plan_assignments'));
  perform set_config('app.auto_assign', '1', true);

  for v_day in select g::date from generate_series(p_from::timestamp, p_to::timestamp, interval '1 day') g loop
    n_days := n_days + 1;

    -- 1) O gün çalışan kişiler ve en çok örtüştükleri vardiya
    select coalesce(jsonb_agg(jsonb_build_object('uid', pk.uid, 'shift', pk.shift, 'grp', pk.grp, 'role', pk.role, 'ord', pk.sort_order, 's_at', pk.s_at)), '[]'::jsonb)
      into pool
    from (
      select distinct on (ov.staff_id) ov.staff_id, ov.uid, ov.sort_order, ov.role, ov.grp, ov.shift, ov.s_at
      from (
        select iv.staff_id, iv.uid, iv.sort_order, iv.role, iv.grp, iv.s_at, w.code as shift,
               extract(epoch from least(iv.e_at, (v_day + w.end_offset) + w.end_time)
                                - greatest(iv.s_at, (v_day + w.start_offset) + w.start_time)) as secs
        from (
          select s.id as staff_id, s.profile_id as uid, s.sort_order, pr.role,
                 pr.user_group as grp,
                 (v_day + a.start_offset) + a.start_time as s_at,
                 (v_day + b.end_offset) + b.end_time as e_at
          from staff_plan sp
          join staff s on s.id = sp.staff_id and s.active and s.profile_id is not null and s.department = any (cfg.departments)
          join profiles pr on pr.id = s.profile_id and pr.active and pr.user_group is distinct from 'admin'   -- v73: Yöneticiye görev atanmaz
          join shift_types a on a.code = sp.start_code
          join shift_types b on b.code = sp.end_code
          where sp.plan_date = v_day and sp.absence_code is null
            and not exists (select 1 from leave_requests lr   -- v67: onaylı izinli kişi havuza girmez (plan satırı yazılmaz)
                            where lr.status = 'approved' and v_day between lr.date_from and lr.date_to
                              and (lr.staff_id = s.id or (lr.staff_id is null and lr.user_id = s.profile_id)))
        ) iv
        cross join shift_types w
        where w.code in ('A', 'B', 'C')
      ) ov
      where ov.secs > 0
      order by ov.staff_id, ov.secs desc, ov.shift
    ) pk;

    -- 2) İşlenecek görevler ve maddeler (zor olandan kolaya, süreye göre sıralı)
    select coalesce(jsonb_agg(to_jsonb(z) order by z.ord), '[]'::jsonb)
      into work
    from (
      select w.*, (row_number() over (order by coalesce(cardinality(w.grps), 99), w.due_at nulls last, w.title, w.kind, w.sort, w.id))::int as ord
      from (
        select 't' as kind, x.id, x.shift, x.allowed_groups as grps, coalesce(k.mgr_only, false) as mgr_only,
               coalesce(k.name ~ '^\s*[iİ][lL][eE][tT][iİ][sşSŞ][iİ][mM]', false) as contact,
               x.assignee, x.auto_assigned as auto, x.due_at, x.title, 0 as sort
        from tasks x
        join shift_types sh on sh.code = x.shift
        left join categories k on k.id = x.category_id
        where x.due_date = v_day and x.status = 'open' and x.template_id is not null and x.group_id is null
          and (v_day + sh.end_offset) + sh.end_time > v_now
        union all
        select 'i', i.id, x.shift, x.allowed_groups, coalesce(k.mgr_only, false), coalesce(k.name ~ '^\s*[iİ][lL][eE][tT][iİ][sşSŞ][iİ][mM]', false), i.assignee, i.auto_assigned, x.due_at, x.title, i.sort
        from task_items i
        join tasks x on x.id = i.task_id
        join shift_types sh on sh.code = x.shift
        left join categories k on k.id = x.category_id
        where x.due_date = v_day and x.status = 'open' and x.template_id is not null and x.group_id is null
          and not i.done and (v_day + sh.end_offset) + sh.end_time > v_now
      ) w
    ) z;

    -- 3) O günkü mevcut yük: iptal edilmemiş tüm atanmış görevler ve maddeler (elle atananlar ve tamamlananlar dahil)
    select coalesce(jsonb_object_agg(l.uid::text, l.n), '{}'::jsonb)
      into loads
    from (
      select u.uid, count(*) as n
      from (
        select x.assignee as uid from tasks x
        where x.due_date = v_day and x.status <> 'cancelled' and x.assignee is not null
        union all
        select i.assignee from task_items i join tasks x on x.id = i.task_id
        where x.due_date = v_day and x.status <> 'cancelled' and i.assignee is not null
      ) u
      group by u.uid
    ) l;

    tgt := '{}'::jsonb;

    -- 4) Sistemin önceki ataması hâlâ geçerliyse kalır; geçersizse yük düşer ve yeniden seçilecek
    for r in select q.kind, q.id, q.shift, q.grps, q.mgr_only, q.contact, q.assignee, q.due_at
             from jsonb_to_recordset(work) as q(kind text, id uuid, shift text, grps text[], mgr_only boolean, contact boolean, assignee uuid, auto boolean, due_at timestamptz)
             where q.auto and q.assignee is not null loop
      if exists (select 1 from jsonb_to_recordset(pool) as c(uid uuid, shift text, grp text, role text, ord int, s_at timestamp)
                 where c.uid = r.assignee and c.shift = r.shift and group_ok(c.grp, c.role, r.grps) and not (r.mgr_only and c.role = 'receptionist')
                 and not (r.contact and c.grp in ('supervisor', 'manager', 'admin'))   -- v68: İletişim görevi yönetime atanmaz
                 and (r.due_at is null or (c.s_at at time zone 'Europe/Nicosia') < r.due_at)) then
        tgt := tgt || jsonb_build_object(r.kind || ':' || r.id::text, r.assignee);
      else
        v_uid := r.assignee::text;
        loads := jsonb_set(loads, array[v_uid], to_jsonb(greatest(coalesce((loads ->> v_uid)::int, 0) - 1, 0)), true);
      end if;
    end loop;

    -- 5) Atanmamış (ya da yeniden seçilecek) her satır için en az yüklü uygun kişi
    for r in select q.kind, q.id, q.shift, q.grps, q.mgr_only, q.contact, q.due_at
             from jsonb_to_recordset(work) as q(kind text, id uuid, shift text, grps text[], mgr_only boolean, contact boolean, assignee uuid, auto boolean, ord int, due_at timestamptz)
             where (q.assignee is null or q.auto)
             order by q.ord loop
      v_key := r.kind || ':' || r.id::text;
      if tgt ? v_key then continue; end if;
      v_pick := null;
      select c.uid into v_pick
      from jsonb_to_recordset(pool) as c(uid uuid, shift text, grp text, role text, ord int, s_at timestamp)
      where c.shift = r.shift and group_ok(c.grp, c.role, r.grps) and not (r.mgr_only and c.role = 'receptionist')
        and not (r.contact and c.grp in ('supervisor', 'manager', 'admin'))   -- v68
        and (r.due_at is null or (c.s_at at time zone 'Europe/Nicosia') < r.due_at)
      order by coalesce((loads ->> c.uid::text)::int, 0), c.ord, c.uid
      limit 1;
      tgt := tgt || jsonb_build_object(v_key, v_pick);
      if v_pick is not null then
        v_uid := v_pick::text;
        loads := jsonb_set(loads, array[v_uid], to_jsonb(coalesce((loads ->> v_uid)::int, 0) + 1), true);
      end if;
    end loop;

    -- 6) Yalnızca değişenler yazılır
    for r in select q.kind, q.id, q.assignee, q.auto
             from jsonb_to_recordset(work) as q(kind text, id uuid, assignee uuid, auto boolean)
             where tgt ? (q.kind || ':' || q.id::text) loop
      v_new := (tgt ->> (r.kind || ':' || r.id::text))::uuid;
      if v_new is null then
        if r.auto then
          if r.kind = 't' then update tasks set assignee = null, auto_assigned = false where id = r.id;
          else update task_items set assignee = null, auto_assigned = false where id = r.id; end if;
          n_cleared := n_cleared + 1;
        else
          n_none := n_none + 1;
        end if;
      elsif r.auto and r.assignee = v_new then
        n_kept := n_kept + 1;
      else
        if r.kind = 't' then
          update tasks set assignee = v_new, auto_assigned = true where id = r.id;
          n_tasks := n_tasks + 1;
        else
          update task_items set assignee = v_new, auto_assigned = true where id = r.id;
          n_items := n_items + 1;
        end if;
      end if;
    end loop;
  end loop;

  perform set_config('app.auto_assign', '', true);
  return jsonb_build_object('enabled', true, 'days', n_days, 'tasks', n_tasks, 'items', n_items,
                            'kept', n_kept, 'cleared', n_cleared, 'unassigned', n_none);
end $$;

-- 3) Trace / Takip: kişiye atanmaz, bitiş saati yok, departmanı audience alanında tek değer
insert into public.categories (name) values ('Trace') on conflict (name) do nothing;
alter table public.tasks add column if not exists start_at timestamptz;

create or replace function public.trace_kategori() returns int language sql stable security definer set search_path = public as $$
  select id from categories where name = 'Trace' $$;
revoke execute on function public.trace_kategori() from public, anon;
grant execute on function public.trace_kategori() to authenticated, service_role;

create or replace function public.guard_trace() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if new.category_id is distinct from trace_kategori() then
    if tg_op = 'UPDATE' and old.category_id = trace_kategori() then raise exception 'Takip kaydının kategorisi değiştirilemez.'; end if;
    return new;
  end if;
  if new.assignee is not null then raise exception 'Takip kaydı kişiye atanmaz.'; end if;
  if new.due_at is not null then raise exception 'Takip kaydının bitiş saati olmaz.'; end if;
  if new.template_id is not null or new.group_id is not null or new.kind <> 'normal' then
    raise exception 'Takip kaydı tekrarlayan, grup veya kasa görevi olamaz.'; end if;
  if coalesce(cardinality(new.audience), 0) <> 1 then raise exception 'Takip kaydı için tek departman seçin.'; end if;
  if auth.uid() is not null and coalesce(my_role(), '') not in ('admin','supervisor') and new.audience[1] <> my_team() then
    raise exception 'Yalnızca kendi departmanınız için takip girebilirsiniz.'; end if;
  return new;
end $$;
revoke execute on function public.guard_trace() from public, anon, authenticated;
drop trigger if exists tasks_trace on public.tasks;
create trigger tasks_trace before insert or update on public.tasks for each row execute function public.guard_trace();

-- Takibi yalnızca kendi departmanı görür; Süpervizör, Shift Leader, Manager, Yönetici hepsini görür
drop policy if exists trace_read on public.tasks;
create policy trace_read on public.tasks as restrictive for select to authenticated using (
  category_id is distinct from (select trace_kategori()) or (select my_role()) in ('admin','supervisor') or (select my_team()) = any(audience));
-- Vardiya Görevleri yetkisi olmayan gruplar da departmanının takibini görür
drop policy if exists mod_tasks_read on public.tasks;
create policy mod_tasks_read on public.tasks as restrictive for select to authenticated using (
  (select my_role()) in ('admin','supervisor') or (select has_perm('vardiya','view')) or assignee = (select auth.uid()) or created_by = (select auth.uid())
  or task_mine(id) or category_id = (select trace_kategori()) or (group_id is not null and (select has_perm('gruplar','view'))));

-- Takipler vardiya devrine girmez
create or replace function public.devir_durum(p_date date, p_shift text) returns jsonb
language sql stable security definer set search_path = public as $$
  with son as (  -- vardiyanın bitiş anı
    select (case p_shift when 'A' then p_date + time '16:00' when 'B' then (p_date + 1) + time '00:00' else (p_date + 1) + time '08:00' end)
           at time zone 'Europe/Nicosia' as at
  ), t as (
    select t.*, coalesce(k.name, '') as cat, p.full_name as who
    from tasks t
    left join categories k on k.id = t.category_id
    left join profiles p on p.id = t.assignee
    where t.kind <> 'cash_handover' and not coalesce(k.mgr_only, false)
      and coalesce(k.name, '') <> 'Trace'   -- v73: takipler devre girmez
      and coalesce(k.name, '') !~ '^\s*[iİ][lL][eE][tT][iİ][sşSŞ][iİ][mM]'   -- İletişim kategorisi devre girmez
      and (t.audience is null or 'resepsiyon' = any(t.audience))
      and (t.audience is not null or p.id is null or p.user_group not in ('rezidans','bellboy','bellcaptain','buggy'))
  )
  select jsonb_build_object(
    'checklist', coalesce((select jsonb_agg(jsonb_build_object(
        'id', t.id, 'title', t.title, 'status', t.status, 'who', t.who,
        'done_by', (select full_name from profiles where id = t.completed_by), 'done_at', t.completed_at,
        'cancel_reason', t.cancel_reason,
        'items', coalesce((select jsonb_agg(jsonb_build_object('label', i.label, 'done', i.done) order by i.sort) from task_items i where i.task_id = t.id), '[]'::jsonb)
      ) order by t.title) from t where t.cat = 'Checklist' and t.due_date = p_date and t.shift = p_shift), '[]'::jsonb),
    'tasks', coalesce((select jsonb_agg(jsonb_build_object(
        'id', t.id, 'title', t.title, 'shift', t.shift, 'due_date', t.due_date, 'due_at', t.due_at, 'who', t.who, 'category', t.cat
      ) order by t.due_at nulls last, t.title) from t, son
      where t.cat <> 'Checklist' and t.status = 'open' and ((t.due_date = p_date and t.shift = p_shift) or t.due_date < p_date or t.due_at <= son.at)), '[]'::jsonb),
    'notes', coalesce((select jsonb_agg(jsonb_build_object(
        'id', n.id, 'body', n.body, 'from_shift', n.from_shift, 'author', (select full_name from profiles where id = n.created_by), 'created_at', n.created_at
      ) order by n.created_at) from handover_notes n where n.department = 'resepsiyon' and n.closed_at is null), '[]'::jsonb)
  )
$$;

-- ===== v74: Vardiya özeti =====
-- Özeti Resepsiyon ekibi ile süpervizör ve üstü görür
create or replace function public.ozet_yetkili() returns boolean language sql stable security definer set search_path = public as $$
  select coalesce(my_role() in ('admin','supervisor') or (my_role() is not null and my_team() = 'resepsiyon'), false) $$;
revoke execute on function public.ozet_yetkili() from public, anon, authenticated;

create or replace function public.vardiya_ozetleri(p_gun int default 14) returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  if not ozet_yetkili() then raise exception 'Bu işlem için yetkiniz yok.'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('id', c.id, 'duty_date', c.duty_date, 'shift', c.shift, 'status', c.status,
      'giver', (select full_name from profiles where id = c.giver), 'receiver', (select full_name from profiles where id = c.receiver))
      order by c.duty_date desc, c.giver_at desc)
    from shift_closings c where c.status <> 'iade' and c.duty_date >= (now() at time zone 'Europe/Nicosia')::date - least(greatest(p_gun, 1), 90)), '[]'::jsonb);
end $$;
revoke execute on function public.vardiya_ozetleri(int) from public, anon;
grant execute on function public.vardiya_ozetleri(int) to authenticated;

-- Vardiyanın başlangıcından devir imzasına kadar yapılanlar. İmzalanan liste (snapshot) değişmez; onay durumları günceldir.
create or replace function public.vardiya_ozeti(p_id uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare r shift_closings%rowtype; bas timestamptz; son timestamptz;
begin
  if not ozet_yetkili() then raise exception 'Bu işlem için yetkiniz yok.'; end if;
  select * into r from shift_closings where id = p_id and status <> 'iade';
  if not found then raise exception 'Devir kaydı bulunamadı.'; end if;
  bas := (case r.shift when 'A' then r.duty_date + time '08:00' when 'B' then r.duty_date + time '16:00' else (r.duty_date + 1) + time '00:00' end)
         at time zone 'Europe/Nicosia';
  son := r.giver_at;

  return jsonb_build_object(
    'kapanis', jsonb_build_object('id', r.id, 'duty_date', r.duty_date, 'shift', r.shift, 'status', r.status,
      'giver', (select full_name from profiles where id = r.giver), 'giver_at', r.giver_at,
      'receiver', (select full_name from profiles where id = r.receiver), 'receiver_at', r.receiver_at,
      'cash_path', r.cash_path, 'snapshot', r.snapshot),

    -- Resepsiyonun görevleri (devir ile aynı süzgeç); takip ve İletişim görevleri ayrı
    'gorevler', coalesce((select jsonb_agg(jsonb_build_object('title', t.title, 'status', t.status, 'due_at', t.due_at,
        'who', (select full_name from profiles where id = case when t.status = 'done' then t.completed_by else t.cancelled_by end),
        'at', case when t.status = 'done' then t.completed_at else t.cancelled_at end, 'reason', t.cancel_reason)
        order by coalesce(t.completed_at, t.cancelled_at))
      from tasks t left join categories k on k.id = t.category_id left join profiles p on p.id = t.assignee
      where not coalesce(k.mgr_only, false) and coalesce(k.name, '') <> 'Trace'
        and coalesce(k.name, '') !~ '^\s*[iİ][lL][eE][tT][iİ][sşSŞ][iİ][mM]'
        and (t.audience is null or 'resepsiyon' = any(t.audience))
        and (t.audience is not null or p.id is null or p.user_group not in ('rezidans','bellboy','bellcaptain','buggy'))
        and ((t.status = 'done' and t.completed_at >= bas and t.completed_at <= son)
          or (t.status = 'cancelled' and t.cancelled_at >= bas and t.cancelled_at <= son))), '[]'::jsonb),

    'kontroller', coalesce((select jsonb_agg(to_jsonb(z) order by z.at) from (
        select x.tur, x.at, x.status, x.note,
          (select string_agg(full_name, ', ' order by full_name) from profiles where id = any(x.who)) as who,
          (select full_name from profiles where id = x.submitted_by) as submitted_by, x.submitted_at,
          (select full_name from profiles where id = x.decided_by) as decided_by, x.decided_at
        from (
          select 'Voucher kontrolü' as tur, v.created_at as at, v.status, v.durum_notu as note, array[v.created_by] as who,
                 v.submitted_by, v.submitted_at, v.decided_by, v.decided_at
          from checkin_reports v where v.created_at between bas and son or v.submitted_at between bas and son
          union all
          select 'Kayıt belgesi kontrolü', s.created_at, s.status, s.durum_notu,
                 coalesce((select array_agg(distinct e.created_by) from kb_entries e where e.session_id = s.id and e.created_at between bas and son), array[s.created_by]),
                 s.submitted_by, s.submitted_at, s.decided_by, s.decided_at
          from kb_sessions s where s.created_at between bas and son or s.submitted_at between bas and son
             or exists (select 1 from kb_entries e where e.session_id = s.id and e.created_at between bas and son)
          union all
          select 'Eksik bilgi kontrolü', s.created_at, s.status, s.durum_notu,
                 coalesce((select array_agg(distinct e.updated_by) from eb_entries e where e.session_id = s.id and e.updated_at between bas and son and e.updated_by is not null), array[s.created_by]),
                 s.submitted_by, s.submitted_at, s.decided_by, s.decided_at
          from eb_sessions s where s.created_at between bas and son or s.submitted_at between bas and son
             or exists (select 1 from eb_entries e where e.session_id = s.id and e.updated_at between bas and son)
        ) x
      ) z), '[]'::jsonb),

    'notlar', coalesce((select jsonb_agg(jsonb_build_object('body', n.body, 'who', (select full_name from profiles where id = n.created_by), 'at', n.created_at) order by n.created_at)
      from handover_notes n where n.department = 'resepsiyon' and n.created_at between bas and son), '[]'::jsonb),

    'takipler', coalesce((select jsonb_agg(jsonb_build_object('title', t.title,
        'acan', (select full_name from profiles where id = t.created_by), 'acildi', t.created_at,
        'kapatan', case when t.completed_at <= son then (select full_name from profiles where id = t.completed_by) end,
        'kapandi', case when t.completed_at <= son then t.completed_at end) order by t.created_at)
      from tasks t join categories k on k.id = t.category_id and k.name = 'Trace'
      where 'resepsiyon' = any(t.audience) and (t.created_at between bas and son or t.completed_at between bas and son)), '[]'::jsonb),

    'kanallar', coalesce((select jsonb_agg(jsonb_build_object('name', ch.name, 'who', (select full_name from profiles where id = a.user_id)) order by ch.sort, ch.name)
      from duty_assignments a join duty_channels ch on ch.id = a.channel_id where a.duty_date = r.duty_date and a.shift = r.shift), '[]'::jsonb)
  );
end $$;
revoke execute on function public.vardiya_ozeti(uuid) from public, anon;
grant execute on function public.vardiya_ozeti(uuid) to authenticated;

-- ===== v75: Kort Rezervasyon (migration_v75.sql ile aynı) =====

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

-- ===== v76: Ekran hatası kaydı
create table if not exists public.app_errors (
  id bigserial primary key,
  at timestamptz not null default now(),
  user_id uuid default auth.uid() references public.profiles(id) on delete set null,
  page text not null default '' check (length(page) <= 200),
  message text not null check (length(message) <= 500),
  stack text not null default '' check (length(stack) <= 4000)
);
create index if not exists app_errors_at_idx on public.app_errors (at desc);

alter table public.app_errors enable row level security;
revoke all on public.app_errors from public, anon, authenticated;
-- Kullanıcı yalnızca bu üç sütunu yazar; at ve user_id veritabanından gelir
grant insert (page, message, stack) on public.app_errors to authenticated;
grant select on public.app_errors to authenticated;
grant all on public.app_errors to service_role;
grant usage on sequence public.app_errors_id_seq to authenticated, service_role;

drop policy if exists app_errors_insert on public.app_errors;
create policy app_errors_insert on public.app_errors for insert to authenticated with check (user_id = (select auth.uid()));
drop policy if exists app_errors_read on public.app_errors;
create policy app_errors_read on public.app_errors for select to authenticated using ((select my_role()) = 'admin');

-- ===== v81: Vardiya kontrollerinde silme yerine iptal (migration_v81.sql ile aynı) =====

drop policy if exists cr_del on public.checkin_reports;
drop policy if exists kbs_del on public.kb_sessions;
drop policy if exists ebs_del on public.eb_sessions;
revoke delete on public.checkin_reports, public.kb_sessions, public.eb_sessions from authenticated;

alter table public.checkin_reports drop constraint if exists checkin_reports_status_check;
alter table public.checkin_reports add constraint checkin_reports_status_check
  check (status in ('taslak','acik','bekliyor','onaylandi','geri','iptal'));

create or replace function public.kontrol_iptal(p_tur text, p_id uuid, p_not text) returns void
language plpgsql security definer set search_path = public as $$
declare n int;
begin
  if coalesce(my_role(),'') not in ('admin','supervisor') then raise exception 'Kontrolü yalnızca yönetici, manager veya süpervizör iptal edebilir.'; end if;
  if btrim(coalesce(p_not,'')) = '' then raise exception 'İptal sebebini yazın.'; end if;
  if p_tur = 'kayit' then
    update kb_sessions set status = 'iptal', decided_by = auth.uid(), decided_at = now(), durum_notu = btrim(p_not)
      where id = p_id and status in ('acik','geri');
  elsif p_tur = 'eksik' then
    update eb_sessions set status = 'iptal', decided_by = auth.uid(), decided_at = now(), durum_notu = btrim(p_not)
      where id = p_id and status in ('acik','geri');
  elsif p_tur = 'voucher' then
    update checkin_reports set status = 'iptal', decided_by = auth.uid(), decided_at = now(), durum_notu = btrim(p_not)
      where id = p_id and status in ('taslak','acik','geri');
  end if;
  get diagnostics n = row_count;
  if n = 0 then raise exception 'Yalnızca açık veya geri gönderilmiş kontrol iptal edilebilir.'; end if;
end $$;
revoke execute on function public.kontrol_iptal(text,uuid,text) from public, anon;
grant execute on function public.kontrol_iptal(text,uuid,text) to authenticated;


-- ===== v82: Voucher oturumu ve sebep kuralı (migration_v82.sql ile aynı) =====

update public.checkin_reports set status = 'acik' where status = 'taslak';
alter table public.checkin_reports alter column status set default 'acik';
alter table public.checkin_reports drop constraint if exists checkin_reports_status_check;
alter table public.checkin_reports add constraint checkin_reports_status_check
  check (status in ('acik','bekliyor','onaylandi','geri','iptal'));

-- Rapor ve satırlar yalnızca voucher_kaydet ile yazılır (tek işlem)
drop policy if exists cr_add on public.checkin_reports;
drop policy if exists crr_add on public.checkin_report_rows;
revoke insert on public.checkin_reports, public.checkin_report_rows from authenticated;

drop policy if exists crr_upd on public.checkin_report_rows;
create policy crr_upd on public.checkin_report_rows for update to authenticated
  using ((select has_perm('checkin','edit')) and exists (select 1 from public.checkin_reports r where r.id = report_id and r.status in ('acik','geri')))
  with check ((select has_perm('checkin','edit')));

create or replace function public.voucher_kaydet(p_id uuid, p_tarih date, p_ozet jsonb, p_rows jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare v_id uuid := p_id; v_owner uuid; v_status text;
begin
  if my_role() is null or not has_perm('checkin','add') then raise exception 'Bu işlem için yetkiniz yok.'; end if;
  if v_id is null then
    insert into checkin_reports (created_by, kontrol_tarihi, ozet) values (auth.uid(), p_tarih, coalesce(p_ozet, '{}')) returning id into v_id;
  else
    select created_by, status into v_owner, v_status from checkin_reports where id = v_id for update;
    if v_owner is null then raise exception 'Kayıt bulunamadı.'; end if;
    if v_owner <> auth.uid() and my_role() not in ('admin','supervisor') then raise exception 'Yalnızca kendi kaydınızı değiştirebilirsiniz.'; end if;
    if v_status not in ('acik','geri') then raise exception 'Bu rapor artık değiştirilemez.'; end if;
    update checkin_reports set kontrol_tarihi = p_tarih, ozet = coalesce(p_ozet, '{}') where id = v_id;
    delete from checkin_report_rows where report_id = v_id;
  end if;
  insert into checkin_report_rows (report_id, sira, durum, kind, oda_no, acenta, voucher_no, misafirler, farklar, detay, takip_durumu, note)
    select v_id, coalesce(x.sira, 0), x.durum, coalesce(x.kind, 'match'), coalesce(x.oda_no, ''), coalesce(x.acenta, ''), coalesce(x.voucher_no, ''),
      coalesce(x.misafirler, ''), coalesce(x.farklar, '[]'), coalesce(x.detay, '{}'), x.takip_durumu, coalesce(x.note, '')
    from jsonb_to_recordset(p_rows) as x(sira int, durum text, kind text, oda_no text, acenta text, voucher_no text, misafirler text,
      farklar jsonb, detay jsonb, takip_durumu text, note text);
  return v_id;
end $$;
revoke execute on function public.voucher_kaydet(uuid,date,jsonb,jsonb) from public, anon;
grant execute on function public.voucher_kaydet(uuid,date,jsonb,jsonb) to authenticated;

create or replace function public.onaya_gonder(p_tur text, p_id uuid) returns void language plpgsql security definer set search_path = public as $$
declare v_owner uuid; v_status text;
begin
  if my_role() is null or not has_perm('checkin','add') then raise exception 'Bu işlem için yetkiniz yok.'; end if;
  if p_tur = 'kayit' then
    select created_by, status into v_owner, v_status from kb_sessions where id = p_id for update;
  elsif p_tur = 'eksik' then
    select created_by, status into v_owner, v_status from eb_sessions where id = p_id for update;
  elsif p_tur = 'voucher' then
    select created_by, status into v_owner, v_status from checkin_reports where id = p_id for update;
  end if;
  if v_owner is null then raise exception 'Kayıt bulunamadı.'; end if;
  if v_owner <> auth.uid() and my_role() not in ('admin','supervisor') then raise exception 'Yalnızca kendi kaydınızı onaya gönderebilirsiniz.'; end if;
  if p_tur = 'kayit' then
    if v_status not in ('acik','geri','kapali') then raise exception 'Bu oturum onaya gönderilemez.'; end if;
    if exists (select 1 from kb_entries where session_id = p_id and tur = 'istisna' and durum = 'acik') then
      raise exception 'Açık istisnalar kapatılmadan oturum bitirilemez.'; end if;
    update kb_sessions set status = 'bekliyor', submitted_by = auth.uid(), submitted_at = now(), closed_by = auth.uid(), closed_at = now(),
      decided_by = null, decided_at = null, durum_notu = '' where id = p_id;
  elsif p_tur = 'eksik' then
    if v_status not in ('acik','geri') then raise exception 'Bu oturum onaya gönderilemez.'; end if;
    -- Tamamlandı işaretli HER kayıt güncel rapor doğrulamasında (guncel) yer almalı; boş, eski veya eksik guncel kabul edilmez
    if exists (select 1 from eb_entries e where e.session_id = p_id and e.tamamlandi
        and not exists (select 1 from eb_sessions s, jsonb_array_elements(coalesce(s.guncel, '[]'::jsonb)) g where s.id = p_id and g->>'key' = e.satir_key)) then
      raise exception 'Tamamlandı işaretli her kayıt için güncel rapor doğrulaması gerekli.'; end if;
    if exists (select 1 from eb_sessions s cross join lateral jsonb_array_elements(s.items) i
        left join eb_entries e on e.session_id = s.id and e.satir_key = i->>'key'
        where s.id = p_id and btrim(coalesce(e.neden,'')) = ''
          and not (coalesce(e.tamamlandi, false) and exists (select 1 from jsonb_array_elements(coalesce(s.guncel, '[]'::jsonb)) g where g->>'key' = i->>'key' and g->>'sonuc' = 'dolu'))) then
      raise exception 'Açık kalan her satır için sebep yazın.'; end if;
    update eb_sessions set status = 'bekliyor', submitted_by = auth.uid(), submitted_at = now(),
      decided_by = null, decided_at = null, durum_notu = '' where id = p_id;
  else
    if v_status not in ('acik','geri') then raise exception 'Bu rapor onaya gönderilemez.'; end if;
    if exists (select 1 from checkin_report_rows where report_id = p_id and durum <> 'ok'
        and coalesce(takip_durumu,'') not in ('duzeltildi','onaylandi') and btrim(note) = '') then
      raise exception 'Açık kalan her satır için sebep yazın.'; end if;
    update checkin_reports set status = 'bekliyor', submitted_by = auth.uid(), submitted_at = now(),
      decided_by = null, decided_at = null, durum_notu = '' where id = p_id;
  end if;
end $$;


-- v83: Zorunlu vardiya kontrolleri yapılmadan / bitirilmeden vardiya devredilemez. Süpervizör ve üstü sebep yazıp atlayabilir.
-- Sıra: v81 ve v82'den sonra; önce bu SQL, HEMEN ardından deploy.

begin;

-- Bir anın vardiya günü ve vardiyası (A 08-16, B 16-24, C 00-08; C önceki günündür)
create or replace function public.vardiya_an(p timestamptz, out gun date, out vardiya text)
language sql immutable set search_path = public as $$
  select (l::date - case when l::time < '08:00' then 1 else 0 end),
         case when l::time < '08:00' then 'C' when l::time < '16:00' then 'A' else 'B' end
  from (select p at time zone 'Europe/Nicosia' as l) x
$$;
revoke execute on function public.vardiya_an(timestamptz) from public, anon;
grant execute on function public.vardiya_an(timestamptz) to authenticated, service_role;

-- Üç oturum tablosuna gün ve vardiya; eski kayıtlar oluşturulma anından doldurulur
alter table public.kb_sessions add column if not exists vardiya_gunu date, add column if not exists vardiya text check (vardiya in ('A','B','C'));
alter table public.checkin_reports add column if not exists vardiya_gunu date, add column if not exists vardiya text check (vardiya in ('A','B','C'));
alter table public.eb_sessions add column if not exists vardiya_gunu date, add column if not exists vardiya text check (vardiya in ('A','B','C'));
update public.kb_sessions set vardiya_gunu = (public.vardiya_an(created_at)).gun, vardiya = (public.vardiya_an(created_at)).vardiya where vardiya is null;
update public.checkin_reports set vardiya_gunu = (public.vardiya_an(created_at)).gun, vardiya = (public.vardiya_an(created_at)).vardiya where vardiya is null;
update public.eb_sessions set vardiya_gunu = (public.vardiya_an(created_at)).gun, vardiya = (public.vardiya_an(created_at)).vardiya where vardiya is null;
alter table public.kb_sessions alter column vardiya_gunu set default (public.vardiya_an(now())).gun, alter column vardiya set default (public.vardiya_an(now())).vardiya,
  alter column vardiya_gunu set not null, alter column vardiya set not null;
alter table public.checkin_reports alter column vardiya_gunu set default (public.vardiya_an(now())).gun, alter column vardiya set default (public.vardiya_an(now())).vardiya,
  alter column vardiya_gunu set not null, alter column vardiya set not null;
alter table public.eb_sessions alter column vardiya_gunu set default (public.vardiya_an(now())).gun, alter column vardiya set default (public.vardiya_an(now())).vardiya,
  alter column vardiya_gunu set not null, alter column vardiya set not null;

-- Zorunlu kontroller ve geçiş anı: bu andan önce başlayan vardiyalarda "yapılmadı" aranmaz
insert into public.checkin_settings (key, value) values
  ('zorunlu_kontroller', '{"kayit":["A","B"],"voucher":["A","B"],"eksik":["A","B"]}'),
  ('zorunlu_baslangic', to_jsonb(now()))
on conflict (key) do nothing;
-- Geçiş anı arayüzden değiştirilemez / silinemez: yoksa zorunlu kontroller iz bırakmadan kapanır
drop policy if exists cs_write on public.checkin_settings;
create policy cs_write on public.checkin_settings for all to authenticated
  using ((select my_role()) in ('admin','supervisor') and key <> 'zorunlu_baslangic')
  with check ((select my_role()) in ('admin','supervisor') and key <> 'zorunlu_baslangic');

create table if not exists public.kontrol_atlama (
  duty_date date not null,
  shift text not null check (shift in ('A','B','C')),
  tur text not null check (tur in ('kayit','voucher','eksik')),
  sebep text not null check (length(trim(sebep)) > 0),
  created_by uuid not null references public.profiles(id),
  created_at timestamptz not null default now(),
  primary key (duty_date, shift, tur)
);
alter table public.kontrol_atlama enable row level security;
revoke all on public.kontrol_atlama from anon, authenticated;
grant select on public.kontrol_atlama to authenticated;   -- yazma yalnızca kontrol_atla ile
grant all on public.kontrol_atlama to service_role;
drop policy if exists kontrol_atlama_read on public.kontrol_atlama;
create policy kontrol_atlama_read on public.kontrol_atlama for select to authenticated
  using ((select has_perm('checkin','view')) or (select has_perm('devir_takip','view')) or (select has_perm('vardiya_kapat','view')));

create or replace function public.kontrol_atla(p_date date, p_shift text, p_tur text, p_not text) returns void
language plpgsql security definer set search_path = public as $$
begin
  if my_role() is null or coalesce(onay_sira(auth.uid()), 0) < 2 then raise exception 'Kontrolü yalnızca süpervizör ve üstü atlayabilir.'; end if;
  if length(trim(coalesce(p_not, ''))) < 3 then raise exception 'Atlama sebebini yazın (en az 3 harf).'; end if;
  insert into kontrol_atlama (duty_date, shift, tur, sebep, created_by) values (p_date, p_shift, p_tur, trim(p_not), auth.uid())
    on conflict (duty_date, shift, tur) do update set sebep = excluded.sebep, created_by = excluded.created_by, created_at = now();
end $$;
revoke execute on function public.kontrol_atla(date,text,text,text) from public, anon;
grant execute on function public.kontrol_atla(date,text,text,text) to authenticated;

/* [{ tur, neden: 'yapilmadi' | 'acik', id }]. Başlatılıp bitirilmemiş (açık / geri) kayıt her vardiyada engeller.
   "Yapılmadı" yalnızca o vardiyada zorunlu türler için. Atlanan tür listeye girmez. Yalnızca diğer fonksiyonlar çağırır */
create or replace function public.kontrol_eksikleri(p_date date, p_shift text) returns jsonb
language sql stable security definer set search_path = public as $$
  with g as (  -- geçiş anı
    select coalesce((select (value #>> '{}')::timestamptz from checkin_settings where key = 'zorunlu_baslangic'), 'infinity') as bas
  ), k as (
    select 'kayit' as tur, id, status, created_at from kb_sessions where vardiya_gunu = p_date and vardiya = p_shift
    union all select 'voucher', id, status, created_at from checkin_reports where vardiya_gunu = p_date and vardiya = p_shift
    union all select 'eksik', id, status, created_at from eb_sessions where vardiya_gunu = p_date and vardiya = p_shift
  ), d as (
    select t.tur, t.sira,
      (select id from k, g where k.tur = t.tur and k.status in ('acik','geri') and k.created_at >= g.bas order by created_at desc limit 1) as acik,
      exists (select 1 from k where k.tur = t.tur and k.status in ('bekliyor','onaylandi')) as tamam,
      coalesce((select value -> t.tur ? p_shift from checkin_settings where key = 'zorunlu_kontroller'), false)
        and (case p_shift when 'A' then p_date + time '08:00' when 'B' then p_date + time '16:00' else (p_date + 1) + time '00:00' end) at time zone 'Europe/Nicosia'
            >= (select bas from g) as zorunlu
    from (values ('kayit', 1), ('voucher', 2), ('eksik', 3)) as t(tur, sira)
  )
  select coalesce(jsonb_agg(jsonb_build_object('tur', tur, 'neden', case when acik is null then 'yapilmadi' else 'acik' end, 'id', acik) order by sira), '[]'::jsonb)
  from d
  where (acik is not null or (zorunlu and not tamam))
    and not exists (select 1 from kontrol_atlama a where a.duty_date = p_date and a.shift = p_shift and a.tur = d.tur)
$$;
revoke execute on function public.kontrol_eksikleri(date,text) from public, anon, authenticated;

create or replace function public.devir_onizleme(p_date date, p_shift text) returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  if not has_perm('vardiya_kapat','view') then raise exception 'Vardiya kapatma yetkiniz yok.'; end if;
  return devir_durum(p_date, p_shift) || jsonb_build_object('kontroller', kontrol_eksikleri(p_date, p_shift));
end $$;
revoke execute on function public.devir_onizleme(date, text) from public, anon;
grant execute on function public.devir_onizleme(date, text) to authenticated;

-- Voucher kaydı seçilen gün ve vardiyayla açılır (yeniden yüklemede vardiya değişmez)
drop function if exists public.voucher_kaydet(uuid,date,jsonb,jsonb);
create or replace function public.voucher_kaydet(p_id uuid, p_tarih date, p_ozet jsonb, p_rows jsonb, p_gun date default null, p_vardiya text default null) returns uuid
language plpgsql security definer set search_path = public as $$
declare v_id uuid := p_id; v_owner uuid; v_status text;
begin
  if my_role() is null or not has_perm('checkin','add') then raise exception 'Bu işlem için yetkiniz yok.'; end if;
  if v_id is null then
    insert into checkin_reports (created_by, kontrol_tarihi, ozet, vardiya_gunu, vardiya)
      values (auth.uid(), p_tarih, coalesce(p_ozet, '{}'), coalesce(p_gun, (vardiya_an(now())).gun), coalesce(p_vardiya, (vardiya_an(now())).vardiya)) returning id into v_id;
  else
    select created_by, status into v_owner, v_status from checkin_reports where id = v_id for update;
    if v_owner is null then raise exception 'Kayıt bulunamadı.'; end if;
    if v_owner <> auth.uid() and my_role() not in ('admin','supervisor') then raise exception 'Yalnızca kendi kaydınızı değiştirebilirsiniz.'; end if;
    if v_status not in ('acik','geri') then raise exception 'Bu rapor artık değiştirilemez.'; end if;
    update checkin_reports set kontrol_tarihi = p_tarih, ozet = coalesce(p_ozet, '{}') where id = v_id;
    delete from checkin_report_rows where report_id = v_id;
  end if;
  insert into checkin_report_rows (report_id, sira, durum, kind, oda_no, acenta, voucher_no, misafirler, farklar, detay, takip_durumu, note)
    select v_id, coalesce(x.sira, 0), x.durum, coalesce(x.kind, 'match'), coalesce(x.oda_no, ''), coalesce(x.acenta, ''), coalesce(x.voucher_no, ''),
      coalesce(x.misafirler, ''), coalesce(x.farklar, '[]'), coalesce(x.detay, '{}'), x.takip_durumu, coalesce(x.note, '')
    from jsonb_to_recordset(p_rows) as x(sira int, durum text, kind text, oda_no text, acenta text, voucher_no text, misafirler text,
      farklar jsonb, detay jsonb, takip_durumu text, note text);
  return v_id;
end $$;
revoke execute on function public.voucher_kaydet(uuid,date,jsonb,jsonb,date,text) from public, anon;
grant execute on function public.voucher_kaydet(uuid,date,jsonb,jsonb,date,text) to authenticated;

-- Devreden imzası (v55) + kontrol şartı; atlanan kontroller imzalanan listeye yazılır
create or replace function public.devir_ver(p_user uuid, p_date date, p_shift text, p_cash text, p_reasons jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare d jsonb; v_tasks jsonb; v_id uuid; v_now timestamp := now() at time zone 'Europe/Nicosia';
begin
  perform devir_kimlik(p_user);
  perform pg_advisory_xact_lock(hashtext('shift_closings'));
  if p_shift not in ('A','B','C') then raise exception 'Vardiya geçersiz.'; end if;
  if v_now < p_date + (case p_shift when 'A' then interval '8 hours' when 'B' then interval '16 hours' else interval '24 hours' end) then
    raise exception 'Bu vardiya henüz başlamadı.'; end if;
  if p_date < v_now::date - 3 then raise exception 'Üç günden eski vardiya kapatılamaz.'; end if;
  if exists (select 1 from shift_closings where duty_date = p_date and shift = p_shift and status <> 'iade') then
    raise exception 'Bu vardiya için devir zaten yapılmış.'; end if;

  d := devir_durum(p_date, p_shift);
  if devir_acik_checklist(d) > 0 then raise exception 'Açık checklist maddesi var: % görev tamamlanmadan vardiya kapatılamaz.', devir_acik_checklist(d); end if;
  if jsonb_array_length(kontrol_eksikleri(p_date, p_shift)) > 0 then raise exception 'Kontroller tamamlanmadan vardiya devredilemez.'; end if;
  if p_cash is null or p_cash not like 'devir/%'
     or not exists (select 1 from storage.objects where bucket_id = 'kasa-raporlari' and name = p_cash) then
    raise exception 'Kasa formu fotoğrafı yüklenmeden devredilemez.'; end if;
  if exists (select 1 from jsonb_array_elements(d -> 'tasks') x where length(trim(coalesce(p_reasons ->> (x ->> 'id'), ''))) < 3) then
    raise exception 'Devredilen her görev için sebep yazın (en az 3 harf).'; end if;

  select coalesce(jsonb_agg(x || jsonb_build_object('reason', trim(p_reasons ->> (x ->> 'id'))) order by n), '[]'::jsonb)
    into v_tasks from jsonb_array_elements(d -> 'tasks') with ordinality as e(x, n);
  insert into shift_closings (duty_date, shift, giver, cash_path, snapshot)
    values (p_date, p_shift, p_user, p_cash, jsonb_set(d, '{tasks}', v_tasks) || jsonb_build_object('atlamalar', coalesce((
      select jsonb_agg(jsonb_build_object('tur', a.tur, 'sebep', a.sebep, 'who', p.full_name, 'at', a.created_at) order by a.tur)
      from kontrol_atlama a left join profiles p on p.id = a.created_by where a.duty_date = p_date and a.shift = p_shift), '[]'::jsonb))) returning id into v_id;
  return v_id;
end $$;
revoke execute on function public.devir_ver(uuid, date, text, text, jsonb) from public, anon, authenticated;
grant execute on function public.devir_ver(uuid, date, text, text, jsonb) to service_role;

commit;

-- v80: "Kasa devri" görev türü kullanılmıyor (kasa devri artık Vardiyayı Kapat içinde). Geçmiş kayıtlar ve fotoğraflar kalır.
-- Supabase > SQL Editor'de bir kez çalıştırın.

begin;

update public.templates set active = false where kind = 'cash_handover' and active;

update public.tasks set status = 'cancelled', cancel_reason = 'Kasa devri görev türü artık kullanılmıyor', cancelled_at = now()
  where kind = 'cash_handover' and status = 'open';

commit;

-- ===== v77: Eğitim (onboarding) 2. aşama — atama, ilerleme, öğrenme, test, mentor onayı, ders bildirimi (migration_v77.sql ile aynı) =====
-- ===== Atama ve ilerleme tabloları =====
-- Bir kişinin programı. Aynı anda en çok bir AÇIK atama (closed_at boş). Mentor boş olabilir (o zaman onayı yalnızca Yönetici ve Manager verir);
-- yedek mentor ancak mentor varsa olur. Mentor / yedek grubu (Süpervizör, Shift Leader, Yönetici, Manager) tablolar arası kural olduğu için
-- egitim_ata içinde denetlenir. Program, atama anındaki programdır: kişinin grubu sonradan değişse atama kendi programıyla sürer.
create table public.egitim_assignments (
  id uuid primary key default gen_random_uuid(),
  profile_id uuid not null references public.profiles(id),
  program_id uuid not null references public.egitim_programs(id),
  mentor_id uuid references public.profiles(id),
  backup_mentor_id uuid references public.profiles(id),
  start_date date not null,
  created_at timestamptz not null default now(),
  created_by uuid default auth.uid() references public.profiles(id),
  closed_at timestamptz,
  closed_reason text,
  constraint egitim_assignments_mentor_kendisi check (mentor_id is null or mentor_id <> profile_id),
  constraint egitim_assignments_yedek_kendisi check (backup_mentor_id is null or backup_mentor_id <> profile_id),
  constraint egitim_assignments_yedek_farkli check (backup_mentor_id is null or backup_mentor_id <> mentor_id),
  constraint egitim_assignments_yedek_mentorlu check (backup_mentor_id is null or mentor_id is not null),
  constraint egitim_assignments_kapanis check ((closed_at is null) = (closed_reason is null)),
  constraint egitim_assignments_neden check (closed_reason is null or closed_reason in ('tamamlandi', 'iptal'))
);
create unique index egitim_assignments_acik_kisi on public.egitim_assignments (profile_id) where closed_at is null;
create index egitim_assignments_kisi on public.egitim_assignments (profile_id);
create index egitim_assignments_mentor on public.egitim_assignments (mentor_id) where mentor_id is not null;
create index egitim_assignments_yedek on public.egitim_assignments (backup_mentor_id) where backup_mentor_id is not null;
create index egitim_assignments_program_acik on public.egitim_assignments (program_id) where closed_at is null;

-- Açılan ana bölüm. Durum SAKLANMAZ, türetilir: açılmadı (satır yok veya opened_at ileride), devam (test geçilmedi), mentor onayı
-- bekliyor (test geçildi, onay yok), tamamlandı (onay var), geciken (devam + due_on geçmiş). due_on açıldığı gün target_days ile bir kez
-- hesaplanıp yazılır; hedef süre sonradan değişirse açık bölümün tarihi kaymaz. test_passed_at ve mentor_ok_* yalnızca işlevlerle yazılır.
create table public.egitim_section_progress (
  id uuid primary key default gen_random_uuid(),
  assignment_id uuid not null references public.egitim_assignments(id),
  section_id uuid not null references public.egitim_sections(id),
  opened_at timestamptz not null,
  due_on date not null,
  test_passed_at timestamptz,
  mentor_ok_at timestamptz,
  mentor_ok_by uuid references public.profiles(id),
  constraint egitim_section_progress_tekil unique (assignment_id, section_id),
  constraint egitim_section_progress_onay check ((mentor_ok_at is null) = (mentor_ok_by is null)),
  constraint egitim_section_progress_once_test check (mentor_ok_at is null or test_passed_at is not null)
);
create index egitim_section_progress_bolum on public.egitim_section_progress (section_id);

-- Alt bölüm durumu. Satır yok = hiç başlanmadı; satır var, completed_at boş = sürüyor veya testte kalınca tekrara alındı.
-- round: kaçıncı tur (test kalınca artar). excluded: kişiye zorunlu değil ve görünmez (alt bölüm kişi o noktayı geçtikten sonra eklendi).
create table public.egitim_subsection_progress (
  id uuid primary key default gen_random_uuid(),
  assignment_id uuid not null references public.egitim_assignments(id),
  subsection_id uuid not null references public.egitim_subsections(id),
  round int not null default 1 check (round >= 1),
  completed_at timestamptz,
  excluded boolean not null default false,
  constraint egitim_subsection_progress_tekil unique (assignment_id, subsection_id),
  constraint egitim_subsection_progress_excluded check (not excluded or completed_at is null)
);
create index egitim_subsection_progress_alt on public.egitim_subsection_progress (subsection_id);

-- Alt bölüm soru cevapları (yalnızca eklenir). correct, cevap verildiği andaki doğru seçeneğe göre saklanır.
-- Personel bunları okuyamaz (kendi cevaplarını bile): yalnızca Yönetici ve Manager.
create table public.egitim_answers (
  id bigint generated always as identity primary key,
  assignment_id uuid not null references public.egitim_assignments(id),
  question_id uuid not null references public.egitim_questions(id),
  round int not null check (round >= 1),
  option_id text not null,
  correct boolean not null,
  created_at timestamptz not null default now()
);
create index egitim_answers_atama on public.egitim_answers (assignment_id, question_id, round);
create index egitim_answers_soru on public.egitim_answers (question_id);

-- Bölüm testi denemesi. Açık deneme (submitted_at boş) atama + bölüm başına tek: iki sekme aynı testi alır.
-- repeat_subsections: kalınca tekrarlanacak alt bölümler.
create table public.egitim_tests (
  id uuid primary key default gen_random_uuid(),
  assignment_id uuid not null references public.egitim_assignments(id),
  section_id uuid not null references public.egitim_sections(id),
  attempt_no int not null check (attempt_no >= 1),
  started_at timestamptz not null default now(),
  submitted_at timestamptz,
  score int check (score between 0 and 100),
  passed boolean,
  repeat_subsections uuid[] not null default '{}',
  constraint egitim_tests_deneme unique (assignment_id, section_id, attempt_no),
  constraint egitim_tests_gonderim check ((submitted_at is null) = (score is null) and (score is null) = (passed is null))
);
create unique index egitim_tests_acik on public.egitim_tests (assignment_id, section_id) where submitted_at is null;
create index egitim_tests_bolum on public.egitim_tests (section_id);

-- Teste çekilen sorular. option_order: seçenek kimliklerinin bu test için karıştırılmış sırası; chosen_option ve correct gönderimde yazılır.
-- Personel ve mentor okuyamaz (doğru cevaplar buradan sızmasın): yalnızca Yönetici ve Manager.
create table public.egitim_test_items (
  id bigint generated always as identity primary key,
  test_id uuid not null references public.egitim_tests(id),
  question_id uuid not null references public.egitim_questions(id),
  position int not null check (position >= 1),
  option_order jsonb not null,
  chosen_option text,
  correct boolean,
  constraint egitim_test_items_soru unique (test_id, question_id),
  constraint egitim_test_items_konum unique (test_id, position)
);
create index egitim_test_items_soru_idx on public.egitim_test_items (question_id);

-- ===== İç yardımcılar =====
-- Mentor olabilecek kişi: aktif ve grubu Süpervizör, Shift Leader, Yönetici veya Manager. Yalnızca iç kullanım (service_role + işlevler).
create function public.egitim_mentor_olabilir(p_profile uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select coalesce((select p.active and p.user_group in ('supervisor', 'shift_leader', 'admin', 'manager')
                   from profiles p where p.id = p_profile), false) $$;
revoke execute on function public.egitim_mentor_olabilir(uuid) from public, anon, authenticated;
grant execute on function public.egitim_mentor_olabilir(uuid) to service_role;

-- Çağıran aktif bir mentor mu (RLS politikalarında kullanılır; yalnızca çağıranın kendisi hakkında bilgi verir)
create function public.egitim_ben_mentor() returns boolean
language sql stable security definer set search_path = public as $$
  select public.egitim_mentor_olabilir(auth.uid()) $$;
revoke execute on function public.egitim_ben_mentor() from public, anon;
grant execute on function public.egitim_ben_mentor() to authenticated, service_role;

-- Çağıran bu atamadaki mentor, yedek mentor (ikisi de hâlâ aktif mentör grubunda) veya Yönetici / Manager mi.
-- Atamadaki kişinin kendisi olup olmadığı burada DEĞİL, onay işlevinde denetlenir.
create function public.egitim_mentor_gorebilir(p_assignment uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select coalesce((
    select my_role() is not null and (
      wiki_is_editor()
      or ((a.mentor_id = auth.uid() or a.backup_mentor_id = auth.uid()) and egitim_mentor_olabilir(auth.uid())))
    from egitim_assignments a where a.id = p_assignment), false) $$;
revoke execute on function public.egitim_mentor_gorebilir(uuid) from public, anon;
grant execute on function public.egitim_mentor_gorebilir(uuid) to authenticated, service_role;

-- Bölüm bu atamada açık mı: satır var ve açılış zamanı geldi. Yalnızca iç kullanım.
create function public.egitim_bolum_acik(p_assignment uuid, p_section uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from egitim_section_progress sp
                 where sp.assignment_id = p_assignment and sp.section_id = p_section and sp.opened_at <= now()) $$;
revoke execute on function public.egitim_bolum_acik(uuid, uuid) from public, anon, authenticated;
grant execute on function public.egitim_bolum_acik(uuid, uuid) to service_role;

-- Bir alt bölümün (dersin) bu atamada erişime açık olup olmadığı. Çağırana bakmaz; atama sahipliğini çağıran işlev denetler.
-- Dönüş: 'ok', 'atama_yok' (atama veya alt bölüm yok ya da alt bölüm atamanın programında değil), 'atama_kapali' (iptal edilmiş atama,
-- ya da tamamlanmış atamada onaylanmamış bölüm), 'kilitli_bolum' (bölümün satırı yok veya açılış zamanı gelmedi),
-- 'sirada_degil' (kendinden önceki zorunlu alt bölüm bitmedi), 'excluded' (kişiye zorunlu değil veya arşivli).
-- Tamamlanmış atamada onaylı bölümün dersleri 'ok' döner (salt okunur: soru ve test işlevleri kapalı atamayı kendileri reddeder).
-- Zorunlu alt bölüm = arşivli olmayan ve bu atamada excluded olmayan; sıra (sort_order, id).
create function public.egitim_alt_bolum_erisimi(p_assignment uuid, p_subsection uuid) returns text
language plpgsql stable security definer set search_path = public as $$
declare a egitim_assignments%rowtype; ss egitim_subsections%rowtype; sec egitim_sections%rowtype;
  sp egitim_section_progress%rowtype; pr egitim_subsection_progress%rowtype; v_pr boolean;
begin
  select * into a from egitim_assignments where id = p_assignment;
  if not found then return 'atama_yok'; end if;
  select * into ss from egitim_subsections where id = p_subsection;
  if not found then return 'atama_yok'; end if;
  select * into sec from egitim_sections where id = ss.section_id;
  if sec.program_id <> a.program_id then return 'atama_yok'; end if;
  if a.closed_reason = 'iptal' then return 'atama_kapali'; end if;
  select * into sp from egitim_section_progress where assignment_id = a.id and section_id = sec.id;
  if not found or sp.opened_at > now() then
    return case when a.closed_at is not null then 'atama_kapali' else 'kilitli_bolum' end;
  end if;
  if a.closed_at is not null and sp.mentor_ok_at is null then return 'atama_kapali'; end if;
  select * into pr from egitim_subsection_progress where assignment_id = a.id and subsection_id = ss.id;
  v_pr := found;
  if ss.archived_at is not null or (v_pr and pr.excluded) then return 'excluded'; end if;
  if a.closed_at is not null then return 'ok'; end if;
  if v_pr and pr.completed_at is not null then return 'ok'; end if;
  if exists (
    select 1 from egitim_subsections o
    where o.section_id = ss.section_id and o.archived_at is null and (o.sort_order, o.id) < (ss.sort_order, ss.id)
      and not exists (select 1 from egitim_subsection_progress x
                      where x.assignment_id = a.id and x.subsection_id = o.id and (x.excluded or x.completed_at is not null))
  ) then
    return 'sirada_degil';
  end if;
  return 'ok';
end $$;
revoke execute on function public.egitim_alt_bolum_erisimi(uuid, uuid) from public, anon, authenticated;
grant execute on function public.egitim_alt_bolum_erisimi(uuid, uuid) to service_role;

-- Çağıran, kendi atamalarından birinde bu dersi görebilir mi (bildirim ve fotoğraf politikaları kullanır; yalnızca çağıran hakkında bilgi verir)
create function public.egitim_ders_gorebilir(p_subsection uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select my_role() is not null and exists (
    select 1 from egitim_assignments a
    where a.profile_id = auth.uid() and a.closed_reason is distinct from 'iptal'
      and egitim_alt_bolum_erisimi(a.id, p_subsection) = 'ok') $$;
revoke execute on function public.egitim_ders_gorebilir(uuid) from public, anon;
grant execute on function public.egitim_ders_gorebilir(uuid) to authenticated, service_role;

-- ===== RLS ve yetkiler =====
-- Tarayıcıdan hiçbir tabloya yazılmaz (insert / update / delete yetkisi yok); yazan yalnızca aşağıdaki security definer işlevlerdir.
alter table public.egitim_assignments enable row level security;
alter table public.egitim_section_progress enable row level security;
alter table public.egitim_subsection_progress enable row level security;
alter table public.egitim_answers enable row level security;
alter table public.egitim_tests enable row level security;
alter table public.egitim_test_items enable row level security;
revoke all on public.egitim_assignments, public.egitim_section_progress, public.egitim_subsection_progress,
  public.egitim_answers, public.egitim_tests, public.egitim_test_items from public, anon, authenticated;
grant select on public.egitim_assignments, public.egitim_section_progress, public.egitim_subsection_progress,
  public.egitim_answers, public.egitim_tests, public.egitim_test_items to authenticated;
grant all on public.egitim_assignments, public.egitim_section_progress, public.egitim_subsection_progress,
  public.egitim_answers, public.egitim_tests, public.egitim_test_items to service_role;

-- Atama: kişi kendisininkini, atanan ve yedek mentor (aktif mentör grubunda) kendi personelininkini, Yönetici + Manager hepsini okur.
create policy egitim_assignments_read on public.egitim_assignments for select to authenticated
  using ((select my_role()) is not null and (
    profile_id = (select auth.uid())
    or (select wiki_is_editor())
    or ((mentor_id = (select auth.uid()) or backup_mentor_id = (select auth.uid())) and (select egitim_ben_mentor()))));
-- Atamaya bağlı tablolar atamayı kimin gördüğünü izler (atamanın kendi politikası süzer)
create policy egitim_section_progress_read on public.egitim_section_progress for select to authenticated
  using (exists (select 1 from public.egitim_assignments a where a.id = assignment_id));
create policy egitim_subsection_progress_read on public.egitim_subsection_progress for select to authenticated
  using (exists (select 1 from public.egitim_assignments a where a.id = assignment_id));
create policy egitim_tests_read on public.egitim_tests for select to authenticated
  using (exists (select 1 from public.egitim_assignments a where a.id = assignment_id));
-- Cevaplar ve test soruları: yalnızca Yönetici + Manager (doğru cevaplar ve verilen cevaplar personele ve mentora kapalı)
create policy egitim_answers_read on public.egitim_answers for select to authenticated using ((select wiki_is_editor()));
create policy egitim_test_items_read on public.egitim_test_items for select to authenticated using ((select wiki_is_editor()));

-- ===== Denetim =====
-- Yalnızca atama ve bölüm ilerlemesi (kim, hangi bölüm, hangi tarih). Cevap, test, puan ve alt bölüm ilerlemesi denetlenmez:
-- denetim kaydını süpervizör de okur (v19), oysa cevaplar ve puanlar yalnızca ilgili mentor ve Yönetici + Manager içindir.
-- audit_row() / egitim_audit() KULLANILMAZ: etiket kişinin adı (ve bölüm başlığı) olur, ayrıntı yalnızca izin verilen alanlardır.
create function public.egitim_atama_audit() returns trigger language plpgsql security definer set search_path = public as $$
declare o jsonb; n jsonb; r jsonb; d jsonb := '{}'::jsonb; k text; nm text; lbl text; keep text[];
begin
  o := case when tg_op in ('UPDATE', 'DELETE') then to_jsonb(old) end;
  n := case when tg_op in ('INSERT', 'UPDATE') then to_jsonb(new) end;
  r := coalesce(n, o);
  keep := case tg_table_name
    when 'egitim_assignments' then array['profile_id', 'program_id', 'mentor_id', 'backup_mentor_id', 'start_date', 'closed_at', 'closed_reason']
    else array['assignment_id', 'section_id', 'opened_at', 'due_on', 'test_passed_at', 'mentor_ok_at', 'mentor_ok_by']
  end;
  if tg_op = 'UPDATE' then
    foreach k in array keep loop
      if (n -> k) is distinct from (o -> k) then
        d := d || jsonb_build_object(k, jsonb_build_array(o -> k, n -> k));
      end if;
    end loop;
    if d = '{}'::jsonb then return null; end if;
  else
    foreach k in array keep loop
      d := d || jsonb_build_object(k, r -> k);
    end loop;
  end if;
  if tg_table_name = 'egitim_assignments' then
    select full_name into lbl from profiles where id = (r ->> 'profile_id')::uuid;
  else
    select p.full_name || ' › ' || s.title into lbl
      from egitim_assignments a
      join profiles p on p.id = a.profile_id
      join egitim_sections s on s.id = (r ->> 'section_id')::uuid
      where a.id = (r ->> 'assignment_id')::uuid;
  end if;
  select full_name into nm from profiles where id = auth.uid();
  insert into audit_log (actor, actor_name, action, table_name, row_id, label, details)
    values (auth.uid(), nm, tg_op, tg_table_name, (r ->> 'id')::uuid, lbl, d);
  return null;
end $$;
revoke execute on function public.egitim_atama_audit() from public, anon, authenticated;
create trigger audit_egitim_assignments after insert or update or delete on public.egitim_assignments
  for each row execute function public.egitim_atama_audit();
create trigger audit_egitim_section_progress after insert or update or delete on public.egitim_section_progress
  for each row execute function public.egitim_atama_audit();

-- ===== Atama işlevleri (yalnızca Yönetici ve Manager; aksi halde 42501) =====
-- Mentor ve yedek denetimi (egitim_ata ve egitim_atama_degistir ortak kullanır). Yalnızca iç kullanım.
create function public.egitim_mentor_denetle(p_profile uuid, p_mentor uuid, p_backup uuid) returns void
language plpgsql stable security definer set search_path = public as $$
begin
  if p_mentor is not null then
    if p_mentor = p_profile then
      raise exception 'Kişi kendi mentoru olamaz.';
    end if;
    if not egitim_mentor_olabilir(p_mentor) then
      raise exception 'Mentor Süpervizör, Shift Leader, Yönetici veya Manager olmalı.';
    end if;
  end if;
  if p_backup is not null then
    if p_mentor is null then
      raise exception 'Yedek mentor için önce mentor seçin.';
    end if;
    if p_backup = p_profile then
      raise exception 'Kişi kendi yedek mentoru olamaz.';
    end if;
    if p_backup = p_mentor then
      raise exception 'Yedek mentor asıl mentordan farklı olmalı.';
    end if;
    if not egitim_mentor_olabilir(p_backup) then
      raise exception 'Yedek mentor Süpervizör, Shift Leader, Yönetici veya Manager olmalı.';
    end if;
  end if;
end $$;
revoke execute on function public.egitim_mentor_denetle(uuid, uuid, uuid) from public, anon, authenticated;
grant execute on function public.egitim_mentor_denetle(uuid, uuid, uuid) to service_role;

-- Bir kişiye, kendi pozisyonunun programını atar. Program kişinin user_group değerindeki arşivlenmemiş programdır; ilk bölümü
-- (arşivlenmemiş, en küçük sıra) yayınlanmış olmalı. Başlangıç günü bugünden (Europe/Nicosia) önce olamaz: ilk bölüm başlangıç gününün
-- gece yarısı (Nicosia) açılır, hedef tarih başlangıç + hedef gündür. Aynı kişi için eşzamanlı çağrılar sıraya girer (danışma kilidi),
-- ikincisi "zaten açık ataması var" hatası alır.
create function public.egitim_ata(p_profile uuid, p_start date, p_mentor uuid, p_backup uuid) returns uuid
language plpgsql security definer set search_path = public as $$
declare pf profiles%rowtype; pg egitim_programs%rowtype; sec egitim_sections%rowtype; aid uuid;
begin
  if not wiki_is_editor() then
    raise exception 'Bu işlem için yetkiniz yok.' using errcode = '42501';
  end if;
  if p_start is null then
    raise exception 'Başlangıç tarihi seçin.';
  end if;
  if p_start < (now() at time zone 'Europe/Nicosia')::date then
    raise exception 'Başlangıç tarihi bugünden önce olamaz.';
  end if;
  perform pg_advisory_xact_lock(hashtextextended('egitim_ata:' || coalesce(p_profile::text, ''), 0));
  select * into pf from profiles where id = p_profile;
  if not found then
    raise exception 'Kişi bulunamadı.';
  end if;
  if not pf.active then
    raise exception 'Pasif kişiye atama yapılamaz.';
  end if;
  select * into pg from egitim_programs where user_group = pf.user_group and archived_at is null;
  if not found then
    raise exception 'Bu pozisyon için program yok.';
  end if;
  select * into sec from egitim_sections where program_id = pg.id and archived_at is null order by sort_order, id limit 1;
  if not found or sec.published_at is null then
    raise exception 'Programın ilk bölümü yayınlanmadan atama yapılamaz.';
  end if;
  if exists (select 1 from egitim_assignments where profile_id = p_profile and closed_at is null) then
    raise exception 'Kişinin zaten açık bir ataması var.';
  end if;
  perform egitim_mentor_denetle(p_profile, p_mentor, p_backup);
  insert into egitim_assignments (profile_id, program_id, mentor_id, backup_mentor_id, start_date)
    values (p_profile, pg.id, p_mentor, p_backup, p_start) returning id into aid;
  insert into egitim_section_progress (assignment_id, section_id, opened_at, due_on)
    values (aid, sec.id, p_start::timestamp at time zone 'Europe/Nicosia', p_start + sec.target_days);
  return aid;
end $$;
revoke execute on function public.egitim_ata(uuid, date, uuid, uuid) from public, anon;
grant execute on function public.egitim_ata(uuid, date, uuid, uuid) to authenticated, service_role;

-- Bir pozisyonun tüm personeline mentorsuz atar. Pasif kişiler ve açık ataması olanlar atlanır, nedeniyle sonuçta listelenir; işlem tek
-- parça reddedilmez. Dönüş: {atanan: sayı, atlanan: [{id, ad, neden}]}. Pozisyonun programı yoksa veya ilk bölümü yayında değilse baştan hata.
create function public.egitim_toplu_ata(p_group text, p_start date) returns jsonb
language plpgsql security definer set search_path = public as $$
declare r record; n int := 0; skipped jsonb := '[]'::jsonb; pg egitim_programs%rowtype; sec egitim_sections%rowtype;
begin
  if not wiki_is_editor() then
    raise exception 'Bu işlem için yetkiniz yok.' using errcode = '42501';
  end if;
  if p_start is null then
    raise exception 'Başlangıç tarihi seçin.';
  end if;
  if p_start < (now() at time zone 'Europe/Nicosia')::date then
    raise exception 'Başlangıç tarihi bugünden önce olamaz.';
  end if;
  select * into pg from egitim_programs where user_group = p_group and archived_at is null;
  if not found then
    raise exception 'Bu pozisyon için program yok.';
  end if;
  select * into sec from egitim_sections where program_id = pg.id and archived_at is null order by sort_order, id limit 1;
  if not found or sec.published_at is null then
    raise exception 'Programın ilk bölümü yayınlanmadan atama yapılamaz.';
  end if;
  for r in select id, full_name, active from profiles where user_group = p_group order by full_name, id loop
    if not r.active then
      skipped := skipped || jsonb_build_object('id', r.id, 'ad', r.full_name, 'neden', 'Pasif kişi');
    elsif exists (select 1 from egitim_assignments where profile_id = r.id and closed_at is null) then
      skipped := skipped || jsonb_build_object('id', r.id, 'ad', r.full_name, 'neden', 'Açık ataması var');
    else
      begin
        perform egitim_ata(r.id, p_start, null, null);
        n := n + 1;
      exception when others then
        skipped := skipped || jsonb_build_object('id', r.id, 'ad', r.full_name, 'neden', sqlerrm);
      end;
    end if;
  end loop;
  return jsonb_build_object('atanan', n, 'atlanan', skipped);
end $$;
revoke execute on function public.egitim_toplu_ata(text, date) from public, anon;
grant execute on function public.egitim_toplu_ata(text, date) to authenticated, service_role;

-- Açık atamanın mentorunu ve yedeğini değiştirir (ikisi birlikte yazılır; boş bırakmak mentoru kaldırır, o zaman onayı Yönetici ve Manager verir).
create function public.egitim_atama_degistir(p_assignment uuid, p_mentor uuid, p_backup uuid) returns void
language plpgsql security definer set search_path = public as $$
declare a egitim_assignments%rowtype;
begin
  if not wiki_is_editor() then
    raise exception 'Bu işlem için yetkiniz yok.' using errcode = '42501';
  end if;
  select * into a from egitim_assignments where id = p_assignment for update;
  if not found then
    raise exception 'Atama bulunamadı.';
  end if;
  if a.closed_at is not null then
    raise exception 'Kapalı atama değiştirilemez.';
  end if;
  perform egitim_mentor_denetle(a.profile_id, p_mentor, p_backup);
  update egitim_assignments set mentor_id = p_mentor, backup_mentor_id = p_backup where id = p_assignment;
end $$;
revoke execute on function public.egitim_atama_degistir(uuid, uuid, uuid) from public, anon;
grant execute on function public.egitim_atama_degistir(uuid, uuid, uuid) to authenticated, service_role;

-- Açık atamayı kapatır (iptal). Kayıtlar silinmez; kişi yeniden atanabilir.
create function public.egitim_atama_kapat(p_assignment uuid) returns void
language plpgsql security definer set search_path = public as $$
declare a egitim_assignments%rowtype;
begin
  if not wiki_is_editor() then
    raise exception 'Bu işlem için yetkiniz yok.' using errcode = '42501';
  end if;
  select * into a from egitim_assignments where id = p_assignment for update;
  if not found then
    raise exception 'Atama bulunamadı.';
  end if;
  if a.closed_at is not null then
    raise exception 'Atama zaten kapalı.';
  end if;
  update egitim_assignments set closed_at = now(), closed_reason = 'iptal' where id = p_assignment;
end $$;
revoke execute on function public.egitim_atama_kapat(uuid) from public, anon;
grant execute on function public.egitim_atama_kapat(uuid) to authenticated, service_role;

-- ===== Arşiv kancaları (v70'teki boş kancaların yerine geçer; imzalar aynı, tarayıcı rollerine KAPALI) =====
-- Bölümde şu an çalışan veya mentor onayı bekleyen açık atama varsa bölüm arşivlenmez. Program: açık ataması olan program arşivlenmez.
create or replace function public.egitim_bolum_arsiv_engeli(p_section uuid) returns text
language plpgsql security definer set search_path = public as $$
declare n int;
begin
  select count(*) into n from egitim_section_progress sp join egitim_assignments a on a.id = sp.assignment_id
    where sp.section_id = p_section and sp.mentor_ok_at is null and a.closed_at is null;
  if n > 0 then
    return n || ' kişi bu bölümde; önce atamaları kapatın veya bitmelerini bekleyin.';
  end if;
  return null;
end $$;
revoke execute on function public.egitim_bolum_arsiv_engeli(uuid) from public, anon, authenticated;
grant execute on function public.egitim_bolum_arsiv_engeli(uuid) to service_role;
create or replace function public.egitim_program_arsiv_engeli(p_program uuid) returns text
language plpgsql security definer set search_path = public as $$
declare n int;
begin
  select count(*) into n from egitim_assignments where program_id = p_program and closed_at is null;
  if n > 0 then
    return n || ' kişinin açık ataması var; önce atamaları kapatın veya bitmelerini bekleyin.';
  end if;
  return null;
end $$;
revoke execute on function public.egitim_program_arsiv_engeli(uuid) from public, anon, authenticated;
grant execute on function public.egitim_program_arsiv_engeli(uuid) to service_role;

-- ===== Öğrenme işlevleri (personel; kendi atamasında) =====
-- Hepsi önce atama sahipliğini denetler (başkasının veya olmayan atama için aynı ileti: varlığı sızdırmaz), sonra egitim_alt_bolum_erisimi'ne
-- bakar; hata özel koddur değil P0001 + Türkçe iletidir. Doğru cevap tarayıcıya yalnızca YANLIŞ bir cevaptan sonra, o sorunun doğru seçeneği
-- olarak gider; egitim_questions.correct_option başka hiçbir yolla dönmez.

-- İç: çağıranın kendi atamasını döner (kilitleyerek isteğe bağlı); yoksa 'Atama bulunamadı.'
create function public.egitim_atama_al(p_assignment uuid, p_lock boolean default false) returns egitim_assignments
language plpgsql security definer set search_path = public as $$
declare a egitim_assignments%rowtype;
begin
  if my_role() is null or p_assignment is null then
    raise exception 'Atama bulunamadı.';
  end if;
  if p_lock then
    select * into a from egitim_assignments where id = p_assignment and profile_id = auth.uid() for update;
  else
    select * into a from egitim_assignments where id = p_assignment and profile_id = auth.uid();
  end if;
  if not found then
    raise exception 'Atama bulunamadı.';
  end if;
  return a;
end $$;
revoke execute on function public.egitim_atama_al(uuid, boolean) from public, anon, authenticated;
grant execute on function public.egitim_atama_al(uuid, boolean) to service_role;

-- İç: egitim_alt_bolum_erisimi kodunun Türkçe karşılığı (p_nesne: 'Ders' veya 'Soru', yalnızca 'atama_yok' için)
create function public.egitim_erisim_hatasi(p_kod text, p_nesne text default 'Ders') returns text
language sql immutable as $$
  select case p_kod
    when 'atama_yok' then p_nesne || ' bulunamadı.'
    when 'atama_kapali' then 'Bu atama kapatıldı.'
    when 'kilitli_bolum' then 'Bu bölüm henüz açılmadı.'
    when 'sirada_degil' then 'Önce önceki alt bölümü tamamlayın.'
    when 'excluded' then 'Bu alt bölüm size atanmadı.'
    else 'Bu içeriğe erişemezsiniz.'
  end $$;
revoke execute on function public.egitim_erisim_hatasi(text, text) from public, anon, authenticated;
grant execute on function public.egitim_erisim_hatasi(text, text) to service_role;

-- İç: bölümün bu atamadaki durumu: 'tamamlandi' | 'mentor_bekliyor' | 'devam' | 'kilitli' | 'hazirlaniyor'
-- (durum saklanmaz, türetilir). hazirlaniyor: yayınlanmamış, satırı olmayan, satırı olmayanların ilki ve açılmış tüm bölümler onaylı.
create function public.egitim_bolum_durumu(p_assignment uuid, p_section uuid) returns text
language plpgsql stable security definer set search_path = public as $$
declare sp egitim_section_progress%rowtype; sec egitim_sections%rowtype;
begin
  select * into sp from egitim_section_progress where assignment_id = p_assignment and section_id = p_section;
  if found then
    if sp.mentor_ok_at is not null then return 'tamamlandi'; end if;
    if sp.opened_at > now() then return 'kilitli'; end if;
    if sp.test_passed_at is not null then return 'mentor_bekliyor'; end if;
    return 'devam';
  end if;
  select * into sec from egitim_sections where id = p_section;
  if found and sec.published_at is null and sec.archived_at is null
     and not exists (select 1 from egitim_section_progress x where x.assignment_id = p_assignment and x.mentor_ok_at is null)
     and not exists (select 1 from egitim_sections s2
                     where s2.program_id = sec.program_id and s2.archived_at is null and (s2.sort_order, s2.id) < (sec.sort_order, sec.id)
                       and not exists (select 1 from egitim_section_progress y where y.assignment_id = p_assignment and y.section_id = s2.id)) then
    return 'hazirlaniyor';
  end if;
  return 'kilitli';
end $$;
revoke execute on function public.egitim_bolum_durumu(uuid, uuid) from public, anon, authenticated;
grant execute on function public.egitim_bolum_durumu(uuid, uuid) to service_role;

-- İç: alt bölümü tamamlanmış yazar (satır yoksa açar; excluded satıra dokunmaz; tamamlanmış damga korunur)
create function public.egitim_alt_bolum_bitir(p_assignment uuid, p_subsection uuid) returns void
language plpgsql security definer set search_path = public as $$
begin
  insert into egitim_subsection_progress (assignment_id, subsection_id, completed_at) values (p_assignment, p_subsection, now())
    on conflict (assignment_id, subsection_id) do update
      set completed_at = coalesce(egitim_subsection_progress.completed_at, excluded.completed_at)
      where not egitim_subsection_progress.excluded;
end $$;
revoke execute on function public.egitim_alt_bolum_bitir(uuid, uuid) from public, anon, authenticated;
grant execute on function public.egitim_alt_bolum_bitir(uuid, uuid) to service_role;

-- Kişinin en son atamasının özeti (açık atama önce, yoksa en son kapanan). Atama yoksa veya kişi pasifse null.
-- bolumler: yayınlanmış bölümler (+ sıradaki "hazırlanıyor" bölüm, başlıksız); iptal edilen atamada boş; tamamlanmış atamada yalnızca açılmış bölümler.
create function public.egitim_benim() returns jsonb
language plpgsql security definer set search_path = public as $$
declare a egitim_assignments%rowtype; pg egitim_programs%rowtype; s record; sp egitim_section_progress%rowtype;
  bugun date := (now() at time zone 'Europe/Nicosia')::date;
  v_durum text; secs jsonb := '[]'::jsonb; n int; done int; v_mentor jsonb; v_yedek jsonb; v_row boolean; item jsonb;
begin
  if my_role() is null then
    return null;
  end if;
  select * into a from egitim_assignments where profile_id = auth.uid()
    order by (closed_at is null) desc, coalesce(closed_at, created_at) desc, id limit 1;
  if not found then
    return null;
  end if;
  select * into pg from egitim_programs where id = a.program_id;
  select jsonb_build_object('id', p.id, 'ad', p.full_name) into v_mentor from profiles p where p.id = a.mentor_id;
  select jsonb_build_object('id', p.id, 'ad', p.full_name) into v_yedek from profiles p where p.id = a.backup_mentor_id;
  if a.closed_reason is distinct from 'iptal' then
    for s in select * from egitim_sections where program_id = a.program_id and archived_at is null order by sort_order, id loop
      v_durum := egitim_bolum_durumu(a.id, s.id);
      select * into sp from egitim_section_progress where assignment_id = a.id and section_id = s.id;
      v_row := found;
      if a.closed_at is not null and not v_row then
        continue;
      end if;
      if s.published_at is null and v_durum <> 'hazirlaniyor' then
        continue;
      end if;
      if v_durum = 'hazirlaniyor' then
        secs := secs || jsonb_build_object('id', s.id, 'baslik', null, 'durum', v_durum, 'due_on', null, 'kalan_gun', null,
          'geciken', false, 'acilis', null, 'alt_bolum_sayisi', 0, 'tamamlanan', 0);
        continue;
      end if;
      select count(*), count(*) filter (where x.completed_at is not null) into n, done
        from egitim_subsections ss
        left join egitim_subsection_progress x on x.assignment_id = a.id and x.subsection_id = ss.id
        where ss.section_id = s.id and ss.archived_at is null and not coalesce(x.excluded, false);
      item := jsonb_build_object('id', s.id, 'baslik', s.title, 'durum', v_durum,
        'due_on', case when v_row then sp.due_on end,
        'kalan_gun', case when v_durum = 'devam' then sp.due_on - bugun end,
        'geciken', (v_durum = 'devam' and sp.due_on < bugun),
        'acilis', case when v_row and sp.opened_at > now() then (sp.opened_at at time zone 'Europe/Nicosia')::date end,
        'alt_bolum_sayisi', n, 'tamamlanan', done);
      secs := secs || item;
    end loop;
  end if;
  return jsonb_build_object('assignment_id', a.id, 'program_id', pg.id, 'program', pg.name,
    'durum', case when a.closed_reason is null then 'devam' else a.closed_reason end,
    'mentor', v_mentor, 'yedek', v_yedek, 'baslangic', a.start_date, 'bolumler', secs);
end $$;
revoke execute on function public.egitim_benim() from public, anon;
grant execute on function public.egitim_benim() to authenticated, service_role;

-- Bir bölümün alt bölümleri ve testi: {bolum: {id, baslik, durum}, alt_bolumler: [{id, baslik, durum tamamlandi|acik|kilitli, soru, dogru}],
-- test: {durum kilitli|hazir|acik_deneme|gecti, son_puan, tekrar: [{id, baslik}]}}. Yalnızca zorunlu (excluded ve arşivli olmayan) alt bölümler.
-- soru: alt bölümün zorunlu (yalnızca testte olmayan) soru sayısı; dogru: bu turda doğru yanıtlananların sayısı.
create function public.egitim_alt_bolumler(p_assignment uuid, p_section uuid) returns jsonb
language plpgsql security definer set search_path = public as $$
declare a egitim_assignments%rowtype; sec egitim_sections%rowtype; sp egitim_section_progress%rowtype;
  ss record; subs jsonb := '[]'::jsonb; v_durum text; kodu text; tum int := 0; bitti int := 0;
  v_test text; v_puan int; v_tekrar jsonb := '[]'::jsonb; lt egitim_tests%rowtype;
begin
  a := egitim_atama_al(p_assignment);
  if a.closed_reason = 'iptal' then
    raise exception 'Bu atama kapatıldı.';
  end if;
  select * into sec from egitim_sections where id = p_section and program_id = a.program_id and archived_at is null;
  if not found then
    raise exception 'Bölüm bulunamadı.';
  end if;
  select * into sp from egitim_section_progress where assignment_id = a.id and section_id = sec.id;
  if not found or sp.opened_at > now() then
    raise exception '%', case when a.closed_at is not null then 'Bu atama kapatıldı.' else 'Bu bölüm henüz açılmadı.' end;
  end if;
  if a.closed_at is not null and sp.mentor_ok_at is null then
    raise exception 'Bu atama kapatıldı.';
  end if;
  for ss in
    select s.id, s.title, x.completed_at, coalesce(x.round, 1) as round
    from egitim_subsections s
    left join egitim_subsection_progress x on x.assignment_id = a.id and x.subsection_id = s.id
    where s.section_id = sec.id and s.archived_at is null and not coalesce(x.excluded, false)
    order by s.sort_order, s.id
  loop
    tum := tum + 1;
    if ss.completed_at is not null then
      v_durum := 'tamamlandi';
      bitti := bitti + 1;
    else
      kodu := egitim_alt_bolum_erisimi(a.id, ss.id);
      v_durum := case when kodu = 'ok' then 'acik' else 'kilitli' end;
    end if;
    subs := subs || jsonb_build_object('id', ss.id, 'baslik', ss.title, 'durum', v_durum,
      'soru', (select count(*) from egitim_questions q where q.subsection_id = ss.id and q.archived_at is null and not q.test_only),
      'dogru', (select count(distinct q.id) from egitim_questions q
                join egitim_answers w on w.question_id = q.id and w.assignment_id = a.id and w.round = ss.round and w.correct
                where q.subsection_id = ss.id and q.archived_at is null and not q.test_only));
  end loop;
  select * into lt from egitim_tests where assignment_id = a.id and section_id = sec.id and submitted_at is not null
    order by attempt_no desc limit 1;
  v_puan := case when found then lt.score end;
  if sp.test_passed_at is not null then
    v_test := 'gecti';
  elsif exists (select 1 from egitim_tests where assignment_id = a.id and section_id = sec.id and submitted_at is null) then
    v_test := 'acik_deneme';
  elsif bitti = tum then
    v_test := 'hazir';
  else
    v_test := 'kilitli';
  end if;
  if lt.id is not null and lt.passed is false then
    select coalesce(jsonb_agg(jsonb_build_object('id', s.id, 'baslik', s.title) order by s.sort_order, s.id), '[]'::jsonb) into v_tekrar
      from egitim_subsections s
      left join egitim_subsection_progress x on x.assignment_id = a.id and x.subsection_id = s.id
      where s.id = any (lt.repeat_subsections) and s.archived_at is null and x.completed_at is null and not coalesce(x.excluded, false);
  end if;
  return jsonb_build_object(
    'bolum', jsonb_build_object('id', sec.id, 'baslik', sec.title, 'durum', egitim_bolum_durumu(a.id, sec.id)),
    'alt_bolumler', subs,
    'test', jsonb_build_object('durum', v_test, 'son_puan', v_puan, 'tekrar', v_tekrar));
end $$;
revoke execute on function public.egitim_alt_bolumler(uuid, uuid) from public, anon;
grant execute on function public.egitim_alt_bolumler(uuid, uuid) to authenticated, service_role;

-- Ders: {id, baslik, bolum_id, bloklar}. Tamamlanmış atamada onaylı bölümlerin dersleri salt okunur açılır.
create function public.egitim_ders(p_assignment uuid, p_subsection uuid) returns jsonb
language plpgsql security definer set search_path = public as $$
declare a egitim_assignments%rowtype; ss egitim_subsections%rowtype; kodu text;
begin
  a := egitim_atama_al(p_assignment);
  kodu := egitim_alt_bolum_erisimi(a.id, p_subsection);
  if kodu <> 'ok' then
    raise exception '%', egitim_erisim_hatasi(kodu, 'Ders');
  end if;
  select * into ss from egitim_subsections where id = p_subsection;
  return jsonb_build_object('id', ss.id, 'baslik', ss.title, 'bolum_id', ss.section_id, 'bloklar', ss.blocks);
end $$;
revoke execute on function public.egitim_ders(uuid, uuid) from public, anon;
grant execute on function public.egitim_ders(uuid, uuid) to authenticated, service_role;

-- Alt bölümün sıradaki sorusu: {bitti: true} veya {soru: {id, metin, secenekler: [{id, metin}]}, kalan, toplam}. Doğru seçenek ASLA dönmez.
-- Sıra: bu turda henüz hiç cevaplanmamış sorular (sıra numarasıyla), sonra yanlış cevaplananlar (en eskiden başlayarak). Yalnızca testte
-- olan ve arşivli sorular gelmez. Seçenek sırası her çağrıda karışır. Zorunlu soru kalmamışsa (ör. kalan soru arşivlendi) alt bölüm biter.
create function public.egitim_soru_sonraki(p_assignment uuid, p_subsection uuid) returns jsonb
language plpgsql security definer set search_path = public as $$
declare a egitim_assignments%rowtype; kodu text; pr egitim_subsection_progress%rowtype; r int; toplam int; kalan int; q egitim_questions%rowtype; opts jsonb;
begin
  a := egitim_atama_al(p_assignment);
  if a.closed_at is not null then
    raise exception 'Bu atama kapatıldı.';
  end if;
  kodu := egitim_alt_bolum_erisimi(a.id, p_subsection);
  if kodu <> 'ok' then
    raise exception '%', egitim_erisim_hatasi(kodu, 'Ders');
  end if;
  select * into pr from egitim_subsection_progress where assignment_id = a.id and subsection_id = p_subsection;
  r := coalesce(pr.round, 1);
  select count(*) into toplam from egitim_questions where subsection_id = p_subsection and archived_at is null and not test_only;
  select count(*) into kalan from egitim_questions z
    where z.subsection_id = p_subsection and z.archived_at is null and not z.test_only
      and not exists (select 1 from egitim_answers w where w.assignment_id = a.id and w.question_id = z.id and w.round = r and w.correct);
  if kalan = 0 then
    perform egitim_alt_bolum_bitir(a.id, p_subsection);
    return jsonb_build_object('bitti', true);
  end if;
  select z.* into q from egitim_questions z
    where z.subsection_id = p_subsection and z.archived_at is null and not z.test_only
      and not exists (select 1 from egitim_answers w where w.assignment_id = a.id and w.question_id = z.id and w.round = r and w.correct)
    order by (select max(w.id) from egitim_answers w where w.assignment_id = a.id and w.question_id = z.id and w.round = r) asc nulls first,
             z.sort_order, z.id
    limit 1;
  select jsonb_agg(jsonb_build_object('id', o ->> 'id', 'metin', o ->> 'text') order by random()) into opts
    from jsonb_array_elements(q.options) o;
  return jsonb_build_object('soru', jsonb_build_object('id', q.id, 'metin', q.body, 'secenekler', opts), 'kalan', kalan, 'toplam', toplam);
end $$;
revoke execute on function public.egitim_soru_sonraki(uuid, uuid) from public, anon;
grant execute on function public.egitim_soru_sonraki(uuid, uuid) to authenticated, service_role;

-- Cevabı kaydeder: {dogru, dogru_secenek (yalnızca yanlışta dolu), alt_bolum_bitti}. Bu turda bu sorunun zaten doğru cevabı varsa ikinci cevap
-- kaydedilmez (çift tıklama), yine de değerlendirilir. Atama satırı kilitlenir: iki sekme aynı anda cevap verse de tek tutarlı sonuç kalır.
-- Bu turdaki tüm zorunlu sorular doğru yanıtlanınca alt bölüm tamamlanır. Yalnızca testte olan soru cevaplanamaz.
create function public.egitim_soru_cevapla(p_assignment uuid, p_question uuid, p_option text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare a egitim_assignments%rowtype; q egitim_questions%rowtype; kodu text; pr egitim_subsection_progress%rowtype; r int; ok boolean; kalan int; bitti boolean;
begin
  a := egitim_atama_al(p_assignment, true);
  if a.closed_at is not null then
    raise exception 'Bu atama kapatıldı.';
  end if;
  select * into q from egitim_questions where id = p_question and archived_at is null;
  if not found then
    raise exception 'Soru bulunamadı.';
  end if;
  if q.test_only then
    raise exception 'Bu soru yalnızca testte sorulur.';
  end if;
  kodu := egitim_alt_bolum_erisimi(a.id, q.subsection_id);
  if kodu <> 'ok' then
    raise exception '%', egitim_erisim_hatasi(kodu, 'Soru');
  end if;
  if p_option is null or not exists (select 1 from jsonb_array_elements(q.options) o where o ->> 'id' = p_option) then
    raise exception 'Geçersiz seçenek.';
  end if;
  insert into egitim_subsection_progress (assignment_id, subsection_id) values (a.id, q.subsection_id)
    on conflict (assignment_id, subsection_id) do nothing;
  select * into pr from egitim_subsection_progress where assignment_id = a.id and subsection_id = q.subsection_id;
  r := pr.round;
  ok := (p_option = q.correct_option);
  if not exists (select 1 from egitim_answers w where w.assignment_id = a.id and w.question_id = q.id and w.round = r and w.correct) then
    insert into egitim_answers (assignment_id, question_id, round, option_id, correct) values (a.id, q.id, r, p_option, ok);
  end if;
  select count(*) into kalan from egitim_questions z
    where z.subsection_id = q.subsection_id and z.archived_at is null and not z.test_only
      and not exists (select 1 from egitim_answers w where w.assignment_id = a.id and w.question_id = z.id and w.round = r and w.correct);
  if kalan = 0 then
    perform egitim_alt_bolum_bitir(a.id, q.subsection_id);
  end if;
  select completed_at is not null into bitti from egitim_subsection_progress where assignment_id = a.id and subsection_id = q.subsection_id;
  return jsonb_build_object('dogru', ok, 'dogru_secenek', case when ok then null else q.correct_option end, 'alt_bolum_bitti', bitti);
end $$;
revoke execute on function public.egitim_soru_cevapla(uuid, uuid, text) from public, anon;
grant execute on function public.egitim_soru_cevapla(uuid, uuid, text) to authenticated, service_role;

-- ===== Bölüm testi =====
-- İç: açık testin soru listesi (konum sırasıyla; seçenekler teste yazılan karışık sırayla; doğru seçenek YOK)
create function public.egitim_test_soru_listesi(p_test uuid) returns jsonb
language sql stable security definer set search_path = public as $$
  select coalesce(jsonb_agg(jsonb_build_object('id', q.id, 'metin', q.body, 'secenekler', (
      select coalesce(jsonb_agg(jsonb_build_object('id', t.oid, 'metin', t.txt) order by t.n), '[]'::jsonb)
      from (select o ->> 'id' as oid, o ->> 'text' as txt,
                   coalesce((select ord.n from jsonb_array_elements_text(i.option_order) with ordinality as ord(v, n) where ord.v = o ->> 'id'), 1000) as n
            from jsonb_array_elements(q.options) o) t)) order by i.position), '[]'::jsonb)
  from egitim_test_items i join egitim_questions q on q.id = i.question_id
  where i.test_id = p_test $$;
revoke execute on function public.egitim_test_soru_listesi(uuid) from public, anon, authenticated;
grant execute on function public.egitim_test_soru_listesi(uuid) to service_role;

-- Bölüm testini başlatır: {test_id, sorular: [{id, metin, secenekler: [{id, metin}]}]}. Tüm zorunlu alt bölümler tamamlanmış olmalı.
-- Açık deneme varsa onu döner (iki sekme aynı testi alır). Yoksa zorunlu alt bölümlerin arşivlenmemiş sorularından (yalnızca testte
-- olanlar dahil) min(test_size, havuz) soru rastgele çekilir; çekimi veritabanı yapar, tarayıcı seçemez. Doğru cevap dönmez.
-- Test geçilmişse veya mentor onayı verilmişse yeni test başlatılamaz. Atama satırı kilitlenir.
create function public.egitim_test_baslat(p_assignment uuid, p_section uuid) returns jsonb
language plpgsql security definer set search_path = public as $$
declare a egitim_assignments%rowtype; sec egitim_sections%rowtype; sp egitim_section_progress%rowtype; t egitim_tests%rowtype; havuz int; tid uuid;
begin
  a := egitim_atama_al(p_assignment, true);
  if a.closed_at is not null then
    raise exception 'Bu atama kapatıldı.';
  end if;
  select * into sec from egitim_sections where id = p_section and program_id = a.program_id and archived_at is null;
  if not found then
    raise exception 'Bölüm bulunamadı.';
  end if;
  select * into sp from egitim_section_progress where assignment_id = a.id and section_id = sec.id;
  if not found or sp.opened_at > now() then
    raise exception 'Bu bölüm henüz açılmadı.';
  end if;
  if sp.mentor_ok_at is not null then
    raise exception 'Bu bölüm tamamlandı.';
  end if;
  if sp.test_passed_at is not null then
    raise exception 'Bu bölümün testi zaten geçildi.';
  end if;
  if exists (select 1 from egitim_subsections s
             left join egitim_subsection_progress x on x.assignment_id = a.id and x.subsection_id = s.id
             where s.section_id = sec.id and s.archived_at is null and not coalesce(x.excluded, false) and x.completed_at is null) then
    raise exception 'Önce tüm alt bölümleri tamamlayın.';
  end if;
  select * into t from egitim_tests where assignment_id = a.id and section_id = sec.id and submitted_at is null;
  if found then
    return jsonb_build_object('test_id', t.id, 'sorular', egitim_test_soru_listesi(t.id));
  end if;
  select count(*) into havuz from egitim_questions q
    join egitim_subsections s on s.id = q.subsection_id
    left join egitim_subsection_progress x on x.assignment_id = a.id and x.subsection_id = s.id
    where s.section_id = sec.id and s.archived_at is null and q.archived_at is null and not coalesce(x.excluded, false);
  if havuz = 0 then
    raise exception 'Bu bölümde test sorusu yok.';
  end if;
  insert into egitim_tests (assignment_id, section_id, attempt_no)
    values (a.id, sec.id, coalesce((select max(attempt_no) from egitim_tests where assignment_id = a.id and section_id = sec.id), 0) + 1)
    returning id into tid;
  insert into egitim_test_items (test_id, question_id, position, option_order)
    select tid, z.id, z.pos, (select jsonb_agg(o ->> 'id' order by random()) from jsonb_array_elements(z.options) o)
    from (select q.id, q.options, row_number() over (order by random()) as pos
          from egitim_questions q
          join egitim_subsections s on s.id = q.subsection_id
          left join egitim_subsection_progress x on x.assignment_id = a.id and x.subsection_id = s.id
          where s.section_id = sec.id and s.archived_at is null and q.archived_at is null and not coalesce(x.excluded, false)) z
    where z.pos <= sec.test_size;
  return jsonb_build_object('test_id', tid, 'sorular', egitim_test_soru_listesi(tid));
end $$;
revoke execute on function public.egitim_test_baslat(uuid, uuid) from public, anon;
grant execute on function public.egitim_test_baslat(uuid, uuid) to authenticated, service_role;

-- Testi gönderir. p_cevaplar = [{soru_id, secenek_id}]. Testin sahibi çağıran olmalı; atama ve test satırı kilitlenir, zaten gönderilmişse hata
-- (iki sekme: tek sonuç). Yalnızca teste çekilen sorular için cevap kabul edilir; eksik veya boş cevap yanlış sayılır. Notlama o anki doğru
-- seçeneğe göre yapılır; soru sonradan arşivlenmiş veya taşınmış olsa da teste çekilmiş olduğu için notlanır. puan = round(100 * doğru / toplam),
-- geçti = puan >= 80. Geçtiyse bölümün test_passed_at'ı yazılır. Kaldıysa yanlış soruların (hâlâ zorunlu olan) alt bölümleri tekrara alınır:
-- tur +1, tamamlanma boşalır. Dönüş: {puan, gecti, tekrar: [{id, baslik}]}; doğru cevap yok.
create function public.egitim_test_gonder(p_test uuid, p_cevaplar jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare aid uuid; a egitim_assignments%rowtype; t egitim_tests%rowtype; n int; c int; puan int; gecti boolean; tekrar uuid[] := '{}'; tk jsonb := '[]'::jsonb; e jsonb;
begin
  if my_role() is null or p_test is null then
    raise exception 'Test bulunamadı.';
  end if;
  select tt.assignment_id into aid from egitim_tests tt join egitim_assignments x on x.id = tt.assignment_id
    where tt.id = p_test and x.profile_id = auth.uid();
  if not found then
    raise exception 'Test bulunamadı.';
  end if;
  a := egitim_atama_al(aid, true);
  select * into t from egitim_tests where id = p_test for update;
  if a.closed_at is not null then
    raise exception 'Bu atama kapatıldı.';
  end if;
  if t.submitted_at is not null then
    raise exception 'Bu test zaten gönderildi.';
  end if;
  if p_cevaplar is null or jsonb_typeof(p_cevaplar) <> 'array' then
    raise exception 'Cevaplar geçersiz.';
  end if;
  for e in select * from jsonb_array_elements(p_cevaplar) loop
    if jsonb_typeof(e) <> 'object' or jsonb_typeof(e -> 'soru_id') is distinct from 'string'
       or (e ->> 'soru_id') !~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
       or coalesce(jsonb_typeof(e -> 'secenek_id'), 'null') not in ('string', 'null') then
      raise exception 'Cevaplar geçersiz.';
    end if;
  end loop;
  if (select count(distinct e2 ->> 'soru_id') from jsonb_array_elements(p_cevaplar) e2) <> jsonb_array_length(p_cevaplar) then
    raise exception 'Cevaplar geçersiz.';
  end if;
  if exists (select 1 from jsonb_array_elements(p_cevaplar) e2
             where not exists (select 1 from egitim_test_items i where i.test_id = t.id and i.question_id = (e2 ->> 'soru_id')::uuid)) then
    raise exception 'Cevaplar bu teste ait değil.';
  end if;
  if exists (select 1 from jsonb_array_elements(p_cevaplar) e2
             join egitim_questions q on q.id = (e2 ->> 'soru_id')::uuid
             where nullif(e2 ->> 'secenek_id', '') is not null
               and not exists (select 1 from jsonb_array_elements(q.options) o where o ->> 'id' = e2 ->> 'secenek_id')) then
    raise exception 'Geçersiz seçenek.';
  end if;
  update egitim_test_items i set
      chosen_option = nullif(cv.sec, ''),
      correct = coalesce(nullif(cv.sec, '') = q.correct_option, false)
    from egitim_questions q
    left join (select (e2 ->> 'soru_id')::uuid as qid, e2 ->> 'secenek_id' as sec from jsonb_array_elements(p_cevaplar) e2) cv on true
    where i.test_id = t.id and q.id = i.question_id and cv.qid is not distinct from i.question_id;
  update egitim_test_items i set chosen_option = null, correct = false
    where i.test_id = t.id and i.correct is null;
  select count(*), count(*) filter (where correct) into n, c from egitim_test_items where test_id = t.id;
  puan := round(100.0 * c / n)::int;
  gecti := puan >= 80;
  if not gecti then
    select coalesce(array_agg(distinct q.subsection_id), '{}') into tekrar
      from egitim_test_items i join egitim_questions q on q.id = i.question_id
      join egitim_subsections s on s.id = q.subsection_id
      left join egitim_subsection_progress x on x.assignment_id = a.id and x.subsection_id = s.id
      where i.test_id = t.id and not i.correct and s.archived_at is null and not coalesce(x.excluded, false);
    update egitim_subsection_progress set round = round + 1, completed_at = null
      where assignment_id = a.id and subsection_id = any (tekrar) and not excluded;
    select coalesce(jsonb_agg(jsonb_build_object('id', s.id, 'baslik', s.title) order by s.sort_order, s.id), '[]'::jsonb) into tk
      from egitim_subsections s where s.id = any (tekrar);
  else
    update egitim_section_progress set test_passed_at = now()
      where assignment_id = a.id and section_id = t.section_id and test_passed_at is null;
  end if;
  update egitim_tests set submitted_at = now(), score = puan, passed = gecti, repeat_subsections = tekrar where id = t.id;
  return jsonb_build_object('puan', puan, 'gecti', gecti, 'tekrar', tk);
end $$;
revoke execute on function public.egitim_test_gonder(uuid, jsonb) from public, anon;
grant execute on function public.egitim_test_gonder(uuid, jsonb) to authenticated, service_role;

-- ===== Mentor onayı ve yayın sonrası kuralları =====
-- İç: atamanın sıradaki bölümü = programın arşivlenmemiş bölümlerinden bu atamada satırı olmayan, en küçük (sort_order, id) olan.
-- Bölüm sırası sonradan değişse de bitmiş bölümler (satırı olanlar) etkilenmez. Yoksa null. Yalnızca iç kullanım.
create function public.egitim_sonraki_bolum(p_assignment uuid) returns uuid
language sql stable security definer set search_path = public as $$
  select s.id from egitim_sections s
  join egitim_assignments a on a.id = p_assignment and a.program_id = s.program_id
  where s.archived_at is null
    and not exists (select 1 from egitim_section_progress sp where sp.assignment_id = a.id and sp.section_id = s.id)
  order by s.sort_order, s.id limit 1 $$;
revoke execute on function public.egitim_sonraki_bolum(uuid) from public, anon, authenticated;
grant execute on function public.egitim_sonraki_bolum(uuid) to service_role;

-- İç: bölümü atama için şimdi açar (hedef gün sayısı bugünden başlar). Satır varsa dokunmaz. Yalnızca iç kullanım.
create function public.egitim_bolum_ac(p_assignment uuid, p_section uuid) returns void
language sql security definer set search_path = public as $$
  insert into egitim_section_progress (assignment_id, section_id, opened_at, due_on)
  select p_assignment, s.id, now(), (now() at time zone 'Europe/Nicosia')::date + s.target_days
  from egitim_sections s where s.id = p_section
  on conflict (assignment_id, section_id) do nothing $$;
revoke execute on function public.egitim_bolum_ac(uuid, uuid) from public, anon, authenticated;
grant execute on function public.egitim_bolum_ac(uuid, uuid) to service_role;

-- Mentor onayı ("Tamam"): çağıran atamadaki mentor, yedek mentor (ikisi de hâlâ mentor grubunda) veya Yönetici / Manager olmalı ve
-- atamadaki kişi olmamalı (aksi halde 42501; olmayan atama için de aynı hata). Atama satırı kilitlenir; bölümün testi geçilmiş ve onay
-- verilmemiş olmalı. Onaydan sonra sıradaki bölüm: yayında ise hemen açılır ('acildi'), yayında değilse 'hazirlaniyor'
-- (yayınlanınca egitim_yayin_sonrasi açar), hiç yoksa atama 'tamamlandi' diye kapanır. İkinci çağrı hata verir.
create function public.egitim_mentor_tamam(p_assignment uuid, p_section uuid) returns text
language plpgsql security definer set search_path = public as $$
declare a egitim_assignments%rowtype; sp egitim_section_progress%rowtype; nxt egitim_sections%rowtype;
begin
  if my_role() is null or not egitim_mentor_gorebilir(p_assignment) then
    raise exception 'Bu işlem için yetkiniz yok.' using errcode = '42501';
  end if;
  select * into a from egitim_assignments where id = p_assignment for update;
  if not found or a.profile_id = auth.uid() then
    raise exception 'Bu işlem için yetkiniz yok.' using errcode = '42501';
  end if;
  if a.closed_reason = 'iptal' then
    raise exception 'Bu atama kapatıldı.';
  end if;
  if not exists (select 1 from profiles where id = a.profile_id and active) then
    raise exception 'Pasif kişi için onay verilemez.';
  end if;
  select * into sp from egitim_section_progress where assignment_id = a.id and section_id = p_section;
  if not found or sp.opened_at > now() then
    raise exception 'Bu bölüm henüz açılmadı.';
  end if;
  if sp.mentor_ok_at is not null then
    raise exception 'Bu bölüm zaten onaylandı.';
  end if;
  if sp.test_passed_at is null then
    raise exception 'Bölüm testi geçilmeden onay verilemez.';
  end if;
  update egitim_section_progress set mentor_ok_at = now(), mentor_ok_by = auth.uid() where id = sp.id;
  select * into nxt from egitim_sections where id = egitim_sonraki_bolum(a.id);
  if not found then
    update egitim_assignments set closed_at = now(), closed_reason = 'tamamlandi' where id = a.id;
    return 'tamamlandi';
  end if;
  if nxt.published_at is null then
    return 'hazirlaniyor';
  end if;
  perform egitim_bolum_ac(a.id, nxt.id);
  return 'acildi';
end $$;
revoke execute on function public.egitim_mentor_tamam(uuid, uuid) from public, anon;
grant execute on function public.egitim_mentor_tamam(uuid, uuid) to authenticated, service_role;

-- Mentorun listesi: çağıranın mentor veya yedek mentor olduğu AÇIK atamalar (Yönetici / Manager hepsini görür); pasif kişiler ve kendi ataması yok.
-- [{assignment_id, kisi: {id, ad, grup}, bolum: {id, baslik} | null, durum, puan, due_on, geciken, mentor_yok}]. bolum, atamanın onay bekleyen/devam eden
-- bölümüdür; sıradaki bölüm hazırlanıyorsa null ve durum 'hazirlaniyor' (yayında olmayan bölümün başlığı sızmaz). puan: o bölümün son gönderilen testi.
-- mentor_yok: ne mentor ne yedek mentor hâlâ aktif mentor grubunda (yalnızca Yönetici / Manager onaylayabilir). Sıra: onay bekleyen, geciken, ad.
create function public.egitim_mentor_listesi() returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare bugun date := (now() at time zone 'Europe/Nicosia')::date; res jsonb;
begin
  if my_role() is null then
    return '[]'::jsonb;
  end if;
  select coalesce(jsonb_agg(r.item order by r.sira, r.ad, r.aid), '[]'::jsonb) into res from (
    select a.id as aid, p.full_name as ad,
      case when d.durum = 'mentor_bekliyor' then 0 when d.durum = 'devam' and cur.due_on < bugun then 1 else 2 end as sira,
      jsonb_build_object(
        'assignment_id', a.id,
        'kisi', jsonb_build_object('id', p.id, 'ad', p.full_name, 'grup', p.user_group),
        'bolum', case when cur.section_id is not null then jsonb_build_object('id', s.id, 'baslik', s.title) end,
        'durum', d.durum,
        'puan', (select t.score from egitim_tests t
                 where t.assignment_id = a.id and t.section_id = cur.section_id and t.submitted_at is not null
                 order by t.attempt_no desc limit 1),
        'due_on', cur.due_on,
        'geciken', (d.durum = 'devam' and cur.due_on < bugun),
        'mentor_yok', not (egitim_mentor_olabilir(a.mentor_id) or egitim_mentor_olabilir(a.backup_mentor_id))) as item
    from egitim_assignments a
    join profiles p on p.id = a.profile_id and p.active
    left join lateral (select x.* from egitim_section_progress x
                       where x.assignment_id = a.id and x.mentor_ok_at is null order by x.opened_at desc limit 1) cur on true
    left join egitim_sections s on s.id = cur.section_id
    cross join lateral (select case when cur.section_id is null then 'hazirlaniyor'
                               else egitim_bolum_durumu(a.id, cur.section_id) end as durum) d
    where a.closed_at is null and a.profile_id <> auth.uid()
      and (wiki_is_editor() or ((a.mentor_id = auth.uid() or a.backup_mentor_id = auth.uid()) and egitim_mentor_olabilir(auth.uid())))
  ) r;
  return res;
end $$;
revoke execute on function public.egitim_mentor_listesi() from public, anon;
grant execute on function public.egitim_mentor_listesi() to authenticated, service_role;

-- Yayın sonrası kancası (v70'teki boş gövdenin yerine geçer; imza aynı, tarayıcı rollerine KAPALI). p_new_subsections: bu yayınla canlıya giren
-- alt bölümler. (a) Her yeni alt bölüm için, bu bölümde kendisinden SONRAKİ bir alt bölümü tamamlamış, testi geçmiş (bölümü bitirmiş
-- olanlar dahil: onay testi geçmeyi gerektirir) veya bir test başlatmış her AÇIK atamaya excluded satırı yazılır: ilerisini görmüş kişiye geriye dönük zorunluluk yüklenmez. Geride kalana satır
-- yazılmaz: yeni alt bölüm ona zorunludur. Kapalı atamalara dokunulmaz. (b) Bölüm yayındaysa, sıradaki bölümü bu bölüm olan ve açılmamış
-- bölümü bekleyen (tüm açılmış bölümleri onaylı) açık atamalarda bölüm şimdi açılır. Tekrar çağrılırsa bir şey değişmez.
create or replace function public.egitim_yayin_sonrasi(p_section uuid, p_new_subsections uuid[]) returns void
language plpgsql security definer set search_path = public as $$
declare sec egitim_sections%rowtype; a record;
begin
  select * into sec from egitim_sections where id = p_section;
  if not found or sec.archived_at is not null then
    return;
  end if;
  if coalesce(cardinality(p_new_subsections), 0) > 0 then
    insert into egitim_subsection_progress (assignment_id, subsection_id, excluded)
    select sp.assignment_id, n.id, true
    from egitim_section_progress sp
    join egitim_assignments x on x.id = sp.assignment_id and x.closed_at is null
    join egitim_subsections n on n.section_id = sp.section_id and n.id = any (p_new_subsections)
    where sp.section_id = p_section
      and (sp.test_passed_at is not null
           or exists (select 1 from egitim_tests t where t.assignment_id = sp.assignment_id and t.section_id = sp.section_id)
           or exists (select 1 from egitim_subsections l
                      join egitim_subsection_progress y on y.subsection_id = l.id and y.assignment_id = sp.assignment_id and y.completed_at is not null
                      where l.section_id = p_section and l.archived_at is null and (l.sort_order, l.id) > (n.sort_order, n.id)))
    on conflict (assignment_id, subsection_id) do nothing;
  end if;
  if sec.published_at is not null then
    for a in select x.id from egitim_assignments x
             where x.closed_at is null and x.program_id = sec.program_id
               and not exists (select 1 from egitim_section_progress y where y.assignment_id = x.id and y.mentor_ok_at is null)
               and egitim_sonraki_bolum(x.id) = sec.id
             for update of x
    loop
      perform egitim_bolum_ac(a.id, sec.id);
    end loop;
  end if;
end $$;

-- ===== Ders bildirimi ("Bu bilgi yanlış / anlamadım") =====
-- Aynı tablo, aynı yönetici listesi: bir bildirim ya bir Bilgi Merkezi sayfasına (page_id) ya da bir derse (subsection_id) aittir.
-- Personel ekler ama okuyamaz (wiki_feedback_read yalnızca Yönetici + Manager). Ders bildirimini yalnızca o dersi şu an görebilen kişi
-- ekler (kendi atamasında açık, sırası gelmiş alt bölüm); kilitli, sırası gelmemiş, arşivli ve başkasının atamasındaki ders reddedilir.
alter table public.wiki_feedback alter column page_id drop not null;
alter table public.wiki_feedback add column subsection_id uuid references public.egitim_subsections(id) on delete cascade;
alter table public.wiki_feedback add constraint wiki_feedback_hedef check ((page_id is not null) <> (subsection_id is not null));
create index wiki_feedback_subsection_idx on public.wiki_feedback (subsection_id) where subsection_id is not null;
grant insert (page_id, subsection_id, kind, note) on public.wiki_feedback to authenticated;
drop policy wiki_feedback_add on public.wiki_feedback;
create policy wiki_feedback_add on public.wiki_feedback for insert to authenticated
  with check ((select my_role()) is not null and created_by = (select auth.uid())
    and ((page_id is not null and exists (select 1 from public.wiki_pages p where p.id = page_id and p.archived_at is null))
      or (subsection_id is not null and (select egitim_ders_gorebilir(subsection_id)))));

-- ===== Ders fotoğrafları =====
-- Personel, görebildiği bir dersin (kendi atamasında açık, sırası gelmiş, arşivsiz alt bölüm) YAYINLANMIŞ içeriğinde geçen fotoğrafı okur.
-- Yalnızca taslakta olan fotoğraf, kilitli bölüm ve başkasının dersi okunmaz. egitim_subsections'a personelin doğrudan okuması yoktur;
-- bu yüzden bakışı güvenli (security definer) bir işlev yapar ve yalnızca çağıranın görebildiği bir fotoğraf için true döner.
create function public.egitim_foto_okunabilir(p_name text) returns boolean
language sql stable security definer set search_path = public as $$
  select my_role() is not null and exists (
    select 1 from egitim_subsections s
    where s.archived_at is null
      and s.blocks @> jsonb_build_array(jsonb_build_object('type', 'image', 'path', p_name))
      and egitim_ders_gorebilir(s.id)) $$;
revoke execute on function public.egitim_foto_okunabilir(text) from public, anon;
grant execute on function public.egitim_foto_okunabilir(text) to authenticated, service_role;

drop policy "egitim_foto_okuma" on storage.objects;
create policy "egitim_foto_okuma" on storage.objects for select to authenticated
  using (bucket_id = 'egitim-foto' and ((select public.wiki_is_editor()) or (select public.egitim_foto_okunabilir(objects.name))));

-- ===== v84: Eğitim (onboarding) 3. aşama — rapor ve menü rozeti (migration_v84.sql ile aynı) =====
-- ===== İç yardımcılar (tarayıcıya KAPALI) =====
-- Gecikme kuralı TEK yerde: bölüm "devam" durumunda (test geçilmemiş) ve hedef tarihi bugünden (Europe/Nicosia) önceyse gecikmiştir.
-- Testi geçip mentor onayı bekleyen, henüz başlamamış, hazırlanıyor ve tamamlanmış bölüm asla geciken sayılmaz. İzin günleri düşülmez.
create function public.egitim_geciken_mi(p_durum text, p_due_on date) returns boolean
language sql stable set search_path = public as $$
  select coalesce(p_durum = 'devam' and p_due_on < (now() at time zone 'Europe/Nicosia')::date, false) $$;
revoke execute on function public.egitim_geciken_mi(text, date) from public, anon, authenticated;
grant execute on function public.egitim_geciken_mi(text, date) to service_role;

-- Bir atamanın şu anki durumu. Durum SAKLANMAZ, türetilir. Dönüş (atama yoksa null):
-- {durum: 'tamamlandi' | 'mentor_bekliyor' | 'geciken' | 'devam' | 'hazirlaniyor' | 'baslamadi' | 'iptal',
--  bolum_durumu: egitim_bolum_durumu çıktısı ('devam' | 'mentor_bekliyor' | 'kilitli' | 'hazirlaniyor') veya kapalı atamada null,
--  bolum: {id, baslik, sira, toplam} | null, due_on, geciken, puan}
-- bolum = atamanın açılmış ama mentor onayı almamış (en son açılan) bölümüdür; sira, programın arşivlenmemiş bölümleri içindeki yeridir.
-- Açık atamada onaysız açılmış bölüm yoksa sıradaki bölüm hazırlanıyordur ('hazirlaniyor', bölüm null). Başlangıcı gelmemiş bölüm 'baslamadi'.
-- puan: o bölümün son gönderilen testinin puanı. Yalnızca iç kullanım.
create function public.egitim_durum_hesapla(p_assignment uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare a egitim_assignments%rowtype; cur egitim_section_progress%rowtype; sec egitim_sections%rowtype;
  bd text; v_sira int; v_toplam int; v_gec boolean; v_durum text; v_puan int;
begin
  select * into a from egitim_assignments where id = p_assignment;
  if not found then
    return null;
  end if;
  if a.closed_reason in ('iptal', 'tamamlandi') then
    return jsonb_build_object('durum', a.closed_reason, 'bolum_durumu', null, 'bolum', null, 'due_on', null, 'geciken', false, 'puan', null);
  end if;
  select * into cur from egitim_section_progress where assignment_id = a.id and mentor_ok_at is null order by opened_at desc limit 1;
  if not found then
    return jsonb_build_object('durum', 'hazirlaniyor', 'bolum_durumu', 'hazirlaniyor', 'bolum', null, 'due_on', null, 'geciken', false, 'puan', null);
  end if;
  select * into sec from egitim_sections where id = cur.section_id;
  bd := egitim_bolum_durumu(a.id, cur.section_id);
  v_gec := egitim_geciken_mi(bd, cur.due_on);
  v_durum := case when v_gec then 'geciken' when bd = 'kilitli' then 'baslamadi' else bd end;
  select count(*) filter (where (s.sort_order, s.id) <= (sec.sort_order, sec.id)), count(*) into v_sira, v_toplam
    from egitim_sections s where s.program_id = a.program_id and s.archived_at is null;
  select t.score into v_puan from egitim_tests t
    where t.assignment_id = a.id and t.section_id = cur.section_id and t.submitted_at is not null
    order by t.attempt_no desc limit 1;
  return jsonb_build_object('durum', v_durum, 'bolum_durumu', bd,
    'bolum', jsonb_build_object('id', sec.id, 'baslik', sec.title, 'sira', v_sira, 'toplam', v_toplam),
    'due_on', cur.due_on, 'geciken', v_gec, 'puan', v_puan);
end $$;
revoke execute on function public.egitim_durum_hesapla(uuid) from public, anon, authenticated;
grant execute on function public.egitim_durum_hesapla(uuid) to service_role;

-- ===== Aşama 2 işlevleri aynı hesabı kullanır (çıktıları değişmez) =====
create or replace function public.egitim_benim() returns jsonb
language plpgsql security definer set search_path = public as $$
declare a egitim_assignments%rowtype; pg egitim_programs%rowtype; s record; sp egitim_section_progress%rowtype;
  bugun date := (now() at time zone 'Europe/Nicosia')::date;
  v_durum text; secs jsonb := '[]'::jsonb; n int; done int; v_mentor jsonb; v_yedek jsonb; v_row boolean; item jsonb;
begin
  if my_role() is null then
    return null;
  end if;
  select * into a from egitim_assignments where profile_id = auth.uid()
    order by (closed_at is null) desc, coalesce(closed_at, created_at) desc, id limit 1;
  if not found then
    return null;
  end if;
  select * into pg from egitim_programs where id = a.program_id;
  select jsonb_build_object('id', p.id, 'ad', p.full_name) into v_mentor from profiles p where p.id = a.mentor_id;
  select jsonb_build_object('id', p.id, 'ad', p.full_name) into v_yedek from profiles p where p.id = a.backup_mentor_id;
  if a.closed_reason is distinct from 'iptal' then
    for s in select * from egitim_sections where program_id = a.program_id and archived_at is null order by sort_order, id loop
      v_durum := egitim_bolum_durumu(a.id, s.id);
      select * into sp from egitim_section_progress where assignment_id = a.id and section_id = s.id;
      v_row := found;
      if a.closed_at is not null and not v_row then
        continue;
      end if;
      if s.published_at is null and v_durum <> 'hazirlaniyor' then
        continue;
      end if;
      if v_durum = 'hazirlaniyor' then
        secs := secs || jsonb_build_object('id', s.id, 'baslik', null, 'durum', v_durum, 'due_on', null, 'kalan_gun', null,
          'geciken', false, 'acilis', null, 'alt_bolum_sayisi', 0, 'tamamlanan', 0);
        continue;
      end if;
      select count(*), count(*) filter (where x.completed_at is not null) into n, done
        from egitim_subsections ss
        left join egitim_subsection_progress x on x.assignment_id = a.id and x.subsection_id = ss.id
        where ss.section_id = s.id and ss.archived_at is null and not coalesce(x.excluded, false);
      item := jsonb_build_object('id', s.id, 'baslik', s.title, 'durum', v_durum,
        'due_on', case when v_row then sp.due_on end,
        'kalan_gun', case when v_durum = 'devam' then sp.due_on - bugun end,
        'geciken', egitim_geciken_mi(v_durum, case when v_row then sp.due_on end),
        'acilis', case when v_row and sp.opened_at > now() then (sp.opened_at at time zone 'Europe/Nicosia')::date end,
        'alt_bolum_sayisi', n, 'tamamlanan', done);
      secs := secs || item;
    end loop;
  end if;
  return jsonb_build_object('assignment_id', a.id, 'program_id', pg.id, 'program', pg.name,
    'durum', case when a.closed_reason is null then 'devam' else a.closed_reason end,
    'mentor', v_mentor, 'yedek', v_yedek, 'baslangic', a.start_date, 'bolumler', secs);
end $$;
revoke execute on function public.egitim_benim() from public, anon;
grant execute on function public.egitim_benim() to authenticated, service_role;

-- Mentorun listesi: çağıranın mentor veya yedek mentor olduğu AÇIK atamalar (Yönetici / Manager hepsini görür); pasif kişiler ve kendi ataması yok.
-- [{assignment_id, kisi: {id, ad, grup}, bolum: {id, baslik} | null, durum, puan, due_on, geciken, mentor_yok}]. bolum, atamanın onay bekleyen/devam eden
-- bölümüdür; sıradaki bölüm hazırlanıyorsa null ve durum 'hazirlaniyor' (yayında olmayan bölümün başlığı sızmaz). puan: o bölümün son gönderilen testi.
-- mentor_yok: ne mentor ne yedek mentor hâlâ aktif mentor grubunda (yalnızca Yönetici / Manager onaylayabilir). Sıra: onay bekleyen, geciken, ad.
-- Durum ve gecikme egitim_durum_hesapla'dan gelir (rapor ve rozetle aynı hesap).
create or replace function public.egitim_mentor_listesi() returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare res jsonb;
begin
  if my_role() is null then
    return '[]'::jsonb;
  end if;
  select coalesce(jsonb_agg(r.item order by r.sira, r.ad, r.aid), '[]'::jsonb) into res from (
    select a.id as aid, p.full_name as ad,
      case when h.d ->> 'bolum_durumu' = 'mentor_bekliyor' then 0 when (h.d ->> 'geciken')::boolean then 1 else 2 end as sira,
      jsonb_build_object(
        'assignment_id', a.id,
        'kisi', jsonb_build_object('id', p.id, 'ad', p.full_name, 'grup', p.user_group),
        'bolum', case when jsonb_typeof(h.d -> 'bolum') = 'object'
                      then jsonb_build_object('id', h.d #>> '{bolum,id}', 'baslik', h.d #>> '{bolum,baslik}') end,
        'durum', h.d ->> 'bolum_durumu',
        'puan', (h.d ->> 'puan')::int,
        'due_on', h.d ->> 'due_on',
        'geciken', (h.d ->> 'geciken')::boolean,
        'mentor_yok', not (egitim_mentor_olabilir(a.mentor_id) or egitim_mentor_olabilir(a.backup_mentor_id))) as item
    from egitim_assignments a
    join profiles p on p.id = a.profile_id and p.active
    cross join lateral (select egitim_durum_hesapla(a.id) as d) h
    where a.closed_at is null and a.profile_id <> auth.uid()
      and (wiki_is_editor() or ((a.mentor_id = auth.uid() or a.backup_mentor_id = auth.uid()) and egitim_mentor_olabilir(auth.uid())))
  ) r;
  return res;
end $$;
revoke execute on function public.egitim_mentor_listesi() from public, anon;
grant execute on function public.egitim_mentor_listesi() to authenticated, service_role;

-- ===== Rapor =====
-- Yönetici / Manager: tüm atamalar; mentor / yedek mentor: yalnızca kendi personeli (kendi ataması hariç); diğerleri boş liste.
-- Kişi başına tek satır: açık atama, yoksa en son tamamlanan. İptal edilen atamalar ve pasif kişiler yoktur.
-- [{assignment_id, profile_id, ad, grup, program, mentor_ad, yedek_ad, mentor_yok, durum, bolum: {id, baslik, sira, toplam} | null, due_on, geciken, puan}]
-- durum: 'mentor_bekliyor' | 'geciken' | 'devam' | 'baslamadi' | 'hazirlaniyor' | 'tamamlandi'. Onay bekleyen geciken sayılmaz.
-- grup: kişinin şu anki grubu. mentor_yok yalnızca AÇIK atamada anlamlıdır. Sıra: onay bekleyenler, gecikenler, devam edenler, diğerleri; sonra ad.
create function public.egitim_rapor() returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare res jsonb; v_editor boolean;
begin
  if my_role() is null then
    return '[]'::jsonb;
  end if;
  v_editor := wiki_is_editor();
  select coalesce(jsonb_agg(r.item order by r.sira, r.ad, r.aid), '[]'::jsonb) into res from (
    select a.id as aid, p.full_name as ad,
      case h.d ->> 'durum' when 'mentor_bekliyor' then 0 when 'geciken' then 1 when 'devam' then 2 else 3 end as sira,
      jsonb_build_object(
        'assignment_id', a.id,
        'profile_id', p.id,
        'ad', p.full_name,
        'grup', p.user_group,
        'program', pg.name,
        'mentor_ad', m.full_name,
        'yedek_ad', y.full_name,
        'mentor_yok', (a.closed_at is null and not (egitim_mentor_olabilir(a.mentor_id) or egitim_mentor_olabilir(a.backup_mentor_id))),
        'durum', h.d ->> 'durum',
        'bolum', h.d -> 'bolum',
        'due_on', h.d ->> 'due_on',
        'geciken', (h.d ->> 'geciken')::boolean,
        'puan', (h.d ->> 'puan')::int) as item
    from (select distinct on (x.profile_id) x.* from egitim_assignments x
          where x.closed_reason is distinct from 'iptal'
          order by x.profile_id, (x.closed_at is null) desc, coalesce(x.closed_at, x.created_at) desc, x.id) a
    join profiles p on p.id = a.profile_id and p.active
    join egitim_programs pg on pg.id = a.program_id
    left join profiles m on m.id = a.mentor_id
    left join profiles y on y.id = a.backup_mentor_id
    cross join lateral (select egitim_durum_hesapla(a.id) as d) h
    where v_editor
      or (a.profile_id <> auth.uid() and (a.mentor_id = auth.uid() or a.backup_mentor_id = auth.uid()) and egitim_mentor_olabilir(auth.uid()))
  ) r;
  return res;
end $$;
revoke execute on function public.egitim_rapor() from public, anon;
grant execute on function public.egitim_rapor() to authenticated, service_role;

-- ===== Menü rozeti =====
-- "Sizden işlem bekleyen" sayı: kendi AÇIK atamasında geciken bölüm (0 veya 1) + mentor / yedek mentor olduğu, onay bekleyen bölümlerin sayısı
-- (pasif kişiler ve kendi ataması sayılmaz). Yönetici ve Manager için 0: onlar durumu raporda görür. Bildirim gönderilmez, yalnızca sayıdır.
create function public.egitim_rozet() returns int
language plpgsql stable security definer set search_path = public as $$
begin
  if my_role() is null or wiki_is_editor() then
    return 0;
  end if;
  return (
    (select count(*) from egitim_assignments a
      where a.profile_id = auth.uid() and a.closed_at is null and egitim_durum_hesapla(a.id) ->> 'durum' = 'geciken')
    + (select count(*) from egitim_assignments a join profiles p on p.id = a.profile_id and p.active
        where egitim_mentor_olabilir(auth.uid()) and a.closed_at is null and a.profile_id <> auth.uid()
          and (a.mentor_id = auth.uid() or a.backup_mentor_id = auth.uid())
          and egitim_durum_hesapla(a.id) ->> 'durum' = 'mentor_bekliyor')
  )::int;
end $$;
revoke execute on function public.egitim_rozet() from public, anon;
grant execute on function public.egitim_rozet() to authenticated, service_role;

-- ===== v85: Personel ayrıldı <-> kullanıcı pasif (migration_v85.sql ile aynı) =====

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

-- ===== v86: Envanter takibi (migration_v86.sql ile aynı) =====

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


-- ===== v87: grup görevi üretimi istisnası =====
-- v86 tanımı + app.group_gen istisnası (yalnız alan değiştirme yasağı için; diğer korumalar kalır)
create or replace function public.guard_task_update() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is not null and my_role() is null then raise exception 'Hesap pasif.'; end if;
  -- app.group_gen: generate_group_tasks işlem süresince koyar
  if my_role() = 'receptionist' then
    if current_setting('app.group_gen', true) is distinct from '1' and (new.title is distinct from old.title or new.description is distinct from old.description
       or new.category_id is distinct from old.category_id or new.shift is distinct from old.shift
       or new.assignee is distinct from old.assignee or new.due_date is distinct from old.due_date
       or new.due_at is distinct from old.due_at or new.template_id is distinct from old.template_id
       or new.kind is distinct from old.kind or new.group_id is distinct from old.group_id
       or new.rule_id is distinct from old.rule_id or new.allowed_groups is distinct from old.allowed_groups
       or new.link is distinct from old.link) then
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


-- ===== v88: envanter canlı yenileme ve üzerine yazma denetimi =====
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


-- ===== v89: envanter yetki ve veri düzeltmeleri =====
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

-- ===== v90: Eğitim (onboarding) 4. aşama — düzenli eğitim: tekrar atamaları ve "tekrar okunmalı" işareti (migration_v90.sql ile aynı) =====
-- ===== egitim_assignments: tekrar atamaları =====
-- kind = 'program': Aşama 2'nin kişi başına tek açık program ataması (davranış aynı). kind = 'tekrar': tek bir bölümün yeniden yapılması;
-- mentoru ve yedeği yoktur, mentor onayı gerekmez, test geçilince atama kapanır. reason: 'periyot' (aralık doldu / yaklaştı) | 'okunmali' (yönetici işaretledi).
alter table public.egitim_assignments
  add column kind text not null default 'program',
  add column section_id uuid references public.egitim_sections(id),
  add column reason text;
alter table public.egitim_assignments
  add constraint egitim_assignments_kind_gecerli check (kind in ('program', 'tekrar')),
  add constraint egitim_assignments_neden_gecerli check (reason is null or reason in ('periyot', 'okunmali')),
  add constraint egitim_assignments_kind_alanlari check (
    (kind = 'program' and section_id is null and reason is null)
    or (kind = 'tekrar' and section_id is not null and reason is not null and mentor_id is null and backup_mentor_id is null));
-- Kişi başına tek AÇIK program kuralı yalnızca program atamaları içindir; tekrar, kişi ve bölüm başına tek açık olur.
drop index public.egitim_assignments_acik_kisi;
create unique index egitim_assignments_acik_kisi on public.egitim_assignments (profile_id) where closed_at is null and kind = 'program';
create unique index egitim_assignments_acik_tekrar on public.egitim_assignments (profile_id, section_id) where closed_at is null and kind = 'tekrar';
create index egitim_assignments_tekrar_bolum on public.egitim_assignments (section_id) where kind = 'tekrar';

-- ===== egitim_sections: tekrar aralığı =====
-- Boş = bu bölüm tekrar edilmez. Ay sayısı, bölümün mentor onayıyla tamamlandığı günden sayılır. Değişiklik v70'in denetim tetikleyicisiyle kayda geçer.
alter table public.egitim_sections add column repeat_months int check (repeat_months between 1 and 60);

-- ===== "Tekrar okunmalı" işaretleri =====
-- Bir prosedür önemli ölçüde değişince yönetici bölümü işaretler; işaretten ÖNCE o bölümü bitirmiş herkes tekrar okur. due_on, işaret günü artı
-- bölümün hedef gün sayısıdır ve bir kez hesaplanır. İşaret silinmez, geri alınır (cancelled_*); tablonun kendisi kayıttır (ayrı denetim tetikleyicisi yok).
-- Tarayıcı yalnızca Yönetici + Manager okur; yazma yalnızca işlevlerle olur.
create table public.egitim_tekrar_isaretleri (
  id uuid primary key default gen_random_uuid(),
  section_id uuid not null references public.egitim_sections(id),
  marked_at timestamptz not null default now(),
  marked_by uuid not null default auth.uid() references public.profiles(id),
  note text not null check (char_length(note) between 1 and 300),
  due_on date not null,
  cancelled_at timestamptz,
  cancelled_by uuid references public.profiles(id),
  constraint egitim_tekrar_isaretleri_iptal check ((cancelled_at is null) = (cancelled_by is null))
);
create index egitim_tekrar_isaretleri_bolum on public.egitim_tekrar_isaretleri (section_id, marked_at desc);
alter table public.egitim_tekrar_isaretleri enable row level security;
revoke all on public.egitim_tekrar_isaretleri from public, anon, authenticated;
grant select on public.egitim_tekrar_isaretleri to authenticated;
grant all on public.egitim_tekrar_isaretleri to service_role;
create policy egitim_tekrar_isaretleri_read on public.egitim_tekrar_isaretleri for select to authenticated
  using ((select my_role()) is not null and (select wiki_is_editor()));

-- ===== Durum hesabı (türetilir, saklanmaz) =====
-- İç işlev: yalnızca service_role (ve onu çağıran security definer işlevler) kullanır; tarayıcı çağıramaz.
-- Satır = (kişi, bölüm) için "bu bölümü en az bir kez bitirmiş ve şu an tekrar kapsamında olan" kayıt.
-- Son tamamlanma = program atamasındaki mentor onayı (iptal edilmiş atamalar sayılmaz) ya da tamamlanmış tekrarın test geçme anı; en yenisi, Nicosia gününe çevrilir.
-- Vade = son tamamlanma günü + bölümün tekrar aralığı (ay; ay sonu taşarsa ayın son günü). Aralık yoksa vade yoktur ve durum 'guncel' kalır.
-- Durum: 'okunmali' (iptal edilmemiş en yeni işaret son tamamlanmadan SONRA atılmış), 'doldu' (bugün > vade), 'yaklasiyor' (vade - bugün <= 30; vade günü dahil), 'guncel'.
-- Uygunluk: kişi aktif; bölüm yayında ve arşivsiz; programı arşivsiz; kişinin grubu programın grubu (ya da o bölümde açık tekrarı var: grup sonradan değişse de başlamış tekrar görünür kalır).
-- p_ay_kullan = true iken kayıtlı aralık yerine p_ay kullanılır (yöneticinin kaydetmeden önizlemesi). p_bugun yalnızca testler içindir; boşsa Nicosia günü.
create or replace function public.egitim_tekrar_durumlari(
  p_profile uuid default null,
  p_section uuid default null,
  p_ay_kullan boolean default false,
  p_ay int default null,
  p_bugun date default null
) returns table (
  profile_id uuid,
  section_id uuid,
  son_tamamlanma date,
  vade date,
  durum text,
  isaret_id uuid,
  assignment_id uuid
)
language plpgsql stable security definer set search_path = public as $$
#variable_conflict use_column
declare
  v_bugun date := coalesce(p_bugun, (now() at time zone 'Europe/Nicosia')::date);
begin
  return query
  with bitirme as (
    select a.profile_id, sp.section_id, sp.mentor_ok_at as zaman
      from public.egitim_assignments a
      join public.egitim_section_progress sp on sp.assignment_id = a.id
     where a.kind = 'program' and sp.mentor_ok_at is not null and a.closed_reason is distinct from 'iptal'
    union all
    select a.profile_id, sp.section_id, sp.test_passed_at
      from public.egitim_assignments a
      join public.egitim_section_progress sp on sp.assignment_id = a.id
     where a.kind = 'tekrar' and a.closed_reason = 'tamamlandi' and sp.test_passed_at is not null
  ),
  son as (
    select b.profile_id, b.section_id, max(b.zaman) as zaman
      from bitirme b
     where (p_profile is null or b.profile_id = p_profile)
       and (p_section is null or b.section_id = p_section)
     group by b.profile_id, b.section_id
  ),
  uygun as (
    select s.profile_id, s.section_id, s.zaman,
           (s.zaman at time zone 'Europe/Nicosia')::date as gun,
           case when p_ay_kullan then p_ay else sec.repeat_months end as ay,
           t.id as tekrar_id
      from son s
      join public.profiles p on p.id = s.profile_id and p.active
      join public.egitim_sections sec on sec.id = s.section_id and sec.published_at is not null and sec.archived_at is null
      join public.egitim_programs pr on pr.id = sec.program_id and pr.archived_at is null
      left join public.egitim_assignments t
        on t.profile_id = s.profile_id and t.section_id = s.section_id and t.kind = 'tekrar' and t.closed_at is null
     where p.user_group = pr.user_group or t.id is not null
  ),
  vadeli as (
    select u.*,
           case when u.ay is null then null else (u.gun + make_interval(months => u.ay))::date end as aralik_vade
      from uygun u
  ),
  isaretli as (
    select v.*, m.id as m_id, m.due_on as m_due
      from vadeli v
      left join lateral (
        select m1.id, m1.due_on, m1.marked_at
          from public.egitim_tekrar_isaretleri m1
         where m1.section_id = v.section_id and m1.cancelled_at is null
         order by m1.marked_at desc, m1.id
         limit 1
      ) m on m.marked_at > v.zaman
  )
  select i.profile_id, i.section_id, i.gun,
         case when i.m_id is not null then least(i.aralik_vade, i.m_due) else i.aralik_vade end,
         case
           when i.m_id is not null then 'okunmali'
           when i.aralik_vade is not null and v_bugun > i.aralik_vade then 'doldu'
           when i.aralik_vade is not null and i.aralik_vade - v_bugun <= 30 then 'yaklasiyor'
           else 'guncel'
         end,
         i.m_id, i.tekrar_id
    from isaretli i;
end $$;
revoke execute on function public.egitim_tekrar_durumlari(uuid, uuid, boolean, int, date) from public, anon, authenticated;
grant execute on function public.egitim_tekrar_durumlari(uuid, uuid, boolean, int, date) to service_role;

-- ===== Yönetici işlevleri (yalnızca Yönetici + Manager) =====
-- Yetki denetimi her iş kuralı denetiminden önce yapılır: yetkisiz çağıran bölümün var olup olmadığını bile öğrenemez.

-- Bölümün tekrar aralığı (ay). Boş değer aralığı kaldırır (bölüm tekrar edilmez). Değişiklik v70'in denetim tetikleyicisiyle kayda geçer.
create function public.egitim_tekrar_ayarla(p_section uuid, p_ay int) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not wiki_is_editor() then
    raise exception 'Bu işlem için yetkiniz yok.' using errcode = '42501';
  end if;
  if not exists (select 1 from egitim_sections where id = p_section and archived_at is null) then
    raise exception 'Bölüm bulunamadı.';
  end if;
  if p_ay is not null and (p_ay < 1 or p_ay > 60) then
    raise exception 'Tekrar aralığı 1 ile 60 ay arasında olmalı.';
  end if;
  update egitim_sections set repeat_months = p_ay where id = p_section;
end $$;
revoke execute on function public.egitim_tekrar_ayarla(uuid, int) from public, anon;
grant execute on function public.egitim_tekrar_ayarla(uuid, int) to authenticated, service_role;

-- Kaydetmeden önizleme: bu aralık seçilseydi bölümü bitirmiş kişilerin kaçı güncel / yaklaşan / dolan / okunmalı olurdu.
-- Hiçbir şey yazmaz. bitiren = tüm satırlar (dört sayının toplamı); ekranda ilk dördü gösterilir, okunmali toplamın tutması içindir.
create function public.egitim_tekrar_onizle(p_section uuid, p_ay int) returns jsonb
language plpgsql security definer set search_path = public as $$
declare r jsonb;
begin
  if not wiki_is_editor() then
    raise exception 'Bu işlem için yetkiniz yok.' using errcode = '42501';
  end if;
  if not exists (select 1 from egitim_sections where id = p_section and archived_at is null) then
    raise exception 'Bölüm bulunamadı.';
  end if;
  if p_ay is not null and (p_ay < 1 or p_ay > 60) then
    raise exception 'Tekrar aralığı 1 ile 60 ay arasında olmalı.';
  end if;
  select jsonb_build_object(
           'bitiren', count(*),
           'guncel', count(*) filter (where d.durum = 'guncel'),
           'yaklasan', count(*) filter (where d.durum = 'yaklasiyor'),
           'dolan', count(*) filter (where d.durum = 'doldu'),
           'okunmali', count(*) filter (where d.durum = 'okunmali'))
    into r
    from egitim_tekrar_durumlari(null, p_section, true, p_ay) d;
  return r;
end $$;
revoke execute on function public.egitim_tekrar_onizle(uuid, int) from public, anon;
grant execute on function public.egitim_tekrar_onizle(uuid, int) to authenticated, service_role;

-- "Tekrar okunmalı": bölümü işaretten ÖNCE bitirmiş herkes (durum satırı olan herkes) bölümü yeniden yapar. Dönen sayı o kişi sayısıdır.
-- Henüz mentor onayı almamış (tamamlanması olmayan) kişi sayıya girmez ve etkilenmez: ilk onboarding'ini zaten yeni içerikle bitirecektir.
-- due_on = bugün (Nicosia) + bölümün hedef gün sayısı; işaret anında bir kez hesaplanır. Not baştan ve sondan tüm boşluklardan (satır sonu, sekme dahil)
-- kırpılır; kırpılmış hâli 1-300 karakter olmalıdır.
create function public.egitim_tekrar_isaretle(p_section uuid, p_not text) returns int
language plpgsql security definer set search_path = public as $$
declare sec egitim_sections%rowtype; v_not text := regexp_replace(coalesce(p_not, ''), '^\s+|\s+$', '', 'g'); n int;
begin
  if not wiki_is_editor() then
    raise exception 'Bu işlem için yetkiniz yok.' using errcode = '42501';
  end if;
  select * into sec from egitim_sections where id = p_section and published_at is not null and archived_at is null;
  if not found then
    raise exception 'Bölüm yayında değil.';
  end if;
  if char_length(v_not) < 1 or char_length(v_not) > 300 then
    raise exception 'Not 1 ile 300 karakter arasında olmalı.';
  end if;
  select count(*) into n from egitim_tekrar_durumlari(null, p_section);
  if n = 0 then
    raise exception 'Bu bölümü bitirmiş kimse yok.';
  end if;
  insert into egitim_tekrar_isaretleri (section_id, marked_by, note, due_on)
    values (p_section, auth.uid(), v_not, (now() at time zone 'Europe/Nicosia')::date + sec.target_days);
  return n;
end $$;
revoke execute on function public.egitim_tekrar_isaretle(uuid, text) from public, anon;
grant execute on function public.egitim_tekrar_isaretle(uuid, text) to authenticated, service_role;

-- İşareti geri alır: satır silinmez, iptal eden ve zaman yazılır. Başlamış tekrarlara dokunmaz (kişi başladığı tekrarı bitirebilir).
create function public.egitim_tekrar_isareti_iptal(p_mark uuid) returns void
language plpgsql security definer set search_path = public as $$
declare m egitim_tekrar_isaretleri%rowtype;
begin
  if not wiki_is_editor() then
    raise exception 'Bu işlem için yetkiniz yok.' using errcode = '42501';
  end if;
  select * into m from egitim_tekrar_isaretleri where id = p_mark for update;
  if not found then
    raise exception 'İşaret bulunamadı.';
  end if;
  if m.cancelled_at is not null then
    raise exception 'İşaret zaten geri alınmış.';
  end if;
  update egitim_tekrar_isaretleri set cancelled_at = now(), cancelled_by = auth.uid() where id = p_mark;
end $$;
revoke execute on function public.egitim_tekrar_isareti_iptal(uuid) from public, anon;
grant execute on function public.egitim_tekrar_isareti_iptal(uuid) to authenticated, service_role;

-- ===== Program kopyalama: tekrar aralığı da kopyalanır =====
-- v70'teki işlevin aynısı; tek fark: yeni bölümün repeat_months değeri kaynaktan gelir. İşaretler (egitim_tekrar_isaretleri) kopyalanmaz.
create or replace function public.egitim_program_kopyala(p_from_group text, p_to_group text) returns uuid
language plpgsql security definer set search_path = public as $$
declare src egitim_programs%rowtype; dst egitim_programs%rowtype; r egitim_sections%rowtype; sid uuid; so int := 0; b jsonb;
begin
  if not wiki_is_editor() then
    raise exception 'Bu işlem için yetkiniz yok.' using errcode = '42501';
  end if;
  if p_from_group is null or p_to_group is null then
    raise exception 'Kaynak ve hedef pozisyon seçilmeli.';
  end if;
  if p_from_group = p_to_group then
    raise exception 'Kaynak ve hedef pozisyon aynı olamaz.';
  end if;
  if p_to_group not in ('supervisor','shift_leader','receptionist','santralist','rezidans','bellboy','bellcaptain','buggy') then
    raise exception 'Bu pozisyon için eğitim programı oluşturulamaz.';
  end if;
  select * into src from egitim_programs where user_group = p_from_group and archived_at is null;
  if not found then
    raise exception 'Kaynak pozisyonun eğitim programı yok.';
  end if;
  if not exists (select 1 from egitim_sections where program_id = src.id and archived_at is null and published_at is not null) then
    raise exception 'Kaynak programda yayınlanmış bölüm yok.';
  end if;
  select * into dst from egitim_programs where user_group = p_to_group and archived_at is null for update;
  if found then
    if exists (select 1 from egitim_sections where program_id = dst.id and archived_at is null) then
      raise exception 'Hedef pozisyonun dolu bir programı var; üzerine yazılmaz.';
    end if;
  else
    insert into egitim_programs (user_group) values (p_to_group) returning * into dst;
  end if;
  for r in select * from egitim_sections
           where program_id = src.id and archived_at is null and published_at is not null order by sort_order, id loop
    so := so + 1;
    b := jsonb_build_object('title', r.title, 'target_days', r.target_days, 'test_size', r.test_size, 'subsections', coalesce((
      select jsonb_agg(jsonb_build_object('id', gen_random_uuid(), 'title', ss.title, 'blocks', ss.blocks, 'questions', coalesce((
          select jsonb_agg(jsonb_build_object('id', gen_random_uuid(), 'text', q.body, 'options', q.options, 'correct', q.correct_option,
                                              'test_only', q.test_only) order by q.sort_order, q.id)
          from egitim_questions q where q.subsection_id = ss.id and q.archived_at is null), '[]'::jsonb))
        order by ss.sort_order, ss.id)
      from egitim_subsections ss where ss.section_id = r.id and ss.archived_at is null), '[]'::jsonb));
    insert into egitim_sections (program_id, title, sort_order, target_days, test_size, repeat_months)
      values (dst.id, r.title, so, r.target_days, r.test_size, r.repeat_months) returning id into sid;
    insert into egitim_drafts (section_id, body) values (sid, b);
  end loop;
  return dst.id;
end $$;
revoke execute on function public.egitim_program_kopyala(text, text) from public, anon;
grant execute on function public.egitim_program_kopyala(text, text) to authenticated, service_role;

-- ===== Personel: kendi tekrar eğitimleri =====
-- Çağıranın tekrar kapsamındaki bölümleri: yaklaşan, dolan, "okunmalı" ve başlamış tekrarlar (güncel olan ama tekrarı açık olan da listelenir).
-- Güncel ve tekrarı açık olmayan bölüm görünmez. Sıra: vade artan (vadesizler sonda), sonra bölüm adı. kalan = vade - bugün (Nicosia günü) sunucuda hesaplanır.
-- isaret_notu yalnızca durum 'okunmali' iken dolar (kişi neden tekrar okuduğunu görür). Pasif kişi ve atanmamış kişi için '[]'.
create function public.egitim_tekrarlarim() returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare v_bugun date := (now() at time zone 'Europe/Nicosia')::date;
begin
  if my_role() is null then
    return '[]'::jsonb;
  end if;
  return coalesce((
    select jsonb_agg(jsonb_build_object(
        'assignment_id', d.assignment_id,
        'section_id', d.section_id,
        'bolum_adi', sec.title,
        'durum', d.durum,
        'vade', d.vade,
        'kalan', case when d.vade is null then null else d.vade - v_bugun end,
        'son_tamamlanma', d.son_tamamlanma,
        'isaret_notu', case when d.durum = 'okunmali' then m.note end,
        'basladi', d.assignment_id is not null)
      order by d.vade nulls last, sec.title, sec.id)
    from egitim_tekrar_durumlari(auth.uid()) d
    join egitim_sections sec on sec.id = d.section_id
    left join egitim_tekrar_isaretleri m on m.id = d.isaret_id
    where d.durum <> 'guncel' or d.assignment_id is not null), '[]'::jsonb);
end $$;
revoke execute on function public.egitim_tekrarlarim() from public, anon;
grant execute on function public.egitim_tekrarlarim() to authenticated, service_role;

-- Tekrarı başlatır; açık tekrar kimliğini döner. Hedef = bölümün hedef günü (bugünden). Yaklaşan, dolan ve "okunmalı" bölümler başlatılabilir;
-- güncel (tekrarı açık olmayan), kapsam dışı, yayında olmayan ya da kişinin bitirmediği bölüm için 'Bu bölümün tekrarı şu an başlatılamaz.'
-- Aynı kişi ve bölüm için eşzamanlı çağrılar sıraya girer (danışma kilidi); ikincisi açık tekrarın kimliğini alır, ikinci satır açılmaz.
create function public.egitim_tekrar_basla(p_section uuid) returns uuid
language plpgsql security definer set search_path = public as $$
declare d record; sec egitim_sections%rowtype; aid uuid; v_bugun date := (now() at time zone 'Europe/Nicosia')::date;
begin
  if my_role() is null then
    raise exception 'Bu işlem için yetkiniz yok.' using errcode = '42501';
  end if;
  perform pg_advisory_xact_lock(hashtextextended(auth.uid()::text || coalesce(p_section::text, ''), 0));
  select * into d from egitim_tekrar_durumlari(auth.uid(), p_section);
  if not found or (d.durum = 'guncel' and d.assignment_id is null) then
    raise exception 'Bu bölümün tekrarı şu an başlatılamaz.';
  end if;
  if d.assignment_id is not null then
    return d.assignment_id;
  end if;
  select * into sec from egitim_sections where id = p_section;
  insert into egitim_assignments (profile_id, program_id, start_date, kind, section_id, reason)
    values (auth.uid(), sec.program_id, v_bugun, 'tekrar', p_section, case when d.durum = 'okunmali' then 'okunmali' else 'periyot' end)
    returning id into aid;
  insert into egitim_section_progress (assignment_id, section_id, opened_at, due_on) values (aid, p_section, now(), v_bugun + sec.target_days);
  return aid;
end $$;
revoke execute on function public.egitim_tekrar_basla(uuid) from public, anon;
grant execute on function public.egitim_tekrar_basla(uuid) to authenticated, service_role;

-- ===== Testi geçince tekrarın kapanması (egitim_test_gonder) =====
-- Testi gönderir. p_cevaplar = [{soru_id, secenek_id}]. Testin sahibi çağıran olmalı; atama ve test satırı kilitlenir, zaten gönderilmişse hata
-- (iki sekme: tek sonuç). Yalnızca teste çekilen sorular için cevap kabul edilir; eksik veya boş cevap yanlış sayılır. Notlama o anki doğru
-- seçeneğe göre yapılır; soru sonradan arşivlenmiş veya taşınmış olsa da teste çekilmiş olduğu için notlanır. puan = round(100 * doğru / toplam),
-- geçti = puan >= 80. Geçtiyse bölümün test_passed_at'ı yazılır. Kaldıysa yanlış soruların (hâlâ zorunlu olan) alt bölümleri tekrara alınır:
-- tur +1, tamamlanma boşalır. Dönüş: {puan, gecti, tekrar: [{id, baslik}]}; doğru cevap yok.
-- v90: atama kind = 'tekrar' ise ve test geçildiyse atama aynı işlemde 'tamamlandi' diye kapanır ve sonuca tekrar_bitti = true ile
-- sonraki_tekrar (test günü + bölümün tekrar aralığı; aralık yoksa null) eklenir. Başka hiçbir şey değişmedi.
create or replace function public.egitim_test_gonder(p_test uuid, p_cevaplar jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare aid uuid; a egitim_assignments%rowtype; t egitim_tests%rowtype; n int; c int; puan int; gecti boolean; tekrar uuid[] := '{}'; tk jsonb := '[]'::jsonb; e jsonb; r jsonb;
begin
  if my_role() is null or p_test is null then
    raise exception 'Test bulunamadı.';
  end if;
  select tt.assignment_id into aid from egitim_tests tt join egitim_assignments x on x.id = tt.assignment_id
    where tt.id = p_test and x.profile_id = auth.uid();
  if not found then
    raise exception 'Test bulunamadı.';
  end if;
  a := egitim_atama_al(aid, true);
  select * into t from egitim_tests where id = p_test for update;
  if a.closed_at is not null then
    raise exception 'Bu atama kapatıldı.';
  end if;
  if t.submitted_at is not null then
    raise exception 'Bu test zaten gönderildi.';
  end if;
  if p_cevaplar is null or jsonb_typeof(p_cevaplar) <> 'array' then
    raise exception 'Cevaplar geçersiz.';
  end if;
  for e in select * from jsonb_array_elements(p_cevaplar) loop
    if jsonb_typeof(e) <> 'object' or jsonb_typeof(e -> 'soru_id') is distinct from 'string'
       or (e ->> 'soru_id') !~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
       or coalesce(jsonb_typeof(e -> 'secenek_id'), 'null') not in ('string', 'null') then
      raise exception 'Cevaplar geçersiz.';
    end if;
  end loop;
  if (select count(distinct e2 ->> 'soru_id') from jsonb_array_elements(p_cevaplar) e2) <> jsonb_array_length(p_cevaplar) then
    raise exception 'Cevaplar geçersiz.';
  end if;
  if exists (select 1 from jsonb_array_elements(p_cevaplar) e2
             where not exists (select 1 from egitim_test_items i where i.test_id = t.id and i.question_id = (e2 ->> 'soru_id')::uuid)) then
    raise exception 'Cevaplar bu teste ait değil.';
  end if;
  if exists (select 1 from jsonb_array_elements(p_cevaplar) e2
             join egitim_questions q on q.id = (e2 ->> 'soru_id')::uuid
             where nullif(e2 ->> 'secenek_id', '') is not null
               and not exists (select 1 from jsonb_array_elements(q.options) o where o ->> 'id' = e2 ->> 'secenek_id')) then
    raise exception 'Geçersiz seçenek.';
  end if;
  update egitim_test_items i set
      chosen_option = nullif(cv.sec, ''),
      correct = coalesce(nullif(cv.sec, '') = q.correct_option, false)
    from egitim_questions q
    left join (select (e2 ->> 'soru_id')::uuid as qid, e2 ->> 'secenek_id' as sec from jsonb_array_elements(p_cevaplar) e2) cv on true
    where i.test_id = t.id and q.id = i.question_id and cv.qid is not distinct from i.question_id;
  update egitim_test_items i set chosen_option = null, correct = false
    where i.test_id = t.id and i.correct is null;
  select count(*), count(*) filter (where correct) into n, c from egitim_test_items where test_id = t.id;
  puan := round(100.0 * c / n)::int;
  gecti := puan >= 80;
  if not gecti then
    select coalesce(array_agg(distinct q.subsection_id), '{}') into tekrar
      from egitim_test_items i join egitim_questions q on q.id = i.question_id
      join egitim_subsections s on s.id = q.subsection_id
      left join egitim_subsection_progress x on x.assignment_id = a.id and x.subsection_id = s.id
      where i.test_id = t.id and not i.correct and s.archived_at is null and not coalesce(x.excluded, false);
    update egitim_subsection_progress set round = round + 1, completed_at = null
      where assignment_id = a.id and subsection_id = any (tekrar) and not excluded;
    select coalesce(jsonb_agg(jsonb_build_object('id', s.id, 'baslik', s.title) order by s.sort_order, s.id), '[]'::jsonb) into tk
      from egitim_subsections s where s.id = any (tekrar);
  else
    update egitim_section_progress set test_passed_at = now()
      where assignment_id = a.id and section_id = t.section_id and test_passed_at is null;
    -- Tekrar ataması mentor onayı istemez: test geçilince aynı işlemde kapanır.
    if a.kind = 'tekrar' then
      update egitim_assignments set closed_at = now(), closed_reason = 'tamamlandi' where id = a.id;
    end if;
  end if;
  update egitim_tests set submitted_at = now(), score = puan, passed = gecti, repeat_subsections = tekrar where id = t.id;
  r := jsonb_build_object('puan', puan, 'gecti', gecti, 'tekrar', tk);
  -- Yalnızca geçilen TEKRAR sonucuna iki anahtar eklenir; program atamasının sonucu aynı kalır.
  if a.kind = 'tekrar' and gecti then
    r := r || jsonb_build_object('tekrar_bitti', true, 'sonraki_tekrar', (
      select case when s.repeat_months is null then null
                  else ((now() at time zone 'Europe/Nicosia')::date + make_interval(months => s.repeat_months))::date end
        from egitim_sections s where s.id = t.section_id));
  end if;
  return r;
end $$;
revoke execute on function public.egitim_test_gonder(uuid, jsonb) from public, anon;
grant execute on function public.egitim_test_gonder(uuid, jsonb) to authenticated, service_role;

-- ===== Yönetici: Düzenli eğitim raporu =====
-- Bölüm bazlı: [{section_id, bolum_adi, program_id, program_grubu, aralik_ay,
--   sayilar {bitiren, guncel, yaklasan, dolan, okunmali, devam}, kisiler [{profile_id, ad, durum, vade, kalan, son_tamamlanma, isaret_notu, devam}]}].
-- Listelenen bölüm: yayında, arşivsiz, programı arşivsiz VE tekrar aralığı olan ya da iptal edilmemiş "tekrar okunmalı" işareti olan.
-- sayilar bölümü bitirmiş tüm (uygun) kişileri sayar (pasif kişiler uygunluk gereği yoktur); kisiler yalnızca dikkat isteyenleri
-- (durum <> 'guncel' ya da açık tekrarı olanlar) listeler. devam = açık tekrarı olanlar (durumları ayrıca kendi sayısındadır).
-- Sıra: okunmali ve doldu önce, sonra vade artan, sonra ad. kalan = vade - bugün (Nicosia). İşaret geçmişi burada yok (bölüm kartı tablodan okur).
-- Yalnızca Yönetici + Manager; diğer herkes '[]' alır.
create function public.egitim_tekrar_raporu() returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare v_bugun date := (now() at time zone 'Europe/Nicosia')::date;
begin
  if my_role() is null or not wiki_is_editor() then
    return '[]'::jsonb;
  end if;
  return coalesce((
    select jsonb_agg(jsonb_build_object(
        'section_id', sec.id,
        'bolum_adi', sec.title,
        'program_id', pr.id,
        'program_grubu', pr.user_group,
        'aralik_ay', sec.repeat_months,
        'sayilar', jsonb_build_object('bitiren', x.bitiren, 'guncel', x.guncel, 'yaklasan', x.yaklasan, 'dolan', x.dolan,
                                       'okunmali', x.okunmali, 'devam', x.devam),
        'kisiler', x.kisiler)
      order by pr.user_group, sec.sort_order, sec.id)
    from egitim_sections sec
    join egitim_programs pr on pr.id = sec.program_id and pr.archived_at is null
    cross join lateral (
      select count(*) as bitiren,
             count(*) filter (where d.durum = 'guncel') as guncel,
             count(*) filter (where d.durum = 'yaklasiyor') as yaklasan,
             count(*) filter (where d.durum = 'doldu') as dolan,
             count(*) filter (where d.durum = 'okunmali') as okunmali,
             count(*) filter (where d.assignment_id is not null) as devam,
             coalesce(jsonb_agg(jsonb_build_object(
                 'profile_id', d.profile_id,
                 'ad', p.full_name,
                 'durum', d.durum,
                 'vade', d.vade,
                 'kalan', case when d.vade is null then null else d.vade - v_bugun end,
                 'son_tamamlanma', d.son_tamamlanma,
                 'isaret_notu', case when d.durum = 'okunmali' then m.note end,
                 'devam', d.assignment_id is not null)
               order by case when d.durum in ('okunmali', 'doldu') then 0 else 1 end, d.vade nulls last, p.full_name, d.profile_id)
               filter (where d.durum <> 'guncel' or d.assignment_id is not null), '[]'::jsonb) as kisiler
        from egitim_tekrar_durumlari(null, sec.id) d
        join profiles p on p.id = d.profile_id
        left join egitim_tekrar_isaretleri m on m.id = d.isaret_id
    ) x
    where sec.published_at is not null and sec.archived_at is null
      and (sec.repeat_months is not null
           or exists (select 1 from egitim_tekrar_isaretleri m2 where m2.section_id = sec.id and m2.cancelled_at is null))
  ), '[]'::jsonb);
end $$;
revoke execute on function public.egitim_tekrar_raporu() from public, anon;
grant execute on function public.egitim_tekrar_raporu() to authenticated, service_role;

-- ===== Aşama 2-3 işlevleri: açık bir tekrar ataması onboarding ekranlarını ve sayılarını değiştirmez =====
-- Aşağıdaki işlevlerin her biri v77 / v84 sürümünün AYNISIDIR (create or replace, aynı imza); farklı olan satırlar yalnızca tekrarı
-- dışarıda bırakan kind = 'program' süzgeçleri (ve denetim alan listesi, arşiv engelindeki pasif kişi kuralı, rozetteki tekrar sayısı).
-- Çıktı biçimleri değişmez. Her işlevin üstündeki satır değişikliği özetler.
-- egitim_mentor_gorebilir: mentor yetkisi yalnızca program atamaları içindir (tekrarın mentoru yoktur; Yönetici ve Manager bile tekrarı mentor onayından geçiremez).
create or replace function public.egitim_mentor_gorebilir(p_assignment uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select coalesce((
    select my_role() is not null and (
      wiki_is_editor()
      or ((a.mentor_id = auth.uid() or a.backup_mentor_id = auth.uid()) and egitim_mentor_olabilir(auth.uid())))
    from egitim_assignments a where a.id = p_assignment and a.kind = 'program'), false) $$;
revoke execute on function public.egitim_mentor_gorebilir(uuid) from public, anon;
grant execute on function public.egitim_mentor_gorebilir(uuid) to authenticated, service_role;

-- egitim_atama_audit: atama denetim kayıtları kind, section_id ve reason alanlarını da tutar (tetikleyici aynı kalır).
create or replace function public.egitim_atama_audit() returns trigger language plpgsql security definer set search_path = public as $$
declare o jsonb; n jsonb; r jsonb; d jsonb := '{}'::jsonb; k text; nm text; lbl text; keep text[];
begin
  o := case when tg_op in ('UPDATE', 'DELETE') then to_jsonb(old) end;
  n := case when tg_op in ('INSERT', 'UPDATE') then to_jsonb(new) end;
  r := coalesce(n, o);
  keep := case tg_table_name
    when 'egitim_assignments' then array['profile_id', 'program_id', 'mentor_id', 'backup_mentor_id', 'start_date', 'closed_at', 'closed_reason', 'kind', 'section_id', 'reason']
    else array['assignment_id', 'section_id', 'opened_at', 'due_on', 'test_passed_at', 'mentor_ok_at', 'mentor_ok_by']
  end;
  if tg_op = 'UPDATE' then
    foreach k in array keep loop
      if (n -> k) is distinct from (o -> k) then
        d := d || jsonb_build_object(k, jsonb_build_array(o -> k, n -> k));
      end if;
    end loop;
    if d = '{}'::jsonb then return null; end if;
  else
    foreach k in array keep loop
      d := d || jsonb_build_object(k, r -> k);
    end loop;
  end if;
  if tg_table_name = 'egitim_assignments' then
    select full_name into lbl from profiles where id = (r ->> 'profile_id')::uuid;
  else
    select p.full_name || ' › ' || s.title into lbl
      from egitim_assignments a
      join profiles p on p.id = a.profile_id
      join egitim_sections s on s.id = (r ->> 'section_id')::uuid
      where a.id = (r ->> 'assignment_id')::uuid;
  end if;
  select full_name into nm from profiles where id = auth.uid();
  insert into audit_log (actor, actor_name, action, table_name, row_id, label, details)
    values (auth.uid(), nm, tg_op, tg_table_name, (r ->> 'id')::uuid, lbl, d);
  return null;
end $$;
revoke execute on function public.egitim_atama_audit() from public, anon, authenticated;

-- egitim_ata: "zaten açık ataması var" denetimi yalnızca program atamalarına bakar (açık tekrarı olan kişiye program atanabilir).
create or replace function public.egitim_ata(p_profile uuid, p_start date, p_mentor uuid, p_backup uuid) returns uuid
language plpgsql security definer set search_path = public as $$
declare pf profiles%rowtype; pg egitim_programs%rowtype; sec egitim_sections%rowtype; aid uuid;
begin
  if not wiki_is_editor() then
    raise exception 'Bu işlem için yetkiniz yok.' using errcode = '42501';
  end if;
  if p_start is null then
    raise exception 'Başlangıç tarihi seçin.';
  end if;
  if p_start < (now() at time zone 'Europe/Nicosia')::date then
    raise exception 'Başlangıç tarihi bugünden önce olamaz.';
  end if;
  perform pg_advisory_xact_lock(hashtextextended('egitim_ata:' || coalesce(p_profile::text, ''), 0));
  select * into pf from profiles where id = p_profile;
  if not found then
    raise exception 'Kişi bulunamadı.';
  end if;
  if not pf.active then
    raise exception 'Pasif kişiye atama yapılamaz.';
  end if;
  select * into pg from egitim_programs where user_group = pf.user_group and archived_at is null;
  if not found then
    raise exception 'Bu pozisyon için program yok.';
  end if;
  select * into sec from egitim_sections where program_id = pg.id and archived_at is null order by sort_order, id limit 1;
  if not found or sec.published_at is null then
    raise exception 'Programın ilk bölümü yayınlanmadan atama yapılamaz.';
  end if;
  if exists (select 1 from egitim_assignments where profile_id = p_profile and closed_at is null and kind = 'program') then
    raise exception 'Kişinin zaten açık bir ataması var.';
  end if;
  perform egitim_mentor_denetle(p_profile, p_mentor, p_backup);
  insert into egitim_assignments (profile_id, program_id, mentor_id, backup_mentor_id, start_date)
    values (p_profile, pg.id, p_mentor, p_backup, p_start) returning id into aid;
  insert into egitim_section_progress (assignment_id, section_id, opened_at, due_on)
    values (aid, sec.id, p_start::timestamp at time zone 'Europe/Nicosia', p_start + sec.target_days);
  return aid;
end $$;
revoke execute on function public.egitim_ata(uuid, date, uuid, uuid) from public, anon;
grant execute on function public.egitim_ata(uuid, date, uuid, uuid) to authenticated, service_role;

-- egitim_toplu_ata: aynı süzgeç.
create or replace function public.egitim_toplu_ata(p_group text, p_start date) returns jsonb
language plpgsql security definer set search_path = public as $$
declare r record; n int := 0; skipped jsonb := '[]'::jsonb; pg egitim_programs%rowtype; sec egitim_sections%rowtype;
begin
  if not wiki_is_editor() then
    raise exception 'Bu işlem için yetkiniz yok.' using errcode = '42501';
  end if;
  if p_start is null then
    raise exception 'Başlangıç tarihi seçin.';
  end if;
  if p_start < (now() at time zone 'Europe/Nicosia')::date then
    raise exception 'Başlangıç tarihi bugünden önce olamaz.';
  end if;
  select * into pg from egitim_programs where user_group = p_group and archived_at is null;
  if not found then
    raise exception 'Bu pozisyon için program yok.';
  end if;
  select * into sec from egitim_sections where program_id = pg.id and archived_at is null order by sort_order, id limit 1;
  if not found or sec.published_at is null then
    raise exception 'Programın ilk bölümü yayınlanmadan atama yapılamaz.';
  end if;
  for r in select id, full_name, active from profiles where user_group = p_group order by full_name, id loop
    if not r.active then
      skipped := skipped || jsonb_build_object('id', r.id, 'ad', r.full_name, 'neden', 'Pasif kişi');
    elsif exists (select 1 from egitim_assignments where profile_id = r.id and closed_at is null and kind = 'program') then
      skipped := skipped || jsonb_build_object('id', r.id, 'ad', r.full_name, 'neden', 'Açık ataması var');
    else
      begin
        perform egitim_ata(r.id, p_start, null, null);
        n := n + 1;
      exception when others then
        skipped := skipped || jsonb_build_object('id', r.id, 'ad', r.full_name, 'neden', sqlerrm);
      end;
    end if;
  end loop;
  return jsonb_build_object('atanan', n, 'atlanan', skipped);
end $$;
revoke execute on function public.egitim_toplu_ata(text, date) from public, anon;
grant execute on function public.egitim_toplu_ata(text, date) to authenticated, service_role;

-- egitim_atama_degistir: yalnızca program ataması yüklenir; tekrar kimliği 'Atama bulunamadı.' verir.
create or replace function public.egitim_atama_degistir(p_assignment uuid, p_mentor uuid, p_backup uuid) returns void
language plpgsql security definer set search_path = public as $$
declare a egitim_assignments%rowtype;
begin
  if not wiki_is_editor() then
    raise exception 'Bu işlem için yetkiniz yok.' using errcode = '42501';
  end if;
  select * into a from egitim_assignments where id = p_assignment and kind = 'program' for update;
  if not found then
    raise exception 'Atama bulunamadı.';
  end if;
  if a.closed_at is not null then
    raise exception 'Kapalı atama değiştirilemez.';
  end if;
  perform egitim_mentor_denetle(a.profile_id, p_mentor, p_backup);
  update egitim_assignments set mentor_id = p_mentor, backup_mentor_id = p_backup where id = p_assignment;
end $$;
revoke execute on function public.egitim_atama_degistir(uuid, uuid, uuid) from public, anon;
grant execute on function public.egitim_atama_degistir(uuid, uuid, uuid) to authenticated, service_role;

-- egitim_atama_kapat: aynı.
create or replace function public.egitim_atama_kapat(p_assignment uuid) returns void
language plpgsql security definer set search_path = public as $$
declare a egitim_assignments%rowtype;
begin
  if not wiki_is_editor() then
    raise exception 'Bu işlem için yetkiniz yok.' using errcode = '42501';
  end if;
  select * into a from egitim_assignments where id = p_assignment and kind = 'program' for update;
  if not found then
    raise exception 'Atama bulunamadı.';
  end if;
  if a.closed_at is not null then
    raise exception 'Atama zaten kapalı.';
  end if;
  update egitim_assignments set closed_at = now(), closed_reason = 'iptal' where id = p_assignment;
end $$;
revoke execute on function public.egitim_atama_kapat(uuid) from public, anon;
grant execute on function public.egitim_atama_kapat(uuid) to authenticated, service_role;

-- egitim_bolum_arsiv_engeli: açık tekrar da engeldir (aynı ileti), ama PASİF kişinin açık tekrarı değil: Yönetici onu kapatamaz, bölüm kilitli kalmasın.
create or replace function public.egitim_bolum_arsiv_engeli(p_section uuid) returns text
language plpgsql security definer set search_path = public as $$
declare n int;
begin
  select count(*) into n from egitim_section_progress sp join egitim_assignments a on a.id = sp.assignment_id
    join profiles pr on pr.id = a.profile_id
    where sp.section_id = p_section and sp.mentor_ok_at is null and a.closed_at is null and (a.kind = 'program' or pr.active);
  if n > 0 then
    return n || ' kişi bu bölümde; önce atamaları kapatın veya bitmelerini bekleyin.';
  end if;
  return null;
end $$;
revoke execute on function public.egitim_bolum_arsiv_engeli(uuid) from public, anon, authenticated;
grant execute on function public.egitim_bolum_arsiv_engeli(uuid) to service_role;

-- egitim_program_arsiv_engeli: aynı kural.
create or replace function public.egitim_program_arsiv_engeli(p_program uuid) returns text
language plpgsql security definer set search_path = public as $$
declare n int;
begin
  select count(*) into n from egitim_assignments a join profiles pr on pr.id = a.profile_id
    where a.program_id = p_program and a.closed_at is null and (a.kind = 'program' or pr.active);
  if n > 0 then
    return n || ' kişinin açık ataması var; önce atamaları kapatın veya bitmelerini bekleyin.';
  end if;
  return null;
end $$;
revoke execute on function public.egitim_program_arsiv_engeli(uuid) from public, anon, authenticated;
grant execute on function public.egitim_program_arsiv_engeli(uuid) to service_role;

-- egitim_sonraki_bolum: tekrar ataması için sıradaki bölüm yoktur (null).
create or replace function public.egitim_sonraki_bolum(p_assignment uuid) returns uuid
language sql stable security definer set search_path = public as $$
  select s.id from egitim_sections s
  join egitim_assignments a on a.id = p_assignment and a.program_id = s.program_id and a.kind = 'program'
  where s.archived_at is null
    and not exists (select 1 from egitim_section_progress sp where sp.assignment_id = a.id and sp.section_id = s.id)
  order by s.sort_order, s.id limit 1 $$;
revoke execute on function public.egitim_sonraki_bolum(uuid) from public, anon, authenticated;
grant execute on function public.egitim_sonraki_bolum(uuid) to service_role;

-- egitim_yayin_sonrasi: (b) döngüsü yalnızca program atamalarını dolaşır; (a) excluded kuralı açık tekrar atamalarına da aynen uygulanır.
create or replace function public.egitim_yayin_sonrasi(p_section uuid, p_new_subsections uuid[]) returns void
language plpgsql security definer set search_path = public as $$
declare sec egitim_sections%rowtype; a record;
begin
  select * into sec from egitim_sections where id = p_section;
  if not found or sec.archived_at is not null then
    return;
  end if;
  if coalesce(cardinality(p_new_subsections), 0) > 0 then
    insert into egitim_subsection_progress (assignment_id, subsection_id, excluded)
    select sp.assignment_id, n.id, true
    from egitim_section_progress sp
    join egitim_assignments x on x.id = sp.assignment_id and x.closed_at is null
    join egitim_subsections n on n.section_id = sp.section_id and n.id = any (p_new_subsections)
    where sp.section_id = p_section
      and (sp.test_passed_at is not null
           or exists (select 1 from egitim_tests t where t.assignment_id = sp.assignment_id and t.section_id = sp.section_id)
           or exists (select 1 from egitim_subsections l
                      join egitim_subsection_progress y on y.subsection_id = l.id and y.assignment_id = sp.assignment_id and y.completed_at is not null
                      where l.section_id = p_section and l.archived_at is null and (l.sort_order, l.id) > (n.sort_order, n.id)))
    on conflict (assignment_id, subsection_id) do nothing;
  end if;
  if sec.published_at is not null then
    for a in select x.id from egitim_assignments x
             where x.closed_at is null and x.kind = 'program' and x.program_id = sec.program_id
               and not exists (select 1 from egitim_section_progress y where y.assignment_id = x.id and y.mentor_ok_at is null)
               and egitim_sonraki_bolum(x.id) = sec.id
             for update of x
    loop
      perform egitim_bolum_ac(a.id, sec.id);
    end loop;
  end if;
end $$;

-- egitim_durum_hesapla: tekrar ataması için null (onboarding durumu yalnızca program atamasının).
create or replace function public.egitim_durum_hesapla(p_assignment uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare a egitim_assignments%rowtype; cur egitim_section_progress%rowtype; sec egitim_sections%rowtype;
  bd text; v_sira int; v_toplam int; v_gec boolean; v_durum text; v_puan int;
begin
  select * into a from egitim_assignments where id = p_assignment;
  if not found or a.kind <> 'program' then
    return null;
  end if;
  if a.closed_reason in ('iptal', 'tamamlandi') then
    return jsonb_build_object('durum', a.closed_reason, 'bolum_durumu', null, 'bolum', null, 'due_on', null, 'geciken', false, 'puan', null);
  end if;
  select * into cur from egitim_section_progress where assignment_id = a.id and mentor_ok_at is null order by opened_at desc limit 1;
  if not found then
    return jsonb_build_object('durum', 'hazirlaniyor', 'bolum_durumu', 'hazirlaniyor', 'bolum', null, 'due_on', null, 'geciken', false, 'puan', null);
  end if;
  select * into sec from egitim_sections where id = cur.section_id;
  bd := egitim_bolum_durumu(a.id, cur.section_id);
  v_gec := egitim_geciken_mi(bd, cur.due_on);
  v_durum := case when v_gec then 'geciken' when bd = 'kilitli' then 'baslamadi' else bd end;
  select count(*) filter (where (s.sort_order, s.id) <= (sec.sort_order, sec.id)), count(*) into v_sira, v_toplam
    from egitim_sections s where s.program_id = a.program_id and s.archived_at is null;
  select t.score into v_puan from egitim_tests t
    where t.assignment_id = a.id and t.section_id = cur.section_id and t.submitted_at is not null
    order by t.attempt_no desc limit 1;
  return jsonb_build_object('durum', v_durum, 'bolum_durumu', bd,
    'bolum', jsonb_build_object('id', sec.id, 'baslik', sec.title, 'sira', v_sira, 'toplam', v_toplam),
    'due_on', cur.due_on, 'geciken', v_gec, 'puan', v_puan);
end $$;
revoke execute on function public.egitim_durum_hesapla(uuid) from public, anon, authenticated;
grant execute on function public.egitim_durum_hesapla(uuid) to service_role;

-- egitim_benim: kişinin atama seçimi yalnızca program atamalarından; çıktı biçimi aynı.
create or replace function public.egitim_benim() returns jsonb
language plpgsql security definer set search_path = public as $$
declare a egitim_assignments%rowtype; pg egitim_programs%rowtype; s record; sp egitim_section_progress%rowtype;
  bugun date := (now() at time zone 'Europe/Nicosia')::date;
  v_durum text; secs jsonb := '[]'::jsonb; n int; done int; v_mentor jsonb; v_yedek jsonb; v_row boolean; item jsonb;
begin
  if my_role() is null then
    return null;
  end if;
  select * into a from egitim_assignments where profile_id = auth.uid() and kind = 'program'
    order by (closed_at is null) desc, coalesce(closed_at, created_at) desc, id limit 1;
  if not found then
    return null;
  end if;
  select * into pg from egitim_programs where id = a.program_id;
  select jsonb_build_object('id', p.id, 'ad', p.full_name) into v_mentor from profiles p where p.id = a.mentor_id;
  select jsonb_build_object('id', p.id, 'ad', p.full_name) into v_yedek from profiles p where p.id = a.backup_mentor_id;
  if a.closed_reason is distinct from 'iptal' then
    for s in select * from egitim_sections where program_id = a.program_id and archived_at is null order by sort_order, id loop
      v_durum := egitim_bolum_durumu(a.id, s.id);
      select * into sp from egitim_section_progress where assignment_id = a.id and section_id = s.id;
      v_row := found;
      if a.closed_at is not null and not v_row then
        continue;
      end if;
      if s.published_at is null and v_durum <> 'hazirlaniyor' then
        continue;
      end if;
      if v_durum = 'hazirlaniyor' then
        secs := secs || jsonb_build_object('id', s.id, 'baslik', null, 'durum', v_durum, 'due_on', null, 'kalan_gun', null,
          'geciken', false, 'acilis', null, 'alt_bolum_sayisi', 0, 'tamamlanan', 0);
        continue;
      end if;
      select count(*), count(*) filter (where x.completed_at is not null) into n, done
        from egitim_subsections ss
        left join egitim_subsection_progress x on x.assignment_id = a.id and x.subsection_id = ss.id
        where ss.section_id = s.id and ss.archived_at is null and not coalesce(x.excluded, false);
      item := jsonb_build_object('id', s.id, 'baslik', s.title, 'durum', v_durum,
        'due_on', case when v_row then sp.due_on end,
        'kalan_gun', case when v_durum = 'devam' then sp.due_on - bugun end,
        'geciken', egitim_geciken_mi(v_durum, case when v_row then sp.due_on end),
        'acilis', case when v_row and sp.opened_at > now() then (sp.opened_at at time zone 'Europe/Nicosia')::date end,
        'alt_bolum_sayisi', n, 'tamamlanan', done);
      secs := secs || item;
    end loop;
  end if;
  return jsonb_build_object('assignment_id', a.id, 'program_id', pg.id, 'program', pg.name,
    'durum', case when a.closed_reason is null then 'devam' else a.closed_reason end,
    'mentor', v_mentor, 'yedek', v_yedek, 'baslangic', a.start_date, 'bolumler', secs);
end $$;
revoke execute on function public.egitim_benim() from public, anon;
grant execute on function public.egitim_benim() to authenticated, service_role;

-- egitim_mentor_listesi: aynı.
create or replace function public.egitim_mentor_listesi() returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare res jsonb;
begin
  if my_role() is null then
    return '[]'::jsonb;
  end if;
  select coalesce(jsonb_agg(r.item order by r.sira, r.ad, r.aid), '[]'::jsonb) into res from (
    select a.id as aid, p.full_name as ad,
      case when h.d ->> 'bolum_durumu' = 'mentor_bekliyor' then 0 when (h.d ->> 'geciken')::boolean then 1 else 2 end as sira,
      jsonb_build_object(
        'assignment_id', a.id,
        'kisi', jsonb_build_object('id', p.id, 'ad', p.full_name, 'grup', p.user_group),
        'bolum', case when jsonb_typeof(h.d -> 'bolum') = 'object'
                      then jsonb_build_object('id', h.d #>> '{bolum,id}', 'baslik', h.d #>> '{bolum,baslik}') end,
        'durum', h.d ->> 'bolum_durumu',
        'puan', (h.d ->> 'puan')::int,
        'due_on', h.d ->> 'due_on',
        'geciken', (h.d ->> 'geciken')::boolean,
        'mentor_yok', not (egitim_mentor_olabilir(a.mentor_id) or egitim_mentor_olabilir(a.backup_mentor_id))) as item
    from egitim_assignments a
    join profiles p on p.id = a.profile_id and p.active
    cross join lateral (select egitim_durum_hesapla(a.id) as d) h
    where a.kind = 'program' and a.closed_at is null and a.profile_id <> auth.uid()
      and (wiki_is_editor() or ((a.mentor_id = auth.uid() or a.backup_mentor_id = auth.uid()) and egitim_mentor_olabilir(auth.uid())))
  ) r;
  return res;
end $$;
revoke execute on function public.egitim_mentor_listesi() from public, anon;
grant execute on function public.egitim_mentor_listesi() to authenticated, service_role;

-- egitim_rapor: aynı (tekrarlar ayrı rapor işleviyle, egitim_tekrar_raporu, gelir).
create or replace function public.egitim_rapor() returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare res jsonb; v_editor boolean;
begin
  if my_role() is null then
    return '[]'::jsonb;
  end if;
  v_editor := wiki_is_editor();
  select coalesce(jsonb_agg(r.item order by r.sira, r.ad, r.aid), '[]'::jsonb) into res from (
    select a.id as aid, p.full_name as ad,
      case h.d ->> 'durum' when 'mentor_bekliyor' then 0 when 'geciken' then 1 when 'devam' then 2 else 3 end as sira,
      jsonb_build_object(
        'assignment_id', a.id,
        'profile_id', p.id,
        'ad', p.full_name,
        'grup', p.user_group,
        'program', pg.name,
        'mentor_ad', m.full_name,
        'yedek_ad', y.full_name,
        'mentor_yok', (a.closed_at is null and not (egitim_mentor_olabilir(a.mentor_id) or egitim_mentor_olabilir(a.backup_mentor_id))),
        'durum', h.d ->> 'durum',
        'bolum', h.d -> 'bolum',
        'due_on', h.d ->> 'due_on',
        'geciken', (h.d ->> 'geciken')::boolean,
        'puan', (h.d ->> 'puan')::int) as item
    from (select distinct on (x.profile_id) x.* from egitim_assignments x
          where x.kind = 'program' and x.closed_reason is distinct from 'iptal'
          order by x.profile_id, (x.closed_at is null) desc, coalesce(x.closed_at, x.created_at) desc, x.id) a
    join profiles p on p.id = a.profile_id and p.active
    join egitim_programs pg on pg.id = a.program_id
    left join profiles m on m.id = a.mentor_id
    left join profiles y on y.id = a.backup_mentor_id
    cross join lateral (select egitim_durum_hesapla(a.id) as d) h
    where v_editor
      or (a.profile_id <> auth.uid() and (a.mentor_id = auth.uid() or a.backup_mentor_id = auth.uid()) and egitim_mentor_olabilir(auth.uid()))
  ) r;
  return res;
end $$;
revoke execute on function public.egitim_rapor() from public, anon;
grant execute on function public.egitim_rapor() to authenticated, service_role;

-- egitim_rozet: program sorguları süzülür; Yönetici, Manager ve rolü boş olanlar için erken 0 korunur; diğerlerine kişinin kendi tekrar öğeleri (yaklaşan, dolan, okunmalı, başlamış) eklenir.
create or replace function public.egitim_rozet() returns int
language plpgsql stable security definer set search_path = public as $$
begin
  if my_role() is null or wiki_is_editor() then
    return 0;
  end if;
  return (
    (select count(*) from egitim_assignments a
      where a.kind = 'program' and a.profile_id = auth.uid() and a.closed_at is null and egitim_durum_hesapla(a.id) ->> 'durum' = 'geciken')
    + (select count(*) from egitim_assignments a join profiles p on p.id = a.profile_id and p.active
        where a.kind = 'program' and egitim_mentor_olabilir(auth.uid()) and a.closed_at is null and a.profile_id <> auth.uid()
          and (a.mentor_id = auth.uid() or a.backup_mentor_id = auth.uid())
          and egitim_durum_hesapla(a.id) ->> 'durum' = 'mentor_bekliyor')
    + (select count(*) from egitim_tekrar_durumlari(auth.uid()) d where d.durum <> 'guncel' or d.assignment_id is not null)
  )::int;
end $$;
revoke execute on function public.egitim_rozet() from public, anon;
grant execute on function public.egitim_rozet() to authenticated, service_role;


-- ===== v91: yeni göreve otomatik atama =====


create or replace function public.assign_new_task(p_task uuid) returns uuid
language plpgsql security definer set search_path = public as $$
declare
  cfg assign_settings%rowtype;
  t tasks%rowtype;
  v_mgr boolean; v_contact boolean; v_trace boolean; v_end timestamp; v_pick uuid;
  v_now timestamp := now() at time zone 'Europe/Nicosia';
begin
  if auth.uid() is null or my_role() is null then raise exception 'Bu işlem için yetkiniz yok.'; end if;
  perform pg_advisory_xact_lock(hashtext('apply_plan_assignments'));

  select * into t from tasks where id = p_task for update;
  if not found then return null; end if;
  -- yalnızca çağıranın az önce açtığı görev: eski ya da elle "Atanmamış" yapılan görevler bu yolla dağıtılamaz
  if t.created_by is distinct from auth.uid() then raise exception 'Bu işlem için yetkiniz yok.'; end if;
  if t.created_at < now() - interval '5 minutes' then return null; end if;

  select * into cfg from assign_settings where id = 1;
  if not found or not cfg.enabled then return null; end if;

  -- yalnızca elle açılmış, açık, sahipsiz, alt maddesiz görev
  if t.status <> 'open' or t.assignee is not null or t.kind <> 'normal'
     or t.template_id is not null or t.group_id is not null or t.rule_id is not null
     or exists (select 1 from task_items i where i.task_id = t.id) then
    return null;
  end if;

  select coalesce(k.mgr_only, false), coalesce(k.name ~ '^\s*[iİ][lL][eE][tT][iİ][sşSŞ][iİ][mM]', false), coalesce(k.name = 'Trace', false)
    into v_mgr, v_contact, v_trace
  from (select 1) x left join categories k on k.id = t.category_id;
  if v_trace then return null; end if;

  select (t.due_date + sh.end_offset) + sh.end_time into v_end from shift_types sh where sh.code = t.shift;
  if v_end is null or v_end <= v_now then return null; end if;

  select c.uid into v_pick
  from (
    select distinct on (ov.staff_id) ov.staff_id, ov.uid, ov.sort_order, ov.role, ov.grp, ov.shift, ov.s_at
    from (
      select iv.staff_id, iv.uid, iv.sort_order, iv.role, iv.grp, iv.s_at, w.code as shift,
             extract(epoch from least(iv.e_at, (t.due_date + w.end_offset) + w.end_time)
                              - greatest(iv.s_at, (t.due_date + w.start_offset) + w.start_time)) as secs
      from (
        select s.id as staff_id, s.profile_id as uid, s.sort_order, pr.role, pr.user_group as grp,
               (t.due_date + a.start_offset) + a.start_time as s_at,
               (t.due_date + b.end_offset) + b.end_time as e_at
        from staff_plan sp
        join staff s on s.id = sp.staff_id and s.active and s.profile_id is not null and s.department = any (cfg.departments)
        join profiles pr on pr.id = s.profile_id and pr.active and pr.user_group is distinct from 'admin'
        join shift_types a on a.code = sp.start_code
        join shift_types b on b.code = sp.end_code
        where sp.plan_date = t.due_date and sp.absence_code is null
          and not exists (select 1 from leave_requests lr
                          where lr.status = 'approved' and t.due_date between lr.date_from and lr.date_to
                            and (lr.staff_id = s.id or (lr.staff_id is null and lr.user_id = s.profile_id)))
      ) iv
      cross join shift_types w
      where w.code in ('A', 'B', 'C')
    ) ov
    where ov.secs > 0
    order by ov.staff_id, ov.secs desc, ov.shift
  ) c
  where c.shift = t.shift
    and group_ok(c.grp, c.role, t.allowed_groups)
    and not (v_mgr and c.role = 'receptionist')
    and not (v_contact and c.grp in ('supervisor', 'manager', 'admin'))
    and (t.due_at is null or (c.s_at at time zone 'Europe/Nicosia') < t.due_at)
    and (coalesce(cardinality(t.audience), 0) = 0 or t.audience && array[case
          when c.grp in ('receptionist', 'santralist', 'trainee', 'shift_leader') then 'resepsiyon'
          when c.grp in ('bellboy', 'bellcaptain', 'buggy') then 'bellboy_buggy'
          when c.grp = 'rezidans' then 'rezidans' end])
  order by (select count(*) from tasks x where x.due_date = t.due_date and x.status <> 'cancelled' and x.assignee = c.uid)
         + (select count(*) from task_items i join tasks x on x.id = i.task_id
            where x.due_date = t.due_date and x.status <> 'cancelled' and i.assignee = c.uid),
           c.sort_order, c.uid
  limit 1;
  if v_pick is null then return null; end if;

  perform set_config('app.auto_assign', '1', true);
  -- guard_task_update resepsiyonistin atama yapmasını engeller; buradaki tek yazma atama olduğu için
  -- grup üretimindeki işaret (v87) yalnızca bu güncelleme süresince kullanılır
  perform set_config('app.group_gen', '1', true);
  update tasks set assignee = v_pick, auto_assigned = true where id = t.id;
  perform set_config('app.group_gen', '', true);
  perform set_config('app.auto_assign', '', true);
  return v_pick;
end $$;
revoke execute on function public.assign_new_task(uuid) from public, anon;
grant execute on function public.assign_new_task(uuid) to authenticated, service_role;


-- ===== v92: envanterde hafta seçimi =====
-- Sayım haftası elle seçilir: bu hafta ya da sonraki hafta. Sonraki hafta seçilince bugünkü bağlantılı görev de tamamlanır.
-- Departman personeli artık bir önceki haftanın yerine sonraki haftayı kaydedebilir (pazar günü küme aynı kalır).
create or replace function public.env_sayim_kaydet(p_hafta date, p_ekip text, p_satirlar jsonb,
  p_kontrol boolean default false, p_onceki timestamptz default null) returns timestamptz
language plpgsql security definer set search_path = public as $$
declare v_ekip text := env_ekip();
  v_an timestamptz;
  v_hafta date := date_trunc('week', now() at time zone 'Europe/Nicosia')::date; -- lib/envanter/hesap.js haftaSecenekleri
begin
  if p_ekip is null or p_ekip not in ('resepsiyon','bellboy_buggy','rezidans') then raise exception 'Departman seçin.'; end if;
  if v_ekip is null or v_ekip not in ('yonetim', p_ekip) then
    raise exception 'Bu departmanın sayımını kaydetme yetkiniz yok.' using errcode = '42501';
  end if;
  if p_hafta is null or extract(isodow from p_hafta) <> 1 then raise exception 'Hafta pazartesi günü olmalı.'; end if;
  -- Talep açma ile aynı haftada yarışmasın
  perform pg_advisory_xact_lock(hashtext('env_hafta'), p_hafta - date '2000-01-01');
  if v_ekip <> 'yonetim' then
    if p_hafta not in (v_hafta, v_hafta + 7) then
      raise exception 'Yalnız bu haftanın ya da sonraki haftanın sayımını kaydedebilirsiniz.';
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

create or replace function public.env_gorev_tamamla(p_link text, p_hafta date) returns void
language plpgsql security definer set search_path = public as $$
declare v_id uuid;
begin
  for v_id in
    select t.id from tasks t
    where t.link = p_link and t.status = 'open'
      and t.due_date between least(p_hafta - 1, (now() at time zone 'Europe/Nicosia')::date) and least(p_hafta + 6, (now() at time zone 'Europe/Nicosia')::date)
      and not exists (select 1 from task_items i where i.task_id = t.id and not i.done)
  loop
    begin
      -- Liste okunduktan sonra iptal edilen / tamamlanan göreve dokunulmaz
      update tasks set status = 'done' where id = v_id and status = 'open';
    exception when raise_exception then null;
    end;
  end loop;
end $$;
