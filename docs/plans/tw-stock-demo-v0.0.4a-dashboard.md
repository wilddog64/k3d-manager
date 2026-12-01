# tw-stock-demo v0.0.4a — dashboard JSON: Taiwan K-line, volume pane, low marker, readable live tiles

**Status:** LIVE-VERIFIED 2026-12-01 — `bedb777c` live on the hub via PR #5 merge `9c3d5255`, pin `eddb9488`; ladder marks deployed + live_verified (evidence ~/.local/share/k3d-manager/evidence/v0.0.4/tsd-v004-live-20261201.txt); operator screenshots: candles, Low marker, tiles, Chinese dropdown, Grafana search shows one dashboard. Valuation panel error captured separately (P2, panel unchanged since M1). Was: LANDED — tw-stock-demo@bedb777c (auto: land 2026-11-30; verify pending); rev 2 (Fable review applied); intents re-shown before dispatch
**Parent:** [`tw-stock-demo-v0.0.4-taiwan-dashboard.md`](tw-stock-demo-v0.0.4-taiwan-dashboard.md); siblings c (docs, parallel) and b (query tests, after this lands). Everything you need is in this file.
**Approval:** operator 2026-11-30 — "can you write 0.0.4 spec … split plan up and dispatch"
**Repo / branch:** `wilddog64/tw-stock-demo`, task branch from `v0.0.4`
**Risk:** low (one JSON file and its offline tests)
**Implementer:** Luna (codex, `gpt-6-luna`). **Verifier:** Claude, from `## Acceptance` only.
**Filed:** 2026-11-30
**Intent approved:** operator, 2026-11-30
**Intent approval words:** "approved" (rev 2 intents as shown 18:57 PST; rev 1 "intents approve")

## Why

