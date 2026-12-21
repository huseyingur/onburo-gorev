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

commit;
