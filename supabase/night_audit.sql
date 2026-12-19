-- gphms — nightly room-charge audit
-- Run AFTER schema.sql. Requires pg_cron (Supabase: Database → Extensions → pg_cron).

do $$
begin
  execute 'create extension if not exists pg_cron';
exception when others then
  raise notice 'pg_cron unavailable (%). Enable via Database -> Extensions. Function below still created.', sqlerrm;
end $$;

-- ---------------------------------------------------------------------------
-- post_nightly_room_charges(p_date)
-- For every checked-in booking, posts one 'room' charge per night stayed
-- that has not been charged yet (idempotent — safe to re-run).
-- Nights are counted from check_in up to min(p_date, check_out).
-- ---------------------------------------------------------------------------
create or replace function post_nightly_room_charges(p_date date default current_date)
returns int
language plpgsql
as $$
declare
  b record;
  v_folio_id uuid;
  v_nights_due int;
  v_nights_posted int;
  v_missing int;
  v_night date;
  v_posted int := 0;
begin
  for b in
    select bk.id as booking_id,
           bk.rate,
           bk.check_in,
           bk.check_out,
           r.number as room_number,
           rc.sac_code,
           rc.gst_rate
    from booking bk
    join room r on r.id = bk.room_id
    join room_category rc on rc.id = r.category_id
    where bk.status = 'checked-in'
  loop
    select id into v_folio_id from folio where booking_id = b.booking_id and status = 'open';
    if v_folio_id is null then
      continue; -- no folio yet; will be charged after check-in flow opens one
    end if;

    v_nights_due := least(p_date, b.check_out) - b.check_in;
    -- sum(qty), not count(*): a manually posted multi-night room charge
    -- (qty > 1) must count as that many nights already charged.
    select coalesce(sum(qty), 0) into v_nights_posted
    from charge
    where folio_id = v_folio_id and type = 'room';

    v_missing := v_nights_due - v_nights_posted;
    for i in 1..v_missing loop
      v_night := b.check_in + (v_nights_posted + i - 1);
      insert into charge (folio_id, type, description, qty, amount, sac_code, gst_rate, posted_by)
      values (
        v_folio_id,
        'room',
        'Room ' || b.room_number || ' — night of ' || to_char(v_night, 'YYYY-MM-DD'),
        1,
        b.rate,
        b.sac_code,
        b.gst_rate,
        null -- system-posted
      );
      v_posted := v_posted + 1;
    end loop;
  end loop;

  return v_posted;
end;
$$;

-- Schedule: every day at 01:00 server time, post last night's room charges.
-- Registered only when the pg_cron extension is present (enabling it is a
-- dashboard step: Database -> Extensions -> pg_cron); otherwise a notice is
-- raised and the function above still works when run manually.
-- Re-running replaces the job of the same name (idempotent).
do $$
begin
  if exists (select 1 from pg_extension where extname = 'pg_cron') then
    perform cron.schedule(
      'nightly-room-charges',
      '0 1 * * *',
      $$select post_nightly_room_charges(current_date)$$
    );
  else
    raise notice 'pg_cron not enabled: nightly schedule skipped. Enable Database -> Extensions -> pg_cron, then re-run this file.';
  end if;
exception when others then
  raise notice 'nightly schedule not registered (%). The function still works manually.', sqlerrm;
end $$;

-- Manual run / backfill, e.g. for yesterday:
--   select post_nightly_room_charges(current_date - 1);
