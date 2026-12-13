# gphms — Hotel Management System (Design)

Flutter multi-platform app (Android / iOS / Web / Windows / macOS / Linux) for a
~32-room property, backed by **Supabase** (Postgres + Realtime + Auth + Storage)
so multiple devices enter data in real time.

## Features

- Live room board (32 rooms) with realtime sync across devices
- Bookings, check-in / check-out, room move, extend stay
- Folio with extras (restaurant, laundry, minibar, parking, ...), payments
- **GST-compliant invoices** (GSTIN, SAC, CGST/SGST or IGST, QR, PDF)
- **ID scan** (Aadhaar / PAN / Voter / Passport / DL) via on-device OCR + customer photo
- Dashboard, reports, audit log, staff roles (admin / receptionist)

## Data model

| Table | Key fields |
|---|---|
| `staff` | id (= auth.users), name, email, role (admin/receptionist) |
| `property` | singleton: legal name, address, **gstin**, state_code, invoice prefix, check-in/out times |
| `room_category` | name, base_price, **sac_code**, **gst_rate** |
| `extra_item` | name, price, sac_code, gst_rate |
| `room` | number (unique), category_id, floor, status, price_override |
| `guest` | name, phone, email, address, state_code, gstin (B2B), id_type, **id_number_masked**, id_image_url, **photo_url**, consent_at |
| `booking` | guest_id, room_id, check_in/out dates, adults/children, rate, advance, source, status |
| `folio` | booking_id (unique), opened_at, closed_at, status |
| `charge` | folio_id, type (room/food/laundry/minibar/parking/other), description, qty, amount, sac_code, gst_rate |
| `payment` | folio_id, amount, method (cash/card/upi/bank), receipt_no, paid_at |
| `invoice` | folio_id, number (unique), fy, taxable, cgst, sgst, igst, total, pdf_url, irn (e-invoice, if ever needed) |
| `invoice_series` | fy → last invoice number (atomic) |
| `audit_log` | staff_id, action, entity, entity_id, details, at |

Room status: `available`, `occupied`, `cleaning`, `maintenance`, `blocked`.
Booking status: `booked`, `checked-in`, `checked-out`, `cancelled`.

## Key rules (enforced in `supabase/schema.sql`)

- **No double booking**: exclusion constraint on (room_id, daterange) for
  active bookings (`booked`, `checked-in`).
- **Invoice numbers** generated atomically server-side (`next_invoice_number`).
- **GST**: intra-state → CGST+SGST, inter-state → IGST (guest state vs property
  state). Hotel rooms SAC 996331: 12% up to ₹7,500/night, 18% above.
- **RLS**: all tables require an authenticated staff row; only `admin` may
  delete or change prices/settings. ID images & photos live in a private
  bucket, accessed via signed URLs.
- **Aadhaar masked**: only last 4 digits stored in `guest.id_number_masked`.
- **Realtime**: `room`, `booking`, `folio`, `charge`, `payment` are in the
  `supabase_realtime` publication; the room board subscribes to them.

## App structure (`lib/`)

```
lib/
  main.dart                  # Supabase.initialize (dart-define), ProviderScope
  app.dart                   # MaterialApp + go_router, auth redirect
  config/supabase_config.dart
  models/                    # staff, property, room_category, extra_item, room,
                             # guest, booking, folio, charge, payment, invoice
  services/db_service.dart   # queries, rpc calls, realtime streams
  services/id_scan_service.dart  # ML Kit OCR + ID regex parsers + masking
  services/invoice_service.dart  # GST calc + PDF generation + upload
  providers/                 # auth, staff, realtime rooms/bookings
  screens/                   # login, dashboard, room_board, booking_form, folio,
                             # scan_id, guests, payments, reports, settings
  widgets/room_card.dart
```

## Build order

1. Supabase schema → rooms setup + live room board
2. Booking + check-in/check-out
3. Folio, extras, payments, GST invoice PDF
4. ID scan + photo
5. Dashboard, reports, settings, audit

## Setup

Run `supabase/schema.sql`, then `supabase/seed_rooms.sql` (seeds 4 categories,
32 rooms across floors 1–3, and billable extras), then `supabase/night_audit.sql`
(nightly auto-posting of room charges via pg_cron, idempotent). Create private
storage buckets: `id-docs`, `guest-photos`, `invoices`.

## Run

```sh
flutter run --dart-define=SUPABASE_URL=... --dart-define=SUPABASE_ANON_KEY=...
```
