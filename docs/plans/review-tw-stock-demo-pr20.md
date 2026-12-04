# Blind PR review brief — tw-stock-demo PR #20 (v0.0.18 均線趨勢 tile back to h 3)

**Status:** review brief, 2026-12-04
**PR:** https://github.com/wilddog64/tw-stock-demo/pull/20 (`v0.0.18` @ `5501d78` → `main` @ `bd631a0`)
**Intent approved:** operator, 2026-12-04
**Intent approval words:** "approved" (spec `docs/plans/tw-stock-demo-v0.0.18-trend-tile-height.md` E1-E2); the PR review is the standard OOB blind Neon review
**Reviewer role:** blind, read-only. Change no files and post nothing to GitHub.

## Files

| File | Change |
|---|---|
| tw-stock-demo PR #20 diff (`gh pr diff 20 -R wilddog64/tw-stock-demo`); tw-stock-demo checkout `/Users/cliang/src/gitrepo/personal/tw-stock-demo` (`git show 5501d78:<path>`, `git show bd631a0:<path>`); k3d-manager `docs/plans/tw-stock-demo-v0.0.18-trend-tile-height.md` | read only |

## Questions

1. Does the diff meet the spec (Change §1-§3, What NOT to do, Acceptance)? Anything beyond it or dropped? No other
   panel, gridPos, option, query or title on either dashboard changed.
2. Layout: with panel 11 at `{x 8, y 34, w 16, h 3}`, do both dashboards' gridPos stay disjoint, and does nothing
   overlap or leave panel 10 (`y 41`) misplaced?
3. Tests: can either changed assert not fail? Is any assertion removed or weakened?

## Output

A verdict (APPROVE / APPROVE WITH NITS / NEEDS FIXES / REJECT), then numbered findings: severity, file:line, the
problem and a concrete fix. No praise.
