# tw-stock-demo PR #18 (v0.0.16 PR #17 follow-ups, panel 5 phone layout) — blind Neon review and dispositions

**Date:** 2026-12-04
**PR:** https://github.com/wilddog64/tw-stock-demo/pull/18 (reviewed head `2424c03`; fixed head `66a4415`)
**Review:** `tsd-pr18-neon-review` (gemini-4-neon-high, on `2424c03`, NEEDS FIXES). Brief: `docs/plans/review-tw-stock-demo-pr18.md`.
**Basis:** all four findings are test assertions; Neon confirmed the dashboard, the panel 3 SQL equivalence and the
402 px layout budget. Claude checked each finding against `2424c03`: all four confirmed as written.

| # | Finding | Disposition |
|---|---|---|
| 1 | Panel 3 contract: `"FROM index_bar" in sql` dropped without replacement (a regression Claude's verify missed); no override or property counts, so an extra property or a third override passes | Fixed in child A `66a4415` (`docs/plans/tw-stock-demo-v0.0.16-child-a-pr18-test-contracts.md`): source assert restored, exactly 2 overrides, exact `item` list, 4 `text` properties. Mutants red under `66a4415`, green under `2424c03` |
| 2 | Panel 5 contract: no override count, duplicates hidden by the dict keyed by column (a duplicate `bull_rate` with `custom.width 150` would bring the phone scroll back and pass) | Fixed in child A: exactly 4 overrides, no duplicate property id; redundant `>=` removed. Mutants as above |
| 3 | Nit: `round_rebound_three_decimals` property asserts miss `c > ma` and (close, out_close) not colliding | Fixed in child A |
| 4 | Nit: `compare_scorecard` failure message omits the `grafana_ro` output | Fixed in child A |

**Process note:** finding 1.1 slipped past Claude's verify because the review compared the diff with the spec's
additions, not each rewritten assertion with what it replaced. Child A's verify listed every removed line with its
replacement.
