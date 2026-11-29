# Forestack Take-Home Case: Analytics Engineer

## Overview

This is a 3-hour take-home exercise. You are handed the first version of a client's data model. An AI agent built it in about ten minutes from the client's request. It runs, its tests pass, and it ties to the one figure finance gave us.

Your job is to review it, fix what matters, and get it ready for next month's export. Then you walk our team through it on a call.

There is more to do here than fits in 3 hours. That is on purpose. Decide what matters most to the client's numbers, do that well, and tell us what you left and why.

Use AI tools throughout, including to review the AI's work. That is how we work at Forestack. We want to see what you decide to trust.

The company, the people and the data in this case are fictional. The problems are the kind we meet on real client work.

## The scenario

Driftline Coffee sells coffee by subscription, direct to consumers in Canada and the US. It runs its store on Shopify and its subscriptions and recurring billing on Recharge. It has about 3,000 customers on record and no data team.

Driftline has hired Forestack to build its data foundation. Maya, the founder, sent this at the start of the engagement:

> Hi,
>
> Thanks for taking this on. I need two things for my board update in two weeks, and one thing that matters more than both.
>
> First, net revenue retention by signup cohort. Our investors keep asking for it and I have never had a number I trust. For what it's worth, I count revenue in the month a box ships.
>
> Second, a theory I'd like tested. I think customers on the Explorer box leave faster than customers on Single Origin. If that's true, I'll steer new signups to Single Origin and rethink Explorer.
>
> Third, we will keep coming back with new questions. I don't want something that only answers these two. I want the numbers to come from one place, and I want to be able to ask again next month when the new exports come in.
>
> I've copied Daniel, who runs finance. He will want to check the revenue side against his books.
>
> Maya

Daniel replied the same day:

> Thanks Maya. One note for whoever builds this: on my side, revenue is booked when the payment comes in. For September I have 27,903.25 CAD. If your numbers don't tie to mine, I need to understand why.
>
> Daniel

A few things Driftline's operations lead told us on the kickoff call:

- Driftline sells three plans: Monthly, 6-Month and 12-Month. The 6- and 12-Month plans are a commitment at a lower price per delivery. Customers are still charged per delivery.
- Customers pick a box: Explorer (a rotating selection, launched in March 2025), Single Origin, House Blend, Espresso Roast or Swiss Water Decaf.
- Billing runs on the 1st of each month.
- Customers can skip a delivery, or change how often they receive one.
- Prices went up on 1 July 2026.
- The spring promo ran from March to May 2026: three deliveries for the price of two.
- When a card payment fails, Recharge retries it over the following days.
- Gift subscriptions cover 3 or 6 months and are paid once, upfront, by the buyer. The recipient's deliveries show as $0 orders.
- The shop also sells one-off items: extra bags, mugs, brew kits and gift cards.
- US customers pay in USD. Report CAD and USD separately.
- Driftline will send a fresh pull of the same exports at the start of each month.

## What you are given

Everything is in the folder `driftline_model_v1/`.

| Path | What it is |
| --- | --- |
| `run.py`, `sql/` | The model: staging, core and mart layers in DuckDB SQL. `python3 run.py` builds it from the raw files |
| `tests/` | Its tests. `python3 -m pytest -q tests` |
| `docs/design.md` | Its design doc |
| `note_to_maya.md` | The note it drafted for Maya, with its answers |
| `questions.md` | The questions and assumptions it logged |
| `ai_trail.md` | How the AI agent built it |
| `data/` | Driftline's raw exports, pulled on 3 November 2026: 12 CSV files from Shopify and Recharge, plus a README from the operations lead |

It needs Python with `duckdb`, `pandas` and `pytest`. You are free to keep its stack or move it to another one.

Nobody has cleaned or documented the raw files, and nobody at Forestack has reviewed the model. The files contain customer names, emails and addresses. Keep them to this exercise.

## What we need from you

This model is about to become the client's source of truth. Before it does:

- Maya will take its answers to her board.
- Daniel will check its revenue against his books, every month.
- Next month's export has to load without anyone rebuilding the model by hand, and without last month's numbers moving unless something really changed.
- Other engineers will build on it after you.

In the call we will give you next month's export and a new question, and run them through your model.

## What to deliver

1. **A review, 2 pages at most.** What is wrong, most serious first. For each finding: the evidence (rows, counts, amounts), what it does to the client's numbers, and whether you fixed it. Also say what you checked and found to be right.
2. **The updated model.** It runs with one command, and it loads a later pull. Include the exact command for that.
3. **Tests** for what you fixed.
4. **An updated note to Maya,** if any of her answers change. Say what changed and why.
5. **Your AI trail.** The prompts or chat log, and a few lines on where you checked or overrode the AI.

## Ground rules

- 3 hours. Stop there, and say what you left and why.
- AI tools are allowed and expected.
- You can email Maya, Daniel or the operations lead with questions. Don't wait on an answer: state your assumption and keep moving.
- Do not send the raw data back with your submission.

## What we look for

- Findings that change the client's numbers or decisions, ahead of style and tidiness.
- Evidence for each finding, traced to rows in the exports.
- A model that takes the next export safely.
- Judgment about what to fix now, what to leave, and what to ask the client.
- Changes you can explain and defend.

## The call

60 minutes with our team: a 10-minute walkthrough, 15 minutes of questions, 25 minutes of live work on your model, and 10 minutes for your questions.
