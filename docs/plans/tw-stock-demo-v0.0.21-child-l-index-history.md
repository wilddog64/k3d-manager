# tw-stock-demo v0.0.21 child L — full public history of 加權指數

**Status:** DRAFT — rev 1, 2026-12-13 (Claude); not reviewed; intents pending
**Parent:** `docs/plans/tw-stock-demo-v0.0.21-realtime-intraday-demo.md`; consumer: child K (240-day average), later MACD
**Approval:** friend, 2026-12-13, on how many years: "1. 能補多久就補多久"
**Intent approved:** (pending)
**Repo / branch:** `wilddog64/tw-stock-demo`, `v0.0.21` (base: child J's landed head; same kustomization and tests)
**Worker:** Luna (`gpt-6-luna`) via `bin/k3dm-codex-dispatch --project tw-stock-demo`
**Risk:** low

## Goal

The demo host's database holds every official daily bar of 加權指數 the exchange publishes, from 1999-01-05 on. Public, delayed data only.

## Proofs

| # | Claim | Proof |
|---|---|---|
| P1 | `MI_5MINS_HIST` starts at 1999-01-05; earlier dates answer `查詢日期小於88年1月5日` | m4, 2026-12-13, for 1998-12 and 1999-01 |
| P2 | Today only 11 months are loaded (about 220 trading days), too few for a 240-day average | `deploy/jobs.yaml`, `--months 11` |
| P3 | The backfill Job cannot simply ask for more: it runs at every deploy, stops after 1,800 s, and asks per share too | `deploy/jobs.yaml`, `stockdemo/export.py`, `deploy/demo-host/deploy.sh` |
| P4 | About 336 months at one request per 3 s take about 17 minutes | arithmetic; the pace is the existing one |

## Change

1. `stockdemo/index_history.py` (standard library, uses `fetch` and `parse_taiex_hist`): reads `/work/have.csv` (months present in `index_bar`, with their number of rows), asks for every missing month from 1999-01 to last month, newest first, at least 3 s apart.
   A month counts as missing when it has no row. Each finished month is written as its own file, so a stopped run keeps its progress. Three failures in a row end the run with a non-zero exit; a refused or odd answer never writes a row. Rows need
   `0 < low <= open, close <= high` and a date inside the asked month.
2. `deploy/demo-host/app/index-history.yaml`: CronJob `stock-demo-index-history`, daily 03:10 Taipei, `concurrencyPolicy: Forbid`, `activeDeadlineSeconds: 3600`, two containers as in child J (python without the database password; loader with it). Nothing
   missing: ends within seconds and asks the exchange nothing. The loader inserts with `ON CONFLICT DO NOTHING`, so it never changes a row of the daily job; volume, value and trades stay null.
3. `deploy.sh restore --to stockdemo` suspends this CronJob as it does `stock-demo-daily`. README: how to start it by hand once after the deploy.

## Contract readers

| Contract | Readers and writers |
|---|---|
| `index_bar` (`TAIEX`) | writers: backfill, daily, new: this job (insert only); readers: the two existing dashboards (60 rows or a time range, unaffected by older rows: to be shown by a test), child J's previous close, child K |

## Files

| File | Change |
|---|---|
| `stockdemo/index_history.py`, `stockdemo/index_history_load.sh`, `deploy/demo-host/app/index-history.yaml`, `tests/test_index_history.py` | new |
| `deploy/demo-host/app/kustomization.yaml`, `deploy/demo-host/deploy.sh`, `deploy/demo-host/README.md`, `docs/data-sources.md`, `CHANGELOG.md` | as above |
| `tests/test_sql.py`, `tests/sql/` | new cases only |
| `tests/test_demo_host.py`, `tests/test_demo_host_apparmor.py` | only the lists of workloads and the restore tests' expected calls |

## Tests (each by this name)

1 `test_asks_only_for_missing_months` · 2 `test_nothing_missing_asks_nothing` · 3 `test_pace_is_at_least_three_seconds` · 4 `test_stopped_run_keeps_its_months` · 5 `test_three_failures_end_the_run` · 6 `test_odd_answer_writes_nothing` (one case per
kind; control: a good month is written) · 7 `test_never_asks_before_1999` · 8 `test_history_never_changes_existing_rows` (real Postgres) · 9 `test_existing_dashboards_unchanged_by_old_rows` (real Postgres) · 10
`test_restore_suspends_the_history_job` · 11 `test_history_job_is_on_the_demo_host_only`.

## What NOT to do

- No change to the backfill Job, `--months`, `schema.sql`, `load.sql` or the public demo. No share history. No live cluster access.

## Acceptance

```yaml
must:
  - id: IH-1
    text: After complete runs the database holds an official bar for every trading day the exchange publishes from 1999-01-05 to last month.
must_not:
  - id: IH-N1
    text: The job changes or removes a bar that is already there.
  - id: IH-N2
    text: The job asks the exchange more often than once in 3 seconds, or for a month it already has.
evidence:
  - id: IH-E1
    proves: [IH-1, IH-N1, IH-N2]
    kind: offline
    intent: Show that the history loader fills only what is missing, politely, and never touches prices already saved.
    command: python3 -m pytest -q tests/test_index_history.py && make test-sql
  - id: IH-E2
    proves: [IH-1]
    kind: live
    intent: On your friend's VM, show that the index history reaches back to January 1999.
    command: select min(trade_date), count(*) from index_bar where code = 'TAIEX'
interface:
  - CronJob stock-demo-index-history on the demo host
```

## Customer question sent, 2026-12-16

Sent by the operator to the friend via LINE, 2026-12-16 (text drafted by Claude): which period the past statistics in panels 3 (均線趨勢 MA5) and 5 (多空訊號與過去準確率) use once history reaches 1999: (a) the last ~250 trading days (recommended) or (b) all of 1999 to today (~7,000 days). Also shown, for approval: history starts 1999-01-05 and saved prices are never changed; during market hours today's candle moves and data older than 30 s shows 連線中斷. Answer: pending (record verbatim when the operator relays it).

**Answer (customer, via LINE, 2026-12-16 06:20 PST, relayed by the operator as a screenshot):** first "a" (06:18), then
"用 b 好了" (06:20) — **final answer (b): use the whole history, 1999 to today (about 7,000 trading days)** for the
past statistics in panels 3 (均線趨勢 MA5) and 5 (多空訊號與過去準確率). He accepted the trade-off stated in the question
(samples span very different eras; the panels render somewhat slower).

Consequences for rev 2: panels 3 and 5 compute over the full stored history, not a 250-day window; rev 2 must bound the
render cost (for example precompute the statistics once per day after close, or limit the query to the columns needed)
and state a load-time target in Acceptance, since "slower" was accepted, not "unbounded".

**Operator agreement, 2026-12-16 ("sounds good") — required in rev 2:**
- Acceptance carries a measured load-time target with full history (proposed: page opens in under 2 s on the demo VM).
- The K-line chart opens on a recent window; full history is a scroll/zoom away. Panels 3 and 5 statistics use all history.
- Live check order: the operator opens and reviews the page first; only then is the customer told it is ready.
