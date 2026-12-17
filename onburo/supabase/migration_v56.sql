-- v56: Vardiya devrinde İletişim kategorisindeki görevler listelenmez (devredilecek sebep de istenmez).
-- v55'ten sonra SQL Editor'de bir kez çalıştırın. Kod değişikliği / yayın gerekmez.
begin;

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
commit;
