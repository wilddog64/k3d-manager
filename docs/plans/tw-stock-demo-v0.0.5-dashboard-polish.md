# tw-stock-demo v0.0.5 — dashboard polish: Valuation renders, Taipei-time label, thousands separators, MA warm-up, neutral unchanged

**Status:** LIVE-VERIFIED — tw-stock-demo v0.0.5 (`de51e5c`) on the hub via deploy/hub `52e7254a` (2026-12-01): Claude read-only checks plus operator screenshot and Grafana search (evidence ~/.local/share/k3d-manager/evidence/v0.0.5/tsd-v005-live-screenshot.txt); was: LANDED — tw-stock-demo `5103ff4` on `v0.0.5` (2026-12-01, dispatch `tsd-v005-dashboard-polish`, Luna); offline-verified by Claude (make test/lint, make test-sql 3 passed 0 skipped, red on v0.0.4, 17/17 E1 + 7/7 E5 mutants killed, V5-E2 and V5-E6 Grafana 12.4.15 container checks pass); live V5-E3/E7 after the v0.0.5 PR merge and hub-deploy
**Fixes:** P2 [`docs/tw-stock-demo/bugs/2026-12-01-tw-stock-demo-valuation-panel-errors-once-data-arrives.md`](../tw-stock-demo/bugs/2026-12-01-tw-stock-demo-valuation-panel-errors-once-data-arrives.md) (its "Scope notes for the v0.0.5 patch" list the operator's items)
**Approval:** operator 2026-12-01 — "go ahead to write spec, and have Fable to review. send me intents after that"; extras 2026-12-01 — "Hide MA until full window, Neutral unchanged colour, Deeper backfill" (deeper backfill is child spec [`tw-stock-demo-v0.0.5b-deeper-backfill.md`](tw-stock-demo-v0.0.5b-deeper-backfill.md)); weekend gaps — "Keep calendar axis (Recommended)"
**Project / version:** OOB `tw-stock-demo`, `v0.0.5` (patch: bug fix plus display polish the operator asked for)
**Repo / branch:** `wilddog64/tw-stock-demo`, branch `v0.0.5` cut from `main` at `9c3d5255` (PR #5 merge, tag `v0.0.4`)
**Risk:** low (dashboard JSON, tests, docs; no loader, SQL schema or manifest change)
**Worker:** Luna
**Implementer:** Luna (codex, `gpt-6-luna`). **Verifier:** Claude, from `## Acceptance` only.
**Intent approved:** operator, 2026-12-01
**Approval words:** E1-E4 (rev 2, "Approve and dispatch"); E5-E7 (rev 4, "Approve and dispatch both")
**Intent approval words:** "Approve and dispatch" (E1-E4)
**Filed:** 2026-12-01

## Why

1. **Valuation panel errors on the hub** (operator screenshot 2026-12-01: "No data" with a red warning). Proven on m4-air,
   2026-12-01 with throwaway containers:
   - `grafana/grafana:12.4.15` (image digest `sha256:2894082f…7e`, created 2026-11-10; `/api/health` reports version
     `12.4.15`, commit `22e86c4f`);
   - `postgres:17-alpine`, seeded by the script under Evidence (3-row `valuation`).
   The v0.0.4 dashboard was provisioned from file, and each panel's own target was sent to `POST /api/ds/query`.
   (The public tag `v12.4.15` peels to `9689e9f4` "Release: 12.4.15", 2026-11-10; the image's build commit `22e86c4f`
   is not in the public repo — a security release built from a non-public branch. Source cites below are at the
   public tag.)
   - panel 3 as shipped (target `{rawSql}` only): HTTP 500, error text
     `db has no time column: time column is missing; make sure your data includes a time column for time series format or switch to a table format that doesn't require it`;
   - the same target plus `"rawQuery": true, "format": "table"`: HTTP 200, fields `code, trade_date, pe, dividend_yield,
     pb`, 3 rows;
   - the shipped target against zero rows (`WHERE false`): HTTP 200, no error — why the panel looked fine until the first
     daily job wrote rows;
   - panel 2 (Institutional net flows, also `{rawSql}` only): HTTP 200 as shipped (it selects `trade_date AS time`), and
     identical fields with `"rawQuery": true, "format": "table"`. It works today by luck of its column alias; this patch
     makes it explicit like panels 1 and 7.
2. **"CST" is confusing.** The dashboard uses `"timezone": "Asia/Taipei"` (`dashboards/tw-stock-demo.json:403`), which
   Grafana's time picker labels `CST` (China/Taiwan Standard Time, UTC+8). The operator read it as US Central ("That's
   confusing"). The zone must stay, because daily bars must fall on Taipei trading dates. Only the wording changes.
3. **Big numbers are hard to read** (operator: "can we add , to make number easy to read?"; the net flows axis shows
   `45000000`). Grafana 12.4.15 has the unit `locale` (`packages/grafana-data/src/valueFormats/categories.ts:104-106`;
   formatter `valueFormats.ts:174-181`: `value.toLocaleString(undefined, …)`, so it follows the **viewer's browser
   locale**). Node 26.13.1 on m4-air: `(45000000).toLocaleString()` → `45,000,000` for `en-US`, `zh-TW` and the
   default locale; `-3100000` → `-3,100,000`. A `de-DE` browser would show `45.000.000`.

4. **Moving averages start too early** (operator extra, 2026-12-01: "Hide MA until full window"). The K-line SQL
   (`dashboards/tw-stock-demo.json`, panel 1) uses `avg(close) OVER (ORDER BY trade_date ROWS BETWEEN N-1 PRECEDING AND
   CURRENT ROW)`. Over the first N-1 bars of history the window is short, so "MA60" there averages 1..59 bars and hugs
   the price. Proven in throwaway `grafana/grafana:12.4.15` + `postgres:17-alpine`, m4-air, 2026-12-01, 90 weekday bars
   for 2330 from 2026-07-01, `POST /api/ds/query` with panel 1's target:
   - v0.0.4: the first non-null bar is 1 for ma5, ma10, ma20 and ma60;
   - rev 3 SQL (Change 6): the first non-null bar is 5, 10, 20 and 60; the columns are the same 9
     (`time, open, high, low, close, ma5, ma10, ma20, ma60`); ma60 at bar 60 is `1030.5` in both, so full-window values
     are unchanged.
   Headless Chrome render of `/d-solo/…?panelId=1` (Playwright 1.58.2, Chrome channel): v0.0.4 draws all four lines
   from 07/01; rev 3 draws the candles from 07/01, ma5/ma10/ma20 from their 5th/10th/20th bar and ma60 from about
   09/22 (bar 60). The candlestick panel renders with the leading nulls; there is no error and no gap inside a line.
5. **Unchanged shows red** (operator extra: "Neutral unchanged colour"; Taiwan convention: up red, down green,
   unchanged neutral). Panel 5 "Change percent" thresholds are green below 0 and red from 0 (`steps: [{green, null},
   {red, 0}]`), so exactly 0 is red. In Grafana 12.4.15 a value mapping's colour wins over thresholds:
   `packages/grafana-data/src/field/displayProcessor.ts:105-113` applies `mappingResult.color`, and the threshold colour
   is used only `if (color == null)` (`:170-172`). A ValueToText mapping is looked up as `vm.options[value]`
   (`packages/grafana-data/src/utils/valueMappings.ts:16-24`), so the key `"0"` matches the number 0. The live
   exporter computes `(last - prev) / prev * 100` with `Decimal` (`stockdemo/parse.py:115`) or the same formula
   (`stockdemo/live.py:30-33`), so an unchanged price yields exactly 0. Same containers, a test dashboard with three
   copies of panel 5 on the built-in TestData datasource (values 0, 0.85, -1.2), headless Chrome, dark theme:
   - v0.0.4 config: `0.00%` red, `0.85%` red, `-1.20%` green;
   - with the Change 7 mapping: `0.00%` in the neutral text colour (light gray on dark), `0.85%` red, `-1.20%` green.

**Proof the fixed dashboard loads cleanly** (same containers, 2026-12-01): the candidate JSON from Changes 1-3 was written over
the provisioned file in place (same path, same uid). It reloaded within one poll:
- `GET /api/dashboards/uid/tw-stock-demo` returns the new description;
- `GET /api/search?query=Taiwan` returns exactly one hit (`tw-stock-demo`);
- panels 2 and 3 query HTTP 200 with rows;
- panels 7 and 2 store `unit: locale`.
The duplicate-dashboard bug from v0.0.4 needs a uid *added* to an already-provisioned file. Here the uid is unchanged,
so editing the same file is safe.

## Out of scope: removing weekend gaps (operator decision 2026-12-01: "Keep calendar axis (Recommended)")

The operator asked to remove Saturday/Sunday from the charts; after the findings below they chose to keep the calendar
axis, so there is no weekend change in v0.0.5. **No mechanism in Grafana 12.4.15 does this for the candlestick
panel**:
- **The data has no weekends.** The K-line and Volume frames contain weekdays only (container query 2026-12-01: 20
  rows, Mon-Fri, first field type `time`). The gaps come from the time axis spacing calendar days.
- **No candlestick option.** At `v12.4.15` (`public/app/plugins/panel/candlestick/panelcfg.cue`) the options are
  `mode`, `candleStyle`, `colorStrategy`, `fields`, `colors`, `includeAllFields` plus legend/tooltip/annotations. None
  sets the axis or gaps.
- **The candlestick needs a time field.** `fields.ts:133-137` returns `null` (no data) when the frame has no
  `FieldType.time`, so a category/string x-axis cannot be fed to it.
- **Ordinal scale does not apply.** `ScaleDistribution.Ordinal` exists (`common.gen.ts:262-267`), but it is a per-field
  (y) scale in time series panels; the x scale stays time.
- **Trend panel has no candles.** It takes a numeric `xField` (`trend/panelcfg.cue`; `TrendPanel.tsx:40-42`), so a
  trading-day index would remove gaps for lines and bars, but not for candles.
- **Fake dates: rejected.** Remapping trading days to consecutive fake dates in SQL removes the gaps but labels candles
  with wrong dates.
- **A third-party panel can do it.** Business Charts (`volkovlabs-echarts-panel`) 7.3.0, community-signed,
  `grafanaDependency >=12.3.0` (grafana.com API, 2026-12-01), draws ECharts candlesticks on a category axis. It would
  add a plugin to the hub Grafana (k3d-manager observability values) and JavaScript to the dashboard. No plugin is
  installed today (grep of `scripts/etc` for `plugins:`/`GF_INSTALL_PLUGINS`: none). That would be a separate plan.

## How to edit the JSON (applies to Changes 1-3, 6-7)

- Hand-edit `dashboards/tw-stock-demo.json`, or use a tool that reproduces the file byte-for-byte except for the
  changed keys.
- Keep:
  - 2-space indent;
  - UTF-8 as is: the title contains `—` and the file has no `\u` escapes, so no `ensure_ascii` escaping;
  - the trailing newline as it is now (the file ends with `}` + newline);
  - the existing key order.
- Do not change `"version": 2`.
- A new `description` key goes on the line directly after the panel's (or the dashboard's) `title`.

## Change 1 — Postgres targets declare table format (`dashboards/tw-stock-demo.json`)

Panel 3 "Valuation" (`:236-246`) and panel 2 "Institutional net flows" (`:208-219`): each has a single target. Add
`"rawQuery": true` and `"format": "table"` before `rawSql`, in the same order as panels 1 and 7 (`:34-37`, `:154-157`).
`rawSql` text is unchanged.

## Change 2 — Taipei-time wording (`dashboards/tw-stock-demo.json`)

Keep `"timezone": "Asia/Taipei"`. Exact strings:
- **Panels 1 (K-line), 7 (Volume) and 2 (Institutional net flows):** `"description"` equal to
  `Times are Taipei time (UTC+8); Grafana's time picker shows this zone as CST.` (Grafana shows it in the panel's info
  icon).
- **Dashboard (new top-level `"description"`):** equal to
  `Delayed Taiwan stock data for demonstration. Times are Taipei time (UTC+8); Grafana's time picker shows this zone as CST.`
Titles stay exactly as they are.

## Change 3 — thousands separators (`dashboards/tw-stock-demo.json`)

Panels 2 and 7: add `"unit": "locale"` in `fieldConfig.defaults`, as a sibling of the existing `custom` object (after
it). Keep `custom` and the overrides unchanged.

## Change 4 — tests (`tests/test_assets.py`)

Add one test, `test_dashboard_v005_polish`, reading `dashboards/tw-stock-demo.json`. Use module-level constants for the
strings so the assertions compare by equality:
- **Positive control:** the set of panel ids whose `datasource.uid == "tw-stock-pg"` equals `{1, 7, 2, 3}`.
- **Table format on every Postgres query:** each target of each such panel, and the `Low` annotation's `target`, has
  `rawQuery is True` and `format == "table"`. Iterate the panels; do not list ids for this check.
- **SQL unchanged:** the `rawSql` of panel 3 equals exactly
  `SELECT DISTINCT ON (code) code, trade_date, pe, dividend_yield, pb FROM valuation ORDER BY code, trade_date DESC`,
  and the `rawSql` of panel 2 equals exactly
  `SELECT trade_date AS time, foreign_net, trust_net, dealer_net FROM inst_flow WHERE code=${code:sqlstring} ORDER BY trade_date`.
  These are the v0.0.4 strings; no other test reads panel 2/3 SQL.
- **Comma unit:** panels 2 and 7 have `fieldConfig.defaults.unit == "locale"`.
- **Taipei wording:** panels 1, 7 and 2 have `description` equal to the panel sentence, and the dashboard
  `description` equals the dashboard sentence. Both comparisons are equality, not substring.
- **Names:** the titles of panels 1, 7, 2 and 3 equal `K-line`, `Volume`, `Institutional net flows` and `Valuation`.
  The dashboard title equals `Taiwan Stock Demo — delayed data for demonstration`.
Existing tests stay as they are (`test_dashboard_v004a_features` still asserts timezone, uid, grid and options).

## Change 5 — docs

- **`docs/data-model.md:47`:** after "timezone `Asia/Taipei`", add: "(the time picker shows it as CST, which here
  means Taipei time, UTC+8; the dashboard and the time-axis panels say so in their descriptions)". In the panel table,
  add "; numbers with thousands separators in the viewer's browser locale (for example 45,000,000)" to the Volume row
  (`:55`) and the Institutional net flows row (`:57`).
