# Önbüro Görevler — Project Brief & Codebase Analysis 

- **Repo:** https://github.com/huseyingur/onburo-gorev (MIT license; moved from `hgfom2/onburo-gorev`)
- **Live:** https://onburo-gorev.vercel.app
- **Last updated:** 2027-01-02, latest migration `v90` (Eğitim stage 4, regular training, §11.5; v86, v88 and v89 are Envanter, §11.6; v87 is the group task generation guard). Earlier note, 2026-12-19: (v68: İletişim tasks are not auto-assigned to supervisor / manager / admin; v67: task-assignment rules and automatic closing of İletişim tasks; v66: Bilgi Merkezi, §11.4; v65: Misafir&Takip category removed; v58 / v59: leave requests; v60: task levels and role power replaced by allowed groups). The repo was last fully rescanned on 2026-12-18 (files, migrations, `schema.sql`, tests). Of the review findings (§10) only the ones marked *re-checked 2026-12-18* were compared with the code again; the rest date from `v40` (2026-12-06)
- **Scope:** source code, SQL and config in the repo only. The app was not run and the live Supabase / Vercel settings were not inspected, so anything marked *verify* depends on those.
- **Database rules:** `onburo/supabase/CLAUDE.md`.
- **Companion file:** `CLAUDE.md` holds the short working rules for AI assistants. This file is the long-form description.

---

## 1. What it is

A web app for a hotel front office (önbüro; header "Grand Sapphire · Önbüro Görevler") to plan, assign and track daily work across three shifts, plus the operational boards the front office needs around it. The whole UI is Turkish. Built for roughly 15–40 staff.

Core areas:

- **Tasks:** one-off and recurring tasks, checklists with per-person sub-items, cash handover (kasa devri) with report photo, guest request / follow-up tasks, per-task choice of which user groups may do it (`allowed_groups`; empty = everyone).
- **Shift plan:** weekly Excel plan imported into the app, leave requests, and automatic task assignment from the plan.
- **Groups (BEO):** group bookings with auto-generated tasks; BEO PDF import.
- **Operations board:** occupancy, arrivals / departures, VIP / honeymoon guests, groups, events, duty manager, weather, TCMB exchange rates. Fed by Weekly Setup uploads.
- **Announcements (Duyuru Merkezi):** per-user acknowledgement, attachments, archive, urgent popup.
- **Court booking:** padel and tennis reservations for Rezidans and management.
- **Home ("Bugün"):** day summary, own tasks, quick task entry and the channel duty card (`home.js`).
- **Channel duty (İletişim sorumluları):** WhatsApp groups and mail boxes are shared out per shift by weight, with take-over and a change log (v48–v53).
- **Shift closing and handover:** two PIN signatures, carried-over tasks with reasons, open handover notes (v55–v56).
- **Vardiya Kontrolleri (Check-in Kontrol):** voucher PDF versus PMS Excel control and registration-form (kayıt belgesi) shift control, manager approval, PDF reports (v46, v47, v57); missing ID / contact phone control from the PMS guest reservations Excel ("Eksik bilgi kontrolü", v69). One common flow for the three controls (start, check, finish with approval), reports cancelled instead of deleted (v81-v82); shift handover is blocked until the mandatory controls of the shift are done, supervisor and above may skip with a written reason (v83).
- **Shift generator and staff list:** weekly shift draft that is published into the plan, staff list with an admin-only staff card.
- **Handover notes, audit log, usage tracking, per-user settings, role permission matrix with role preview.**

## 2. Tech stack

| Layer | Choice |
|---|---|
| Frontend | Next.js 14.2 (App Router), React 18, plain JavaScript (no TypeScript), one global CSS file (`globals.css`, CSS variables, dark theme), no UI library, Inter via `next/font` |
| Backend | 6 Next.js route handlers + Supabase (Postgres with RLS, Auth, Realtime, Storage) |
| Client-only libs | `pdfjs-dist` 4.10.38 (BEO and voucher PDF parsing in the browser), `jspdf` + `jspdf-autotable` (Check-in / shift-closing PDF reports; DejaVu fonts in `public/fonts`). `.xlsx` files are read by a hand-written zip/XML reader (`lib/shiftplan.js`, uses `DecompressionStream`), no Excel dependency |
| Hosting | Vercel; daily job in `vercel.json` |
| Email | Resend (optional morning reminder) |
| External data | Open-Meteo (weather, called from the browser), TCMB `today.xml` (via `/api/kur`) |
| Tooling | Six Node test files, 49 tests (`node --test test/*.test.mjs`, needs `npm install` first; all passed on 2026-12-18); ESLint (`npm run lint`), GitHub Actions CI; no TypeScript. 7 runtime dependencies |

## 3. Repository layout

