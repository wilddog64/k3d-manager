# Blind PR review brief — tw-stock-demo PR #19 (v0.0.17 tables that work on a phone, KD row)

**Status:** review brief, 2026-12-04
**PR:** https://github.com/wilddog64/tw-stock-demo/pull/19 (`v0.0.17` @ `0795ab3` → `main` @ `dc2bbfc`)
**Intent approved:** operator, 2026-12-04
**Intent approval words:** "Approved" (spec `docs/plans/tw-stock-demo-v0.0.17-phone-width-tables.md` E1-E2); the PR review is the standard OOB blind Neon review
**Reviewer role:** blind, read-only. Change no files and post nothing to GitHub.

## Files

| File | Change |
|---|---|
| tw-stock-demo PR #19 diff (`gh pr diff 19 -R wilddog64/tw-stock-demo`); tw-stock-demo checkout `/Users/cliang/src/gitrepo/personal/tw-stock-demo` (`git show 0795ab3:<path>`, `git show dc2bbfc:<path>`); k3d-manager `docs/plans/tw-stock-demo-v0.0.17-phone-width-tables.md` | read only |

## Questions

1. Does the diff meet the spec (Change §1-§7, What NOT to do, Acceptance)? Anything beyond it or dropped? No other
   panel, query, title, description, mapping or panel id changed; no `options` on Valuation; chart queries keep
   `YYYY-MM-DD`.
2. SQL: does every ORDER BY that touches the date name the table column (panel 4 `s.trade_date`, Valuation
   `v.trade_date`)? Do the three queries return the same rows and values as `dc2bbfc` apart from the MM/DD text?
3. Layout: recompute, from the spec's Context (Grafana 12.4.15 `computeColWidths`, text space = width − 13 / − 14,
   letter-spacing 0.15 px, live heights 34 / 36 / 56), whether any column still clips at 402 px, whether any table
   still scrolls vertically, and whether both dashboards' gridPos stay disjoint. Does the KD label change make the
   KD row's rate the measured cell?
4. Tests: can any new or changed test not fail? Does `test_tables_fit_phone_or_freeze_first_column` mirror
   `computeColWidths` and fail on a missing column, a reordered override list, or a `custom.minWidth` in place of the
   fixed Valuation width? Do the year-crossing reads (panel 4 and the extra 2317 valuation row) run before
   `replace_scorecard_rows` deletes the TAIEX rows? Is any old assertion removed without a replacement?

## Output

A verdict (APPROVE / APPROVE WITH NITS / NEEDS FIXES / REJECT), then numbered findings: severity, file:line, the
problem and a concrete fix. No praise.
