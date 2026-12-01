# tw-stock-demo v0.0.5b — deeper backfill: the 6-month view starts with full history and a full MA60

**Status:** SPEC WRITTEN — rev 1 (Claude, 2026-12-01), not dispatched; not yet reviewed; intents pending
**Parent:** [`tw-stock-demo-v0.0.5-dashboard-polish.md`](tw-stock-demo-v0.0.5-dashboard-polish.md). It is enabling work
of the same release, a child spec. Everything you need is in this file.
**Approval:** operator 2026-12-01 — extras for v0.0.5: "Hide MA until full window, Neutral unchanged colour, Deeper backfill"
**Project / version:** OOB `tw-stock-demo`, `v0.0.5`
**Repo / branch:** `wilddog64/tw-stock-demo`, its own task branch from `v0.0.5` (cut from `main` at `9c3d5255`), landed
onto `v0.0.5`. The parent edits `dashboards/`, `tests/test_assets.py`, `tests/test_sql.py`, `docs/data-model.md`,
`docs/operations.md` and `CHANGELOG.md`. This spec edits none of them, so the two run in parallel without conflicts.
The parent's CHANGELOG line covers this change.
**Risk:** low-medium (one manifest argument and docs. More upstream requests per backfill run: 44 TWSE instead of 24,
and up to 11 FinMind instead of 6.)
**Worker:** Luna
**Implementer:** Luna (codex, `gpt-6-luna`). **Verifier:** Claude, from `## Acceptance` only.
**Intent approved:** pending
**Filed:** 2026-12-01

## Why

The dashboard opens on "Last 6 months" (`now-6M`). The hub's history starts in early July 2026 because the backfill Job
runs `stockdemo.export backfill` with the default `--months 6` (`deploy/jobs.yaml:84`, `stockdemo/export.py:85`).
`backfill()` fetches the current month plus the 5 before it (`stockdemo/export.py:60-66`), which on 2026-12-01 means
July–December. So the left edge of the default view is near the start of history. Parent Change 6 hides each MA until
its window is full, so on the hub MA60 would appear only from late September. With deeper history every MA line spans
the whole default view.

### How many months: 11

- `backfill(months=N)` fetches month `M-(N-1)` through the current month `M`, where M is UTC `today()`, starting from
  the 1st of the earliest month.
- The view starts at `today − 6 months`, which is on or after the 1st of month `M-6`. Between the first fetched day and
  the view start there are therefore at least `N-7` whole calendar months.
- MA60 needs 59 earlier bars at the view's first bar.
- Trading days per month, from TWSE `STOCK_DAY` for 2330 (probes below): Jan 2026 21, Feb 2026 12 (Lunar New Year),
  Mar 22, Apr 20, May 20.
- `N = 10` gives at least 3 whole months, and the Lunar New Year case Feb+Mar+Apr is 12+22+20 = 54 < 59, which fails.
- `N = 11` gives at least 4 whole months, and the worst case Jan+Feb+Mar+Apr is 21+12+22+20 = 75 ≥ 59.
- For a backfill run on 2026-12-01 (view starts 2026-06-01), N = 11 fetches Jan 2026 onward: 95 bars before the view.

`--months 11` is passed by the Job only. The CLI default stays 6 (`docs/operations.md:9-11` stay true).

### External behaviour proof (rule: prove external behaviour before dispatch)

Read-only `curl` probes from m4-air, 2026-12-01 12:45–12:50 UTC, generic curl User-Agent, ≥ 4 s apart. These are the
endpoints the loader's backfill uses: `stockdemo/export.py:71` (TWSE) and `:78` (FinMind, used for OTC and failed
months). TPEx is not used by backfill. Daily runs read its `tpex_mainboard_daily_close_quotes` (latest day only), so no
older-month TPEx behaviour is needed.

| Request | HTTP | Time | Result |
|---|---|---|---|
| TWSE `STOCK_DAY?response=json&date=20260201&stockNo=2330` | 200 | 1.57 s | `stat: OK`, title `115年02月 2330 台積電 各日成交資訊`, 12 rows, first `115/02/02` |
| TWSE same, `date=20260101` | 200 | 0.12 s | `stat: OK`, 21 rows `115/01/02`…`115/01/30` |
| TWSE same, `date=20260301` / `20260401` / `20260501` | 200 | — | `stat: OK`, 22 / 20 / 20 rows |
| TWSE `STOCK_DAY` `date=20260101&stockNo=0050` (ETF) | 200 | — | `stat: OK`, 21 rows |
| FinMind `TaiwanStockPrice&data_id=6488&start_date=2026-02-01&end_date=2026-02-28` | 200 | 0.59 s | `msg: success`, 12 rows, first `2026-02-02` |

