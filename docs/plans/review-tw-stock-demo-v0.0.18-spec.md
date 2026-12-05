# Blind spec review brief — tw-stock-demo v0.0.18 (均線趨勢 tile height)

**Status:** REVIEW BRIEF — 2026-12-04 · reviewer: Neon (blind; low risk, Neon alone)
**Repo / branch:** k3d-manager `k3d-manager-v1.48.0` (spec), tw-stock-demo `main` @ `bd631a04` (code), read only
**Intent approved:** operator, 2026-12-04
**Intent approval words:** "do A" (go-ahead for the fix; the spec's E1/E2 intents go to the operator after this review)
**Role:** review — change no files, make no network request; your last message is the review.

## Files

| File | Change |
|---|---|
| `docs/plans/tw-stock-demo-v0.0.18-trend-tile-height.md`; `docs/tw-stock-demo/bugs/2026-12-04-tw-stock-demo-trend-tile-stretched-into-red-block.md`; tw-stock-demo `dashboards/tw-stock-demo.json`, `tests/test_assets.py` at `bd631a04` (`git -C /Users/cliang/src/gitrepo/personal/tw-stock-demo show bd631a04:<path>`) | read only |

## Questions

0. From the bug doc alone: what priority (P0–P3), in one line?
1. Does h 3 keep every main-dashboard panel disjoint, and is the claim that panel 10 stays at y 41 (no float-up) right?
2. Are Files and Contract readers complete (every reader of panel 11's gridPos)? Will N1 go red on `bd631a04`?
3. Anything else in the v0.0.17 layout with the same problem (a stat or colored panel stretched by v0.0.17)?

## Output

Answer 0 first, then a verdict (APPROVE / APPROVE WITH NITS / NEEDS FIXES / REJECT) and numbered findings: severity,
file:line, problem, concrete fix. No praise.
