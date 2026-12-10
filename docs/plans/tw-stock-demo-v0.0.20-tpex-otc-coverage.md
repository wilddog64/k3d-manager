# tw-stock-demo v0.0.20 — 上櫃 (TPEx/OTC) valuation and institutional flows

**Status:** LIVE-VERIFIED — E2 proven 2026-12-09 (12:30Z run; DB read by Claude, Grafana screenshot by operator). PR #22 merged `945593d` (2026-12-09 01:14Z, review/argon posted after the Neon findings were addressed); pin bumped on k3d-manager-v1.49.0; was LANDED a66c13b on tw-stock-demo `v0.0.20` (Luna `tsd-v0020-tpex`; Claude-verified 2026-12-08: lint, pytest 60, test-sql 7, red on 6942cde, 9 mutants killed; offline_tested). Live E2 after the release PR merges and the next 12:30Z weekday run
**Live evidence (E2, complete — Claude read-only on m5 2026-12-09 12:31Z + operator Grafana screenshot 2026-12-09; dispatch mark live_verified a66c13b):** Grafana "Taiwan Stock Demo", code 6488: Valuation row 6488 環球晶 12/09 P/E 29.8 / yield 1.45% / P/B 1.92 (= DB to display precision); Institutional net flows shows 12/09 bars for foreign/trust/dealer → E2 proven end to end. Data layer: CronJob `stock-demo-daily-29946990` (scheduled 12:30Z) Complete; load COPY 10/9/10/10/7, export log empty (no source errors). Postgres (read-only session): 6488 `valuation` 2026-12-09 pe 29.84 / yield 1.45 / pb 1.92 and `inst_flow` 2026-12-09 total_net −423031 (foreign −155414, trust −214999, dealer −52618); `daily_bar` 6488 latest 2026-12-09 → M1 same-day at the data layer. Observation: every TWSE ticker's latest row is 2026-12-08 in all three tables; TWSE OpenAPI `STOCK_DAY_ALL` and `BWIBBU_ALL` still served `Date 1151208` at 12:32Z (20:32 Taipei) — TWSE OpenAPI publishes the day after, TPEx the same evening; pre-existing source property, not a v0.0.20 regression.
**Filed:** 2026-12-05
**Operator decision (2026-12-05):** "yes" to filing a plan stub for TPEx coverage (OOB project: no ideas row)
**Operator decision (2026-12-06):** "go with your recommendation" — v0.0.20 is valuation and flows only; the TPEx index moves to a later version as accumulate-from-now (no history source); weekday publish-time captures taken by Claude on Mon 2026-12-07.
**Intent approved:** operator, 2026-12-08
**Intent approval words:** "Approved" (operator, 2026-12-08, after the E1 and E2 intents were shown in full)
**Repo / branch:** `wilddog64/tw-stock-demo`, branch `v0.0.20` from `main` `31fa1f7` (created 2026-12-06)
**Implementer:** Luna (codex). **Verifier:** Claude.
**Risk:** low to medium (new external sources; exporter and schedule touch)

## PR #22 Neon diff review (`tsd-v0020-pr22-review`, 2026-12-09): NEEDS FIXES, none blocking

Claude checked each against `a66c13b`; all real; merge approved by the operator with an admin override (Argon-named
required check, see memory-bank). Carried to the next tw-stock release as one follow-up:

1. MEDIUM: `parse_bwibbu`/`parse_t86` take every configured ticker (`allowed or [...]`), not only `tse`; an OTC code in
   TWSE data duplicates `(code, trade_date)` and `load.sql`'s `ON CONFLICT DO UPDATE` aborts the whole load. Not hit
   today (6488 is the only `otc` code; TWSE feeds list TWSE stocks only). Fix: pass `allowed=tse`, `allowed is None`.
2. MEDIUM: failure-independence test checks `vals` for the `T86` case; should check `net` and that 2330 survives.
3. LOW: stale-date test asserts `vals+net` together; assert each.
4. LOW: `parse_tpex_peratio` uses `.get()` for the three fields; a TPEx key rename writes NULLs silently. Index them.
5. LOW: no parser cases for `"--"`, `""`, `None`, `"1,234"`, or `parse_tpex_3insti(x, []) == []`.
6. Nit (kept): the two TPEx index fixtures are reserved for the later index release; say so in `tests/fixtures/README.md`.

