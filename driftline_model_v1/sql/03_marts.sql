-- MARTS: answers. {as_of_month} = last complete month (set by run.py from the data).

-- A customer's cohort = month their first paid subscription box shipped.
create or replace table mart_customer_cohort as
with first_box as (
  select email as customer_key, currency, fulfilled_month as cohort_month, plan, box,
    row_number() over (partition by email order by created_at_raw, order_id, line_number) rn
  from fct_order_line
  where line_type = 'subscription' and not is_test and fulfilled_month is not null
),
last_box as (
  select email as customer_key, max(fulfilled_month) as last_box_month,
    arg_max(box, created_at_raw) as latest_box,
    count(distinct box) as boxes_tried
  from fct_order_line where line_type = 'subscription' and not is_test and fulfilled_month is not null
  group by 1
),
active as (
  select email as customer_key, true as has_active_sub
  from dim_subscription where status = 'ACTIVE' and not is_gift and not is_test group by 1
),
last_end as (  -- why the customer's latest subscription ended
  -- Newest-created is a proxy for last-ended: expired plans have no cancelled_at, so sorting on it
  -- let any older cancellation win. Exact end dates would need the subscription id on charges.
  select email as customer_key, end_type as last_end_type
  from dim_subscription where not is_gift and not is_test and status <> 'ACTIVE'
  qualify row_number() over (partition by email order by created_at desc, cancelled_at desc nulls last) = 1
)
select f.customer_key, f.currency, f.cohort_month, f.plan as first_plan, f.box as first_box,
  l.last_box_month, l.latest_box, l.boxes_tried, coalesce(a.has_active_sub, false) as has_active_sub,
  case when coalesce(a.has_active_sub,false) then 'active' else coalesce(e.last_end_type,'unknown') end as status
from first_box f join last_box l using (customer_key)
left join active a using (customer_key) left join last_end e using (customer_key)
where f.rn = 1 and f.cohort_month <= '{as_of_month}';

-- NRR by signup cohort: revenue from the cohort in month k / the cohort's month-0 revenue.
-- Revenue = all net revenue from those customers (boxes + add-ons), ex tax, ex shipping, net of refunds.
create or replace table mart_nrr_cohort as
with cm as (
  select c.cohort_month, c.currency, m.month, m.customer_key, m.net_revenue
  from fct_customer_month m join mart_customer_cohort c
    on m.customer_key = c.customer_key and m.currency = c.currency
  where m.month <= '{as_of_month}'
),
agg as (
  select cohort_month, currency, month,
    datediff('month', (cohort_month||'-01')::date, (month||'-01')::date) as months_since,
    count(distinct customer_key) as paying_customers, sum(net_revenue) as net_revenue
  from cm group by all
),
size as (select cohort_month, currency, count(*) as cohort_customers from mart_customer_cohort group by all)
select a.*, s.cohort_customers,
  first_value(a.net_revenue) over (partition by a.cohort_month, a.currency order by a.months_since) as m0_revenue,
  round(a.net_revenue / first_value(a.net_revenue) over (partition by a.cohort_month, a.currency order by a.months_since), 4) as nrr_vs_m0
from agg a join size s using (cohort_month, currency)
where a.months_since >= 0;

-- Trailing-12-month NRR: customers paying in month M-12, their revenue in M / in M-12.
create or replace table mart_nrr_trailing12 as
with m as (select distinct month from fct_customer_month where month <= '{as_of_month}'),
pairs as (
  select cur.month, strftime((cur.month||'-01')::date - interval 12 month, '%Y-%m') as base_month from m cur
)
select p.month, p.base_month, b.currency,
  count(distinct b.customer_key) as base_customers,
  sum(b.net_revenue) as base_revenue,
  sum(coalesce(c.net_revenue,0)) as same_customers_revenue_now,
  round(sum(coalesce(c.net_revenue,0)) / sum(b.net_revenue), 4) as nrr_12m
from pairs p
join fct_customer_month b on b.month = p.base_month
left join fct_customer_month c on c.month = p.month and c.customer_key = b.customer_key and c.currency = b.currency
group by all;

-- Retention by first box: share of customers still receiving boxes k months after their first.
-- Retained at k if they had a box shipped in cohort_month+k or later, or still have an active sub.
-- Only customers whose cohort is at least k months old are counted at k (no right-censoring bias).
create or replace table mart_box_retention as
with k as (select unnest([1,3,6,9,12]) as k),
c as (select * from mart_customer_cohort where first_box is not null)
select c.first_box, c.first_plan, c.currency, k.k as months_after_first_box,
  count(*) as eligible_customers,
  count(*) filter (where c.has_active_sub or c.last_box_month >= strftime((c.cohort_month||'-01')::date + to_months(k.k), '%Y-%m')) as retained_customers
