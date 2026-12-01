# tw-stock-demo v0.0.4 — Taiwan K-line dashboard, readable live tiles, Chinese names in the picker

**Status:** DRAFT — awaiting Fable blind review and intent approval
**Tracked:** tw-stock-demo (OOB repo); ideas row 2026-11-30 "tw-stock-demo v0.0.4 dashboard" (`docs/ideas.md:187`); folds in P2 bug [`docs/tw-stock-demo/bugs/2026-11-30-tw-stock-demo-stat-panels-no-data-under-30-day-range.md`](../tw-stock-demo/bugs/2026-11-30-tw-stock-demo-stat-panels-no-data-under-30-day-range.md)
**Approval:** operator 2026-11-30 — "can you write 0.0.4 spec, and have fable to review it"
**Repo / branch:** `wilddog64/tw-stock-demo`, task branch from `v0.0.4` (Claude cuts `v0.0.4` from `main` at `4f458f5` before dispatch)
**Risk:** low (one dashboard JSON file, its tests and docs; no poller, SQL schema, manifest or cluster change)
**Implementer:** Luna (codex, `gpt-6-luna`). **Verifier:** Claude, from `## Acceptance` only.
**Filed:** 2026-11-30

## Why

1. The friend who asked for the demo reads charts the Taiwan way: red candle = up, green = down. Grafana's candlestick
   default is the reverse (`colors.up` default `"green"`, `colors.down` default `"red"`).
2. The SQL already computes MA5/MA20/MA60 but the panel does not draw them: `includeAllFields` defaults to `false`.
   MA10 is missing.
3. Live tiles (P2 bug above): on the 30-day range the stat panels show No data for up to one query step after a poller
   restart, and on a short range they show one series per pod with every label as a title (operator screenshots,
   2026-11-30 18:40 and 18:50 PST).
4. The code picker shows bare codes (`2330`); the friend wants `2330 台積電`.
5. The dashboard has no `uid`, so the share link is not stable across reprovisioning.
6. The dashboard has no default `time`, so it opens on Grafana's default (6 hours), where every daily panel is empty.

### Proof of external behaviour (Grafana 12.4.15, hub image `grafana/grafana:12.4.15@sha256:2894082f…`, read 2026-11-30 from m4)

- `public/app/plugins/panel/candlestick/panelcfg.cue` at tag `v12.4.15`: `mode: "candles+volume" | "candles" |
  "volume"` (default `candles+volume`); `colorStrategy: "open-close" | "close-close"` (default `open-close`);
  `colors: { up: string | *"green", down: string | *"red", flat: string | *"gray" }`; `includeAllFields?: bool | *false`
  ("When enabled, all fields will be sent to the graph"); `fields: { open?, high?, low?, close?, volume? }` (field names).
- `docs/sources/datasources/postgres/template-variables/index.md` at `v12.4.15`: "you can use the legacy approach:
  return columns named `__text` and `__value` in your query"; "the values in the text column should be unique".
- Grafana range queries align the end down to the step (hub Prometheus `query_range`, 2026-11-30 18:42 PST: aligned end
  → 0 points for `tw_stock_last_price{code="0050"}`, unaligned → 1). Instant queries evaluate at now.

## Change (only `dashboards/tw-stock-demo.json` among runtime files)

1. **Dashboard top level:** add `"uid": "tw-stock-demo"` and `"time": {"from": "now-6M", "to": "now"}` (backfill depth
   is 6 months, `stockdemo/export.py:60`). Bump `"version"` to 2. Keep `title`, `refresh`, `schemaVersion`.
2. **Variable `code`:** query becomes
   `SELECT code || CASE WHEN name <> code THEN ' ' || name ELSE '' END AS __text, code AS __value FROM ticker ORDER BY code`
   (until the daily job writes names, `name = code`, and the picker shows just the code). Keep `current` 2330.
3. **Panel 1 "K-line" (candlestick):**
   - `options`: `mode: "candles"`, `candleStyle: "candles"`, `colorStrategy: "open-close"`,
     `colors: {"up": "red", "down": "green", "flat": "gray"}`, `includeAllFields: true`,
     `fields: {"open": "open", "high": "high", "low": "low", "close": "close"}` (no `volume`; volume moves to panel 7).
   - SQL: add `ma10` (`ROWS BETWEEN 9 PRECEDING AND CURRENT ROW`) next to ma5/ma20/ma60; select
     `time, open, high, low, close, ma5, ma10, ma20, ma60` (drop `volume` from this query). Window averages stay
     computed over all rows for the code, so the first bar in the range already has a full MA.
   - Field overrides by name: `ma5`, `ma10`, `ma20`, `ma60` each get a fixed color (distinct from red/green, e.g.
     `#f2cc0c`, `#8ab8ff`, `#ca95e5`, `#ff9830`) and `custom.lineWidth: 1`.
   - Title "K-line" (volume is no longer in it). `gridPos` h 9 (was 12).
