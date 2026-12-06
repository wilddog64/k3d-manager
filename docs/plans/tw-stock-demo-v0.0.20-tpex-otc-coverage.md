# tw-stock-demo v0.0.20 — 上櫃 (TPEx/OTC) valuation, institutional flows and index

**Status:** SPEC — 2026-12-06; awaiting /spec-review, Neon review and intent approval; schedule time tuned after the Mon 2026-12-07 captures (does not block review); was DRAFT — sources proven 2026-12-06 (fixtures `6942cde`)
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

## Design decision: robust to publish time (Claude, 2026-12-06, operator "yes, please start writing v0.0.20 spec")

Each TPEx row carries its own `Date`, and `load.sql` upserts on `(code, trade_date)`. So a run that sees the previous
day's TPEx data writes correct rows for that earlier date (an idempotent re-upsert), never today's date with stale
numbers. The only cost of running before TPEx publishes is a missing day for OTC rows. The run logs that case on
stderr. Monday's captures decide whether the CronJob time (`deploy/jobs.yaml:8`, `30 7 * * 1-5`) moves. That is a
separate one-line change with its own intent, outside this spec.

## Change

1. `stockdemo/parse.py`, two new parsers (style matches `parse_bwibbu` / `parse_tpex`):
   - `parse_tpex_peratio(data, allowed=None)`: for each row whose stripped `SecuritiesCompanyCode` is in `allowed`
     (default: every configured code), emit `code`, `trade_date=roc_date(r["Date"])`, `pe=number(r.get("PriceEarningRatio"))`,
     `dividend_yield=number(r.get("YieldRatio"))`, `pb=number(r.get("PriceBookRatio"))`.
   - `parse_tpex_3insti(data, allowed=None)`: same filter. `trade_date=roc_date(r["Date"])`; `foreign_net`, `trust_net`,
     `dealer_net`, `total_net` from these exact keys, read with `r[key]` (a missing key raises, so an upstream rename
     fails the whole source loudly instead of writing zeros): `"ForeignInvestorsInclude MainlandAreaInvestors-Difference"`,
     `"SecuritiesInvestmentTrustCompanies-Difference"`, `"Dealers-Difference"`, `"TotalDifference"`. Each value is
     `int(number(v) or 0)`, as `parse_t86` does. Never read `"Dealers -TotalSell"`.
2. `stockdemo/export.py`:
   - `urls()` gains `"tpex_valuation": "https://www.tpex.org.tw/openapi/v1/tpex_mainboard_peratio_analysis"` and
     `"tpex_flows": "https://www.tpex.org.tw/openapi/v1/tpex_3insti_daily_trading"`.
   - In `daily()`, inside `if latest:`, after the TWSE valuation/flows blocks: when at least one configured ticker is
     `otc`, fetch each TPEx endpoint **once** (not per ticker), parse with `allowed` = the `otc` codes, and extend `vals` / `flows`.
     Each source sits in its own `try/except Exception`, printing `TPEx valuation: <exc>` / `TPEx flows: <exc>` to stderr.
     A TPEx failure never removes TWSE rows, and a TWSE failure never removes TPEx rows.
   - For each TPEx source whose parsed rows all carry a `trade_date` other than `latest`, print one stderr line
     `TPEx <valuation|flows>: data date <d>, latest <latest> (not yet published)` and keep the rows.
   - No `otc` ticker configured → no TPEx valuation/flows request. Exit code rules are unchanged (bars only).
     `backfill()` is unchanged.
3. Docs: `docs/data-sources.md` (two rows: endpoint, dates in ROC, shares, irregular keys, current day only),
   `docs/architecture.md:39-40` (daily step names the TPEx sources) and its failure table, `docs/operations.md:66`
   (the symptom row adds "OTC rows missing for a day: the run came before TPEx published; see the `not yet published` stderr line"),
   `CHANGELOG.md` `[Unreleased]` `### Added`.

## Files

| File | Change |
|---|---|
| `stockdemo/parse.py` | two parsers |
| `stockdemo/export.py` | two URLs, TPEx block in `daily()` |
| `tests/test_parse.py` | parser tests (new functions only) |
| `tests/test_export.py` | daily tests (new functions only; no existing test body changes) |
| `tests/fixtures/README.md` | only if a new fixture is added (none planned) |
| `docs/data-sources.md`, `docs/architecture.md`, `docs/operations.md`, `CHANGELOG.md` | docs |

