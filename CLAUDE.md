# CLAUDE.md — Önbüro Görevler

Hotel front-office task app (Grand Sapphire, Cyprus). Next.js 14 App Router + plain JS + Supabase, deployed on Vercel. **UI text and code comments are Turkish; keep them Turkish.** Long description: `PROJECT.md` (long: `grep -n '^## '` and read only the section you need).

## Working rules (read first, saves tokens)

- Read only what you need: use the map, `grep -n` the function, view that range. No whole files "to get context".
- **Never open:** old `migration_v*.sql` files, `onburo/README.md` (outdated), `onburo/CLAUDE.md` and `onburo/PLAN.md` (stale copies of the root files; the root ones win).
- **Open only when needed:** `globals.css` (styling), `schema.sql` (database work; `grep -n` the table or function).
- Search code only: `grep -rn X onburo/app onburo/lib`.
- Plain JavaScript; no TypeScript. ESLint (`onburo/eslint.config.mjs`, `npm run lint`): any error or warning fails CI (`--max-warnings 0`); exceptions need `eslint-disable-line <rule> -- reason`. CI (`.github/workflows/test.yml`) runs lint, the unit and SQL tests and the build. Verify with `npm run build` only when asked or when touching build-sensitive code (imports, `'use client'`, routes).
- Do not add dependencies without asking. Do not reformat files you are not changing. Keep answers short.
- Never run SQL against the live database or push to `main` without being asked. Migrations are applied by hand in the Supabase SQL Editor.

## Commands

```
cd onburo && npm install
npm run dev      # local
npm run build    # production build check
npm run lint     # run after editing code
node --test test/*.test.mjs   # check-in / kayıt / eksik, onay, nav, presence, shift colours …; needs npm install first (pdfjs-dist)
```

Env (Vercel / `.env.local`): `NEXT_PUBLIC_SUPABASE_URL`, `NEXT_PUBLIC_SUPABASE_ANON_KEY`, `SUPABASE_SERVICE_ROLE_KEY`, `PIN_PEPPER` (never change), `CRON_SECRET`, optional `RESEND_API_KEY`, `MAIL_FROM`, `APP_URL`.

## Map (what lives where)

