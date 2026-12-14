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

-- Any logged-in staff member can read/upload/delete files in these buckets.
drop policy if exists storage_staff_all on storage.objects;
create policy storage_staff_all on storage.objects
  for all
  using (bucket_id in ('id-docs', 'guest-photos', 'invoices') and is_staff())
  with check (bucket_id in ('id-docs', 'guest-photos', 'invoices') and is_staff());
