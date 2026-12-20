-- Expenses table (hotel-side spend, e.g. utilities/supplies/maintenance).
-- Payment mode records the source/destination of the spend.
create table if not exists expense (
  id uuid primary key default gen_random_uuid(),
  category text not null check (category in ('utilities', 'supplies', 'maintenance', 'cleaning', 'salary', 'transport', 'other')),
  description text not null,
  amount numeric(10, 2) not null,
  method text not null check (method in ('cash', 'upi', 'card', 'bank', 'other')),
  incurred_at timestamptz not null default now(),
  paid_by uuid references staff (id),
  created_at timestamptz not null default now()
);

alter table expense enable row level security;

drop policy if exists p on expense;
create policy p on expense for select using (is_staff());
drop policy if exists p_staff_insert on expense;
create policy p_staff_insert on expense for insert with check (is_staff());
drop policy if exists p_admin_update on expense;
create policy p_admin_update on expense for update using (is_admin()) with check (is_admin());
drop policy if exists p_admin_delete on expense;
create policy p_admin_delete on expense for delete using (is_admin());

-- The table was created after the base grants; grant access explicitly.
grant usage on schema public to authenticated;
grant all on table public.expense to authenticated;

-- Audit logging for expense lifecycle changes.
drop trigger if exists audit_expense on expense;
create trigger audit_expense after insert or update or delete on expense
for each row execute function log_audit();
