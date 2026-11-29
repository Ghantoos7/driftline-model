# Questions for Driftline (not sent; assumption stated for each, work carried on)

**To Maya**
1. *"Revenue in the month a box ships"*: I use Shopify `Fulfilled at` (shop-local time). Prepaid gifts are spread evenly over their 3/6 boxes from the first shipment. Is that what you mean? **Assumed yes.**
2. NRR: should add-ons (extra bags, mugs, kits) bought by subscribers count? **Assumed yes**: NRR covers all net revenue from the cohort's customers. Gift-card sales are excluded (they are a liability until redeemed), and so is shipping (pass-through) and tax.
3. *"Leave faster"*: does that mean leaving Driftline or leaving the Explorer box? **Assumed leaving Driftline** (no box shipped and no active subscription). I report box switching separately because it turned out to be the real story.
4. A 6- or 12-month plan that ends and is not renewed: is that churn? **Assumed yes** (the customer stopped receiving boxes). It is tagged `term_ended` so it can be split out.

**To Daniel**
5. Your 27,903.25 CAD for September ties exactly to Shopify transactions: successful sales minus refunds, dated in shop-local time, tax and shipping included. Is your revenue line gross of sales tax, or do you strip HST/GST later? **Assumed the bridge needs to show tax as a separate step.**
6. 167 Recharge charges marked processed (4,530 total, 430.65 in September, mostly Stripe) have no Shopify order and no Shopify transaction. Did that money reach your books through Stripe directly, and did the boxes ship? **Assumed not revenue until explained.** They are listed in `mart_exception_charges_without_order`.
7. Gift cards: do you book them as revenue when sold? **Assumed not** (deferred until redeemed). Redemptions aren't visible in these exports.

**To ops**
8. Ops said billing runs on the 1st. In the data, 78% of recurring charges are scheduled on the **8th** (the rest are retries, 9th to 13th). **Assumed the data is right.** It doesn't change monthly numbers.
9. `SPRING3FOR2` (March to May promo) is still being applied in June to October 2026: 458 orders, 7 of them in October. Is that intended (for example, the 3 boxes of a May signup running into later months) or a leak? **Taken as the price actually paid.** Some orders also show the code twice (`SPRING3FOR2, SPRING3FOR2`).
10. Test orders: I exclude `@driftline.example` accounts and any subscription cancelled with reason "Test Order", along with orders placed on that email during that subscription's life (38 orders). Is there an official test-account list?
11. Shopify customer IDs in `customers_export.csv` were destroyed by Excel (6.12149E+12). Could future pulls skip Excel, or come straight from the admin?
