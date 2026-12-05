# tw-stock-demo PR #17 (v0.0.15 MA5 signal explanation) — blind Neon review and dispositions

**Date:** 2026-12-04
**PR:** https://github.com/wilddog64/tw-stock-demo/pull/17 (head `155c1d5`)
**Review:** `tsd-pr17-neon-review` (gemini-4-neon-high, on `155c1d5`, NEEDS FIXES). Brief: `docs/plans/review-tw-stock-demo-pr17.md`.
**Decision:** operator, 2026-12-04 — "Go with your recommendation" (option A: defer findings 1–4 and the nits to v0.0.16, merge v0.0.15 now)
**Basis:** every finding is test strength or SQL structure, not output. Neon's own Fraction recomputation and Claude's
independent Fraction implementation (27 panel 3 cases, 38 panel 5 cases, owner and grafana_ro) both found 0 mismatches.

| # | Finding | Disposition |
|---|---|---|
| 1 | Panel 3 contract test checks override ids, not values or `byName` matchers; table check omits `inst_flow`, `valuation`, `ticker`, `prometheus` | Deferred → v0.0.16 (`docs/plans/tw-stock-demo-v0.0.16-pr17-review-followups.md`) |
| 2 | Rounding CASE copied 18 times in panel 3 SQL; 3 branches never run; no case with (close, out_close) colliding while (ma5_prev, ma5) does not | Deferred → v0.0.16 (one `fmt` CTE + the missing hand case) |
| 3 | Panel 5 hand cases compared only as owner, not grafana_ro (spec M2) | Deferred → v0.0.16. Claude's verify dump compared owner and grafana_ro for all 38 panel 5 cases: identical |
| 4 | samples_* cases do not assert panel 5 rows 8–9 literally | Deferred → v0.0.16 |
| 5 | Nits: `_ma5_pair` uses context rounding (half-even); unreachable `totals.total<30`; duplicate `zero rows` case; duplicate `$` assert; ORDER BY key gap | Deferred → v0.0.16 (rounding mode fix included; rest optional) |
