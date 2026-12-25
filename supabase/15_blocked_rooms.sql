-- ---------------------------------------------------------------------------
-- gphms — blocked rooms (reason + out-of-service marking)
--
-- Adds the `blocked_reason` column used by Room board -> Block room.
-- Room status 'blocked' already exists in the schema; this just records why
-- and lets the app show it. Safe to re-run.
-- ---------------------------------------------------------------------------

alter table room add column if not exists blocked_reason text;

notify pgrst, 'reload schema';

-- Verification: should return 1
select count(*)::text as check
  from information_schema.columns
 where table_schema='public' and table_name='room' and column_name='blocked_reason';
