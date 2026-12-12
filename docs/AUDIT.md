# Supabase and code audit (phase 1)

Checked against schema.sql, upgrade.sql, counter.html, index.html. Fixes are in upgrade.sql (safe to run again).

| # | Finding | Risk | Fix |
|---|---------|------|-----|
| 1 | Anyone could call `place_order` without limit and flood the kitchen | Medium | `order_rate` trigger: max 20 orders per minute |
| 2 | Staff accounts could rewrite an order's items or totals (update allowed on every column) | Medium | Column-level grant: staff can update only `status`, `payment_status`, `payment_method`, `paid_at` |
| 3 | No indexes on `orders(status, created_at)` or menu ordering | Low now, grows with orders | Three indexes added |
| 4 | No length or value limits on category, description, image URL | Low | `menu_limits_chk` (checked for new rows only) |
| 5 | No place for dish tags | Feature | `menu_items.badges text[]` |
| 6 | Photo bucket: public read, JPEG only, 512 KB cap, staff-only write, random file names | OK | Kept. The app now sends 800x600 JPEG under 300 KB |
| 7 | Realtime: one channel, old one removed before a new one is made, refresh debounced, 30 s safety poll | OK | No change |
| 8 | Orders are read only by staff (RLS), customers use `place_order`, `order_status`, `order_paid` | OK | No change |
| 9 | Orders keep items in `items_json` rather than a separate order_items table | Design choice | Kept: prices are copied at order time, so later menu edits cannot change old bills |
| 10 | Counter refetches menu and settings on every change | Low | Left for a later phase |

Not done yet (later phases): customer storefront redesign, splitting CSS and JS into folders.
