# Driftline data model v1: design doc

**Run:** `python3 run.py` (raw CSVs in `data/` → `driftline.duckdb` + `output/mart_*.csv`). **Tests:** `python3 -m pytest -q tests`.
Stack: DuckDB SQL in three files run in order. No dbt, to keep it to one dependency. The layers map 1:1 onto dbt models if Driftline grows.

## Layers and grain
| Layer | Table | Grain | Notes |
|---|---|---|---|
| staging | `stg_shopify_order_lines` | order line | Each order is taken from the latest pull; overlapping files inside one pull must agree (decision 9). Header fields carried down to line rows. Keyed on `Name` because `Id` is only on the first line |
| | `stg_shopify_transactions` | payment transaction | Month = shop-local wall-clock month |
| | `stg_recharge_charges` | charge | All `charges_processed-*` pulls unioned, latest `updated_at` per `charge_id` wins |
| | `stg_recharge_subscriptions` / `_customers` / `_charge_errors` / `stg_shopify_customers` | one row per id | Plan names normalised (8 titles → Monthly / 6-Month / 12-Month / Gift), box parsed from variant |
| core | `dim_customer` | customer (email) | Email is the only key present in all sources |
| | `dim_subscription` | Recharge subscription | `end_type`: active / voluntary / involuntary / term_ended; `is_test` |
| | `fct_order_line` | Shopify order line | `line_type` (subscription, one_off, gift_purchase, gift_delivery, gift_card, replacement), plan, box, `line_net` (order Subtotal allocated pro rata), `line_refund_ex_tax`, `is_test`. **Every revenue number in the marts sums this table** |
| | `fct_revenue_recognised` | order line × revenue month | Maya's basis: ship month. Gift purchases spread over N months |
| | `fct_payment` | transaction | Daniel's basis: cash in |
| | `fct_customer_month` | customer × currency × month | Feeds cohorts and NRR |
| marts | `mart_customer_cohort` | customer | Cohort month, first plan and box, latest box, status |
| | `mart_nrr_cohort`, `mart_nrr_trailing12` | cohort × currency × month | |
| | `mart_box_retention`, `mart_box_switching` | box × (plan / currency) × k | |
| | `mart_revenue_bridge` (+`_check`) | month × currency | Cash → shipped revenue, step by step; residual tested = 0 |
| | `mart_exception_charges_without_order` | charge | For ops/finance follow-up |

## Decisions and what each costs
1. **Shopify orders are the revenue source; Recharge is the subscription source.** Recharge charges have no currency and no line items, and they miss one-off orders. Every Recharge charge that has an order matches its Shopify order total exactly (21,325 of 21,325, tested). *Cost:* 167 Recharge charges with no Shopify order are left out of revenue and surfaced as an exception.
2. **Revenue (Maya) = line net of discounts, ex tax, ex shipping, net of refunds, in the month the box ships (`Fulfilled at`, shop-local).** *Cost:* refunds are booked against the original ship month, which restates history slightly each month. Refunds are tax-inclusive per order, so tax is stripped pro rata. Unfulfilled orders (80, 2,774) are not yet revenue.
3. **Gift purchases are spread evenly over 3 or 6 months from the first shipment.** Recipient deliveries are $0 and come under the recipient's email. I spread over a schedule rather than matching actual shipments, which is simple and conserves totals (tested). *Cost:* skipped or late gift boxes are not reflected. Gifts are excluded from NRR cohorts (they are not renewing revenue). A recipient who converts to paid joins the cohort for the month of their first paid box.
4. **Gift-card sales are not revenue.** Redemption isn't visible in the exports. *Cost:* revenue is understated when a gift card is spent. That needs Shopify's gift-card report.
5. **Customer key = lower(trim(email)).** Shopify's customer id was mangled by Excel, and the order export has no id at all. *Cost:* a customer who changes email splits into two.
6. **Cohort = month of the first paid subscription box shipped. NRR = cohort revenue in month k / month 0, per currency.** I also give trailing-12 NRR (revenue now from the customers who paid 12 months ago). *Cost:* month 0 includes promo discounts, so the spring-promo cohorts look better later on. The July 2026 price rise shows up as expansion.
7. **Box analysis uses the box actually shipped (Shopify line history), not the Recharge variant.** Recharge keeps only the *current* box, so anyone who switches off Explorer is relabelled. That explains why a Recharge-only view makes Explorer look short-lived (average 3.4 months vs 8.4 for Single Origin). Retained at k = a box shipped in month ≥ cohort+k, or an active subscription. Only cohorts old enough to observe k are counted. Signups from Mar 2025 onwards (Explorer launch), so the comparison is like for like.
8. **Months are cut on shop-local wall-clock time** (the offset is in the string). This is the rule under which Daniel's 27,903.25 ties to the cent.
9. **Re-runnable on a new pull: one folder per pull, and the latest pull wins.** Each monthly pull goes in `data/YYYY-MM-DD/` (the pull date), holding its `shopify/` and `rechargeapps/` folders, and earlier pulls stay. Every pull re-exports old rows with their current state, Shopify reuses the same file names every month, and its exports have no "updated at" column. So the pull date, read from the folder by the `pull_date()` macro, is what tells an older copy of a row from a newer one. Every staging table keeps one row per key from the latest pull; Recharge charges order by `updated_at` first, since that column exists. Inside one pull, overlapping files must hold identical copies of an order. If they differ, or a file sits outside a dated folder, the build stops rather than guessing. `as_of_month` = the month before the latest order, so a partial month never reaches the answers. The DB is rebuilt from scratch every run. Tested with a full second pull in which one order has shipped, a duplicated transactions file, two differing copies inside one pull, and a file in an undated folder. *Cost:* the folder name must be the real pull date, because a mislabelled folder reorders history. Refunds still restate the month the box shipped (see questions.md).

## Rejected
- *Recharge charges as the revenue fact:* no currency, no one-offs, and no subscription id on the charge.
- *Linking each charge to a subscription via address_id:* customers have up to 4 subscriptions per address, so the link is ambiguous. The box comes from the Shopify line instead.
- *Survival model (Kaplan-Meier / Cox):* the simple k-month retention with observability filtering answers Maya's question. Statistical tests are noted in the note.
- *Recognising gifts at purchase:* that contradicts "month a box ships".

## With more time
- Gift-card redemption, plus the Shopify payouts/fees report so the bridge goes down to the bank deposit.
- dbt with schema tests and docs. Incremental snapshots of subscription status, so churn dates don't depend on the latest pull.
- Retention split by switchers vs stayers, and confidence intervals in the mart.
- A proper link from each charge to its subscription (Recharge API `subscription_id` on line items), plus skip/frequency-change events.
- A semantic layer on the marts (metric definitions in one place) for Maya's follow-up questions.
