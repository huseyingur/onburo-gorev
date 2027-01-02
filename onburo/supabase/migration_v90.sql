-- v90: Eğitim (onboarding) 4. aşama — düzenli eğitim: bölümlerin belirli aralıklarla tekrar atanması ve "tekrar okunmalı" işareti.
-- UYGULAMA SIRASI: v84'ten (Eğitim 3. aşama) ve v85'ten (personel "ayrıldı" <-> kullanıcı "pasif", başka bir iş) sonra; numara sırasına göre v86 (Envanter), v87, v88 ve v89 (Envanter) de bundan önce gelir, ama bu dosya onlardan bağımsızdır. Kodu yayınlamadan ÖNCE çalıştırın.
-- Tek işlemdir (begin / commit): hata verirse tamamı geri alınır. İki kez çalıştırılmaz.
-- Yeni tablo: egitim_tekrar_isaretleri ("tekrar okunmalı" kayıtları; yalnızca Yönetici + Manager okur, yazma yalnızca işlevlerle).
-- Mevcut tablolara eklenenler: egitim_assignments (kind, section_id, reason), egitim_sections (repeat_months).
-- Tekrar, egitim_assignments içinde kind = 'tekrar' olan tek bölümlük bir atamadır; ders, soru ve test işlevleri değişmeden onu da kullanır.
-- Durum SAKLANMAZ, türetilir (egitim_tekrar_durumlari): zamanlanmış iş yoktur. Bu dosya ayrıca Aşama 2-3 işlevlerinin bazılarını
-- (create or replace, aynı imza) yalnızca tekrar atamalarını dışarıda bırakacak biçimde yeniden yazar.
begin;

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

commit;
