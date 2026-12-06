# tw-stock-demo v0.0.20 — 上櫃 (TPEx/OTC) valuation, institutional flows and index

**Status:** DRAFT — sources proven 2026-12-06 (fixtures `6942cde` on tw-stock-demo `v0.0.20`); weekday publish-time capture owed; full spec next; not reviewed, no Acceptance, not dispatched
**Filed:** 2026-12-05
**Operator decision (2026-12-05):** "yes" to filing a plan stub for TPEx coverage (OOB project: no ideas row)
**Operator decision (2026-12-06):** "go with your recommendation" — v0.0.20 is valuation and flows only; the TPEx index moves to a later version as accumulate-from-now (no history source); weekday publish-time captures taken by Claude on Mon 2026-12-07.
**Intent approved:** (pending)
**Repo / branch:** `wilddog64/tw-stock-demo`, branch `v0.0.20` from `main` `31fa1f7` (created 2026-12-06)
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
2. ~~Optionally the TPEx index~~ — out of v0.0.20 (operator 2026-12-06); later version, accumulated daily from `tpex_index` + `tpex_daily_trading_index`, since neither serves history.

## Before spec review

- **Prove the sources first** (k3d-manager rule "prove external behaviour"): read-only captures of the TPEx endpoints
  for valuation, institutional trading and the index (URL, host, date, response shape, ROC-date format, publish time),
  saved under `tests/fixtures/` with a capture header. Endpoint names are **not yet verified**; do not guess them in
  the spec.
- Check whether TPEx flows report shares or lots and whether foreign dealers are split, as `parse_t86` does for TWSE.
- Contract readers: `stockdemo/export.py`, `tests/test_export.py` fixtures map, `docs/data-sources.md` table,
  `docs/architecture.md` failure table, dashboards reading `valuation` / `flows` (grep with file:line at spec time).

## Captures (done 2026-12-06, read-only, m4, 03:27:18Z; Taiwan market closed, last trading day 2026-12-04)

Endpoints taken from TPEx's own catalogue `https://www.tpex.org.tw/openapi/swagger.json` (225 paths; none of the four
takes a parameter). Fixtures in tw-stock-demo `tests/fixtures/` (`6942cde`), trimmed to 6488 and 5347; README rows
carry URL, time and Last-Modified.

| Need | Endpoint (`/openapi/v1/…`) | Shape | Maps to |
|---|---|---|---|
| Valuation | `tpex_mainboard_peratio_analysis` (897 rows) | `Date` ROC `1151204`, `SecuritiesCompanyCode`, `PriceEarningRatio`, `DividendPerShare`, `YieldRatio`, `PriceBookRatio` (strings) | `pe`, `dividend_yield` (= `YieldRatio`), `pb`; same as `BWIBBU_ALL` |
| Flows | `tpex_3insti_daily_trading` (889 rows) | `Date` ROC; buy/sell/difference per group, **shares** (as TWSE T86) | see below |
| Index | `tpex_index` (4 rows) | `Date` **Gregorian** `20261201`, `Open`, `High`, `Low`, `Close`, `Change` | OHLC; month to date only |
| Index volume | `tpex_daily_trading_index` (4 rows) | `Date` ROC, `TradeVolume`, `TradeAmount`, `NumberOfTransactions`, `TPExIndex` | volume, value, trades |

Flows mapping, checked arithmetically on 6488 (2026-12-04): `TotalDifference` −915420 =
`ForeignInvestorsInclude MainlandAreaInvestors-Difference` −810174 (= foreign excl. dealers −810174 + `ForeignDealers-Difference` 0)
+ `SecuritiesInvestmentTrustCompanies-Difference` 905 + `Dealers-Difference` −106151. So `foreign_net` = the combined
foreign difference (what `parse_t86` builds as `r[4] + r[7]`), `trust_net`, `dealer_net` = `Dealers-Difference`
(no self/hedge split upstream), `total_net` = `TotalDifference`. Key spellings are irregular and must be matched
exactly: a leading space in `" Foreign Investors … (Foreign Dealers excluded)-Total Sell"`, `"Foreign Dealers-TotalSell"`,
`"ForeignInvestorsInclude MainlandAreaInvestors-Difference"` (inner space), and an extra `"Dealers -TotalSell"`
(214132, not equal to `Dealers-TotalSell` 232959; meaning unknown, do not use).

Findings that shape the spec:
- **Index history:** `tpex_index` and `tpex_daily_trading_index` serve the current month only and take no date
  parameter, so a TPEx index backfill needs another source (not found in the OpenAPI catalogue). If the index stays in
  scope, either accumulate it daily from these endpoints or prove a history endpoint first.
- **Two date formats** in one family: ROC (`1151204`) everywhere except `tpex_index` (Gregorian).
- **Publish time unknown for a weekday:** Last-Modified on Saturday 15:30 GMT (23:30 Taipei) looks like a nightly
  regeneration, not the first publish. The daily CronJob runs 07:30 UTC (15:30 Taipei); whether Friday's data is out by
  then is unproven. **Owed before dispatch:** captures of the four endpoints' `Date` and Last-Modified on a trading day
  at about 07:00, 07:30 and 09:00 UTC (first chance Mon 2026-12-07). Scheduled (operator 2026-12-06: "schedule … off launchd"): one-off LaunchAgent `com.k3d-manager.tpex-weekday-capture` on m4 (kept awake by caffeinate), 06:57Z, 07:27Z, 09:03Z Mon 2026-12-07; script `~/.local/share/k3d-manager/tpex-weekday/capture.sh`, results in `…/tpex-weekday/summary.txt` and one directory per run; the agent removes its plist and unloads itself after three runs or after 10:00Z. Next session: read `summary.txt` into this plan; a missing run stays missing.

## Not in scope

- Emerging-market (興櫃) stocks.
- Changing FinMind backfill or the MIS poller.