| File | Owns |
|---|---|
| `app/page.js` | `Main` state (`c` context object), `App` |
| `app/login.js` | login screen |
| `app/common.js` | shared constants and small helpers (shifts, categories, names, sorting) |
| `app/data.js` | `useLoad`, `useTaskScreen`, `fetchAll`, `Loaded`, `PageHead` |
| `app/task.js` | `Task` card and task grouping |
| `app/views.js` | Mine, ShiftView, Requests, Unassigned |
| `app/taskform.js` | TaskForm, CancelForm, NotesPanel, PresetForm |
| `app/report.js` · `manage.js` · `users.js` | Report · Manage · Users |
| `app/bulkusers.js`, `lib/bulkusers.js` | bulk user add (paste from Excel) |
| `app/trace.js` | Trace / Takip section on Bugün |
| `app/home.js` | "Bugün" page parts: `DaySummary`, `QuickTask` |
| `app/duty.js` | channel duty card on Görevlerim / Vardiya Görevleri, channel editor, take-over notification |
| `app/devir.js`, `app/api/devir` | Vardiyayı Kapat (two PIN signatures) and Vardiya Devirleri tracking page |
| `lib/errlog.js`, `app/errlog.js` | screen error log to `app_errors` (v76; shown in Denetim → Ekran hataları, admin / manager only, kept 90 days) |
| `app/court.js` | Kort Rezervasyon (padel / tennis); self-contained, own theme, double quotes |
| `app/shell.js` | `PAGES` map (add new pages here), sidebar / bottom bar, hash routing |
| `app/ui.js` | `Icon`, `Modal`, `ask()`, `toast()`, `Menu`, `Field`, `DateInput`, `TimeInput`, `Segmented`, `SearchBox`, `Loading`, `LoadError`, `Empty`, `Msg`, `errText` |
| `app/checklist.js` | sub-items list / editor, cash handover form, `TASK_SELECT` |
| `app/checkin.js` · `kayit.js` · `eksik.js` · `checkin-onay.js` | Check-in Kontrol page (`CheckinPage`): voucher PDF ↔ PMS Excel control, registration-form (kayıt belgesi) shift control and Eksik bilgi kontrolü (missing ID / phone); `checkin-onay.js` = pending-approval list (`usePendingChecks`) and the Vardiyayı Kapat card; module `checkin` in `perms.js`; shared parts in `kontrol-ortak.js`, landing cards `kontrol-giris.js`, settings `kontrol-ayar.js`, pure logic in `lib/kontrol/` |
| `lib/nav.js` | sidebar blocks (`navBlocks`) and page families (`FAMILIES`: related pages share one menu item and are switched with tabs above the page) |
| `lib/today.js`, `lib/closing.js`, `lib/errtext.js`, `lib/navguard.js`, `lib/ratelimit.js` | Bugün grouping (late / open / done), shift-closing window, Turkish error texts (`errText`), back-button and unsaved-result guards, PIN attempt limiter |
| `app/live.js` + `lib/live.js` · `app/badges.js` | realtime refresh (which table refreshes which page) · menu counters |
| `lib/duty/` | channel duty data access; the client refreshes assignments at most every 10 minutes (the database triggers of v72 do the rest) |
| `lib/recurrence.js`, `lib/pdfjs.js` | task from a recurring template (one place) · pdf.js loader with a separate worker |
| `app/assignselect.js`, `app/error.js` | assignee select with a confirm button; screen error boundary |
| `lib/checkin/`, `lib/kayit/`, `lib/eksik/` | Check-in Kontrol pure engine (`lib/eksik/`: `findMissing`, `verifyCompleted`, `eksikReport`): name / voucher parsing, comparison, PMS Excel reader, PDF report model (testable in Node); `lib/pdf.js` (jsPDF, fonts in `public/fonts`), `lib/onay.js` + `app/onaybar.js` (manager approval) |
| `app/planning.js` | `LeavePage`, `AutoPage` (auto-assign settings), `GenPage` (shift generator page) |
| `app/planexcel.js`, `lib/planexport.js` | Excel section on Plan oluştur: import (dialog in `plan.js`) and download of the published week in the same layout `lib/shiftplan.js` reads |
| `app/shiftgen.js`, `lib/shiftgen.js` | Vardiya planı (shift generator): draft grid, publish via `publish_shift_draft` (returns the assignment result); the current week opens from the published plan (`gridFromPlan`) and is edited in place; pure rules |
| `app/assign.js` | Görev atama sistemi helpers shared by `plan.js` / `shiftgen.js`: `reassign(from?, to?)` (calls `apply_plan_assignments`) and `autoText` (result sentence) |
| `lib/staffcard.js`, `lib/staffsort.js` | staff card (seniority, age) and staff ordering; the staff list lives in `plan.js` |
| `app/checkin-map.js` · `pdfsave.js` | room-type map editor for Check-in Kontrol · PDF download |
| `app/wiki.js` · `wikiadmin.js` · `wikiedit.js` · `wikifeedback.js` · `wikibackup.js` · `wikiblocks.js` | Bilgi Merkezi (page key `wiki`): reading and search, admin list (feedback, pages, archive, order), editor with photos and publish, "Bu bilgi yanlış / anlamadım" sheet and list, ZIP backup, block renderer |
| `lib/wiki/` | Bilgi Merkezi pure logic (testable in Node): `blocks.js` (block rules), `draft.js`, `search.js`, `route.js`, `order.js`, `feedback.js`, `export.js` + `zip.js` (backup), `date.js`, `categories.js` |
| `app/envanter.js` · `envanter-urun.js` · `envanter-talep.js` · `envanter-gecmis.js`, `lib/envanter/` | Envanter (`#envanter/<tab>/<team>`): weekly count, depot request, delivery with signed document, product list, history; `hesap.js` pure calculations, `link.js` task link targets (`LINKLER`) and who sees the button (`linkAcik`); `app/ayrilma.js` = unsaved-input leave guard |
| `test/sql/` | database tests for v66 (Bilgi Merkezi), v70, v77, v84 and v90 (Eğitim), v86 (Envanter), v87 (group task generation guard), v88 (count overwrite check), v89 (inventory permissions), v92 (inventory week choice) and security / performance on a throwaway PostgreSQL (`bash test/sql/run.sh` from `onburo/`; never touches the live database); `bash test/sql/concurrency.sh` runs two-session races for Eğitim stages 2 and 4 (not part of `run.sh`) |
| `app/groups.js` · `plan.js` · `leave.js` · `ops.js` · `setup.js` · `announce.js` · `handover.js` · `audit.js` · `usage.js` · `settings.js` · `perms.js` · `roles.js` · `notify.js` | one screen or feature each |
| `app/api/login`, `users`, `me`, `devir`, `cron`, `kur` | server routes (service role only here) |
| `lib/util.js` | time zone, `occursOn`, `dueFor`, `zonedIso`, `GROUPS`, `TASK_GROUPS`, `canTake` |
| `lib/presence.js`, `shiftplan.js`, `hotelimport.js`, `hotelstats.js`, `beo.js` | pure parsers / calculators (testable in Node) |
| `lib/prefs.js`, `supabase.js`, `nostore.js`, `image.js` | prefs, client, server fetch, JPEG compression |
| `supabase/migration_vN.sql`, `schema.sql` | database (latest: v92; no v4, v41, v49 or v50 file; three unnumbered migration files, see `supabase/CLAUDE.md`) |

