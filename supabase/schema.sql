-- gphms — Supabase / Postgres schema
-- Run in the Supabase SQL editor (or via migrations).

create extension if not exists btree_gist;

-- ---------------------------------------------------------------------------
-- Staff (id matches auth.users.id; created via Supabase Auth, PIN = password)
-- ---------------------------------------------------------------------------
create table if not exists staff (
  id uuid primary key references auth.users (id) on delete cascade,
  name text not null,
  email text unique not null,
  role text not null check (role in ('admin', 'receptionist')),
  created_at timestamptz not null default now()
);

-- ---------------------------------------------------------------------------
-- Property (single row, id = 1)
-- ---------------------------------------------------------------------------
create table if not exists property (
  id int primary key check (id = 1),
  name text not null,
  legal_name text not null,
  address text not null,
  phone text not null,
  gstin text not null,               -- 15-char GSTIN
  state_code text not null,          -- e.g. '27' Maharashtra
  state_name text not null,
  invoice_prefix text not null default 'INV',
  check_in_time time not null default '14:00',
  check_out_time time not null default '11:00',
  created_at timestamptz not null default now()
);
insert into property (id, name, legal_name, address, phone, gstin, state_code, state_name)
values (1, 'Golden Palace', 'Golden Palace Hotel, Palace Road', 'Palace Road, Jagdalpur, Chhattisgarh 494001, India', '0000000000', '22XXXXXXXXXXXXX', '22', 'Chhattisgarh')
on conflict (id) do nothing;

-- ---------------------------------------------------------------------------
-- Catalog: room categories and billable extras (SAC + GST rate each)
-- ---------------------------------------------------------------------------
create table if not exists room_category (
  id uuid primary key default gen_random_uuid(),
  name text not null unique,
  base_price numeric(10, 2) not null,
  sac_code text not null default '996331',   -- hotel accommodation
  gst_rate numeric(5, 2) not null default 12, -- 12% <= ₹7500/night, else 18%
  created_at timestamptz not null default now()
);

create table if not exists extra_item (
  id uuid primary key default gen_random_uuid(),
  name text not null unique,
  price numeric(10, 2) not null,
  sac_code text not null default '996331',
  gst_rate numeric(5, 2) not null default 5,
  created_at timestamptz not null default now()
);

-- Re-runs on an existing database: enforce unique catalog names so seed
-- scripts stay idempotent (fails loudly if duplicates already exist --
-- delete the duplicates first, then re-run).
alter table room_category drop constraint if exists room_category_name_key;
alter table room_category add constraint room_category_name_key unique (name);
alter table extra_item drop constraint if exists extra_item_name_key;
alter table extra_item add constraint extra_item_name_key unique (name);

-- ---------------------------------------------------------------------------
-- Rooms
-- ---------------------------------------------------------------------------
create table if not exists room (
  id uuid primary key default gen_random_uuid(),
  number text not null unique,
  category_id uuid not null references room_category (id),
  floor int not null default 1,
  status text not null default 'available'
    check (status in ('available', 'occupied', 'cleaning', 'maintenance', 'blocked')),
  price_override numeric(10, 2),
  created_at timestamptz not null default now()
);

-- ---------------------------------------------------------------------------
-- Guests (ID masked, photos in private storage bucket)
-- ---------------------------------------------------------------------------
create table if not exists guest (
  id uuid primary key default gen_random_uuid(),
  name text not null,
  phone text not null,
  email text,
  address text,
  state_code text,                       -- for IGST vs CGST/SGST
  gstin text,                            -- B2B guests
  id_type text check (id_type in ('aadhaar', 'pan', 'voter', 'passport', 'dl', 'other')),
  id_number_masked text,                 -- e.g. 'XXXX XXXX 1234'
  id_image_url text,                     -- private bucket path
  photo_url text,                        -- private bucket path
  consent_at timestamptz,
  created_at timestamptz not null default now()
);

-- ---------------------------------------------------------------------------
-- Bookings + folios + charges + payments
-- ---------------------------------------------------------------------------
create table if not exists booking (
  id uuid primary key default gen_random_uuid(),
  guest_id uuid not null references guest (id),
  room_id uuid not null references room (id),
  check_in date not null,
  check_out date not null check (check_out > check_in),
  adults int not null default 1,
  children int not null default 0,
  rate numeric(10, 2) not null,          -- per night
  advance numeric(10, 2) not null default 0,
  source text not null default 'walk-in'
    check (source in ('walk-in', 'phone', 'whatsapp', 'ota', 'website')),
  status text not null default 'booked'
    check (status in ('booked', 'checked-in', 'checked-out', 'cancelled')),
  created_by uuid references staff (id),
  created_at timestamptz not null default now()
);

