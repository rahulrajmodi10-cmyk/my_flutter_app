-- gphms — admin fixes (run once; safe to re-run)
--
-- 1) CRITICAL: fixes "new row violates row-level security policy for table
--    audit_log" — every insert into guest / booking / payment was failing
--    because the audit trigger ran under the caller's RLS context.
--    log_audit() is now SECURITY DEFINER and audit_log allows staff inserts.
-- 2) Staff administration RLS: all staff can READ the staff list, but only
--    an ADMIN can add a staff account, change a role or remove access.
-- 3) Staff changes are written to the audit log.

-- ---------------------------------------------------------------------------
-- 1) Audit log: security definer trigger + insert policy
-- ---------------------------------------------------------------------------
create or replace function log_audit() returns trigger language plpgsql security definer set search_path = public, pg_temp as $$
begin
  insert into audit_log (staff_id, action, entity, entity_id, details)
  values (auth.uid(), tg_op, tg_table_name, coalesce(new.id::text, old.id::text), to_jsonb(coalesce(new, old)));
  return coalesce(new, old);
end;
$$;

drop policy if exists p_insert on audit_log;
create policy p_insert on audit_log for insert with check (is_staff());

-- ---------------------------------------------------------------------------
-- 2) Staff RLS: reads for everyone signed in, writes for admins only
-- ---------------------------------------------------------------------------
drop policy if exists p on staff;
create policy p on staff for select using (is_staff());

drop policy if exists p_admin on staff;
create policy p_admin on staff for insert with check (is_admin());

drop policy if exists p_admin_update on staff;
create policy p_admin_update on staff for update using (is_admin()) with check (is_admin());

drop policy if exists p_admin_delete on staff;
create policy p_admin_delete on staff for delete using (is_admin());

-- ---------------------------------------------------------------------------
-- 3) Audit staff changes
-- ---------------------------------------------------------------------------
drop trigger if exists audit_staff on staff;
create trigger audit_staff after insert or update or delete on staff
for each row execute function log_audit();

-- ---------------------------------------------------------------------------
-- Optional guard: prevent removing the last admin (commented out by default)
-- ---------------------------------------------------------------------------
-- create or replace function ensure_admin_remains() returns trigger language plpgsql as $$
-- begin
--   if tg_op = 'DELETE' and old.role = 'admin' then
--     if not exists (select 1 from staff where role = 'admin' and id <> old.id) then
--       raise exception 'Cannot remove the last admin';
--     end if;
--   end if;
--   return coalesce(new, old);
-- end; $$;
-- drop trigger if exists guard_last_admin on staff;
-- create trigger guard_last_admin before delete or update of role on staff
-- for each row execute function ensure_admin_remains();