## Code conventions

- Files that use hooks start with `'use client'`. Screens receive `c` (context: `me`, `isMgr`, `isAdmin`, `can(module, act)`, `names`, `people`, `catList`, `ver`, `bump`, `patch`, `edit`…) and `Head` (page header) as props.
- Loading data: `useLoad` / `useTaskScreen` in `data.js`; `fetchAll()` for lists that can exceed 1000 rows. Reload on `c.ver` (live updates bump it). Call `c.bump()` after writes.
- UI feedback: `toast()` for results, `ask()` instead of `confirm()` / `prompt()`, `Modal` for dialogs (`useModalClean()` after saving), `errText(error)` for messages, `Msg` for inline errors.
- Forms: `Field` wraps one input and wires label / hint. Use `DateInput` / `TimeInput`, not native pickers.
- Styling: CSS variables in `globals.css`, existing class names (`btn`, `btn ghost`, `card`, `badge`, `notice`, `pills`, …). Support dark theme by using variables, not hex colors.
- Supabase writes can return **0 rows without an error** (RLS). Use `.select('id')` and check `data.length`, as `writeTask` does.
- Categories are looked up **by name** in code: `Misafir&Takip`, `Checklist`, `Yönetim`, `Grup`. Do not rename them.

## Time rules

- Hotel time zone is `Europe/Nicosia` (DST). Never hard-code `+02:00` / `+03:00`. Use `todayStr`, `opDayStr`, `zonedIso`, `dueFor`, `dateOf`, `timeOf`, and SQL `at time zone 'Europe/Nicosia'`.
- Shifts: A 08–16, B 16–24, C 00:01–08:00 **of the next day**. C task: `due_date` = shift day, `due_at` = next day ≤ 08:00. Operational day = 08:00 → 08:00 (`opDayStr`).

## Database work

Before any schema or SQL change, read `onburo/supabase/CLAUDE.md`. Next migration is **v93**. `schema.sql` holds everything through v92 (apart from the exceptions listed in `supabase/CLAUDE.md`); keep it that way. SQL tests: `bash test/sql/run.sh` from `onburo/` (needs a local PostgreSQL; it starts and deletes its own cluster).

## Domain gotchas

