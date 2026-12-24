-- ---------------------------------------------------------------------------
-- gphms — security & data-integrity fixes
--
-- Closes the gaps found in the September audit:
--   1. `room` had no DELETE policy  -> rooms could never be deleted.
--   2. `invoice_series` had no RLS  -> any staff member could rewrite the
--      invoice counter (set it backwards, or jump it to 9999).
--   3. Nothing stopped removing/demoting the LAST admin -> once that
--      happened, nobody could manage staff any more.
--   4. `payment.receipt_no` was neither unique nor allocated atomically ->
--      two receptionists taking a payment at the same time could get the
--      same receipt number.
--   5. `room_category.name` / `extra_item.name` had no uniqueness ->
--      re-running the seed created duplicate rows.
--
-- Run this once in the Supabase SQL editor.
-- ---------------------------------------------------------------------------

-- ---------------------------------------------------------------------------
-- 1. Room deletion (admin only)
-- ---------------------------------------------------------------------------
drop policy if exists p_admin_delete on room;
create policy p_admin_delete on room for delete using (is_admin());

-- Remove the leftover probe room from the RLS audit (if present).
delete from room where number = 'ZZZ';

-- ---------------------------------------------------------------------------
-- 2. invoice_series is internal bookkeeping — no direct access at all.
--    The `next_invoice_number` RPC is SECURITY DEFINER, so it still works.
-- ---------------------------------------------------------------------------
alter table invoice_series enable row level security;

drop policy if exists p on invoice_series;
drop policy if exists p_admin on invoice_series;
drop policy if exists p_select on invoice_series;

-- Re-create the numbering function as SECURITY DEFINER so it can write
-- invoice_series while RLS denies every client.
create or replace function next_invoice_number(p_fy text, p_prefix text)
returns text
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  n int;
begin
  if not public.is_staff() then
    raise exception 'Not authorized to allocate invoice numbers'
      using errcode = 'insufficient_privilege';
  end if;
  insert into invoice_series (fy, last_no) values (p_fy, 1)
  on conflict (fy) do update set last_no = invoice_series.last_no + 1
  returning last_no into n;
  return p_prefix || '-' || p_fy || '-' || lpad(n::text, 4, '0');
end;
$$;

grant execute on function next_invoice_number(text, text) to authenticated;

-- ---------------------------------------------------------------------------
-- 3. Protect the last admin
-- ---------------------------------------------------------------------------
create or replace function guard_last_admin()
returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $$
begin
  -- Demoting the last admin (old.role = 'admin' and new.role <> 'admin')
  if old.role = 'admin' and new.role <> 'admin' then
    if (select count(*) from staff where role = 'admin') <= 1 then
      raise exception 'Cannot demote the last admin — create another admin first';
    end if;
  end if;
  return new;
end;
$$;

create or replace function guard_last_admin_delete()
returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $$
begin
  if old.role = 'admin'
     and (select count(*) from staff where role = 'admin') <= 1 then
    raise exception 'Cannot remove the last admin — create another admin first';
  end if;
  return old;
end;
$$;

drop trigger if exists trg_guard_last_admin on staff;
create trigger trg_guard_last_admin
before update of role on staff
for each row execute function guard_last_admin();

drop trigger if exists trg_guard_last_admin_delete on staff;
create trigger trg_guard_last_admin_delete
before delete on staff
for each row execute function guard_last_admin_delete();

-- ---------------------------------------------------------------------------
-- 4. Atomic, unique receipt numbers
-- ---------------------------------------------------------------------------
create table if not exists receipt_series (
  id int primary key default 1 check (id = 1),
  last_no int not null default 0
);
insert into receipt_series (id, last_no) values (1, 0)
on conflict (id) do nothing;

alter table receipt_series enable row level security;
-- No policies: only the SECURITY DEFINER function below may touch it.

