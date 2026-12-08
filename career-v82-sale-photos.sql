-- CareerK v82 — optional photos on pharmacy sale listings (up to 6 public image URLs)
alter table public.pharmacy_sales add column if not exists images text[] not null default '{}';
alter table public.pharmacy_sales drop constraint if exists pharmacy_sales_images_max;
alter table public.pharmacy_sales add constraint pharmacy_sales_images_max
  check (coalesce(array_length(images, 1), 0) <= 6);
select 'v82 ok' as status;
