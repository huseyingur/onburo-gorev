# CLAUDE.md — database rules

- Every change = new `supabase/migration_vN.sql` (next is **v57**) **and** the same SQL added to `schema.sql` (it has v1–v28, v40, v42, v43, v45, v46, v47, v48, v55, v56; v29–v32 and v44 are only separate files).
- New table checklist: `enable row level security`, policies, **explicit `grant … to authenticated` / `service_role`** (this project does not auto-grant; v27 missed it and v29 needed v30), realtime `alter publication` if the UI listens, audit trigger if changes matter.
- Functions: `security definer set search_path = public`, `revoke execute … from public, anon` (and `authenticated` for trigger functions), then grant what the client needs.
- BEFORE triggers run in **alphabetical order**: `tasks_check_assignee` < `tasks_flag_auto` < `tasks_guard` < `tasks_guard_others` < `tasks_stamp`. Pick names with that in mind.
- Patching functions with `pg_get_functiondef` + `replace` (v28, v40) is fragile; prefer a full `create or replace`.
- Keep the apply-order note at the top of every migration (SQL first, then deploy, or the reverse).