## Rev 2 changes (Neon review 1, `tsd-v0020-spec-neon`)

1. HIGH: `ForeignDealers-Difference` is `0` in both fixture rows, so the fixture alone cannot tell the combined foreign
   key from the foreign-excluding-dealers key. N4's test now edits an in-memory copy, as
   `tests/test_parse.py:28-34` does for T86.
2. HIGH: the stale-data line now fires only on non-empty rows whose newest `trade_date` is **older** than `latest`
   (TPEx can be newer than TWSE).
3. HIGH: `latest` comes from TWSE bars only, so an OTC-only ticker list skipped TPEx without any message. The TPEx block
   now runs whenever an `otc` ticker is configured. M2 names the two new endpoints only (the bars endpoint is still
   fetched per OTC ticker, unchanged).
4. MEDIUM: the TPEx endpoints serve only the latest day, so a run that is sometimes early **loses** a day for good. The
   CronJob time is back in scope (Change 4, value from Monday's captures). E2 proves M1 only.
5. MEDIUM: valuation and flows are isolated from each other as well as from TWSE. `daily` is in `interface`.
6. MEDIUM: the old N6 (existing test bodies unchanged) moved to What NOT to do as a diff check; N6 now pins the
   stale-line rules from item 2 and the OTC-only case from item 3.
7. MEDIUM: Contract readers rebuilt with file:line (tests, writers, schema, SQL tests, dashboard `:113`).
8. MEDIUM: CHANGELOG uses the repo's `## v0.0.20 (unreleased)` with flat bullets.
9. LOW: `tests/fixtures/README.md` removed from Files. Stale DRAFT text removed. E1 names the doc inspection.

## Problem

OTC stocks (`otc` in `STOCKDEMO_TICKERS`, default 6488) get daily bars (TPEx OpenAPI
`tpex_mainboard_daily_close_quotes`), live quotes (MIS `otc_` prefix) and backfill (FinMind). Three datasets are
TWSE-only today, so OTC rows stay empty:

| Data | Current source (`stockdemo/export.py:12-13`) | OTC gap |
|---|---|---|
| P/E, dividend yield, P/B | TWSE `BWIBBU_ALL` | no valuation for OTC stocks |
| Institutional net buy/sell (三大法人) | TWSE `T86` | no flows for OTC stocks |
| Market index | TWSE `MI_5MINS_HIST` (TAIEX) | no 櫃買指數 |

## Scope

1. Valuation and institutional flows for `otc` tickers from TPEx open data, written into the existing
   `valuation.csv` / `flows.csv` with the same columns.
3. The daily CronJob time, so the run comes after TPEx publishes the day (Change 4).
2. ~~Optionally the TPEx index~~ — out of v0.0.20 (operator 2026-12-06); later version, accumulated daily from `tpex_index` + `tpex_daily_trading_index`, since neither serves history.

## Before spec review (done; kept for the record)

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
`ForeignDealers-Difference` is `0` in both fixture rows (6488, 5347), so the fixture alone cannot distinguish the combined
foreign key from the excluding-dealers key; tests that pin the key edit an in-memory copy.

Findings that shape the spec:
- **Index history:** `tpex_index` and `tpex_daily_trading_index` serve the current month only and take no date
  parameter, so a TPEx index backfill needs another source (not found in the OpenAPI catalogue). If the index stays in
  scope, either accumulate it daily from these endpoints or prove a history endpoint first.
- **Two date formats** in one family: ROC (`1151204`) everywhere except `tpex_index` (Gregorian).
- **Publish time unknown for a weekday:** Last-Modified on Saturday 15:30 GMT (23:30 Taipei) looks like a nightly
  regeneration, not the first publish. The daily CronJob runs 07:30 UTC (15:30 Taipei); whether Friday's data is out by
  then is unproven. **Owed before intent approval (rev 3 fills Change 4):** captures of the four endpoints' `Date` and Last-Modified on a trading day
  at about 07:00, 07:30 and 09:00 UTC (first chance Mon 2026-12-07). Scheduled (operator 2026-12-06: "schedule … off launchd"): one-off LaunchAgent `com.k3d-manager.tpex-weekday-capture` on m4 (kept awake by caffeinate), 06:57Z, 07:27Z, 09:03Z Mon 2026-12-07; script `~/.local/share/k3d-manager/tpex-weekday/capture.sh`, results in `…/tpex-weekday/summary.txt` and one directory per run; the agent removes its plist and unloads itself after three runs or after 10:00Z. Next session: read `summary.txt` into this plan; a missing run stays missing.

## Design decision: publish time (Claude, 2026-12-06; rev 2 after Neon)

Each TPEx row carries its own `Date`, and `load.sql` upserts on `(code, trade_date)`. So a run that sees the previous
day's TPEx data writes correct rows for that earlier date (an idempotent re-upsert), never today's date with stale
numbers. But the endpoints take no date and serve only the latest trading day. If day T's run is early and day T+1's
run is late enough, **day T's OTC rows are never written**. A run that is always early is consistent (OTC lags one
trading day). A run that is sometimes early loses days. So the run time is part of this spec (Change 4). It is set
from Monday's captures to a time after TPEx's first weekday publish, with margin. The stderr line (Change 2) makes an
early run visible, and `docs/operations.md` tells the operator to re-run the Job by hand before the next trading day,
exactly as it already does for a failed run (`docs/operations.md:64`).

