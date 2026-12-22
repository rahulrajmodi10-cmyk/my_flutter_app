-- ---------------------------------------------------------------------------
-- gphms — daily cash handover to owner + property-level GST on/off switch
--
-- Run this once in the Supabase SQL editor. Safe to re-run.
--   1. Adds property.gst_applicable (default true). When false the app issues
--      non-GST invoices (zero tax, title INVOICE, "GST: Not applicable").
--   2. Adds cash_handover: one row per calendar day holding opening cash,
--      cash collected/expenses, expected and counted closing cash, the amount
--      handed to the owner, the GST flag at the time, and a note.
-- ---------------------------------------------------------------------------

alter table property
  add column if not exists gst_applicable boolean not null default true;

create table if not exists cash_handover (
  id uuid primary key default gen_random_uuid(),
  handover_date date not null unique,
  opening_cash numeric(12, 2) not null default 0,
  cash_collected numeric(12, 2) not null default 0,
  cash_expenses numeric(12, 2) not null default 0,
  expected_closing numeric(12, 2) not null default 0,
  counted_closing numeric(12, 2) not null default 0,
  handover_amount numeric(12, 2) not null default 0,
  gst_applicable boolean not null default true,
  note text,
  created_by uuid references staff (id),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

alter table cash_handover enable row level security;

drop policy if exists p on cash_handover;
create policy p on cash_handover for select using (is_staff());
drop policy if exists p_staff_insert on cash_handover;
create policy p_staff_insert on cash_handover for insert with check (is_staff());
drop policy if exists p_staff_update on cash_handover;
create policy p_staff_update on cash_handover for update using (is_staff()) with check (is_staff());
drop policy if exists p_admin_delete on cash_handover;
create policy p_admin_delete on cash_handover for delete using (is_admin());

grant select, insert, update, delete on table cash_handover to authenticated;

drop trigger if exists audit_cash_handover on cash_handover;
create trigger audit_cash_handover after insert or update or delete on cash_handover
for each row execute function log_audit();

-- Verification
select 'property.gst_applicable column' as check, count(*)::text as value
  from information_schema.columns
 where table_schema = 'public' and table_name = 'property' and column_name = 'gst_applicable'
union all
select 'cash_handover table', count(*)::text
  from information_schema.tables
 where table_schema = 'public' and table_name = 'cash_handover'
union all
select 'cash_handover policies', count(*)::text
  from pg_policies where tablename = 'cash_handover'
union all
select 'cash_handover audit trigger', count(*)::text
  from information_schema.triggers
 where trigger_name = 'audit_cash_handover';