create or replace function next_receipt_no()
returns int
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  n int;
begin
  if not public.is_staff() then
    raise exception 'Not authorized to allocate receipt numbers'
      using errcode = 'insufficient_privilege';
  end if;
  update receipt_series set last_no = last_no + 1 where id = 1
  returning last_no into n;
  return n;
end;
$$;

grant execute on function next_receipt_no() to authenticated;

-- Make sure every existing receipt number is unique before adding the
-- constraint: assign a fresh sequential number to every payment, oldest
-- first.
with ordered as (
  select id, row_number() over (order by paid_at, id) as rn
  from payment
)
update payment p
   set receipt_no = o.rn
  from ordered o
 where p.id = o.id
   and p.receipt_no <> o.rn;

alter table payment drop constraint if exists payment_receipt_no_key;
alter table payment add constraint payment_receipt_no_key unique (receipt_no);

-- Point the series at the highest receipt number already used.
do $$
declare
  v int;
begin
  select coalesce(max(receipt_no), 0) into v from payment;
  update receipt_series set last_no = greatest(last_no, v) where id = 1;
end $$;

-- ---------------------------------------------------------------------------
-- 5. Unique category / extra names (idempotent seed re-runs)
-- ---------------------------------------------------------------------------
with ranked as (
  select id,
         row_number() over (partition by name order by created_at, id::text) as rn
    from extra_item
)
delete from extra_item e
 using ranked r
 where e.id = r.id
   and r.rn > 1;

with ranked as (
  select id,
         row_number() over (partition by name order by created_at, id::text) as rn
    from room_category
)
delete from room_category c
 using ranked r
 where c.id = r.id
   and r.rn > 1;

alter table room_category drop constraint if exists room_category_name_key;
alter table room_category add constraint room_category_name_key unique (name);

alter table extra_item drop constraint if exists extra_item_name_key;
alter table extra_item add constraint extra_item_name_key unique (name);

-- ---------------------------------------------------------------------------
-- 6. Night audit on a schedule
--    The function is idempotent, so a missed night can be backfilled by
--    running it again with a later date.
-- ---------------------------------------------------------------------------
do $$
begin
  execute 'create extension if not exists pg_cron';
exception when others then
  raise notice 'pg_cron unavailable (%). Enable it in Dashboard -> Database -> Extensions.', sqlerrm;
end $$;

do $$
begin
  if exists (select 1 from pg_extension where extname = 'pg_cron') then
    if exists (select 1 from cron.job where jobname = 'nightly-room-charges') then
      perform cron.unschedule('nightly-room-charges');
    end if;
    perform cron.schedule(
      'nightly-room-charges',
      '5 1 * * *',
      'select post_nightly_room_charges(current_date)'
    );
    raise notice 'nightly-room-charges scheduled at 01:05';
  else
    raise notice 'pg_cron not enabled — run the night audit from Settings -> Night audit';
  end if;
end $$;

-- ---------------------------------------------------------------------------
-- 7. Audit log: admin-only reads
--    The app's Audit log screen is admin-only, so make the database agree.
--    (Writes still happen through the SECURITY DEFINER trigger.)
-- ---------------------------------------------------------------------------
drop policy if exists p on audit_log;
create policy p on audit_log for select using (is_admin());

-- ---------------------------------------------------------------------------
-- 8. Merged audit additions (2026-12-19)
--    a. payment/invoice deletes are admin-only (financial records);
--       corrections go through reversal rows, not deletes.
--    b. One invoice per folio (unique folio_id; erroneous duplicates from
--       double-taps removed keeping the earliest) + atomic issue_invoice()
--       RPC used by the app (allocates the number and inserts the invoice
--       in one transaction — no burned GST numbers, no duplicates).
--    c. invoice_series table privileges revoked (RLS already denies rows;
--       only the SECURITY DEFINER numbering functions may touch it).
--    d. Realtime publication repaired per table, incl. the catalog tables
--       the app streams (room_category, extra_item, guest).
-- ---------------------------------------------------------------------------