- **Fields:** the responses carry `fields` `日期, 成交股數, 成交金額, 開盤價, 最高價, 最低價, 收盤價, 漲跌價差, 成交筆數, 註記`,
  ROC dates and comma-separated numbers.
- **Parsing:** `parse_stock_day` and `parse_finmind` at `9c3d5255` parsed the February probes into 12 rows each
  (2330 `2026-02-02` open 1750.00 … source `twse`; 6488 `2026-02-02` open 495.0 … source `finmind`).
- **No limit hit:** no throttle or error was seen at ≥ 4 s spacing.
- **TWSE pacing:** TWSE blocks rapid calls (`docs/data-sources.md:36`). The loader already waits 3 s before every TWSE
  call after the first (`stockdemo/export.py:72`).
- **FinMind limit:** FinMind's unauthenticated hourly limit is not verified here; the docs say only "limited"
  (`docs/data-sources.md:37`). This change raises FinMind use from 6 to 11 calls per run, all for 6488. If every TWSE
  month failed, it would add up to 44 more calls.

### Requests and duration per backfill run

There are 4 TWSE tickers (2330, 2317, 2454, 0050) and 1 OTC ticker (6488) (`stockdemo/config.py:6`).

| | `--months 6` (today) | `--months 11` |
|---|---|---|
| TWSE `STOCK_DAY` | 24 | 44 |
| FinMind | 6 | 11 |
| Minimum TWSE sleep | 23 × 3 s = 69 s | 43 × 3 s = 129 s |
| Typical run (0.1–1.6 s per request observed) | ~1.5 min | ~3–4 min |

Both are well inside `activeDeadlineSeconds: 1800` (`deploy/jobs.yaml:62`).

Worst case, every request timing out (`fetch.get_json`: 20 s timeout, 1 retry after 1 s), is about 44 s per TWSE
month plus its FinMind fallback. At 11 months that exceeds 1800 s, and the Job is killed (`backoffLimit: 1`). That
only happens when TWSE is down; the daily CronJob keeps loading, and the next sync re-runs the backfill. See operator
question 1.

### Idempotence and interplay with the hub jobs

- **Re-runs are safe.** `daily_bar` has primary key `(code, trade_date)` (`sql/schema.sql:1`), and `sql/load.sql:3`
  upserts with `ON CONFLICT(code,trade_date) DO UPDATE`. Re-running the backfill updates rows in place and never
  duplicates. `tests/test_sql.py:48-53` already loads the same CSVs twice and asserts equal row counts.
- **The backfill runs on every sync.** It is an ArgoCD `Sync` hook with `BeforeHookCreation` (`deploy/jobs.yaml:58-59`),
  so it runs on every sync of the tw-stock-demo app, including the v0.0.5 pin bump. That is 44 + 11 upstream requests
  per sync instead of 24 + 6.
- **Overlap with the daily CronJob is harmless.** The CronJob `stock-demo-daily` runs at `30 7 * * 1-5` UTC
  (`deploy/jobs.yaml:8`). If a sync's backfill overlaps it, both upsert by key with the same prices; the last writer
  sets `source`. Valuation and flows are untouched: backfill writes header-only CSVs for them (`stockdemo/export.py:81`).

## Change 1 — the backfill Job asks for 11 months (`deploy/jobs.yaml:84`)

`command: [python, -m, stockdemo.export, backfill, --out, /work, --months, "11"]`

The `"11"` must be quoted: Kubernetes `command` items are strings, and a bare `11` parses as a YAML integer and the
API server rejects it. Change nothing else in the file. `activeDeadlineSeconds`, `backoffLimit`, the hooks, the
CronJob and the load container stay as they are; `tests/test_assets.py:123` asserts 1800.

## Change 2 — tests (`tests/test_export.py`)

