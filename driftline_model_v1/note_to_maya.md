# Note to Maya: NRR and the Explorer question

Hi Maya,

**What changed since v1**

- **Explorer: the answer depends on what "leave" means.** If you mean leaving Driftline, Explorer starters stay as long as Single Origin starters: 78% vs 76% are still receiving boxes at 6 months. If you mean leaving the Explorer box, they do leave it: only 31% of Explorer starters are still on Explorer, against 93–95% of starters on the other boxes. Tell me which one you meant and I'll write the board line to match.
- **The March–May 2026 cohorts' NRR reads roughly 12–19% high.** Their first month was at the three-for-two promo price (about 21–23 CAD per customer, against about 25 in the months around them), so every later month is measured against a discounted start. They are also the biggest cohorts (157–174 customers, against about 60), so they lift the 3- and 6-month figures below. I'd show them separately in the deck, or measure them against full price.
- **September revenue will keep moving as refunds arrive.** A refund is counted back in the month the box shipped. Refunds paid in October and November have already taken 284.21 CAD and 77.58 USD out of September's shipped revenue. If you and Daniel agree to count refunds in the month they are paid instead, a closed month stops changing. Daniel's cash figure for September (27,903.25) doesn't move either way.
- The other fixes since v1 (next month's exports now load safely, and 5 test orders are no longer counted as revenue) don't change any figure below beyond rounding.

The short version is below. All of it comes out of the new model, and Daniel can trace every number back to rows in the exports.

**1. Net revenue retention by signup cohort.** For a typical signup cohort, the revenue it brings in falls to about **81% of its first month by month 3, 62% by month 6 and 41% by month 12 in CAD** (USD: 79%, 61%, 38%). That's pooled across all cohorts old enough to measure. The same thing measured today: customers who paid us in October 2025 brought in **39% (CAD) / 41% (USD)** of that revenue in October 2026. NRR is close to the share of customers we keep (about 40% at 12 months), so add-ons and the July price rise add very little on top. Almost all the story is how many customers stay. Revenue here means what customers paid for coffee and add-ons, after discounts and refunds, excluding tax, shipping and gift-card sales, counted in the month the box ships (your rule). The cohort tables by month and currency are in `output/mart_nrr_cohort.csv`. One caution for the board deck: the Mar to May 2026 promo tripled signups. Those cohorts paid two-thirds price at first, which makes their later months look better than they will really be.

**2. Explorer vs Single Origin.** The data doesn't support the theory. Customers who *start* on Explorer stay with Driftline about as long as those who start on Single Origin: **78% vs 76% still receiving boxes at 6 months, 62% vs 63% at 12 months**. That holds within each plan too (Monthly, 6-Month, 12-Month), and the gaps are within noise. What *is* true is that people leave the Explorer **box**: 69% of Explorer starters switch to another box, usually after their 2nd or 3rd delivery, and **48% move to Single Origin**. In Recharge, a switcher's subscription shows only their current box, so Explorer looks like it churns fast. That's probably where the impression came from. Explorer behaves like a tasting menu that feeds Single Origin. I would **not** steer new signups away from it on this evidence. If you want to test it, run a split of new signups for a quarter rather than switch everyone over.

**3. One place, re-runnable.** Each month, put the new exports in their own folder named by the pull date, for example `data/2026-12-01/`, keep the earlier folders, and run `python3 run.py`. Where a row appears in more than one pull, the latest pull wins. It handles overlapping files and re-pulled charges, and it ignores the incomplete current month. If two copies of the same order in one pull disagree, it stops and names the order.

**Daniel's September number.** His 27,903.25 CAD ties to the cent (card payments received minus refunds). Shipped revenue for September is **24,454.64 CAD**. The difference is explained line by line: tax 507.98, shipping 1,729.00, gift-card sales 1,250.00, test orders 84.00, and small timing items (boxes paid in one month but shipped in another, gifts spread over their boxes, refunds). USD is reported separately: 13,699.44 cash vs 9,243.17 shipped.

**Things I need from you or ops** (full list in `questions.md`):
- 16 Recharge charges in September (430.65) say "processed", but there is no Shopify order or payment for them. We should find out whether those boxes shipped and where the money went.
- The spring promo code (three boxes for two) appears on 458 orders after May, but 449 of them are spring signups finishing their 3 discounted boxes. Only 9 orders used it outside that, which may be a leak.
- Billing actually runs on the 8th, not the 1st.

Happy to walk through any of it.