## Contract readers

- `valuation.csv` / `flows.csv` columns (`export.py:24-25`), unchanged. Readers: `sql/load.sql:4-9` (upsert on
  `(code, trade_date)`), unchanged.
- Tables `valuation` / `inst_flow`: `dashboards/tw-stock-demo.json:102` (flows panel) and `:139-149` (valuation:
  `DISTINCT ON (v.code)` latest row). OTC rows now appear, with no query change. `docs/data-model.md:61-62,70`, unchanged.
- `urls()` keys: `tests/test_export.py:9` maps URL substrings to fixtures. The new paths (`tpex_mainboard_peratio_analysis`,
  `tpex_3insti_daily_trading`) match no existing key. The existing test's `fake` raises `AssertionError` for them,
  `daily()` catches that, and its assertions still hold. The worker must confirm this by running the unchanged test.

## Acceptance

```yaml
must:
  - id: M1
    text: With 6488:otc configured and the 2026-12-04 fixtures, daily() writes valuation.csv row 6488,2026-12-04,32.55,1.33,2.09 and flows.csv row 6488,2026-12-04,-810174,905,-106151,-915420, alongside the TWSE rows.
  - id: M2
    text: Each TPEx endpoint is requested exactly once per daily run, and not at all when no otc ticker is configured.
  - id: M3
    text: A TPEx data date older than the TWSE latest date keeps the rows under their own date and prints the "not yet published" line.
  - id: M4
    text: make test-all is green; docs name the two TPEx sources and the publish-time symptom.
must_not:
  - id: N1
    text: OTC stocks get no valuation or flows rows from daily().   # red on 6942cde (v0.0.20 branch, pre-change)
  - id: N2
    text: A TPEx failure removes TWSE valuation/flows rows, or a TWSE failure removes TPEx rows, or either changes the exit code.   # mutant - one try around both TPEx and TWSE blocks
  - id: N3
    text: A renamed TPEx flows column becomes zeros instead of failing the flows source.   # mutant - r.get(key) instead of r[key]
  - id: N4
    text: flows uses Dealers -TotalSell, or foreign_net omits mainland/foreign dealers.   # mutant - foreign excl. dealers key
  - id: N5
    text: TPEx rows are stamped with the TWSE latest date instead of their own Date.   # mutant - trade_date=latest
  - id: N6
    text: An existing test function body changes or is removed.
evidence:
  - id: E1
    kind: offline
    proves: [M1, M2, M3, M4, N1, N2, N3, N4, N5, N6]
    command: by Claude - make test-all in tw-stock-demo (pyflakes, pytest, Docker test-sql); new tests red on 6942cde; each named mutant red; existing test bodies unchanged
    intent: "Proves before release that the OTC stock gets its P/E, yield, P/B and institutional buy/sell numbers from TPEx, with the exact figures TPEx published for 2026-12-04, and that one source failing never wipes out the other."
  - id: E2
    kind: live
    proves: [M1, M3]
    command: after the PR merges, the pin bump syncs and the next weekday CronJob runs - Claude reads (read-only) the export log and the valuation and inst_flow rows for 6488 on the newest trade date, and the Grafana valuation panel shows 6488
    intent: "After the next weekday run, the dashboard's valuation table and flows chart show the OTC stock 6488 with that day's numbers; if TPEx had not published yet, the log says so and the next run fills in."
interface:
  - stockdemo.parse.parse_tpex_peratio, parse_tpex_3insti
  - stockdemo.export.urls keys tpex_valuation, tpex_flows
```

## What NOT to do

- Do NOT edit this spec or the frozen run spec. Do NOT update k3d-manager files, create a PR, skip hooks, or touch files outside `## Files`.
- Do NOT change `deploy/jobs.yaml` (the schedule is a separate change), `sql/`, dashboards, `backfill()`, the MIS poller or FinMind.
- Do NOT add the TPEx index, 興櫃 stocks, retries, or a second CronJob.
- Do NOT reach the network in tests. Use the `6942cde` fixtures through `fixture_data` and monkeypatched `fetch.get_json`.

## Worker environment

No network. Gate: `make test-all` (Docker available for `test-sql`; if Docker is absent in the sandbox, say so. Claude reruns it).

## Not in scope

- Emerging-market (興櫃) stocks.
- Changing FinMind backfill or the MIS poller.
