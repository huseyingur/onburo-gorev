-- Eğitim Aşama 4 (v88), G5: AÇIK bir tekrar ataması Aşama 2-3'ün hiçbir ekranını ve sayısını değiştirmez.
-- egitim_benim / egitim_rapor / egitim_mentor_listesi tekrar eklenmeden önce ve sonra birebir aynıdır; egitim_ata, egitim_toplu_ata ve mentor
-- işlevleri tekrarı program ataması saymaz; mentor tekrarı onaylayamaz; denetim yeni alanları tutar; arşiv engeli pasif kişinin tekrarına takılmaz.
-- Not: test tek işlemde çalıştığından now() sabittir.
\i test/sql/egitim_kurulum.inc.sql

-- ===== Yardımcılar =====
create function pg_temp.bitir(p_kisi uuid, p_bolum text, p_zaman timestamptz) returns void language plpgsql as $$
declare a uuid := gen_random_uuid();
begin
  insert into egitim_assignments (id, profile_id, program_id, start_date, closed_at, closed_reason)
    values (a, p_kisi, 'e2000000-0000-4000-8000-000000000001', (p_zaman at time zone 'Europe/Nicosia')::date - 10, p_zaman + interval '1 hour', 'tamamlandi');
  insert into egitim_section_progress (assignment_id, section_id, opened_at, due_on, test_passed_at, mentor_ok_at, mentor_ok_by)
    values (a, ('e2000000-0000-4000-8000-0000000000' || p_bolum)::uuid, p_zaman - interval '10 days', ((p_zaman - interval '5 days') at time zone 'Europe/Nicosia')::date,
            p_zaman - interval '1 hour', p_zaman, tests.uid('supervisor'));
end $$;
-- Açık tekrar ataması (A bölümü, program P) ve ilerleme satırı
create function pg_temp.tekrar(p_id uuid, p_kisi uuid, p_program uuid, p_bolum uuid) returns void language plpgsql as $$
begin
  -- created_at bilerek daha yeni: gerçekte tekrar, kişinin programından SONRA açılır (sıralamada öne geçerse süzgeç eksiktir)
  insert into egitim_assignments (id, profile_id, program_id, start_date, kind, section_id, reason, created_at)
    values (p_id, p_kisi, p_program, tests.bugun(), 'tekrar', p_bolum, 'periyot', now() + interval '1 minute');
  insert into egitim_section_progress (assignment_id, section_id, opened_at, due_on) values (p_id, p_bolum, now(), tests.bugun() + 5);
end $$;

-- ===== Kurulum =====
update egitim_sections set repeat_months = 12 where id = 'e2000000-0000-4000-8000-000000000011';
insert into profiles (id, full_name, role, user_group, active) values
  ('bbbbbbbb-0000-4000-8000-0000000000a1', 'Tekrarlı Bir', 'receptionist', 'receptionist', true),
  ('bbbbbbbb-0000-4000-8000-0000000000a2', 'Tekrarlı İki', 'receptionist', 'receptionist', true),
  ('bbbbbbbb-0000-4000-8000-0000000000a3', 'Pasif Bellboy', 'receptionist', 'bellboy', false);
-- staff : eski bitirilmiş A (13 ay önce) + şimdiki AÇIK program ataması (A gecikmiş => geciken)
select pg_temp.bitir(tests.uid('staff'), '11', now() - interval '13 months');
insert into egitim_assignments (id, profile_id, program_id, mentor_id, start_date) values
  ('e9500000-0000-4000-8000-0000000000a0', tests.uid('staff'), 'e2000000-0000-4000-8000-000000000001', tests.uid('supervisor'), tests.bugun() - 3);
insert into egitim_section_progress (assignment_id, section_id, opened_at, due_on) values
  ('e9500000-0000-4000-8000-0000000000a0', 'e2000000-0000-4000-8000-000000000011', now() - interval '3 days', tests.bugun() - 1);
-- staff2: yalnızca açık program ataması; A testi geçildi, mentor onayı bekliyor
insert into egitim_assignments (id, profile_id, program_id, mentor_id, start_date) values
  ('e9500000-0000-4000-8000-0000000000b0', tests.uid2('staff2'), 'e2000000-0000-4000-8000-000000000001', tests.uid('supervisor'), tests.bugun() - 3);
insert into egitim_section_progress (assignment_id, section_id, opened_at, due_on, test_passed_at) values
  ('e9500000-0000-4000-8000-0000000000b0', 'e2000000-0000-4000-8000-000000000011', now() - interval '3 days', tests.bugun() + 2, now() - interval '1 day');