-- No overlapping active bookings for the same room
alter table booking drop constraint if exists no_overlap_per_room;
alter table booking add constraint no_overlap_per_room
exclude using gist (
  room_id with =,
  daterange(check_in, check_out, '[)') with &&
) where (status in ('booked', 'checked-in'));

create table if not exists folio (
  id uuid primary key default gen_random_uuid(),
  booking_id uuid not null unique references booking (id),
  opened_at timestamptz not null default now(),
  closed_at timestamptz,
  status text not null default 'open' check (status in ('open', 'closed'))
);

create table if not exists charge (
  id uuid primary key default gen_random_uuid(),
  folio_id uuid not null references folio (id),
  type text not null check (type in ('room', 'food', 'laundry', 'minibar', 'parking', 'other')),
  description text not null,
  qty int not null default 1,
  amount numeric(10, 2) not null,        -- total for the line
  sac_code text not null default '996331',
  gst_rate numeric(5, 2) not null default 12,
  posted_at timestamptz not null default now(),
  posted_by uuid references staff (id)
);

create sequence if not exists payment_receipt_seq;

create table if not exists payment (
  id uuid primary key default gen_random_uuid(),
  folio_id uuid not null references folio (id),
  amount numeric(10, 2) not null,
  method text not null check (method in ('cash', 'card', 'upi', 'bank')),
  -- server-allocated atomically by the sequence (never max+1 in the app,
  -- which races across devices); unique so duplicates can never persist
  receipt_no int not null default nextval('payment_receipt_seq') unique,
  paid_at timestamptz not null default now(),
  received_by uuid references staff (id)
);

-- Re-runs on an existing database: attach the sequence default, start it
-- past any receipts already issued, and enforce uniqueness.
do $$
declare
  v_max int;
begin
  select coalesce(max(receipt_no), 0) into v_max from payment;
  if v_max > 0 then
    perform setval('payment_receipt_seq', v_max);
  end if;
end $$;
alter table payment alter column receipt_no set default nextval('payment_receipt_seq');
alter table payment drop constraint if exists payment_receipt_no_key;
alter table payment add constraint payment_receipt_no_key unique (receipt_no);

-- ---------------------------------------------------------------------------
-- Invoices (GST) + atomic numbering
-- ---------------------------------------------------------------------------
create table if not exists invoice_series (
  fy text primary key,                   -- e.g. '2026-27'
  last_no int not null default 0
);

create table if not exists invoice (
  id uuid primary key default gen_random_uuid(),
  folio_id uuid not null unique references folio (id),  -- one invoice per folio
  number text not null unique,           -- INV-2026-27-0001
  fy text not null,
  issued_at timestamptz not null default now(),
  taxable numeric(12, 2) not null,
  cgst numeric(12, 2) not null default 0,
  sgst numeric(12, 2) not null default 0,
  igst numeric(12, 2) not null default 0,
  total numeric(12, 2) not null,
  pdf_url text,
  irn text                               -- e-invoice IRN, only if turnover > ₹5 Cr
);

-- Re-runs on an existing database: one invoice per folio (fails loudly if
-- duplicate invoices already exist -- cancel/delete them first, then re-run).
alter table invoice drop constraint if exists invoice_folio_id_key;
alter table invoice add constraint invoice_folio_id_key unique (folio_id);

-- SECURITY DEFINER: invoice_series has RLS enabled with no direct-access
-- policy, so only this definer function (owned by postgres) may touch it.
create or replace function next_invoice_number(p_fy text, p_prefix text)
returns text language plpgsql security definer set search_path = public, pg_temp as $$
declare
  n int;
begin
  insert into invoice_series (fy, last_no) values (p_fy, 1)
  on conflict (fy) do update set last_no = invoice_series.last_no + 1
  returning last_no into n;
  return p_prefix || '-' || p_fy || '-' || lpad(n::text, 4, '0');
end;
$$;

revoke execute on function next_invoice_number(text, text) from public, anon;
grant execute on function next_invoice_number(text, text) to authenticated;

