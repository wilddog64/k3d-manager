# tw-stock-demo v0.0.21 child P — turnover, tables, history and pick-a-day on the live page

**Status:** LIVE-VERIFIED — released in tw-stock-demo v0.0.21; tw-stock-demo@5ec016a, 2026-12-20; PT-E2 (live) passed 2026-12-22 (operator on Mac and phone, friend's reply). Rev 8, 2026-12-20 (Claude): taps on a phone no longer get lost (F15; same behaviour as approved, so PT-E1 and PT-E2 stay). Rev 7: turnover inside the K-line chart and live. Neon reviews of rev 5 and rev 6 (`docs/reviews/2026-12-20-tw-stock-child-p-rev5-neon.md`, `docs/reviews/2026-12-20-tw-stock-child-p6-q1-neon.md`, both READY WITH FIXES), all findings taken over; intents approved; child Q landed as tw-stock-demo@4913b019
**Intent approved:** operator, 2026-12-20
**Intent approval words:** "yes" (operator, 2026-12-20, to "Do you approve all four checks (QV-E1, QV-E2, PT-E1 and PT-E2) so Luna can start on the live turnover part?")
**Parent:** `docs/plans/tw-stock-demo-v0.0.21-realtime-intraday-demo.md`; **builds on:** child K (the live page), child N (the views behind tables 3 and 5)
**Customer requests:** the friend, 2026-12-20: "這版怎沒有成交量及下面的表格?" (no turnover and tables?), and later "即時版可否有跟延遲版一樣的歷史資料? 查價線在查歷史資料時, 可否點一下再往下拉視窗以便看到該日的表格?" (the same history as the delayed page? and when the crosshair is on a past day, click it, scroll down, and see that day's tables?). Answers after the preview, about 18:25 PST: "1. 最後一根K線是即時跳動的, 底下的表格也要即時跳動 2. 還沒加上成交量, 等加上後再看看一個視窗的效果如何 3. 顯示六個月" (the tables must move live too; judge the height in one window once turnover is there; show six months). 18:36 PST: "一個視窗看不到成交金額, 且成交金額應即時跳動, 是從開盤累積到當下的數字" (turnover not visible in one window; it must move live, as the total from the open to now)
**Approval:** operator, 2026-12-20: "let's get that done" (turnover and tables, free demo, before 12-31); "can you comebine with previous one with this?" (history and pick-a-day)
**Earlier approval (rev 4 only):** operator, 2026-12-20, "yes" to OQ1, PT-E1 and PT-E2. OQ1 stays; PT-E1 and PT-E2 changed in rev 5 and need a new yes.
**Depends on:** child Q (`docs/plans/tw-stock-demo-v0.0.21-child-q-live-turnover.md`) LANDED: it adds the table `index_live_value`; the price-label fix, LANDED at tw-stock-demo `5cad4b2`
**Repo / branch:** `wilddog64/tw-stock-demo`, `v0.0.21`
**Worker:** Luna (`gpt-6-luna`) via `bin/k3dm-codex-dispatch --project tw-stock-demo --branch v0.0.21`; **Verifier:** Claude
**Risk:** medium (one dashboard and its script; no new data, job or schema)

## Before you start

- Child Q is in the branch: table `index_live_value` exists in `sql/index_live.sql`.
- Your sandbox has no Docker, so `make test-sql` cannot run there. Say so; the verifier runs it. Read each SQL test twice against PostgreSQL's rules: `boolean || text` gives `true`, not `t`; `COPY ... HEADER` skips the first line; a role needs `LOGIN` to connect.
- Wait for a condition with a deadline, never with a fixed sleep. A wait that is already true at its start proves nothing.
- CI runs `pyflakes` 3.2.0: no f-string without a placeholder, no unused name.
- Leave all changes uncommitted.

## Goal

The live page (uid `tw-stock-taiex-live`) shows turnover and the three tables below the live K-line. A time picker gives the same history as the delayed page. A click on a day in the K-line makes the tables show that day, as it was known that day. A click on the newest candle goes back to the latest day.

## Facts (Claude, 2026-12-20, tw-stock-demo `5cad4b2`)

| # | Fact | Proof |
|---|---|---|
| F1 | The live page has one panel, a hidden time picker, and reads the newest 300 rows; the script draws the last 60 | `dashboards/tw-stock-taiex-live.json`, `dashboards/echarts/kline-live.js:11` |
| F2 | The delayed page has panels 2 (turnover), 3 (MA5 trend), 4 (last 10 days), 5 (six signals); both pages use data source `tw-stock-pg` | `dashboards/tw-stock-taiex.json` |
| F3 | Panels 3 and 5 read the views `taiex_ma5_case` and `taiex_signal`, which have one row per day, with `next_close` | `sql/schema.sql` |
| F4 | The official row of a day is loaded at 20:30 Taipei; `value` may be null | `deploy/jobs.yaml:8-9`, `stockdemo/export.py:36-40` |
| F5 | The plugin gives scripts `context.panel.chart` and `context.grafana.locationService`; a result `{version:2, option, unsubscribe}` is supported, and `unsubscribe` runs before the next run | Grafana 12.4.15 with plugin 7.3.0, m4, 2026-12-20, `module.js`; source `EchartsPanel.tsx` of `VolkovLabs/business-charts` main |
| F6 | In that Grafana, as an anonymous Viewer, a mouse click (1400 px) and a touch (400 px) on the plot set `var-day` in the address; the table that uses `$day` changed; the choice stayed after a 5 s refresh; a second click changed it; a click outside the plot did nothing; browser history did not grow; the page did not scroll | same run, headless Chrome |
| F7 | `${day:sqlstring}` quotes the value: `a'b` gives `'a''b'`, `' OR 1=1 --` gives `''' OR 1=1 --'` | same run |
| F8 | Queries of this plan, `postgres:17-alpine`, 0.5 CPU, 512 MB, 7,294 synthetic rows, median: K-line with all history about 7 ms (668 KB as text, 200 KB compressed); table 3 2.6 ms; table 4 7.2 ms; table 5 9.9 ms; date panel 0.8 ms | m4, not the demo host |
| F9 | With 376 real days (2025-06-02 to 2026-12-11), an empty `day` gives the delayed page's output for tables 3, 4 and 5 after the word changes | same database |
| F10 | `tests/test_echarts_scripts.py:11` forbids `locationService` in chart scripts | file |

| F11 | `taiex_signal` keeps `k`, `d`, `ag`, `al`, `high`, `low` for every day, so today's KD and RSI follow from the live price in one step, without a schema change | `sql/schema.sql` (`SELECT * FROM pairs`) |
| F12 | Replay: each of the last 60 real days was removed from `index_bar`, the views refreshed, and the day put in `index_live` instead. Tables 3 and 4 and all readings of table 5 except 價量配合 were equal to the official output of that day, 60 of 60. The hit rates count one day less (the unfinished one) | postgres:17-alpine, m4, 2026-12-20 |
| F13 | Replay with turnover, 60 days: the live row of panel 1 equals the official row (close and turnover) 60 of 60; 價量配合 equals the official reading on the 24 days with turnover above the 5-day average, and says `尚未超過均量` on the 36 days where the official reading is 中性; without a turnover row it says `等待成交金額` | postgres:17-alpine, m4, 2026-12-20 |
| F14 | The new script was drawn at 1400 and 500 px, 438 px high: K-line, turnover, label and picked-day line do not cover each other | ECharts 5.6.0, headless Chrome, m4 |
| F15 | ECharts sends `click` only when touch-down and touch-up are on the same drawn item. A touch moves the crosshair, so the item changes: with the rev 7 script 4 of 14 taps at 400 px chose a day. With `mousedown` and `mouseup` and a distance of at most 10 px: 14 of 14 at 400 px, 14 of 14 with a mouse at 1400 px, a swipe chooses nothing. F6 used a plain bar chart and few taps, so it did not show this | the real page, Grafana 12.4.15, plugin 7.3.0, headless Chrome, m4, 2026-12-20 19:31 PST |

## Change

The exact new script and queries are in tw-stock-demo `docs/plans/v0.0.21-child-p/`: `kline-live.js` and `queries.json` (key = panel id). Copy them; do not rewrite them.

### 1. `dashboards/echarts/kline-live.js`

Replace with the saved file. What changes: the drawn part starts at the first `in_range` row, not at "last 60"; turnover bars in a second grid below the K-line, with a shared date axis and linked crosshair; the header line shows turnover, for a live row with `（開盤到 HH:MM 累計）`; sizes come from `chart.getWidth()` and `chart.getHeight()` in place of the `media` block; status `history` (`歷史資料，最後一天 <date>`, not dimmed); dates carry the year when the drawn part spans two years; a tap handler (`mousedown` and `mouseup`, at most 10 px apart, not the right button; no `click`, see F15); a vertical line on the picked day; the result is `{version:2, unsubscribe, option}`. An empty frame still returns `{}`.

### 2. `dashboards/tw-stock-taiex-live.json`

- `time`: `now-6M` to `now`. `timepicker`: `{}` (visible). `refresh` stays `5s`.
- `templating.list`: one variable `{"type":"textbox","name":"day","label":"day","hide":2,"skipUrlSync":false,"query":"","current":{"text":"","value":""},"options":[]}`.
- Panels, in this order, all with `datasource` and one target as on the delayed page (`datasource`, `rawQuery: true`, `format: "table"`, `refId: "A"`), `rawSql` from `queries.json`:

| id | Type, options, fieldConfig | gridPos (x, y, w, h) | Title |
|---|---|---|---|
| 1 | as today, `getOption` = new script | 0, 0, 24, 13 | `加權指數與成交金額（億元）— 點一天，下面的表格就顯示那一天；點最後一根回到最新` |
| 6 | `table`, `options` `{"showHeader":false}`, `fieldConfig` `{"defaults":{},"overrides":[]}` | 0, 13, 24, 3 | `表格日期` |
| 3 | delayed panel 3 | 0, 16, 10, 14 | `均線趨勢 MA5 — 依表格日期` |
| 4 | delayed panel 4 | 10, 16, 14, 14 | `近10個交易日 — 到表格日期為止` |
| 5 | delayed panel 5 (it has no `options` key) | 0, 30, 24, 18 | `多空訊號與過去準確率 — 依表格日期，僅供參考` |

- Word changes against the delayed page, which keeps its words: panel 3 query `今收 ` to `當日收盤 ` or `當日現價 ` (three) and `收盤 ` to `現價 ` while the row is live, panel 3 description `今天收盤` to `當日價格`, panel 5 query `'今日'` to `'當日'`, panel 5 column name `今日` to `當日`.
- There is no panel 2: turnover is in panel 1. Panel 1 `description`: `下方長條為市場成交金額，單位億元；上漲日紅色，下跌日綠色。盤中為開盤到現在的累計；台北時間 20:30 之後換成證交所公布的全日金額。`

How the picked day works in tables 3, 4 and 5: `as_of` is the newest official day on or before `day` (empty, or not in the form `YYYY-MM-DD` = newest, live day included). While `index_live` has a row for today (Taipei) and `index_bar` has none, that row counts as the newest day: tables 3, 4 and 5 are calculated with the live price and move at each 5 s refresh. The row is marked `盤中` in table 4, the prices say `現價` in table 3, 價量配合 uses the running turnover: `尚未超過均量` until it passes the 5-day average, `等待成交金額` when there is none, and panel 6 says `盤中即時 <time>，收盤前會變動`, `已收盤，等待官方資料` or `連線中斷，最後更新 <time>`. The hit rates count finished days only.

Only rows up to `as_of` count, and `next_close` of `as_of` itself is null, so no table uses anything that happened after that day.

### 3. `tests/test_echarts_scripts.py`

`locationService` stays banned everywhere except this one exact text, once, in `kline-live.js`: `context.grafana.locationService.partial({'var-day': display !== 'history' && i === dates.length - 1 ? '' : dates[i]}, true)`. The checker removes it at most once (`replace(ALLOWED, "", 1)`), and only for `kline-live.js`, then applies the whole ban as today, with `context.grafana`, `location.` and `history.` added to the list for all chart scripts. Policy change approved by the operator, see Decisions.

### 4. `CHANGELOG.md`

One line under the first `## v0.0.21 (unreleased)` heading (there are two).

Accepted limits: a signal can change many times before the close. with "all history", each 5 s refresh sends about 200 KB (compressed) to each viewer. Grafana reads a range in UTC, so a hand-picked start can show one day more, as on the delayed page. The full-day turnover of the evening is a few percent higher than the total at 13:30. With fewer than 16 days of history the live RSI, and with fewer than 10 the live KD, say `資料不足`. If `day` is not in the form `YYYY-MM-DD`, the tables show the newest day.

## Existing tests that change (only these)

| Test or helper | Change |
|---|---|
| `test_live_dashboard.py` `run` | context gets a stub `chart` (`getZr` with `on`/`off`, `containPixel`, `convertFromPixel`, `getWidth`, `getHeight`; width is a parameter, default 1400, height 438) and `grafana.locationService`; a `{version:2}` result is unwrapped to its `option` before `axisSample` is computed; rows without `in_range` get `in_range` true for the last 60 rows |
| `test_live_chart_matches_mockup_numbers`, `test_sixty_of_three_hundred_rows_and_averages_null_until_enough`, `test_averages_come_from_one_list`, `test_price_label_has_room_beside_the_plot`, `run` (`axisSample`) | axes and grids are lists now, and one bar series follows the averages. What they prove stays the same |
| `test_status_text_table` | opacity: `lineStyle` on the averages (`series[1:-1]`), `data[0].itemStyle` on the bar series |
| `test_narrow_rules` | runs at width 400 in place of reading `media`; no `containLabel` any more: assert that both grids have the same `left` (at least 54) and `right` (at least 68) at 1400 and 400 px, and that `bottom` of grid 1 is larger at 400 |
| `test_dashboard_settings` | time picker visible, `now-6M` |
| `test_echarts_empty_frames_and_safety` | Change 3 |
| `test_sql.py` `_live_dashboard_rows` | replaces `$__timeFilter(trade_date)` (default: true for every row) and `${day:sqlstring}` (default `''`) |
| `test_sql.py:1615` | reads columns 7 and 8 by index, as more columns follow |

Any other existing test that needs a change: stop and report.

## New tests (each by this name)

`tests/test_live_dashboard.py`:
1. `test_live_page_layout` — ids, order, types, gridPos, titles, description, targets as in Change 2; no overlap; time, picker, variable.
2. `test_live_tables_equal_the_delayed_page_except_the_day` — panels 3, 4, 5: `type`, `options`, `fieldConfig`, `description` equal the delayed page's after the word changes in `fieldConfig` and `description`; each word is found there first. The queries of all five panels (1, 3, 4, 5, 6) equal the saved `queries.json`.
3. `test_closing_panels_say_so` — first: panel ids 3, 4, 5 and 6 all exist. Then: they contain none of `今收`, `今日`, `今天收盤`; `即時` appears only in panel 6's query.
4. `test_drawn_part_starts_at_the_first_in_range_row` — 340 rows, `in_range` from index 240: 100 dates; the first drawn MA240 is the average of rows 1 to 240 (index).
5. `test_click_picks_the_day` — call the stored `mousedown` and `mouseup` handlers (no `click` handler exists; 10 px apart picks, 11 px does not; right button does not; no pick without a down): a middle day gives `{'var-day': that date}` and `true`; the last candle gives `''`; in `history` the last candle gives its date; outside the plot, or an index with no date, gives no call.
6. `test_unsubscribe_removes_the_same_handler` — for both events, `off` gets the function that `on` got.
7. `test_picked_day_is_marked` — line at the picked day; none when `picked` is empty or not drawn; the price label stays first.
8. `test_history_status_and_years` — `history` gives the status text and full opacity; a range over two years shows the year on the axis, in both markers and on the picked-day label (call the formatter of `xAxis[1]` inside Node, because JSON drops functions).

`tests/test_echarts_scripts.py`:
9. `test_location_service_has_one_allowed_form` — the checker (a function) passes the real script and refuses: the exact allowed text twice; a second call with `var-code`; `push`; and the exact allowed text under the name `bars.js`.

`tests/test_sql.py` (real Postgres, queries read from the dashboard file, at least 40 official days, views refreshed):
10. `test_live_history_range` — at least 300 official days; a range in the middle: `in_range` exactly the days in it, up to 239 rows before it, nothing after it, `display` `history`; a range to now: `display` from `index_live_display`; a range with no rows: no rows.
11. `test_tables_empty_day_equal_delayed` — `now()` is put in as a fixed time on the day of the live row, here and in tests 14 to 18; tables 3, 4 and 5 with empty `day` equal the delayed queries' output after the word changes, with no live row, and with a live row for a day that `index_bar` already has.
12. `test_tables_for_a_day_use_nothing_after_it` — output of tables 3, 4 and 5 for day D equals the output with empty `day` in a database that holds only the rows up to D (views refreshed), for one day in the middle and one of the first five.
13. `test_day_between_trading_days_and_bad_values` — seed weekdays only (`_n_seed_taiex` also fills weekends). (a) For a Sunday, panels 3, 4, 5 and 6 equal the output for the Friday before, and panel 6 names that Friday. (b) For a day before all data, panel 6 gives `這一天之前沒有資料` and panels 3, 4 and 5 give no error. (c) For `' OR 1=1 --`, put in as `''' OR 1=1 --'` in place of only the text `${day:sqlstring}`, all five panels that read `day` (1, 3, 4, 5, 6) give no error, and 3, 4, 5 and 6 equal the output for empty `day`; the same for `2026` and `2026-12-1`.
14. `test_date_panel_text` — the six texts of panel 6.
15. `test_tables_with_live_row_equal_official_day` — seed `tests/fixtures/taiex_mockup_20261214.json` (valid prices, KD and RSI cross their limits) with turnover values that go above and below the 5-day average. For each of the last 20 days: the day as a live row (with `index_live_value`) gives the same tables 3 (first four lines), 4 and 5 (readings, 合計 left out) as the day as an official row, after `現價` and `盤中` are changed back; `尚未超過均量` stands for the official `中性`. 合計 `n` is one less; all hit rates of table 5 and the 全部 rate of table 3 equal those of a database that holds only the days before.
16. `test_tables_move_with_the_live_price` — two live prices, one above and one below MA5, change tables 3, 4 and 5; with `day` = the last official day the output does not change.
17. `test_no_live_row_when_official_exists_or_old` — (a) `index_live` of yesterday while `index_bar` ends two days ago; (b) `index_live` of today with another price while `index_bar` has today. In both, panels 1, 3, 4, 5 and 6 equal the output with an empty `index_live`.
18. `test_live_turnover` — panel 1: `value` and `value_at` of the live row come from `index_live_value`; null without a row there; a row of another day is not used; official rows keep their own value even when `index_live_value` has one. Panel 5: `尚未超過均量`, `偏多`, `偏空`, and `等待成交金額` in two cases: an empty table, and a table with only a row of another day.

`tests/test_live_dashboard.py`, also:
19. `test_turnover_in_the_chart` — bars in 億 in grid 1 with the candle's colour; null stays null; header text with and without `value_at`; at widths 1400, 700 and 400 px and heights 438 and 280 px, grid 0 ends at least 20 px above grid 1 and grid 1 ends inside the chart; below 900 px the turnover is on its own header line; crosshair linked.

## Mutants (Claude, one at a time; each must turn a named test red)

1. `first` back to `nAll - 60`. (4)
2. `next_close` not cleared for `as_of` in table 3; the same in table 5. (12)
3. Table 4 without the `as_of` condition. (12)
4. Click on the last candle always gives its date. (5)
5. `unsubscribe` missing. (6)
17. The handler back on `click`; the 10 px limit removed. (5)
6. A second `locationService` call with `var-code`. (9)
7. `${day}` without `:sqlstring`, in panel 1 alone and in panel 4 alone. (13)
8. `今日` back in panel 5's column name. (3)
14. Live turnover without the date condition, in panel 1 alone and in panel 5 alone. (18)
16. Fixed bar height 62 and K-line height at least 80. (19)
15. 價量配合 compares with `>=` 0 in place of the average. (15, 18)
9. `display` without the `history` case. (10)
10. Live `out_close` one day off in table 3. (15)
11. Live KD with yesterday's `rsv`; live RSI without the 13/14 weight. (15)
12. Live row also used for a picked past day. (16)
13. Live date condition removed. (17)

## Before landing (Claude)

Run the real dashboard in local Grafana 12.4.15 with plugin 7.3.0 and a Postgres with real public closing data, at 1400 and 400 px: look at it, click a day, wait for a refresh, choose 1 year and a past range. Stop the containers after.

## Files

| File | Change |
|---|---|
| `dashboards/echarts/kline-live.js` | Change 1 |
| `dashboards/tw-stock-taiex-live.json` | Change 2 |
| `tests/test_echarts_scripts.py` | Change 3, test 9 |
| `CHANGELOG.md` | Change 4 |
| `docs/plans/v0.0.21-child-p/kline-live.js` | reference copy, updated by Claude in tw-stock-demo@4fa7575 (this row was missing, so `land` refused the copy in Luna's change; operator, 2026-12-20: leave it out) |
| `tests/test_live_dashboard.py` | tests 1-8 and 19, listed changes |
| `tests/test_sql.py` | tests 10-18, listed changes |

## Contract readers

| Contract | Readers and writers |
|---|---|
| uid `tw-stock-taiex-live`, panel 1 columns | `kline-live.js`; `tests/test_live_dashboard.py`; `tests/test_sql.py` (`_live_dashboard_rows`); `deploy/demo-host/app/kustomization.yaml` (unchanged) |
| address parameter `var-day` | writer: `kline-live.js` click; readers: panels 1, 3, 4, 5, 6 |
| `taiex_ma5_case`, `taiex_signal` | writers `sql/schema.sql`, `sql/load.sql`, `stockdemo/index_history_load.sh`, unchanged; new readers: live panels 3 and 5 as `grafana_ro` (grant exists, `sql/roles.sql:15`) |
| `index_live`, `index_live_status` | writers unchanged (the live loader); new readers: live panels 3, 4, 5, 6 as `grafana_ro` (grant in `sql/index_live.sql`) |
| `index_live_value` | writer: the live loader (child Q); readers: live panels 1 and 5 |
| `index_bar` | writers unchanged; new readers: live panels 3, 4, 5, 6 |

## Decisions

- **OQ1 (operator, 2026-12-20: "yes"):** the K-line script may use Grafana's address function in the one exact form of Change 3, to put the chosen day, and nothing else, in the page address. The test refuses any other use.
- **Friend, 2026-12-20:** tables move live; six months at the start; height judged after the turnover chart is there. turnover inside the K-line chart, 13 rows together, fits in a 620 px high window in the preview (https://wilddog64.github.io/k3d-manager/kline-preview/). Friend, 18:45 PST, on the preview with turnover in the chart: "看得到" (visible in one window). Height settled at 13 rows.

## What NOT to do

- No change to the other dashboards, `kline.js`, `bars.js`, any SQL file, or `deploy/`.
- No minute bars; no futures (contract talk).
- No live cluster access. Leave the changes uncommitted.

## Acceptance

```yaml
must:
  - id: PT-M1
    text: The live page shows turnover in the K-line chart, moving during the day, and the three tables below.
  - id: PT-M2
    text: The time picker shows the same history as the delayed page.
  - id: PT-M4
    text: During the trading day the three tables follow the live price and turnover.
  - id: PT-M3
    text: A click on a day makes the tables show that day; a click on the newest candle goes back to the latest day.
must_not:
  - id: PT-N1
    text: A value from before the close is shown as final, or an old value is shown as live.
  - id: PT-N2
    text: A table for a past day uses a price from after that day.
  - id: PT-N3
    text: A chart script changes anything in the address except the picked day.
evidence:
  - id: PT-E1
    proves: [PT-M1, PT-M2, PT-M3, PT-M4, PT-N1, PT-N2, PT-N3]
    mode: offline
    intent: Tests show that the live page has the running turnover, the tables and the full history, that the tables follow the live price and match the official result when a past day is replayed as live, that a click changes the tables to that day, and that a past day never uses later prices. I also click through the real page in a local Grafana at computer and phone width before it lands.
    command: python3 -m pytest -q tests/test_live_dashboard.py tests/test_echarts_scripts.py tests/test_assets.py && make test-sql
  - id: PT-E2
    proves: [PT-M1, PT-M2, PT-M3, PT-M4]
    mode: live
    intent: After the update, during Taipei trading hours, you open the live page on your Mac and phone, see turnover and the tables move, choose one year, click a past day, and see that day in the tables. Your friend confirms that this is what was asked.
interface:
  - "Grafana dashboard uid tw-stock-taiex-live on the demo host"
```