-- super2: program ataması tamamlandi ile KAPALI (A 13 ay önce onaylı); sonra A için açık tekrar eklenecek
select pg_temp.bitir(tests.uid2('super2'), '11', now() - interval '13 months');
-- ka, kb: A'yı 13 ay önce bitirmiş (kapalı program ataması), açık program atamaları yok
select pg_temp.bitir('bbbbbbbb-0000-4000-8000-0000000000a1', '11', now() - interval '13 months');
select pg_temp.bitir('bbbbbbbb-0000-4000-8000-0000000000a2', '11', now() - interval '13 months');

-- ===== Tekrar eklenmeden ÖNCEKİ çıktılar =====
select tests.as_user(tests.uid('staff'));
select egitim_benim() as benim_staff0 \gset
select tests.as_user(tests.uid2('super2'));
select egitim_benim() as benim_super0 \gset
select tests.as_user(tests.uid('admin'));
select egitim_rapor() as rapor0 \gset
select egitim_mentor_listesi() as liste0 \gset
select tests.as_user(tests.uid('supervisor'));
select egitim_rapor() as rapor_sup0 \gset
select egitim_mentor_listesi() as liste_sup0 \gset
select tests.reset();
select egitim_durum_hesapla('e9500000-0000-4000-8000-0000000000a0') as durum_prog0 \gset

-- ===== Açık tekrarlar ekle: staff, super2, ka, kb =====
select pg_temp.tekrar('e9500000-0000-4000-8000-0000000000c1', tests.uid('staff'), 'e2000000-0000-4000-8000-000000000001', 'e2000000-0000-4000-8000-000000000011');
select pg_temp.tekrar('e9500000-0000-4000-8000-0000000000c2', tests.uid2('super2'), 'e2000000-0000-4000-8000-000000000001', 'e2000000-0000-4000-8000-000000000011');
select pg_temp.tekrar('e9500000-0000-4000-8000-0000000000c3', 'bbbbbbbb-0000-4000-8000-0000000000a1', 'e2000000-0000-4000-8000-000000000001', 'e2000000-0000-4000-8000-000000000011');
select pg_temp.tekrar('e9500000-0000-4000-8000-0000000000c4', 'bbbbbbbb-0000-4000-8000-0000000000a2', 'e2000000-0000-4000-8000-000000000001', 'e2000000-0000-4000-8000-000000000011');
update egitim_section_progress set test_passed_at = now() - interval '1 day' where assignment_id = 'e9500000-0000-4000-8000-0000000000c2';  -- super2'nin tekrarı: test geçilmiş, mentor onayı yok

-- ===== Çıktılar tekrar eklenince DEĞİŞMEZ =====
select tests.as_user(tests.uid('staff'));
select tests.check('tekrar eklenince egitim_benim değişmedi (staff: açık program + açık tekrar)', (egitim_benim() = :'benim_staff0'::jsonb)::text, 'true');
select tests.as_user(tests.uid2('super2'));
select tests.check('tekrar eklenince egitim_benim değişmedi (super2: kapalı program + açık tekrar)', (egitim_benim() = :'benim_super0'::jsonb)::text, 'true');
select tests.check('super2 benim: durum hâlâ tamamlandi', egitim_benim()->>'durum', 'tamamlandi');
select tests.as_user(tests.uid('admin'));
select tests.check('tekrar eklenince egitim_rapor değişmedi (Yönetici)', (egitim_rapor() = :'rapor0'::jsonb)::text, 'true');
select tests.check('rapor: super2 tamamlandi görünür (başlamadı / devam değil)',
  (select r->>'durum' from jsonb_array_elements(egitim_rapor()) r where r->>'profile_id' = tests.uid2('super2')::text), 'tamamlandi');
select tests.check('tekrar eklenince egitim_mentor_listesi değişmedi (Yönetici)', (egitim_mentor_listesi() = :'liste0'::jsonb)::text, 'true');
select tests.check('mentor listesinde tekrar satırı yok', (select count(*) from jsonb_array_elements(egitim_mentor_listesi()) r
  where (r->>'assignment_id')::uuid in (select id from egitim_assignments where kind = 'tekrar')), 0);