-- 8a. Financial-record delete policies
drop policy if exists p on payment;
create policy p on payment for select using (is_staff());
drop policy if exists p_ins on payment;
create policy p_ins on payment for insert with check (is_staff());
drop policy if exists p_upd on payment;
create policy p_upd on payment for update using (is_staff()) with check (is_staff());
drop policy if exists p_admin_del on payment;
create policy p_admin_del on payment for delete using (is_admin());

drop policy if exists p on invoice;
create policy p on invoice for select using (is_staff());
drop policy if exists p_ins on invoice;
create policy p_ins on invoice for insert with check (is_staff());
drop policy if exists p_upd on invoice;
create policy p_upd on invoice for update using (is_staff()) with check (is_staff());
drop policy if exists p_admin_del on invoice;
create policy p_admin_del on invoice for delete using (is_admin());

-- 8b. One invoice per folio + atomic issuance
delete from invoice i
 where i.id in (
   select i2.id from invoice i2
    where i2.id <> (
      select i3.id from invoice i3
       where i3.folio_id = i2.folio_id
       order by i3.issued_at, i3.id
       limit 1
    )
 );

alter table invoice drop constraint if exists invoice_folio_id_key;
alter table invoice add constraint invoice_folio_id_key unique (folio_id);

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
  if not public.is_staff() then
    raise exception 'Not authorized to issue invoices'
      using errcode = 'insufficient_privilege';
  end if;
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

-- 8c. No direct table privileges on the numbering bookkeeping
revoke all on table invoice_series from authenticated;

-- 8d. Realtime publication: add each table individually so a partial
-- publication is repaired on re-run.
do $$
declare
  tbl text;
begin
  if not exists (select 1 from pg_publication where pubname = 'supabase_realtime') then
    create publication supabase_realtime;
  end if;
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
-- 9. Mask any full ID numbers already stored in guest.id_number_masked
--    (manual booking-form entry could store a full Aadhaar/PAN; the app now
--    masks on insert and on parse). Rows already masked ('XXXX ...') are
--    skipped; safe to re-run.
-- ---------------------------------------------------------------------------
update guest
   set id_number_masked = 'XXXX ' || right(regexp_replace(id_number_masked, '[\s-]', '', 'g'), 4)
 where id_number_masked is not null
   and id_number_masked not like 'XXXX%'
   and length(regexp_replace(id_number_masked, '[\s-]', '', 'g')) > 4;

-- ---------------------------------------------------------------------------
-- Verification
-- ---------------------------------------------------------------------------
select 'room delete policy' as check, count(*)::text as value
  from pg_policies where tablename = 'room' and policyname = 'p_admin_delete'
union all
select 'invoice_series policies (want 0)', count(*)::text::text
  from pg_policies where tablename = 'invoice_series'
union all
select 'last-admin triggers', count(*)::text
  from information_schema.triggers
 where trigger_name in ('trg_guard_last_admin', 'trg_guard_last_admin_delete')
union all
select 'receipt unique constraint', count(*)::text
  from pg_constraint where conname = 'payment_receipt_no_key'
union all
select 'category name unique', count(*)::text
  from pg_constraint where conname = 'room_category_name_key'
union all
select 'extra name unique', count(*)::text
  from pg_constraint where conname = 'extra_item_name_key'
union all
select 'invoice folio unique', count(*)::text
  from pg_constraint where conname = 'invoice_folio_id_key'
union all
select 'issue_invoice fn', count(*)::text
  from pg_proc where proname = 'issue_invoice';

-- cron.job only exists when pg_cron is enabled; check it separately so this
-- script still succeeds on projects without the extension.
do $$
begin
  if to_regclass('cron.job') is not null then
    raise notice 'night-audit cron job count: %',
      (select count(*) from cron.job where jobname = 'nightly-room-charges');
  else
    raise notice 'night-audit cron job: pg_cron not enabled';
  end if;
end $$;
