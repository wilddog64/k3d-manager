# tw-stock-demo K-line: the 最低 label overlaps the X-axis date labels

**Status:** OPEN — captured, not triaged
**Priority:** P3 (proposed; Neon classifies)
**Introduced by:** tw-stock-demo v0.0.11 (`602195b` label below the arrow; `970197b` headroom did not cover it)
**Should have been caught by:** live check
**Introducing change reviewed:** yes (Neon)
**Waiting on:** operator decision — since 2026-12-03
**Prior art:** not run

## What happened

Live E5 check, 2026-12-03 10:02 PST, Playwright from m4 on the friend's public share (hub `deploy/hub` 19e6948a,
tw-stock-demo `44da033a`). The low marker is right (▲ under the 11/23 candle, `最低 35,442.41(11/23)`), but its label sits
on the X-axis label row and overlaps `11/05` and `11/17`. The high marker and its label are clear. Evidence:
`docs/tw-stock-demo/evidence/2026-12-03-v0.0.11-e5-friend-share-live.png`. The local render with synthetic data showed
the same overlap, judged cosmetic at the time.

`yAxis.boundaryGap: ['10%', '10%']` pads the value range, but with `scale: true` ECharts rounds the axis minimum to a
nice number, so the low candle can still sit near the bottom of the plot, and a label 8px below the arrow drops onto
the axis labels.

## Fix options (for triage)

1. Put the low label beside the arrow (`position: 'right'`, or `'left'` near the right edge) instead of below it.
2. Raise the bottom padding (`boundaryGap` bottom 20%, or a larger `grid.bottom` with `axisLabel.margin`).
3. Draw the low label above the axis labels with a fixed `yAxis.min` computed from the data minimum.
