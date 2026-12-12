-- Beyond Temptation: run this whole file once in Supabase > SQL Editor. Safe to run again.

create table if not exists public.menu_items (
  id uuid primary key default gen_random_uuid(),
  name text not null check (char_length(name) between 1 and 80),
  category text not null,
  price numeric(10,2) not null check (price > 0),
  description text not null default '',
  dietary text not null default 'veg' check (dietary in ('veg','egg','nonveg')),
  is_available boolean not null default true,
  sort_order int not null default 0,
  created_at timestamptz not null default now()
);

create sequence if not exists public.order_code_seq start 101;

create table if not exists public.orders (
  id uuid primary key default gen_random_uuid(),
  order_code text not null unique,
  order_type text not null check (order_type in ('dine-in','takeaway')),
  table_or_customer text not null,
  phone text not null default '',
  items_json jsonb not null,
  order_note text not null default '',
  subtotal numeric(10,2) not null,
  gst_percent numeric(5,2) not null,
  gst_amount numeric(10,2) not null,
  total numeric(10,2) not null,
  status text not null default 'New' check (status in ('New','Preparing','Ready','Completed','Cancelled')),
  created_at timestamptz not null default now()
);

create table if not exists public.cafe_settings (
  id int primary key default 1 check (id = 1),
  cafe_name text not null default 'Beyond Temptation',
  tagline text not null default 'Slow coffee, hot chai and a little indulgence.',
  instagram_url text not null default 'https://instagram.com/beyondtemptation',
  gst_percent numeric(5,2) not null default 5 check (gst_percent between 0 and 28),
  updated_at timestamptz not null default now()
);

-- Only users listed here can see orders or change anything.
create table if not exists public.staff (
  user_id uuid primary key references auth.users(id) on delete cascade
);

create or replace function public.is_staff() returns boolean
language sql stable security definer set search_path = public
as $$ select exists (select 1 from public.staff where user_id = auth.uid()) $$;

alter table public.menu_items    enable row level security;
alter table public.orders        enable row level security;
alter table public.cafe_settings enable row level security;
alter table public.staff         enable row level security;

drop policy if exists menu_read      on public.menu_items;
drop policy if exists menu_staff     on public.menu_items;
drop policy if exists settings_read  on public.cafe_settings;
drop policy if exists settings_staff on public.cafe_settings;
drop policy if exists orders_read    on public.orders;
drop policy if exists orders_update  on public.orders;

create policy menu_read      on public.menu_items    for select using (true);
create policy menu_staff     on public.menu_items    for all to authenticated using (public.is_staff()) with check (public.is_staff());
create policy settings_read  on public.cafe_settings for select using (true);
create policy settings_staff on public.cafe_settings for all to authenticated using (public.is_staff()) with check (public.is_staff());
create policy orders_read    on public.orders        for select to authenticated using (public.is_staff());
create policy orders_update  on public.orders        for update to authenticated using (public.is_staff()) with check (public.is_staff());

grant usage on schema public to anon, authenticated;
grant select on public.menu_items, public.cafe_settings to anon, authenticated;
grant insert, update, delete on public.menu_items, public.cafe_settings to authenticated;
grant select, update on public.orders to authenticated;

-- Customers can only create orders through this function.
-- Prices and GST come from the database, so they cannot be tampered with in the browser.
create or replace function public.place_order(
  p_id uuid, p_type text, p_who text, p_phone text, p_note text, p_items jsonb
) returns public.orders
language plpgsql security definer set search_path = public
as $$
declare
  o public.orders;
  line jsonb;
  m public.menu_items;
  q int;
  lines jsonb := '[]'::jsonb;
  sub numeric(10,2) := 0;
  pct numeric(5,2);
  gst numeric(10,2);
