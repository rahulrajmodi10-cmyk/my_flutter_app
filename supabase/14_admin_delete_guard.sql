-- ---------------------------------------------------------------------------
-- gphms — restrict delete_booking_entry() to admins
--
-- Deleting a booking also deletes its invoice, payments, charges and folio.
-- Migration 13's SECURITY DEFINER RPC only checked is_staff(), so a
-- receptionist could bypass the admin-only financial delete policies.
-- Run once in Supabase SQL editor. Safe to re-run.
-- ---------------------------------------------------------------------------

create or replace function delete_booking_entry(p_booking_id uuid)
returns void
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_booking booking%rowtype;
  v_folio_id uuid;
  v_has_other_active boolean;
begin
  if not public.is_admin() then
    raise exception 'Only admins can delete booking entries'
      using errcode = 'insufficient_privilege';
  end if;

  select * into v_booking from booking where id = p_booking_id for update;
  if not found then
    raise exception 'Booking not found';
  end if;

  select id into v_folio_id from folio where booking_id = p_booking_id;

  if v_folio_id is not null then
    delete from invoice where folio_id = v_folio_id;
    delete from payment where folio_id = v_folio_id;
    delete from charge where folio_id = v_folio_id;
    delete from folio where id = v_folio_id;
  end if;

  delete from room_shift where booking_id = p_booking_id;
  delete from booking where id = p_booking_id;

  -- Free room if no other active booking remains.
  select exists(
    select 1 from booking
     where room_id = v_booking.room_id and status in ('booked','checked-in')
  ) into v_has_other_active;
  if not v_has_other_active then
    update room set status = 'available'
     where id = v_booking.room_id and status in ('occupied');
  end if;
end;
$$;

revoke all on function delete_booking_entry(uuid) from public, anon;
grant execute on function delete_booking_entry(uuid) to authenticated;

notify pgrst, 'reload schema';

-- Verification: should return 'admin-only'
select case
  when position('is_admin()' in pg_get_functiondef(oid)) > 0
  then 'admin-only'
  else 'NEEDS FIX'
end as delete_booking_entry_guard
  from pg_proc
 where proname = 'delete_booking_entry'
 limit 1;
