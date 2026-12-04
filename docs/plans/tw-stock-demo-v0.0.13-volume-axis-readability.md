# tw-stock-demo v0.0.13 — volume and turnover bar charts: readable y-axis (stub)

**Status:** STUB — not specced; operator report 2026-12-04 (phone screenshot of the 2330 Volume panel)
**Approval:** pending — operator (stub filed from the report; spec on request)
**Repo / branch:** `wilddog64/tw-stock-demo`, `v0.0.13` (to be cut from `main`)
**Source:** operator, 2026-12-04: "this seems to be too hard to tell as y-axis has only two numbers?" (screenshot: Volume
panel, y-axis labels `50,000,000` and `100,000,000` only, bars about 40 px tall)

## What Claude found (read-only, tw-stock-demo `v0.0.12` @ `4ff983d`, 2026-12-04)

All three bar panels share one ECharts script, `dashboards/echarts/bars.js`:

| Panel | Dashboard | `gridPos.h` |
|---|---|---|
| `Volume` (id 7, `up_volume` / `down_volume`) | `dashboards/tw-stock-demo.json` | 4 |
| `TAIEX turnover (億元)` (id 9) | `dashboards/tw-stock-demo.json` | 4 |
| `TAIEX turnover (億元)` (id 2) | `dashboards/tw-stock-taiex.json` | 4 |

1. `bars.js:23` — `yAxis.splitNumber: 2` asks ECharts for about two intervals, so only two labels show.
2. `gridPos.h: 4` is about 4 Grafana rows; `bars.js:21` reserves 16 px top and 56 px bottom (date axis and legend), so
   the plot is roughly 40 px tall on a phone.
3. `bars.js:15` `number()` prints every digit (`100,000,000`); on a narrow screen that is long and slow to read.

## Likely fix (to confirm in the spec)

- Fit the axis to the data (operator 2026-12-04: "would max() work?" → "yes, please"): `yAxis.max: (v) => niceCeil(v.max)`
  puts the top just above the tallest bar at a round value (for example `9,500萬`, not `1億`), so the bars use the full
  plot height. `'dataMax'` alone was rejected: the top label would be the raw maximum (`93,456,789`). `niceCeil(m)` rounds
  up to the next multiple of `5 × 10^(floor(log10 m) − 1)`: 93,456,789 → 95,000,000 (`9,500萬`), 100,000,000 →
  100,000,000, 123,456,789 → 150,000,000; empty data or a maximum ≤ 0 leaves ECharts' default.
- `splitNumber: 4` for about 4 ticks, and raise the three panels to `h: 5` or `h: 6` (moving the panels below them
  down); with the fitted maximum and short labels, `h: 7` is probably not needed — pick the smallest height that shows
  4 labels on the operator's phone.
- Axis labels in Taiwan units: `≥ 1e8` → `1.2億`, `≥ 1e4` → `5,000萬`; the tooltip keeps the exact number. Volume in
  this table is shares (2330 shows 50–100 million); decide whether to show 張 (1,000 shares), which Taiwanese apps
  usually use for volume, instead of shares. The turnover panels are already in 億元 and only need the tick count.
- Tests: `tests/test_assets.py` already parses the ECharts scripts (`test_echarts_panel_contracts`, `:284-287`); add
  assertions for the axis options, the formatter table (0, 9,999, 10,000, 123,456,789, null), the `niceCeil` table
  (0 → default, 1 → 1, 9,999 → 10,000, 93,456,789 → 95,000,000, 100,000,000 → 100,000,000, 123,456,789 → 150,000,000) and the panel heights; pre-fix red on `splitNumber: 2`,
  no `max`, and `h: 4`.
- Live check: the operator's phone view of both dashboards, including the external share link.

## Open questions for the operator

1. Volume in 張 or in shares (with 萬/億)?
2. Panel height: smallest of 5 or 6 that shows 4 labels on your phone (each extra row pushes the panels below down)?