- Three layers: `role` (admin / supervisor / receptionist; RLS) → `user_group` (admin, manager, supervisor, shift_leader, receptionist, santralist, rezidans, bellboy, bellcaptain, buggy, trainee, gr) → per-task `allowed_groups` (v60; empty = everyone; admin and supervisor roles always allowed; checked by `can_do()` in the DB and `canTake` in the UI). **Admin and Manager are both `role = 'admin'`.** The old `level` / `power` columns are unused; do not reintroduce them.
- Module permissions (`role_permissions`) are enforced in the DB (v51 / v55 restrictive policies). Modules: `gorevlerim`, `vardiya`, `vardiya_plani`, `bilgilendirmeler`, `gruplar`, `checkin`, `devir`, `operasyon`, `kort`, `vardiya_kapat`, `devir_takip`. `gorevlerim` is UI-only and `operasyon` only widens the `beo_groups` read (the `hotel_*` tables are not restricted); supervisors bypass the `vardiya` / `vardiya_plani` read blocks. A new user group needs default `role_permissions` rows (as v52 / v55 do), or `has_perm` returns false for it.
- "Görev şablonları" in the UI = `task_presets`; recurring definitions = `templates`.
- Tasks with sub-items have no main assignee and are not "unassigned". Misafir&Takip tasks are unassigned by design.
- `tasks.audience` / `templates.audience` (v43) limit visibility to teams via `seesTask` in `lib/util.js`; UI filter only, not RLS.
- `templates.due_after_min` (v44) = deadline N minutes after shift start.
- `handover_notes.department` (v45) is enforced by RLS via `my_team()`; keep it in step with `TEAMS` in `lib/util.js`.
- Court page access is `KORT_GROUPS` in `shell.js`. Its `court_*` tables and functions are in `migration_v75.sql` / `schema.sql`; the apartment list (data) is not in the repo.
- `auto_assigned` is written only by `apply_plan_assignments()`; a manual assignment clears it. Do not set it from the client.
- Assignment rules (v67): `apply_plan_assignments` gives a task only to someone whose real plan start is before the task's `due_at` (a D person starting 12:00 never gets a task due 09:00; nobody eligible = stays unassigned, shown in Atanmamış) and skips people with approved `leave_requests` for that day (matched like leave above; no `staff_plan` row is written). Tasks without `due_at` have no start rule. Since v68, İletişim-category tasks and items (matched by name, as in v56) are never auto-assigned to `user_group` supervisor / manager / admin (shift_leader is allowed); manual assignment is not blocked.
- Contact tasks (v67): `close_contact_tasks()` sets open `normal` tasks of the İletişim category (matched by name, as in v56) to `done` once their shift has ended (A 16:00, B 24:00, C 08:00 next day, Europe/Nicosia); `completed_by` stays empty. Run hourly by pg_cron (`iletisim-kapat`), with `/api/cron` as backup.
- In new RLS policies write `(select my_role())`, `(select has_perm(…))`, `(select auth.uid())` (v72).
- `completed_by`, `completed_at` are stamped by the database; do not trust client values.
- `profiles.email` and `notify_email` are not readable by the browser; use `/api/users` (admin) or `/api/me`.
- Server routes must use `noStoreFetch` for Supabase clients (Next caches fetch otherwise).
- Do not change `PIN_PEPPER`; do not log PINs.