begin
  select * into o from public.orders where id = p_id;
  if found then return o; end if;   -- a retried request never creates a duplicate

  if p_type is null or p_type not in ('dine-in','takeaway') then raise exception 'Choose Dine-In or Takeaway'; end if;
  if coalesce(trim(p_who),'') = '' or char_length(p_who) > 60 then raise exception 'Table number or name is required'; end if;
  if char_length(coalesce(p_phone,'')) > 15 or char_length(coalesce(p_note,'')) > 200 then raise exception 'Phone or note is too long'; end if;
  if p_items is null or jsonb_typeof(p_items) <> 'array' then raise exception 'Your cart is empty'; end if;
  if jsonb_array_length(p_items) not between 1 and 40 then raise exception 'An order needs 1 to 40 items'; end if;

  for line in select * from jsonb_array_elements(p_items) loop
    q := (line->>'qty')::int;
    if q is null or q not between 1 and 50 then raise exception 'Quantity must be 1 to 50'; end if;
    select * into m from public.menu_items where id = (line->>'id')::uuid and is_available;
    if not found then raise exception 'An item in your cart is no longer available'; end if;
    sub := sub + m.price * q;
    lines := lines || jsonb_build_object('id', m.id, 'name', m.name, 'price', m.price, 'qty', q,
                                         'dietary', m.dietary, 'note', left(coalesce(line->>'note',''), 120));
  end loop;

  select gst_percent into pct from public.cafe_settings where id = 1;
  pct := coalesce(pct, 5);
  gst := round(sub * pct / 100, 2);

  insert into public.orders (id, order_code, order_type, table_or_customer, phone, items_json, order_note,
                             subtotal, gst_percent, gst_amount, total)
  values (p_id, 'BT-' || nextval('public.order_code_seq'), p_type, trim(p_who), coalesce(p_phone,''), lines,
          coalesce(p_note,''), sub, pct, gst, sub + gst)
  returning * into o;
  return o;
end $$;

create or replace function public.seed_menu() returns void
language sql security definer set search_path = public
as $$
  insert into public.menu_items (name, category, price, description, dietary, sort_order) values
  ('Masala Chai','Hot Coffees & Chai',60,'Assam tea simmered with ginger and cardamom','veg',1),
  ('South Indian Filter Coffee','Hot Coffees & Chai',90,'Chicory blend, frothed in a steel tumbler','veg',2),
  ('Cappuccino','Hot Coffees & Chai',160,'Double shot with velvety milk foam','veg',3),
  ('Jaggery Latte','Hot Coffees & Chai',180,'Espresso, steamed milk and palm jaggery','veg',4),
  ('Classic Cold Coffee','Cold Brews & Shakes',170,'Thick, chilled and blended with ice cream','veg',5),
  ('Orange Cold Brew','Cold Brews & Shakes',210,'18-hour brew with fresh orange','veg',6),
  ('Alphonso Mango Shake','Cold Brews & Shakes',190,'Mango pulp, milk and a scoop of vanilla','veg',7),
  ('Rose Falooda Shake','Cold Brews & Shakes',200,'Rose, basil seeds and vermicelli','veg',8),
  ('Bombay Masala Toastie','All-Day Bites',150,'Potato, chutney and cheese, grilled crisp','veg',9),
  ('Peri Peri Fries','All-Day Bites',130,'Crisp fries tossed in peri peri masala','veg',10),
  ('Masala Cheese Omelette','All-Day Bites',160,'Three eggs, onion, chilli, buttered pav','egg',11),
  ('Chicken Tikka Sandwich','All-Day Bites',230,'Smoky tikka, mint mayo, sourdough','nonveg',12),
  ('Belgian Chocolate Brownie','Desserts & Bakes',160,'Warm, fudgy, made with egg','egg',13),
  ('Eggless Biscoff Cheesecake','Desserts & Bakes',240,'Chilled, creamy, biscuit base','veg',14),
  ('Gulab Jamun Tres Leches','Desserts & Bakes',220,'Eggless milk cake topped with gulab jamun','veg',15),
  ('Butter Croissant','Desserts & Bakes',140,'Flaky, baked every morning','egg',16);
$$;