- **`docs/operations.md`:** add a troubleshooting row after `:67` ("Valuation or flows panel empty"):
  "Valuation shows a red warning (`db has no time column`) | a Postgres target without `format: table`; fixed in
  v0.0.5 — every Postgres target declares it and `tests/test_assets.py` checks."
- **`CHANGELOG.md`:** change `## v0.0.4 (unreleased)` to `## v0.0.4 (2026-12-01)`. Above it, add
  `## v0.0.5 (unreleased)` with: "Valuation panel renders (table query format); Taipei-time note; thousands separators
  on volume and institutional flows; each moving average starts once its window is full; unchanged price shows in a
  neutral colour; deeper backfill so the default 6-month view starts with full history (0.0.5b)."

## Change 6 — hide each MA until its window is full (`dashboards/tw-stock-demo.json`, `tests/test_assets.py`, `tests/test_sql.py`)

Panel 1 (K-line) `rawSql`. Keep the `bars` CTE text exactly as it is, including the four `avg(close) OVER (ORDER BY
trade_date ROWS BETWEEN … PRECEDING AND CURRENT ROW) AS maN` expressions (the v0.0.4 window-size assertion at
`tests/test_assets.py:172-173` reads them). Make two edits only:
- in the CTE, replace `AS ma60 FROM daily_bar` with `AS ma60, row_number() OVER (ORDER BY trade_date) AS n FROM daily_bar`;
- replace the final `SELECT * FROM bars ORDER BY time` with
  `SELECT time, open, high, low, close, CASE WHEN n >= 5 THEN ma5 END AS ma5, CASE WHEN n >= 10 THEN ma10 END AS ma10, CASE WHEN n >= 20 THEN ma20 END AS ma20, CASE WHEN n >= 60 THEN ma60 END AS ma60 FROM bars ORDER BY time`.