- Envanter (v86): not a `role_permissions` module; access is `env_ekip()` in the DB (management = admin / supervisor roles, else the team; `gr`, `kort` and passive accounts none) and `allowed()` in `shell.js`. Counts, requests and deliveries are written only by `env_sayim_kaydet` / `env_talep_ac` / `env_talep_iptal` / `env_teslim_al`; only `env_urun` is written directly (management). Week = Monday of the week the goods are used; never preselected: the user picks this or next week on Sayım / Talep (`haftaSecenekleri`, mirrored in `env_sayim_kaydet`, v92). A blank count is rejected (0 is valid). Since v88 the screen sends `p_kontrol` / `p_onceki` and a count saved in between raises `EN409` (the screen asks before overwriting); `env_urun` / `env_sayim` / `env_talep` refresh live. Delivery requires a file in the private `envanter-belge` bucket. `tasks.link` / `templates.link` values must match `LINKLER` and the check constraints; the functions complete the linked tasks; receptionists cannot set or change `link` on a task (v89 insert policy). Since v89 cancelling the weekly request reopens the tasks it completed, `task_presets.link` is kept, `env_urun` is audited and a delivery file can only be uploaded for an open request.
- Channel duty (v48–v53): `duty_assignments` is written only by `apply_channel_assignments()` / `claim_channel()` / `assign_channel()`; people come from `duty_pool()` (receptionist, santralist, supervisor, shift_leader; keep `DUTY_GROUPS` in `duty.js` in step); not tasks.
- Shift closing (v55): `shift_closings` is written only by `devir_ver` / `devir_al` / `devir_iade`, callable by the service role after `/api/devir` verifies the signer's PIN. Resepsiyon only; tasks in the İletişim category are left out (v56, matched by name). `handover_notes` stay open until `closed_at` is set.
- Personel ayrıldı <-> kullanıcı pasif (v85): triggers keep `staff.active` and `profiles.active` (and the auth ban) together. Excel import closes logins but never reopens them; only a browser update of `staff` or the Users page does. Admin accounts are changed only by admins.
- `shift_leader` has `role = 'supervisor'`; wherever a `user_group` list names `supervisor`, include it too.
- Shift generator: `shift_drafts` / `shift_gen_settings` are manager-only; `publish_shift_draft()` overwrites that week's `staff_plan` rows for the people in the draft. `staff_private` (phone, e-mail, housing, birth date) is readable by `role = 'admin'` only; never move those fields into `staff`.
- Leave (v58): `leave_requests` rows carry `staff_id` (`user_id` may be null for staff without an account); managers enter approved leave only through `add_manual_leave()`; employees cannot request `R.I` (Resmi izin stays in `absence_types` for the Excel plan). Match leave to staff by `staff_id`, falling back to `user_id` = `staff.profile_id`. Read access (v59, `leave_read`): own rows; admin all rows; `user_group = 'supervisor'` (not shift_leader) all rows, read-only; `bellcaptain` only rows where `leave_team()` = `bellboy_buggy` (mirrors the default of `teamOf` in `lib/shiftgen.js`; keep both in step). Only admin decides or adds.
- Vardiya kontrolleri (v81-v83): records are cancelled with `kontrol_iptal`, never deleted; voucher reports are written only by `voucher_kaydet`; `devir_ver` refuses while `kontrol_eksikleri()` is not empty (mandatory kinds per shift in `checkin_settings.zorunlu_kontroller`, supervisor+ may skip with `kontrol_atla`). Gün / vardiya rule: `vardiya_an()` and `lib/kontrol/vardiya.js` must stay in step.
- Check-in reports: status changes only via `onaya_gonder`, `onay_karar`, `kb_iptal` (v47), `kontrol_iptal` and, for `eb_sessions` (v69, Eksik bilgi kontrolü), `eb_iptal`; keep the approver rule in `lib/onay.js` in step with `onay_karar()` (v73: shift_leader, supervisor, manager and admin may approve; only `user_group = 'admin'` may approve their own). `onaya_gonder('eksik')` refuses a session unless every Tamamlandı entry appears in its `guncel` verification (and a returned session loses `guncel`). Excluded markets: `checkin_settings.excluded_markets`.
- Bilgi Merkezi (v66): the browser may write only `archived_at` and `sort_order` on `wiki_pages`; content changes only through `wiki_publish()` (draft → page, copies the replaced version into `wiki_page_versions`). Editors are `my_role() = 'admin'` (Yönetici + Manager). Staff screens filter archived pages in the query **and** with `visiblePages`. Block rules live in `wiki_valid_blocks()` (SQL) **and** `lib/wiki/blocks.js`; change both together; both are tested against the same examples in `test/fixtures/wiki-blocks.json` (add a case there when a rule changes). The audit log for `wiki_pages` is content-free (`İçerik: değişti`); old content is only in `wiki_page_versions`. Every new table starts with `revoke all … from public, anon, authenticated`, then explicit grants.
- Eğitim stage 1 (v70, content writing; Yönetici and Manager, page `#egitim`): `egitim_programs/sections/subsections/questions` are read-only for the browser (select + `update(body)` on `egitim_drafts` only). Programs, sections, order, archive, publish and copy go through `egitim_*` functions that check `wiki_is_editor()`. Lessons and questions are written in a draft body (`egitim_drafts.body`, same optimistic `updated_at` lock as Bilgi Merkezi); `egitim_yayinla()` validates it and writes the live rows. Draft rules exist twice, in `egitim_valid_taslak()` (SQL) and `lib/egitim/taslak.js`, and are tested against `test/fixtures/egitim-taslak.json`; the position list exists three times in `migration_v70.sql` plus `EGITIM_GRUPLARI` (keep in step with `GROUPS` in `lib/util.js`). Sample content `supabase/ornek/` is **not** a migration and must never run on the live database.
- Eğitim stage 2 (v77, assignment and learning; `#egitim`, `#egitim/bolum|ders|test/<id>` for staff, `#egitim/mentor`, `#egitim/atama`): `egitim_assignments`, `egitim_section_progress`, `egitim_subsection_progress`, `egitim_tests` are select-only for the browser (RLS: the person, the mentor / backup while still Süpervizör, Shift Leader, Yönetici or Manager, and Yönetici + Manager); `egitim_answers` and `egitim_test_items` are readable by Yönetici + Manager only. Every write goes through `security definer` functions: `egitim_ata`, `egitim_toplu_ata`, `egitim_atama_degistir`, `egitim_atama_kapat` (editors), `egitim_benim`, `egitim_alt_bolumler`, `egitim_ders`, `egitim_soru_sonraki`, `egitim_soru_cevapla`, `egitim_test_baslat`, `egitim_test_gonder` (the assigned person), `egitim_mentor_listesi`, `egitim_mentor_tamam` (mentor, backup, editors). Correct answers never reach the browser: a wrong answer returns the correct option of that one question; a failed test returns only the subsections to repeat. Section locks (order, test passed, mentor "Tamam") are derived by `egitim_bolum_durumu`, not stored; a subsection is finished only by answering all its non-test-only questions correctly, never by a button. Pass mark 80 lives in `egitim_test_gonder` and `GECME_NOTU` (a test compares them). The mentor list returns the person under the ASCII key `kisi`. Lesson feedback reuses `wiki_feedback` (`subsection_id`, shown in the Bilgi Merkezi list with source "Ders"). `lib/egitim/api.js` wraps the RPCs (`test/egitim-api.test.mjs` compares names and parameters with `migration_v77.sql` and `migration_v84.sql`); `lib/egitim/atama.js` and `lib/egitim/durum.js` hold the screen logic. Stage 3 (report, badge) is the next bullet.
- Eğitim stage 3 (v84, report and menu badge; `#egitim/rapor`): no new tables. `egitim_rapor()` returns one row per person (open assignment, else the latest finished one; cancelled assignments and inactive people left out) with status, current section, `due_on`, overdue flag and last test score; Yönetici + Manager see everyone, a mentor or backup (still eligible per `egitim_mentor_olabilir`) only their own mentees, everyone else gets `[]`. `egitim_rozet()` is the menu number: the caller's own overdue open assignment (0 or 1) plus the mentees waiting for their "Tamam"; always 0 for Yönetici + Manager. Status and the overdue rule live in `egitim_durum_hesapla()` and `egitim_geciken_mi()` (internal, `service_role` only; overdue = section in progress and `due_on` before today in Europe/Nicosia); `egitim_benim()` and `egitim_mentor_listesi()` use the same helpers so the three screens never disagree. Nothing is computed from test scores or from tasks. `lib/egitim/rapor.js` holds the screen logic (counts, position table, filters), `app/egitimrapor.js` the screen, `useBadges` in `app/badges.js` fetches the number (only for people the menu item is shown to, never in preview mode).
- Eğitim stage 4 (v90, regular training; `#egitim/tekrar/<assignment>`, the **Düzenli eğitim** part of `#egitim/rapor`): only Eğitim sections repeat. `egitim_sections.repeat_months` (1–60, empty = never) is set per section; a repeat is an `egitim_assignments` row with `kind = 'tekrar'` (one section, `reason` `periyot` or `okunmali`, no mentor, no mentor approval, closed as `tamamlandi` by `egitim_test_gonder` in the same transaction as the passed test). Status is **derived, never stored and there is no scheduled job**: `egitim_tekrar_durumlari()` (internal, `service_role` only) gives per person and section the last completion (mentor "Tamam" of a `program` assignment, or the passed test of a finished `tekrar`), the due date (+ interval months), and `guncel` / `yaklasiyor` (≤ 30 days before due) / `doldu` / `okunmali`, all on Europe/Nicosia days. "Tekrar okunmalı" marks live in `egitim_tekrar_isaretleri` (select for Yönetici + Manager only; writes only through functions; never deleted, undone with `cancelled_*`). Functions: editors `egitim_tekrar_ayarla`, `egitim_tekrar_onizle`, `egitim_tekrar_isaretle`, `egitim_tekrar_isareti_iptal`, `egitim_tekrar_raporu`; the person `egitim_tekrarlarim`, `egitim_tekrar_basla` (advisory lock; a second call returns the same id). Every Aşama 2–3 function that reads or writes `egitim_assignments` was recreated with a `kind = 'program'` filter, so an open repeat never changes the onboarding screens, report or mentor list; the lesson, question and test functions are unchanged (except `egitim_test_gonder`). `egitimatama.js` filters `kind = 'program'` too, so **apply v90 before deploying**. `lib/egitim/tekrar.js` holds the screen logic; `app/egitimbolum.js` is the section screen shared by program and repeat mode (`ctx` prop), `app/egitimtekrar.js` the person's repeat screens, `app/egitimtekraryonet.js` the editor card and the report part. Interaction tests: `test/sql/egitim_tekrar_*.test.sql`, `concurrency.sh` E6.