-- Atomic invoice issuance: fails if the folio already has an invoice,
-- allocates the next number and inserts the invoice in one transaction,
-- so a folio can never get two GST invoices and numbers are never burned
-- by a failed save. The PDF (which prints the number) is generated and
-- attached afterwards via update on invoice (pdf_url).
create or replace function issue_invoice(
  p_folio_id uuid,
  p_fy text,
  p_prefix text,
  p_taxable numeric,
  p_cgst numeric,
  p_sgst numeric,
  p_igst numeric,
  p_total numeric
) returns invoice
language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_number text;
  v_invoice invoice;
begin
  if exists (select 1 from invoice where folio_id = p_folio_id) then
    raise exception 'folio % already has an invoice', p_folio_id
      using errcode = 'unique_violation';
  end if;
  v_number := next_invoice_number(p_fy, p_prefix);
  insert into invoice (folio_id, number, fy, taxable, cgst, sgst, igst, total)
  values (p_folio_id, v_number, p_fy, p_taxable, p_cgst, p_sgst, p_igst, p_total)
  returning * into v_invoice;
  return v_invoice;
end;
$$;

revoke execute on function issue_invoice(uuid, text, text, numeric, numeric, numeric, numeric, numeric) from public, anon;
grant execute on function issue_invoice(uuid, text, text, numeric, numeric, numeric, numeric, numeric) to authenticated;

-- ---------------------------------------------------------------------------
-- Audit log
-- ---------------------------------------------------------------------------
create table if not exists audit_log (
  id bigint generated always as identity primary key,
  staff_id uuid references staff (id),
  action text not null,
  entity text not null,
  entity_id text,
  details jsonb,
  at timestamptz not null default now()
);

