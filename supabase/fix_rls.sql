create or replace function is_staff() returns boolean language sql stable security definer as $$ select exists (select 1 from public.staff where id = auth.uid()); $$;
create or replace function is_admin() returns boolean language sql stable security definer as $$ select exists (select 1 from public.staff where id = auth.uid() and role = 'admin'); $$;