## Change

1. `stockdemo/parse.py`, two new parsers (style matches `parse_bwibbu` / `parse_tpex`):
   - `parse_tpex_peratio(data, allowed=None)`: for each row whose stripped `SecuritiesCompanyCode` is in `allowed`
     (default: every configured code), emit `code`, `trade_date=roc_date(r["Date"])`, `pe=number(r.get("PriceEarningRatio"))`,
     `dividend_yield=number(r.get("YieldRatio"))`, `pb=number(r.get("PriceBookRatio"))`.
   - `parse_tpex_3insti(data, allowed=None)`: same filter, with `trade_date=roc_date(r["Date"])`.
     - `foreign_net`, `trust_net`, `dealer_net` and `total_net` come from these exact keys, read with `r[key]`:
       `"ForeignInvestorsInclude MainlandAreaInvestors-Difference"`, `"SecuritiesInvestmentTrustCompanies-Difference"`,
       `"Dealers-Difference"`, `"TotalDifference"`.
     - A missing key raises, so an upstream rename fails the whole source loudly instead of writing zeros.
     - Each value is `int(number(v) or 0)`, as `parse_t86` does.
     - Never read `"Dealers -TotalSell"` or the foreign-excluding-dealers difference.
2. `stockdemo/export.py`:
   - `urls()` gains `"tpex_valuation": "https://www.tpex.org.tw/openapi/v1/tpex_mainboard_peratio_analysis"` and
     `"tpex_flows": "https://www.tpex.org.tw/openapi/v1/tpex_3insti_daily_trading"`.
   - In `daily()`, after the existing `if latest:` block and before `_write`, add a separate block. Let
     `otc = [c for c, m in tickers() if m == "otc"]`. When `otc` is non-empty, whether or not `latest` is set:
     - fetch each new endpoint **once** (not per ticker), parse with `allowed=otc`, and extend `vals` / `flows`;
     - valuation and flows each sit in their **own** `try/except Exception`, printing `TPEx valuation: <exc>` /
       `TPEx flows: <exc>` to stderr. A failure of one never removes the other's rows or any TWSE rows, and a TWSE
       failure never removes TPEx rows.
   - Stale-data line: when `latest` is set and a TPEx source parsed **non-empty** rows whose newest date
     `d = max(r["trade_date"] for r in rows)` is **older** than `latest` (`d < latest`), print one stderr line
     `TPEx <valuation|flows>: data date <d ISO>, latest <latest ISO> (not yet published)` and keep the rows. A TPEx date
     equal to or newer than `latest` prints nothing.
   - No `otc` ticker configured: no request to either new endpoint, and no new stderr output.
   - Exit code rules are unchanged (bars only). `backfill()` and the per-ticker `urls()["tpex"]` bars fetch are unchanged.