The full result must be exactly:

```
WITH bars AS (SELECT trade_date AS time, open, high, low, close, avg(close) OVER (ORDER BY trade_date ROWS BETWEEN 4 PRECEDING AND CURRENT ROW) AS ma5, avg(close) OVER (ORDER BY trade_date ROWS BETWEEN 9 PRECEDING AND CURRENT ROW) AS ma10, avg(close) OVER (ORDER BY trade_date ROWS BETWEEN 19 PRECEDING AND CURRENT ROW) AS ma20, avg(close) OVER (ORDER BY trade_date ROWS BETWEEN 59 PRECEDING AND CURRENT ROW) AS ma60, row_number() OVER (ORDER BY trade_date) AS n FROM daily_bar WHERE code = ${code:sqlstring}) SELECT time, open, high, low, close, CASE WHEN n >= 5 THEN ma5 END AS ma5, CASE WHEN n >= 10 THEN ma10 END AS ma10, CASE WHEN n >= 20 THEN ma20 END AS ma20, CASE WHEN n >= 60 THEN ma60 END AS ma60 FROM bars ORDER BY time
```

`n` must not be selected by the outer query: the candlestick has `includeAllFields: true` and would draw it as a line.
`n` counts bars over the code's whole history (not the visible range), so a line starts at the code's Nth stored bar,
the same rule as "window full".

