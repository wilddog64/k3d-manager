# tw-stock: the price label covers the newest candle on the live K-line page

**Status:** LANDED — tw-stock-demo `5cad4b2`, 2026-12-20: label beside the plot, drawn and looked at at 1400 and 400 px; live check PL-E2 owed
**Priority:** P3 (proposed: cosmetic; the price is in the header and the tooltip)
**Classified:** P3 by Neon (gemini-4-neon-medium, blind, doc only), 2026-12-20 — agrees: "Cosmetic chart label overlap; price remains readable in the header and tooltip."
**Introduced by:** tw-stock-demo `1f73684` (script), first shown live with `8d447de4`
**Should have been caught by:** live check
**Introducing change reviewed:** unknown
**Triage:** next tw-stock-demo release → v0.0.21 — operator, groom 2026-12-20: "Next tw-stock release (Recommended)" (check at desktop and phone width)
**Branch:** tw-stock-demo `v0.0.21`
**Intent approved:** operator, 2026-12-20
**Intent approval words:** "sound good" (to "Do you approve checks PL-E1 (tests, plus I look at a drawn chart before it lands) and PL-E2 (you open the page on your Mac and phone after the update), so Luna can start when a slot is free?")
**Waiting on:** live check — since 2026-12-20
**Prior art:** docs/bugs/2026-12-18-tw-stock-live-kline-dashboard-json-is-stale-copy-of-js.md — same page; its fix put this label style live

## Symptom

On https://stock-demo.3ai-talk.org/d/tw-stock-taiex-live the red `38,437.38` label of the current-price line sits inside the
plot and hides most of the last one or two candles. The previous version drew it past the right edge, partly cut off.

## Cause

`dashboards/echarts/kline-live.js`, `series[0].markLine`: the label has `position:'insideEndTop',align:'right'`, so it is
drawn inside the plot at its right end, where the newest candles are. The grid keeps only `right:20` (wide) and `right:8`
(below 600 px), so a label outside the plot would be cut off, as the earlier version was.

## Fix

1. Label: `position:'end'`, `distance:4`, `fontSize:11`; remove `align:'right'`. Colour, background, padding and number
   format stay.
2. Room on the right: `grid.right` 72 (wide) and 68 (the `media` rule below 600 px).
3. Copy the script into `dashboards/tw-stock-taiex-live.json`, panel 1 `getOption` (the two must stay equal).
4. `CHANGELOG.md`: one line under the first `v0.0.21` heading.

The room is worked out, not yet seen on a screen: `38,437.38` is 9 characters, about 55 px at font size 11, plus 10 px
padding and 4 px distance, about 69 px. A six-digit index is not covered. **Before landing** Claude looks at a
rendered picture at 1400 and 400 px; if the label is cut, only the two margins change.

## Files

| File | Change |
|---|---|
| `dashboards/echarts/kline-live.js` | markLine label; two `grid.right` values |
| `dashboards/tw-stock-taiex-live.json` | panel 1 `getOption` = the script |
| `tests/test_live_dashboard.py` | new `test_price_label_has_room_beside_the_plot`; `test_narrow_rules` only where it names the old `grid.right` |
| `CHANGELOG.md` | one line |

## Test

`test_price_label_has_room_beside_the_plot`, on the dashboard JSON's own script: the label position is `end`; `grid.right`
is at least 68 in the wide option and in the `media` rule; the label's formatted text still equals the last close.
Red on `8d447de4`. Mutants: `insideEndTop` back; narrow `right:8` back.

## What NOT to do

- Do not change candles, averages, heading, status texts, colours or the query.
- Do not touch the other dashboards. Do not commit or open a pull request.

## Contract readers

None changed: the script is read by the dashboard JSON, `tests/test_live_dashboard.py` and `tests/test_echarts_scripts.py:127`.

## Acceptance

```yaml
must:
  - id: PL-1
    text: The current-price label stands to the right of the plot, complete and readable, on a wide and a narrow screen.
must_not:
  - id: PL-N1
    text: The label covers a candle or is cut off at the edge.
evidence:
  - id: PL-E1
    kind: offline
    proves: [PL-1, PL-N1]
    intent: "A test fails if the price label moves back over the candles or loses its room on the right, and Claude looks at the drawn chart at computer and phone width before it lands."
    command: python3 -m pytest -q tests/test_live_dashboard.py tests/test_echarts_scripts.py
  - id: PL-E2
    kind: live
    proves: [PL-1, PL-N1]
    intent: "After the update, you open the live page on your Mac and on your phone. The price label is beside the chart, complete, and the newest candle is fully visible."
    command: operator opens the live dashboard on both devices after deploy
```
