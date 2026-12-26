-- v74: Vardiya özeti. Yalnızca okuma fonksiyonları; tablo değişmez.
-- Sıra: ÖNCE bu SQL (Supabase SQL Editor), SONRA uygulama yayını. v73'ten sonra. Tekrar çalıştırmak zararsızdır.

begin;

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

commit;
