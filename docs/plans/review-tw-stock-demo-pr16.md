# Blind PR review brief — tw-stock-demo PR #16 (v0.0.14 多空訊號 scorecard)

**Status:** review brief, 2026-12-04
**PR:** https://github.com/wilddog64/tw-stock-demo/pull/16 (`v0.0.14` @ `e736a48` → `main` @ `62cbd11`)
**Intent approved:** operator, 2026-12-04
**Intent approval words:** "approved" (parent spec `docs/plans/tw-stock-demo-v0.0.14-signal-scorecard.md` I1-I3, E1-E2); the PR review is the standard OOB blind Neon review
**Reviewer role:** blind, read-only. Change no files and post nothing to GitHub.

## Files

| File | Change |
|---|---|
| tw-stock-demo PR #16 diff (`gh pr diff 16 -R wilddog64/tw-stock-demo`); k3d-manager `docs/plans/tw-stock-demo-v0.0.14-signal-scorecard.md` | read only |

## Questions

1. Does the diff meet the spec (Change, What NOT to do, Acceptance)? Anything beyond it? Are share panels 1-4 and the
   main dashboard byte-identical to `main`?
2. Panel 5's `rawSql`, checked against the spec's Definitions:
   - Readiness per signal, the KD seed on row 9, the RSI seed on rows 2-15, and the Wilder smoothing after it.
   - Is RSV 50 when high = low? Is RSI 100 or 50 at `avg_loss = 0`?
   - `價量配合`: `count(value)` over exactly rows n-5..n-1, and today's null.
   - Hit-rate counting: the newest row is never counted, and an unchanged next close is a miss.
   - The 合計 counts, the baseline, `round()` behaviour and display strings, row order, and zero rows.
   - Any `float`, implicit integer division, or window frame that is off by one?
3. Would the query hit `statement_timeout = 30s` or run badly as `grafana_ro`? Does it read anything but `index_bar`?
4. Wording: does any visible text or the description read as a forecast or as advice? Is `預測` absent? Are 過去 and
   僅供參考 visible?
5. Tests:
   - Is the Python reference written from the definitions, or does it mirror the SQL's structure (and so share its mistakes)?
   - Does every hand case and fixture property in the spec have an assertion that can fail?
   - Is any existing assertion removed?
   - Name one plausible SQL bug that the tests would not catch, and show it.

## Output

A verdict (APPROVE / APPROVE WITH NITS / NEEDS FIXES / REJECT), then numbered findings: severity, file:line, the
problem and a concrete fix. No praise.
