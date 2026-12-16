-- v51 engellerini kaldırır (yetki satırları kalır)
begin;
drop policy if exists mod_devir_read on public.handover_notes;
drop policy if exists mod_devir_add on public.handover_notes;
drop policy if exists mod_devir_del on public.handover_notes;
drop policy if exists mod_bilgi_read on public.announcements;
drop policy if exists mod_bilgi_files on public.announcement_files;
drop policy if exists mod_plan_read on public.staff_plan;
drop policy if exists mod_stats_read on public.daily_stats;
drop policy if exists mod_groups_read on public.beo_groups;
drop policy if exists mod_tasks_read on public.tasks;
do $$ begin if to_regclass('public.court_apartments') is not null then drop policy if exists mod_kort on public.court_apartments; end if; end $$;
do $$ begin if to_regclass('public.court_reservations') is not null then drop policy if exists mod_kort on public.court_reservations; end if; end $$;
do $$ begin if to_regclass('public.court_log') is not null then drop policy if exists mod_kort on public.court_log; end if; end $$;
commit;
