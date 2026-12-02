# tw-stock-demo Valuation panel shows an error ("No data" with a red warning) once the valuation table has rows

**Status:** LIVE-VERIFIED — operator screenshot of https://grafana.3ai-talk.org/d/tw-stock-demo after the v0.0.5 hub-deploy (deploy/hub `52e7254a`, 2026-12-01): Valuation table shows 2317, 2330, 2454 (trade_date 2026-11-30, pe/dividend_yield/pb); was: LANDED — tw-stock-demo `5103ff4` on `v0.0.5` (2026-12-01, via tsd-v005-dashboard-polish); container check: v0.0.4 panel 3 HTTP 500 "db has no time column", v0.0.5 200 with 3 rows; live check after hub-deploy
**Priority:** P2 (proposed; one of the dashboard's panels is broken for every viewer; the data is correct in Postgres)
**Classified:** P2 by Fable (blind, doc only), 2026-12-01 — one table panel fails to render for every viewer with no in-dashboard workaround; data correct and queryable, every other panel works, nothing lost or exposed
**Introduced by:** tw-stock-demo `1ab8f65` (M1 dashboard; the panel's target has no `format`)
**Should have been caught by:** offline test
**Introducing change reviewed:** unknown
**Prior art:** `docs/tw-stock-demo/bugs/2026-11-30-tw-stock-demo-stat-panels-no-data-under-30-day-range.md` (exact list of docs/tw-stock-demo/bugs) — read, different panels and cause (Prometheus range alignment); none other

## What happened

Operator screenshot, 2026-12-01 ~04:10 PST, hub Grafana `/d/tw-stock-demo` (tw-stock-demo v0.0.4, `9c3d5255`, code 2330,
last 6 months): the **Valuation** table panel shows "No data" with a red warning icon in its title; every other panel
renders (K-line, Volume, Institutional net flows, Last price 2280.00, Change percent 0.00 %, Market open Closed).

Read-only checks the same minute (Claude via the operator's hub pane, `stock-demo-pg-0`):
- `valuation` has 3 rows, newest `trade_date` 2026-11-30 (the 2026-12-01 07:30 UTC daily job `stock-demo-daily-29935170`
  completed); before that run the table was empty, so the panel had never been exercised with rows.
- `has_table_privilege('grafana_ro', 'valuation', 'SELECT')` is true; columns `code text, trade_date date, pe numeric,
  dividend_yield numeric, pb numeric` match the panel SQL.

Panel 3 at `9c3d5255` (`dashboards/tw-stock-demo.json`): target is only
`{"rawSql": "SELECT DISTINCT ON (code) code, trade_date, pe, dividend_yield, pb FROM valuation ORDER BY code, trade_date DESC"}`
— no `"format"` and no `"rawQuery"`. Panels 1 (K-line) and 7 (Volume) carry `"rawQuery": true, "format": "table"`;
panel 2 (Institutional net flows) also has neither but returns a time column and renders.

**Likely cause (not yet confirmed by the warning's hover text):** the PostgreSQL datasource defaults a target's format
to time series, and a time-series frame needs a time column; `trade_date` is a `date` and the query has no `time`
alias, so the frame conversion fails once rows exist. Confirm by hovering the warning icon (or the panel's query
inspector) before writing the fix spec.

## Fix options (for triage)

Add `"rawQuery": true, "format": "table"` to panel 3's target (and to panel 2 for consistency), and extend the asset
test (`tests/test_assets.py`) so every PostgreSQL target must declare `format`. Live check: the panel shows the 5 codes.

## Scope notes for the v0.0.5 patch (operator, 2026-12-01)

- Label the dashboard time zone plainly as Taipei time (UTC+8): the `Asia/Taipei` zone shows as "CST" in Grafana's time picker, which the operator found confusing ("That's confusing"). Keep the zone itself (daily bars must fall on Taipei trading dates).
- Remove Saturday/Sunday from the charts: no data on market-closed days (operator relaying a friend's request: "we should remove Sat/Sun as there are no data (market closed)").
- Thousands separators on large numbers (operator 2026-12-01: "can we add , to make number easy to read?", on Institutional net flows, axis shows 45000000): set the panels' unit to Grafana's `locale` (renders 45,000,000 in the viewer's locale) for Institutional net flows and Volume.
- Optional, operator to confirm: Change percent shows 0.00 % in red; Taiwan convention shows unchanged in a neutral colour.
