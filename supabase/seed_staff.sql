-- gphms — seed staff accounts
-- Run AFTER schema.sql in the Supabase SQL editor (runs as the postgres role,
-- which may insert into auth.users).
--
-- Login in the app = staff email + PIN, where the PIN *is* the Supabase Auth
-- password (see lib/services/db_service.dart signInWithPin).
--
-- ⚠ Change the PINs below before running in production, and keep them secret —
-- anyone with email+PIN gets that staff member's access (RLS applies by role).

insert into auth.users (
  instance_id,
  id,
  aud,
  role,
  email,
  encrypted_password,
  email_confirmed_at,
  raw_app_meta_data,
  raw_user_meta_data,
  created_at,
  updated_at
)
values
  (
    '00000000-0000-0000-0000-000000000000',
    gen_random_uuid(),
    'authenticated',
    'authenticated',
    'goldenpalacejdp@gmail.com',                      -- ← change
    crypt('1234', gen_salt('bf')),             -- ← change PIN
    now(),
    '{"provider":"email","providers":["email"]}',
    '{}',
    now(),
    now()
  ),
  (
    '00000000-0000-0000-0000-000000000000',
    gen_random_uuid(),
    'authenticated',
    'authenticated',
    'goldenpalacejdp+desk@gmail.com',                  -- ← change
    crypt('5678', gen_salt('bf')),             -- ← change PIN
    now(),
    '{"provider":"email","providers":["email"]}',
    '{}',
    now(),
    now()
  )
on conflict (email) do nothing
returning id, email;

-- Attach the staff profile rows (role controls what they can do — see RLS).
-- If you re-run, look up the ids from auth.users / staff first.
insert into staff (id, name, email, role)
select u.id, 'Owner / Admin', 'goldenpalacejdp@gmail.com', 'admin'
from auth.users u where u.email = 'goldenpalacejdp@gmail.com'
on conflict (email) do nothing;

insert into staff (id, name, email, role)
select u.id, 'Front Desk', 'goldenpalacejdp+desk@gmail.com', 'receptionist'
from auth.users u where u.email = 'goldenpalacejdp+desk@gmail.com'
on conflict (email) do nothing;

-- To add more staff later: Supabase dashboard -> Authentication -> Add user
-- (email + password = their PIN), then run:
--   insert into staff (id, name, email, role)
--   select id, 'Name', 'email@gmail.com', 'receptionist' from auth.users
--   where email = 'email@gmail.com';
