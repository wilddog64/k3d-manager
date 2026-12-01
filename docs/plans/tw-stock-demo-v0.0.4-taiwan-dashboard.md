# tw-stock-demo v0.0.4 — Taiwan K-line dashboard, readable live tiles, Chinese names in the picker

**Status:** LIVE-VERIFIED 2026-12-01 — merge `9c3d5255` live on the hub via PR #5 merge `9c3d5255`, pin `eddb9488`; ladder marks deployed + live_verified (evidence ~/.local/share/k3d-manager/evidence/v0.0.4/tsd-v004-live-20261201.txt); operator screenshots: candles, Low marker, tiles, Chinese dropdown, Grafana search shows one dashboard. Valuation panel error captured separately (P2, panel unchanged since M1). Was: LANDED — children 4c `6c2fe44`, 4a `bedb777` (after 1 correction: unbalanced PromQL), 4b `fb09c12` on tw-stock-demo `v0.0.4`; PR #5 open (Fable blind PR review running); live E4/E5 after merge, pin bump and promote; rev 2 applied Fable blind spec review (1 blocker, 6 should-fix, 6 nits)
**Tracked:** tw-stock-demo (OOB repo); ideas row 2026-11-30 "tw-stock-demo v0.0.4 dashboard" (`docs/ideas.md:187`); folds in P2 bug [`docs/tw-stock-demo/bugs/2026-11-30-tw-stock-demo-stat-panels-no-data-under-30-day-range.md`](../tw-stock-demo/bugs/2026-11-30-tw-stock-demo-stat-panels-no-data-under-30-day-range.md)
**Approval:** operator 2026-11-30 — "can you write 0.0.4 spec, and have fable to review it"; split: "can you split plan up and dispatch across Luna and Flash" (Flash unavailable: agy auth failed 2026-11-30 ~18:55 PST, all children to Luna)
**Repo / branch:** `wilddog64/tw-stock-demo`, task branches from `v0.0.4` (Claude cuts `v0.0.4` from `main` at `4f458f5` before dispatch)
**Risk:** low (one dashboard JSON file, its tests and docs; no poller, SQL schema, manifest or cluster change)
**Implementer:** Luna (codex, `gpt-6-luna`), three children. **Verifier:** Claude, from each child's `## Acceptance` and this parent's.
**Filed:** 2026-11-30
**Intent approved:** operator, 2026-11-30
**Intent approval words:** "approved" (rev 2 intents as shown 18:57 PST; rev 1 "intents approve")
**Review:** Fable blind review 2026-11-30 ~18:56 PST; blocker reproduced by Claude with promtool 3.1.0 on m4 (spec expression returned 100/+2 where 95/−3 was right)

## Children (no file shared between children; each spec is self-contained)