Tests:
- `tests/test_assets.py`, new test `test_dashboard_v005_ma_and_unchanged`: panel 1 `rawSql` equals the exact string
  above (module constant).
- `tests/test_sql.py` `test_dashboard_sql_against_postgres` (fixture rows at `:165-177`: 2026-10-20 then 12 November
  weekdays, so 13 bars for 2330). Keep every existing assertion and add, on the `kline` rows ordered by time:
  - `ma5` (column 5) is empty (`""` in `psql -At` output) for the first 4 rows and equals
    `(100 + closes[0] + closes[1] + closes[2] + closes[3]) / 5` on row 5 (`dates[3]`);
  - `ma10` (column 6) is empty for the first 9 rows and non-empty from row 10;
  - `ma20` (column 7) and `ma60` (column 8) are empty on all 13 rows.
  The existing `:190-193` checks (`dates[4]`, `dates[5]`, `dates[9]`, `dates[10]`) stay true, because those are rows
  6, 7, 11 and 12 of the history.

## Change 7 — neutral colour for unchanged (`dashboards/tw-stock-demo.json`, `tests/test_assets.py`)

Panel 5 (Change percent) `fieldConfig.defaults`: add, after `thresholds`,
`"mappings": [{"type": "value", "options": {"0": {"color": "text", "index": 0}}}]`. Do not change `thresholds`
(`test_dashboard_v004a_features` asserts them), `colorMode: value`, `unit` or `decimals`. `text` is Grafana's
theme text colour: light gray on dark, near-black on light.

Test, in `test_dashboard_v005_ma_and_unchanged`: panel 5 `fieldConfig.defaults.mappings` equals exactly that list.

Docs for Changes 6-7 (`docs/data-model.md`):
- K-line row (`:54`): append "; each MA line starts once its window is full (MA60 from the 60th stored bar)";
- Change percent row (`:60`): replace "green below 0, red at or above 0" with "green below 0, red above 0, neutral text
  colour at exactly 0 (unchanged)".

## What NOT to Do

- Touch only the files in `## Files`.
- Do not change `timezone`, `uid`, `version`, any title, any `rawSql` except panel 1's (Change 6), `gridPos`, the
  candlestick options, panel 5 `thresholds`, `kustomization.yaml`, `stockdemo/`, `sql/`, `deploy/`, `tests/test_promql.py`.
- In `tests/test_sql.py`, only add the Change 6 assertions; do not change its fixture rows or existing assertions.
- Do not touch `deploy/jobs.yaml`, `tests/test_export.py`, `docs/architecture.md`, `docs/data-sources.md`,
  `docs/development.md` (child spec
  0.0.5b edits them in parallel).
- Do not attempt the weekend-gap removal (no plugin, no fake dates, no Trend panel swap).
- Do not reformat or re-serialize the dashboard JSON (see "How to edit the JSON").
- Do not hard-code panel ids in the "every Postgres target" loop; read the panels from the JSON. No network.

## Files

| File | Change |
|---|---|
| `dashboards/tw-stock-demo.json` | edit (Changes 1-3: panels 1, 2, 3, 7 and top-level `description`; Change 6: panel 1 `rawSql`; Change 7: panel 5 `mappings`) |
| `tests/test_assets.py` | edit (Change 4: new `test_dashboard_v005_polish`; Changes 6-7: new `test_dashboard_v005_ma_and_unchanged`). Existing `test_dashboard`, `test_hub_ready_assets` and `test_dashboard_v004a_features` are unchanged and must still pass; `test_hub_ready_assets` compares the ConfigMap bytes to the JSON file, so it follows the edit. |
| `tests/test_sql.py` | edit (Change 6: added MA-null assertions in `test_dashboard_sql_against_postgres` only) |
| `docs/data-model.md` | edit (Change 5: `:47`, `:55`, `:57`; Changes 6-7: `:54`, `:60`) |
| `docs/operations.md` | edit (Change 5: new row after `:67`) |
| `CHANGELOG.md` | edit (Change 5) |

## Contract readers

Grep of tw-stock-demo at `9c3d5255` for `tw-stock-demo.json`, `Asia/Taipei`, `Valuation`, `Institutional`, `title`,
2026-12-01.

**Dashboard file and ConfigMap**
- **writer:** `dashboards/tw-stock-demo.json` — edited.
- **ConfigMap:** `kustomization.yaml` generator `tw-stock-demo-dashboard-v2` / key `tw-stock-demo-v2.json`. Name and
  key are unchanged; content follows the file.
- **readers of the file path:** `tests/test_assets.py:41,102,104,154,157` (`:157` asserts timezone);
  `docs/architecture.md:30` names the file and ConfigMap (no change).

**Panel titles and types are a contract.** Tests select panels by them; all are unchanged here:
- `tests/test_promql.py:19-21` selects `Last price` and `Change percent` by title;
- `tests/test_sql.py:138-139` selects the candlestick by type and `Volume` by title and runs their `rawSql`. Volume's is
  unchanged; the candlestick's changes (Change 6), so this test is a reader of panel 1 SQL and gets the Change 6
  assertions;
- `tests/test_assets.py:169-174` reads panel 1 `rawSql`: no `volume`, the window sizes, and the `SELECT trade_date AS
  time, open, high, low, close,` prefix. All three still hold for the Change 6 string (container-checked);
- panel 5 readers: `tests/test_assets.py:198` (`live_tile_problems`, which checks targets only, not `mappings`),
  `:213-219` (options, decimals, unit, thresholds; unchanged) and `tests/test_promql.py:19-21` (selects it by title and
  reads `expr`; unchanged);
- `tests/test_assets.py:161,182` asserts the K-line and Volume titles.
No test reads panel 2 or panel 3 SQL before this patch (`tests/test_sql.py:137-142`). The new test pins both.

**Docs**
- `docs/data-model.md:47,54,55,57,60` — updated.
- `README.md:6,11` describes the panels generally — no change.

