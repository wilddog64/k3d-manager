# tw-stock-demo v0.0.6 A — daily Job single attempt, dashboard labels, ops note

**Status:** DRAFT — scope agreed, spec not yet written (Claude, 2026-12-01)
**Waiting on:** spec — since 2026-12-01
**Repo / branch:** tw-stock-demo `v0.0.6` (from `main` at `de51e5c`)

## Scope (operator, 2026-12-01)

Bugs (triage "As proposed"):
- `docs/tw-stock-demo/bugs/2026-12-01-tw-stock-demo-daily-cronjob-default-retries.md` — `backoffLimit: 0` on the daily
  CronJob `jobTemplate` (`deploy/jobs.yaml:11-12`), int-typed assertion in `tests/test_assets.py` as 0.0.5c did.
- `docs/tw-stock-demo/bugs/2026-11-30-tw-stock-demo-unpruned-old-dashboard-blocks-sidecar-provider.md` — make the old
  ConfigMap delete mandatory in `docs/operations.md` (all sidecar dashboards stop updating otherwise).
- `docs/tw-stock-demo/bugs/2026-12-01-tw-stock-demo-net-flows-empty-before-daily-job-start.md` — panel description note
  only (flows start with the first daily run); the real T86 backfill is v0.1.0.

Dashboard requests (operator, from the live dashboard, 2026-12-01), `dashboards/tw-stock-demo.json`:
- Valuation (panel 3): one column showing `2330 台積電`, the same label as the `code` variable
  (`code || CASE WHEN name <> code THEN ' ' || name ELSE '' END` from `ticker`, LEFT JOIN so a code without a ticker row
  still shows); keep `DISTINCT ON (code)` latest-row semantics and the 0050/6488 absence.
- Currency: `NT$` prefix with thousands separators (`NT$ 2,280.00`) on Last price (panel 4) and on the K-line price axis
  (panel 1 price fields; not on the MA legend semantics, not on Volume or net flows).
- Valuation `trade_date` shown date-only (`2026-11-30`, no `08:00:00` Taipei-midnight artefact).

Constraints carried from v0.0.5: ConfigMap `tw-stock-demo-dashboard-v2` / key `tw-stock-demo-v2.json` / uid
`tw-stock-demo` unchanged; the exact-string SQL pins in `tests/test_assets.py` updated with the new SQL; `make test-sql`
covers the Valuation query against Postgres (name joined, latest row per code, no row for a code with no valuation).
