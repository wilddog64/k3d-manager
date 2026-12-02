# tw-stock-demo v0.0.7 — Valuation table: readable headers and dividend yield in %

**Status:** LIVE-VERIFIED — tw-stock-demo v0.0.7 merge 990497f2 (landed 7746042), hub promote hub-promote/20261202T012801Z; V7-E2 pass (deployed panel 3 fieldConfig equals Change 1; operator screenshot: Code | Date | P/E | Dividend yield, 3.15% / 0.96% / 1.34%); ladder mark live_verified (Claude, 2026-12-01). OQ1 confirmed live: P/B cut off, captured as docs/tw-stock-demo/bugs/2026-12-01-tw-stock-demo-valuation-pb-column-cut-off.md
**Intent approved:** operator, 2026-12-01
**Approval:** operator 2026-12-01 — live dashboard review of v0.0.6 ("dividend_yild does not have $NT … can you remove _?");
choice "Readable + % (Recommended)": headers `Code | Date | P/E | Dividend yield | P/B`, dividend yield shown as `3.15%`
(not NT$: it is a percentage), SQL unchanged, overrides only.
Everything the worker needs is in this file.
**Project / version:** OOB `tw-stock-demo`, `v0.0.7`
**Repo / branch:** `wilddog64/tw-stock-demo`, own task branch from `v0.0.7` (created by Claude from `main` at `1e06eaa`,
the v0.0.6 merge, before dispatch), landed onto `v0.0.7`.
**Risk:** low. One panel's `fieldConfig`, one test assertion, two doc lines.

## Why

After v0.0.6 went live (hub promote `hub-promote/20261202T005013Z`, 2026-12-01), the Valuation table shows the raw SQL
column names `code`, `trade_date`, `pe`, `dividend_yield`, `pb`, and dividend yield as a bare `3.15`. The operator asked for
headers without underscores; dividend yield is a percentage (TWSE `BWIBBU_ALL` field `DividendYield`, parsed at `stockdemo/parse.py:60`; fixture
`tests/fixtures/twse_bwibbu_all.json:7` `"3.27"` means 3.27 %),
so it gets a `%` suffix, not `NT$`. P/E and P/B are ratios and stay unitless.

### Proofs (external behaviour)

- **Proof A (percent unit).** Grafana `v12.4.15`, read 2026-12-01 by Claude via the GitHub API:
  `packages/grafana-data/src/valueFormats/categories.ts:65` registers unit id `percent`;
  `packages/grafana-data/src/valueFormats/arithmeticFormatters.ts:5-10` — `toPercent(size, decimals)` returns
  `{ text: toFixed(size, decimals), suffix: '%' }` (value printed as is). By contrast `percentunit` (`:12-17`) multiplies by
  100 first, which would turn `3.15` into `315.00%`. So unit `percent` with `decimals: 2` renders `3.15%`, `0.96%`.
- **Proof B (header rename).** Same tag: the table header is `getDisplayName` = `field.state?.displayName ?? field.name`
  (`public/app/plugins/panel/table/table-new/TableNG/utils.ts:887`, per Fable); `TablePanel.tsx:35` calls
  `cacheFieldDisplayNames`, which fills `field.state.displayName` from `field.config.displayName`
  (`packages/grafana-data/src/field/fieldState.ts:127-132`); `applyFieldOverrides` clears the cache after applying
  overrides (`fieldOverrides.ts:170`). So a field override `matcher {id: byName, options: <column>}` with property
  `displayName` renames the table header without changing the query or the data frame. `decimals` is honoured
  (`displayProcessor.ts:161`), and Postgres `numeric` arrives as a number field (`sqleng/sql_engine.go:656`).

### After this change

Valuation reads `Code | Date | P/E | Dividend yield | P/B`, e.g. `2317 鴻海 | 2026-11-30 | 13.8 | 3.15% | 1.62`. With 2 fixed decimals a whole-ish value is padded (`3.5` →
`3.50%`), and a null yield stays blank. The SQL,
row order, names, dates and every other panel are unchanged.

### Residual risk / open questions

- **OQ1:** the table panel is 8 columns wide (`gridPos.w: 8`) and the operator's screenshot cuts off `pb`. Shorter
  headers help but may not be enough at every browser width. Recommended: leave the layout alone here; if `P/B` is still
  cut off in the live screenshot, a later spec widens the panel.

## Change 1 — Valuation overrides (`dashboards/tw-stock-demo.json`, panel id 3)

