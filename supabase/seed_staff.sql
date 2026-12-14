-- gphms — seed staff accounts
-- Run AFTER schema.sql in the Supabase SQL editor (runs as the postgres role,
-- which may insert into auth.users).
--
-- Login in the app = staff email + PIN, where the PIN *is* the Supabase Auth
-- password (see lib/services/db_service.dart signInWithPin).
--
-- Idempotent: safe to re-run; it deletes and recreates these two accounts.

-- clean any previous rows for these emails (identities -> staff -> users)
delete from auth.identities
where user_id in (select id from auth.users
                  where email in ('goldenpalacejdp@gmail.com', 'goldenpalacejdp+desk@gmail.com'));
delete from staff
where email in ('goldenpalacejdp@gmail.com', 'goldenpalacejdp+desk@gmail.com');
delete from auth.users
where email in ('goldenpalacejdp@gmail.com', 'goldenpalacejdp+desk@gmail.com');

insert into auth.users (
  instance_id, id, aud, role, email, encrypted_password,
  email_confirmed_at, confirmed_at,
  raw_app_meta_data, raw_user_meta_data, created_at, updated_at
)
values
  (
    '00000000-0000-0000-0000-000000000000', gen_random_uuid(), 'authenticated',
    'authenticated', 'goldenpalacejdp@gmail.com',
    crypt('1234', gen_salt('bf')),
    now(), now(),
    '{"provider":"email","providers":["email"]}', '{}', now(), now()
  ),
  (
    '00000000-0000-0000-0000-000000000000', gen_random_uuid(), 'authenticated',
    'authenticated', 'goldenpalacejdp+desk@gmail.com',
    crypt('5678', gen_salt('bf')),
    now(), now(),
    '{"provider":"email","providers":["email"]}', '{}', now(), now()
  );

-- GoTrue needs an identity row per user, or sign-in fails.
insert into auth.identities (id, user_id, provider_id, identity_data, provider, last_sign_in_at, created_at, updated_at)
select gen_random_uuid(), u.id, u.email,
       jsonb_build_object('sub', u.id::text, 'email', u.email),
       'email', now(), now(), now()
from auth.users u
where u.email in ('goldenpalacejdp@gmail.com', 'goldenpalacejdp+desk@gmail.com');

-- Attach the staff profile rows (role controls what they can do — see RLS).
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
