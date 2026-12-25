-- ---------------------------------------------------------------------------
-- gphms — backdated actual check-in/out times, room-shift record, safe delete
--
-- Run once in Supabase SQL editor. Safe to re-run.
-- ---------------------------------------------------------------------------

-- NOTE: shifted_from_room_id deliberately has NO foreign key to room.
-- A second booking -> room FK makes every PostgREST embed of `room` ambiguous
-- (PGRST201), breaking Day Book, Reports, Bookings, etc. Shift history keeps
-- full FK integrity in `room_shift` below.
alter table booking
  add column if not exists actual_check_in_at timestamptz,
  add column if not exists actual_check_out_at timestamptz,
  add column if not exists shifted_from_room_id uuid,
  add column if not exists shift_note text;

-- Remove the extra FK on databases where an earlier run of this script added it.
alter table booking drop constraint if exists booking_shifted_from_room_id_fkey;

-- Room-shift history (records every move; booking row keeps latest shift info).
create table if not exists room_shift (
  id uuid primary key default gen_random_uuid(),
  booking_id uuid not null references booking(id) on delete cascade,
  from_room_id uuid not null references room(id),
  to_room_id uuid not null references room(id),
  reason text,
  shifted_at timestamptz not null default now(),
  shifted_by uuid references staff(id)
);

alter table room_shift enable row level security;
drop policy if exists p on room_shift;
create policy p on room_shift for select using (is_staff());
drop policy if exists p_staff_insert on room_shift;
create policy p_staff_insert on room_shift for insert with check (is_staff());
drop policy if exists p_admin_delete on room_shift;
create policy p_admin_delete on room_shift for delete using (is_admin());

grant select, insert, delete on table room_shift to authenticated;

drop trigger if exists audit_room_shift on room_shift;
create trigger audit_room_shift after insert or update or delete on room_shift
for each row execute function log_audit();

-- Allow staff to delete bookings/folios/charges/payments/invoices when needed
-- (e.g. mistaken entry). Existing "for all using is_staff()" policies already
-- permit delete; these explicit policies make intent clear and are harmless.
-- (No-op if p already covers delete.)

-- Atomic room shift: moves an active booking to a new room, updates room
-- statuses, and records the shift. Fails if target room has a conflicting
-- active booking.
create or replace function shift_booking_room(
  p_booking_id uuid,
  p_to_room_id uuid,
  p_reason text default null,
  p_mark_old_room text default 'available'
) returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_booking booking%rowtype;
  v_conflict uuid;
  v_old_room_id uuid;
begin
  if not public.is_staff() then
    raise exception 'Not authorized' using errcode = 'insufficient_privilege';
  end if;
  if p_mark_old_room not in ('available', 'cleaning', 'maintenance', 'blocked') then
    raise exception 'Invalid old-room status';
  end if;

  select * into v_booking from booking where id = p_booking_id for update;
  if not found then
    raise exception 'Booking not found';
  end if;
  if v_booking.status not in ('booked', 'checked-in') then
    raise exception 'Only active bookings can be shifted';
  end if;
  if v_booking.room_id = p_to_room_id then
    raise exception 'Guest is already in this room';
  end if;

  select id into v_conflict
    from booking
   where room_id = p_to_room_id
     and id <> p_booking_id
     and status in ('booked', 'checked-in')
     and check_in < v_booking.check_out
     and check_out > v_booking.check_in
   limit 1;
  if found then
    raise exception 'Target room already has a booking for these dates';
  end if;

  v_old_room_id := v_booking.room_id;

  update booking
     set room_id = p_to_room_id,
         shifted_from_room_id = v_old_room_id,
         shift_note = nullif(trim(coalesce(p_reason, '')), '')
   where id = p_booking_id;

  insert into room_shift (booking_id, from_room_id, to_room_id, reason, shifted_by)
  values (p_booking_id, v_old_room_id, p_to_room_id, nullif(trim(coalesce(p_reason, '')), ''), auth.uid());

  -- Old room: only free it if no other active booking remains.
  if not exists (
    select 1 from booking
     where room_id = v_old_room_id
       and status in ('booked', 'checked-in')
       and id <> p_booking_id
  ) then
    update room set status = p_mark_old_room where id = v_old_room_id;
  end if;

  -- New room reflects booking state.
  if v_booking.status = 'checked-in' then
    update room set status = 'occupied' where id = p_to_room_id;
  end if;

  return jsonb_build_object(
    'ok', true,
    'booking_id', p_booking_id,
    'from_room_id', v_old_room_id,
    'to_room_id', p_to_room_id
  );
end;
$$;

grant execute on function shift_booking_room(uuid, uuid, text, text) to authenticated;

-- Safe full delete of a booking and its dependent records (for mistaken
-- entries). Invoices/payments/charges/folio are removed then the booking.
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
  if not public.is_staff() then
    raise exception 'Not authorized' using errcode = 'insufficient_privilege';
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
    -- only reset if it was occupied/reserved by this booking context
    update room set status = 'available'
     where id = v_booking.room_id and status in ('occupied');
    -- if it was just booked (available), leave as is; cleaning/maintenance keep.
  end if;
end;
$$;

grant execute on function delete_booking_entry(uuid) to authenticated;

-- Ensure PostgREST picks up the dropped FK immediately.
notify pgrst, 'reload schema';

-- Verification
select 'booking.actual_check_in_at' as check, count(*)::text
  from information_schema.columns
 where table_schema='public' and table_name='booking' and column_name='actual_check_in_at'
union all
select 'room_shift table', count(*)::text
  from information_schema.tables where table_schema='public' and table_name='room_shift'
union all
select 'shift_booking_room fn', count(*)::text
  from pg_proc where proname='shift_booking_room'
union all
select 'delete_booking_entry fn', count(*)::text
  from pg_proc where proname='delete_booking_entry';
