-- CORE: business entities at a stated grain. Marts read only from here.

-- Grain: one row per customer (email). Email is the only key present in every source:
-- Shopify order export has no customer id, and Shopify's customer id was mangled by Excel.
create or replace table dim_customer as
with emails as (
  select email from stg_shopify_order_lines union
  select email from stg_recharge_customers union
  select email from stg_shopify_customers
)
select e.email as customer_key, rc.customer_id as recharge_customer_id,
  rc.shopify_customer_id, sc.country_code,
  e.email like '%@driftline.example' as is_internal_test
from emails e
left join stg_recharge_customers rc using (email)
left join stg_shopify_customers sc using (email)
where e.email is not null;

-- Grain: one row per Recharge subscription.
create or replace table dim_subscription as
select s.*,
  case
    when s.status = 'ACTIVE' then 'active'
    when s.cancellation_reason = 'Max Number of Charge attempts reached' then 'involuntary'
    when s.cancellation_reason in ('Purchase item reachs orders limit',
                                   'Plan duration is up and does not need any more')
         or s.status = 'EXPIRED' then 'term_ended'
    else 'voluntary'
  end as end_type
from stg_recharge_subscriptions s;

-- Grain: one row per Shopify order line. Every revenue number in the marts sums this table.
create or replace table fct_order_line as
with test_windows as (   -- test subscriptions placed on real customer emails
  -- Recharge timestamps are UTC (the export carries no offset), so the window is in UTC days.
  select email, created_at::date as d0, coalesce(cancelled_at, created_at)::date as d1
  from dim_subscription where is_test
),
l as (
  select ol.*,
    case
      when line_name ilike 'replacement%' then 'replacement'
      when line_name ilike 'gift subscription%' and unit_price > 0 then 'gift_purchase'
      when line_name ilike 'gift subscription%' then 'gift_delivery'
      when line_name ilike 'driftline gift card%' then 'gift_card'
      when line_name ilike '%subscription:%' or line_name ilike '%coffee commitment%'
           or line_name = 'Driftline Monthly Roast' then 'subscription'
      else 'one_off'
    end as line_type,
    case
      when line_name ilike '%gift subscription%' then 'Gift'
      when line_name ilike '%12 month%' then '12-Month'
      when line_name ilike '%6 month%' then '6-Month'
      when line_name ilike '%monthly%' then 'Monthly'
    end as plan,
    -- box: "Plan: Box - Grind". Commitment / Monthly Roast lines carry no box in Shopify.
    nullif(regexp_extract(line_name, ':\s*(Explorer Box|Single Origin|House Blend|Espresso Roast|Swiss Water Decaf)', 1), '') as box,
    case when line_name ilike 'gift subscription%' then regexp_extract(line_name, '(\d) Month', 1)::int end as gift_months,
    unit_price * quantity - line_discount as line_gross_after_line_disc
  from stg_shopify_order_lines ol
),
-- Commitment / Monthly Roast lines (old product names) carry no box in Shopify. Take the box
-- from the customer's Recharge subscription on the same plan created most recently before the order.
boxfix as (
  select l.order_id, l.line_number, s.box as rc_box
  from l join dim_subscription s
    on s.email = l.email and s.plan = l.plan and s.created_at::date <= left(l.created_at_raw,10)::date
  where l.box is null and l.line_type in ('subscription','replacement')
  qualify row_number() over (partition by l.order_id, l.line_number order by s.created_at desc) = 1
),
l2 as (
  select l.* replace (coalesce(l.box, b.rc_box) as box),
    case when l.box is not null then 'shopify_line' when b.rc_box is not null then 'recharge_subscription' end as box_source
  from l left join boxfix b using (order_id, line_number)
),
alloc as (
  select l.*,
    sum(line_gross_after_line_disc) over (partition by order_id) as order_line_base
  from l2 l
)
select a.* exclude (order_line_base),
  -- order Subtotal (after all discounts, before shipping/tax) allocated to lines pro rata
  case when order_line_base > 0
       then round(subtotal * line_gross_after_line_disc / order_line_base, 4) else 0 end as line_net,
  -- refunds are stored per order, tax-inclusive. Strip tax pro rata, then allocate to lines.
  case when order_line_base > 0 and total > 0
       then round(refunded_amount * (subtotal + shipping) / total
                  * line_gross_after_line_disc / order_line_base, 4) else 0 end as line_refund_ex_tax,
  (a.email like '%@driftline.example'
   -- Shopify's created_at is shop time with its offset: convert it to UTC before comparing, or an
   -- evening order lands on the day before its test subscription and slips into revenue.
   or exists (select 1 from test_windows t where t.email = a.email
              and timezone('UTC', strptime(a.created_at_raw, '%Y-%m-%d %H:%M:%S %z'))::date
                  between t.d0 and t.d1)) as is_test
from alloc a;

-- Grain: one row per order line x recognition month. Maya's revenue basis:
-- revenue is recognised in the month the box ships (Shopify Fulfilled at, shop-local time).
-- Gift purchases are prepaid for N boxes, so their price is spread evenly over N months
-- from the first shipment. Gift-card sales are a liability, not revenue. Unfulfilled = not yet revenue.
create or replace table fct_revenue_recognised as
with base as (
  select * from fct_order_line
  where not is_test and fulfilled_month is not null and line_type <> 'gift_card'
),
months as (
  select b.*, unnest(generate_series(0, coalesce(gift_months, 1) - 1)) as k from base b
)
select order_id, line_number, email as customer_key, currency, line_type, plan, box,
  strftime((fulfilled_month || '-01')::date + to_months(k::int), '%Y-%m') as revenue_month,
  round((line_net - line_refund_ex_tax) / coalesce(gift_months, 1), 4) as net_revenue
from months;

-- Grain: one row per Shopify payment transaction (Daniel's basis: cash in, local month).
create or replace table fct_payment as
select t.*, coalesce(o.is_test, false) as is_test
from stg_shopify_transactions t
left join (select distinct order_id, is_test from fct_order_line) o using (order_id);

-- Grain: one row per customer x month with any shipped subscription box (paid, non-gift).
create or replace table fct_customer_month as
select customer_key, currency, revenue_month as month,
  sum(net_revenue) filter (where line_type = 'subscription') as subscription_revenue,
  sum(net_revenue) as net_revenue
from fct_revenue_recognised
where line_type not in ('gift_purchase','gift_delivery')
group by all;
