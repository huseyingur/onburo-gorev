-- v77: Eğitim (onboarding) 2. aşama — atama ve öğrenme: atama, ilerleme, cevap, bölüm testi tabloları; atama / öğrenme / test / mentor
-- onayı işlevleri; ders için "Bu bilgi yanlış / anlamadım" bildirimi; personelin ders fotoğraflarını okuması.
-- UYGULAMA SIRASI: v76'dan sonra (v70 Eğitim 1. aşama uygulanmış olmalı), Supabase > SQL Editor'de bir kez çalıştırın.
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

commit;
