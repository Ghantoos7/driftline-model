# AI trail

This first version was built by an AI coding agent (Claude), working in a shell on DuckDB, given only the brief and the data. There was no separate chat assistant. The "prompts" were the agent's own exploratory queries. In order, here is what happened, and where a first answer was checked and overridden.

1. **Profiled before building.** Row counts, distinct keys and min/max dates per file, then file-vs-file overlaps. Found the three overlapping charge pulls (850 rows shared between the two 3 Nov parts, the 15 Oct pull fully contained, 20 charges with changed status/refunds) and 144 orders exported in both `orders_export_3` and `_4`.
2. **Tied Daniel's number first.** I tried the cuts in order: CAD successful sales in local month = 28,470.33, minus refunds 567.08 = **27,903.25**, an exact tie. A UTC cut gives 28,503.98, so the rule is the shop-local month. The model's month logic was set from this.
3. **Override: order line grain.** The first build had 23,274 lines, one per order. I had keyed the dedup on `Id`, but Shopify puts `Id` on the first line only. Caught by checking `count(lines)` against the raw file count (26,429 rows minus 164 duplicates). Re-keyed on `Name`, which gives 26,265 lines, and added the "line_net sums to Subtotal" test.
4. **Override: box from Recharge.** My first instinct was to compare boxes on `subscriptions.variant_title`. That showed Explorer subscriptions averaging 3.4 months vs 8.4 for Single Origin, which looks like it confirms Maya's theory. Before trusting it I checked box history in Shopify order lines: 749 customers shipped 2+ boxes, mostly Explorer → Single Origin. Recharge only holds the *current* box, so the naive view is survivorship bias. I switched to first-box-shipped (intent to treat) and added `mart_box_switching`.
5. **Checked "billing on the 1st"** against `scheduled_at`: it's the 8th. Kept as a question, not a fix.
6. **Checked the promo window** against the discount codes: the code is used outside March to May. Flagged.
7. **Cross-checked the two systems.** 100% of Recharge charges with an order id match the Shopify order total. The 167 charges without an order became an exception mart instead of being silently dropped.
8. **Commitment / Monthly Roast lines had no box.** These come from old product names (2,217 lines). Backfilled from the customer's Recharge subscription on the same plan, which leaves 141 unknown (0.7%). This is a heuristic, and labelled as one (`box_source`).
9. **Significance sanity check on Explorer vs Single Origin at 6 months:** 78.3% (n=595) vs 75.9% (n=423). The difference is about 2.4pp with a standard error of about 2.7pp, so it isn't significant. That's why the note says "within noise" rather than "Explorer is better".

Not verified: the double `SPRING3FOR2, SPRING3FOR2` code (whether the discount was actually applied twice), and Recharge's timezone (its timestamps are naive and not used for month cuts).