select tests.as_user(tests.uid('supervisor'));
select tests.check('tekrar eklenince egitim_rapor değişmedi (mentor)', (egitim_rapor() = :'rapor_sup0'::jsonb)::text, 'true');
select tests.check('tekrar eklenince egitim_mentor_listesi değişmedi (mentor)', (egitim_mentor_listesi() = :'liste_sup0'::jsonb)::text, 'true');
select tests.reset();
select tests.check('egitim_durum_hesapla: program ataması etkilenmedi', (egitim_durum_hesapla('e9500000-0000-4000-8000-0000000000a0') = :'durum_prog0'::jsonb)::text, 'true');
select tests.check('egitim_durum_hesapla: tekrar ataması için null', (egitim_durum_hesapla('e9500000-0000-4000-8000-0000000000c1') is null)::text, 'true');
select tests.check('egitim_sonraki_bolum: tekrar ataması için null', (egitim_sonraki_bolum('e9500000-0000-4000-8000-0000000000c1') is null)::text, 'true');
select tests.check('egitim_sonraki_bolum: program ataması için B (değişmedi)', egitim_sonraki_bolum('e9500000-0000-4000-8000-0000000000a0')::text, 'e2000000-0000-4000-8000-000000000012');

-- ===== Menü rozeti =====
select tests.as_user(tests.uid('staff'));
select tests.check('rozet: staff = geciken program (1) + kendi tekrarı (1)', egitim_rozet()::bigint, 2);
select tests.as_user(tests.uid2('super2'));
select tests.check('rozet: super2 yalnızca tekrar sayısı (program kapalı)', egitim_rozet()::bigint, 1);
select tests.as_user(tests.uid('supervisor'));
select tests.check('rozet: mentor yalnızca onay bekleyen program bölümünü sayar (tekrar yok)', egitim_rozet()::bigint, 1);
select tests.as_user(tests.uid2('staff2'));
select tests.check('rozet: staff2 yalnızca program (onay bekleyen geciken değil) + kendi tekrar satırı yok', egitim_rozet()::bigint, 0);
select tests.as_user(tests.uid('admin'));
select tests.check('rozet: Yönetici 0', egitim_rozet()::bigint, 0);
select tests.as_user(tests.uid('manager'));
select tests.check('rozet: Manager 0', egitim_rozet()::bigint, 0);
select tests.as_user(tests.uid('inactive'));
select tests.check('rozet: rolü boş (pasif) 0', egitim_rozet()::bigint, 0);
select tests.reset();

-- ===== egitim_ata ve egitim_toplu_ata: açık tekrarı olan kişiye program atanabilir =====
select tests.as_user(tests.uid('admin'));
select egitim_ata('bbbbbbbb-0000-4000-8000-0000000000a1', tests.bugun(), null, null) as ata_ka \gset
select tests.check('egitim_ata: yalnızca açık tekrarı olan kişiye program ataması yapılır',
  (select kind || ' ' || (closed_at is null)::text from egitim_assignments where id = :'ata_ka'), 'program true');
select tests.check('egitim_ata: tekrar ataması yerinde açık', (select count(*) from egitim_assignments where profile_id = 'bbbbbbbb-0000-4000-8000-0000000000a1' and kind = 'tekrar' and closed_at is null), 1);
select tests.check('egitim_ata: zaten açık PROGRAM ataması olana yine reddedilir',
  pg_temp.hata($$select egitim_ata('bbbbbbbb-0000-4000-8000-0000000000a1', tests.bugun(), null, null)$$), 'Kişinin zaten açık bir ataması var.');
select tests.check('egitim_ata: staff (açık program) reddedilir',
  pg_temp.hata($$select egitim_ata(tests.uid('staff'), tests.bugun(), null, null)$$), 'Kişinin zaten açık bir ataması var.');
select count(*) as beklenen from profiles p where p.user_group = 'receptionist' and p.active
  and not exists (select 1 from egitim_assignments a where a.profile_id = p.id and a.closed_at is null and a.kind = 'program') \gset
select egitim_toplu_ata('receptionist', tests.bugun()) as toplu \gset
select tests.check('egitim_toplu_ata: atanan sayısı açık programı olmayan aktif kişi sayısıdır', (:'toplu'::jsonb)->>'atanan', :'beklenen');
select tests.check('egitim_toplu_ata: yalnızca tekrarı olan kb program aldı',
  (select count(*) from egitim_assignments where profile_id = 'bbbbbbbb-0000-4000-8000-0000000000a2' and kind = 'program' and closed_at is null), 1);
select tests.check('egitim_toplu_ata: kb tekrarı yerinde açık', (select count(*) from egitim_assignments where id = 'e9500000-0000-4000-8000-0000000000c4' and closed_at is null), 1);
select tests.check('egitim_toplu_ata: açık programı olan staff "Açık ataması var" diye atlanır',
  (select count(*) from jsonb_array_elements((:'toplu'::jsonb)->'atlanan') r where r->>'id' = tests.uid('staff')::text and r->>'neden' = 'Açık ataması var'), 1);