| Child | Spec | Files | Order |
|---|---|---|---|
| a | [`tw-stock-demo-v0.0.4a-dashboard.md`](tw-stock-demo-v0.0.4a-dashboard.md) | `dashboards/tw-stock-demo.json`, `tests/test_assets.py` | first |
| c | [`tw-stock-demo-v0.0.4c-docs.md`](tw-stock-demo-v0.0.4c-docs.md) | `docs/data-model.md`, `docs/development.md`, `docs/operations.md`, `README.md`, `CHANGELOG.md` | parallel with a |
| b | [`tw-stock-demo-v0.0.4b-query-tests.md`](tw-stock-demo-v0.0.4b-query-tests.md) | `tests/test_sql.py`, `tests/test_promql.py` (new) | after a lands (runs a's queries) |

## Why

1. Taiwan convention is red candle = up, green = down; Grafana's candlestick default is the reverse.
2. The SQL computes MA5/MA20/MA60 but the panel does not draw them (`includeAllFields` defaults to `false`). MA10 is missing.
3. Live tiles (P2 bug): No data on the 30-day range for up to one step after a poller restart; one series per pod with
   every label as a title on short ranges (operator screenshots 2026-11-30 18:40 and ~18:45 PST).
4. The picker shows bare codes; the friend wants `2330 台積電`.
5. No `uid` (unstable share link), no default `time` (opens on 6 hours, daily panels empty), stat colors are Grafana
   defaults (green base, red at 80: 0050 at 98.85 renders red regardless of direction).

### Proof of external behaviour (Grafana 12.4.15, hub image `grafana/grafana:12.4.15@sha256:2894082f…`, read 2026-11-30 from m4)

- `public/app/plugins/panel/candlestick/panelcfg.cue` at `v12.4.15`: `mode: "candles+volume" | "candles" | "volume"`;
  `colorStrategy: "open-close" | "close-close"`; `colors: { up: *"green", down: *"red", flat: *"gray" }`;
  `includeAllFields?: bool | *false`; `fields: { open?, high?, low?, close?, volume? }`. `fields.ts:231-235` sends all
  non-time fields when `includeAllFields` is true; field config is `GraphFieldConfig` (`custom.lineWidth` valid).
- `docs/sources/datasources/postgres/template-variables/index.md` at `v12.4.15`: legacy `__text` / `__value` columns
  supported (`grafana-sql/src/ResponseParser.ts`); text values should be unique.
- SQL annotation `target` with `rawSql` accepted (`grafana-sql/src/utils/migration.ts`); time + string columns map to
  time and text (`standardAnnotationSupport.ts:103-124`); filter `{exclude, ids}`. The marker is a vertical line with
  hover text, not a price label.
- `$__timeFilter(col)` expands to `col BETWEEN '<RFC3339Nano>' AND '<RFC3339Nano>'`
  (`grafana-postgresql-datasource/macros.go:203`); child b proves a `date` column accepts it in real Postgres.
- Prometheus `instant: true, range: false` runs only the instant query (`promlib/models/query.go:264`), evaluated at the
  range's `to`, unaligned (`promlib/client/client.go:58-64`); for `now`-relative ranges that is now. Range queries align
  the end to the step (hub `query_range` 2026-11-30 18:42 PST: aligned end → 0 points for the new series).
- PromQL selection: `max by (code)(last_over_time(M[3d]))` returns the highest value across pods, not the newest
  (promtool 3.1.0 on m4: old pod 100/+2 stale, new pod 95/−3 → 100/+2). The newest-sample expression below returned
  95/−3, and 95 for two dead pods with no live one.
- Dashboard `uid` added to a provisioned file that had none: not proven; E4 (operator search screenshot) checks for exactly one dashboard and E5 for no
  provisioning error after promote (rollback: `make hub-rollback`).

## Contract (shared by the children)

**Live-tile expression**, with `M` = `tw_stock_last_price` (panel 4) or `tw_stock_change_percent` (panel 5):

```
max by (code) (last_over_time(M{code="$code"}[3d]) and (max_over_time(timestamp(M{code="$code"})[3d:1m]) == on (code) group_left () max by (code) (max_over_time(timestamp(M{code="$code"})[3d:1m]))))
```

Market open (panel 6): `max(tw_stock_market_open)`. All three targets `"instant": true, "range": false`.

**Panel layout (`gridPos` x,y w×h):** K-line 0,0 16×9; Volume 0,9 16×4; Institutional net flows 16,0 8×13;
Valuation 0,13 8×8; Last price 8,13 6×5; Change percent 14,13 6×5; Market open 20,13 4×5.

**Query locations in the JSON** (child b reads them from here): K-line = panel with `type == "candlestick"`,
`targets[0].rawSql`; Volume = panel titled `"Volume"`, `targets[0].rawSql`; annotation =
`annotations.list[name == "Low"].target.rawSql`; variable = `templating.list[name == "code"].query`; live tiles =
panels titled `"Last price"`, `"Change percent"`, `"Market open"`, `targets[0].expr`.

## Acceptance (integration, whole feature)

```yaml
must:
  - id: V4-M1
    text: the K-line shows red candles for up days and green for down days, with MA5, MA10, MA20 and MA60 lines
  - id: V4-M2
    text: volume has its own pane under the K-line, red bars on up days and green on down days
  - id: V4-M3
    text: the lowest low in the visible range carries one annotation line on the K-line
  - id: V4-M4
    text: Last price, Change percent and Market open each show one readable number on any now-relative range, including right after a poller rollout and after a restart while the market is closed
  - id: V4-M5
    text: the code picker shows code plus Chinese name once names are loaded; the K-line, Volume, flows, annotation and live tiles follow it (Valuation keeps listing every code)
  - id: V4-M6
    text: the dashboard has a fixed uid, opens on the last 6 months, and shows dates in Asia/Taipei
must_not:
  - id: V4-N1
    text: a live tile shows No data on the 30-day range while Prometheus has a value for that code within 3 days
  - id: V4-N2
    text: a live tile shows more than one value when two poller pods' series are in range
  - id: V4-N3
    text: the candlestick uses Grafana's default green-up / red-down colors
  - id: V4-N4
    text: a live tile shows an older pod's value when a newer sample exists
evidence:
  - id: V4-E1
    proves: [V4-M1, V4-M2, V4-M3, V4-M4, V4-M5, V4-M6, V4-N1, V4-N2, V4-N3]
    kind: offline
    command: child a — make test && make lint; every new assertion red on main's dashboard JSON (Claude)
    intent: >-
      Checks of the dashboard file prove the Taiwan colors, all four moving averages, the separate volume pane, the
      low-point marker, the fixed link, the 6-month default, and that every live tile asks for one current value.
      These same checks fail on today's dashboard.
  - id: V4-E2
    proves: [V4-M1, V4-M2, V4-M3, V4-M5, V4-N4]
    kind: offline
    command: child b — make test-sql (docker, Claude on m4) and pytest tests/test_promql.py with promtool 3.1.0 (Claude on m4)
    intent: >-
      The dashboard's actual queries run on a real database and a real Prometheus evaluator: moving averages are
      correct, a down day's volume lands in the green series, the marker picks the lowest day in range, the picker
      shows "2330 台積電", and after a pod rollout the price tile shows the newest price, not the higher one.
  - id: V4-E3
    proves: [V4-M1, V4-M3, V4-N1, V4-N2, V4-N3, V4-N4]
    kind: offline
    command: Claude mutants (a) drop instant on Last price, (b) replace the newest-sample filter with plain max by (code), (c) colors back to default, (d) remove ma10, (e) drop the annotation LIMIT 1; each must fail make test, make test-sql or tests/test_promql.py
    intent: >-
      I break each rule on purpose and confirm a test catches it.
  - id: V4-E4
    proves: [V4-M1, V4-M2, V4-M3, V4-M4, V4-M5, V4-M6, V4-N1, V4-N2, V4-N3]
    kind: live
    command: after merge, pin bump and promote, operator opens the dashboard by its fixed link on Last 30 days and Last 1 hour, at least once within an hour of a stock-demo-live rollout, plus the Dashboards search for "Taiwan", and sends screenshots; Claude reads them
    intent: >-
      You open the new link and see red-up candles with four MA lines, a volume pane, a vertical marker line on the
      lowest day (hover shows "Low …"), Chinese names in the picker, and one clear number in each live tile on both a
      30-day and a 1-hour range, including right after a restart; searching "Taiwan" lists the dashboard once.
  - id: V4-E5
    proves: [V4-M4, V4-N2, V4-N4]
    kind: live
    command: Claude, read-only on the hub after promote — instant query of the exact panel 4/5 expressions (code 0050) returns one sample equal to the live pod's /metrics value while count(last_over_time(tw_stock_last_price{code="0050"}[3d])) >= 2 (positive control; if only one series remains, operator runs a rollout restart of stock-demo-live first); the Grafana container log since the promote has no provisioning error for tw-stock-demo.json (the viewer token is 401, so no API search)
    intent: >-
      On the hub itself I confirm each tile's query returns exactly one number, the live pod's current price, even
      while an older pod's series is still stored, and that Grafana loaded the new dashboard without errors.
interface:
  - dashboards/tw-stock-demo.json
```
