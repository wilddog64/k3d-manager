# tw-stock-demo v0.0.5 — dashboard polish: Valuation renders, Taipei-time label, thousands separators

**Status:** SPEC WRITTEN — rev 1 (Claude, 2026-12-01), not dispatched; Fable blind review next, then intents
**Fixes:** P2 [`docs/tw-stock-demo/bugs/2026-12-01-tw-stock-demo-valuation-panel-errors-once-data-arrives.md`](../tw-stock-demo/bugs/2026-12-01-tw-stock-demo-valuation-panel-errors-once-data-arrives.md) (its "Scope notes for the v0.0.5 patch" list the operator's items)
**Approval:** operator 2026-12-01 — "go ahead to write spec, and have Fable to review. send me intents after that"
**Project / version:** OOB `tw-stock-demo`, `v0.0.5` (patch: bug fix plus display polish the operator asked for)
**Repo / branch:** `wilddog64/tw-stock-demo`, branch `v0.0.5` cut from `main` at `9c3d5255` (PR #5 merge, tag `v0.0.4`)
**Risk:** low (dashboard JSON, tests, docs; no loader, SQL schema or manifest change)
**Worker:** Luna
**Implementer:** Luna (codex, `gpt-6-luna`). **Verifier:** Claude, from `## Acceptance` only.
**Intent approved:** pending
**Filed:** 2026-12-01

## Why

1. **Valuation panel errors on the hub** (operator screenshot 2026-12-01: "No data" with a red warning). Proven on m4-air,
   2026-12-01, throwaway `grafana/grafana:12.4.15` (commit `22e86c4f`) + `postgres:17-alpine` with a 3-row `valuation`
   table and the v0.0.4 dashboard provisioned from file, querying `POST /api/ds/query` with each panel's own target:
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
   Grafana's time picker labels `CST` (China/Taiwan Standard Time, UTC+8); the operator read it as US Central ("That's
   confusing"). The zone must stay: daily bars must fall on Taipei trading dates. Only the wording changes.
3. **Big numbers are hard to read** (operator: "can we add , to make number easy to read?"; net flows axis shows
   `45000000`). Grafana 12.4.15 has the unit `locale` (`packages/grafana-data/src/valueFormats/categories.ts:104-106`,
   formatter `valueFormats.ts:174-181`: `value.toLocaleString(undefined, …)`). Node 26.13.1 on m4-air:
   `(45000000).toLocaleString()` → `45,000,000` for `en-US`, `zh-TW` and the default locale; `-3100000` → `-3,100,000`.

**Proof the fixed dashboard loads cleanly** (same containers, 2026-12-01): the candidate JSON from Changes 1-3 written over
the provisioned file in place (same path, same uid) reloads within one poll: `GET /api/dashboards/uid/tw-stock-demo`
returns the new description, `GET /api/search?query=Taiwan` returns exactly one hit (`tw-stock-demo`), panels 2 and 3
query HTTP 200 with rows, panel 7 and 2 store `unit: locale`. (The duplicate-dashboard bug from v0.0.4 needs a uid
*added* to an already-provisioned file; here the uid is unchanged, so editing the same file is safe.)

## Out of scope: removing weekend gaps (operator question 1)

The operator asked to remove Saturday/Sunday from the charts. **No mechanism in Grafana 12.4.15 does this for the
candlestick panel**, so it is not in the worker's scope:
- The K-line and Volume frames already contain weekdays only (container query 2026-12-01: 20 rows, Mon-Fri, first field
  type `time`); the gaps are the time axis spacing calendar days, not missing data.
- Candlestick options at `v12.4.15` (`public/app/plugins/panel/candlestick/panelcfg.cue`): `mode`, `candleStyle`,
  `colorStrategy`, `fields`, `colors`, `includeAllFields` plus legend/tooltip/annotations — no axis or gap option.
- The candlestick needs a time field: `fields.ts:133-137` returns `null` (no data) when the frame has no
  `FieldType.time`, so a category/string x-axis cannot be fed to it.
- `ScaleDistribution.Ordinal` exists (`common.gen.ts:262-267`) but is a per-field (y) scale in time series panels; the
  x scale stays time.
- The Trend panel takes a numeric `xField` (`trend/panelcfg.cue`; `TrendPanel.tsx:40-42`), so a trading-day index would
  remove gaps for lines and bars, but it has no candle mode.
- Remapping trading days to consecutive fake dates in SQL removes gaps but labels candles with wrong dates: rejected.
- A third-party panel can: Business Charts (`volkovlabs-echarts-panel`) 7.3.0, community-signed, `grafanaDependency
  >=12.3.0` (grafana.com API, 2026-12-01), draws ECharts candlesticks on a category axis. It adds a plugin to the hub
  Grafana (k3d-manager observability values) and JavaScript in the dashboard; no plugin is installed today (grep of
  `scripts/etc` for `plugins:`/`GF_INSTALL_PLUGINS`: none). That is a separate plan if wanted.

## Change 1 — Postgres targets declare table format (`dashboards/tw-stock-demo.json`)

Panel 3 "Valuation" (`:236-246`) and panel 2 "Institutional net flows" (`:208-219`): their single target gets
`"rawQuery": true` and `"format": "table"` next to `rawSql`, matching panels 1 and 7 (`:36`, `:156`). `rawSql` text is
unchanged.

## Change 2 — Taipei-time wording (`dashboards/tw-stock-demo.json`)

Keep `"timezone": "Asia/Taipei"`. Add the exact sentence
`Times are Taipei time (UTC+8); Grafana's time picker shows this zone as CST.`
- as panel `description` on panels 1 (K-line), 7 (Volume) and 2 (Institutional net flows) — Grafana shows it in the
  panel's info icon;
- at the end of a new top-level dashboard `description`:
  `Delayed Taiwan stock data for demonstration. Times are Taipei time (UTC+8); Grafana's time picker shows this zone as CST.`
Titles stay exactly as they are (`K-line`, `Volume`, `Institutional net flows`, dashboard title unchanged).

## Change 3 — thousands separators (`dashboards/tw-stock-demo.json`)

Panels 2 and 7: `fieldConfig.defaults.unit = "locale"` (keep the existing `custom` blocks and overrides).

## Change 4 — tests (`tests/test_assets.py`)

Add one test, `test_dashboard_v005_polish`, reading `dashboards/tw-stock-demo.json`:
- every target whose panel datasource uid is `tw-stock-pg`, and the `Low` annotation's target, has `rawQuery is True`
  and `format == "table"` (iterate all panels; do not list ids);
- panels 2 and 7 have `fieldConfig.defaults.unit == "locale"`;
- panels 1, 7 and 2 have a `description` containing `Taipei time (UTC+8)`, and the dashboard `description` contains it;
- `timezone == "Asia/Taipei"` and the titles of panels 1, 7, 2, 3 and the dashboard title equal their v0.0.4 values
  (`K-line`, `Volume`, `Institutional net flows`, `Valuation`, `Taiwan Stock Demo — delayed data for demonstration`).
Existing tests stay as they are (`test_dashboard_v004a_features` still asserts timezone, uid, grid and options).

## Change 5 — docs

- `docs/data-model.md:47`: after "timezone `Asia/Taipei`", add: "(the time picker shows it as CST, which here means
  Taipei time, UTC+8; the dashboard and the time-axis panels say so in their descriptions)". In the panel table, add
  "; numbers with thousands separators" to the Volume row (`:55`) and the Institutional net flows row (`:57`).
- `docs/operations.md:67` (troubleshooting row "Valuation or flows panel empty"): add a row "Valuation shows a red
  warning (`db has no time column`) | a Postgres target without `format: table`; fixed in v0.0.5 — every Postgres target
  declares it and `tests/test_assets.py` checks."
- `CHANGELOG.md`: change `## v0.0.4 (unreleased)` to `## v0.0.4 (2026-12-01)` and add above it
  `## v0.0.5 (unreleased)` with: "Valuation panel renders (table query format); Taipei-time note; thousands separators
  on volume and institutional flows."

## What NOT to Do

- Touch only the files in `## Files`. Do not change `timezone`, `uid`, any title, any `rawSql`, `gridPos`, the
  candlestick options, `kustomization.yaml`, `stockdemo/`, `sql/`, `deploy/`, `tests/test_sql.py`, `tests/test_promql.py`.
- Do not attempt the weekend-gap removal (no plugin, no fake dates, no Trend panel swap).
- Do not hard-code panel ids in the "every Postgres target" assertion; read the panels from the JSON. No network.

## Files

| File | Change |
|---|---|
| `dashboards/tw-stock-demo.json` | edit (Changes 1-3: panels 2, 3, 7, 1 and top-level `description`) |
| `tests/test_assets.py` | edit (Change 4: new `test_dashboard_v005_polish`; existing `test_dashboard`, `test_hub_ready_assets`, `test_dashboard_v004a_features` unchanged and must still pass — `test_hub_ready_assets` compares the ConfigMap bytes to the JSON file, so it follows the edit) |
| `docs/data-model.md` | edit (Change 5: `:47`, `:57-58`) |
| `docs/operations.md` | edit (Change 5: new row after `:67`) |
| `CHANGELOG.md` | edit (Change 5) |

## Contract readers

The dashboard JSON (grep of tw-stock-demo at `9c3d5255` for `tw-stock-demo.json`, `Asia/Taipei`, `Valuation`,
`Institutional`, 2026-12-01):
- writer: `dashboards/tw-stock-demo.json` — edited.
- readers in tw-stock-demo: `kustomization.yaml` generator `tw-stock-demo-dashboard-v2` / key `tw-stock-demo-v2.json`
  (name and key unchanged; content follows the file); `tests/test_assets.py:41,100-103,153-157`; `tests/test_promql.py`
  and `tests/test_sql.py` read panel queries by id, whose `rawSql` text is unchanged; `docs/data-model.md:47,57-58`
  (updated). `README.md:6,11` describe panels generally (no change).
- hub: the Grafana sidecar loads the ConfigMap by label; same file name and uid, so Grafana updates the dashboard in
  place. k3d-manager pins the source at `scripts/etc/argocd/applicationsets/tw-stock-demo.yaml:30` (Claude bumps it after
  merge; not the worker).

## Acceptance

```yaml
must:
  - id: V5-M1
    text: the Valuation and Institutional net flows Postgres targets declare rawQuery true and format table, and their rawSql is unchanged
  - id: V5-M2
    text: panels 2 and 7 use unit locale
  - id: V5-M3
    text: panels 1, 7 and 2 and the dashboard description say "Taipei time (UTC+8)"; timezone stays Asia/Taipei; uid, titles and grid are unchanged
  - id: V5-M4
    text: docs/data-model.md, docs/operations.md and CHANGELOG.md describe the change
must_not:
  - id: V5-N1
    text: a dashboard where any tw-stock-pg target (panels or the Low annotation) lacks rawQuery true or format table passes the tests (red on the v0.0.4 dashboard: panels 2 and 3)
  - id: V5-N2
    text: a dashboard where panel 2 or panel 7 has no unit locale passes the tests (red on v0.0.4)
  - id: V5-N3
    text: a dashboard missing the Taipei-time sentence on panel 1, 7 or 2 or in the dashboard description passes the tests (red on v0.0.4)
  - id: V5-N4
    text: the Valuation panel query, run in Grafana 12.4.15 against a valuation table with rows, returns an error (red on v0.0.4: HTTP 500 "db has no time column")
evidence:
  - id: V5-E1
    proves: [V5-M1, V5-M2, V5-M3, V5-N1, V5-N2, V5-N3]
    kind: offline
    command: make test and make lint (Claude on m4); the new test is red against the v0.0.4 dashboard file; mutants on the fixed file — drop format from panel 3's target, drop rawQuery from panel 2's target, drop format from the Low annotation target, remove unit locale from panel 7, remove the description from panel 1, empty the dashboard description, change timezone to browser, rename the Volume title — each makes tests/test_assets.py fail
    intent: >-
      The dashboard tests now fail if a database panel forgets its table setting, if the comma formatting or the
      Taipei-time note is dropped, or if the time zone or panel names change.
  - id: V5-E2
    proves: [V5-M1, V5-N4]
    kind: offline
    command: Claude provisions the built dashboard JSON in throwaway grafana/grafana:12.4.15 + postgres:17-alpine with 3 valuation rows, 2 inst_flow rows and 20 weekday daily_bar rows, and queries POST /api/ds/query with each Postgres panel's own target — panels 1, 2, 3 and 7 return HTTP 200 with rows (panel 3 has 3 rows); the v0.0.4 file returns HTTP 500 "db has no time column" for panel 3; GET /api/search?query=Taiwan returns one dashboard after the in-place file update
    intent: >-
      In a real copy of the hub's Grafana, the Valuation table loads its rows instead of an error, and updating the
      dashboard file leaves exactly one dashboard.
  - id: V5-E3
    proves: [V5-M1, V5-M2, V5-M3]
    kind: live
    command: after the operator merges the v0.0.5 PR, Claude bumps the tw-stock-demo pin (k3d-manager scripts/etc/argocd/applicationsets/tw-stock-demo.yaml:30) to the merge commit and the operator runs make hub-deploy (twice if the known tag-push failure stops it) — operator screenshot of /d/tw-stock-demo showing the Valuation table with rows for 2317, 2330, 2454, 6488 (0050 has no valuation upstream), the net flows and Volume axes with comma separators, and the K-line info icon text; Grafana search "Taiwan" shows one dashboard; Claude read-only checks the stock-demo ConfigMap and Grafana log for provisioning errors
    intent: >-
      On the hub, the Valuation table shows numbers, big numbers have commas, and the charts say they are in Taipei
      time.
  - id: V5-E4
    proves: [V5-M4]
    kind: offline
    command: Claude reads the docs and CHANGELOG diff against Changes 1-3
    intent: >-
      The docs explain what CST means on this dashboard and how to recognise the Valuation error if it ever returns.
interface:
  - dashboards/tw-stock-demo.json (uid tw-stock-demo, timezone Asia/Taipei, ConfigMap tw-stock-demo-dashboard-v2 key tw-stock-demo-v2.json unchanged)
```

## Pre-fix red record (Claude, m4-air, 2026-12-01)

The Change 4 assertions, run as a scratch script against `9c3d5255:dashboards/tw-stock-demo.json`: Postgres targets
without table format `[2, 3]` (N1 red); panels without `unit: locale` `[2, 7]` (N2 red); Taipei sentence missing on
`[1, 7, 2, dashboard]` (N3 red); timezone `Asia/Taipei`. Against the candidate JSON from Changes 1-3: all three lists
empty. N4: panel 3 as shipped → HTTP 500 `db has no time column…` (above).

## Worker definition of done

`make test` green (report pass/skip counts and each skip reason; kustomize and promtool tests may skip in the sandbox),
`make lint` clean. The worktree `.git` is read-only: do not commit; list the changed files in your last message.

## Open questions for the operator

1. **Weekend gaps** (not in this patch): (a) keep the calendar axis (recommended for v0.0.5: correct dates, no new
   dependency; gaps are least visible on the default 6-month range); (b) a separate plan to install Business Charts
   7.3.0 on the hub Grafana and redraw K-line and Volume on a category axis (new plugin, JavaScript in the dashboard,
   hover sync with the other panels to re-check); (c) drop candles for a Trend panel with a trading-day axis (not
   recommended: loses the K-line).
2. **Change percent 0.00 % in red** — show "unchanged" in a neutral colour (Taiwan convention)? Recommended yes, as a
   small follow-up (a gray threshold step at 0 and red from just above it); not in this patch unless you say so.
3. **Deeper backfill** so "Last 6 months" starts full (today history starts early July) — recommended as a separate
   change: it touches the loader job and the number of TWSE requests.
4. **Hide each MA line until its window is full** (MA60 averages fewer days before late September) — recommended yes,
   small SQL change plus a test; can join this patch if you approve it now.
