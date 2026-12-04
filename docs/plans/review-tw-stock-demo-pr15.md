# Blind PR review brief — tw-stock-demo PR #15 (v0.0.13 volume in 張, even y-axis steps)

**Status:** review brief, 2026-12-04
**PR:** https://github.com/wilddog64/tw-stock-demo/pull/15 (`v0.0.13` @ `9eaa622` → `main` @ `0d19a7c`)
**Intent approved:** operator, 2026-12-04
**Intent approval words:** "approved" (parent spec `docs/plans/tw-stock-demo-v0.0.13-volume-axis-readability.md` I1-I3, E1-E2); the PR review is the standard OOB blind Neon review
**Reviewer role:** blind, read-only. Change no files and post nothing to GitHub.

## Files

| File | Change |
|---|---|
| tw-stock-demo PR #15 diff (`gh pr diff 15 -R wilddog64/tw-stock-demo`); k3d-manager `docs/plans/tw-stock-demo-v0.0.13-volume-axis-readability.md` | read only |

## Questions

1. Does the diff meet the spec (Change, What NOT to do, Acceptance)? Anything beyond it? The PR also carries
   `docs/future-broker-integration.md` and a README row, a docs-only commit on the release branch. Check that the doc
   names no person, broker or account, and makes no claim that reads as investment advice.
2. `dashboards/echarts/bars.js`:
   - Are `axisStep` and `dataMax` right for nulls, non-numeric strings, a single row and very large values?
   - Can `max` ever end below `dataMax`, or off the `interval` grid?
   - Is anything else in the option object changed?
3. Are the three bar panels' `getOption` copies identical to `bars.js`? Do the panel 7 SQL, its title and every
   `gridPos` match the spec, with no overlap on either dashboard?
4. Tests:
   - Is any assert removed without a replacement, or is any test unable to fail?
   - Does `tests/fixtures/bars_prechange.json` really come from the pre-change script? Check it against `0d19a7c`'s
     `bars.js` through the harness in `tests/test_echarts_scripts.py`.

## Output

A verdict (APPROVE / APPROVE WITH NITS / NEEDS FIXES / REJECT), then numbered findings: severity, file:line, the
problem and a concrete fix. No praise.