```
onburo-gorev/
├── LICENSE, .gitignore, PROJECT.md, CLAUDE.md
├── PLAN.md                       ← UI renewal plan (stages, mostly done)
└── onburo/                       ← Next.js app (Vercel Root Directory must be "onburo")
    ├── README.md                 ← outdated (covers v2 only)
    ├── CLAUDE.md, PLAN.md        ← older copies of the root files (stale, see §10 "Docs and SQL drift")
    ├── package.json, next.config.js (empty), vercel.json
    ├── public/fonts/             ← DejaVu Sans for the PDF reports
    ├── app/
    │   ├── layout.js, globals.css
    │   ├── page.js               ← app state (`Main`)
    │   ├── login.js, common.js, data.js
    │   ├── home.js               ← "Bugün": day summary, quick task
    │   ├── task.js, views.js, taskform.js
    │   ├── manage.js, report.js, users.js, bulkusers.js
    │   ├── court.js              ← court booking (padel / tennis)
    │   ├── usage.js              ← usage tracking
    │   ├── shell.js              ← sidebar + bottom bar, PAGES map, hash routing
    │   ├── ui.js                 ← icons, Modal, ask(), toast(), Menu, Field, DateInput, TimeInput, Segmented, states
    │   ├── checklist.js          ← sub-items list / editor, cash handover form
    │   ├── duty.js               ← channel duty card, channel editor, take-over notice
    │   ├── devir.js              ← "Vardiyayı Kapat" screen, carried-over banner, "Vardiya Devirleri" tracking
    │   ├── checkin.js, kayit.js, eksik.js  ← Vardiya Kontrolleri (voucher ↔ PMS, kayıt belgesi, eksik bilgi); checkin-onay.js pending list and Vardiyayı Kapat card; checkin-map.js room-type map; onaybar.js manager approval; pdfsave.js PDF download
    │   ├── envanter.js, envanter-urun.js, envanter-talep.js, envanter-gecmis.js ← Envanter: weekly count, products, depot request / delivery, history
    │   ├── groups.js             ← BEO groups, PDF import, group task rules
    │   ├── plan.js               ← shift plan, Excel import, staff matching, staff list and card
    │   ├── planning.js           ← LeavePage, AutoPage (auto-assign settings), GenPage (shift generator page)
    │   ├── shiftgen.js           ← shift generator dialog (draft grid, publish)
    │   ├── wiki.js, wikiadmin.js, wikiedit.js, wikifeedback.js, wikibackup.js, wikiblocks.js ← Bilgi Merkezi: reading and search, admin list, editor, feedback, ZIP backup, block renderer
    │   ├── egitim.js, egitimadmin.js, egitimedit.js, egitimbackup.js ← Eğitim (stage 1, content writing): route shell, positions and program tree, section editor, ZIP backup
    │   ├── egitimsoru.js, egitimortak.js, egitimvar.js, egitimmentor.js, egitimatama.js ← Eğitim (stage 2): lesson / question / test screens, shared bits, menu visibility hook, mentor list, assignment screen
    │   ├── egitimrapor.js ← Eğitim (stage 3): report screen (`#egitim/rapor`); the menu number is fetched in `badges.js`
    │   ├── egitimbolum.js, egitimtekrar.js, egitimtekraryonet.js ← Eğitim (stage 4): the section screen shared by program and repeat mode (moved out of `egitim.js`), the "Tekrar eğitimleri" card and repeat screens, the editor card for the repeat interval and "Tekrar okunmalı", the Düzenli eğitim part of the report
    │   ├── leave.js              ← off / leave requests; admin entry of approved leave, week / department filters, read-only team view (v58 / v59)
    │   ├── ops.js                ← "Haftalık Operasyon" board (day / week), weather, FX
    │   ├── setup.js              ← Weekly Setup: reservations, duty managers, VIP rules, events
    │   ├── announce.js           ← announcements, read tracking, urgent popup
    │   ├── handover.js           ← handover notes, nowShift()
    │   ├── audit.js              ← change log + "who completed what" report
    │   ├── settings.js           ← "Ayarlarım": theme, notifications, auto-logout, PIN, reminder email
    │   ├── perms.js              ← role permission matrix (MODULES, canFor, pageVisible, PermissionsCard)
    │   ├── roles.js              ← role preview (read-only view as another group)
    │   ├── notify.js             ← browser notifications, assignment alerts
    │   └── api/
    │       ├── login/route.js    ← username + PIN → session (rate limited)
    │       ├── users/route.js    ← admin-only user management (service role)
    │       ├── me/route.js       ← own reminder email, PIN change
    │       ├── devir/route.js    ← verifies the signer's PIN, then calls `devir_ver` / `devir_al` / `devir_iade` (service role)
    │       ├── cron/route.js     ← daily task generation, auto-assign, channel duty, email reminders, cleanup
    │       └── kur/route.js      ← TCMB USD / EUR / GBP rates (cached 1 h)
    ├── lib/
    │   ├── util.js               ← time zone, recurrence (occursOn), deadlines (dueFor, zonedIso), GROUPS, TEAMS, TASK_GROUPS, canTake
    │   ├── supabase.js           ← browser client with read-only guard for role preview
    │   ├── nostore.js            ← fetch with cache:'no-store' for server-side Supabase calls
    │   ├── prefs.js              ← account prefs (user_prefs), device prefs (localStorage), auto-logout
    │   ├── shiftplan.js          ← Excel reader + shift plan parser (pure functions)
    │   ├── shiftgen.js           ← shift generator rules and defaults (pure)
    │   ├── staffcard.js, staffsort.js ← seniority / age helpers, staff ordering (pure)
    │   ├── wiki/                 ← Bilgi Merkezi pure logic: blocks (rules, mirrors SQL `wiki_valid_blocks`), draft, search, route, order, feedback, export + zip (backup), date, categories
    │   ├── egitim/               ← Eğitim pure logic: route, draft rules (mirror SQL `egitim_valid_taslak`), summary, export (backup), db calls; stage 2: `api.js` (RPC wrappers), `durum.js` (status labels, menu rule), `atama.js` (mentor / assignment lists); stage 3: `rapor.js` (report counts, position table, filters); stage 4: `tekrar.js` (status labels, due text, interval check, preview / confirm texts, report rows)
    │   ├── hotelimport.js        ← reservation list and duty manager Excel parsers (pure)
    │   ├── hotelstats.js         ← occupancy, density score, VIP rules, groups (pure)
    │   ├── beo.js                ← BEO PDF → group form fields
    │   ├── checkin/, kayit/, eksik/, nav.js ← Check-in Kontrol engine (eksik/: missing-info detection and report; nav.js: sidebar blocks): name / voucher parsing, comparison, PMS Excel reader, report model (pure)
    │   ├── envanter/             ← Envanter pure calculations (`hesap.js`) and task link targets (`link.js`)
    │   ├── onay.js               ← approver rank for report approval (mirrors SQL `onay_sira()`)
    │   ├── pdf.js                ← jsPDF report builder
    │   ├── presence.js           ← usage tracking calculations (pure)
    │   ├── bulkusers.js          ← bulk user list parser (pure)
    │   └── image.js              ← browser JPEG compression
    ├── supabase/
    │   ├── schema.sql            ← v1–v68 merged, plus the unnumbered shift generator / staff card files (not v33–v39, v54)
    │   ├── migration_v2 … v68.sql ← no v4, v41, v49, v50 file (v49 / v50 exist only in schema.sql); v33–v38 deleted
    │   ├── migration_shift_generator.sql, migration_staff_card.sql, migration_staff_hired_on.sql ← unnumbered
    │   ├── rollback_v51.sql
    │   ├── wiki_metrics.sql      ← Bilgi Merkezi metrics: read-only queries run by hand in the SQL Editor (not a migration)
    │   ├── ornek/                ← ÖRNEK Resepsiyonist training content (JSON, generator, generated SQL): test branch only, NOT a migration
    │   └── CLAUDE.md             ← database rules
    └── test/                     ← checkin, io (PDF → compare), kayit, onay, presence, shift colour, Bilgi Merkezi (`wiki-*.test.mjs`, `fake-db`, `schema-sync`) tests + fixtures; `test/sql/` = database tests on a throwaway PostgreSQL (`bash test/sql/run.sh`)
```

## 4. Architecture

- **The browser talks directly to Supabase** with the public anon key. Security is enforced by RLS policies and triggers in the database, not by the Next.js layer.
- **Server routes exist only for what needs the service-role key:** PIN login, user administration, own-account changes, shift-closing signatures (`/api/devir`), the daily cron.
- **Login:** username becomes `<username>@onburo.local`; the password is `PIN + PIN_PEPPER`. `/api/login` signs in on the server and returns tokens; the client calls `setSession`. An email / password fallback ("first admin") is on the login page.
- **Routing:** hash based (`#shift`, `#plan` …) through `useHashPage`; allowed pages come from `PAGES` + `allowed()` + `canFor()`.
- **Live updates:** the client subscribes to tasks, notes, items, cash handovers, groups, handover notes, leave requests, channel duty, shift closings and hotel tables; any change triggers a debounced (800 ms) reload (`c.ver`). Also reloads on tab focus and polls every 5 minutes.
- **Time zone:** `Europe/Nicosia` everywhere (DST aware: `zonedIso`, `dueFor`, SQL `at time zone`). The old hard-coded `+03:00` is gone.
- **Data loading:** `fetchAll()` pages past the 1000-row Supabase limit; `useLoad()` handles loading / error / stale states.
- **Role preview:** an admin can open any group's screens read-only; writes are blocked client-side (`setReadOnly`) because the session is still the admin's.

## 5. Data model (main tables)

| Area | Tables |
|---|---|
| People | `profiles` (`role` admin / supervisor / receptionist, `user_group`, `power` (unused since v60), `active`, `username`; `email` and `notify_email` readable by the server only), `user_prefs`, `role_permissions` |
| Tasks | `categories` (`mgr_only`), `templates`, `template_items`, `tasks` (status, `due_date`, `due_at`, `allowed_groups` (v60; `level` column kept but unused), `kind`, `auto_assigned`, `completed_by`, `group_id`, `rule_id`), `task_items`, `task_notes`, `task_presets`, `cash_handovers` |
| Groups | `beo_groups`, `group_rules` |
| Shift plan | `shift_types`, `absence_types`, `staff`, `staff_plan`, `daily_stats`, `plan_notes`, `plan_imports`, `leave_requests`, `assign_settings` |
| Hotel board | `hotel_imports`, `hotel_reservations`, `duty_managers`, `hotel_events`, `hotel_vip_rules` |
| Shift generator | `shift_gen_settings`, `shift_drafts`; staff card `staff_private` (admin role only), `staff.hired_on` |
| Channel duty (v48–v53) | `duty_channels`, `duty_assignments`, `duty_log` |
| Shift closing (v55) | `shift_closings`; `handover_notes.closed_at` / `closed_by` |
| Check-in Kontrol (v46, v47, v57, v69) | `kb_sessions`, `kb_entries` (registration forms), `eb_sessions`, `eb_entries` (missing ID / phone control, v69), `checkin_reports`, `checkin_report_rows`, `checkin_settings`, `concept_map`, `room_alias`, `checkin_room_map` |
| Bilgi Merkezi (v66) | `wiki_pages` (published pages), `wiki_drafts` (one draft per page, optimistic lock), `wiki_page_versions` (replaced versions), `wiki_feedback` ("info wrong / did not understand") |
| Eğitim stage 2 (v77) | `egitim_assignments` (one open per person, mentor, backup), `egitim_section_progress` (opened, `due_on`, test passed, mentor OK), `egitim_subsection_progress` (completed / excluded), `egitim_answers`, `egitim_tests` + `egitim_test_items` (drawn questions, score). Browser: select-only; writes only through `egitim_*` functions |
| Eğitim stage 3 (v84) | no new table; functions `egitim_rapor()`, `egitim_rozet()` (browser) and `egitim_durum_hesapla()`, `egitim_geciken_mi()` (internal) |
| Eğitim stage 4 (v90) | new `egitim_tekrar_isaretleri` ("tekrar okunmalı" marks: note, `due_on`, cancel fields; select for Yönetici + Manager only); new columns `egitim_sections.repeat_months`, `egitim_assignments.kind` (`program` / `tekrar`), `.section_id`, `.reason` (`periyot` / `okunmali`); functions `egitim_tekrar_ayarla`, `_onizle`, `_isaretle`, `_isareti_iptal`, `egitim_tekrar_raporu()` (editors), `egitim_tekrarlarim()`, `egitim_tekrar_basla()` (person), `egitim_tekrar_durumlari()` (internal); 15 stage 2–3 functions recreated with a `kind = 'program'` filter, `egitim_test_gonder`, `egitim_rozet`, `egitim_program_kopyala` extended |
| Eğitim (v70) | `egitim_programs` (one active program per position), `egitim_sections` (main sections, `target_days`, `test_size`), `egitim_subsections` (lessons: blocks), `egitim_questions` (options, `correct_option`, `test_only`), `egitim_drafts` (one draft per section, optimistic lock) |
| Envanter (v86) | `env_urun` (product list), `env_sayim` + `env_sayim_satir` (weekly count per team), `env_talep` + `env_talep_satir` (depot request and delivery); `tasks.link`, `templates.link` |
| Court | `court_apartments`, `court_reservations`, `court_log` (v75) |
| Other | `app_presence`, `handover_notes`, `announcements`, `announcement_reads`, `announcement_files`, `audit_log`, `login_attempts` (service role only) |
| Storage | `kasa-raporlari` (JPEG, 2 MB), `bilgilendirme-ekleri` (JPG / PNG / PDF, 5 MB), `wiki-foto` (JPEG, 2 MB), `envanter-belge` (JPEG / PDF, 5 MB); all private |