select tests.reset();

-- ===== Tekrar ataması mentor / atama işlevleriyle değiştirilemez =====
select tests.as_user(tests.uid('admin'));
select tests.check('egitim_atama_degistir tekrar kimliğiyle bulunamaz', pg_temp.hata($$select egitim_atama_degistir('e9500000-0000-4000-8000-0000000000c1', tests.uid('supervisor'), null)$$), 'Atama bulunamadı.');
select tests.check('egitim_atama_kapat tekrar kimliğiyle bulunamaz', pg_temp.hata($$select egitim_atama_kapat('e9500000-0000-4000-8000-0000000000c1')$$), 'Atama bulunamadı.');
select tests.denied('Yönetici egitim_mentor_tamam ile tekrarı onaylayamaz', $$select egitim_mentor_tamam('e9500000-0000-4000-8000-0000000000c2', 'e2000000-0000-4000-8000-000000000011')$$);
select tests.as_user(tests.uid('supervisor'));
select tests.denied('mentor egitim_mentor_tamam ile tekrarı onaylayamaz', $$select egitim_mentor_tamam('e9500000-0000-4000-8000-0000000000c2', 'e2000000-0000-4000-8000-000000000011')$$);
select tests.denied('mentor egitim_mentor_tamam: mentorsuz tekrar (staff)', $$select egitim_mentor_tamam('e9500000-0000-4000-8000-0000000000c1', 'e2000000-0000-4000-8000-000000000011')$$);
select tests.reset();
select tests.check('tekrar atamaları değişmedi (açık, mentorsuz)',
  (select count(*) from egitim_assignments where id in ('e9500000-0000-4000-8000-0000000000c1', 'e9500000-0000-4000-8000-0000000000c2')
     and closed_at is null and mentor_id is null and backup_mentor_id is null), 2);
select tests.check('super2 tekrarında mentor onayı yazılmadı', (select mentor_ok_at is null from egitim_section_progress where assignment_id = 'e9500000-0000-4000-8000-0000000000c2'), true);
-- Program ataması için aynı işlevler hâlâ çalışır
select tests.as_user(tests.uid('supervisor'));
select tests.check('mentor, kendi program atamasında onay verebilir (staff2 / A)', egitim_mentor_tamam('e9500000-0000-4000-8000-0000000000b0', 'e2000000-0000-4000-8000-000000000011'), 'acildi');
select tests.reset();

-- ===== Denetim: kind, section_id, reason görünür =====
select tests.check('denetim: tekrar ekleme kaydında kind / reason / section_id',
  (select (details ->> 'kind') || ' ' || (details ->> 'reason') || ' ' || (details ->> 'section_id') from audit_log
    where table_name = 'egitim_assignments' and action = 'INSERT' and row_id = 'e9500000-0000-4000-8000-0000000000c1'),
  'tekrar periyot e2000000-0000-4000-8000-000000000011');
select tests.check('denetim: program atama kaydında kind program', (select details ->> 'kind' from audit_log
    where table_name = 'egitim_assignments' and action = 'INSERT' and row_id = :'ata_ka'), 'program');

-- ===== Arşiv engeli: pasif kişinin açık tekrarı engel değil, aktif kişinin açık tekrarı engel =====
insert into egitim_programs (id, user_group, name) values ('e2000000-0000-4000-8000-000000000031', 'bellboy', 'ÖRNEK Bellboy');
insert into egitim_sections (id, program_id, title, sort_order, target_days, test_size, published_at, repeat_months) values
  ('e2000000-0000-4000-8000-000000000032', 'e2000000-0000-4000-8000-000000000031', 'Bellboy bölümü', 1, 3, 10, now(), 6);
