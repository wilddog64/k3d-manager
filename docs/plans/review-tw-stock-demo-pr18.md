# Blind PR review brief — tw-stock-demo PR #18 (v0.0.16 PR #17 follow-ups, panel 5 phone layout)

**Status:** review brief, 2026-12-04
**PR:** https://github.com/wilddog64/tw-stock-demo/pull/18 (`v0.0.16` @ `2424c03` → `main` @ `1016f1e`)
**Intent approved:** operator, 2026-12-04
**Intent approval words:** "Approved" (parent spec `docs/plans/tw-stock-demo-v0.0.16-pr17-review-followups.md` E1-E2); the PR review is the standard OOB blind Neon review
**Reviewer role:** blind, read-only. Change no files and post nothing to GitHub.

## Files

| File | Change |
|---|---|
| tw-stock-demo PR #18 diff (`gh pr diff 18 -R wilddog64/tw-stock-demo`); k3d-manager `docs/plans/tw-stock-demo-v0.0.16-pr17-review-followups.md`; `docs/issues/2026-12-04-tw-stock-demo-pr17-neon-review.md` | read only |

## Questions

1. Does the diff meet the spec (Change, What NOT to do, Acceptance)? Anything beyond it, or anything dropped? No 預測,
   買 or 賣, no template variable or `$__timeFilter` in panels 3-5, panels 1-2 and 4 unchanged.
2. Panel 3 SQL: is the new `fmt` CTE output identical to the v0.0.15 query for every input (each pair's tiers decided
   only by that pair, the 2-tier (close, out_close) pair, the `=` and 持平 branches, n < 6, zero rows)? Does `fmt` read
   `FROM vals`? Is removing the `totals.total<30` branch safe?
3. Panel 5: are only the 合計 and 整理 rate prefixes removed, with every percentage, count, `樣本不足 (n=…)` cell and the
   six signal rows unchanged? Is `ORDER BY sort_key` giving the same nine-row order? Do `minWidth 50`, `wrapText` and
   h 18 fit 9 rows × 4 columns at 402 px without sideways or inner scroll (Grafana 12.4.15 TableNG)? Is the new
   description accurate for signal, 合計 and 整理 rows?
4. Tests: can any new or changed test not fail? Is any old assertion removed without a replacement? Do the three new
   rounding hand cases each isolate the pair they claim? Does `compare_scorecard` really compare `grafana_ro` on every
   case, including the 29→30 boundary loops?

## Output

A verdict (APPROVE / APPROVE WITH NITS / NEEDS FIXES / REJECT), then numbered findings: severity, file:line, the
problem and a concrete fix. No praise.