-- "Reset Demo Data" button (staff only): erases ALL orders and restores the sample menu.
create or replace function public.reset_demo() returns void
language plpgsql security definer set search_path = public
as $$
begin
  if not public.is_staff() then raise exception 'Staff only'; end if;
  delete from public.orders where true;
  delete from public.menu_items where true;
  perform setval('public.order_code_seq', 101, false);
  perform public.seed_menu();
  update public.cafe_settings set gst_percent = 5, updated_at = now() where id = 1;
end $$;

revoke all on function public.seed_menu() from public, anon, authenticated;
revoke all on function public.reset_demo() from public, anon;
grant execute on function public.reset_demo() to authenticated;
grant execute on function public.is_staff() to anon, authenticated;
grant execute on function public.place_order(uuid,text,text,text,text,jsonb) to anon, authenticated;

-- Lets a customer's phone follow its own order. Needs the order's random id, returns only the status.
create or replace function public.order_status(p_id uuid) returns text
language sql stable security definer set search_path = public
as $$ select status from public.orders where id = p_id $$;
grant execute on function public.order_status(uuid) to anon, authenticated;

insert into public.cafe_settings (id) values (1) on conflict (id) do nothing;
do $$ begin
  if not exists (select 1 from public.menu_items) then perform public.seed_menu(); end if;
end $$;

-- Realtime
do $$
declare t text;
begin
  foreach t in array array['orders','menu_items','cafe_settings'] loop
    if not exists (select 1 from pg_publication_tables
                   where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = t) then
      execute format('alter publication supabase_realtime add table public.%I', t);
    end if;
  end loop;
end $$;

-- Everything in upgrade.sql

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

-- ---- Fake-order protection ----
-- Customer orders now arrive as "Pending" and only reach the kitchen after staff tap Accept.
alter table public.orders drop constraint if exists orders_status_check;
alter table public.orders add  constraint orders_status_check check (status in ('Pending','New','Preparing','Ready','Completed','Cancelled'));
alter table public.orders add column if not exists device_id text not null default '';
alter table public.orders add column if not exists client_ip text not null default '';
create index if not exists orders_device_idx on public.orders (device_id, created_at desc) where device_id <> '';

-- One switch at the counter pauses all customer ordering instantly.
alter table public.cafe_settings add column if not exists ordering_open boolean not null default true;

-- Devices staff have blocked from ordering.
create table if not exists public.blocked_devices (
  device_id text primary key check (char_length(device_id) between 8 and 80),
  reason text not null default '',
  created_at timestamptz not null default now()
);
alter table public.blocked_devices enable row level security;
drop policy if exists blocked_staff on public.blocked_devices;
create policy blocked_staff on public.blocked_devices for all to authenticated using (public.is_staff()) with check (public.is_staff());
revoke all on public.blocked_devices from anon;
grant select, insert, delete on public.blocked_devices to authenticated;

-- A waiting order can only be accepted or rejected.
create or replace function public.require_takeaway_payment() returns trigger
language plpgsql set search_path = public
as $$
begin
  if old.status = 'Pending' and new.status is distinct from old.status and new.status not in ('New','Cancelled') then
    raise exception 'Accept the order first';
  end if;
  if new.order_type = 'takeaway' and new.payment_status <> 'Paid'
     and new.status is distinct from old.status and new.status in ('Preparing','Ready','Completed') then
    raise exception 'Takeaway orders must be paid first';
  end if;
  return new;
end $$;

drop function if exists public.place_order(uuid, text, text, text, text, jsonb);
create or replace function public.place_order(
  p_id uuid, p_type text, p_who text, p_phone text, p_note text, p_items jsonb, p_device text default ''
) returns public.orders
language plpgsql security definer set search_path = public
as $$
declare
  o public.orders;
  line jsonb;
  m public.menu_items;
  q int;
  lines jsonb := '[]'::jsonb;
  sub numeric(10,2) := 0;
  pct numeric(5,2);
  gst numeric(10,2);
  staff boolean := public.is_staff();
  dev text := left(coalesce(p_device,''), 80);
  ip text := '';