Grafana 12.4.15 (the hub's version) defaults the candlestick to green up / red down and draws only OHLC unless
`includeAllFields` is true; the stat tiles use range queries that miss a series newer than one step and show one tile
per poller pod. Upstream source at tag `v12.4.15` confirms every option name used below.

## Change — `dashboards/tw-stock-demo.json` only

1. **Top level:** add `"uid": "tw-stock-demo"`, `"time": {"from": "now-6M", "to": "now"}`, `"timezone": "Asia/Taipei"`,
   `"graphTooltip": 1`. Set `"version": 2`. Keep `title`, `refresh`, `schemaVersion`.
2. **Variable `code`:** `query` becomes exactly
   `SELECT code || CASE WHEN name <> code THEN ' ' || name ELSE '' END AS __text, code AS __value FROM ticker ORDER BY code`.
   Keep `name`, `type`, `datasource`, `refresh`, `current` (2330).
3. **Panel id 1 (candlestick):** title `"K-line"`.
   - `options`: `{"mode": "candles", "candleStyle": "candles", "colorStrategy": "open-close", "colors": {"up": "red", "down": "green", "flat": "gray"}, "includeAllFields": true, "fields": {"open": "open", "high": "high", "low": "low", "close": "close"}}`.
   - `targets[0]`: `"rawQuery": true, "format": "table"`, `rawSql` exactly:
     `WITH bars AS (SELECT trade_date AS time, open, high, low, close, avg(close) OVER (ORDER BY trade_date ROWS BETWEEN 4 PRECEDING AND CURRENT ROW) AS ma5, avg(close) OVER (ORDER BY trade_date ROWS BETWEEN 9 PRECEDING AND CURRENT ROW) AS ma10, avg(close) OVER (ORDER BY trade_date ROWS BETWEEN 19 PRECEDING AND CURRENT ROW) AS ma20, avg(close) OVER (ORDER BY trade_date ROWS BETWEEN 59 PRECEDING AND CURRENT ROW) AS ma60 FROM daily_bar WHERE code = ${code:sqlstring}) SELECT * FROM bars ORDER BY time`
     (no `volume`; near the start of the 6-month history the longer averages cover fewer days — accepted).
   - `fieldConfig`: `{"defaults": {}, "overrides": [O("ma5","#f2cc0c"), O("ma10","#8ab8ff"), O("ma20","#ca95e5"), O("ma60","#ff9830")]}` where
     `O(name,color)` = `{"matcher": {"id": "byName", "options": name}, "properties": [{"id": "color", "value": {"mode": "fixed", "fixedColor": color}}, {"id": "custom.lineWidth", "value": 1}]}`.
4. **New panel id 7, title `"Volume"`:** `"type": "timeseries"`, datasource `{"type": "grafana-postgresql-datasource", "uid": "tw-stock-pg"}`,
   `targets[0]`: `"rawQuery": true, "format": "table"`, `rawSql` exactly:
   `SELECT trade_date AS time, CASE WHEN close >= open THEN volume END AS up_volume, CASE WHEN close < open THEN volume END AS down_volume FROM daily_bar WHERE code = ${code:sqlstring} ORDER BY trade_date`.
   `fieldConfig`: `{"defaults": {"custom": {"drawStyle": "bars", "fillOpacity": 80}}, "overrides": [V("up_volume","red"), V("down_volume","green")]}` where
   `V(name,color)` = `{"matcher": {"id": "byName", "options": name}, "properties": [{"id": "color", "value": {"mode": "fixed", "fixedColor": color}}]}`.
5. **Annotation:** set top-level `"annotations": {"list": [ … ]}` containing exactly this entry (keep any existing
   entries; today there are none):
   `{"name": "Low", "enable": true, "iconColor": "blue", "datasource": {"type": "grafana-postgresql-datasource", "uid": "tw-stock-pg"}, "target": {"rawQuery": true, "format": "table", "rawSql": "SELECT trade_date AS time, 'Low ' || low::text AS text FROM daily_bar WHERE code = ${code:sqlstring} AND $__timeFilter(trade_date) ORDER BY low, trade_date LIMIT 1"}, "filter": {"exclude": false, "ids": [1]}}`.
6. **Live tiles.** Each target: `"instant": true, "range": false`. Expressions, with `M` replaced literally:
   - panel 4 "Last price", `M` = `tw_stock_last_price`; panel 5 "Change percent", `M` = `tw_stock_change_percent`:
     `max by (code) (last_over_time(M{code="$code"}[3d]) and (max_over_time(timestamp(M{code="$code"})[3d:1m]) == on (code) group_left () max by (code) (max_over_time(timestamp(M{code="$code"})[3d:1m]))))`
   - panel 6 "Market open": `max(tw_stock_market_open)`.
   - `options` on panels 4–6: `{"graphMode": "none", "textMode": "value", "reduceOptions": {"calcs": ["lastNotNull"]}}`.
   - Panel 4: `"options".colorMode = "none"`. Panel 5: `fieldConfig.defaults` = `{"unit": "percent", "decimals": 2, "thresholds": {"mode": "absolute", "steps": [{"color": "green", "value": null}, {"color": "red", "value": 0}]}}`, `options.colorMode = "value"` (flat counts as up, red).
     Panel 6: `fieldConfig.defaults.mappings` = `[{"type": "value", "options": {"0": {"text": "Closed", "color": "gray"}, "1": {"text": "Open", "color": "red"}}}]`, `options.colorMode = "value"`.
7. **Layout — `gridPos` exactly:** id 1 `{x:0,y:0,w:16,h:9}`; id 7 `{x:0,y:9,w:16,h:4}`; id 2 `{x:16,y:0,w:8,h:13}`;
   id 3 `{x:0,y:13,w:8,h:8}`; id 4 `{x:8,y:13,w:6,h:5}`; id 5 `{x:14,y:13,w:6,h:5}`; id 6 `{x:20,y:13,w:4,h:5}`.
8. Panels 2 and 3 otherwise unchanged. Datasource uids only `tw-stock-pg` and `prometheus`.

## Tests — `tests/test_assets.py` (new functions; `test_dashboard` and `test_hub_ready_assets` unchanged and passing)

Add a helper `live_tile_problems(dashboard) -> list[str]` and use it; the tests assert on parsed JSON, not raw text:
- `uid == "tw-stock-demo"`, `time == {"from": "now-6M", "to": "now"}`, `timezone == "Asia/Taipei"`, `graphTooltip == 1`;
- candlestick: `options.colors.up == "red"`, `colors.down == "green"`, `includeAllFields is True`, `mode == "candles"`,
  `fields` has no `volume`; rawSql contains `AS ma5`, `AS ma10`, `AS ma20`, `AS ma60`, `9 PRECEDING`, and the selected
  columns do not include `volume`;
- for each of `ma5`, `ma10`, `ma20`, `ma60` an override with matcher `{"id": "byName", "options": name}` and a property
  `id == "color"` whose value has `mode == "fixed"` and a `fixedColor` not in `{"red", "green"}`;
- panel titled `"Volume"`: type `timeseries`, `custom.drawStyle == "bars"`, rawSql contains `AS up_volume` and
  `AS down_volume` and `${code:sqlstring}`; overrides byName `up_volume` → fixed `red`, `down_volume` → fixed `green`;
- annotation `Low`: datasource uid `tw-stock-pg`, rawSql contains `${code:sqlstring}`, `$__timeFilter(trade_date)`,
  `ORDER BY low`, `LIMIT 1`; `filter == {"exclude": False, "ids": [1]}`;
- `live_tile_problems` returns `[]` for the new dashboard. It reports: any Prometheus target without `instant is True`
  and `range is False`; panel 4/5 expr not equal to the exact expression in Change 6; panel 6 expr not
  `max(tw_stock_market_open)`. Positive control in the same test: a deep copy with panel 4's `instant` removed, and a
  copy with panel 5's expr replaced by `max by (code) (last_over_time(tw_stock_change_percent{code="$code"}[3d]))`,
  each make `live_tile_problems` non-empty;
- panel 4 `colorMode == "none"`; panel 5 thresholds steps `[green/None, red/0]` and unit `percent`; panel 6 mappings
  0 → Closed, 1 → Open;
- variable query contains `AS __text` and `AS __value`;
- `gridPos` equals the table in Change 7 for each id, and all rectangles are pairwise disjoint (positive control: two
  overlapping rectangles make the disjoint helper fail);
- panel ids unique.

## What NOT to Do

- Touch only `dashboards/tw-stock-demo.json` and `tests/test_assets.py`. Not `tests/test_sql.py`, docs, `stockdemo/`,
  `sql/`, `deploy/`, `kustomization.yaml`.
- Do not quote `$code` in SQL as `'$code'`; use `${code:sqlstring}`. No `volume` field mapping on the candlestick.
- No network calls in tests.

## Files

| File | Change |
|---|---|
| `dashboards/tw-stock-demo.json` | edit |
| `tests/test_assets.py` | edit (new tests) |

## Acceptance

```yaml
must:
  - id: V4A-M1
    text: the dashboard file sets Taiwan candle colors, draws MA5/MA10/MA20/MA60, has a separate Volume pane colored by direction and one Low annotation on the K-line
  - id: V4A-M2
    text: the live tiles are instant queries with the newest-sample expression, readable stat options, and the fixed layout, uid, range and timezone
must_not:
  - id: V4A-N1
    text: any Prometheus target in the dashboard runs as a range query
  - id: V4A-N2
    text: the candlestick keeps Grafana's default colors or omits the MA lines
evidence:
  - id: V4A-E1
    proves: [V4A-M1, V4A-M2, V4A-N1, V4A-N2]
    kind: offline
    command: make test && make lint (worker, then Claude outside the sandbox); Claude runs the new tests against main's dashboard JSON and every one fails
    intent: >-
      Checks of the dashboard file prove the Taiwan colors, the four moving averages, the volume pane, the low marker
      and that every live tile asks for the newest single value; the same checks fail on today's dashboard.
interface:
  - dashboards/tw-stock-demo.json
```

## Worker definition of done

`make test` green (report pass/skip counts and each skip reason), `make lint` clean, `python3 -m json.tool
dashboards/tw-stock-demo.json` parses. The worktree `.git` is read-only: do not commit; list the changed files in your
last message.
