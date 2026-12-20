-- v66: Bilgi Merkezi (wiki) — sayfalar, taslaklar, sürüm geçmişi, bildirimler ve fotoğraf deposu.
-- v64'ten sonra, Supabase > SQL Editor'de bir kez çalıştırın. Kodu yayınlamadan ÖNCE çalıştırın (uygulama bu tablolara dayanır).
-- Var olan hiçbir tabloyu, politikayı veya işlevi değiştirmez; yalnızca yeni nesneler ekler
-- (storage.objects'e üç yeni wiki_foto_* politikası ve storage.buckets'a wiki-foto satırı dahil).
begin;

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

commit;