**Hub**
- The Grafana sidecar loads the ConfigMap by label. The file name and uid are the same, so Grafana updates the
  dashboard in place.
- k3d-manager pins the source at `scripts/etc/argocd/applicationsets/tw-stock-demo.yaml:30`. Claude bumps it after
  merge, not the worker.

## Acceptance

```yaml
must:
  - id: V5-M1
    text: the Valuation and Institutional net flows Postgres targets declare rawQuery true and format table, and their rawSql equals the v0.0.4 text
  - id: V5-M2
    text: panels 2 and 7 use unit locale
  - id: V5-M3
    text: panels 1, 7 and 2 and the dashboard carry the exact Taipei-time descriptions; timezone stays Asia/Taipei; uid, version, titles and grid are unchanged
  - id: V5-M4
    text: docs/data-model.md, docs/operations.md and CHANGELOG.md describe the change, including that separators follow the viewer's browser locale
  - id: V5-M5
    text: uid tw-stock-demo resolves to exactly one dashboard after the dashboard file is updated in place
  - id: V5-M6
    text: each K-line MA (ma5, ma10, ma20, ma60) is null until the code has N stored bars and equals the v0.0.4 window average from bar N on; the query still returns exactly the 9 columns time, open, high, low, close, ma5, ma10, ma20, ma60, and the candlestick still renders
  - id: V5-M7
    text: Change percent shows exactly 0 in the neutral theme text colour, above 0 in red and below 0 in green
must_not:
  - id: V5-N1
    text: a dashboard where any tw-stock-pg target (panels or the Low annotation) lacks rawQuery true or format table passes the tests (red on the v0.0.4 dashboard - panels 2 and 3)
  - id: V5-N2
    text: a dashboard where panel 2 or panel 7 has no unit locale passes the tests (red on v0.0.4)
  - id: V5-N3
    text: a dashboard whose panel 1, 7 or 2 description, or dashboard description, is missing or differs from the exact sentence passes the tests (red on v0.0.4)
  - id: V5-N4
    text: the Valuation panel query, run in Grafana 12.4.15 against a valuation table with 3 rows, returns an error (red on v0.0.4 - HTTP 500 "db has no time column")
  - id: V5-N5
    text: a K-line query that returns a moving average over fewer than N bars (the v0.0.4 behaviour), selects the helper column n, or changes a window size passes the tests (red on v0.0.4 - exact-string test and the test_sql null checks)
  - id: V5-N6
    text: a dashboard where Change percent 0 renders red (no exact-0 mapping, or a mapping key other than "0", or a colour other than text) passes the tests (red on v0.0.4)
evidence:
  - id: V5-E1
    proves: [V5-M1, V5-M2, V5-M3, V5-N1, V5-N2, V5-N3]
    kind: offline
    command: >-
      make test and make lint (Claude on m4). test_dashboard_v005_polish is red against the v0.0.4 dashboard file.
      Mutants on the fixed file — each must make test_dashboard_v005_polish itself fail (not only another test):
      drop format from panel 3; drop rawQuery from panel 3; drop format from panel 2; drop rawQuery from panel 2;
      drop format from the Low annotation target; append " LIMIT 10" to panel 3 rawSql; append " LIMIT 10" to panel 2
      rawSql; remove unit from panel 2; remove unit from panel 7; remove description from panel 1; remove description
      from panel 7; remove description from panel 2; replace panel 1 description with the bare substring
      "Taipei time (UTC+8)"; empty the dashboard description; rename the Valuation title; rename the Institutional net
      flows title; change panel 3 datasource uid to prometheus (positive control)
    intent: >-
      The dashboard tests now fail if a database panel loses its table setting or its query text changes, if the
      comma formatting or the exact Taipei-time note is dropped, or if a panel is renamed.
  - id: V5-E2
    proves: [V5-M1, V5-M5, V5-N4]
    kind: offline
    command: >-
      Claude runs the "V5-E2 container check" script under Evidence detail below, on m4 with docker and the images
      grafana/grafana:12.4.15 and postgres:17-alpine, once with the v0.0.4 dashboard and once with the built v0.0.5
      dashboard. Pass: with v0.0.5, panels 1, 2, 3 and 7 each return status 200 with no error key, and panel 3's frame
      has 3 rows. After the file is replaced in place, GET /api/search?query=Taiwan has exactly one hit, uid
      tw-stock-demo. With v0.0.4, panel 3 returns status 500 with an error containing "db has no time column".
    intent: >-
      In a real copy of the hub's Grafana, the Valuation table loads its rows instead of an error, and updating the
      dashboard file leaves exactly one dashboard.
  - id: V5-E3
    proves: [V5-M1, V5-M2, V5-M3, V5-M5]
    kind: live
    command: >-
      After the operator merges the v0.0.5 PR:
      (1) Claude bumps the tw-stock-demo pin (k3d-manager scripts/etc/argocd/applicationsets/tw-stock-demo.yaml:30)
      to the merge commit.
      (2) Claude runs make hub-promote-status to confirm what deploy/hub holds.
      (3) The operator runs make hub-deploy, twice if the known tag-push failure stops it.
      (4) Read-only checks by Claude through the operator's hub pane:
      ConfigMap tw-stock-demo-dashboard-v2 in stock-demo contains "format": "table" on the Valuation target;
      the Grafana dashboard sidecar log shows the tw-stock-demo-v2.json file written after the sync;
      Grafana shows the new dashboard description (GET /api/dashboards/uid/tw-stock-demo if a token is available,
      otherwise the operator's view of the dashboard info).
      (5) Operator screenshot of /d/tw-stock-demo showing: the Valuation table with rows for 2317, 2330 and 2454
      (0050 is an ETF and 6488 is OTC, so neither has valuation upstream); comma-separated numbers on the net flows
      and Volume axes (browser locale en-US or zh-TW); the K-line info icon text.
      (6) Grafana search "Taiwan" shows one dashboard.
    intent: >-
      On the hub, the Valuation table shows numbers and the charts say they are in Taipei time. Big numbers have commas
      in an English or Taiwanese browser; other browser languages use their own separator, for example 45.000.000 in
      German.
  - id: V5-E4
    proves: [V5-M4]
    kind: offline
    command: Claude reads the docs and CHANGELOG diff against Changes 1-3
    intent: >-
      The docs explain what CST means on this dashboard, that separators follow the browser language, and how to
      recognise the Valuation error if it ever returns.
  - id: V5-E5
    proves: [V5-M6, V5-M7, V5-N5, V5-N6]
    kind: offline
    command: >-
      make test, make test-sql (postgres:17-alpine container, REQUIRE_PSQL=1) and make lint (Claude on m4).
      test_dashboard_v005_ma_and_unchanged and the new test_sql assertions are red against the v0.0.4 dashboard.
      Mutants on the fixed file, each making a v0.0.5 test fail: outer SELECT back to SELECT * (n leaks, test_sql
      column count 9); CASE WHEN n >= 60 changed to n >= 59; CASE removed from ma20; window 59 PRECEDING changed to 58
      (also caught by test_dashboard_v004a_features); panel 5 mapping removed; mapping key "0" changed to "0.00";
      mapping colour changed to red. make test-sql must report 0 skipped (REQUIRE_PSQL=1 makes a skip a failure).
      The 13-bar test_sql fixture pins the ma5/ma10 boundaries behaviourally; the ma20/ma60 boundaries (n >= 20,
      n >= 60) are pinned only by the exact-string test_assets assertion, and V5-E6 is their behavioural proof
    intent: >-
      Pending operator approval. The tests now fail if a moving-average line starts before it has enough days of data,
      or if an unchanged price stops showing in the neutral colour.
  - id: V5-E6
    proves: [V5-M6, V5-M7]
    kind: offline
    command: >-
      Claude repeats the rev 3 container proof (Why items 4-5) with the built v0.0.5 dashboard: grafana/grafana:12.4.15
      + postgres:17-alpine with 90 weekday bars for 2330 from 2026-07-01 plus a TestData datasource; POST /api/ds/query
      with panel 1's target gives the first non-null bar 5/10/20/60 for ma5/ma10/ma20/ma60 and 9 columns; headless
      Chrome screenshots of the K-line (candles from bar 1, MA lines starting at their bars, no error) and of three
      copies of panel 5 on TestData values 0, 0.85, -1.2 (neutral, red, green); same render of the v0.0.4 config shows
      0 in red. The live exporter emits an unchanged price as exactly 0: stockdemo/parse.py:115 computes the change
      with Decimal and stockdemo/live.py:50-52 writes str(value), which is "0" for a zero Decimal change (checked
      on m4: (2280.00-2280.00)/2280.00*100 → '0'), so the mapping key "0" matches the hub's values
    intent: >-
      Pending operator approval. In a real copy of the hub's Grafana, each moving-average line begins only once it
      has a full window of days and the candles still draw; an unchanged price shows in gray-white instead of red.
  - id: V5-E7
    proves: [V5-M6, V5-M7]
    kind: live
    command: >-
      Same hub deploy as V5-E3. Claude, read-only through the operator's hub pane, runs panel 1's deployed rawSql
      (taken from ConfigMap tw-stock-demo-dashboard-v2) in stock-demo-pg-0 with ${code:sqlstring} replaced by '2330'
      and LIMIT 60 appended: ma5 is empty on rows 1-4 and set from row 5, and ma60 is empty on rows 1-59 and set on
      row 60. This holds however deep the history is, so it proves V5-M6 on the hub even after 0.0.5b makes the lines
      span the chart. Change percent: an unchanged code (live tile 0.00 %) shows in the neutral colour. If no code is
      unchanged at check time, Claude records the V5-E6 render as the proof and says so
    intent: >-
      Pending operator approval. On the hub, the moving averages no longer start with misleading values, and a stock
      that has not moved since yesterday shows in a neutral colour, Taiwan style.
interface:
  - dashboards/tw-stock-demo.json (uid tw-stock-demo, timezone Asia/Taipei, ConfigMap tw-stock-demo-dashboard-v2 key tw-stock-demo-v2.json unchanged)
```