- **New `test_backfill_job_requests_eleven_months`.**
  - Parse `deploy/jobs.yaml` with `yaml.safe_load_all` (`pytest.importorskip("yaml")`, the pattern of
    `tests/test_assets.py`).
  - Take the `Job` named `stock-demo-backfill`, then its initContainer `export`.
  - Assert that `command` equals
    `["python", "-m", "stockdemo.export", "backfill", "--out", "/work", "--months", "11"]` and that every item is a
    `str`.
  - Assert that the CronJob's export command is unchanged: `[..., "daily", "--out", "/work"]`.
- **New `test_backfill_eleven_months_are_consecutive_and_paced`.**
  - `STOCKDEMO_TICKERS=2330:tse,6488:otc`; monkeypatch `ex.fetch.get_json` to record URLs and return `{"data": []}`.
  - Run `ex.backfill(tmp_path, months=11, sleeper=sleeps.append)`.
  - The TWSE URLs' `date` values are 11 distinct `YYYYMM01` strings: consecutive months ending with the current UTC
    month, oldest first.
  - The FinMind URLs for `data_id=6488` cover the same 11 months.
  - `sleeps == [3] * 10`.

  This test passes on today's code too. It is a positive control that the argument means what the Why section
  assumes, not a must_not.

## Change 3 — docs

- **`docs/architecture.md:42`:** replace "for the last N months (default 6)" with "for the last 11 months (the Job
  passes `--months 11`; the CLI default is 6), so the default 6-month view starts with at least 59 earlier bars for
  MA60".
- **`docs/data-sources.md:36-38` (Rate limits):** after the TWSE line, add "A backfill run makes 44 TWSE `STOCK_DAY`
  requests (4 listed stocks × 11 months; about 3–4 minutes) and 11 FinMind requests for 6488; it runs on every ArgoCD
  sync (Sync hook)."

## What NOT to Do

- Touch only the files in `## Files`.
- Do not change `stockdemo/` (the CLI default stays 6), `sql/`, `dashboards/`, `tests/test_assets.py`,
  `tests/test_sql.py`, `docs/data-model.md`, `docs/operations.md`, `CHANGELOG.md` (the parent owns those),
  `activeDeadlineSeconds`, `backoffLimit`, or the hook annotations.
- No network in tests.

## Files

| File | Change |
|---|---|
| `deploy/jobs.yaml` | edit `:84` (Change 1) |
| `tests/test_export.py` | edit (Change 2: two new tests) |
| `docs/architecture.md` | edit `:42` (Change 3) |
| `docs/data-sources.md` | edit after `:36` (Change 3) |

## Contract readers

The backfill Job command and its `--months` value (grep of tw-stock-demo at `9c3d5255` for `backfill`, `--months`,
`jobs.yaml`, 2026-12-01):
- **writer:** `deploy/jobs.yaml:84`, edited.
- **reader of the argument:** `stockdemo/export.py:85`, `--months` `type=int`. The quoted "11" arrives as a string
  argv item and argparse converts it.
- **readers of `deploy/jobs.yaml`:**
  - `tests/test_assets.py:107-123` reads the load containers, the script, volumes, `backoffLimit` and
    `activeDeadlineSeconds`, none of which change; it does not read the export initContainer command;
  - `tests/test_sql.py:111` rewrites the load command, unchanged;
  - `kustomization.yaml` includes the file (resource list, unchanged);
  - `tests/test_export.py`: new tests.
- **docs:**
  - `docs/architecture.md:42` (updated);
  - `docs/operations.md:9-11` describe the CLI default 6, still true (no change);
  - `docs/operations.md:57` describes re-running the Job (unchanged).
- **hub:** ArgoCD syncs the manifest. k3d-manager pins the source at
  `scripts/etc/argocd/applicationsets/tw-stock-demo.yaml:30`; Claude bumps it after merge. No k3d-manager reader of the
  Job command (grep of `scripts/`, `bin/`: none).

## Acceptance

