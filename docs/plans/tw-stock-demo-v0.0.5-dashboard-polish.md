# tw-stock-demo v0.0.5 — dashboard polish: Valuation renders, Taipei-time label, thousands separators

**Status:** SPEC WRITTEN — rev 2 (Claude, 2026-12-01; Fable blind review of rev 1 adopted in full, see Review dispositions), not dispatched; intents to the operator next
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

**Proof the fixed dashboard loads cleanly** (same containers, 2026-12-01): the candidate JSON from Changes 1-3 was written over
the provisioned file in place (same path, same uid). It reloaded within one poll:
- `GET /api/dashboards/uid/tw-stock-demo` returns the new description;
- `GET /api/search?query=Taiwan` returns exactly one hit (`tw-stock-demo`);
- panels 2 and 3 query HTTP 200 with rows;
- panels 7 and 2 store `unit: locale`.
The duplicate-dashboard bug from v0.0.4 needs a uid *added* to an already-provisioned file. Here the uid is unchanged,
so editing the same file is safe.

## Out of scope: removing weekend gaps (operator question 1)

The operator asked to remove Saturday/Sunday from the charts. **No mechanism in Grafana 12.4.15 does this for the
candlestick panel**, so it is not in the worker's scope:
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

## How to edit the JSON (applies to Changes 1-3)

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
  on volume and institutional flows."

## What NOT to Do

- Touch only the files in `## Files`.
- Do not change `timezone`, `uid`, `version`, any title, any `rawSql`, `gridPos`, the candlestick options,
  `kustomization.yaml`, `stockdemo/`, `sql/`, `deploy/`, `tests/test_sql.py`, `tests/test_promql.py`.
- Do not attempt the weekend-gap removal (no plugin, no fake dates, no Trend panel swap).
- Do not reformat or re-serialize the dashboard JSON (see "How to edit the JSON").
- Do not hard-code panel ids in the "every Postgres target" loop; read the panels from the JSON. No network.

## Files

| File | Change |
|---|---|
| `dashboards/tw-stock-demo.json` | edit (Changes 1-3: panels 1, 2, 3, 7 and top-level `description`) |
| `tests/test_assets.py` | edit (Change 4: new `test_dashboard_v005_polish`). Existing `test_dashboard`, `test_hub_ready_assets` and `test_dashboard_v004a_features` are unchanged and must still pass; `test_hub_ready_assets` compares the ConfigMap bytes to the JSON file, so it follows the edit. |
| `docs/data-model.md` | edit (Change 5: `:47`, `:55`, `:57`) |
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
- `tests/test_sql.py:138-139` selects the candlestick by type and `Volume` by title, and reads their `rawSql` (unchanged);
- `tests/test_assets.py:161,182` asserts the K-line and Volume titles.
No test reads panel 2 or panel 3 SQL before this patch (`tests/test_sql.py:137-142`). The new test pins both.

**Docs**
- `docs/data-model.md:47,55,57` — updated.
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
must_not:
  - id: V5-N1
    text: a dashboard where any tw-stock-pg target (panels or the Low annotation) lacks rawQuery true or format table passes the tests (red on the v0.0.4 dashboard - panels 2 and 3)
  - id: V5-N2
    text: a dashboard where panel 2 or panel 7 has no unit locale passes the tests (red on v0.0.4)
  - id: V5-N3
    text: a dashboard whose panel 1, 7 or 2 description, or dashboard description, is missing or differs from the exact sentence passes the tests (red on v0.0.4)
  - id: V5-N4
    text: the Valuation panel query, run in Grafana 12.4.15 against a valuation table with 3 rows, returns an error (red on v0.0.4 - HTTP 500 "db has no time column")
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

## Worker definition of done

`make test` green (report pass/skip counts and each skip reason; kustomize and promtool tests may skip in the sandbox),
`make lint` clean. The worktree `.git` is read-only: do not commit; list the changed files in your last message.

## Open questions for the operator

1. **Weekend gaps** (not in this patch):
   - (a) keep the calendar axis. Recommended for v0.0.5: correct dates, no new dependency, and the gaps are least
     visible on the default 6-month range.
   - (b) a separate plan to install Business Charts 7.3.0 on the hub Grafana and redraw K-line and Volume on a category
     axis. That means a new plugin, JavaScript in the dashboard, and re-checking hover sync with the other panels.
   - (c) drop candles for a Trend panel with a trading-day axis. Not recommended: it loses the K-line.
2. **Change percent 0.00 % in red** — show "unchanged" in a neutral colour (Taiwan convention)? Recommended yes, as a
   small follow-up (a gray threshold step at 0 and red from just above it); not in this patch unless you say so.
3. **Deeper backfill** so "Last 6 months" starts full (today history starts early July). Recommended as a separate
   change: it touches the loader job and the number of TWSE requests.
4. **Hide each MA line until its window is full** (MA60 averages fewer days before late September). Recommended yes:
   a small SQL change plus a test; it can join this patch if you approve it now.
