# tw-stock-demo v0.0.21 child K — the accepted chart: daily K-line with today's candle live

**Status:** LIVE-VERIFIED — 2026-12-20, tw-stock-demo@1f736840 (land 2026-12-17; header fix 8d447de4); LK-E2 passed: operator screenshots show today's candle moving, the customer confirmed it matches KGI; (intents approved 2026-12-16) — rev 2, 2026-12-13 (Claude); Neon and Fable blind reviews of rev 1 folded in; re-checked 2026-12-16 against J's landed head `960e1d5c` (columns, `index_live_display` values, `coverage` values, `grafana.yaml` volume all as assumed); intents pending
**Parent:** `docs/plans/tw-stock-demo-v0.0.21-realtime-intraday-demo.md`, section "Mock-up accepted"; **data:** child J's tables and function
**Approval:** the friend confirmed the mock-up (2026-12-13)
**Customer approval (stock part):** the friend, 2026-12-13 18:07 PST, "可以", to four points in Chinese: the saved day must equal the exchange's numbers; older than 30 seconds shows 連線中斷; a missing closing value is filled from the exchange with a note; the finished chart looks like the accepted one and is compared with their own KGI software on the first trading day
**Intent approved:** operator, 2026-12-16
**Intent approval words:** "approved" (all evidence intents as listed in chat, verbatim from this spec)
**Repo / branch:** `wilddog64/tw-stock-demo`, `v0.0.21` (base: the landed heads of children J, L and N; L gives the 300 official rows the 240-day average needs)
**Worker:** Luna (`gpt-6-luna`) via `bin/k3dm-codex-dispatch --project tw-stock-demo`
**Risk:** medium

## Goal

On the private demo site a dashboard that looks like the accepted mock-up: 60 trading days of 加權指數, today as the last candle, refreshed every 5 seconds.

## Customer's answers (friend, 2026-12-13)

| Question | Answer |
|---|---|
| Fill missing data from the exchange's page? | "1.補資料": yes, with the note |
| Averages with today's value? | "2.即時": yes, they move during the day |
| Which averages? | "均線我用的是5、10、21、60、120、240": these six (the accepted picture had 5, 20, 60, 120) |

## Change

### §1 `dashboards/tw-stock-taiex-live.json` (uid `tw-stock-taiex-live`, title `加權指數 即時日K線`)

One full-width ECharts panel, 24 x 20, `refresh: 5s`, time picker hidden, timezone `Asia/Taipei`, data source `tw-stock-pg`. It becomes the demo site's home dashboard; the delayed TAIEX dashboard stays available.

Query (time filter not used): official bars (`index_bar`, `TAIEX`) plus the `index_live` row only when its date is today in Taipei **and** later than the newest official bar; the last 300 rows, oldest first (240 days of average for the first of 60 drawn days need 299; child L loads them), columns `trade_date` (text), `open`, `high`,
`low`, `close`, `is_live`. On every row also: `display` = `index_live_display('TAIEX', now())`, `last_time` and `coverage` of the live row, both null when the last row is not live.

The live row's `last` is returned as `close`. All decisions about time and age are the database's. The script never reads the viewer's clock: the operator is 16 hours behind Taipei.

### §2 `dashboards/echarts/kline-live.js` (the panel's `getOption`, embedded like `kline.js`)

