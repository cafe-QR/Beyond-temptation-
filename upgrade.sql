-- Adds: item photos, UPI payment and deleting single orders.
-- Run once in Supabase > SQL Editor (after schema.sql). Safe to run again. It deletes no data.

alter table public.menu_items    add column if not exists image_url text not null default '';
alter table public.cafe_settings add column if not exists upi_id    text not null default '';

drop policy if exists orders_delete on public.orders;
create policy orders_delete on public.orders for delete to authenticated using (public.is_staff());
grant delete on public.orders to authenticated;

-- Photo storage: anyone can view, only staff can upload or remove.
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('menu', 'menu', true, 524288, array['image/jpeg'])
on conflict (id) do update set public = true, file_size_limit = 524288, allowed_mime_types = array['image/jpeg'];

drop policy if exists menu_photo_read   on storage.objects;
drop policy if exists menu_photo_add    on storage.objects;
drop policy if exists menu_photo_remove on storage.objects;
create policy menu_photo_read   on storage.objects for select to authenticated using (bucket_id = 'menu' and public.is_staff());
create policy menu_photo_add    on storage.objects for insert to authenticated with check (bucket_id = 'menu' and public.is_staff());
create policy menu_photo_remove on storage.objects for delete to authenticated using (bucket_id = 'menu' and public.is_staff());

notify pgrst, 'reload schema';
