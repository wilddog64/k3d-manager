# tw-stock-demo v0.0.6 A — daily Job makes one attempt; Valuation shows names and plain dates; prices in NT$

**Status:** LIVE-VERIFIED — tw-stock-demo v0.0.6 merge 1e06eaa8 (landed bc2ba712), hub promote hub-promote/20261202T005013Z; V6A-E4 all items pass (CronJob backoffLimit 0, Valuation SQL 3 named rows with plain dates, NT$ units, flows description; operator screenshots); ladder mark live_verified (Claude, 2026-12-01)
**Fixes:** P3 [`docs/tw-stock-demo/bugs/2026-12-01-tw-stock-demo-daily-cronjob-default-retries.md`](../tw-stock-demo/bugs/2026-12-01-tw-stock-demo-daily-cronjob-default-retries.md),
P3 [`docs/tw-stock-demo/bugs/2026-11-30-tw-stock-demo-unpruned-old-dashboard-blocks-sidecar-provider.md`](../tw-stock-demo/bugs/2026-11-30-tw-stock-demo-unpruned-old-dashboard-blocks-sidecar-provider.md),
P3 [`docs/tw-stock-demo/bugs/2026-12-01-tw-stock-demo-net-flows-empty-before-daily-job-start.md`](../tw-stock-demo/bugs/2026-12-01-tw-stock-demo-net-flows-empty-before-daily-job-start.md)
(note only; the T86 backfill is v0.1.0). Triage: operator 2026-12-01 "As proposed".
**Intent approved:** operator, 2026-12-01
**Approval:** operator 2026-12-01 — dashboard requests from the live dashboard ("can we add stock name to code?", "this
should be twd?"), choices: one column `2330 台積電`, `NT$` with separators on Last price and the K-line axis, date-only
trade_date; "go ahead to start and complete review and intents".
Everything the worker needs is in this file.
**Project / version:** OOB `tw-stock-demo`, `v0.0.6`
**Repo / branch:** `wilddog64/tw-stock-demo`, own task branch from `v0.0.6` (created by Claude from `main` at `de51e5c`
before dispatch), landed onto `v0.0.6`. Spec B (`tw-stock-demo-v0.0.6b-test-gates.md`) also edits `tests/test_sql.py`
and starts after this lands.
**Risk:** low. One manifest field, three dashboard panels, one panel description, tests and docs.

## Why

1. The daily CronJob's `jobTemplate` (`deploy/jobs.yaml:11-12`) has no `backoffLimit`; Kubernetes v1.32.0 defaults it
   to 6 (Proof 1 of 0.0.5c: `pkg/apis/batch/v1/defaults.go:44-48`), so a failing weekday (holiday, TWSE maintenance;
   `export daily` exits 2, `stockdemo/export.py:57`) starts up to 7 pods and about 56 upstream requests.
2. `docs/operations.md:43-45` says to delete the old dashboard ConfigMap "once", without saying that while both exist
   Grafana 12.4.15 stops updating **every** dashboard from that sidecar provider (`dashboard title is not unique in
   folder`; reproduced by Fable and Claude in containers, 2026-11-30).
3. The Institutional net flows panel is empty before the first daily run (the backfill loads prices only,
   `stockdemo/export.py:81`); on the default 6-month range it looks broken (operator screenshot, 2026-12-01).
4. Operator requests: Valuation shows bare codes and `2026-11-30 08:00:00` (a `date` column read as Taipei midnight);
   Last price shows a bare `2280.00` with no currency.

### Proofs (external behaviour)

- **Proof A (Grafana unit).** Grafana `v12.4.15` (tag object `c951b497`), read 2026-12-01 by Claude via the GitHub API:
  `packages/grafana-data/src/valueFormats/valueFormats.ts:261-275` — a unit `currency:financial:<symbol>` returns
  `fullCurrency(symbol)`; `symbolFormatters.ts:37-65` — `fullCurrency('$')(1234.56, 2)` gives prefix `$`, text
  `1,234.56`, using `Intl.NumberFormat` of the browser locale with exactly `decimals` digits, and no K/M scaling. By
  contrast `currency:<symbol>` scales (`$1.2K`) and `prefix:<symbol>` uses `toFixed` (no separators,
  `valueFormats.ts:126-139`). So unit `currency:financial:NT$` with `decimals: 2` renders `NT$2,280.00` (en-US/zh-TW;
  `NT$2.280,00` in a German browser).
- **Proof B (date-only).** Done in SQL, not Grafana: `to_char(v.trade_date, 'YYYY-MM-DD')` returns text, so the table
  shows it verbatim with no timezone conversion. No Grafana behaviour is relied on.

### After this change

The daily run makes one attempt; a failed weekday is filled by the next weekday's run or a manual run. The ops guide says
the old ConfigMap delete is required and why. The flows panel says when its data starts. Valuation reads
`2317 鴻海 | 2026-11-30 | …` (the name from `ticker`, the same label as the code picker); Last price and the K-line price
axis read `NT$2,280.00`.

### Residual risk / open questions

- **OQ1:** the K-line unit applies to every price field in panel 1 (open/high/low/close and the four MAs); the legend
  values and tooltip show `NT$` too. Recommended: accept (they are all prices). Volume (panel 7) and net flows (panel 2)
  keep `locale`.
- **OQ2:** a code with a `ticker` row whose name equals the code (0050 is stored as `0050`) shows just the code, exactly as
  the picker does. Recommended: accept.

## Change 1 — the daily Job never retries a pod (`deploy/jobs.yaml`)

Insert a new line `backoffLimit: 0` between `:12` (`    spec:` under `jobTemplate:`) and `:13` (`template:`), at the
same 6-space indent as `template:`, matching the backfill Job's `backoffLimit: 0`. Nothing
else in the file changes (schedule, timeZone, concurrencyPolicy, containers, the backfill Job).

## Change 2 — dashboard (`dashboards/tw-stock-demo.json`)

- **Panel 3 (Valuation)** `targets[0].rawSql` becomes exactly:
  `SELECT DISTINCT ON (v.code) v.code || CASE WHEN t.name IS NOT NULL AND t.name <> v.code THEN ' ' || t.name ELSE '' END AS code, to_char(v.trade_date, 'YYYY-MM-DD') AS trade_date, v.pe, v.dividend_yield, v.pb FROM valuation v LEFT JOIN ticker t ON t.code = v.code ORDER BY v.code, v.trade_date DESC`
  Keep `"format": "table"` and everything else on the target and panel.
- **Panel 4 (Last price):** `fieldConfig.defaults.unit` = `"currency:financial:NT$"`; keep `decimals: 2` and all options.
- **Panel 1 (K-line):** `fieldConfig.defaults` = `{"unit": "currency:financial:NT$", "decimals": 2}`; keep the four MA
  overrides and all options unchanged.
- **Panel 2 (Institutional net flows):** `description` becomes
  `"Times are Taipei time (UTC+8); Grafana's time picker shows this zone as CST. Flows start with the first daily run; the backfill loads prices only."`
  Panels 1 and 7 keep the existing Taipei description unchanged.
- Dashboard uid `tw-stock-demo`, ConfigMap `tw-stock-demo-dashboard-v2`, key `tw-stock-demo-v2.json`, titles, gridPos,
  every other panel and query unchanged. Keep the file's existing JSON formatting style (the kustomize ConfigMap test
  compares bytes, `tests/test_assets.py:109`, so regenerate nothing else).