from c cross join k
where strftime((c.cohort_month||'-01')::date + to_months(k.k), '%Y-%m') <= '{as_of_month}'
  and c.cohort_month >= '2025-03'   -- Explorer launched March 2025: compare like-for-like signups
group by grouping sets ((c.first_box, k.k), (c.first_box, c.first_plan, k.k), (c.first_box, c.currency, k.k));

-- Revenue tie-out to Daniel: cash by local month vs shipped revenue, with the bridge items.
create or replace table mart_revenue_reconciliation as
with pay as (
  select month_local as month, currency,
    sum(amount) filter (where kind='sale' and status='success') as sales_collected,
    sum(amount) filter (where kind='refund' and status='success') as refunds_paid,
    sum(amount) filter (where kind='sale' and status='success' and is_test) as test_sales_collected
  from fct_payment group by all
),
ship as (
  select revenue_month as month, currency, sum(net_revenue) as shipped_net_revenue
  from fct_revenue_recognised group by all
)
select coalesce(p.month, s.month) as month, coalesce(p.currency, s.currency) as currency,
  p.sales_collected, p.refunds_paid,
  p.sales_collected - coalesce(p.refunds_paid,0) as daniel_cash_basis,
  p.test_sales_collected, s.shipped_net_revenue
from pay p full join ship s on p.month = s.month and p.currency = s.currency;

-- Bridge from Daniel's cash number to Maya's shipped revenue, per month and currency.
-- Each line is computed from order lines / transactions; 'other' is whatever is left and
-- is tested to be small.
create or replace table mart_revenue_bridge as
with o as (
  select order_id, any_value(currency) currency, any_value(taxes) taxes, any_value(shipping) shipping,
    any_value(is_test) is_test,
    sum(line_net) filter (where line_type = 'gift_card') as gift_card_value,
    sum(line_net) filter (where line_type <> 'gift_card') as product_value
  from fct_order_line group by order_id
),
sale as (
  select order_id, month_local as month, sum(amount) as sale_amount
  from fct_payment where kind='sale' and status='success' group by all
),
refund as (
  select currency, month_local as month, sum(amount) as refunds_paid
  from fct_payment where kind='refund' and status='success' group by all
),
sold as (
  select s.month, o.currency,
    sum(s.sale_amount) as sales_collected,
    sum(o.taxes) as taxes, sum(o.shipping) as shipping,
    sum(coalesce(o.gift_card_value,0)) as gift_cards,
    sum(case when o.is_test then coalesce(o.product_value,0) else 0 end) as test_orders,
    sum(case when not o.is_test then coalesce(o.product_value,0) else 0 end) as product_sold
  from sale s join o using (order_id) group by all
),
rec as (
  select revenue_month as month, r.currency,
    sum(round(l.line_net / coalesce(l.gift_months,1), 4)) as product_recognised,
    sum(round(l.line_refund_ex_tax / coalesce(l.gift_months,1), 4)) as refunds_recognised,
    sum(r.net_revenue) as shipped_net_revenue
  from fct_revenue_recognised r join fct_order_line l using (order_id, line_number)
  group by all
)
select s.month, s.currency,
  s.sales_collected - coalesce(f.refunds_paid,0) as daniel_cash_basis,
  -s.taxes as less_taxes,
  -s.shipping as less_shipping,
  -s.gift_cards as less_gift_card_sales,
  -s.test_orders as less_test_orders,
  coalesce(r.product_recognised,0) - s.product_sold as ship_timing_and_gift_spread,
  coalesce(f.refunds_paid,0) - coalesce(r.refunds_recognised,0) as refund_timing_and_tax,
  r.shipped_net_revenue as maya_shipped_net_revenue
from sold s left join refund f using (month, currency) left join rec r using (month, currency);

create or replace view mart_revenue_bridge_check as
select *, round(maya_shipped_net_revenue - (daniel_cash_basis + less_taxes + less_shipping + less_gift_card_sales
  + less_test_orders + ship_timing_and_gift_spread + refund_timing_and_tax), 2) as other
from mart_revenue_bridge;

-- Box switching: where customers who start on each box end up (latest box shipped).
create or replace table mart_box_switching as
select first_box, latest_box, count(*) as customers,
  round(count(*) / sum(count(*)) over (partition by first_box), 4) as share_of_first_box
from mart_customer_cohort where cohort_month >= '2025-03' and first_box is not null

group by first_box, latest_box;

-- Exceptions: Recharge says a charge was processed but no Shopify order exists for it.
-- Not in Shopify revenue or in Daniel's cash; listed for ops to explain.
create or replace table mart_exception_charges_without_order as
select ch.charge_id, ch.customer_id, ch.email, ch.type, ch.status, ch.processor_name,
  ch.processed_at, left(ch.processed_at, 7) as month, ch.total_price,
  (select any_value(currency) from dim_subscription s where s.email = ch.email) as currency_guess
from stg_recharge_charges ch
where ch.external_order_id is null;
