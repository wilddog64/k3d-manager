# Blind spec review brief — tw-stock-demo v0.0.20 (TPEx/OTC valuation and institutional flows)

**Status:** REVIEW BRIEF — 2026-12-06 · reviewer: Neon (blind; low-medium risk)
**Repo / branch:** k3d-manager `k3d-manager-v1.49.0` (the spec), tw-stock-demo `v0.0.20` @ `6942cde` (the code), read only
**Intent approved:** operator, 2026-12-06
**Intent approval words:** "yes, please start writing v0.0.20 spec" (writing includes the standard blind spec review; the spec's own intents are approved separately)
**Role:** review — change no files, make no network request; your last message is the review.

## Files

| File | Change |
|---|---|
| `docs/plans/tw-stock-demo-v0.0.20-tpex-otc-coverage.md` (the spec under review, k3d-manager); in tw-stock-demo @ 6942cde (read via `git -C ~/src/gitrepo/personal/tw-stock-demo show 6942cde:<path>`): stockdemo/export.py, stockdemo/parse.py, sql/load.sql, dashboards/tw-stock-demo.json, tests/test_export.py, tests/test_parse.py, tests/fixtures/tpex_peratio_analysis_20261204.json, tests/fixtures/tpex_3insti_daily_trading_20261204.json, docs/; `docs/process/rules.md` (Acceptance block) | read only |

## Questions

Review `docs/plans/tw-stock-demo-v0.0.20-tpex-otc-coverage.md` against tw-stock-demo at `6942cde` (`stockdemo/`, `tests/`,
`sql/load.sql`, `dashboards/`, `docs/`, `tests/fixtures/tpex_*`). You have not seen the author's reasoning.
1. Do the fixtures support every number in M1 (6488 on 2026-12-04), and the flows mapping (foreign incl. mainland + foreign dealers, trust, dealers, total)?
2. Is "rows keep their own Date; an early run only misses a day" true given `sql/load.sql` and the dashboards' queries?
   Could a stale TPEx row mislead any panel, for example the valuation panel's `DISTINCT ON (v.code)` latest row?
3. Is each `must_not` provable red on `6942cde` or by its named mutant? Is any untestable as written?
4. Contract readers: grep for other readers of `urls()`, `valuation.csv`, `flows.csv`, `parse_*`, and the test `fake` URL maps. Is anything missing?
5. Does the existing `test_daily_headers_and_degrade` stay green unchanged (its `fake` raises for unknown URLs)?
6. Anything in What NOT to do or Files that is missing or contradicts the Change.

## Output

A verdict (APPROVE / APPROVE WITH NITS / NEEDS FIXES / REJECT), then numbered findings: severity, file:line, problem, concrete fix. No praise.