`const AVERAGES = [5, 10, 21, 60, 120, 240]` with one colour each (the mock-up's four for 5, 21, 60, 120; two new ones for 10 and 240, clearly different from the others, red and green on the dark background) is the only place that names them. Averages are computed over all rows received, null until enough exist; then the last 60 rows are drawn. Change and percent are against the close of the
row **before the last drawn one** (so also right after 20:30 and on weekends).

As in the mock-up: dark background; red up, green down; six averages with a legend; 最高 and 最低 with dates; dashed line and label at the current value; tooltip with 開 高 低 收 and the averages. Heading: the current value large, change in points and
percent, 開 高 低 昨收, and the status:

| `display` | Text |
|---|---|
| `live` | `即時 HH:MM:SS` |
| `closed` | `已收盤` and the date of the last candle |
| `lost`, or anything unknown or missing | with a live row `連線中斷 — 最後更新 HH:MM:SS，價格可能已過時`, without one `連線中斷 — 今日尚無即時資料`; chart dimmed |

Only when the last candle is live, small extra text: `filled` → `部分資料由證交所公開資訊補上`; `incomplete` → `今日資料不完整`.

Narrow panels (below 600 px) through ECharts `media` rules, since the script may not touch `window` or `document`: smaller heading, the four values on a second line, nothing overlapping.

### §3 Demo host only

ConfigMap `tw-stock-taiex-live-dashboard` in the demo host's kustomization. In `grafana.yaml` the volume `dashboard` becomes `projected` with both ConfigMaps (two volumes cannot share one mount path). `GF_DASHBOARDS_DEFAULT_HOME_DASHBOARD_PATH` set to the new
file; `GF_USERS_DEFAULT_THEME=dark`. README line without that setting's name or full path (an existing test refuses strings of 40 characters or more); CHANGELOG line.

## Reference (read-only, on m4, Claude's files)

`/Users/cliang/.local/share/k3d-manager/keep/2026-12-13/tw-index/`: `mock.tpl.html` and `build2.py` (the accepted look), `mock-data.json` (public exchange data; **correction 2026-12-17: it holds the 2026-12-11 ticks, not 12/14** — the 12/14 09:30 candle is the accepted mock-up's embedded `D` object in `live-candle-mock2.html`: O 37,321.96 H 37,811.58 L 37,321.96 C 37,638.30), `taiex-daily.json` (the exchange's official daily rows from June 2025 on: date, open, high, low, close). Not readable: stop and report. Do not copy the HTML into the repo.

## Files

| File | Change |
|---|---|
| `dashboards/tw-stock-taiex-live.json`, `dashboards/echarts/kline-live.js` | new |
| `deploy/demo-host/app/kustomization.yaml`, `deploy/demo-host/app/grafana.yaml`, `deploy/demo-host/README.md`, `CHANGELOG.md` | §3 |
| `tests/test_live_dashboard.py`, `tests/fixtures/taiex_mockup_20261214.json` | new (the last 299 rows of `taiex-daily.json` up to 2026-12-11 and the 12/14 candle of `mock-data.json`; source in `tests/fixtures/README.md`) |
| `tests/fixtures/README.md` | one line |
| `tests/test_sql.py`, `tests/sql/`, `tests/test_echarts_scripts.py` | new cases only |
| `tests/test_demo_host.py` | only where it lists the overlay's ConfigMaps, the dashboard volume or Grafana settings |

`tests/test_demo_host_edge.py` must pass unchanged. Any other existing test that needs a change: stop and report.

## Tests (each by this name)

`tests/test_live_dashboard.py` (Node, as the existing script tests):
1 `test_live_chart_matches_mockup_numbers` (high 49,968.92 on 10/06, low 35,442.41 on 11/23, last candle 12/14, and the six averages at the first and last drawn point against values computed in the test) · 2 `test_status_text_table` (each row above, unknown and
missing `display`, with and without a live row) · 3 `test_viewer_clock_changes_nothing` (same output with `TZ` Los Angeles and Taipei and another system date) · 4 `test_sixty_of_three_hundred_rows_and_averages_null_until_enough` · 5
`test_averages_come_from_one_list` (a changed list changes legend, lines and tooltip) · 6 `test_change_is_against_the_row_before` · 7 `test_narrow_rules` · 8 `test_empty_and_one_row_do_not_throw` · 9 `test_dashboard_settings` (refresh, hidden picker, time
zone, uid) · 10 `test_dashboard_is_on_the_demo_host_only` (root kustomization and public files do not contain it; control: the overlay does) · 11 `test_grafana_mounts_both_dashboards_and_home`.

`tests/test_echarts_scripts.py`: 12 the existing banned list also for `kline-live.js`.

`tests/test_sql.py`, real Postgres, the query taken from the dashboard file:
13 `test_official_bar_replaces_live_row` (also: no `coverage` or `last_time` left over) · 14 `test_yesterdays_live_row_is_never_drawn` · 15 `test_weekend_and_evening_rows` · 16 `test_old_value_with_fresh_check_is_lost`.

Claude renders the built panel in a browser at 1400 and 400 px and compares it with the accepted picture before landing.

## What NOT to do

- No change to `kline.js`, `bars.js` or the two existing dashboards. No replay controls or "模擬" text from the mock-up. No buy or sell wording, no forecast. No anonymous access, no public sharing. No live cluster access.

## Contract readers

| Contract | Readers and writers |
|---|---|
| `index_live`, `index_live_display` | writer: child J (`sql/index_live.sql` at `960e1d5c`); reader: §1's query |
| `index_bar` TAIEX history | writers: backfill, daily, child L; readers: §1's query (last 300 rows), child N's views |
| mount path of the dashboards | `grafana.yaml`, `dashboard-provider.yaml` (unchanged) |

## Acceptance

```yaml
must:
  - id: LK-1
    text: The chart shows the last 60 trading days with today as the last candle, the averages, the labels and the heading of the accepted mock-up, on a wide and a narrow screen.
  - id: LK-2
    text: A lost connection or old value is stated plainly with the time of the last update.
  - id: LK-3
    text: Once the official bar for today exists, it is drawn instead of the live one, without the live notes.
must_not:
  - id: LK-N1
    text: The live dashboard or its data is reachable from the public demo.
  - id: LK-N2
    text: A value from another day, or one older than 30 seconds during the session, is shown as live.
evidence:
  - id: LK-E1
    proves: [LK-1, LK-2, LK-3, LK-N1, LK-N2]
    kind: offline
    intent: Show that the real chart draws the same picture your friend approved, and says so plainly when the data is old.
    command: python3 -m pytest -q tests/test_live_dashboard.py tests/test_echarts_scripts.py && make test-sql
  - id: LK-E2
    proves: [LK-1, LK-2]
    kind: live
    intent: You and your friend open the demo site during market hours and see today's candle move.
    command: open the demo site at 17:05 PST on a trading day, compare with the friend's own KGI chart
interface:
  - Grafana dashboard uid tw-stock-taiex-live on the demo host
```

## Next step, not in this plan: indicators

Friend, 2026-12-13 18:36 PST: "加上 MACD 外, 再加乖離率, 威廉指標, 布林通道, 參數就用常見的": besides MACD also 乖離率 (BIAS), 威廉指標 (Williams %R) and 布林通道 (Bollinger Bands). Earlier: MACD 12/26/9, "大盤計畫時無法加入". Own plan after this one; all four need only
the daily open, high, low, close, which child L loads back to 1999.

Friend, 2026-12-14: first "無法提供, 用常用參數即可", then sent a picture of these on a KGI daily chart (May to December 2026). The settings are read from its labels; the picture stays out of the repository. Its highest (49,968.92, 10/6) and lowest (35,442.41,
11/23) values equal the exchange's numbers we hold.

| Indicator | Setting in the picture | Note |
|---|---|---|
| MACD | DIF 12, 26; MACD 9 | no histogram visible |
| 布林通道 | 20 days, 2 standard deviations | drawn over the candles |
| 乖離率 | 5, 10, 20 days | replaces our proposal of 6, 12, 24 |
| 威廉指標 | 14 days, signal line 9 | scale 0 to -100; coloured when very high or very low; the limits look like -20 and -80, to confirm |
| averages | 5, 20, 60, 120 days | not used: the friend, 2026-12-14, asked which set: "用之前說的", so 5, 10, 21, 60, 120, 240 stays |
| 成交金額 | with averages 5, 20, 60, 120 | not asked for |

**Formulas proven against KGI's own numbers** for 2026-12-11 (friend's picture, 2026-12-14; our 376 exchange days from 2025-06-02). Each of the 15 values below equals KGI's to the two decimals shown:

| Value | Formula | Result |
|---|---|---|
| averages 5, 20, 60, 120 | plain mean of the closes | 38,438.18 · 39,424.29 · 44,014.85 · 44,617.84 |
| 布林通道 | 20-day mean, 2 times the **population** standard deviation (the sample one is 85 points off) | 42,686.05 · 39,424.29 · 36,162.54 |
| DIF, MACD | EMA 12 minus EMA 26 of **(high + low + 2 x close) / 4**, then EMA 9 of it (with the plain close DIF is 23 points off) | -1,183.25 · -1,160.79 |
| 乖離率 5, 10, 20 | (close / mean - 1) x 100 | -4.22 · -7.76 · -6.62 |
| 威廉指標 14 | -100 x (highest - close) / (highest - lowest) | -97.78 |
| its signal line 9 | **plain** mean of 9 values (an EMA gives -57.80) | -46.61 |

These values are that plan's test fixture: computed from exchange data, compared with numbers the friend showed us; the picture itself stays out of the repository (the friend also sent it in original quality, 2026-12-14; same numbers). Also to settle there: drag and zoom over the full history, and how many indicator panels show at once.
