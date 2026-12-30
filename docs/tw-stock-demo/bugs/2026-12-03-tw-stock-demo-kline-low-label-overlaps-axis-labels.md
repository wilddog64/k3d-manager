# tw-stock-demo K-line: the 最低 label overlaps the X-axis date labels

**Status:** LANDED — tw-stock-demo v0.0.12 `9912a565`. Closed 2026-12-30: the label is beside the arrow
**Priority:** P2 (proposed, raised from P3 after phone evidence; Neon classifies)
**Introduced by:** tw-stock-demo v0.0.11 (`602195b` label below the arrow; `970197b` headroom did not cover it)
**Should have been caught by:** live check
**Introducing change reviewed:** yes (Neon)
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

## Recurrence — phone width (operator, 2026-12-03 10:07)

On the operator's phone (main dashboard, logged in) the overlap is worse: with only four date labels, the TAIEX low
label prints over `09/17` and `11/16` and reads as `最低09/35,442.41(11/1236`, which can't be read. The 2330 K-line low
label (`最低 1,970.00(11/20)`) sits just above the date row and is readable. Evidence:
`docs/tw-stock-demo/evidence/2026-12-03-v0.0.11-e6-main-taiex-phone.png`, `...-e6-main-kline-2330-phone.jpg`. Because the
friend may read the share on a phone, Claude proposes **P2** (degraded, workaround: hover tooltip or landscape); the
operator decides at triage.