3. Docs:
   - `docs/data-sources.md`: two rows (endpoint, dates in ROC, shares, irregular keys, current day only). Also update
     `:32`, the publishing-times line, with the measured TPEx publish time and the new run time.
   - `docs/architecture.md`: `:8` and `:38` get the new schedule; `:39-40` (the daily step) names the TPEx sources; the
     failure table gets a TPEx row.
   - `docs/operations.md` (symptom table near `:64-66`): add the row "OTC valuation/flows missing for a day: the run
     came before TPEx published (stderr `not yet published`); re-run the daily Job by hand before the next trading day".
   - `CHANGELOG.md`: a new `## v0.0.20 (unreleased)` section above `## v0.0.19 (unreleased)`, with flat `- ` bullets
     matching existing entries.
4. `deploy/jobs.yaml:8`: `schedule` changes from `"30 7 * * 1-5"` to **`"30 12 * * 1-5"`** (12:30 UTC, 20:30 Taipei),
   from the rev 3 captures below: the only time seen after both endpoints' weekday publish on both days, with 30
   minutes' margin after the 12:00 regeneration.
   `backoffLimit`, command and image are unchanged.

## Weekday captures (rev 3, read 2026-12-08)

From `~/.local/share/k3d-manager/tpex-weekday/summary.txt` on m4 (40 rows, read-only GETs). The table gives each
endpoint's newest `Date` and its Last-Modified time.

| Run (UTC) | valuation (`peratio_analysis`) | flows (`3insti_daily_trading`) |
|---|---|---|
| Mon 06:57, 07:27 | 1151204 (Fri), LM 06:00 | 1151204 (Fri), LM 06:00 |
| Mon 09:03 | 1151204 (Fri) | HTTP 525 (body not JSON) |
| Mon 12:03 | **1151207**, LM 12:00 | **1151207**, LM 12:00 |
| Tue 09:35 | 1151207 (Mon), LM 08:00 | **1151208**, LM 08:00 |
| Tue 10:05 to 11:35 | **1151208**, LM 10:00 | 1151208, LM 10:00 |
| Tue 12:05 | 1151208, LM 12:00 | 1151208, LM 12:00 |

What the captures show:

- **The files regenerate every two hours, on even UTC hours** (Last-Modified 06:00, 08:00, 10:00, 12:00).
- **Valuation publishes later than flows.**
  - Tue: valuation first at the 10:00 regeneration, flows at 08:00.
  - Mon: valuation absent at 09:03 and present by 12:03, so it first appeared at 10:00 or at 12:00 (unproven which).
- **The old 07:30Z run is always a trading day early** for both endpoints. Today's production rows would carry the
  previous day's OTC numbers (correct date, one day late) and lose days whenever the lag varies.
- **12:30Z is the earliest time proven on both days.** 10:30Z would have worked on Tuesday, but Monday is unproven
  between 09:03 and 12:00.
- **The 525 was seen once, on Mon at 09:03, and never at 12:03 or later.** No retry is added: Change 2's per-source
  `try/except` keeps the other rows, the stderr line shows it, and `docs/operations.md` says to re-run the Job by hand.
  This keeps the change to the schedule value only.
- **TWSE sources are unaffected by the later run:** `docs/data-sources.md:32` already relies on them being out by
  15:30 Taipei (07:30Z), and a later run only reads the same day's files. The same line's "TPEx publishes the day's
  close earlier than TWSE" holds for TPEx bars, not for these two endpoints; Change 3 rewrites `:32` with the measured
  times.

## Files

