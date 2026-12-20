# CLAUDE.md — database rules

- Every change = new `supabase/migration_vN.sql` (next is **v66**) **and** the same SQL added to `schema.sql`. `schema.sql` has everything through v65 (v61 data update and v62 `court_can()` are only in their migration files) (v29–v32, v57, v58, v59, v60, `migration_shift_generator.sql`, `migration_staff_card.sql` and `migration_staff_hired_on.sql` sit in a section at the end). Deliberately not in it: v33–v39 (removed training module) and v54 (`court_can()`; the `court_*` tables are not in the repo). v49 and v50 have no migration file, only a `schema.sql` section. Always use a numbered file; do not add more unnumbered ones.
- New table checklist: `enable row level security`, policies, **explicit `grant … to authenticated` / `service_role`** (this project does not auto-grant; v27 missed it and v29 needed v30), realtime `alter publication` if the UI listens, audit trigger if changes matter.
- Functions: `security definer set search_path = public`, `revoke execute … from public, anon` (and `authenticated` for trigger functions), then grant what the client needs.
- BEFORE triggers run in **alphabetical order**: `tasks_check_assignee` < `tasks_flag_auto` < `tasks_guard` < `tasks_guard_others` < `tasks_stamp`. Pick names with that in mind.
- Patching functions with `pg_get_functiondef` + `replace` (v28, v40) is fragile; prefer a full `create or replace`.
- v65 schedules `close_contact_tasks()` with pg_cron (job `iletisim-kapat`, every hour at :01). If pg_cron was not enabled when v65 ran, enable it under Database > Extensions and re-run the `do $$` block at the end of `migration_v65.sql`; the 07:00 `/api/cron` call is only a backup.
- Keep the apply-order note at the top of every migration (SQL first, then deploy, or the reverse).
