# tw-stock-demo: a click on the live chart does nothing while the chart loads

**Status:** OPEN — proven on a local copy 2026-12-21; on the demo server a click on the chart works, the operator's failed clicks were probably on the date axis
**Priority:** P2 (some clicks are lost while the chart loads; workaround: click again)
**Introduced by:** tw-stock-demo `5ec016a` (v0.0.21 child P)
**Should have been caught by:** spec (Claude's browser test used an almost empty, fast database; the spec asked for `unsubscribe`)
**Introducing change reviewed:** yes (Neon)
**Waiting on:** operator decision — since 2026-12-21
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

## Proposed fix (`dashboards/echarts/kline-live.js` and its copy in `dashboards/tw-stock-taiex-live.json`)

Keep the handlers while the chart loads. The chart keeps one small record (`zr.tsdPick`) with the start of the press and a
function that removes the handlers of the last run. Each run first removes the old handlers, then adds its own. The script
returns no `unsubscribe`. When the plugin closes the chart, the handlers go with it.

Tests must include: handlers stay after a load starts; two runs leave one handler, not two; a press that starts before a
run and ends after it still picks the day. Existing tests that ask for `unsubscribe` change. Browser test: slow query, 8 of 8.

## Result on the demo server (operator, 2026-12-21, about 04:40 PST)

A click on the chart picked 2026-01-12: line, 表格日期 and tables changed. The operator thinks the earlier clicks were on the
date axis. The script ignores the axis (`containPixel('grid', p)`), so those clicks do nothing by design. So there are two
separate points: (1) clicks lost while the chart loads (this bug, seen only on the local copy); (2) a click on the date
axis does nothing, although people click there (operator to decide). There is no sign of another cause.

## Checks with refresh off (2026-12-21, 04:30 PST)

Operator's screenshot with refresh off and no load running: the mouse is on 2026-01-08 (tip shown), the picked day is
still 2026-07-15. Not known yet if a click was made. On the local copy with the current script, clicks work with refresh
off: 8 of 8 at screen scale 1, 8 of 8 at scale 2 with the page scrolled. Refresh switched off or cancelled during a load:
the first click after it works. 

## Not explained yet

Why the page on the demo server loads almost all the time. The local copy with the same number of days was not that slow.
The time of each query on the demo server was not measured.

## Also found: turnover bars start in February 2026

The demo server update loads 11 months with turnover (`deploy/jobs.yaml:85`); the older history has prices only
(`stockdemo/index_history.py`, `FIELDS`). The one-year view has no bars for its first six weeks. Own bug doc owed.