-- SECURITY DEFINER: the trigger runs as the owner, so its insert into
-- audit_log is not blocked by the audit_log RLS policy (without this, every
-- insert into guest / booking / payment fails with "violates row-level
-- security policy for table audit_log").
create or replace function log_audit() returns trigger language plpgsql security definer set search_path = public, pg_temp as $$
begin
  insert into audit_log (staff_id, action, entity, entity_id, details)
  values (auth.uid(), tg_op, tg_table_name, coalesce(new.id::text, old.id::text), to_jsonb(coalesce(new, old)));
  return coalesce(new, old);
end;
$$;

drop trigger if exists audit_booking on booking;
create trigger audit_booking after insert or update or delete on booking
for each row execute function log_audit();
drop trigger if exists audit_payment on payment;
create trigger audit_payment after insert or update or delete on payment
for each row execute function log_audit();
drop trigger if exists audit_guest on guest;
create trigger audit_guest after insert or update on guest
for each row execute function log_audit();
drop trigger if exists audit_staff on staff;
create trigger audit_staff after insert or update or delete on staff
for each row execute function log_audit();

-- ---------------------------------------------------------------------------
-- Realtime publication (live room board on all devices)
-- ---------------------------------------------------------------------------
do $$
declare
  tbl text;
begin
  if not exists (select 1 from pg_publication where pubname = 'supabase_realtime') then
    create publication supabase_realtime;
  end if;
  -- Add each table individually so a partial publication is repaired on re-run.
  foreach tbl in array array['room', 'booking', 'folio', 'charge', 'payment', 'room_category', 'extra_item', 'guest'] loop
    if not exists (
      select 1 from pg_publication_tables
      where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = tbl
    ) then
      execute format('alter publication supabase_realtime add table public.%I', tbl);
    end if;
  end loop;
end $$;

-- ---------------------------------------------------------------------------
-- Row Level Security
-- ---------------------------------------------------------------------------
alter table staff enable row level security;
alter table property enable row level security;
alter table room_category enable row level security;
alter table extra_item enable row level security;
alter table room enable row level security;
alter table guest enable row level security;
alter table booking enable row level security;
alter table folio enable row level security;
alter table charge enable row level security;
alter table payment enable row level security;
alter table invoice enable row level security;
alter table invoice_series enable row level security;  -- no policy: service-role/definer only
alter table audit_log enable row level security;

-- SECURITY DEFINER so these bypass RLS on staff (avoids infinite recursion:
-- the staff policy itself calls is_staff()).
create or replace function is_staff() returns boolean language sql stable security definer as $$
  select exists (select 1 from public.staff where id = auth.uid());
$$;

create or replace function is_admin() returns boolean language sql stable security definer as $$
  select exists (select 1 from public.staff where id = auth.uid() and role = 'admin');
$$;

-- Any authenticated staff member can read; writes restricted per table below.
-- Staff rows: any signed-in staff can read, only admins add/change/remove
-- (a receptionist must not be able to promote themselves or delete admins).
drop policy if exists p on staff;
drop policy if exists p on staff;
create policy p on staff for select using (is_staff());
drop policy if exists p_admin on staff;
create policy p_admin on staff for insert with check (is_admin());
drop policy if exists p_admin_update on staff;
create policy p_admin_update on staff for update using (is_admin()) with check (is_admin());
drop policy if exists p_admin_delete on staff;
create policy p_admin_delete on staff for delete using (is_admin());
drop policy if exists p on property;
drop policy if exists p on property;
create policy p on property for select using (is_staff());
drop policy if exists p_admin on property;
create policy p_admin on property for update using (is_admin()) with check (is_admin());
drop policy if exists p on room_category;
drop policy if exists p on room_category;
create policy p on room_category for select using (is_staff());
drop policy if exists p_admin on room_category;
create policy p_admin on room_category for all using (is_admin()) with check (is_admin());
drop policy if exists p on extra_item;
drop policy if exists p on extra_item;
create policy p on extra_item for select using (is_staff());
drop policy if exists p_admin on extra_item;
create policy p_admin on extra_item for all using (is_admin()) with check (is_admin());
drop policy if exists p on room;
drop policy if exists p on room;
create policy p on room for select using (is_staff());
drop policy if exists p_admin on room;
create policy p_admin on room for insert with check (is_admin());
drop policy if exists p_staff on room;
create policy p_staff on room for update using (is_staff()) with check (is_staff());
drop policy if exists p on guest;
drop policy if exists p on guest;
create policy p on guest for all using (is_staff()) with check (is_staff());
drop policy if exists p on booking;
drop policy if exists p on booking;
create policy p on booking for all using (is_staff()) with check (is_staff());
drop policy if exists p on folio;
drop policy if exists p on folio;
create policy p on folio for all using (is_staff()) with check (is_staff());
drop policy if exists p on charge;
drop policy if exists p on charge;
create policy p on charge for all using (is_staff()) with check (is_staff());
-- Payments and invoices are financial records: staff may read/post them,
-- only admins may delete them (corrections via reversal rows, not deletes).
drop policy if exists p on payment;
drop policy if exists p on payment;
create policy p on payment for select using (is_staff());
drop policy if exists p_ins on payment;
create policy p_ins on payment for insert with check (is_staff());
drop policy if exists p_upd on payment;
create policy p_upd on payment for update using (is_staff()) with check (is_staff());
drop policy if exists p_admin_del on payment;
create policy p_admin_del on payment for delete using (is_admin());
drop policy if exists p on invoice;
drop policy if exists p on invoice;
create policy p on invoice for select using (is_staff());
drop policy if exists p_ins on invoice;
create policy p_ins on invoice for insert with check (is_staff());
drop policy if exists p_upd on invoice;
create policy p_upd on invoice for update using (is_staff()) with check (is_staff());
drop policy if exists p_admin_del on invoice;
create policy p_admin_del on invoice for delete using (is_admin());
drop policy if exists p on audit_log;
drop policy if exists p on audit_log;
create policy p on audit_log for select using (is_staff());
-- staff may append audit rows (the trigger itself runs as security definer)
drop policy if exists p_insert on audit_log;
create policy p_insert on audit_log for insert with check (is_staff());
drop policy if exists p_admin_del on audit_log;
create policy p_admin_del on audit_log for delete using (is_admin());

-- Storage: private buckets for ID scans, photos, invoice PDFs
-- create them in the Dashboard (Storage) or:
--   insert into storage.buckets (id, name, public) values ('id-docs', 'id-docs', false);
--   insert into storage.buckets (id, name, public) values ('guest-photos', 'guest-photos', false);
--   insert into storage.buckets (id, name, public) values ('invoices', 'invoices', false);
-- Policies: staff can upload/read their own files; admin can delete.
-- (See gphms_sql/5_storage.sql for the storage.objects policies.)

-- ---------------------------------------------------------------------------
-- Grants: the authenticated role needs table privileges; the RLS policies
-- above then decide what each row operation may do. invoice_series is
-- excluded: RLS is enabled there with no policy, and only the SECURITY
-- DEFINER invoice functions may touch it.
-- ---------------------------------------------------------------------------
grant usage on schema public to authenticated;
grant all on all tables in schema public to authenticated;
grant all on all sequences in schema public to authenticated;
revoke all on table invoice_series from authenticated;
