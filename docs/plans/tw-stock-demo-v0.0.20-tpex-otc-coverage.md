# tw-stock-demo v0.0.20 — 上櫃 (TPEx/OTC) valuation, institutional flows and index

**Status:** DRAFT — placeholder plan; not reviewed, no Acceptance, not dispatched
**Filed:** 2026-12-05
**Operator decision (2026-12-05):** "yes" to filing a plan stub for TPEx coverage (OOB project: no ideas row)
**Intent approved:** (pending)
**Repo / branch:** `wilddog64/tw-stock-demo`, new branch `v0.0.20` from `main` (after v0.0.19 merges)
**Implementer:** Luna (codex). **Verifier:** Claude.
**Risk:** low to medium (new external sources; exporter and schema touch)

## Problem

OTC stocks (`otc` in `STOCKDEMO_TICKERS`, default 6488) get daily bars (TPEx OpenAPI
`tpex_mainboard_daily_close_quotes`), live quotes (MIS `otc_` prefix) and backfill (FinMind). Three datasets are
TWSE-only today, so OTC rows stay empty:

| Data | Current source (`stockdemo/export.py:12-13`) | OTC gap |
|---|---|---|
| P/E, dividend yield, P/B | TWSE `BWIBBU_ALL` | no valuation for OTC stocks |
| Institutional net buy/sell (三大法人) | TWSE `T86` | no flows for OTC stocks |
| Market index | TWSE `MI_5MINS_HIST` (TAIEX) | no 櫃買指數 |

## Scope (to be firmed up before review)

1. Valuation and institutional flows for `otc` tickers from TPEx open data, written into the existing
   `valuation.csv` / `flows.csv` with the same columns.
2. Optionally the TPEx index as a second series beside TAIEX (decide at review: a dashboard change, not only export).

## Before spec review

- **Prove the sources first** (k3d-manager rule "prove external behaviour"): read-only captures of the TPEx endpoints
  for valuation, institutional trading and the index (URL, host, date, response shape, ROC-date format, publish time),
  saved under `tests/fixtures/` with a capture header. Endpoint names are **not yet verified**; do not guess them in
  the spec.
- Check whether TPEx flows report shares or lots and whether foreign dealers are split, as `parse_t86` does for TWSE.
- Contract readers: `stockdemo/export.py`, `tests/test_export.py` fixtures map, `docs/data-sources.md` table,
  `docs/architecture.md` failure table, dashboards reading `valuation` / `flows` (grep with file:line at spec time).

## Not in scope

- Emerging-market (興櫃) stocks.
- Changing FinMind backfill or the MIS poller.