```yaml
must:
  - id: V5B-M1
    text: the backfill Job runs stockdemo.export backfill with --months 11 (string items); the daily CronJob command is unchanged
  - id: V5B-M2
    text: backfill(months=11) requests 11 consecutive months ending in the current month, for TWSE and FinMind, with 3 s between TWSE calls
  - id: V5B-M3
    text: on the hub, after the v0.0.5 sync, every code has bars from the first trading day of month (sync month - 10) and at least 59 bars before the default view's start; no duplicate (code, trade_date)
  - id: V5B-M4
    text: docs/architecture.md and docs/data-sources.md state 11 months, the request counts and that the backfill runs on each sync
must_not:
  - id: V5B-N1
    text: a backfill Job without --months 11 (the v0.0.4 manifest) passes the tests (red on 9c3d5255)
  - id: V5B-N2
    text: a backfill Job whose --months value is a YAML integer, or whose CronJob command changed, passes the tests (red on 9c3d5255 as the argument is absent)
evidence:
  - id: V5B-E1
    proves: [V5B-M1, V5B-M2, V5B-N1, V5B-N2]
    kind: offline
    command: >-
      make test and make lint (Claude on m4). test_backfill_job_requests_eleven_months is red on the 9c3d5255
      manifest. Mutants: "11" → "10"; "11" → bare 11; --months removed; daily command given --months 11; each makes
      it fail. test_backfill_eleven_months_are_consecutive_and_paced passes on 9c3d5255 and on the change, and fails
      with the backfill sleep changed from 3 to 1
    intent: >-
      Pending operator approval. The tests now fail if the backfill job stops asking for 11 months of history or
      if the setting is written in a way Kubernetes would reject.
  - id: V5B-E2
    proves: [V5B-M3]
    kind: offline
    command: >-
      Claude runs python3 -m stockdemo.export backfill --out <scratch> --months 11 from the change once on m4 (real
      upstream calls, the loader's own pacing; 44 TWSE + 11 FinMind requests, ~3-4 min). Then it loads the CSVs twice
      into a throwaway postgres:17-alpine with sql/schema.sql + sql/load.sql and checks: every code has min(trade_date)
      in the first week of month (today - 10 months); count of bars before (today - 6 months) is at least 59 per code;
      row counts are equal after the second load; no stderr TWSE/FinMind errors (or each one is listed)
    intent: >-
      Pending operator approval. A real 11-month backfill fetches enough history for every stock, at the polite
      pace, and loading it twice does not create duplicates.
  - id: V5B-E3
    proves: [V5B-M3]
    kind: live
    command: >-
      After the operator merges the v0.0.5 PR and runs make hub-deploy (Claude bumps the pin and runs make
      hub-promote-status first). Read-only checks through the operator's hub pane:
      kubectl -n stock-demo get job stock-demo-backfill shows Complete;
      the export container log lists no failed month (or each is named);
      psql in stock-demo-pg-0: SELECT code, min(trade_date), count(*), count(*) FILTER (WHERE trade_date < now() - interval '6 months') FROM daily_bar GROUP BY code
      shows min(trade_date) in the first week of month (sync month - 10) and at least 59 pre-range bars per code;
      SELECT count(*) - count(DISTINCT (code, trade_date)) FROM daily_bar = 0.
      Operator screenshot of /d/tw-stock-demo, default 6-month range: candles and all four MA lines span the whole
      chart.
    intent: >-
      Pending operator approval. On the hub, the default six-month chart starts full from its left edge, with every
      moving-average line drawn all the way across.
  - id: V5B-E4
    proves: [V5B-M4]
    kind: offline
    command: Claude reads the docs diff against Changes 1-2 and the request table in Why
    intent: >-
      Pending operator approval. The docs say how far back history goes and how many requests a backfill makes to
      the exchange.
interface:
  - deploy/jobs.yaml Job stock-demo-backfill export command (--months 11)
```

## Pre-fix red record (Claude, m4-air, 2026-12-01)

At `9c3d5255` the Job command is `[python, -m, stockdemo.export, backfill, --out, /work]` (`deploy/jobs.yaml:84`), with
no `--months`. The planned equality assertion fails on it, so N1 and N2 are red. The consecutive-months test passes
on `9c3d5255`; it is the positive control.

## Worker definition of done

`make test` green (report pass/skip counts and each skip reason), `make lint` clean. No network. The worktree `.git` is
read-only: do not commit; list the changed files in your last message.

## Open questions for the operator

1. **Worst-case Job duration.** With TWSE fully down, 11 months of timeouts can exceed the Job's 1800 s deadline, and
   the run is killed (no data harm; the daily job keeps loading). Recommended: keep 1800 s for v0.0.5. Raising it means
   changing `tests/test_assets.py:123`, which the parent spec owns.
2. **Requests on every sync.** The backfill re-runs on each ArgoCD sync: 55 requests, ~3–4 min. Recommended: accept for
   v0.0.5 (syncs are rare: pin bumps). A later change could skip months already in the table.
