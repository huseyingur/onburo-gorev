-- v73: Eğitim (onboarding) 2. aşama — atama ve öğrenme: atama, ilerleme, cevap, bölüm testi tabloları; atama / öğrenme / test / mentor
-- onayı işlevleri; ders için "Bu bilgi yanlış / anlamadım" bildirimi; personelin ders fotoğraflarını okuması.
-- UYGULAMA SIRASI: v72'den sonra (v70 Eğitim 1. aşama uygulanmış olmalı), Supabase > SQL Editor'de bir kez çalıştırın.
-- Kodu yayınlamadan ÖNCE çalıştırın (uygulama bu nesnelere dayanır).
-- BU DOSYA MEVCUT NESNELERİ DEĞİŞTİRİR (yalnızca yeni nesne eklemez):
--   * public.egitim_bolum_arsiv_engeli(uuid), public.egitim_program_arsiv_engeli(uuid), public.egitim_yayin_sonrasi(uuid, uuid[])
--     (v70'teki boş kancalar; create or replace, imzaları aynı)
--   * public.wiki_feedback: page_id boş olabilir, subsection_id eklenir, ikisinden tam biri dolu olur; "wiki_feedback_add" politikası yenilenir
--     (sayfa bildirimi eskisi gibi çalışır); insert yetkisi (page_id, subsection_id, kind, note) olur
--   * storage.objects üzerindeki "egitim_foto_okuma" politikası (v70) silinip yeniden kurulur: Yönetici + Manager'a ek olarak
--     personel, açık dersinin fotoğraflarını okur
-- Bilgi Merkezi'nin v66 işlevlerini (wiki_is_editor, wiki_valid_blocks) ve Eğitim v70 tablolarını kullanır.
begin;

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

commit;