4. **New panel 7 "Volume":** type `timeseries`, Postgres uid `tw-stock-pg`, `gridPos` `{h:4,w:16,x:0,y:9}` directly under
   the K-line, SQL
   `SELECT trade_date AS time, CASE WHEN close >= open THEN volume END AS up_volume, CASE WHEN close < open THEN volume END AS down_volume FROM daily_bar WHERE code = ${code:sqlstring} ORDER BY trade_date`;
   `custom.drawStyle: "bars"`, `custom.fillOpacity: 80`, overrides `up_volume` fixed color `red`,
   `down_volume` fixed color `green`. Same direction rule as the candles (`open-close`; flat days count as up).
5. **Low-point annotation:** add to `annotations.list`:
   `{"name": "Low", "enable": true, "iconColor": "blue", "datasource": {"type": "grafana-postgresql-datasource", "uid": "tw-stock-pg"}, "target": {"rawQuery": true, "format": "table", "rawSql": "SELECT trade_date AS time, 'Low ' || low::text AS text FROM daily_bar WHERE code = ${code:sqlstring} AND $__timeFilter(trade_date) ORDER BY low, trade_date LIMIT 1"}, "filter": {"exclude": false, "ids": [1]}}`.
   One marker: the lowest low in the visible range (earliest day on a tie), on the K-line only.
6. **Live tiles (panels 4, 5, 6):** each target gets `"instant": true, "range": false` and:
   - 4 "Last price": `max by (code) (last_over_time(tw_stock_last_price{code="$code"}[3d]))`, `legendFormat: "{{code}}"`;
   - 5 "Change percent": `max by (code) (last_over_time(tw_stock_change_percent{code="$code"}[3d]))`,
     `legendFormat: "{{code}}"`, `fieldConfig.defaults.unit: "percent"`, `decimals: 2`;
   - 6 "Market open": `max(tw_stock_market_open)`.
   Panels 4–6 set `options.graphMode: "none"` and `options.textMode: "value"` so one number fills the tile.
   `[3d]` matches hub Prometheus retention (3 days) and covers the Thursday close to Sunday open.
7. **Layout:** panels 2, 3 keep their sizes; move y so nothing overlaps (K-line y0 h9, Volume y9 h4, row of
   Valuation / Last price / Change percent / Market open at y13; Institutional flows stays x16 y0 h8, Market open may
   move into the y13 row). No panel may overlap another (`gridPos` rectangles disjoint).
8. **Tests (`tests/test_assets.py`, new test functions; keep `test_dashboard` passing):**
   - `uid == "tw-stock-demo"`, `time.from == "now-6M"`;
   - candlestick `options.colors.up == "red"`, `colors.down == "green"`, `includeAllFields is True`, `mode == "candles"`,
     its SQL contains `ma5`, `ma10`, `ma20`, `ma60` and does not select `volume`;
   - a `timeseries` panel titled "Volume" whose SQL has `up_volume` and `down_volume`, with overrides red/green;
   - annotation "Low" uses `tw-stock-pg`, `${code:sqlstring}`, `$__timeFilter(trade_date)`, `LIMIT 1`, filter ids `[1]`;
   - every Prometheus target has `instant is True`; the two `$code` targets contain `max by (code)` and
     `last_over_time(` and `[3d]`; Market open contains `max(`. Positive control: a copy of the dashboard with one
     target's `instant` removed fails the helper the test uses (call the helper on the mutated copy in the same test);
   - variable query contains `AS __text` and `AS __value`;
   - `gridPos` rectangles of all panels are pairwise disjoint;
   - panel ids are unique.
9. **SQL test (`tests/test_sql.py`, runs under `make test-sql`, real Postgres):** load a few `daily_bar` rows for one
   code (including one down day and one flat day) and `ticker` rows (one with a Chinese name, one with `name = code`),
   then run the dashboard's own SQL strings read from the JSON with `${code:sqlstring}` replaced by a quoted literal and
   `$__timeFilter(trade_date)` replaced by `trade_date BETWEEN '<first>' AND '<last>'`. Assert: K-line rows have
   non-null `ma5`; `ma10` on the 10th row equals the mean of the first ten closes; Volume puts the down day only in
   `down_volume` and the flat day in `up_volume`; annotation returns exactly one row, the lowest low; variable query
   returns `2330 台積電` / `2330` and the code as `__value`. Skip like the existing SQL tests when `psql`/`pg_ctl`/`initdb` are missing (and fail under `REQUIRE_PSQL=1`, `tests/test_sql.py:11-15`); reuse the existing temp-cluster setup in that file rather than a second copy.
10. **Docs:** `docs/data-model.md` "Dashboard" section: the new variable query, panel table (K-line with MA5/10/20/60
    and Taiwan colors, Volume by direction, Low annotation, live tiles as instant `last_over_time` over 3 days), uid and
    default range. `README.md:10`: "MA5/MA10/MA20/MA60", red up / green down, volume pane. `CHANGELOG.md`: add a
    `## v0.0.4 (unreleased)` entry above v0.0.3, one line.

