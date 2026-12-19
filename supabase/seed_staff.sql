-- gphms — staff accounts
-- Run AFTER schema.sql.
--
-- Login in the app = staff email + PIN, where the PIN *is* the Supabase Auth
-- password (see lib/services/db_service.dart signInWithPin).
--
-- IMPORTANT: create the auth user via Supabase (NOT by inserting into
-- auth.users directly — that breaks GoTrue sign-in):
--   dashboard -> Authentication -> Add user -> tick "Auto-confirm user"
--   (or POST /auth/v1/signup with the anon key; note: passwords must be >= 6
--    chars, so use a 6-digit PIN)
-- Then attach the staff profile row (role controls access — see RLS):

-- Golden Palace, Jagdalpur accounts (PIN = Auth password, min 6 chars):
--   admin        goldenpalacejdp@gmail.com      PIN 123400
--   receptionist goldenpalacejdp+desk@gmail.com PIN 567800

insert into staff (id, name, email, role)
select u.id, 'Owner / Admin', u.email, 'admin'
from auth.users u where u.email = 'goldenpalacejdp@gmail.com'
on conflict (email) do nothing;

insert into staff (id, name, email, role)
select u.id, 'Front Desk', u.email, 'receptionist'
from auth.users u where u.email = 'goldenpalacejdp+desk@gmail.com'
on conflict (email) do nothing;

-- To add more staff later:
--   dashboard -> Authentication -> Add user (auto-confirm), then:
--   insert into staff (id, name, email, role)
--   select id, 'Name', 'email@gmail.com', 'receptionist' from auth.users
--   where email = 'email@gmail.com';
