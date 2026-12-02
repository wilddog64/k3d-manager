# tw-stock-demo PR #9 (v0.0.8) — blind Neon review findings

**Date:** 2026-12-01
**Reviewer:** Neon (`gemini-4-neon-medium`, agy), blind, read-only; dispatch `tsd-v008-pr9-review`, brief
[`docs/plans/review-tw-stock-demo-v0.0.8-pr9.md`](../plans/review-tw-stock-demo-v0.0.8-pr9.md). Report read from the agy
log (`tsd-v008-pr9-review.run/agy.log`), untrusted model output, every claim checked by Claude against `17e9243`.
**Verdict:** NEEDS FIXES (no blocker)
**Disposition:** operator, 2026-12-01 — "so we do (b) and fix P3 at v0.0.9?" (yes: test fixes before merge, #4 as a P3 for v0.0.9)

| # | Finding (Neon) | Severity | Disposition |
|---|---|---|---|
| 1 | `test_dashboard_sql_against_postgres` never runs the panel 8 / panel 9 SQL | should | fix in [`tw-stock-demo-v0.0.8a-review-fixes.md`](../plans/tw-stock-demo-v0.0.8a-review-fixes.md) |
| 2 | Reload test selects only `close, value`: dropping COALESCE on `volume` or `trades` alone passes (`tests/test_sql.py:59-60`) | should | fix in v0.0.8a |
| 3 | Panel 9 `up_value` red / `down_value` green overrides never asserted (`tests/test_assets.py:284-301`) | should | fix in v0.0.8a |
| 4 | `{"stat":"OK","data":null}` or one non-date row makes `parse_taiex_hist` / `parse_fmtqik` raise; `_index_month` logs and drops the whole month | should | P3 [`docs/tw-stock-demo/bugs/2026-12-01-tw-stock-demo-taiex-parser-drops-month-on-bad-row.md`](../tw-stock-demo/bugs/2026-12-01-tw-stock-demo-taiex-parser-drops-month-on-bad-row.md), triaged to v0.0.9 |
| 5 | `_dedupe_index` keeps the last duplicate even if it has no turnover | should | rejected: each month's MI_5MINS_HIST / FMTQIK answer holds only that month's dates (proven live 2026-12-01 for the v0.0.8 spec), so a date never arrives twice in one run; across runs `load.sql` COALESCE keeps turnover |
| 6 | Skip FMTQIK when MI_5MINS_HIST returned nothing | nit | deferred: saves one paced call per failed month, changes the pacing counts the tests pin |
| 7 | No case where MI_5MINS_HIST raises inside `daily()` | nit | fix in v0.0.8a |
| 8 | `date` / `Decimal` re-imported inside `test_taiex_hist_and_fmtqik` | nit | fix in v0.0.8a |
| 9 | Panels 8/9 indented differently; stray comma line | nit | deferred: the JSON is valid and `test_assets` loads it; no reformat (a full reformat would bury the diff) |

Finding 2 was hidden from Claude's verification because its mutant removed all three COALESCE calls at once
(`v008_mutants.py` "N3 COALESCE removed"); one mutant per guarded column would have shown it.
