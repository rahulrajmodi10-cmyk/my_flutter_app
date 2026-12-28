-- ---------------------------------------------------------------------------
-- gphms — editable stay opening / closing timestamps (compatibility columns)
--
-- Safe to re-run in Supabase SQL editor. These columns mirror the editable
-- actual_check_in_at / actual_check_out_at columns added in migration 13 so
-- older and newer builds can both read exact check-in / check-out clock times.
-- ---------------------------------------------------------------------------

alter table booking
  add column if not exists check_in_time timestamptz,
  add column if not exists check_out_time timestamptz;

create index if not exists booking_check_in_time_idx
  on booking (check_in_time);
create index if not exists booking_check_out_time_idx
  on booking (check_out_time);

notify pgrst, 'reload schema';

-- Verification
select 'booking.check_in_time' as check, count(*)::text
  from information_schema.columns
 where table_schema = 'public'
   and table_name = 'booking'
   and column_name = 'check_in_time'
union all
select 'booking.check_out_time', count(*)::text
  from information_schema.columns
 where table_schema = 'public'
   and table_name = 'booking'
   and column_name = 'check_out_time';
