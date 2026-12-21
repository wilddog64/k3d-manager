# tw-stock-demo: a click on the live chart does nothing while the chart loads

**Status:** LIVE-VERIFIED — tw-stock-demo `ee4e737`, 2026-12-21 (gpt-6-luna; Claude verified: 310 pytest and 42 SQL tests pass, red on the old script, 8 of 8 broken versions caught, real Chrome 8 of 8 clicks on a slow page and 10 of 10 places at 1400 and 400 px); CL-E2 passed 2026-12-21, 10 of 10 on the Mac and on the phone
**Fix commit:** `ee4e737` (tw-stock-demo)
**Live evidence:** 2026-12-21 · run 1 · env demo-server-b4828de · scenario ten-clicks-mac-ten-taps-phone · commit ee4e737 · proves E2
**Priority:** P2 (some clicks are lost while the chart loads; workaround: click again)
**Introduced by:** tw-stock-demo `5ec016a` (v0.0.21 child P)
**Should have been caught by:** spec (Claude's browser test used an almost empty, fast database; the spec asked for `unsubscribe`)
**Introducing change reviewed:** yes (Neon)
**Triage:** tw-stock-demo v0.0.21, before the release — operator, 2026-12-21: "Correct both (Recommended)" (clicks during loading, and clicks on the date axis)
**Branch:** tw-stock-demo `v0.0.21` (base `4fa7575`)
**Approval:** operator, 2026-12-21: "Correct both (Recommended)"
**Intent approved:** operator, 2026-12-21
**Intent approval words:** "Approve both (Recommended)" (CL-E1 and CL-E2, shown in STE wording in a question card)
**Prior art:** `docs/plans/tw-stock-demo-v0.0.21-child-p-live-page-turnover-and-tables.md` (F5, F6) — read, the click worked there on a fast page; similarity search not run (Keychain locked)

## What happened

2026-12-21 about 03:57 PST, demo server at tw-stock-demo `4fa7575`: the operator clicked many candles; the vertical line
and 表格日期 stayed at 2026-07-15. Opening the page with `var-day=2026-07-15` works. In the operator's first two
screenshots of the new page the refresh button shows "Cancel", so the page was loading.

## Cause

Plugin `volkovlabs-echarts-panel` 7.3.0 (`module.js` read from the running local Grafana 12.4.15, m4, 2026-12-21) runs
one React effect for each change of the panel data. When the new state is not `Done` or `Streaming`, the effect returns
before it runs our script, but React has already run the clean-up of the last run, which is our `unsubscribe`. So from the
start of each load until its end the chart has no mouse handler. With a refresh every 5 s and a slow query that is most of
the time. A second effect: `down` is a variable of one run, so a press that starts in one run and ends in the next is lost.

## Proof (m4, Grafana 12.4.15, plugin 7.3.0, postgres 17, 7,271 days, logged in, mouse moves and a press of 120 ms)

| Chart query | Current script | Fixed script |
|---|---|---|
| fast | 7 of 8 (one click was below the plot by design) | not run |
| 4 s slower | 3 of 8 | 8 of 8 |

Trace of the fast page: `down`, `up`, `click`, then `UNSUB`, and `RUN` only 80 to 500 ms later.
Files: `~/.local/share/k3d-manager/captures-backup/2026-12-21-tsd-click-bug/`.

## Result on the demo server (operator, 2026-12-21, about 04:14 PST)

A click on the chart picked 2026-01-12: line, 表格日期 and tables changed. The operator thinks the earlier clicks were on the
date axis. The script ignores the axis (`containPixel('grid', p)`), so those clicks do nothing by design. So there are two
separate points: (1) clicks lost while the chart loads (this bug, seen only on the local copy); (2) a click on the date
axis does nothing, although people click there (operator to decide). There is no sign of another cause.

## Checks with refresh off (2026-12-21, 04:10 PST)

Operator's screenshot with refresh off and no load running: the mouse is on 2026-01-08 (tip shown), the picked day is
still 2026-07-15. Not known yet if a click was made. On the local copy with the current script, clicks work with refresh
off: 8 of 8 at screen scale 1, 8 of 8 at scale 2 with the page scrolled. Refresh switched off or cancelled during a load:
the first click after it works. 

## Second point: only the upper plot takes clicks

`containPixel('grid', p)` tests the first grid only. Local test at 1400 px with the current script: a click on a candle
works; a click on a turnover bar, on the date axis or between the plots does nothing (6 of 10 places right).

## Fix (`dashboards/echarts/kline-live.js`)

1. `onClick`: replace `if (!chart.containPixel('grid', p)) return;` by
   `if (p[1] < top || p[1] > height - bottom + 22 || !chart.containPixel('grid', [p[0], top + klineHeight / 2])) return;`
   So the area is the full height from the top of the candles to the end of the date labels, as wide as the plot.
2. Replace `let down = null;` by
   `const pick = zr.tsdPick = zr.tsdPick || {down:null}; if (pick.off) pick.off();`
   and use `pick.down` for `down` in `onDown` and `onUp`.
3. After `zr.on('mousedown', onDown); zr.on('mouseup', onUp);` add
   `pick.off = () => { zr.off('mousedown', onDown); zr.off('mouseup', onUp); };`
4. Remove `unsubscribe` from the returned object. `version:2` stays.
5. `dashboards/tw-stock-taiex-live.json`: panel 1 `getOption` = the exact file content (JSON with `indent=2`,
   `ensure_ascii=False`, the format it has now). No other key changes.

The plugin closes the chart with `dispose()`, and the handlers and the record go with it. With an empty answer the script
returns early and the old handlers stay; the empty chart has no plot, so a click does nothing.

Claude tried exactly this script on the local copy: 10 of 10 places right at 1400 px and at 400 px (touch), also with a
4 s slower query. With it, two existing tests fail and 26 pass (`test_live_dashboard.py`, `test_echarts_scripts.py`).

## Files

| File | Change |
|---|---|
| `dashboards/echarts/kline-live.js` | Fix 1 to 4 |
| `dashboards/tw-stock-taiex-live.json` | Fix 5 |
| `tests/test_live_dashboard.py` | tests below; the `run` stub may get what they need |
| `docs/plans/v0.0.21-child-p/kline-live.js` | exact copy of the new script |
| `CHANGELOG.md` | one line under the first `## v0.0.21 (unreleased)`: clicks work while the chart loads, and on the turnover bars and the date axis |

## Tests (`tests/test_live_dashboard.py`)

The stub's `containPixel` must look at its arguments: true only for finder `'grid'` and a point inside the first grid
(x 64 to 1328, y 68 to 68 + the first grid's height, at 1400 by 438). Take the numbers from the returned `grid`, not from the script's variables.

1. `test_click_picks_the_day` — change only the press points, so that they lie in the plot; all its asserts stay.
2. `test_unsubscribe_removes_the_same_handler` becomes `test_handlers_stay_while_the_chart_loads`: the result has no
   `unsubscribe`; after the run, a press and release picks the day.
3. `test_second_run_replaces_the_handlers` — run the script twice on the same `chart` with different dates; the stub keeps
   all handlers in a list and calls each one. One press and release gives exactly one `partial` call, with the date of
   the second run.
4. `test_press_before_a_run_and_release_after_it` — `mousedown`, second run, `mouseup` at the same place: one call.
5. `test_click_area` — one click each: candle, turnover bar, between the plots, date labels (12 px below the lower plot):
   one call each. Header, 23 px below the lower plot, left scale, right price label: no call. At 1400 and at 400 px.

## What NOT to do

- Do not change the query, colours, texts, layout, tip or the 10 px limit.
- Do not touch other dashboards or scripts. Do not weaken `safety_errors`. Do not commit or open a pull request.

## Contract readers

| Contract | Readers and writers | What changes |
|---|---|---|
| `var-day` in the address | writer: `kline-live.js` `onClick`; readers: panels 1 to 5 of `tw-stock-taiex-live.json` | same values, more places to click |
| script text | `tw-stock-taiex-live.json` panel 1; `tests/test_live_dashboard.py:14,69`; `tests/test_echarts_scripts.py:133-144` | same text in both files |

## Acceptance

```yaml
must:
  - id: CL-1
    text: A click picks the day also while the chart loads.
  - id: CL-2
    text: A click on a candle, a turnover bar or a date label picks that day.
must_not:
  - id: CL-N1
    text: A click is lost because the chart started a load or ran again.   # tests 2, 4; mutants - unsubscribe back, down local to one run
  - id: CL-N2
    text: One click is handled twice after a reload.   # test 3; mutant - pick.off not called
  - id: CL-N3
    text: A click on the header, the price scale or the legend picks a day.   # test 5; mutants - no lower limit, no upper limit, no left and right limit
evidence:
  - id: CL-E1
    proves: [CL-1, CL-2, CL-N1, CL-N2, CL-N3]
    kind: offline
    intent: "On this Mac, Claude clicks in a real Chrome on a slow copy of the page. Every click on a candle, a turnover bar and a date label picks that day, and clicks outside do nothing, at desktop and phone width."
    command: by Claude on m4 - pytest, red on 4fa7575, the named mutants, and area.mjs and real3.mjs against local Grafana 12.4.15
  - id: CL-E2
    proves: [CL-1, CL-2]
    kind: live
    intent: "After the next demo server update, with refresh at 5 s, you click ten times: candles, turnover bars and date labels, on your Mac and on your phone. The tables show the clicked day each time."
    command: by the operator in the browser
interface:
  - dashboards/echarts/kline-live.js
  - dashboards/tw-stock-taiex-live.json panel 1 getOption
```

## Not explained yet

Why the page on the demo server loads almost all the time. The local copy with the same number of days was not that slow.
The time of each query on the demo server was not measured.

## Also found: turnover bars start in February 2026

Own bug doc in tw-stock-demo: `docs/bugs/2026-12-21-tw-stock-live-page-no-turnover-bars-before-february.md`.