## Evidence detail — V5-E2 container check (Claude runs it at verify; not a repo file)

Needs docker plus the images `grafana/grafana:12.4.15` and `postgres:17-alpine`. `DASH` is the dashboard JSON to test.
Notes on the request shape:
- `/api/ds/query` does not interpolate dashboard variables, so the script replaces `${code:sqlstring}` with `'2330'`.
- `$__timeFilter` and other SQL macros are expanded by the datasource from the request's `from`/`to`
  (`2026-06-01T00:00:00Z` to `2026-12-01T00:00:00Z`).
- The datasource is provisioned with uid `tw-stock-pg`, user `grafana_ro`, and a fixture password local to the
  container.

```bash
set -euo pipefail
W=$(mktemp -d); mkdir -p "$W/prov/datasources" "$W/prov/dashboards" "$W/dash"
cat > "$W/seed.sql" <<'SQL'
CREATE TABLE daily_bar (code text NOT NULL, trade_date date NOT NULL, open numeric NOT NULL, high numeric NOT NULL, low numeric NOT NULL, close numeric NOT NULL, volume bigint NOT NULL, value bigint NOT NULL, trades bigint NOT NULL, source text NOT NULL, PRIMARY KEY(code, trade_date));
CREATE TABLE valuation (code text NOT NULL, trade_date date NOT NULL, pe numeric, dividend_yield numeric, pb numeric, PRIMARY KEY(code, trade_date));
CREATE TABLE inst_flow (code text NOT NULL, trade_date date NOT NULL, foreign_net bigint NOT NULL, trust_net bigint NOT NULL, dealer_net bigint NOT NULL, total_net bigint NOT NULL, PRIMARY KEY(code, trade_date));
CREATE TABLE ticker (code text PRIMARY KEY, name text NOT NULL, market text NOT NULL);
INSERT INTO ticker VALUES ('2330','台積電','TWSE'),('2317','鴻海','TWSE'),('2454','聯發科','TWSE');
INSERT INTO daily_bar SELECT '2330', d::date, 2200+i, 2250+i, 2150+i, 2220+i*(-1)^i, 45000000+i*1000, 1, 1, 'fixture' FROM generate_series('2026-11-03'::date,'2026-11-30'::date,'1 day') WITH ORDINALITY AS g(d,i) WHERE extract(isodow from d) < 6;
INSERT INTO valuation VALUES ('2330','2026-11-28',22.1,1.8,6.2),('2317','2026-11-28',14.0,3.1,1.7),('2454','2026-11-28',19.5,3.4,4.9);
INSERT INTO inst_flow VALUES ('2330','2026-11-27',42500000,5600000,12300000,60400000),('2330','2026-11-28',-3100000,250000,900000,-1950000);
CREATE ROLE grafana_ro LOGIN PASSWORD 'fixture-ro';
GRANT SELECT ON ALL TABLES IN SCHEMA public TO grafana_ro;
SQL
cat > "$W/prov/datasources/pg.yaml" <<'YAML'
apiVersion: 1
datasources:
  - {name: tw-stock-pg, uid: tw-stock-pg, type: grafana-postgresql-datasource, url: v5e2-pg:5432, user: grafana_ro,
     jsonData: {database: stock, sslmode: disable, postgresVersion: 1700}, secureJsonData: {password: fixture-ro}}
YAML
printf 'apiVersion: 1\nproviders:\n  - {name: f, type: file, options: {path: /var/lib/grafana/dashboards}}\n' > "$W/prov/dashboards/d.yaml"
cp "$DASH" "$W/dash/tw-stock-demo.json"
docker network create v5e2 >/dev/null
docker run -d --name v5e2-pg --network v5e2 -e POSTGRES_PASSWORD=fixture-admin -e POSTGRES_DB=stock -v "$W/seed.sql:/docker-entrypoint-initdb.d/seed.sql:ro" postgres:17-alpine >/dev/null
docker run -d --name v5e2-graf --network v5e2 -p 13005:3000 -e GF_AUTH_ANONYMOUS_ENABLED=true -e GF_AUTH_ANONYMOUS_ORG_ROLE=Admin -v "$W/prov:/etc/grafana/provisioning" -v "$W/dash:/var/lib/grafana/dashboards" grafana/grafana:12.4.15 >/dev/null
until curl -sf localhost:13005/api/health >/dev/null; do sleep 1; done; sleep 5
python3 - "$W/dash/tw-stock-demo.json" <<'PY'
import json, sys, urllib.request, urllib.error
d = json.load(open(sys.argv[1]))
for p in d["panels"]:
    if (p.get("datasource") or {}).get("uid") != "tw-stock-pg": continue
    t = dict(p["targets"][0], refId="A", datasource={"type": "grafana-postgresql-datasource", "uid": "tw-stock-pg"})
    t["rawSql"] = t["rawSql"].replace("${code:sqlstring}", "'2330'")
    body = json.dumps({"queries": [t], "from": "2026-06-01T00:00:00Z", "to": "2026-12-01T00:00:00Z"}).encode()
    req = urllib.request.Request("http://localhost:13005/api/ds/query", data=body, headers={"Content-Type": "application/json"})
    try: r = json.load(urllib.request.urlopen(req))
    except urllib.error.HTTPError as e: r = json.load(e)
    a = r["results"]["A"]; fr = a.get("frames") or []
    rows = len(fr[0]["data"]["values"][0]) if fr and fr[0]["data"]["values"] else 0
    print(f"panel {p['id']} status={a.get('status')} error={a.get('error')!r} rows={rows}")
PY
cp "$DASH" "$W/dash/tw-stock-demo.json"; sleep 15
curl -s "localhost:13005/api/search?query=Taiwan" | python3 -c 'import json,sys; r=json.load(sys.stdin); print("search hits", len(r), [x["uid"] for x in r])'
docker rm -f v5e2-pg v5e2-graf >/dev/null; docker network rm v5e2 >/dev/null; rm -rf "$W"
```