## Change 3 — tests

- **`tests/test_assets.py`:**
  - In the jobs test (`:116-131`): add
    `assert type(cron["spec"]["jobTemplate"]["spec"].get("backoffLimit")) is int and cron["spec"]["jobTemplate"]["spec"]["backoffLimit"] == 0`.
  - `PANEL_3_SQL` (`:8`) becomes the Change 2 SQL; the existing `:249` pin then checks it.
  - Assert `panels[4]["fieldConfig"]["defaults"]["unit"] == "currency:financial:NT$"`,
    `panels[1]["fieldConfig"]["defaults"] == {"unit": "currency:financial:NT$", "decimals": 2}`, and that panels 2 and 7
    still have unit `locale` (existing `:251-252`).
  - The description loop (`:253-254`) becomes panels (1, 7) == `PANEL_TAIPEI_DESCRIPTION` and panel 2 == a new constant
    `PANEL_FLOWS_DESCRIPTION`, defined with the other constants at `:4-9` as a full string literal (the exact Change 2
    text, not built by concatenation).
  - Assert `"unit" not in panels[6]["fieldConfig"]["defaults"]` and `"fieldConfig" not in panels[3]` (Market open and
    Valuation get no unit); the existing `:225` already pins Change percent's `percent`.
- **`tests/test_sql.py::test_dashboard_sql_against_postgres`** (`:125`): add `"valuation"` (panel 3's rawSql) to
  `sql_queries`; insert valuation rows `('2330','2026-11-27',22.0,1.0,8.0)`, `('2330','2026-11-28',23.2,0.96,8.45)`,
  `('2317','2026-11-28',13.8,3.15,1.62)`, `('0050','2026-11-28',NULL,3.5,NULL)` (2317 has no `ticker` row in this
  fixture; 0050's ticker name equals its code, as the backfill stores names until the first daily run). Assert
  `query_rows(sql_queries["valuation"]) == [["0050","2026-11-28","","3.5",""],["2317","2026-11-28","13.8","3.15","1.62"],["2330 台積電","2026-11-28","23.2","0.96","8.45"]]`
  (verified by Fable on the pinned image for the 2317/2330 rows). Also assert
  `query_rows("SELECT pg_typeof(trade_date) FROM (" + sql_queries["valuation"] + ") q") == [["text"],["text"],["text"]]`
  — psql prints a `date` and a `YYYY-MM-DD` text identically, so only the type proves the date is pre-formatted.
  Do not change the existing assertions in that test.
- No network in tests.

## Change 4 — docs

- **`docs/operations.md:43-45`:** replace with: "Upgrading from v0.0.3 with `kubectl apply -k`: the dashboard ConfigMap
  is renamed to `tw-stock-demo-dashboard-v2` and `apply` does not prune, so you **must** delete the old one:
  `kubectl -n stock-demo delete configmap tw-stock-demo-dashboard`. While both exist, Grafana refuses the duplicate title
  and stops updating every dashboard from that sidecar provider, not just this one. ArgoCD (prune) does this by itself."
- **`docs/operations.md`** troubleshooting, the "Daily Job failed, export exited 2" row: append "The Job makes one
  attempt (`backoffLimit: 0`); it is not retried until the next scheduled run."
- **`docs/architecture.md`** Failure behaviour (`:52`): the `STOCK_DAY_ALL` row becomes "`export daily` exits 2; the Job
  fails after one attempt (`backoffLimit: 0`) and nothing is loaded; the next weekday's run catches up".
- **`docs/data-model.md:58-59`:** Valuation row "Latest `valuation` row for every code, labelled `code name` from
  `ticker` (as the picker), date only, independent of the picker"; Last price row: append "; shown in NT$". Add a line
  under the panel table: "Institutional net flows start with the first daily run; the backfill loads prices only."
- **`CHANGELOG.md`:** change `## v0.0.5 (unreleased)` to `## v0.0.5 (2026-12-01)` (merged and deployed that day), and add a new top section `## v0.0.6 (unreleased)` with: "Daily Job makes one attempt; Valuation shows
  `code name` and plain dates; Last price and the K-line axis in NT$; flows panel says when its data starts; upgrade note:
  deleting the old dashboard ConfigMap is required."

## What NOT to Do

- Touch only the files in `## Files`.
- Do not change `stockdemo/`, `sql/`, the backfill Job, the hook annotations, `activeDeadlineSeconds`, the live poller, or
  any PromQL.
- Do not use unit `prefix:NT$` or `currency:NT$` (Proof A: no separators / scaled).
- Do not change Volume (panel 7) or net flows (panel 2) units (`fullCurrency` also prints negatives as `NT$-5.00`);
  do not change Change percent's `percent`; do not add a unit to Market open or Valuation.
- Do not rename the dashboard, ConfigMap, key or uid; do not reformat the JSON file.
- Do not fix the MA20/MA60 test gap, lint or promtool gating here (spec B).
- k3d-manager files are out of scope. No network in tests. Do not commit; Claude commits and lands.

## Files

| File | Change |
|---|---|
| `deploy/jobs.yaml` | CronJob `jobTemplate.spec.backoffLimit: 0` (Change 1) |
| `dashboards/tw-stock-demo.json` | panels 3, 4, 1, 2 (Change 2) |
| `tests/test_assets.py` | CronJob assertion, `PANEL_3_SQL`, units, descriptions (Change 3) |
| `tests/test_sql.py` | valuation query in `test_dashboard_sql_against_postgres` (Change 3) |
| `docs/operations.md` | upgrade note, troubleshooting row (Change 4) |
| `docs/architecture.md` | Failure behaviour row (Change 4) |
| `docs/data-model.md` | panel rows and flows note (Change 4) |
| `CHANGELOG.md` | v0.0.6 section (Change 4) |

## Contract readers

Grep of tw-stock-demo at `de51e5c` for `backoffLimit`, `stock-demo-daily`, `PANEL_3_SQL`, `rawSql`, `"unit"`,
`description`, `tw-stock-demo-dashboard`, and of k3d-manager `scripts/`, `bin/` for `stock-demo-daily` and
`tw-stock-demo-dashboard`, 2026-12-01:

- **CronJob retry (writer `deploy/jobs.yaml:11-12`):** reader the Kubernetes Job controller; tests `tests/test_assets.py:116-131`
  (edited), `tests/test_sql.py:83-123` reads the CronJob's containers/env only (unchanged); docs
  `docs/operations.md:56,66`, `docs/architecture.md:52` (edited / still true). k3d-manager: none.
- **Panel 3 SQL / panel 1, 2, 4 fieldConfig and descriptions (writer `dashboards/tw-stock-demo.json`):** readers Grafana
  (sidecar-provisioned ConfigMap `tw-stock-demo-dashboard-v2`, generated by `kustomization.yaml`); tests
  `tests/test_assets.py:8,109,161-263` (edited), `tests/test_sql.py:125-…` (edited), `tests/test_promql.py` (reads panel
  exprs only, unchanged); docs `docs/data-model.md:58-59` (edited), `docs/development.md:16-17` (still true). k3d-manager: the ApplicationSet syncs the ConfigMap;
  `scripts/etc/argocd/applicationsets/tw-stock-demo.yaml:30` pin is bumped by Claude after merge. No other reader.
- **`ticker` table:** read-only use (already read by the picker query); writer `sql/load.sql`, unchanged.

## Acceptance

```yaml
must:
  - id: V6A-M1
    text: the stock-demo-daily CronJob's jobTemplate declares backoffLimit 0 (int, key present); schedule, timeZone, concurrencyPolicy, containers and the backfill Job are unchanged
  - id: V6A-M2
    text: the Valuation query returns one row per code with a valuation, latest trade_date, labelled "code name" from ticker when the name differs from the code, else the bare code (also when no ticker row), with trade_date as YYYY-MM-DD text
  - id: V6A-M3
    text: Last price (panel 4) and the K-line (panel 1) use unit currency:financial:NT$ with 2 decimals; Volume and net flows keep unit locale; no other panel unit changes
  - id: V6A-M4
    text: the net flows panel description says flows start with the first daily run; panels 1 and 7 keep the Taipei description
  - id: V6A-M5
    text: docs say the old dashboard ConfigMap delete is required and why, the daily Job makes one attempt, the Valuation label/date and NT$ display, and when flows start; CHANGELOG has a v0.0.6 section
must_not:
  - id: V6A-N1
    text: a CronJob with no backoffLimit (Kubernetes default 6), or a non-int 0 (false, 0.0, "0"), or 1, passes the tests (red on de51e5c)
  - id: V6A-N2
    text: a Valuation query that shows a bare code for a stock with a ticker name, repeats the code when the name equals it, returns trade_date as a date rather than YYYY-MM-DD text, drops a code with no ticker row, or returns an older row for a code, passes the tests (red on de51e5c for the bare code and the date type)
  - id: V6A-N3
    text: a Last price or K-line unit other than currency:financial:NT$ (missing, prefix:NT$, currency:NT$), or a changed Volume/net flows unit, passes the tests (red on de51e5c for the missing unit)
evidence:
  - id: V6A-E1
    proves: [V6A-M1, V6A-M3, V6A-M4, V6A-N1, V6A-N3]
    kind: offline
    command: >-
      Claude on m4, PYTHONDONTWRITEBYTECODE=1: make test (test_hub_ready_assets and test_promql shown as run, not
      skipped), make lint, make test-sql (docker). Red on de51e5c: the new CronJob, unit and description assertions run
      against the de51e5c manifest/dashboard and fail. Mutants, each making a test fail: CronJob backoffLimit removed /
      1 / "0" / false / 0.0; panel 4 unit removed / prefix:NT$ / currency:NT$; panel 1 unit removed; panel 7 unit
      currency:financial:NT$; panel 2 description reverted. git diff de51e5c -- deploy/jobs.yaml shows one added line
    intent: >-
      The tests fail if the daily job may retry itself (including by leaving the setting out), if Last price or the
      K-line lose the NT$ unit or use a form that drops the thousands separators, or if the flows panel loses its note.
  - id: V6A-E2
    proves: [V6A-M2, V6A-N2]
    kind: offline
    command: >-
      make test-sql (docker, REQUIRE_PSQL=1) runs the deployed panel 3 SQL against Postgres with the Change 3 fixture
      and asserts the two rows exactly. Mutants, each making it fail: CASE dropped (bare code); to_char removed (raw
      date: pg_typeof assertion fails); `AND t.name <> v.code` dropped (0050 shows "0050 0050"); LEFT JOIN → JOIN (2317
      disappears); ORDER BY v.trade_date ASC (older 2330 row). Red on de51e5c: the row assertion fails (bare 2330) and
      the pg_typeof assertion fails (date)
    intent: >-
      The tests run the real Valuation query against a real Postgres and fail unless each stock shows its Chinese name
      next to the code, a plain date, its latest numbers, and stocks without a name still appear.
  - id: V6A-E3
    proves: [V6A-M5]
    kind: offline
    command: Claude reads the docs and CHANGELOG diff against Change 4
    intent: >-
      The docs warn that skipping the old dashboard delete freezes all sidecar dashboards, and describe the new
      single-attempt daily job and the new panel labels.
  - id: V6A-E4
    proves: [V6A-M1, V6A-M2, V6A-M3, V6A-M4]
    kind: live
    command: >-
      After the operator merges the v0.0.6 PR, Claude bumps the pin, the operator runs make hub-deploy. Claude,
      read-only through the operator's hub pane: kubectl -n stock-demo get cronjob stock-demo-daily -o
      jsonpath='{.spec.jobTemplate.spec.backoffLimit}' prints 0; panel 3 SQL from ConfigMap tw-stock-demo-dashboard-v2
      (kubectl -n stock-demo get cm tw-stock-demo-dashboard-v2 -o json | jq -r '.data["tw-stock-demo-v2.json"] |
      fromjson | .panels[] | select(.id==3) | .targets[0].rawSql', piped to kubectl exec -i stock-demo-pg-0 -- psql -At)
      returns exactly three rows (0050 and 6488 have no TWSE valuation): rows for 2317, 2330 and 2454, each labelled with its name from the hub's ticker table, with YYYY-MM-DD dates. Operator
      screenshot of https://grafana.3ai-talk.org/d/tw-stock-demo: Valuation with names and plain dates, Last price
      NT$… with separators, K-line axis in NT$, flows panel info text
    intent: >-
      On the hub, the daily job has retries off, the Valuation table shows names and plain dates, and prices show in
      NT$ with thousands separators.
interface:
  - deploy/jobs.yaml CronJob stock-demo-daily spec.jobTemplate.spec.backoffLimit 0 (int)
  - dashboards/tw-stock-demo.json panel 3 rawSql (Change 2), panels 1 and 4 unit currency:financial:NT$ decimals 2, panel 2 description
```

## Worker definition of done

`make test` green (report pass/skip counts and each skip reason), `make lint` clean, and `make test-sql` if docker is
available in your sandbox (say if it is not). No network in tests. Do not commit; list the changed files in your last
message.

## Review dispositions (Fable blind review, rev 1 → rev 2, 2026-12-01)

Verdict APPROVE WITH NITS; Valuation SQL run on the pinned postgres:17-alpine (17.12) returns the expected rows exactly.
1. to_char mutant not killed (psql prints date and text alike): **added the pg_typeof assertion**; N2/E2 reworded.
2. `t.name <> v.code` untested: **added a 0050 valuation row** (NULL pe/pb) and the mutant.
3. Change percent already has a unit: **reworded** What NOT to Do; asserts for Market open and Valuation added.
4. Insertion point: **exact lines and indent** given.
5. operations.md reader line **corrected** to `:56`.
6. `PANEL_FLOWS_DESCRIPTION` **a literal with the constants at `:4-9`**.
7. Two unreleased sections: **v0.0.5 dated 2026-12-01**.
8. **Added** reader `docs/development.md:16-17`.
9. E4 SQL step **given as a jq pipeline**; three rows is the pass condition. Names depend on the hub's daily run, which
   has run (picker showed `2330 台積電`, 2026-12-01).
10. Intent line pending operator approval.
11. Negatives note **added** to What NOT to Do. Candlestick axis unit is proven by the E4 screenshot.