- Trace / Takip (v73, `app/trace.js`, category looked up by name `Trace`): tasks with no assignee and no `due_at`, optional `start_at`, exactly one team in `audience`; receptionist-role users see and write only their own team (RLS `trace_read`, trigger `guard_trace`), admin / supervisor roles see all. Excluded from Vardiya Görevleri, Atanmamış, task-form category lists and `devir_durum`.
- "Vardiya notu" (`handover_notes`): every department writes its own at any time (bottom of Bugün, Vardiya Notları page, Vardiyayı Kapat).
- Vardiya Özeti (v74, `#ozet`, `app/ozet.js` + `lib/ozet/report.js`): read-only RPCs `vardiya_ozetleri` / `vardiya_ozeti` for the Resepsiyon team and supervisor+; window = shift start to giver signature; approval status is live, `snapshot` is frozen.
- `apply_plan_assignments` never assigns to `user_group = 'admin'` (v73).
- One-off tasks left unassigned are assigned once, at creation, by `assign_new_task()` (v91; caller's own task, under 5 minutes old; honours `audience`). Its pool rules mirror `apply_plan_assignments`; change both together.

## Open items and upcoming features

- Known issues are listed in `PROJECT.md` §10. Do not fix them silently; ask first.
- Built: Bilgi Merkezi (v66). Upcoming (`PROJECT.md` §11): onboarding / regular training / performance evaluation (new build, not the v33–v38 code; Bilgi Merkezi is its first stage); the front desk "rate" control (check-in control and shift closing already exist). Requirements approved before any code.
- UI renewal stages are tracked in `PLAN.md` (root).

## When finishing a task

State what changed in 1–3 lines, list any migration that must be run (and in which order relative to deploy), and update `PROJECT.md` / this file only if the structure, rules or open items changed.