For the in-place step, run with `DASH` set to the v0.0.4 file first, then copy the v0.0.5 file over it before the
search. Equivalently: change the `cp` before `sleep 15` to the other file. The rev 1 proof used this flow by hand.

## Pre-fix red record (Claude, m4-air, 2026-12-01)

The rev 1 assertions were run as a scratch script against `9c3d5255:dashboards/tw-stock-demo.json`:
- Postgres targets without table format: `[2, 3]` (N1 red);
- panels without `unit: locale`: `[2, 7]` (N2 red);
- Taipei sentence missing on `[1, 7, 2, dashboard]` (N3 red);
- timezone `Asia/Taipei`.
Against the candidate JSON from Changes 1-3, all three lists were empty. The rev 2 equality checks are strictly
stronger, and v0.0.4 has no `description` key anywhere, so N3 stays red.

N4: panel 3 as shipped → HTTP 500 `db has no time column…` (above).

Rev 3 additions (same day, containers above):
- **N5:** v0.0.4 panel 1 returns non-null ma5/ma10/ma20/ma60 from bar 1. That is red for the test_sql null checks;
  the exact-string test is red because the v0.0.4 SQL ends `SELECT * FROM bars ORDER BY time`.
- **N6:** v0.0.4 panel 5 has no `mappings` key and renders `0.00%` red in 12.4.15 (screenshot).
- **Positive controls:** with Changes 6-7, panel 1's first non-null bars are 5/10/20/60 with 9 columns, and panel 5
  renders 0 neutral.

## Review dispositions (Fable, rev 1 → rev 2, 2026-12-01)

Fable blind review, verdict NEEDS FIXES, no blocker. Fable confirmed the cites, the Grafana source claims, the
weekend-gap claim and the in-place update safety. All 12 findings adopted; Claude re-checked each cited line at
`9c3d5255`.

