-- gphms — storage buckets + RLS policies for uploads (ID scans, guest photos, invoice PDFs)
-- Run AFTER schema.sql. Create the buckets first in the dashboard:
--   Storage -> New bucket -> id-docs, guest-photos, invoices (all PRIVATE)
-- (the inserts below are a fallback if the buckets don't exist yet)

insert into storage.buckets (id, name, public) values ('id-docs', 'id-docs', false)
on conflict (id) do nothing;
insert into storage.buckets (id, name, public) values ('guest-photos', 'guest-photos', false)
on conflict (id) do nothing;
insert into storage.buckets (id, name, public) values ('invoices', 'invoices', false)
on conflict (id) do nothing;

-- Staff can read/upload/update files in these buckets; only admins delete
-- (matches the financial-record policy: files must not silently disappear).
drop policy if exists storage_staff_all on storage.objects;
drop policy if exists storage_staff_select on storage.objects;
create policy storage_staff_select on storage.objects
  for select
  using (bucket_id in ('id-docs', 'guest-photos', 'invoices') and is_staff());

drop policy if exists storage_staff_insert on storage.objects;
create policy storage_staff_insert on storage.objects
  for insert
  with check (bucket_id in ('id-docs', 'guest-photos', 'invoices') and is_staff());

drop policy if exists storage_staff_update on storage.objects;
create policy storage_staff_update on storage.objects
  for update
  using (bucket_id in ('id-docs', 'guest-photos', 'invoices') and is_staff())
  with check (bucket_id in ('id-docs', 'guest-photos', 'invoices') and is_staff());

drop policy if exists storage_admin_delete on storage.objects;
create policy storage_admin_delete on storage.objects
  for delete
  using (bucket_id in ('id-docs', 'guest-photos', 'invoices') and is_admin());
