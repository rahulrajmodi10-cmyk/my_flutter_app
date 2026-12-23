# Build & Upgrade Summary

## Completed

1. **Fixed the nested-route navigation regression** introduced by the `/dashboard` child-route change.
   - Screens still navigated to now-invalid top-level paths such as `/rooms`, `/guests/:id`, `/settings`, `/scan-id`, `/folio/:id`, and `/bookings/new`.
   - Updated all navigation calls to `/dashboard/...` across all screens.

2. **Upgraded `share_plus` to `^13.3.1`** and refreshed `pubspec.lock`.
   - 12.0.2 applied the `kotlin-android` plugin, which conflicts with AGP 9+ built-in Kotlin.
   - 13.3.1 migrates its Android Gradle configuration to Kotlin DSL.

3. **Added expenses & payment-mode tracking (new)**.
   - New `Expenses` screen from the Dashboard quick actions (`/dashboard/expenses`).
   - Payment-mode totals/filter for Cash / UPI / Card / Bank / Other.
   - New `supabase/expense.sql` migration: `expense` table, RLS, grants, audit trigger.
   - SQL export now includes `11_expense.sql` via `docs/export_sql.sh`.

4. **Added payment receipts + time-format preference**.
   - Receipts show Cash/UPI/Card/Bank/Other labels and both 12h/24h time formats.
   - Settings → Preferences → Time format toggles 12h / 24h.
   - New payment receipt PDF/share action for each payment.

5. **Added the Day Book with an auto-reconciled daily closing report (new)**.
   - Dashboard → Day book and Reports → book icon (`/dashboard/day-book`); accepts `?date=yyyy-MM-dd` from Reports.
   - Shows collections/expenses by Cash / UPI / Card / Bank / Other, net, cash movement, arrivals/departures/in-house, posted charges, and the underlying receipt/expense lines.
   - Auto-reconciliation on load compares detailed rows with independent ledger totals and flags duplicate receipt numbers, unknown methods, non-positive amounts and mismatches.
   - Shareable PDF closing report (`DayBookReportService`), honouring the 12h/24h preference. No new SQL migration is required.

6. **Fixed room editing/deletion (new)**.
   - Rooms can now be edited: number, floor and category (Settings → Rooms & categories → room → Edit room details).
   - Delete now pre-checks booking history and gives actionable errors instead of a raw Supabase message.
   - Added the admin `DELETE` policy to `schema.sql` for fresh installs; existing databases must re-run `10_security_fixes.sql`.
   - SQL bundle regenerated with the updated `1_schema.sql` / `all.sql`.

7. **Fixed Android release build on ARM host**.
   - Added `android/app/proguard-rules.pro` with `-dontwarn` for the optional ML Kit script recognizers.
   - Wired `proguardFiles(...)` into the release build type.
   - Wrapped the AOT `gen_snapshot` tools for `android-arm`/`android-x64` so they run the x86_64 snapshotter via `qemu-x86_64`.

8. **Added daily cash handover to owner + GST applicable switch (new)**.
   - Day Book now has a **Cash handover to owner** card: opening cash (suggested from the previous saved closing), cash collected/spent, expected closing, counted closing, over/short indicator, amount handed to owner and a note. Saved per calendar day.
   - The Day Book PDF includes a Cash handover section with opening/closing, handover amount, GST status and note.
   - Admin **GST applicable** switch in the Day Book card and Settings → GST applicable; property edit dialog also carries the flag.
   - When GST is off, folios and invoices use zero tax/rates, the invoice PDF title is `INVOICE`, and it prints `GST: Not applicable`. The guest state-code prompt is skipped for non-GST invoices.
   - New `supabase/12_cash_handover.sql` migration (`property.gst_applicable` + `cash_handover` table, RLS, grants, audit trigger); included in the SQL export as `12_cash_handover.sql` / `all.sql`.

9. **Added in-app auto update (new)**.
   - On dashboard start (at most once every 6 hours) the app checks GitHub Releases → latest and offers an update dialog with release notes and download progress. Settings → About & updates → Check for updates runs it manually.
   - Android: downloads the release `.apk` and opens the system package installer (asks for “Install unknown apps” permission when needed; FileProvider configured; `REQUEST_INSTALL_PACKAGES` permission).
   - Web: reloads the app. Windows/Linux/macOS: opens the release download in the browser.
   - `AppInfo.version` in `lib/config/app_version.dart` must match `version:` in `pubspec.yaml` (enforced by a test). Publish each future release as a GitHub Release with an `.apk` asset so Android can update.

10. **Added Bookings screen + reserved room indicators (new)**.
   - Dashboard → Quick actions → **Bookings** and Room board app bar → Bookings list all upcoming reservations (`booked`) and checked-in guests with guest name, phone, room, dates, nights and source.
   - Upcoming bookings can be checked in (opens folio) or cancelled (frees the dates); in-house guests can open their folio.
   - Room board now shows **Reserved** on available rooms with an upcoming booking, and the room sheet shows "Check in now" with the reserved dates.
   - Booking form conflict message now shows the existing booking’s dates and points to Bookings.
   - Guest matching on submit now uses phone **and** name: a different guest sharing a phone number gets a new guest record instead of renaming the existing guest across old bookings.

11. **Added undo check-out / reopen stay (new)**.
   - Bookings screen now shows a **Recently checked out** section with each stay’s check-out time and a **Reopen stay** button.
   - A cleaning room’s sheet on the Room board also offers **Reopen last check-out**.
   - Reopening restores booking status `checked-in`, marks the room `occupied`, and reopens the folio (`status = open`, `closed_at = null`) so charges/payments can be edited and check-out done again.
   - Refuses to reopen if another guest is checked in or another active booking overlaps those dates; no database migration is required.

## Verification & artifacts

- `flutter analyze`: clean.
- `flutter test`: 45 tests passing (including Day Book reconciliation, PDF report, cash handover and auto update).
- **APK (release, arm64-only)**: `Download/gphms-android.apk` / `dist/android/gphms-android.apk` — built with Supabase URL/anon key baked in.
- **Web (release)**: `Download/gphms-web` / `Download/gphms-web.zip` — rebuilt with the new feature.
- **Windows (release)**: `Download/gphms-release/gphms-windows.zip` — built on GitHub Actions Windows runner; local Linux host cannot build Windows.

## Notes

- Run `supabase/12_cash_handover.sql` (or `12_cash_handover.sql` / `all.sql` from the Download SQL bundle) once in the Supabase SQL editor; otherwise the cash handover card can’t save and the GST switch can’t persist. Existing databases also need `11_expense.sql` if not already applied.
- Windows build was produced on the `expenses-release` branch; local `master` was not pushed.
