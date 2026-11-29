# Questions for Driftline

Not sent yet. Each question gives the assumption the model runs on today; the work carried on under it. Numbers match `FINDINGS.md`.

1. **"Leave faster": leaving Driftline, or leaving the Explorer box?** *(Maya)* **Assumed: leaving Driftline** (no box shipped and no active subscription). On that basis Explorer starters stay as long as Single Origin starters (78% vs 76% at 6 months). If you meant the box, only 31% of Explorer starters are still on Explorer, against 93–95% for the other boxes, and the answer flips.
2. **Should NRR be measured against a first month that was at promo price?** *(Maya)* **Assumed: yes, actual month-0 revenue.** The Mar–May 2026 cohorts paid about 21–23 CAD per customer in month 0, against about 25 in the months around them, so their NRR reads roughly 12–19% high.
3. **Is a finished 6- or 12-month plan churn?** *(Maya)* **Assumed: yes** (tagged `term_ended`). 107 Explorer and 63 Single Origin starters ended this way. Counting them as kept would raise 12-month NRR and retention.
4. **Is a skipped month lost revenue?** *(Maya)* **Assumed: yes**, it counts as 0 that month. Skips make single months jumpy: in the Jan 2026 cohort, 34 customers paid in July and 39 in August.
5. **Which month does a refund hit: the month the box shipped, or the month the money goes back?** *(Maya and Daniel)* **Assumed: the ship month**, so closed months change. September has already lost 284.21 CAD and 77.58 USD to refunds paid later.
6. **Do add-ons count in NRR, and do customers who never subscribed?** *(Maya)* **Assumed: add-ons count.** Customers who never subscribed (274 of them, 8,098.00) are out of cohort NRR but in trailing-12 NRR (8 of them). The two tables need one rule.
7. **Should the July 2026 price rise count as expansion?** *(Maya)* **Assumed: yes, actual prices.** A 23.00 box became 25.00 with no change in what the customer bought.
8. **Are gift-card sales revenue when sold?** *(Daniel)* **Assumed: no**, a liability until redeemed. September leaves out 1,250.00 CAD and 800.00 USD. Redemptions aren't in these exports; Shopify's gift-card report would close the gap.
9. **Is your September figure gross of tax and shipping, and does it include test orders?** *(Daniel)* **Assumed: yes to all three**, because that is how 27,903.25 ties: it includes 507.98 tax, 1,729.00 shipping and 151.10 of test sales.
10. **Are the 167 Recharge charges with no Shopify order real revenue?** *(Daniel and ops)* **Assumed: not revenue until explained.** 4,600.31 in total; in September, 16 charges and 430.65 (171.65 CAD, 259.00 USD), mostly through Stripe. They are listed in `mart_exception_charges_without_order`.
11. **Should gift revenue follow a fixed schedule or the actual deliveries?** *(Maya)* **Assumed: spread evenly over 3 or 6 months from the first shipment.** The recipients' $0 delivery orders (437 lines) could be used instead, so skipped or late gift boxes would show.
12. **Does a customer with an active subscription count as retained even with no recent box?** *(Maya)* **Assumed: yes.** It also means past retention can change when that customer later cancels.
13. **Is the test-account list complete, and is SPRING3FOR2 after May intended?** *(ops)* **Assumed:** tests are `@driftline.example` accounts plus "Test Order" cancellations (22 internal and 19 real-email subscriptions), and post-May promo orders are taken at the price paid. 449 of the 458 post-May promo orders are Mar–May signups finishing their 3 boxes; 9 look like a leak.
14. **Is one email one customer?** *(ops)* **Assumed: yes.** 43 billing name and address pairs appear under two or more emails, so a few customers may be split in two.

**Also for ops**

15. **Billing day.** Ops said billing runs on the 1st. In the data, 92% of recurring charges are scheduled on the **8th**, with retries following on the 9th to 14th. **Assumed the data is right.** It doesn't change any monthly number.
16. **The doubled promo code.** Some orders show the code twice (`SPRING3FOR2, SPRING3FOR2`). **Assumed it was applied once:** #14133, for example, has a discount of 8.67 on a subtotal of 17.33 after discount, which is one third off.
17. **Shopify customer IDs.** Excel corrupted the IDs in `customers_export.csv` (6.12149E+12 style: 2,668 distinct values for 3,098 customers). Could future pulls come straight from the Shopify admin, without being opened in Excel? **Assumed: email is the customer key** until then.
