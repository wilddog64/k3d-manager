# Blind PR review brief — tw-stock-demo PR #13 (v0.0.11 trading-day axis)

**Status:** review brief, 2026-12-03
**PR:** https://github.com/wilddog64/tw-stock-demo/pull/13 (`v0.0.11` @ `d434046` → `main` @ `7a86cda`)
**Intent approved:** operator, 2026-12-03
**Intent approval words:** "approved" (parent spec `docs/plans/tw-stock-demo-v0.0.11-trading-day-axis.md` I1-I6, E1-E6); the PR review is the standard OOB blind Neon review
**Reviewer role:** blind, read-only; change no files, post nothing to GitHub

## Files

| File | Change |
|---|---|
| tw-stock-demo PR #13 diff (`gh pr diff 13 -R wilddog64/tw-stock-demo`); k3d-manager `docs/plans/tw-stock-demo-v0.0.11-child-b-trading-day-panels.md` | read only |

## Questions

1. Does the diff meet the child B spec (Changes B1-B4, What NOT to do, Acceptance M2-M7, N1-N3, N5)? Anything beyond it?
2. `dashboards/echarts/kline.js` and `bars.js`: correctness of the category axis, markers (ties, nulls), formats, label
   logic at year boundaries, empty frames; any banned API or HTML built from data?
3. SQL: outer `$__timeFilter`, qualified `ORDER BY`, the MA `n >= k` guard; tests in `tests/test_sql.py` sound?
4. Tests: any assert removed without a replacement; any test that cannot fail?

## Output

Verdict (APPROVE / APPROVE WITH NITS / NEEDS FIXES / REJECT), then numbered findings: severity, file:line, problem,
concrete fix. No praise.
