# AI trail

**Time:** started 15:03, stopped 18:00. 15:03 to 15:20 was lost to a tool hang.

## Review (this submission)

I reviewed the model with Claude (Claude Code, in VS Code). Claude ran the queries and wrote the code. I decided what to look at, what counted as a bug, what to fix and what to leave. The full chat log is the record; the prompts below are summarised in order.

I also used a separate Claude chat as a coach: how to approach the exercise, and plain-language explanations of NRR, cohorts and each bug. It never saw the repo and wrote none of the code.

**How I worked**
1. **Read only first.** I asked Claude to read the brief and every file without changing anything, then explain the model from zero, one layer at a time, following one real order (#11054) from its raw rows to the marts. When it started installing packages and building the model (in a scratch folder outside the repo), I asked for a virtual env, then told it to write nothing until I said so.
2. **Evidence for every claim.** Whenever an answer said something could happen, I asked for the rows. Several claims shrank or disappeared under that (listed below).
3. **Bugs vs definitions.** I had the findings split into bugs (the code does something different from the brief or design doc, or breaks on next month's pull) and definitions the client has to decide. That split is `FINDINGS.md` and `questions.md`.
4. **Test first.** For each fix: write the test, run it and watch it fail on the old code, fix, run the full suite, compare every mart with the previous build, then commit. Done for bugs 1, 2 (with 6) and 3. For bug 2 Claude offered two designs, one folder per pull or "replace only and fail loudly"; I chose one folder per pull.
5. **Client data.** My first commit included the raw exports by mistake. Before anything was pushed, I had Claude remove `data/` from the history and add a `.gitignore`.
6. **What I fixed and what I left.** I fixed four bugs: the two that break the next pull (1, and 2 with 6), the one that puts wrong numbers in today's answers (3), and the status label (5, with a proxy). Bugs 4, 7 and 8 are in `REVIEW.md`, with the reason each was left. The 14 client definitions are in `questions.md`, with my assumption for each.

**Where Claude was wrong or corrected itself**
- **The bridge residual test.** It first said the test proves almost nothing because `other` is 0 by construction. When I asked why the tests pass, it corrected itself: duplicated *sales* do break the residual, duplicated *refunds* don't, and the real gap is that `run.py` runs no checks at all.
- **The 4-of-5 test.** Its first bug 3 test passed for 4 of the 5 leaked orders. Some real emails carry up to 3 test subscriptions, so "any flagged order on this email" was already true. It tightened the test to each subscription's own order, and it then failed with exactly 5 missed.
- **78% vs 92%.** The v1 notes say 78% of billing runs on the 8th; the data says 92% of recurring charges. The same checks found that 4,530 should be 4,600.31, and that the duplicate orders sit at three file boundaries, not one.
- **The test-order leak.** It first said 6 orders, and that Recharge runs "3h55m after" Shopify. A recount gave 5, and the real cause is that Recharge records UTC.
- **The promo effect.** It first said the Mar–May cohorts' NRR reads 10–18% high; recomputed from month-0 revenue per customer it is roughly 12–19%.
- **Overstated risks.** Its first list called the box fill-in and the Shopify order dedup risks today. The data showed 1 ambiguous line out of 2,085 and 0 differing duplicate copies, so both became negligible or "next pull only".
- **A fix that didn't run.** Its first bug 2 fix failed, because DuckDB won't use a macro that can raise an error inside a window `ORDER BY`. It moved the pull date into a column first.
- **"No number moved."** After bug 2, five mart files differed from v1. It checked them numerically (at most 3e-11), then rebuilt twice and found the noise happens run to run. That became bug 7.
- **Scope.** While fixing bug 3 it found the same clock bug in the box fill-in (bug 8), measured it (138 lines, 2 customers in the Explorer window), and left it for me to decide instead of widening the fix. It also added a loud error for files outside a dated folder, which I hadn't asked for; I kept it.

**Where Claude corrected me**
- I read "unfulfilled" as "not paid". It means not shipped: 79 of the 80 such orders are paid.
- I assumed add-ons and separate orders were left out of NRR. They are in; they are only left out of the box and retention logic.
- I thought the four order files could disagree with each other today. They are one pull split into parts, and their copies are identical; the problem only appears across pulls.
- I suggested picking the newest copy by ship date. Refunds and cancellations change a row without changing its ship date, so the pull date is used instead.

## v1 build (as received)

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
