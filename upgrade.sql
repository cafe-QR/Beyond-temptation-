-- Adds: item photos, UPI payment tracking, takeaway-must-pay, order tracking and deleting single orders.
-- Run once in Supabase > SQL Editor (after schema.sql). Safe to run again. It deletes no data.

alter table public.menu_items    add column if not exists image_url text not null default '';
alter table public.cafe_settings add column if not exists upi_id    text not null default '';
alter table public.cafe_settings add column if not exists categories jsonb not null default '[]';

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

-- Payment tracking. Only staff can mark an order paid.
alter table public.orders add column if not exists payment_status text not null default 'Unpaid';
alter table public.orders add column if not exists payment_method text not null default '';
alter table public.orders add column if not exists paid_at timestamptz;
alter table public.orders drop constraint if exists orders_payment_status_chk;
alter table public.orders add  constraint orders_payment_status_chk check (payment_status in ('Unpaid','Paid'));
alter table public.orders drop constraint if exists orders_payment_method_chk;
alter table public.orders add  constraint orders_payment_method_chk check (payment_method in ('','Cash','UPI','Card'));

-- A takeaway order cannot move forward until it is paid.
create or replace function public.require_takeaway_payment() returns trigger
language plpgsql set search_path = public
as $$
begin
  if new.order_type = 'takeaway' and new.payment_status <> 'Paid'
     and new.status is distinct from old.status and new.status in ('Preparing','Ready','Completed') then
    raise exception 'Takeaway orders must be paid first';
  end if;
  return new;
end $$;
drop trigger if exists takeaway_payment on public.orders;
create trigger takeaway_payment before update on public.orders for each row execute function public.require_takeaway_payment();

-- Lets a customer's phone follow its own order. Needs the order's random id, returns one word.
create or replace function public.order_status(p_id uuid) returns text
language sql stable security definer set search_path = public
as $$ select status from public.orders where id = p_id $$;
create or replace function public.order_paid(p_id uuid) returns text
language sql stable security definer set search_path = public
as $$ select payment_status from public.orders where id = p_id $$;
grant execute on function public.order_status(uuid), public.order_paid(uuid) to anon, authenticated;

notify pgrst, 'reload schema';
