-- v84: Eğitim (onboarding) 3. aşama — rapor ve menü rozeti: egitim_rapor (Yönetici / Manager hepsini, mentor yalnızca kendi personelini görür),
-- egitim_rozet (personelde geciken bölüm, mentorda onay bekleyen bölüm) ve durum / gecikme hesabının tek yerde toplanması.
-- UYGULAMA SIRASI: v77'den sonra (v70 ve v77 Eğitim aşamaları uygulanmış olmalı; v78–v83 arasındaki dosyalar bu işe bağlı değildir; v80 ve v81–v83 başka işlerdedir, v78–v79 hiç kullanılmadı), Supabase > SQL Editor'de bir kez çalıştırın.
-- Kodu yayınlamadan ÖNCE çalıştırın (uygulama bu işlevlere dayanır).
-- Yeni tablo yoktur. BU DOSYA İKİ MEVCUT İŞLEVİ DEĞİŞTİRİR (create or replace, imza ve çıktı aynı): public.egitim_benim() ve public.egitim_mentor_listesi()
-- artık gecikme ve durum hesabını yeni yardımcılardan alır; çıktıları değişmez.
begin;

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

commit;