1. **E3 expected a 6488 valuation row — adopted.** 6488 is `otc` (`stockdemo/config.py:6`), and valuation comes only
   from TWSE `BWIBBU_ALL` (`stockdemo/export.py:12,50`). E3 now expects 2317, 2330 and 2454.
2. **Mutants already killed by the old test — adopted.** "timezone→browser" and "rename Volume" fail
   `test_dashboard_v004a_features` (`tests/test_assets.py:157,182`). Replaced with Valuation and Institutional net
   flows title renames. Every mutant must fail `test_dashboard_v005_polish` itself.
3. **Missing mutants — adopted.** Added: unit removed from panel 2; description removed from panels 7 and 2; format
   dropped from panel 2 and rawQuery from panel 3; a bare-substring description. Descriptions are now asserted by
   equality.
4. **"rawSql unchanged" had no evidence — adopted.** No test read panel 2/3 SQL (`tests/test_sql.py:137-142`). The new
   test pins both exact v0.0.4 strings, with LIMIT mutants.
5. **N4/E2 under-defined — adopted.** The full script, seed, substitution rules, datasource provisioning, pass
   criteria and the docker/images requirement are in "Evidence detail".
6. **Single-dashboard outcome not stated — adopted.** V5-M5 added; it is proved by E2 and E3.
7. **E3 hub checks not named — adopted.** E3 now lists `make hub-promote-status`, the ConfigMap `"format": "table"`
   check, the sidecar log, the dashboard description, the screenshot contents and the browser-locale condition.
8. **Worker ambiguities — adopted.** Added "How to edit the JSON" (indent, UTF-8 `—`, trailing newline, key order,
   `version` unchanged, description after title), the placement of `unit` beside `custom`, and the `{1, 7, 2, 3}`
   positive control. I checked at `9c3d5255`: there are no `\u` escapes and the file ends with `}` + newline.
9. **Titles are a contract — adopted.** Titles and types are listed as a contract (`test_promql.py:19-21`,
   `test_sql.py:138-139`), with `docs/architecture.md:30` and the test refs `:41,102,104,154,157`.
10. **Wrong data-model lines in Files — adopted.** The table rows are `:55` (Volume) and `:57` (net flows); checked.
11. **Browser locale — adopted.** `locale` follows the viewer's browser locale (`de-DE` → `45.000.000`). Noted in Why,
    Change 5, M4, and the E3/E4 intents.
12. **Tag vs build commit — adopted, with a correction.** The tag `v12.4.15` (tag object `c951b497`) peels to commit
    `9689e9f4` "Release: 12.4.15", not to the image's reported commit `22e86c4f`. `22e86c4f` is absent from the
    public repo (GitHub API 422, 2026-12-01): a security release built from a non-public branch. Why now gives the
    image digest, the build string, and the public tag commit used for the source cites.

## Review dispositions (Fable, rev 3 → rev 4, 2026-12-01)

Fable blind review of the rev 3 additions: NEEDS FIXES. Fable confirmed the SQL, mapping, tests and arithmetic. All
six findings adopted; Claude re-checked the cited lines at `9c3d5255`.

1. **E7 could not prove M6 on the hub — adopted.** With 0.0.5b's history the lines span the chart either way. E7 now
   runs panel 1's deployed SQL for 2330 with LIMIT 60 in `stock-demo-pg-0`: ma5 empty on rows 1-4, ma60 empty on rows
   1-59 and set on row 60.
2. **Stale contract readers — adopted.** `tests/test_sql.py:138-139` is now listed as a reader of the changed panel 1
   SQL. Added the panel 1 SQL readers `tests/test_assets.py:169-174` and the panel 5 readers `:198`, `:213-219` and
   `tests/test_promql.py:19-21`. The data-model lines are `:47,54,55,57,60`.
3. **Edit rules scope — adopted.** "How to edit the JSON" now applies to Changes 1-3 and 6-7.
4. **ma20/ma60 pinned only by string (nit) — adopted.** E5 says those boundaries are pinned by the exact-string test
   only; E6 is their behavioural proof.
5. **Skipped SQL tests (nit) — adopted.** E5 requires `make test-sql` with 0 skipped.
6. **Mapping proven only on TestData (nit) — adopted.** E6 adds that the exporter emits exactly `0` for an unchanged
   price (`stockdemo/parse.py:115`, `stockdemo/live.py:50-52`).

## Changes since rev 2 (operator extras, 2026-12-01)

- **Added:** Change 6 (MA warm-up), Change 7 (neutral unchanged), V5-M6/M7, V5-N5/N6, V5-E5-E7 (intents pending),
  `tests/test_sql.py` in Files, and the data-model rows `:54`, `:60`.
- **Unchanged:** E1-E4 and their approved intents; E3 still covers the original items.
- **Recorded:** the weekend decision. The open questions became Operator decisions.
- **Split out:** deeper backfill moved to child spec 0.0.5b. The CHANGELOG line names it, so 0.0.5b does not touch
  `CHANGELOG.md`.
- **No review yet:** rev 3 has not had a Fable review.

## Worker definition of done

`make test` green (report pass/skip counts and each skip reason; kustomize and promtool tests may skip in the sandbox),
`make lint` clean; run `make test-sql` if docker is available (else say so; Claude runs it at verify). The worktree `.git` is read-only: do not commit; list the changed files in your last message.

## Operator decisions (2026-12-01)

1. **Weekend gaps:** "Keep calendar axis (Recommended)" — no weekend change in v0.0.5 (see the Out of scope section).
2. **Neutral unchanged colour:** in v0.0.5 — Change 7.
3. **Hide each MA until its window is full:** in v0.0.5 — Change 6.
4. **Deeper backfill:** in v0.0.5 as child spec
   [`tw-stock-demo-v0.0.5b-deeper-backfill.md`](tw-stock-demo-v0.0.5b-deeper-backfill.md) (separate files, runs in
   parallel).
