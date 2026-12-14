# tw-stock-demo v0.0.21 child K — the accepted chart: daily K-line with today's candle live

**Status:** DRAFT — rev 1, 2026-12-13 (Claude); not reviewed; intents pending
**Parent:** `docs/plans/tw-stock-demo-v0.0.21-realtime-intraday-demo.md`, section "Mock-up accepted"; **data:** child J's tables
**Approval:** the friend confirmed the mock-up (2026-12-13)
**Intent approved:** (pending)
**Repo / branch:** `wilddog64/tw-stock-demo`, `v0.0.21` (base: child J's landed head)
**Worker:** Luna (`gpt-6-luna`) via `bin/k3dm-codex-dispatch --project tw-stock-demo`
**Risk:** medium

## Goal

On the private demo site a dashboard that looks like the accepted mock-up: 60 trading days of 加權指數, today as the last candle, refreshed every 5 seconds.

## Change

### §1 `dashboards/tw-stock-taiex-live.json` (uid `tw-stock-taiex-live`, title `加權指數 即時日K線`)

One full-width ECharts panel, 24 x 20, `refresh: 5s`, time picker hidden, timezone `Asia/Taipei`, data source `tw-stock-pg`. It becomes the demo site's home dashboard; the delayed TAIEX dashboard stays available beside it.

Query: official bars (`index_bar`, `TAIEX`) plus the `index_live` row only for a date later than the newest official bar and equal to today in Taipei. Averages of 5, 20, 60 and 120 days over **all** rows including today, null until enough rows
exist; then the last 60 rows. Extra columns, the same on each row: previous close, `last_time`, `coverage`, `state`, and the age of `updated_at` in seconds. The time filter is not used.

### §2 `dashboards/echarts/kline-live.js` (the panel's `getOption`, embedded like `kline.js`)

As in the mock-up (`mock.tpl.html` and `build2.py` are the reference; the brief carries them): dark background; red up, green down; the four averages with a legend; 最高 and 最低 with dates; a dashed line and label at the current value; tooltip with
開 高 低 收 and the averages. Heading inside the chart: the current value large, change in points and percent against the previous close, 開 高 低 昨收, and the status text:

| Condition | Text |
|---|---|
| `live`, age up to 30 s | `即時 HH:MM:SS` |
| after 13:30 with a today row, or no today row (weekend, holiday, before the open) | `已收盤` with the date of the last candle |
| `lost`, `refused`, `unreachable`, or age over 30 s during the session | `連線中斷 — 最後更新 HH:MM:SS，價格可能已過時`, chart dimmed |
| `coverage = filled` | extra small text `部分資料由證交所公開資訊補上` |
| `coverage = incomplete` | extra small text `今日資料不完整` |

Narrow screens (below 600 px): smaller heading, the four values on a second line, nothing overlapping.

### §3 Demo host only

ConfigMap for the new dashboard in the demo host's kustomization, mounted beside the existing one; `GF_DASHBOARDS_DEFAULT_HOME_DASHBOARD_PATH` set to it; `GF_USERS_DEFAULT_THEME=dark`. README and CHANGELOG lines.

## Files

| File | Change |
|---|---|
| `dashboards/tw-stock-taiex-live.json`, `dashboards/echarts/kline-live.js` | new |
| `deploy/demo-host/app/kustomization.yaml`, `deploy/demo-host/app/grafana.yaml`, `deploy/demo-host/README.md`, `CHANGELOG.md` | §3 |
| `tests/test_live_dashboard.py` | new |
| `tests/test_sql.py`, `tests/test_echarts_scripts.py` | new cases only |
| `tests/test_demo_host.py` | only where it lists the overlay's ConfigMaps, mounts or Grafana settings |

## Tests (each by this name)

1 `test_live_chart_matches_mockup_numbers` (the data behind the accepted picture: high 49,968.92 on 10/06, low 35,442.41 on 11/23, last candle 12/14, and the four averages at the last point) · 2 `test_status_text_table` (one case per row above, and
the age at 30 and 31 s) · 3 `test_official_bar_replaces_live_row` (real Postgres) · 4 `test_yesterdays_live_row_is_never_drawn` (real Postgres) · 5 `test_averages_include_today_and_are_null_until_enough` · 6 `test_script_has_no_browser_access` (the
existing banned list) · 7 `test_dashboard_is_on_the_demo_host_only` (root kustomization and public files do not contain it; control: the overlay does) · 8 `test_empty_and_one_row_do_not_throw`.

## What NOT to do

- No change to `kline.js`, `bars.js` or the two existing dashboards. No replay controls or "模擬" text from the mock-up. No buy or sell wording, no forecast. No anonymous access, no public sharing. No live cluster access.

## Contract readers

| Contract | Readers and writers |
|---|---|
| `index_live`, `index_live_status` | writer: child J; reader: §1's query |

## Acceptance

```yaml
must:
  - id: LK-1
    text: The chart shows the last 60 trading days with today as the last candle, the four averages, the labels and the heading of the accepted mock-up.
  - id: LK-2
    text: A lost connection or old value is stated plainly with the time of the last update.
  - id: LK-3
    text: Once the official bar for today exists, it is drawn instead of the live one.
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