begin
  select * into o from public.orders where id = p_id;
  if found then return o; end if;   -- a retried request never creates a duplicate

  if p_type is null or p_type not in ('dine-in','takeaway') then raise exception 'Choose Dine-In or Takeaway'; end if;
  if coalesce(trim(p_who),'') = '' or char_length(p_who) > 60 then raise exception 'Table number or name is required'; end if;
  if char_length(coalesce(p_phone,'')) > 15 or char_length(coalesce(p_note,'')) > 200 then raise exception 'Phone or note is too long'; end if;
  if p_items is null or jsonb_typeof(p_items) <> 'array' then raise exception 'Your cart is empty'; end if;
  if jsonb_array_length(p_items) not between 1 and 40 then raise exception 'An order needs 1 to 40 items'; end if;

  begin ip := left(trim(split_part(coalesce(current_setting('request.headers', true)::json->>'x-forwarded-for', ''), ',', 1)), 64);
  exception when others then ip := ''; end;

  if not staff then
    if not coalesce((select ordering_open from public.cafe_settings where id = 1), true) then
      raise exception 'Online ordering is paused right now. Please order at the counter';
    end if;
    if char_length(dev) < 8 then raise exception 'Please refresh the page and try again'; end if;
    if exists (select 1 from public.blocked_devices where device_id = dev) then
      raise exception 'Ordering is not available from this device. Please ask our staff';
    end if;
    if (select count(*) from public.orders where device_id = dev and status in ('Pending','New','Preparing','Ready')
          and created_at > now() - interval '4 hours') >= 3 then
      raise exception 'You already have orders in progress. Please wait for them or ask our staff';
    end if;
    if exists (select 1 from public.orders where device_id = dev and created_at > now() - interval '45 seconds') then
      raise exception 'Please wait a moment before sending another order';
    end if;
    if (select count(*) from public.orders where status = 'Pending') >= 25 then
      raise exception 'We are very busy right now. Please order at the counter';
    end if;
    if ip <> '' and (select count(*) from public.orders where client_ip = ip and created_at > now() - interval '10 minutes') >= 15 then
      raise exception 'Too many orders from this connection. Please order at the counter';
    end if;
  end if;

  for line in select * from jsonb_array_elements(p_items) loop
    q := (line->>'qty')::int;
    if q is null or q not between 1 and 50 then raise exception 'Quantity must be 1 to 50'; end if;
    select * into m from public.menu_items where id = (line->>'id')::uuid and is_available;
    if not found then raise exception 'An item in your cart is no longer available'; end if;
    sub := sub + m.price * q;
    lines := lines || jsonb_build_object('id', m.id, 'name', m.name, 'price', m.price, 'qty', q,
                                         'dietary', m.dietary, 'note', left(coalesce(line->>'note',''), 120));
  end loop;

  select gst_percent into pct from public.cafe_settings where id = 1;
  pct := coalesce(pct, 5);
  gst := round(sub * pct / 100, 2);

  insert into public.orders (id, order_code, order_type, table_or_customer, phone, items_json, order_note,
                             subtotal, gst_percent, gst_amount, total, status, device_id, client_ip)
  values (p_id, 'BT-' || nextval('public.order_code_seq'), p_type, trim(p_who), coalesce(p_phone,''), lines,
          coalesce(p_note,''), sub, pct, gst, sub + gst, case when staff then 'New' else 'Pending' end, dev, ip)
  returning * into o;
  return o;
end $$;
revoke all on function public.place_order(uuid, text, text, text, text, jsonb, text) from public;
grant execute on function public.place_order(uuid, text, text, text, text, jsonb, text) to anon, authenticated;

-- Waiting orders are not sales until staff accept them.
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
    where o.created_at >= p_from and o.created_at < p_to and o.status not in ('Cancelled','Pending')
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
    where o.created_at >= p_from and o.created_at < p_to and o.status not in ('Cancelled','Pending')
    group by 1 order by 3 desc limit least(greatest(p_limit, 1), 20);
end $$;
notify pgrst, 'reload schema';

-- LAST STEP (after creating your staff user under Authentication > Users):
-- put that user's email below, remove the leading "--", and run just these two lines.
-- insert into public.staff (user_id) select id from auth.users where email = 'you@example.com'
--   on conflict do nothing;
