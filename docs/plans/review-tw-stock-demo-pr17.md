# Blind PR review brief — tw-stock-demo PR #17 (v0.0.15 MA5 signal explanation)

**Status:** review brief, 2026-12-04
**PR:** https://github.com/wilddog64/tw-stock-demo/pull/17 (`v0.0.15` @ `155c1d5` → `main` @ `0f22a5e`)
**Intent approved:** operator, 2026-12-04
**Intent approval words:** "approved" (parent spec `docs/plans/tw-stock-demo-v0.0.15-signal-explanation.md` E1-E2); the PR review is the standard OOB blind Neon review
**Reviewer role:** blind, read-only. Change no files and post nothing to GitHub.

## Files

| File | Change |
|---|---|
| tw-stock-demo PR #17 diff (`gh pr diff 17 -R wilddog64/tw-stock-demo`); k3d-manager `docs/plans/tw-stock-demo-v0.0.15-signal-explanation.md` | read only |

## Questions

1. Does the diff meet the spec (Change, What NOT to do, Acceptance)? Anything beyond it? No 預測, 買 or 賣, no
   wording that reads as a forecast or advice, no template variable or `$__timeFilter` in panels 3-5.
2. Panel 3 SQL (`dashboards/tw-stock-taiex.json`):
   - Are `ma5_prev`, `out_close` (5 trading days back), `out_date` and the five-case classification right, including flat
     MA5 and price equal to MA5?
   - Is the newest row ever counted in 過去? Is an unchanged next close ever counted as up?
   - Are the rounding pairs (close, ma5), (ma5_prev, ma5) and (close, out_close) each independent, with the 3-decimal tier
     only on pairs containing ma5? Does `to_char` rounding match the spec?
   - For n < 6 and zero rows, are there still exactly 5 rows?
3. Panel 5: do the two 整理 rows use the same definition as panel 3's 過去, hide percentages under 30 days, and leave rows
   1-7 and the 合計 count unchanged? Is the ORDER BY over the wrapped UNION stable?
4. Panel 3 table options: is `showHeader: false`, `wrapText` and the colour mapping as specified? Will five wrapped
   lines fit at 402 px wide in h 11 without inner scrolling?
5. Tests: can any new test not fail? Is the Decimal reference written from the definitions or copied from the SQL? Is
   any old assertion removed without a replacement? Is a rounding sub-case missing for any pair?

## Output

A verdict (APPROVE / APPROVE WITH NITS / NEEDS FIXES / REJECT), then numbered findings: severity, file:line, the
problem and a concrete fix. No praise.