| File | Change |
|---|---|
| `stockdemo/parse.py` | two parsers |
| `stockdemo/export.py` | two URLs, TPEx block in `daily()` |
| `deploy/jobs.yaml` | CronJob `schedule` only |
| `tests/test_parse.py` | parser tests (new functions only) |
| `tests/test_export.py` | daily tests (new functions only; no existing test body changes) |
| `docs/data-sources.md`, `docs/architecture.md`, `docs/operations.md`, `CHANGELOG.md` | docs |

## Contract readers

Built by grep at `6942cde` (`git grep -n "valuation\|inst_flow\|flows\|urls()\|STOCKDEMO_TICKERS\|schedule"`).

**CSV writers and columns**
- `stockdemo/export.py:24-25` (`VAL_FIELDS`, `FLOW_FIELDS`): unchanged.
- Writer `stockdemo/export.py:80` (`daily()` `_write`): now includes TPEx rows.
- Writer `stockdemo/export.py:111` (`backfill()`): header-only `valuation.csv` / `flows.csv`, unchanged.

**SQL and schema**
- `sql/load.sql:4-9`: upsert on `(code, trade_date)`. Unchanged.
- `sql/schema.sql:2-3`: `valuation` metrics are nullable, so an empty TPEx P/E (loss-making company, `number("")` →
  None) loads. `inst_flow` columns are `NOT NULL`; the parser's `int(number(v) or 0)` never yields None. Unchanged.
- `tests/test_sql.py:501-502, 519, 536, 581`: load and upsert tests on these tables. Unchanged; they stay green.

**Dashboards**
- `dashboards/tw-stock-demo.json:113`: the flows `rawSql` reads `inst_flow` per `${code}`.
- `dashboards/tw-stock-demo.json:149`: the valuation `rawSql` shows the `DISTINCT ON (v.code)` latest row, with its
  `MM/DD` date shown.
- OTC rows now appear with no query change. A lagging OTC row shows its older date visibly.
- `tests/test_assets.py:13` (`PANEL_2_SQL`, verbatim): unchanged.
- `docs/data-model.md:61-62,70`: unchanged.

**`urls()` keys and `daily()` test fakes**
- `tests/test_export.py:8-22` (`test_daily_headers_and_degrade`): uses the default tickers (includes `6488:otc`).
  Its `fake` raises `AssertionError` for the new paths. `daily()` catches that, and its assertions still hold, including
  `flows.csv` with one line when T86 fails, because TPEx flows also fail there.
- `tests/test_export.py:41-48` (`test_daily_ticker_names`, `2330:tse,6488:otc`): its fake raises `StopIteration` for
  unknown URLs, which is caught by `except Exception`.
- `tests/test_export.py:88-101, 144-170, 181-197, 214`: set `STOCKDEMO_TICKERS="2330:tse"`, so no TPEx request.
  `:167` asserts `result.err == ""`, which holds only because no new stderr line appears without an `otc` ticker.
- All unchanged. The worker confirms by running them unedited.

**Schedule readers** (`deploy/jobs.yaml:8`)
- `docs/architecture.md:8, 38` and `docs/data-sources.md:32` are updated (Change 3).
- No test reads the schedule string (`git grep -n schedule -- tests` is empty at `6942cde`).

## Acceptance

