# gphms — Golden Palace Hotel Management System

<p align="center">
  <img src="docs/icon.png" alt="gphms app icon" width="128" height="128">
</p>

Flutter app (Android / iOS / Web / Windows / macOS / Linux) for a ~32-room
hotel, backed by **Supabase** for realtime multi-device entry.

## Features

- Live room board (32 rooms), synced in realtime across devices (automatic REST polling fallback if websockets are blocked)
- Bookings, check-in / check-out, room status (available / occupied / cleaning / maintenance / blocked) — block a room with a reason from the Room board
- Floor-wise room management (add/delete rooms, per-room rate override, add categories) in Settings → Rooms & categories
- Folios with extras (food, laundry, minibar, parking…), payments & receipts
- **GST-compliant invoices**: GSTIN, SAC codes, CGST+SGST (intra-state) or IGST (inter-state), amount in words (Indian lakh/crore), QR, PDF — printed/downloaded and stored in the private `invoices` bucket
- **ID scan** (Aadhaar / PAN / Voter / Passport / DL) with on-device OCR; Aadhaar stored masked (last 4 digits)
- Customer photo capture at check-in; guest profile shows the photo and the scanned ID via short-lived signed URLs
- Staff roles (admin / receptionist) with PIN login, audit log, RLS
- **Staff admin** (Settings → Staff accounts): add staff, change roles, send PIN reset, remove access; change your own PIN. The last admin can never be demoted or removed.
- **Night audit** (Settings → Night audit) posts one room charge per night stayed; idempotent, and can also be scheduled with pg_cron
- **Reports**: arrivals / departures / in-house, housekeeping board, occupancy, day & month revenue by payment method, outstanding balances, booking sources. Export payments / expenses / bookings as CSV (Reports → Export)
- **Expenses** (new): hotel-side spend by category with Cash/UPI/Card/Bank/Other payment-mode totals and filters
- **Day Book**: auto-reconciled daily closing report with collections and expenses by payment mode, cash movement, receipt/expense lines and a shareable PDF. Open it from Dashboard → Day book or Reports → book icon.
- **Cash handover to owner & GST switch**: each day records opening cash, counted closing cash, the amount handed to the owner and a note (previous closing is suggested as the next opening); the Day Book PDF includes the handover section. Admins can switch GST on/off (Day Book card or Settings) — when off, invoices are non-GST (zero tax, title `INVOICE`, “GST: Not applicable”).
- **Bookings**: Dedicated list of upcoming reservations and in-house guests (from Dashboard → Bookings or the Room board app bar). Upcoming bookings can be checked in or cancelled; checked-in guests open their folio. Rooms with upcoming reservations show a **Reserved** badge on the room board, and duplicate-room errors include the existing booking dates. If check-out was done by mistake, **Recently checked out** → **Reopen stay** (or Room board → cleaning room → **Reopen last check-out**) puts the booking back to checked-in, marks the room occupied and reopens the folio for editing. Supports **back-dated check-in/check-out (actual time)** for late entry, **editing/backdating** stay dates/times, **deleting mistaken entries**, and **room shift/transfer** (with reason/history recorded).
- **Auto update**: checks the latest GitHub Release on startup (at most every 6 hours) and from Settings → About & updates. Android downloads the release APK, verifies its SHA-256 against the GitHub release asset `digest`, and opens the system installer; web reloads the app; Windows/desktop opens the release download. Prompts can be postponed per version.
- Exit confirmation dialog, remember-me email on the login screen

## Setup

1. Create a Supabase project, then run, in order: [`supabase/schema.sql`](supabase/schema.sql),
   [`supabase/seed_rooms.sql`](supabase/seed_rooms.sql) (32 rooms, 3 floors,
   4 categories, billable extras), and [`supabase/night_audit.sql`](supabase/night_audit.sql)
   (auto-posts room charges nightly via pg_cron — enable the extension first).
   Create private storage buckets: `id-docs`, `guest-photos`, `invoices`.
2. Create staff accounts in Supabase Auth (email + PIN as password) and insert
   rows into `staff` with the same `id` and a role.
3. Run the optional hardening scripts in the Supabase SQL editor:
   - [`supabase/gstin_check.sql`](supabase/gstin_check.sql) — database-level GSTIN
     check-digit constraint (the app also validates client-side).
   - [`supabase/security_fixes.sql`](supabase/security_fixes.sql) — room DELETE
     policy, locks down `invoice_series`, protects the last admin, makes
     receipt numbers atomic and unique, unique category/extra names, and
     installs the night-audit cron job.
   - [`supabase/expense.sql`](supabase/expense.sql) — the `expense` table, RLS,
     and grants required for the Expenses screen (hotel-side spend).
   - [`supabase/12_cash_handover.sql`](supabase/12_cash_handover.sql) —
     `property.gst_applicable` + the `cash_handover` table (daily opening /
     closing cash and handover to owner). Needed for the cash handover card
     and the GST on/off switch to save.
   - [`supabase/13_backdate_shift_delete.sql`](supabase/13_backdate_shift_delete.sql) —
     back-dated actual check-in/out times, room-shift history table, and
     safe `shift_booking_room` / `delete_booking_entry` RPCs (required for
     backdate/edit/delete/room-shift features).
   - [`supabase/14_admin_delete_guard.sql`](supabase/14_admin_delete_guard.sql) —
     restricts `delete_booking_entry` to admins (deleting a booking also
     deletes its folio, charges, payments and invoice). Run this after
     migration 13 on existing databases.

   If room deletion is blocked on an existing database, re-run
   `security_fixes.sql`: it installs the admin-only `DELETE` policy on `room`.
   Rooms with booking history cannot be deleted (Postgres foreign key); open
   Settings → Rooms & categories → room → **Edit room details** to renumber or
   move them instead.