Key functions and triggers: `my_role`, `my_user_group`, `group_ok`, `can_do`, `has_perm`, `leave_team`, `cat_visible`, `norm_name`; `guard_task_update`, `guard_task_others`, `guard_item_update`, `guard_group_update`, `guard_announcement`, `guard_leave`; `check_*_assignee`; `copy_template_items`; `sync_task_from_items`; `stamp_task_completion`, `stamp_announcement`, `flag_auto_assign`; `audit_row`; RPCs `generate_group_tasks`, `import_shift_plan`, `apply_plan_assignments`, `import_reservations`, `publish_shift_draft`, `add_manual_leave`; channel duty `apply_channel_assignments`, `claim_channel`, `duty_pool`; shift closing `devir_durum`, `devir_onizleme`, `devir_ver`, `devir_al`, `devir_iade`, `devir_notu_kapat`; check-in approval `onaya_gonder`, `onay_karar`, `onay_sira`, `kb_iptal`, `purge_checkin_reports`; `my_team`, `task_mine`; Bilgi Merkezi `wiki_publish`, `wiki_valid_blocks`, `wiki_is_editor`, `wiki_pages_audit`.

> Naming trap: in the UI "Görev şablonları" means `task_presets` (quick fill); recurring definitions are `templates` ("Tekrarlayan").
> Training module: added in v33–v38 and **removed in v39** (tables and functions dropped). Issue #41 (onboarding) will start fresh.

## 6. Roles and permissions

Three layers decide what a user can do:

1. **`role`** (DB level): `admin`, `supervisor`, `receptionist`. RLS and triggers use this.
2. **`user_group`** (`admin`, `manager`, `supervisor`, `shift_leader`, `receptionist`, `santralist`, `rezidans`, `bellboy`, `bellcaptain`, `buggy`, `trainee`, `gr`). Admin and Manager both have `role = 'admin'`. Supervisor and Shift Leader (v55) have `role = 'supervisor'`. Santralist, Rezidans, Bellboy, Bellcaptain, Buggy, Trainee and GR have `role = 'receptionist'`.
3. **Allowed groups per task** (v60, replaces task level and role power): `tasks`, `templates` and `task_presets` have `allowed_groups text[]`. Empty / null = everyone can do it; otherwise only the listed receptionist-role groups (`receptionist`, `santralist`, `rezidans`, `bellboy`, `bellcaptain`, `buggy`, `trainee`, `gr`). `admin` and `supervisor` roles (Manager, Shift Leader included) can always do it. Enforced by `can_do()` / `group_ok()` in the assignee and completion triggers. The old `level` and `profiles.power` columns and `my_power()` / `power_of()` stay in the database but no rule uses them (drop in a later version). This is separate from the visibility team choice (`audience`).

Module permissions (`role_permissions`, group × module → view / add / edit / delete) cover `gorevlerim`, `vardiya`, `vardiya_plani`, `bilgilendirmeler`, `gruplar`, `checkin`, `devir`, `operasyon`, `kort`, `vardiya_kapat`, `devir_takip`. Since v51 / v55 they are enforced in the database through `has_perm` and restrictive policies, with two gaps: `operasyon` only widens the `beo_groups` read (the `hotel_*` tables are not restricted by it), and admin / supervisor roles bypass the `vardiya` / `vardiya_plani` read blocks. Admin and Manager groups always pass `has_perm`.

| Action | Admin / Manager | Supervisor | Receptionist-role groups |
|---|:-:|:-:|:-:|
| See tasks | all | all | all except `mgr_only` categories (Yönetim, Grup) |
| Create tasks, templates, presets | ✔ | ✔ | tasks only: a normal open task in a category they can see, created by themselves (v49; follow-ups stay unassigned); no templates or presets |
| Edit details, assign, delete | ✔ | ✔ | ✘ |
| Complete a task | ✔ | ✔ | any task their group may do; others' tasks can be completed or own completion undone; cash handover only as giver / receiver |
| Tick a checklist item | ✔ | ✔ | any item of a task their group may do |
| Cancel a task | ✔ | ✔ | own / created by them |
| Notes | ✔ | ✔ | on tasks assigned to them |
| Announcements, groups | ✔ | per `role_permissions` | per `role_permissions` |
| Shift plan import, auto-assign settings, staff matching | ✔ | ✔ | ✘ |
| Leave requests: decide, enter leave for any staff member (v58) | ✔ | ✘ | ✘ (can file and withdraw own; cannot request `R.I` Resmi izin) |
| Leave requests: see others' (v59, read-only) | all | `supervisor` group: all teams (Shift Leader: own only) | `bellcaptain`: Bell & Buggy team only; others: own only |
| Audit log | ✔ | ✔ | ✘ |
| Weekly Setup, Users, Role permissions | ✔ | ✘ | ✘ |

## 7. Screens (`PAGES` in `shell.js`)

| Key | Label | Who |
|---|---|---|
| wiki | Bilgi Merkezi | everyone signed in (group Günlük, not a permission module); admin and manager (`role = 'admin'`) also get the admin list `#wiki/yonetim` (feedback, pages, archive, order, ZIP backup) and the editor `#wiki/duzenle/<draft>`; emergency pages `#wiki/acil` are never locked |
| egitim | Eğitim | Yönetici / Manager (`role = 'admin'`): positions `#egitim`, program tree `#egitim/program/<id>`, section editor `#egitim/duzenle/<section>`, ZIP backup, `#egitim/atama`, `#egitim/mentor`, `#egitim/rapor`. Staff with an assignment and mentors with mentees: `#egitim`, `#egitim/bolum|ders|test/<id>`, `#egitim/tekrar/<assignment>` (+ `/ders/<lesson>`, `/test`), `#egitim/mentor`, `#egitim/rapor` (mentors only; their own mentees) (group Günlük, not a permission module; the menu item shows only to them) |
| mine | Bugün | everyone; also tasks where only a sub-item is assigned, open follow-ups, day summary, channel duty, quick task |
| ops | Haftalık Operasyon | per permission `operasyon` (data from Weekly Setup) |
| envanter | Envanter | group Operasyon, not a permission module: management and the Resepsiyon / Bellteam / Rezidans teams (not `gr`, `kort`); tabs Sayım (all), Talep and Teslim (management, Bellteam), Ürünler and Geçmiş (management) |
| bilgi | Duyuru Merkezi | per permission |
| shift | Vardiya Görevleri | per permission `vardiya` |
| plan | Shift | per permission `vardiya_plani`; managers import / configure |
| handover | Vardiya Devir Notları | per permission `devir` |
| kapat | Vardiyayı Kapat | per permission `vardiya_kapat` (Resepsiyon) |
| devirler | Vardiya Devirleri | per permission `devir_takip` |
| groups | Grup Operasyonları | per permission |
| checkin | Vardiya Kontrolleri | per permission `checkin`; kayıt belgesi, voucher and eksik bilgi controls; approval by manager rank (`lib/onay.js`); setting `excluded_markets` (default MICE, CASINO) |
| kort | Kort Rezervasyon | `KORT_GROUPS` (Rezidans, Santralist, Supervisor, Shift Leader, Manager, Admin) and permission `kort` |
| manage, presets, rec, duty, un | Yeni görev ekle, Hızlı şablonlar, Tekrarlayan görevler, İletişim sorumluları, Atanmamış | managers (admin / supervisor) |
| staffs, auto, gen, report | Personel listesi, Görev atama sistemi, Vardiya planı, Personel raporu | managers |
| leave | İzin istekleri | admin |
| setup, users, roles | Haftalık Operasyon Kurulum, Kullanıcılar, Rol yetkileri | admin |
| audit, usage | Denetim, Kullanım takibi | managers |
| settings | Ayarlarım | everyone |

