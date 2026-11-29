# Driftline model v1: review

Reviewed `driftline_model_v1/` against the 3 Nov 2026 pull. Full evidence is in `FINDINGS.md`; the client questions are in `driftline_model_v1/questions.md`.

**Run it:** put each monthly pull in `driftline_model_v1/data/YYYY-MM-DD/` (the pull date, holding `shopify/` and `rechargeapps/`) and keep earlier pulls, then `cd driftline_model_v1 && python3 run.py`. Tests: `python3 -m pytest -q tests` (21 pass).

## What is wrong, most serious first

**1. Shopify transactions were never deduplicated. Fixed.** Every `transactions_export_*.csv` was read with no dedup, though the orders export already arrives as 4 overlapping files (144 duplicate orders). A simulated second file repeating transactions from 20 Sep gave Sept CAD cash of 30,821.81 instead of 27,903.25 (+2,918.56) and doubled October, with no error from `run.py`. *Effect:* Daniel's number, on the first overlapping pull. *Fix:* one row per (Order, Kind, Status, Amount, Currency, Created At), since there is no transaction ID; the key is unique today. Test `test_overlapping_transaction_files_do_not_double_count_cash` failed before the fix (46,682 rows vs 23,341).

**2. A later pull's copy of an order was ignored. Fixed.** Duplicate orders kept `min(src_file)`, the alphabetically first file, but Shopify reuses `orders_export_1..4` every month and has no "updated at" column. Simulated: #24196, paid but unfulfilled on 3 Nov, shipped in a later pull, and the old copy still won. *Effect:* the 80 unfulfilled orders (2,774.00) would never become revenue, and later refunds and cancellations would be ignored on Maya's side while Daniel's cash showed them. *Fix:* each pull lives in `data/YYYY-MM-DD/` and every source keeps the latest pull's row. The build stops if one pull holds two different copies of an order, or a file sits outside a dated folder. The Shopify customers export, which had no dedup and would have doubled, is fixed in the same change. Tests: `test_newer_pull_wins_for_an_order_exported_twice`, `test_differing_copies_of_an_order_inside_one_pull_stop_the_build`, `test_export_outside_a_dated_folder_stops_the_build`.

**3. Five test orders were counted as revenue. Fixed.** Test windows come from Recharge (UTC, no offset) but were compared with Shopify's local date. Order #2468 was placed 2024-12-29 20:36 -0500 (01:36 UTC on the 30th); its test subscription was created 2024-12-30 01:31 UTC. 5 of 19 real-email test orders escaped (#2468, #9171, #9953, #17030, #18544). *Effect:* +114.00 CAD of revenue across 5 months (none in Sept), and 4 customers in the wrong cohort, one of whom really started on Explorer. *Fix:* compare in UTC. Exactly those 5 flip (38 → 43 flagged); pooled NRR moves by at most 0.0008; Sept and Daniel's cash are unchanged. Test `test_test_orders_on_real_emails_are_caught_across_the_utc_date_line` failed before the fix (5 missed).

**4. The bridge can't show a gap. Left.** The timing lines are calculated as differences, so `other` is 0 whenever each payment equals its order total, as all 932 Sept CAD orders do. Payments are inner-joined to orders, so a payment with no order would drop out, and an order paid across two months would have its tax and shipping subtracted twice. Neither occurs today. *Effect:* none now; a future gap would be hidden.

**5. The box fill-in mixes the same two clocks as #3. Left.** 142 subscription lines have no box; comparing in UTC fills 138 and changes none already filled. *Effect:* 138 older customers lack a first box; 2 are in the Explorer comparison window.

**6. The ended-subscription label picked the wrong subscription. Fixed, with a proxy.** 568 of 635 EXPIRED subscriptions have no `cancelled_at`, so they sorted behind any older cancellation: 9 customers showed `voluntary` instead of `term_ended`. *Effect:* labels only. *Fix:* status uses the newest-created subscription as a proxy for the last-ended one, and exactly those 9 move. Test `test_status_reflects_the_latest_subscription` failed before the fix (9).

**7. The mart CSVs differ from run to run. Left.** Three builds of the same code and data: 5 of 9 files differ, by at most 2.9e-11 (float summation order). *Effect:* a diff meant to check "did last month move?" shows false changes.

**Wrong in the v1 documents:** the 167 exception charges total 4,600.31, not 4,530; 92% of recurring charges are billed on the 8th, not 78%; the duplicate orders sit at file boundaries 1/2, 2/3 and 3/4, not only 3/4.

**Answers that depend on definitions** (in the note to Maya): Explorer "leaving" means different things for the box and the company (31% of Explorer starters are still on it, against 93–95% for other boxes); the Mar–May 2026 cohorts' NRR reads roughly 12–19% high because month 0 was at promo price; and closed months keep moving because refunds hit the ship month (Sept has already lost 284.21 CAD and 77.58 USD).

## What I checked and found right

- **Daniel's tie:** successful sales 28,470.33 − refunds 567.08 = 27,903.25, cutting months on the shop's local clock (UTC gives 27,936.90).
- **Joins:** all 22,701 transaction order IDs match an order, and Recharge charge totals match their Shopify orders.
- **Charge pulls:** the 15 Oct pull is fully contained in 3 Nov, and the 20 charges that changed resolve to the newer version.
- **Duplicate orders:** the 144 within the 3 Nov pull are identical line by line.
- **The note's headlines recompute:** pooled NRR 81/62/41% CAD and 79/61/38% USD; 6-month retention 78% Explorer vs 76% Single Origin; 48% of Explorer starters end on Single Origin; trailing-12 NRR 39% CAD, 41% USD.
- **Currency:** no customer pays in both, so the CAD/USD split loses nothing.
- **Box fill-in ambiguity:** only 1 of 2,085 filled lines had two candidate subscriptions.
- **Fixes 1 and 2 moved no figure:** every mart matches v1 to within 3e-11.

## What I left and why

- **Bug 4, bridge redesign.** Computing each timing line from its own source and outer-joining payments changes the table Daniel checks monthly, so I'd agree the layout with him first. Today's data has no gap.
- **Bug 5, a better end date.** A better proxy than newest-created would be the created date plus the plan length (`expire_after_specific_number_of_charges`), with `cancelled_at` for cancelled ones, which handles overlapping subscriptions. Exact would need the subscription id on charges, which these exports don't have. Left for next time.
- **Bug 7, float noise.** Values agree to 3e-11. Casting sums to DECIMAL is best done together with a month-on-month comparison check, not piecemeal.
- **Bug 8, box fill-in in UTC.** A one-line fix like #3, but it changes the first box of 138 customers; only 2 are in the Explorer window, so the answer holds. Next in line.
- **Not reviewed in depth:** the gift spread, the allocation of refund tax to lines, and the trailing-12 base including 8 never-subscribed customers (in the questions).