select pg_temp.tekrar('e9500000-0000-4000-8000-0000000000d1', 'bbbbbbbb-0000-4000-8000-0000000000a3', 'e2000000-0000-4000-8000-000000000031', 'e2000000-0000-4000-8000-000000000032');
select tests.check('arşiv engeli (bölüm): yalnızca pasif kişinin açık tekrarı varsa engel yok', (egitim_bolum_arsiv_engeli('e2000000-0000-4000-8000-000000000032') is null)::text, 'true');
select tests.check('arşiv engeli (program): yalnızca pasif kişinin açık tekrarı varsa engel yok', (egitim_program_arsiv_engeli('e2000000-0000-4000-8000-000000000031') is null)::text, 'true');
select pg_temp.tekrar('e9500000-0000-4000-8000-0000000000d2', tests.uid2('bellboy'), 'e2000000-0000-4000-8000-000000000031', 'e2000000-0000-4000-8000-000000000032');
select tests.check('arşiv engeli (bölüm): aktif kişinin açık tekrarı engeldir', egitim_bolum_arsiv_engeli('e2000000-0000-4000-8000-000000000032'), '1 kişi bu bölümde; önce atamaları kapatın veya bitmelerini bekleyin.');
select tests.check('arşiv engeli (program): aktif kişinin açık tekrarı engeldir', egitim_program_arsiv_engeli('e2000000-0000-4000-8000-000000000031'), '1 kişinin açık ataması var; önce atamaları kapatın veya bitmelerini bekleyin.');
select tests.as_user(tests.uid('admin'));
select tests.check('bölüm arşivlenemez (aktif kişinin açık tekrarı)', pg_temp.hata($$select egitim_bolum_arsivle('e2000000-0000-4000-8000-000000000032')$$), '1 kişi bu bölümde; önce atamaları kapatın veya bitmelerini bekleyin.');
select tests.check('program arşivlenemez (aktif kişinin açık tekrarı)', pg_temp.hata($$select egitim_program_arsivle('e2000000-0000-4000-8000-000000000031')$$), '1 kişinin açık ataması var; önce atamaları kapatın veya bitmelerini bekleyin.');
select tests.reset();
update egitim_assignments set closed_at = now(), closed_reason = 'tamamlandi' where id = 'e9500000-0000-4000-8000-0000000000d2';   -- aktif kişi bitirdi
select tests.as_user(tests.uid('admin'));
select egitim_bolum_arsivle('e2000000-0000-4000-8000-000000000032');
select tests.check('bölüm arşivlenir (açık tekrarı yalnızca pasif kişiye ait)', (select archived_at is not null from egitim_sections where id = 'e2000000-0000-4000-8000-000000000032'), true);
select egitim_program_arsivle('e2000000-0000-4000-8000-000000000031');
select tests.check('program arşivlenir (açık tekrarı yalnızca pasif kişiye ait)', (select archived_at is not null from egitim_programs where id = 'e2000000-0000-4000-8000-000000000031'), true);
select tests.reset();

-- ===== Yayın: açık tekrarı olan bölüm yeniden yayınlanır; tekrar ve ilerleme satırları değişmez =====
insert into egitim_drafts (section_id, body)
  select s.id, jsonb_build_object('title', 'Bölüm A (güncellendi)', 'target_days', s.target_days, 'test_size', s.test_size, 'subsections', coalesce((
    select jsonb_agg(jsonb_build_object('id', ss.id, 'title', ss.title, 'blocks', ss.blocks, 'questions', coalesce((
        select jsonb_agg(jsonb_build_object('id', q.id, 'text', q.body, 'options', q.options, 'correct', q.correct_option, 'test_only', q.test_only) order by q.sort_order, q.id)
        from egitim_questions q where q.subsection_id = ss.id and q.archived_at is null), '[]'::jsonb)) order by ss.sort_order, ss.id)
    from egitim_subsections ss where ss.section_id = s.id and ss.archived_at is null), '[]'::jsonb))
  from egitim_sections s where s.id = 'e2000000-0000-4000-8000-000000000011';
select md5(coalesce((select string_agg(a::text, '|' order by a.id) from egitim_assignments a where a.kind = 'tekrar' and a.closed_at is null), '')
        || coalesce((select string_agg(p::text, '|' order by p.id) from egitim_section_progress p join egitim_assignments a on a.id = p.assignment_id where a.kind = 'tekrar'), '')) as ozet_once \gset
select updated_at as damga from egitim_drafts where section_id = 'e2000000-0000-4000-8000-000000000011' \gset
select tests.as_user(tests.uid('admin'));
select egitim_yayinla('e2000000-0000-4000-8000-000000000011', :'damga');
select tests.reset();
select tests.check('yayın gerçekten yapıldı (başlık güncellendi)', (select title from egitim_sections where id = 'e2000000-0000-4000-8000-000000000011'), 'Bölüm A (güncellendi)');
select tests.check('yayın: açık tekrar atamaları ve ilerleme satırları değişmedi',
  md5(coalesce((select string_agg(a::text, '|' order by a.id) from egitim_assignments a where a.kind = 'tekrar' and a.closed_at is null), '')
   || coalesce((select string_agg(p::text, '|' order by p.id) from egitim_section_progress p join egitim_assignments a on a.id = p.assignment_id where a.kind = 'tekrar'), '')), :'ozet_once');