Sidebar order (Günlük): Bugün, Haftalık Operasyon, Grup Operasyonları, then the indented **Vardiya** block (Vardiya Görevleri, Devir Notları, Vardiyayı Kapat, Vardiya Kontrolleri), Duyuru Merkezi, Shift, Kort Rezervasyon, Bilgi Merkezi, Eğitim (Yönetici and Manager only). The red Acil durum buttons are hidden for now (`#wiki/acil` still works). Vardiyayı Kapat shows a card of controls awaiting approval (links open `#checkin/<kayit|voucher|eksik>/<id>`).

The old `request` page (Misafir Talep ve Takip) is gone; guest requests are created from the home page.

## 8. Business rules

- **Shifts:** A 08:00–16:00, B 16:00–00:00 (default deadline 23:59), C 00:01–08:00 **of the next calendar day**. A C task has `due_date` = shift day and `due_at` = next day ≤ 08:00. The operational day runs 08:00 → next 08:00 (`opDayStr()`), the default date of Vardiya Operasyonları. Completed in v7 / v10.
- **Recurring tasks:** one `template` per shift (multi-shift selection creates several). Cron generates the day's tasks and **catches up the last 3 days** if a run was missed. Saving a recurring task also inserts today's task immediately.
- **Checklists:** a parent task with sub-items cannot be completed until all items are done; ticking the last item completes the task automatically, un-ticking reopens it (v12, DB trigger + UI).
- **Cash handover:** cannot be marked done without a `cash_handovers` row (giver ≠ receiver, JPEG report ≤ 1.8 MB after browser compression).
- **Follow-up tasks (Misafir&Takip):** created by anyone, always unassigned, visible in every shift from start day until the end date or completion, not counted as "unassigned".
- **Yönetim / Grup categories:** `mgr_only`; hidden from receptionist-role users. Group tasks are generated in shift B (v24) and never assigned to receptionist-role rule owners.
- **Auto-assignment (v23, v40):** when enabled in Görev atama sistemi, `apply_plan_assignments` distributes unassigned template-generated tasks and open sub-items to people on the day's plan (account linked to `staff`, department in the configured list). Half-shifts (D, E, F, M) map to the shift they overlap most. Least loaded person wins; the person's group must be in the task's allowed groups (v60; empty = everyone; tasks with fewer allowed groups are placed first). Admin and Manager are excluded from the pool. Manual assignments are never touched; system ones carry `auto_assigned` and show a "Plana göre" badge. Runs from cron, plan import, staff matching, the settings dialog and template creation / resume. (v67) A person must start before the task's `due_at` by their real plan start (nobody eligible = the task stays unassigned), approved leave removes the person from the pool even without a plan row, and the Görev atama sistemi page has "Görevleri şimdi yeniden ata" (rest of the week). Vardiya planı opens the current week from the published plan; "Yayınla ve görevleri yeniden ata" reports how many tasks changed. (v68) İletişim-category tasks and items are never auto-assigned to `user_group` supervisor / manager / admin (shift_leader is allowed); manual assignment is not blocked.
- **Contact tasks auto-close (v67):** `close_contact_tasks()` marks open İletişim-category tasks done when their shift ends (A 16:00, B 24:00, C 08:00 next day). pg_cron runs it hourly at :01 (`iletisim-kapat`); `/api/cron` calls it daily as a backup. `completed_by` is left empty.
- **Channel duty (v48–v53):** `duty_channels` (WhatsApp / mail, with a weight) are distributed per shift over the people on the plan (`duty_pool`: receptionist, santralist, supervisor, shift leader); least weighted load wins. A person can take a channel over (`self`) or a manager assigns it (`manual`); both survive re-runs. Deleted channels keep their history. Runs from cron and from the screen.
- **Shift closing (v55, v56):** open Checklist tasks block closing; the outgoing and the incoming person sign with their PIN (`/api/devir`); every carried-over task needs a reason (İletişim category tasks are left out); open handover notes stay open until `closed_at`. A returned closing (`iade`) can be redone.
- **Eksik bilgi kontrolü (v69):** `eb_sessions` / `eb_entries`; status changes only via `onaya_gonder('eksik')`, `onay_karar`, `eb_iptal`; missing ID = TC and passport both empty, missing phone = contact phone empty (values are never stored, only empty / filled); markets in `checkin_settings.excluded_markets` are skipped; every Tamamlandı entry must appear in a fresh Excel check (`guncel`) before the session can go to approval, and a returned (`geri`) session loses `guncel`; entries stamp `updated_by` / `updated_at` by trigger.
- **Check-in reports (v46, v47):** sessions go `acik` → `bekliyor` → `onaylandi` or `geri`; the approver must be supervisor rank or higher, must not be one of the preparers, and must outrank the highest-ranked preparer (an admin may approve an admin's report); ranks: supervisor 2, manager 3, admin 4 (`onay_sira`, mirrored in `lib/onay.js`). Raw PDF / Excel files are not stored; result rows are deleted after the retention period (default 30 days, approved reports 1 year; cron runs `purge_checkin_reports`).
- **Shift generator:** drafts live in `shift_drafts`; `publish_shift_draft` replaces the week's `staff_plan` rows for the people in the draft and runs auto-assignment.
- **Envanter (v86):** the week is not preselected: the counter and management pick "Bu hafta" or "Sonraki hafta" from a dropdown (v92; run `migration_v92.sql` before deploy). Talep shows only the chosen week's requests; older weeks with an undelivered request are listed too. On Sunday each team counts its own products; on Monday management opens one weekly request (extra requests any day); Bellteam or management receive it once, with the signed delivery document (photo or PDF, required). Suggested amount: occupancy products = (expected arrivals + extra) × per person + minimum − on hand; fixed products = the set amount when on hand ≤ minimum; rounded up to whole packs. On hand counts only the teams that currently count the product. Expected arrivals come from the week's reservation list, otherwise typed by hand. Short deliveries are recorded, not re-ordered automatically. A task or recurring task can carry a link (count per team, request, delivery): open tasks show a button to the page. Saving a team's count completes that team's count tasks; opening the **weekly** request completes the request tasks; receiving the **weekly** request completes the delivery tasks (extra requests complete nothing). Only open tasks with `due_date` from the Sunday before that week (or today, if earlier; v92) to its Sunday, and not later than today, are completed (`env_gorev_tamamla`); tasks with unfinished sub-items, and tasks the task guard refuses for the person saving (allowed groups), stay open. Manual completion still works. History consumption counts deliveries in the week they were actually received (`teslim_at`, hotel time), not the week of the request.
- **Late:** open and `due_at` in the past.
- **Cancel:** reason ≥ 3 characters (DB constraint).
- **Completion stamp:** `completed_by` / `completed_at` are written by the database (`stamp_task_completion`).
- **Leave requests:** file → admin approves / rejects; approval does not change the imported plan. Employees cannot request `R.I` (Resmi izin; v58, also enforced by the insert policy); `R.I` stays in `absence_types` for the Excel plan.
- **Manual leave (v58):** admin / manager enters approved leave for any staff member (also staff without an app account) through `add_manual_leave()`, e.g. annual leave nobody requested. `leave_requests.staff_id` links the row to `staff`; `user_id` may be null. Approved leave is a fixed absence in the shift generator draft; pending leave is only a warning.
- **Leave visibility (v59):** `leave_read` lets a user see own rows, admin all, `user_group = 'supervisor'` all (read-only, not Shift Leader) and `bellcaptain` the Bell & Buggy team (`leave_team()`, same default as `teamOf` in `lib/shiftgen.js`: account group, title and department; a per-person team override in the generator settings is not used, so a bell person with a different title is not visible to the bellcaptain). The admin leave card has Tümü / Haftalık (week navigation) and department filters.
- **Deactivating a user:** `active = false` (RLS then denies everything) and the auth user is banned.
- **Retention:** audit log 1 year, `login_attempts` 24 h (cron cleans both).

## 9. Configuration

| Variable | Required | Used for |
|---|:-:|---|
| `NEXT_PUBLIC_SUPABASE_URL` | ✔ | Supabase endpoint |
| `NEXT_PUBLIC_SUPABASE_ANON_KEY` | ✔ | Browser client |
| `SUPABASE_SERVICE_ROLE_KEY` | ✔ | User admin, login throttling, cron (server only) |
| `PIN_PEPPER` | ✔ | Appended to PINs; never change it after users exist or every PIN becomes invalid |
| `CRON_SECRET` | ✔ | Bearer token the cron endpoint checks |
| `RESEND_API_KEY`, `MAIL_FROM`, `APP_URL` | optional | Morning reminder emails |

**New install:** create a Supabase project → run `supabase/schema.sql` (it now contains everything through v90 and the shift generator / staff card; do not run v33–v39 and do not run old migration files on top) → load the apartment list into `court_apartments` (from a backup or CSV; without it no court reservation can be saved) → turn **off** "Allow new users to sign up" (Authentication settings) → add the first user under Authentication → promote it with `update profiles set role='admin', user_group='admin' …` → set env vars in Vercel (Root Directory `onburo`) → deploy → log in with the email fallback and give yourself a username and PIN.

**Schedule (`onburo/vercel.json`):** daily 07:00 Europe/Nicosia, `GET /api/cron`, checks `CRON_SECRET`. Generates today's tasks (with catch-up), runs auto-assignment and channel duty distribution, sends reminder emails, deletes old audit / login-attempt / presence rows and expired check-in reports.

## 10. Review findings (status after re-reading `main`)

Severity is my judgement from the code. Items marked *verify* depend on settings outside the repo.

### Fixed since the first review

| Old # | Finding | Now |
|---|---|---|
| 2 | No login attempt limit | `login_attempts` table: 5 failures / 15 min per username, 20 per IP; PIN change in `/api/me` limited to 5 / 15 min |
| 3 | Assignee could falsify completion stamps | `completed_by` / `completed_at` stamped by trigger (v18) |
| 8 | No catch-up after a failed cron run | cron generates the last 3 missing days |
| 9 | Checklist did not auto-complete, no progress | DB trigger + UI progress (v12) |
| 11 | Hard delete with no trace | `audit_log` records changes (delete of manual tasks too); permanent delete still exists |
| – | Hard-coded `+03:00` | `zonedIso` handles DST; SQL uses `at time zone 'Europe/Nicosia'` |
| 5 (part) | Assignment dropdowns listed everyone | dropdowns filter by allowed groups (earlier: power) and `mgr_only`; auto-assign respects both |

### Open

| # | Sev. | Finding | Suggested fix |
|---|---|---|---|
| 1 | Low (settings verified) | `handle_new_user()` creates a profile for every new auth user and `profiles.active` defaults to `true`. Public sign-up is **closed** in the live Supabase project (confirmed by the owner), so this is no longer exploitable. It only matters if sign-up is ever re-enabled, or for a fresh install | Defense in depth: default new profiles to `active = false` (`/api/users` already sets `active: true`). Keep "Allow new users to sign up" off and mention it in the install steps |
| 2 | Medium (*verify*; still open, re-checked 2026-12-18) | `role_permissions` (v27) has RLS but **no `grant … to authenticated`** anywhere in `schema.sql` or the migrations; v29 needed v30 for the same reason. If the live database got grants some other way, a fresh install from `schema.sql` would silently fall back to "view only" for everyone because `usePermissions` ignores the error | Add explicit grants (select to authenticated; insert / update / delete to authenticated, RLS limits to admin) in a new migration and in `schema.sql` |
| 3 | Medium | Cash report photos: any active user can read every file and upload to any path in `kasa-raporlari`; giver / receiver is set by one side without confirmation | Scope storage policies to the task and its participants plus managers |
| 4 | Medium (still open, re-checked 2026-12-18) | Guest data (names, room numbers, VIP lists) in `hotel_reservations` is readable by every active user including Trainee, Bellboy and Buggy. Since v51 the Operations page has an `operasyon` module, but it is UI-only for the hotel tables (it only widens the `beo_groups` read) | Add a restrictive policy on `hotel_reservations` / `duty_managers` / `hotel_events` using `has_perm('operasyon','view')` |
| 5 | Low–Med | Lockout is also a DoS: anyone who knows a username can lock that user out for 15 minutes with 5 bad PINs. PINs are still 4–6 digits | Lock per username + IP pair, or add a short delay; allow longer PINs |
| 6 | Low (re-checked 2026-12-18) | `cancelled_by`, `cancelled_at` and `cancel_reason` can still be set by the client on update (no stamp trigger like `completed_by`). `created_by` is now forced to the caller for receptionist-role inserts (v49) but not for admin / supervisor | Stamp them in a trigger |
| 7 | Low (changed, re-checked 2026-12-18) | v51 / v55 enforce most modules in the database. Still UI-only: `gorevlerim` and `operasyon` (for hotel tables); supervisors bypass the `vardiya` / `vardiya_plani` blocks on purpose | Relabel the matrix for the modules that stay UI-only |
| 8 | Low (re-checked 2026-12-18) | `has_perm` returns false for any non-admin / non-manager group without a `role_permissions` row, `canFor` in the UI returns true. v51 and v55 insert the missing rows for the known groups, so it only bites a newly added group | Add the default rows whenever a group is added (as v52 / v55 do) or make both agree |
| 9 | Low | `/api/users` POST is not atomic (auth user created, then profile updated; failure leaves an orphan) | Roll back on failure |
| 10 | Low | `next.config.js` is empty: no security headers (CSP, frame, referrer) | Add headers |
| 11 | Low | `leave_requests`: the owner's cancel policy does not restrict `decision_note`, so an employee can write that column while withdrawing | Add the column to the `with check` or drop the grant for non-admins |
| 12 | Info | Management-only (`mgr_only`) assignment is enforced in UI and auto-assign only; no DB check | Optional trigger |
| 13 | Fixed (v75) | Court tables and functions are now recorded in `migration_v75.sql` / `schema.sql` | The apartment list is data: keep it in backups |
| 14 | High (*verify*) | Supabase free plan has no automatic backups. Signed shift closings and approved check-in reports (kept 1 year) now live only in the database | Paid plan or scheduled export |
| 15 | Medium (new, 2026-12-18) | Unnumbered migrations (`migration_shift_generator.sql`, `migration_staff_card.sql`, `migration_staff_hired_on.sql`) and v49 / v50 (no file) break the "one file per version" rule; the live apply order is not recorded | Fold them into numbered files or note the live state in `schema.sql` |
| 16 | Low (new, 2026-12-18) | `onburo/CLAUDE.md` and `onburo/PLAN.md` are stale copies of the root files and say "next migration v51" while the root says v58; tools that load every `CLAUDE.md` see conflicting rules | Delete the copies or make them one-line pointers |

### Product and maintainability gaps

- Staff report counts only `tasks.assignee`; sub-item work is not in the weekly numbers (the page says so). No CSV / Excel export.
- Reminders are email only (Resend) plus in-app banners and browser notifications that work only while a tab is open. No push.
- Permanent task delete still exists (`Görevi sil`); only the audit log keeps a trace.
- Every realtime change reloads each client's lists. Fine for this team size.
- Recurrence logic exists in two places: the client inserts today's task when saving a recurring definition and the cron does the same, with `occursOn` / `dueFor` shared from `lib/util.js`.
- **Few tests**: 49 tests cover Check-in / kayıt, approval rank, usage presence and shift colours. Still none for `occursOn`, `dueFor`, `zonedIso`, `parsePlan`, `parseBeo`, `dayStats` or `lib/shiftgen.js`; `lib/shiftplan.js`, `lib/hotelimport.js`, `lib/hotelstats.js` are pure functions and easy to test in Node. `io.test.mjs` needs `npm install` (it imports `pdfjs-dist`).
- Docs and SQL drift: `README.md` only covers v2; `schema.sql` was brought to v57 on 2026-12-18 and v58 / v59 were appended on 2026-12-19 (v29–v32 and v57–v59 are appended in a section at the end, not in version order); migrations are not idempotent and not in `supabase/migrations`; `meal_notes` and `beo_no` columns on `beo_groups` look unused.
- `vercel.json` uses a `schedules` block with `timezone` and `requestMethod` instead of the classic `crons` array (UTC only). *Verify* this is the intended Vercel feature and that the job actually runs at 07:00 Nicosia time.

## 11. Upcoming features

No code for either until its requirements are approved.

### 11.1 Onboarding, training and performance evaluation

**Status (2027-01-02):** the first stage, the Knowledge Center (Bilgi Merkezi), is built (v66, §11.4). Stages 1, 2 and 3 of onboarding (**Eğitim**: content writing, v70; assignment, learning, section tests and mentor approval, v77; progress report and menu badge, v84; §11.5) are built. Stage 4 (**Düzenli eğitim**, v90: repeating sections and "tekrar okunmalı", §11.5) is built; the quarterly performance evaluation is **not built yet**. v71 to v75 and v78 to v83 are the security, performance and unrelated migrations (v78–v79 were never used).

Four parts: Knowledge Center, onboarding, continuous training, quarterly performance reviews with development plans. One hotel first, data model ready for about 100.

Agreed:
- Built inside this app, content in Supabase, edited in the app by admin / mentor; the owner writes the content.
- Sections and subsections, locked in order; 3–5 questions per subsection (a wrong answer shows the correct one); 10–15 question main-section test, pass 80, else repeat the sections behind the wrong answers.
- A mentor's single-OK practical sign-off opens the next main section; backup mentor and target duration.
- Lessons are text + photo + optional video link. Separate content per position. Recurring training. Wiki for procedures, job descriptions, hotel fact sheet, how-to.
- Also: progress report, question pool, "info wrong / did not understand" button, emergency pages never locked.
- Later: trainee (seasonal intern) programmes, AI / MCP.

Proposal and screen sketches (private links): [audit and proposal](https://claude.ai/artifact/LwharFD5KfqBAWVPCUBN5w), [Knowledge Center screens](https://claude.ai/artifact/GhfjCKD8LvRiNLjPbqpVYa). Proposed order: backups and schema → Knowledge Center → onboarding pilot → continuous training → reviews.

Awaiting decision: home app, backup method, pilot position (Bellboy or Reception), who writes reviews, emergency pages without login, proposed simplifications and a text editor library.

### 11.2 Front desk: end-of-shift controls, rate and check-in

Partly built: the check-in and registration-form controls (Vardiya Kontrolleri, v46 / v47 / v57) and shift closing (§11.3). Still undefined: the rate control. To settle:
- Which end-of-shift controls, who does them, and whether they block closing the shift.
- What "rate" covers (room rate check against the reservation, exchange rate, or other).
- Which check-in checks, and their data source (the hotel PMS is Elektraweb; the app has no connection to it).

Related existing pieces: `handover.js` (shift handover notes), cash handover in `checklist.js`, `api/kur` (exchange rates), `checkin.js` / `kayit.js`, issue #85.

### 11.3 Shift closing (built, v55)

Page `#kapat`: open checklist tasks block closing; cash form photo plus PIN signatures of the outgoing and incoming person; a reason for every carried-over task; open handover notes carry forward. Page `#devirler` (module `devir_takip`) lists closings and unclosed shifts. v56 leaves İletişim category tasks out of the closing. The v55 file adds `shift_leader` to the user groups.

### 11.4 Bilgi Merkezi (built, v66)

Page `#wiki` (all signed-in users). Pages belong to one of six categories (`acil`, `prosedur`, `nasil`, `gorev`, `otel`, `kalici`) and consist of blocks (heading, text, steps, warning, photo, video link). Block rules exist twice, in `wiki_valid_blocks()` (SQL) and `lib/wiki/blocks.js`, and are tested against the same examples (`test/fixtures/wiki-blocks.json`). Search runs in the browser. Editors are Yönetici and Manager (`role = 'admin'`): they write a draft in the app, upload photos to the private bucket `wiki-foto`, and publish with `wiki_publish()`, which checks the draft's `updated_at` stamp (two editors cannot overwrite each other silently). Every page has a "Bu bilgi yanlış / anlamadım" button; staff can send but not read feedback; the admin list shows it with a badge on the menu link. Archived pages are hidden from staff. The audit log records `wiki_pages` changes **without content** (`İçerik: değişti`); old content is kept only in `wiki_page_versions`. The audit log itself is kept 1 year (§8).

#### Bilgi Merkezi: yanlış yayını geri alma

Every publish of an existing page first copies the version it replaces into `wiki_page_versions` (kept indefinitely, readable by editors only). There is no screen for it; rollback is done by hand in the SQL Editor, as in this recipe (it is run by a test, `test/sql/wiki_rollback.test.sql`):

```sql
-- 1) List the page's versions, newest first, and note the id of the one to restore
select v.id, v.replaced_at, v.title
from wiki_page_versions v join wiki_pages p on p.id = v.page_id
where p.title = '<current title of the page>'
order by v.replaced_at desc;

-- 2) Keep the wrong version too: copy the page's current state into the versions
insert into wiki_page_versions (page_id, category, title, blocks, published_at, published_by)
select id, category, title, blocks, published_at, published_by from wiki_pages where id = '<PAGE_ID>';

-- 3) Write the chosen version back (sort order is left as it is)
update wiki_pages p
set category = v.category, title = v.title, blocks = v.blocks, published_at = now(), updated_at = now()
from wiki_page_versions v
where v.id = '<VERSION_ID>' and p.id = v.page_id;
```

Notes: the audit log does **not** hold old content, so it cannot be used for this. The ZIP backup contains only the current pages and drafts, no versions. If an editor has an open draft of that page, it still holds the wrong text: delete it ("Taslağı sil") before the next edit.

#### Bilgi Merkezi: bilinen sınırlar

- Offline, even the Acil pages do not open (there is no offline cache).
- The ZIP backup has no restore path: it is read-only and for keeping. Feedback is not in the backup.
- Feedback has no rate limit and resolved feedback is never deleted (no retention period).
- A photo removed from a block stays in the `wiki-foto` bucket.
- There is no `lang` column: content is Turkish only. Multilingual pages would need a new migration.
- `wiki_drafts.source` is reserved for a future AI tool (draft with sources, never published without approval); humans cannot write it.
- There is no usage counter (which pages are read how often).
- The backup is built in the browser: memory use is about three times the photo bytes, so it stops at 200 MB.

#### Bilgi Merkezi: yedek

The Yönetici owns the backup: admin list → "Dışa aktar (yedek)" downloads a ZIP (`index.html`, one HTML file per page, photos, `veri.json`; opens offline). Suggested rhythm: once a month and after every large content change. The Supabase database backup does **not** include the photos in storage, so the ZIP backup is really needed, not optional.

Metrics: `onburo/supabase/wiki_metrics.sql` (read-only queries, run by hand in the SQL Editor: open feedback and the age of the oldest, median time to resolve, pages not updated for 90 days, pages per category). One manual measure: once a month the Yönetici asks three staff members "Son ay Bilgi Merkezi'nde aradığınızı buldunuz mu?".

### 11.5 Eğitim: content writing, learning, report and regular training (stage 1 v70, stage 2 v77, stage 3 v84, stage 4 v90)

Decided on 2026-12-20 (12 decisions; the design document and mockups are private pages held by the owner). Only the Yönetici and Manager (`role = 'admin'`, `wiki_is_editor()`) can open `#egitim`; staff, supervisors and mentors see nothing in this stage.

**Structure.** Eight positions can have a program (Süpervizör, Shift Leader, Resepsiyonist, Santralist, Rezidans, Bellboy, Bellcaptain, Buggy Driver); Yönetici, Manager, Trainee, GR and Kort have none. A program has ordered **sections** (target days, test size 10–15), a section has ordered **subsections** (lessons: heading, text, steps, warning, photo, video link; same block rules as Bilgi Merkezi), a subsection has 2–5-option single-answer **questions**, each optionally "Yalnızca testte kullan" (only in the section test, not after the lesson). A section can be published only when it has at least one subsection, every subsection has at least one text or steps block and 3–5 questions that are not test-only, and the question pool is not smaller than the test size.

**Writing.** `egitim_taslak_ac(section)` opens (or builds from the live content) the draft; the editor saves `egitim_drafts.body` (the browser may only update `body`, guarded by the `updated_at` stamp) and `egitim_yayinla(section, stamp)` validates the draft and replaces the live subsections and questions, keeping the ids of rows that stay (so later results are not orphaned) and archiving removed ones. Publishing a section does not touch people who already finished it (stage 2). `egitim_program_kopyala(from, to)` copies only the published, non-archived sections to an empty position as new **drafts** (photos share the file). Archiving a program, section, subsection or question only sets `archived_at`; the open draft of an archived section is deleted, and a published draft is removed when it goes live.

**Audit and backup.** The audit log records program, section and subsection changes without lesson content. "Dışa aktar (yedek)" (positions list or program tree) downloads `egitim-yedek-<date>.zip` (`index.html`, one page per program, section, draft, photos, `veri.json`; correct answers are marked "✓ Doğru"; opens offline). It is built in the browser like the Bilgi Merkezi backup and has no restore path. The Supabase backup does not include the `egitim-foto` bucket (private, 2 MiB JPEG, editors only), so the ZIP is needed. Assignments and results are not in it (they do not exist yet).

**Sample content.** `supabase/ornek/ornek_resepsiyonist.sql` (generated by `node supabase/ornek/uret-sql.mjs` from `resepsiyonist-ornek.json`) adds a sample Resepsiyonist program (2 sections, 5 lessons, 24 questions, every title starts with "ÖRNEK", first block of every lesson says it is not the hotel's real procedure). It is **not** a migration: run it only on the test branch. It refuses to run when the position already has an active program and does nothing the second time. To remove it, archive the program in the Programlar screen. Real content is written by the owner; nothing here is invented hotel policy.

**Applying.** `migration_v70.sql` after v69 (live order: v65 → v66 → v67 → v68 → v69 → v70). It only adds objects, except three placeholder functions that stage 2 replaces (`egitim_bolum_arsiv_engeli`, `egitim_program_arsiv_engeli`, `egitim_yayin_sonrasi`).

**Known limits (stage 1).**
- (Stage 1 only; stage 2 added assignment, learning, tests and mentor approval, see below.)
- A photo removed from a lesson stays in `egitim-foto`.
- A section with a saved draft shows "Değişiklik var" even if the draft equals the live content.
- The position list appears three times in `migration_v70.sql` and once in `EGITIM_GRUPLARI`; a new position needs all four (a test compares them with `GROUPS`).
- Content is Turkish only; no AI draft path yet (a future tool may only add sourced drafts, never publish).

#### Stage 2 (v77): assignment and learning

Same 12 decisions. The page `#egitim` now has three views by person: **Yönetici and Manager** see Programlar (stage 1), **Atama** and **Mentor**; **staff with an assignment** see "Eğitimim" (sections with status badge and days left, a section page, lessons, section test); **mentors** (Süpervizör, Shift Leader, Yönetici, Manager with at least one mentee) see the Mentor tab. The menu item shows only to those people (`menuGorunur` in `lib/egitim/durum.js`; the page itself stays closed to everyone else). There is no push or e-mail; the menu badge and the report are stage 3.

**Assigning.** `egitim_ata(person, start, mentor, backup)` (Yönetici / Manager only): the program is the one of the person's position; its first non-archived section must be published; the start date cannot be before today (Europe/Nicosia); a person has at most one open assignment. Mentor and backup must be active Süpervizör, Shift Leader, Yönetici or Manager and not the person; a backup needs a mentor. `egitim_toplu_ata(position, start)` assigns a whole position without mentor; inactive people and people with an open assignment are skipped and listed with the reason. `egitim_atama_degistir` changes mentor and backup; `egitim_atama_kapat` closes an assignment (nothing is deleted; the person can be assigned again). A section someone is working in, or a program with an open assignment, cannot be archived.

**Learning.** The first section opens on the start date. A lesson (text, photo, optional video link) has no "done" button: the subsection is finished only when every non-test-only question of it has been answered correctly. `egitim_soru_cevapla` returns the correct option only after a wrong answer, for that one question; a wrong question comes back until it is right. When all subsections are done the section test opens: `egitim_test_baslat` draws `test_size` questions from the pool (test-only questions included), `egitim_test_gonder` scores them (pass mark **80**). A failed test shows no correct answers, only the subsections to repeat (a new round, no attempt limit); the next test is a fresh draw. A passed test only moves the section to "Mentor onayı bekleniyor".

**Mentor.** `egitim_mentor_listesi` returns the open assignments the caller is mentor or backup of (Yönetici / Manager: all), ordered waiting-for-approval, overdue, name. The only action is one **Tamam** (`egitim_mentor_tamam`), allowed once the test is passed; it opens the next section ("Sonraki bölüm açıldı"), reports that the next section is not published yet ("Sonraki bölüm hazırlanıyor"; it opens when that section is published) or closes the assignment ("Program tamamlandı"). Nobody can approve their own assignment. If neither mentor nor backup is still an eligible active person the row says so and only Yönetici / Manager can approve.

**Content changes after people started.** Publishing a section never takes away progress: a new lesson that is earlier than something a person already finished (or after that person passed or started the test) is marked "excluded" for that person; people who are behind it must do it. Target days are counted in calendar days and fixed when a section opens (`due_on`); a later change of `target_days` does not move an open section.

**Lesson feedback.** Each lesson has "Bu bilgi yanlış / anlamadım" (`FeedbackSheet`); it is stored in `wiki_feedback` with `subsection_id` and appears in the Bilgi Merkezi notification list with source "Ders" and a link to the section editor.

**Applying.** `migration_v77.sql` after v76 (live order: … v72 → v73 → v74 → v75 → v76 → v77; v70 Eğitim stage 1 must be in). It creates six tables and the functions above, and **replaces** the three stage-1 placeholder hooks, the `wiki_feedback_add` policy (and makes `wiki_feedback.page_id` nullable) and the `egitim_foto_okuma` storage policy (staff read the photos of lessons they can open). Staff and mentor behaviour needs the sample program (`supabase/ornek/`, test branch only) published.

**Known limits (stage 2).**
- Report and badge came with stage 3 (v84, below); regular re-assignment ("tekrar okunmalı") came with stage 4 (v90, below); performance evaluation is not built yet.
- A mentor cannot leave a note and cannot send a section back (by design: one "Tamam" only).
- Test answers in progress are kept in the browser (`sessionStorage`) so a refresh does not lose them; the server holds the drawn questions.
- Archiving an unpublished section that someone is waiting for does not open the next published section until the next publish.

#### Stage 3 (v84): report and menu badge

Same 12 decisions. The page `#egitim` gets a **Rapor** tab (`#egitim/rapor`).

**Who sees what.** **Yönetici and Manager** see everyone. A **mentor or backup** (Süpervizör, Shift Leader, Yönetici, Manager) sees only their own mentees (the tab appears next to Eğitimim and Mentor). Staff without mentees cannot open it; the database returns an empty list to them as well (`egitim_rapor()` decides, the screen only hides the tab).

**The screen.** Four boxes (Tamamlanan, Devam eden, Geciken, Mentor onayı bekleyen), a button for the people who have not started or whose next section is not ready ("Başlamamış veya sıradaki bölümü hazırlanan"), a table by position and a list of people. A box or the button filters the list; pressing it again clears the filter. Each person shows position, program, current section ("title · n / total"), target date and days left or late, last test score, mentor, and for people waiting for approval a link to the Mentor tab. If neither mentor nor backup can still approve, the row says that only Yönetici and Manager can. On a phone the position table turns into cards.

**What counts.** One row per person: the open assignment, otherwise the latest finished one. Cancelled assignments and inactive people are not listed. The position is the person's **current** user group (see limits). Status: Tamamlandı, Mentor onayı bekleniyor, Geciken, Devam ediyor, Başlamadı, Sonraki bölüm hazırlanıyor. A section is "Geciken" only while the person is still working in it and its target date (`due_on`, calendar days, Europe/Nicosia) has passed; a section waiting for the mentor is not overdue. Nothing is scored or ranked automatically.

**Menu badge.** The "Eğitim" menu item (and the total on the menu button) shows a number: for staff 1 when their own open assignment is overdue; for a mentor or backup the number of mentees waiting for "Tamam"; both added if both apply. Yönetici and Manager get no number. It refreshes when the page changes or data is reloaded (after a mentor approves, the number updates at once), not live. There is no push or e-mail.

**Applying.** `migration_v84.sql` after v77 (live order: … v76 → v77 → v84; v78–v79 were never used and v80–v83 are unrelated and independent of it, so they can be applied before or after). It adds no tables. It adds `egitim_geciken_mi` and `egitim_durum_hesapla` (internal helpers, not callable by the browser), `egitim_rapor` and `egitim_rozet`, and **replaces** `egitim_benim` (one line: the overdue rule) and `egitim_mentor_listesi` (same output, now built on the helper). Do not run it on the live database before it has passed on the test branch.

**Trying it (test branch, sample program published).** Assign the sample Resepsiyonist program to two people with different mentors. As Yönetici open Eğitim → Rapor: the counts, the table and the list. Move a start date into the past in the test database (or wait) to see "Geciken" and the number on the staff member's menu. As the mentor, finish a test as the staff member and see the mentor's menu number; approve with "Tamam" and see it disappear. A staff member cannot open `#egitim/rapor`.

**Known limits (stage 3).**
- The report shows the current section only, not the history of finished sections; it cannot be exported.
- Target days are calendar days; weekends, leave and holidays are not deducted.
- A person who changes position keeps the old program until Yönetici or Manager closes the assignment and assigns the new one; the report shows the new position next to the old program name.
- The number on the menu is not live; it updates on navigation and reload.
- A Yönetici or Manager who is also a mentor sees everything in the report but gets no menu number.
- Regular re-assignment ("tekrar okunmalı", repeating intervals) came with stage 4 (v90, below); the quarterly performance evaluation is not built.

#### Stage 4 (v90): regular training (Düzenli eğitim)

Decided on 2026-12-29 (design) and 2026-12-30 (implementation plan); both documents are private pages held by the owner. **Only Eğitim sections repeat** (Bilgi Merkezi pages do not).

**Setting it.** In the section editor a "Düzenli tekrar" card has "Tekrar aralığı (ay)", 1–60; empty means the section is never repeated. "Kaydet" first shows a preview ("Kaydetmeden önce": how many people who finished the section would be güncel / yaklaşan / dolan) and saves only after "Onayla ve kaydet". The interval is copied when a program is copied; it is also written in the ZIP backup ("Tekrar aralığı: N ay" on the section page, `repeat_months` in `veri.json`).

**When a repeat is due.** The clock starts at the person's last completion of the section: the mentor "Tamam" of the onboarding, later the day the repeat test was passed (Europe/Nicosia day). Due date = that day + interval months (a month that does not have the day ends on its last day). **Status is derived at read time; nothing is stored and no job runs**: *Güncel*, *Yaklaşan* (30 days or less before the due date, the due day included), *Doldu* (after the due date), *Tekrar okunmalı*. Only people who are active, whose position is the program's position (or who already started a repeat), and whose section is published and not archived are counted. Nothing is locked by an overdue repeat.

**What the person does.** "Eğitimim" shows a "Tekrar eğitimleri" card (title, due text, note if any) with a **Başla** button, which opens a repeat of that one section: lessons, questions and the section test again from the beginning, pass mark 80, **no mentor approval** (`#egitim/tekrar/<assignment>`, `/ders/<lesson>`, `/test`). Passing the test closes the repeat and shows the next due date; failing repeats the wrong subsections exactly as in onboarding. Pressing Başla twice or from two tabs opens one repeat. The menu number adds the person's own yaklaşan, dolan, "okunmalı" and started repeats; the "Eğitim" menu item also shows to a person whose only Eğitim content is a repeat.

**"Tekrar okunmalı".** When a procedure changes a lot, Yönetici or Manager presses "Tekrar okunmalı" on the section (the section must be published) and writes a required note (1–300 characters, shown to staff as plain text). After a confirmation that names the number of people, everyone who **finished the section before the mark** gets status *Tekrar okunmalı* with the due date = mark day + the section's target days. People who have not finished the section yet are not affected (they will see the new content anyway). "Geri al" cancels a mark (the row stays as history); repeats already started stay and can be finished.

**Report.** `#egitim/rapor` has a switch **Onboarding | Düzenli eğitim** (Yönetici and Manager only). Düzenli eğitim lists, per section with an interval or an active mark, the counts (bitiren, güncel, yaklaşan, dolan, okunmalı, devam) and the people who need attention, worst first. The onboarding report, mentor list and counts are unchanged by repeats.

**Applying.** `migration_v90.sql` after v84 and v85 (live order: … v84 → v85 → v86 → v87 → v88 → v89 → v90; v86, v88 and v89 are Envanter and v87 is the group task guard: all unrelated and independent of it). One transaction; do not run twice; try it on the test branch first. **Run it before deploying the app** (the assignment screen filters `kind = 'program'`). It adds one table and columns, the functions listed in the tables section, and recreates 15 stage 2–3 functions (same signatures) with a `kind = 'program'` filter, plus `egitim_test_gonder`, `egitim_rozet` and `egitim_program_kopyala`.

**Trying it (test branch only).** Publish a section, set "Tekrar aralığı" to 1 and check the preview. To see a due repeat without waiting, move the mentor approval of a test person back in the **test** database: `update egitim_section_progress set mentor_ok_at = now() - interval '45 days' where id = '<row id>';`. Open Eğitimim as that person (Doldu), press Başla, finish the test; the card disappears and the next due date shows. As Yönetici press "Tekrar okunmalı" with a note and see the person's card and the report; "Geri al" removes it.

**Known limits (stage 4).**
- No one-by-one manual re-assignment (it comes with the quarterly evaluation, "zayıf kriterden tekrar ata"), no e-mail or push, no mentor approval.
- A started but unfinished repeat blocks archiving that section or program until it is finished or the person is made passive.
- A person who changes position keeps a repeat already started but cannot start a new one for the old program.
- Changing the interval moves everyone's due dates at once (they are derived); a "tekrar okunmalı" due date is fixed when the mark is made.
- The Eğitim backup does not include repeats or marks (they are assignment data).
- `egitim_run1.py` and `egitim_run2.py` (old stage 1 browser scripts kept outside the repository) fail on a clean main too; they were not used as a gate.

### 11.6 Envanter takibi (v86)

Built: weekly inventory count, single depot request, delivery with signed document, history, task links (rules in §8). Out of scope: PMS integration, per-use records, prices / cost.

**Release notes / applying.** Order matters: **first run `migration_v86.sql` in the Supabase SQL Editor, then deploy** right away (the deployed app and the cron write the new `link` column). It adds the `env_*` tables, functions and policies, the private `envanter-belge` bucket, `tasks.link` / `templates.link`, and replaces `guard_task_update`. After deploy: management adds the products (Envanter → Ürünler) and sets "Bağlantı" on the recurring count / request / delivery tasks. Tasks already generated from those recurring tasks do not get the link (set it on the task itself if needed). Since v89 (run `migration_v89.sql` before deploy) quick presets (`task_presets`) store the link too.

## 12. Open issues on GitHub (2026-12-14, not re-checked on 2026-12-18: no GitHub API access in that session)

| # | Title |
|---|---|
| 85 | Vardiya Devir Protoklü |
| 71 | vardiya kayıtları kullanıcı grubuna göre |
| 66 | devir notları talep takip |
| 39 | görev saatleri |
| 27 | rezervasyon modulu |

## 13. Removed files (2026-12-14)

Deleted as unused: applied patch files (`page.js.diff`, `shell.js.diff`), the stray root `test` file, `docs/superpowers/` and `migration_v33.sql` … `v38.sql` (old training module, dropped by v39). The old draft training content (v36, v37) is in Git history: commit `13bdc7e`.

`onburo/README.md` is still outdated (v2).

## 14. Suggested roadmap (technical)

**Harden first:** findings 13, 14, 2–4, 6 and 15.

**Reliability:** tests for `lib/util.js`, `lib/shiftplan.js`, `lib/hotelstats.js`; consolidate migrations into ordered, idempotent files (`schema.sql` is at v57 as of 2026-12-18 and must stay in step with every new migration); verify the cron schedule.

**Maintainability:** move shared task-generation logic to one place, clear the ESLint warnings, a few end-to-end tests.

## 15. Questions to settle

1. Should the Operations board be visible to every group (finding 4)?
2. Who reads the weekly staff report, and does it need an Excel / PDF export?
3. Should reminders go beyond email?
4. Which upcoming feature comes first (§11)?