4. Run the app:

```sh
flutter pub get
flutter run --dart-define=SUPABASE_URL=https://xxx.supabase.co \
            --dart-define=SUPABASE_ANON_KEY=eyJ...
```

The released APK / web / Windows builds already have the Supabase URL + anon
key baked in. If you ever need a different project, open the app →
**Connection settings** on the login screen → paste the Supabase **Project URL**
and **anon public key** (Project Settings → API) → **Save connection** → then
sign in with staff email + PIN. Saved locally on the device.

Web/desktop:

```sh
flutter run -d chrome --dart-define=... 
flutter run -d windows --dart-define=...   # or macos / linux
```

## Building an APK

- On a normal x86_64 machine: `flutter build apk --release --target-platform android-arm64`.
  CI does this automatically — see `.github/workflows/build.yml`
  (artifacts: `gphms-android-apk`, `gphms-web`, `gphms-windows`). Pushing a `v*`
  tag also attaches all three artifacts to the GitHub Release and verifies the
  APK is present. The release build currently uses the existing debug signing
  config, so it installs without extra setup.

  **Signing migration (when moving to production):** generate a dedicated
  release keystore, keep it outside the repo, configure `signingConfigs.release`
  in `android/app/build.gradle.kts`, and make a one-time coordinated upgrade
  announcement — Android will refuse to install the new APK *over* an existing
  debug-signed install, so users must uninstall first (or use an in-app
  migration prompt). Do not switch keys silently while auto-update is active.
- On arm64-only devices (e.g. Android/Termux): the same arm64 release build works
  with the existing **qemu/box64** shims around the x86_64 SDK/NDK binaries.
  See `docs/LOCAL_BUILD_NOTES.md` for the recipe.

## Web app (GitHub Pages)

The web build is published at:

**https://rahulrajmodi10-cmyk.github.io/my_flutter_app/**

Sign in with your staff email + PIN — the same Supabase project as the app.

To publish a new version:

```sh
bash docs/deploy_pages.sh   # needs SUPABASE_URL + SUPABASE_ANON_KEY exported
```

The script builds the web release (with `--base-href=/my_flutter_app/`), pushes it
to the `gh-pages` branch and enables Pages for the repo. CI can do the same
automatically — see the `pages` job in `docs/ci-workflow.yml`.

GitHub Pages is served from the `gh-pages` branch (already live). The simplest
update flow is `docs/deploy_pages.sh` above. If you would rather have CI deploy
Pages on every push, switch Pages to **Source: GitHub Actions**
(Settings → Pages) and add the `pages` job from `docs/ci-workflow.yml` — otherwise
that job fails on branch-based Pages.

## Windows desktop app

The Windows build ships as **`gphms.exe`** (window title *gphms — Golden
Palace*, with the Golden Palace dome app icon).

`flutter build windows` must run on Windows. Two options:

1. **GitHub Actions** — copy `docs/ci-workflow.yml` to `.github/workflows/build.yml`
   (the `workflow` scope is needed for pushes, so do it in the web UI:
   *Add file → Create new file* → paste → *Commit new file*), delete
   `.github/workflows/swift.yml` (leftover template), then add repo secrets
   `SUPABASE_URL` and `SUPABASE_ANON_KEY` (*Settings → Secrets and variables →
   Actions*). The `windows` job produces `gphms-windows.zip` (`gphms.exe`) as an
   artifact on every push.
2. **On any Windows PC**: `flutter build windows --release --dart-define=SUPABASE_URL=... --dart-define=SUPABASE_ANON_KEY=...`

## Release hygiene

- Do **not** include `supabase/` SQL files (especially `seed_staff.sql`) in
  public release archives. They contain staff account emails and setup notes.
- Rotate initial staff PINs after first login; never put real PINs in git.
- The web build uses `--base-href=/my_flutter_app/` for GitHub Pages. For
  hosting at a domain root, rebuild with `--base-href=/` (or set `<base>` in
  `web/index.html`), otherwise Flutter assets will not load.

## Docs

- [docs/DESIGN.md](docs/DESIGN.md) — data model, screens, GST rules, security
- [supabase/schema.sql](supabase/schema.sql) — tables, RLS, realtime, invoice numbering

## Build order

1. Room board → 2. Bookings/check-in/out → 3. Folio + GST invoice →
   4. ID scan + photo → 5. Dashboard/reports/settings
