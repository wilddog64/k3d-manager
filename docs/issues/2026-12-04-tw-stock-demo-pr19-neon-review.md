# tw-stock-demo PR #19 — blind Neon review dispositions

**Date:** 2026-12-04
**PR:** https://github.com/wilddog64/tw-stock-demo/pull/19 (`v0.0.17` @ `0795ab37`)
**Reviewer:** Neon (`gemini-4-neon-high`, `tsd-pr19-neon-review`, `--role review --parent tsd-v0017-phone-tables`)
**Verdict:** NEEDS FIXES — 1 medium, 2 nits; layout, SQL ordering and year-crossing placement confirmed correct

| # | Severity | Finding | Claude check | Disposition |
|---|---|---|---|---|
| 1 | Medium | Spec §6 required an exact `options` assert for main panel 10; only TAIEX panel 4's exists (`tests/test_assets.py:390`), so `showHeader: false` or extra keys pass | Confirmed: no `table["options"]` assert in `test_dashboard_v009_trend` | Fix in child A |
| 2 | Nit | Phone-fit test builds `by_name` from non-`byName` overrides; accepts JSON `true` for `frozenColumns.left` and the first width | Confirmed (`:404`, `:416-418`) | Fix in child A |
| 3 | Nit | `docs/data-model.md:81` dropped "with MA5 readings" | Confirmed | Fix in child A |

Child A: `docs/plans/tw-stock-demo-v0.0.17-child-a-pr19-test-contracts.md` — all three fixed in `040b1f47` (landed, offline_tested).

**Process note:** finding 1 is a spec item the worker dropped. Claude's verify ran a structural diff of the dashboards
and the mutant harness, but did not check each §6 test bullet against the test diff — the same class of miss as PR #18's
`FROM index_bar` assert. Next verify: tick every Change bullet against the diff, not only the dashboards.