Add a `"fieldConfig"` key to panel 3, placed after its `"targets"` array and before `"gridPos"`, in the file's existing
2-space JSON style. Panel 2 (`dashboards/tw-stock-demo.json:230-238`) is the model for the position: its `fieldConfig`
sits between `targets` and `gridPos` (panel 4's comes after `gridPos`; do not copy that position). Its value is exactly:

```json
{
  "defaults": {},
  "overrides": [
    {"matcher": {"id": "byName", "options": "code"}, "properties": [{"id": "displayName", "value": "Code"}]},
    {"matcher": {"id": "byName", "options": "trade_date"}, "properties": [{"id": "displayName", "value": "Date"}]},
    {"matcher": {"id": "byName", "options": "pe"}, "properties": [{"id": "displayName", "value": "P/E"}]},
    {"matcher": {"id": "byName", "options": "dividend_yield"}, "properties": [{"id": "displayName", "value": "Dividend yield"}, {"id": "unit", "value": "percent"}, {"id": "decimals", "value": 2}]},
    {"matcher": {"id": "byName", "options": "pb"}, "properties": [{"id": "displayName", "value": "P/B"}]}
  ]
}
```

(Shown compact for reading; write it expanded, one key per line, like the rest of the file.) Do not change panel 3's
`targets` (the `rawSql` stays byte-identical), title, type, datasource or `gridPos`, nor any other panel.

## Change 2 — tests (`tests/test_assets.py`)

- In `test_dashboard_v005_polish`, replace `assert "fieldConfig" not in panels[3]` (`:258`) with an exact equality:
  `assert panels[3]["fieldConfig"] == VALUATION_FIELD_CONFIG`, where `VALUATION_FIELD_CONFIG` is a new module constant
  defined with the other constants at the top of the file (`:4-10`), written as the Change 1 dict literal (not built in a
  loop).
- Add `assert "transformations" not in panels[3] and "options" not in panels[3]` next to it (headers come from the
  overrides only, not an organize/rename transformation).
- Keep `assert panels[3]["targets"][0]["rawSql"] == PANEL_3_SQL` (`:251`) and every other assertion unchanged.
- `tests/test_sql.py` is not changed (it runs panel 3's `rawSql`, which does not change).

## Change 3 — docs

- **`docs/data-model.md:58`** (Valuation row): append "; headers Code, Date, P/E, Dividend yield (shown in %), P/B".
- **`CHANGELOG.md`:** change `## v0.0.6 (unreleased)` to `## v0.0.6 (2026-12-01)` and add a new top section
  `## v0.0.7 (unreleased)` above `## v0.0.6`, with one `- ` bullet in the existing style: "Valuation headers read Code, Date, P/E, Dividend yield, P/B; dividend yield shown in %."

## What NOT to Do

- Touch only the files in `## Files`.
- Do not change any SQL, `tests/test_sql.py`, `stockdemo/`, `sql/`, `deploy/`, or any other panel.
- Do not use unit `percentunit` (Proof A: ×100), `currency:…` or `NT$` on any Valuation column; do not add a unit to
  P/E, P/B, Code or Date.
- Do not rename the SQL column aliases to get the headers (the Postgres test pins the query); use overrides only.
- Do not change `gridPos` (OQ1), the dashboard uid, ConfigMap name, key or title; do not reformat the JSON file.
- k3d-manager files are out of scope. No network in tests. Do not commit; Claude commits and lands.

## Files

| File | Change |
|---|---|
| `dashboards/tw-stock-demo.json` | panel 3 `fieldConfig` (Change 1) |
| `tests/test_assets.py` | `VALUATION_FIELD_CONFIG` constant; `:258` assertion (Change 2) |
| `docs/data-model.md` | `:58` Valuation row (Change 3) |
| `CHANGELOG.md` | v0.0.6 dated; v0.0.7 section (Change 3) |

## Contract readers

Grep of tw-stock-demo at `1e06eaa` for `Valuation`, `panels[3]`, `dividend_yield`, `"id": 3`, and of k3d-manager
`scripts/`, `bin/` for Valuation/panel references, 2026-12-01:

- **Panel 3 `fieldConfig` (writer `dashboards/tw-stock-demo.json:246-267`):** reader Grafana (sidecar-provisioned
  ConfigMap `tw-stock-demo-dashboard-v2` from `kustomization.yaml`); tests `tests/test_assets.py:251,258,263` (`:258`
  edited, the others unchanged and still true), `tests/test_assets.py:110` byte-compares the ConfigMap with the file
  (still true: the ConfigMap is generated from it). `tests/test_sql.py:143` reads panel 3's `rawSql` only (unchanged).
- **Column names `code, trade_date, pe, dividend_yield, pb`:** writers the panel 3 SQL aliases (unchanged); the override
  matchers read them by name. `docs/data-model.md:10,25` and `tests/test_export.py:17,34,36`, `tests/test_sql.py:34,108,182`
  are the CSV/table schema, unchanged.
- **Docs:** `docs/data-model.md:58` (edited); `docs/operations.md:66-67` (still true). k3d-manager: no reader; the
  ApplicationSet pin (`scripts/etc/argocd/applicationsets/tw-stock-demo.yaml:30`) is bumped by Claude after merge.

## Acceptance

```yaml
must:
  - id: V7-M1
    text: Valuation (panel 3) headers read Code, Date, P/E, Dividend yield, P/B through displayName overrides matched by column name
  - id: V7-M2
    text: the dividend_yield column uses unit percent with 2 decimals (3.15 renders as 3.15%); no other Valuation column has a unit
  - id: V7-M3
    text: panel 3's rawSql, every other panel, and tests/test_sql.py are unchanged; docs and CHANGELOG describe the new headers and %
must_not:
  - id: V7-N1
    text: a Valuation panel without the overrides (headers code/trade_date/pe/dividend_yield/pb) passes the tests (red on 1e06eaa, where panel 3 has no fieldConfig)
  - id: V7-N2
    text: a dividend_yield unit other than percent (missing, percentunit, currency:financial:NT$) or other than 2 decimals, or a unit added to Code, Date, P/E or P/B, passes the tests
  - id: V7-N3
    text: a header text other than exactly Code / Date / P/E / Dividend yield / P/B (for example dividend_yield or Dividend Yield), or an override matching the wrong column, passes the tests
evidence:
  - id: V7-E1
    proves: [V7-M1, V7-M2, V7-M3, V7-N1, V7-N2, V7-N3]
    kind: offline
    command: >-
      Claude on m4 in the pyflakes 3.2.0 venv, PYTHONDONTWRITEBYTECODE=1: make test-all (lint, tests with
      REQUIRE_PROMTOOL=1, test-sql in docker) green. Red on 1e06eaa: the new :258 assertion run against the 1e06eaa
      dashboard fails. Mutants, each making test_dashboard_v005_polish fail: overrides removed; dividend_yield unit
      percentunit / currency:financial:NT$ / removed; decimals 1; displayName "Dividend Yield"; displayName "dividend_yield";
      P/E override matching "pb"; unit percent added to pe. git diff 1e06eaa -- tests/test_sql.py is empty and panel 3
      rawSql is byte-identical
    intent: >-
      The tests fail if the Valuation table loses its readable headers, shows dividend yield as anything but a
      percentage with two decimals, or gains a unit on any other column, while the query itself stays exactly the same.
  - id: V7-E2
    proves: [V7-M1, V7-M2]
    kind: live
    command: >-
      After the operator merges the v0.0.7 PR, Claude bumps the pin and the operator runs make hub-deploy. Claude,
      read-only through the operator's hub pane: kubectl -n stock-demo get cm tw-stock-demo-dashboard-v2 -o json | jq
      '.data["tw-stock-demo-v2.json"] | fromjson | .panels[] | select(.id==3) | .fieldConfig' equals the Change 1 dict.
      Operator screenshot of https://grafana.3ai-talk.org/d/tw-stock-demo: Valuation headers Code / Date / P/E /
      Dividend yield / P/B and dividend yield as 3.15%-style values
    intent: >-
      On the hub, the Valuation table shows plain-English headers and dividend yield as a percentage.
interface:
  - dashboards/tw-stock-demo.json panel 3 fieldConfig (Change 1); tests/test_assets.py VALUATION_FIELD_CONFIG
```

## Worker definition of done

`make test` green (report pass/skip counts and each skip reason), `make lint` result (say whether pyflakes is installed in
your sandbox; a lint failure only because pyflakes is missing is not a stop condition, and do not try to install it), `make test-sql` if docker is available (say if it is not). No network in tests. Do not commit; list the
changed files in your last message.

## Review dispositions (Fable blind review, rev 1 → rev 2, 2026-12-01)

Verdict APPROVE WITH NITS. Fable applied Changes 1-2 at `1e06eaa`: 31 passed / 3 skipped, `make test-sql` 3 passed, the
`:110` byte-compare still passes, new assertion red on `1e06eaa` (`KeyError: 'fieldConfig'`), all E1 mutants red (plus
`defaults.unit` added); JSON key order does not matter, list order does (strict, harmless).
1. Proof B cited only the generic function: **added** the table's `TablePanel.tsx:35` / `TableNG/utils.ts:887` path.
2. "Same shape as panel 4" conflicted with the placement: **panel 2 is the model**; panel 4's position called out.
3. Line numbers: **corrected** to `:110` and `:246-267`.
4. Exact equality pins `fieldConfig` only: **added** `transformations` / `options` absent assertion.
5. `decimals: 2.0` passes and renders the same: **not a mutant** (noted).
6. Padding: **added** `3.5` → `3.50%` and blank-null note to After this change.
7. Lint without pyflakes: **not a stop condition**, do not install (Worker DoD).
8. CHANGELOG placement: **one `- ` bullet above `## v0.0.6`**.