```yaml
must:
  - id: M1
    text: With 6488:otc configured and the 2026-12-04 fixtures, daily() writes valuation.csv row 6488,2026-12-04,32.55,1.33,2.09 and flows.csv row 6488,2026-12-04,-810174,905,-106151,-915420, alongside the TWSE rows, also when 6488:otc is the only configured ticker.
  - id: M2
    text: Each new TPEx endpoint (tpex_valuation, tpex_flows) is requested exactly once per daily run, even with several otc tickers, and not at all when no otc ticker is configured.
  - id: M3
    text: A TPEx data date older than the TWSE latest date keeps the rows under their own date and prints the "not yet published" line; an equal or newer TPEx date, or no parsed TPEx rows, prints no such line.
  - id: M4
    text: make test-all is green; docs name the two TPEx sources, the new run time and the publish-time symptom; the CronJob schedule is "30 12 * * 1-5" (rev 3).
must_not:
  - id: N1
    text: OTC stocks get no valuation or flows rows from daily().   # red on 6942cde (v0.0.20 branch, pre-change)
  - id: N2
    text: A TPEx valuation failure removes TPEx flows rows (or the reverse), a TPEx failure removes TWSE valuation/flows rows, a TWSE failure removes TPEx rows, or any of these changes the exit code.   # red on 6942cde (no TPEx rows); mutants - one try around both TPEx sources; one try around TPEx and TWSE
  - id: N3
    text: A renamed TPEx flows column becomes zeros instead of failing the flows source.   # mutant - r.get(key) instead of r[key]
  - id: N4
    text: foreign_net uses the foreign-excluding-dealers difference, or dealer_net uses "Dealers -TotalSell" or anything but Dealers-Difference.   # test edits an in-memory copy of the fixture so ForeignDealers-Difference is non-zero (fixture value is 0) and "Dealers -TotalSell" differs; mutants - foreign excl. dealers key; dealer key
  - id: N5
    text: TPEx rows are stamped with the TWSE latest date instead of their own Date.   # mutant - trade_date=latest; test uses a TWSE latest later than 2026-12-04
  - id: N6
    text: The "not yet published" line appears when the TPEx date is equal to or newer than latest, or when no TPEx rows parsed, or TPEx is skipped because latest is None.   # mutants - != instead of <; all() over empty rows; TPEx block inside if latest
evidence:
  - id: E1
    kind: offline
    proves: [M1, M2, M3, M4, N1, N2, N3, N4, N5, N6]
    command: by Claude - make test-all in tw-stock-demo (pyflakes, pytest, Docker test-sql); new tests red on 6942cde where marked; each named mutant red; diff check that no existing test function body in tests/test_parse.py or tests/test_export.py changed or was removed (vs 6942cde); Claude reads the doc and CHANGELOG diffs for M4 and checks deploy/jobs.yaml schedule equals "30 12 * * 1-5"
    intent: "Proves before release that the OTC stock gets its P/E, yield, P/B and institutional buy/sell numbers from TPEx, with the exact figures TPEx published for 2026-12-04, and that one source failing never wipes out the other."
  - id: E2
    kind: live
    proves: [M1]
    command: after the PR merges, the pin bump syncs and the next weekday CronJob runs at the new time - Claude reads (read-only) the export log and the valuation and inst_flow rows for 6488, checks their trade_date is that day (not the previous trading day), and the Grafana valuation panel shows 6488
    intent: "After the next weekday run, the dashboard's valuation table and flows chart show the OTC stock 6488 with that same day's numbers, which shows the new run time comes after TPEx publishes."
interface:
  - stockdemo.parse.parse_tpex_peratio, parse_tpex_3insti
  - stockdemo.export.urls keys tpex_valuation, tpex_flows
  - stockdemo.export.daily (valuation.csv / flows.csv rows and stderr lines)
  - deploy/jobs.yaml stock-demo-daily schedule
```

## What NOT to do

- Do NOT edit this spec or the frozen run spec. Do NOT update k3d-manager files, create a PR, skip hooks, or touch files
  outside `## Files`.
- Do NOT change any existing test function body in `tests/test_parse.py` or `tests/test_export.py`, and do NOT remove
  one (diff-checked against `6942cde`).
- Do NOT change `deploy/jobs.yaml` beyond the `schedule` value, `sql/`, dashboards, `backfill()`, the per-ticker bars
  fetch, the MIS poller or FinMind. Do NOT add or edit fixture files.
- Do NOT add the TPEx index, 興櫃 stocks, retries, or a second CronJob.
- Do NOT reach the network in tests. Use the `6942cde` fixtures through `fixture_data` and monkeypatched
  `fetch.get_json`, and edit in-memory copies for N4.

## Worker environment

No network. Gate: `make test-all` (Docker available for `test-sql`; if Docker is absent in the sandbox, say so. Claude reruns it).

## Not in scope

- Emerging-market (興櫃) stocks.
- Changing FinMind backfill or the MIS poller.
- The TPEx index (a later version, accumulated daily).
