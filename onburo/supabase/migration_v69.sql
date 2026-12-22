-- v69: Eğitim (onboarding) 1. aşama — içerik yazımı: programlar, bölümler, alt bölümler (dersler), sorular, taslaklar,
-- program / bölüm işlevleri, yayın, program kopyalama ve fotoğraf deposu. Personel bu aşamada hiçbir şey görmez.
-- UYGULAMA SIRASI: v68'den sonra, Supabase > SQL Editor'de bir kez çalıştırın. Kodu yayınlamadan ÖNCE çalıştırın (uygulama bu nesnelere dayanır).
-- Var olan hiçbir tabloyu, politikayı veya işlevi değiştirmez; yalnızca yeni nesneler ekler
-- (storage.objects'e üç yeni egitim_foto_* politikası ve storage.buckets'a egitim-foto satırı dahil).
-- Bilgi Merkezi'nin v66 işlevlerini (wiki_valid_blocks, wiki_is_editor) kullanır: v66 uygulanmış olmalıdır.
begin;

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
-- v69'da hiçbir atama olmadığı için her zaman null; v70 gövdeleri değiştirir (açık atamalı bölüm / program arşivlenmez).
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
-- (yeni eklenenler ve arşivden geri gelenler). v69'da hiçbir şey yapmaz; v70 gövdeyi değiştirir (devam eden atamalarda "sonradan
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
-- 1. aşamada yalnızca Yönetici ve Manager okur, yükler ve siler; personel okuma politikası v70'te gelir (kendi açık bölümündeki ders fotoğrafları).
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('egitim-foto', 'egitim-foto', false, 2097152, array['image/jpeg'])
on conflict (id) do nothing;

create policy "egitim_foto_okuma" on storage.objects for select to authenticated
  using (bucket_id = 'egitim-foto' and public.wiki_is_editor());
create policy "egitim_foto_ekle" on storage.objects for insert to authenticated
  with check (bucket_id = 'egitim-foto' and public.wiki_is_editor());
create policy "egitim_foto_sil" on storage.objects for delete to authenticated
  using (bucket_id = 'egitim-foto' and public.wiki_is_editor());

commit;