## What NOT to Do

- Do not change `stockdemo/`, `sql/`, `deploy/`, `kustomization.yaml`, metric names or the poller.
- Do not reference any datasource uid other than `tw-stock-pg` and `prometheus`.
- Do not quote `$code` in SQL as `'$code'` (the existing test forbids it); use `${code:sqlstring}`.
- Do not add a `volume` field mapping to the candlestick, and no third-party panel plugins.
- No network calls in tests.

## Files

| File | Change |
|---|---|
| `dashboards/tw-stock-demo.json` | edit |
| `tests/test_assets.py` | edit (new tests; `test_dashboard` and `test_hub_ready_assets` must still pass unchanged) |
| `tests/test_sql.py` | edit (new test) |
| `docs/data-model.md` | edit |
| `README.md` | edit |
| `CHANGELOG.md` | edit |

## Contract readers

- `dashboards/tw-stock-demo.json` is read by `kustomization.yaml:20-23` (ConfigMap `tw-stock-demo-dashboard`, label
  `grafana_dashboard: "1"`) and `tests/test_assets.py:6,64` (byte-equality with the ConfigMap). Grafana's dashboard
  sidecar on the hub loads it; the new `uid` changes the dashboard URL once (old bookmarks break; the operator re-shares).
- Metric names read: `tw_stock_last_price`, `tw_stock_change_percent`, `tw_stock_market_open` (writer
  `stockdemo/live.py` `metrics()`), unchanged.
- Tables read: `daily_bar`, `ticker` (writer `sql/load.sql`), unchanged.
- k3d-manager pins the tw-stock-demo commit in `scripts/etc/argocd/applicationsets/tw-stock-demo.yaml:30`; Claude bumps
  it after merge (separate commit, then promote).

## Acceptance

```yaml
must:
  - id: V4-M1
    text: the K-line shows red candles for up days and green for down days, with MA5, MA10, MA20 and MA60 lines
  - id: V4-M2
    text: volume has its own pane under the K-line, red bars on up days and green on down days
  - id: V4-M3
    text: the lowest low in the visible range carries one annotation on the K-line
  - id: V4-M4
    text: Last price, Change percent and Market open each show one readable number on any dashboard range, including right after a poller rollout
  - id: V4-M5
    text: the code picker shows code plus Chinese name once names are loaded, and filters panels by code
  - id: V4-M6
    text: the dashboard has a fixed uid and opens on the last 6 months
must_not:
  - id: V4-N1
    text: a live tile shows No data on the 30-day range while Prometheus has a value for that code within 3 days
  - id: V4-N2
    text: a live tile shows more than one value when two poller pods' series are in range
  - id: V4-N3
    text: the candlestick uses Grafana's default green-up / red-down colors
evidence:
  - id: V4-E1
    proves: [V4-M1, V4-M2, V4-M3, V4-M4, V4-M5, V4-M6, V4-N1, V4-N2, V4-N3]
    kind: offline
    command: make test && make lint (worker and Claude, outside the sandbox); every new assertion red on the pre-fix dashboard (Claude runs the new tests against main's dashboard JSON)
    intent: >-
      Checks of the dashboard file prove the Taiwan colors, all four moving averages, the separate volume pane, the
      low-point marker, the fixed link, the 6-month default, and that every live tile asks for one current value
      merged across poller restarts. These same checks fail on today's dashboard.
  - id: V4-E2
    proves: [V4-M1, V4-M2, V4-M3, V4-M5]
    kind: offline
    command: make test-sql (Claude, docker on m4); the dashboard's own SQL against real Postgres
    intent: >-
      The dashboard's actual queries run on a real database: moving averages are correct, a down day's volume lands
      in the green series, the marker picks the lowest day, and the picker shows "2330 台積電".
  - id: V4-E3
    proves: [V4-N1, V4-N2]
    kind: offline
    command: Claude mutants (a) drop instant on Last price, (b) drop max by (code), (c) colors back to default, (d) remove ma10, (e) drop the annotation LIMIT 1; each must fail make test or make test-sql
    intent: >-
      I break each rule on purpose and confirm a test catches it.
  - id: V4-E4
    proves: [V4-M1, V4-M2, V4-M3, V4-M4, V4-M5, V4-M6]
    kind: live
    command: after merge, pin bump and hub promote, operator opens the dashboard by its fixed link on Last 30 days and Last 1 hour and sends screenshots; Claude reads them (the Grafana viewer token is 401, so no API check)
    intent: >-
      You open the new link and see red-up candles with four MA lines, a volume pane, the low marker, the Chinese
      names in the picker, and one clear number in each live tile on both a 30-day and a 1-hour range.
interface:
  - dashboards/tw-stock-demo.json
```

## Worker definition of done

`make test` green (report pass/skip counts and each skip reason), `make lint` clean, the dashboard JSON parses with
`python3 -m json.tool`. The worktree `.git` is read-only: do not commit; list the changed files in your last message.
