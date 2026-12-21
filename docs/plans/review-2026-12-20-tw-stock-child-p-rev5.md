# Neon review brief: child P rev 5, tables that follow the live price

**Status:** review brief, 2026-12-20
**Repo / branch:** `k3d-manager`, `k3d-manager-v1.52.0`, read only
**Intent approval words:** "next review just go to fable/neo and send intents back to me. this does not need to ask approval" (operator, 2026-12-15, standing rule for reviews)
**Intent approved:** operator, 2026-12-15

Review `docs/plans/tw-stock-demo-v0.0.21-child-p-live-page-turnover-and-tables.md` (rev 5) blind, as a spec reviewer. The code is in `/Users/cliang/src/gitrepo/personal/tw-stock-demo`, branch `v0.0.21`; the exact new script and queries are in its `docs/plans/v0.0.21-child-p/`. Read only. Do not start containers or a full test run.

Check, with file:line evidence:

1. The live part of `queries.json` (panels 3 to 6), against `sql/schema.sql` and `sql/index_live.sql`: is every live reading the one the view would give for that day at the close? Then the saved script and queries as a whole: defects, wrong results for a past day (any use of later prices), a day that is not a trading day, an empty range, a year boundary, a live row for today, the connected-but-lost status, a junk or hostile `var-day`.
2. "Existing tests that change": is any other existing test broken by this plan?
3. Every `must_not` and every mutant: does the named test go red?
4. Is the one allowed `locationService` form tight enough?
5. Anything a worker would have to guess.

## Files

- `docs/plans/tw-stock-demo-v0.0.21-child-p-live-page-turnover-and-tables.md`

## Answer

Answer with **Verdict: READY**, **READY WITH FIXES** or **NOT READY**, then blocking and non-blocking findings, each with a fix.
