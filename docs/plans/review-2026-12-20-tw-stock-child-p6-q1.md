# Neon review brief: live turnover (child Q rev 1) and the live page (child P rev 6)

**Status:** review brief, 2026-12-20
**Repo / branch:** `k3d-manager`, `k3d-manager-v1.52.0`, read only
**Intent approval words:** "next review just go to fable/neo and send intents back to me. this does not need to ask approval" (operator, 2026-12-15, standing rule for reviews)
**Intent approved:** operator, 2026-12-15

Review the two specs in "Files" blind, as a spec reviewer. The code is in `/Users/cliang/src/gitrepo/personal/tw-stock-demo`, branch `v0.0.21`; the exact new script, queries and two recorded exchange answers are in its `docs/plans/v0.0.21-child-p/`. Read only. No containers, no full test run, no request to the exchange.

Check, with file:line evidence:

1. Child Q: can a worker build it as written? Can a turnover fault, a slow answer or a bad file touch the live price, the loader's failure count or the restart behaviour? Is any reader or writer of the changed files missing?
2. Child P, what changed since rev 5: the turnover columns and 價量配合 in `queries.json`, the two grids in `kline-live.js`, sizes at 400 px and at a small height, and every existing test in `tests/` that reads `xAxis`, `yAxis`, `grid`, `media` or the number of series.
3. The rev 5 findings (`docs/reviews/2026-12-20-tw-stock-child-p-rev5-neon.md`): is each one solved?
4. Every `must_not` and every mutant in both specs: does the named test go red?
5. Anything a worker would have to guess, and any contradiction inside either spec.

## Files

- `docs/plans/tw-stock-demo-v0.0.21-child-q-live-turnover.md`
- `docs/plans/tw-stock-demo-v0.0.21-child-p-live-page-turnover-and-tables.md`

## Answer

For each spec: **Verdict: READY**, **READY WITH FIXES** or **NOT READY**, then blocking and non-blocking findings, each with a fix.
