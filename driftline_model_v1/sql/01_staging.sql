-- STAGING: one view/table per source, typed, deduplicated, nothing else.
-- {data} is replaced by run.py with the raw data folder.

-- Shopify orders: export split into N files that OVERLAP (same order in two files).
-- Keep each order Id from exactly one file (the lowest-numbered file it appears in),
-- keep row order inside the file so header fields can be carried down to the line rows.
create or replace table stg_shopify_order_lines as
with raw as (
  select *, filename as src_file
  from read_csv('{data}/shopify/orders_export_*.csv', union_by_name=true, filename=true,
                all_varchar=true, header=true)
),
numbered as (select *, row_number() over () as src_row from raw),
-- Line rows after the first carry only Name (order number) + line fields; Id is on the first row.
pick as (
  select "Name" as order_name, min(src_file) as keep_file from numbered group by 1
),
kept as (
  select n.* from numbered n join pick p on n."Name" = p.order_name and n.src_file = p.keep_file
),
hdr as (  -- header fields only appear on the first line of each order
  select "Name" as order_name, any_value(Id) as order_id,
    lower(trim(any_value(Email))) as email,
    any_value("Financial Status") as financial_status,
    any_value("Fulfillment Status") as fulfillment_status,
    any_value("Paid at") as paid_at_raw,
    any_value("Fulfilled at") as fulfilled_at_raw,
    any_value("Created at") as created_at_raw,
    any_value(Currency) as currency,
    any_value(Subtotal)::decimal(12,2) as subtotal,
    any_value(Shipping)::decimal(12,2) as shipping,
    any_value(Taxes)::decimal(12,2) as taxes,
    any_value(Total)::decimal(12,2) as total,
    any_value("Discount Code") as discount_code,
    any_value("Discount Amount")::decimal(12,2) as discount_amount,
    any_value("Refunded Amount")::decimal(12,2) as refunded_amount,
    any_value(Source) as source,
    any_value(Tags) as tags,
    any_value(Notes) as notes,
    any_value("Cancelled at") as cancelled_at_raw,
    any_value(src_file) as src_file
  from kept where "Financial Status" is not null group by 1
)
select
  h.order_id, h.order_name,
  row_number() over (partition by h.order_id order by k.src_row) as line_number,
  h.email, h.currency, h.financial_status, h.fulfillment_status, h.source, h.tags, h.notes,
  h.discount_code, h.subtotal, h.shipping, h.taxes, h.total, h.discount_amount, h.refunded_amount,
  -- Shopify writes shop-local time with offset. The month is taken from the LOCAL
  -- wall-clock string (that is how Daniel's books cut September).
  h.created_at_raw, h.paid_at_raw, h.fulfilled_at_raw, h.cancelled_at_raw,
  left(h.created_at_raw, 7) as created_month,
  left(h.fulfilled_at_raw, 7) as fulfilled_month,
  k."Lineitem name" as line_name,
  k."Lineitem sku" as line_sku,
  k."Lineitem quantity"::int as quantity,
  k."Lineitem price"::decimal(12,2) as unit_price,
  coalesce(k."Lineitem discount"::decimal(12,2), 0) as line_discount,
  h.src_file
from kept k join hdr h on k."Name" = h.order_name;

-- Shopify transactions: the export can be split into files that OVERLAP (as the orders export is).
-- The export has no transaction id, so a transaction is identified by order + kind + status +
-- amount + currency + timestamp (unique in the 3 Nov pull). Keep one row each, latest file first.
create or replace table stg_shopify_transactions as
select "Order" as order_id, "Name" as order_name, Kind as kind, Gateway as gateway,
  "Created At" as created_at_raw, left("Created At", 7) as month_local,
  Status as status, Amount::decimal(12,2) as amount, Currency as currency
from read_csv('{data}/shopify/transactions_export_*.csv', union_by_name=true, all_varchar=true,
              filename=true)
qualify row_number() over (
  partition by "Order", Kind, Status, Amount, Currency, "Created At" order by filename desc) = 1;

-- Excel mangled "Customer ID" (6.12149E+12), so it is NOT a key. Email is.
create or replace table stg_shopify_customers as
select lower(trim(Email)) as email, "Default Address Country Code" as country_code,
  "Customer ID" as customer_id_mangled, Tags as tags
from read_csv('{data}/shopify/customers_export.csv', all_varchar=true);

-- Recharge processed charges: several pulls overlap (two parts of 3 Nov overlap in Feb 2026,
-- and an older 15 Oct pull is left in the folder). Keep one row per charge_id: latest
-- updated_at, then latest pull. Status/refunds changed for some charges between pulls.
create or replace table stg_recharge_charges as
select charge_id, customer_id, address_id, external_order_id, type, status,
  processor_name, scheduled_at, processed_at, total_price::decimal(12,2) as total_price,
  coalesce(total_refunds::decimal(12,2),0) as total_refunds, lower(trim(email)) as email,
  is_gift, pull_id
from (
  select *, regexp_extract(filename, '(\d{4}\.\d{2}\.\d{2}-\d{2}_\d{2}_\d{2})', 1) as pull_id
  from read_csv('{data}/rechargeapps/charges_processed-*.csv', union_by_name=true,
                filename=true, all_varchar=true)
)
qualify row_number() over (partition by charge_id order by updated_at desc, pull_id desc) = 1;

create or replace table stg_recharge_charge_errors as
select charge_id, customer_id, error_type, number_times_tried::int as tries,
  scheduled_at, last_charge_attempt_date, total_price::decimal(12,2) as total_price,
  lower(trim(email)) as email
from read_csv('{data}/rechargeapps/charges_error-*.csv', union_by_name=true, filename=true, all_varchar=true)
qualify row_number() over (partition by charge_id order by filename desc) = 1;

-- Subscriptions: product titles were renamed over time; normalise to plan + box.
create or replace table stg_recharge_subscriptions as
select subscription_id, customer_id, lower(trim(customer_email)) as email, status,
  product_title, variant_title,
  case
    when product_title ilike 'gift%' then 'Gift'
    when product_title ilike '12 month%' then '12-Month'
    when product_title ilike '6 month%' then '6-Month'
    when product_title ilike 'monthly%' or product_title = 'Driftline Monthly Roast' then 'Monthly'
  end as plan,
  case when product_title ilike 'gift%' then regexp_extract(product_title, '(\d) Month', 1)::int end as gift_months,
  nullif(split_part(variant_title, ' / ', 1), '') as box,
  price::decimal(12,2) as price, presentment_currency as currency,
  is_gift = 'true' as is_gift,
  created_at::timestamp as created_at, cancelled_at::timestamp as cancelled_at,
  cancellation_reason, cancellation_reason_comments,
  lower(coalesce(cancellation_reason,'')) = 'test order'
    or lower(customer_email) like '%@driftline.example' as is_test
from read_csv('{data}/rechargeapps/subscriptions_all-*.csv', union_by_name=true, filename=true, all_varchar=true)
qualify row_number() over (partition by subscription_id order by filename desc, updated_at desc) = 1;

create or replace table stg_recharge_customers as
select customer_id, lower(trim(email)) as email, external_customer_id as shopify_customer_id,
  created_at::timestamp as created_at, first_charge_processed_at
from read_csv('{data}/rechargeapps/customers-*.csv', union_by_name=true, filename=true, all_varchar=true)
qualify row_number() over (partition by customer_id order by filename desc) = 1;
