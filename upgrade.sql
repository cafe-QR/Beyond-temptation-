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

-- ---- Audit fixes (phase 1) ----
-- Dish tags such as Bestseller / Spicy.
alter table public.menu_items add column if not exists badges text[] not null default '{}';

-- Speed: the counter filters orders by status and date all day long.
create index if not exists orders_status_created_idx on public.orders (status, created_at desc);
create index if not exists orders_created_idx        on public.orders (created_at desc);
create index if not exists menu_sort_idx             on public.menu_items (sort_order, created_at);

-- Sensible limits (NOT VALID: old rows are not re-checked, every new row is).
alter table public.menu_items drop constraint if exists menu_limits_chk;
alter table public.menu_items add  constraint menu_limits_chk
  check (char_length(category) between 1 and 40 and char_length(description) <= 200 and price <= 100000
         and (image_url = '' or image_url like 'https://%') and cardinality(badges) <= 6) not valid;

-- Staff can change an order's progress and payment, but not rewrite its items or totals.
revoke update on public.orders from authenticated;
grant update (status, payment_status, payment_method, paid_at) on public.orders to authenticated;

-- Stops a script from flooding the kitchen with fake orders through the public order function.
create or replace function public.limit_order_rate() returns trigger
language plpgsql security definer set search_path = public
as $$
begin
  if (select count(*) from public.orders where created_at > now() - interval '1 minute') >= 20 then
    raise exception 'Too many orders at once. Please try again in a minute.';
  end if;
  return new;
end $$;
drop trigger if exists order_rate on public.orders;
create trigger order_rate before insert on public.orders for each row execute function public.limit_order_rate();

notify pgrst, 'reload schema';
-- ---- Sales history (staff only; totals grouped by day, week, month or year) ----
create or replace function public.sales_history(p_from timestamptz, p_to timestamptz, p_unit text, p_tz text default 'Asia/Kolkata')
returns table(period date, orders bigint, sales numeric)
language plpgsql stable security definer set search_path = public
as $$
begin
  if not public.is_staff() then raise exception 'Staff only'; end if;
  if p_unit not in ('day','week','month','year') then raise exception 'Unit must be day, week, month or year'; end if;
  return query
    select date_trunc(p_unit, o.created_at at time zone p_tz)::date, count(*), coalesce(sum(o.total), 0)
    from public.orders o
    where o.created_at >= p_from and o.created_at < p_to and o.status <> 'Cancelled'
    group by 1 order by 1;
end $$;

create or replace function public.top_items(p_from timestamptz, p_to timestamptz, p_limit int default 5)
returns table(name text, qty bigint, sales numeric)
language plpgsql stable security definer set search_path = public
as $$
begin
  if not public.is_staff() then raise exception 'Staff only'; end if;
  return query
    select l->>'name', sum((l->>'qty')::int)::bigint, sum((l->>'qty')::int * (l->>'price')::numeric)
    from public.orders o, jsonb_array_elements(o.items_json) l
    where o.created_at >= p_from and o.created_at < p_to and o.status <> 'Cancelled'
    group by 1 order by 3 desc limit least(greatest(p_limit, 1), 20);
end $$;

revoke all on function public.sales_history(timestamptz, timestamptz, text, text), public.top_items(timestamptz, timestamptz, int) from public, anon;
grant execute on function public.sales_history(timestamptz, timestamptz, text, text), public.top_items(timestamptz, timestamptz, int) to authenticated;
notify pgrst, 'reload schema';

