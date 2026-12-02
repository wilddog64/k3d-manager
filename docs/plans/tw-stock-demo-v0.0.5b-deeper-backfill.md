# tw-stock-demo v0.0.5b — deeper backfill: the 6-month view starts with full history and a full MA60

**Status:** LIVE-VERIFIED — tw-stock-demo v0.0.5 (`de51e5c`) on the hub via deploy/hub `52e7254a` (2026-12-01): Claude read-only checks plus operator screenshot and Grafana search (evidence ~/.local/share/k3d-manager/evidence/v0.0.5/tsd-v005-live-screenshot.txt); was: LANDED — tw-stock-demo `1b0082b` on `v0.0.5` (2026-12-01, dispatch `tsd-v005b-deeper-backfill`, Luna); offline-verified by Claude (make test 29 passed/3 skipped, new tests 0 skipped, red on the 9c3d5255 manifest, 5/5 mutants killed); live V5B-E3 after the v0.0.5 PR merge and hub-deploy
**Parent:** [`tw-stock-demo-v0.0.5-dashboard-polish.md`](tw-stock-demo-v0.0.5-dashboard-polish.md) (enabling work of the
same release, child spec). Everything you need is in this file.
**Approval:** operator 2026-12-01 — extras for v0.0.5: "Hide MA until full window, Neutral unchanged colour, Deeper backfill"
**Project / version:** OOB `tw-stock-demo`, `v0.0.5`
**Repo / branch:** `wilddog64/tw-stock-demo`, own task branch from `v0.0.5` (cut from `main` at `9c3d5255`), landed onto
`v0.0.5`.
- The parent edits `dashboards/`, `tests/test_assets.py`, `tests/test_sql.py`, `docs/data-model.md`,
  `docs/operations.md` and `CHANGELOG.md`. This spec edits none of them, so the two can run in parallel.
- The parent's CHANGELOG line names 0.0.5b. If 0.0.5b does not land before the v0.0.5 PR, Claude removes that clause
  from `CHANGELOG.md` before opening the PR.
**Risk:** low-medium. It changes one manifest argument plus tests and docs, and each backfill run makes more upstream
requests: 44 TWSE instead of 24, and 11 FinMind instead of 6.
**Worker:** Luna
**Implementer:** Luna (codex, `gpt-6-luna`). **Verifier:** Claude, from `## Acceptance` only.
**Dispatch condition:** V5B-E2 (the live backfill probe) recorded green before dispatch. Done 2026-12-01, see Why.
**Intent approved:** operator, 2026-12-01
**Approval words:** V5B-E1..E4 ("Approve and dispatch both"); operator decisions: 1800 s deadline kept and rerun-on-every-sync accepted for v0.0.5 ("Accept both (Recommended)")
**Filed:** 2026-12-01

## Why

The dashboard opens on "Last 6 months" (`now-6M`). The hub's history starts in early July 2026:
- the backfill Job runs `stockdemo.export backfill` with the default `--months 6` (`deploy/jobs.yaml:84`,
  `stockdemo/export.py:85`);
- `backfill()` fetches the current month and the 5 before it (`stockdemo/export.py:60-66`), which on 2026-12-01 means
  July–December.

So the left edge of the default view is near the start of history. Parent Change 6 hides each MA until its window is
full, so on the hub MA60 would appear only from late September. With deeper history every MA line spans the whole
default view.

### How many months: 11

- `backfill(months=N)` fetches from the 1st of month `M-(N-1)` through the current month `M`. M comes from
  `dt.date.today()`, the container's local date (`stockdemo/export.py:61`; UTC in the hub pod).
- The view starts at `today − 6 months`, on or after the 1st of month `M-6`. That leaves at least `N-7` whole calendar
  months between the first fetched day and the view start.
- MA60 needs 59 earlier bars at the view's first bar.
- Trading days per month (live probe below): Feb 2026 12 (Lunar New Year), Mar 22, Apr 20, May 20, Jun 21, Jul 22,
  Aug 21, Sep 20, Oct 19, Nov 21. Jan 2026 had 21 (TWSE probe).
- `N = 10` leaves at least 3 whole months. The Lunar New Year case Feb+Mar+Apr = 12+22+20 = 54 < 59, so it fails.
- `N = 11` leaves at least 4 whole months. The worst case is a set of 4 months that includes Lunar New Year, such as
  Jan+Feb+Mar+Apr = 21+12+22+20 = 75, or Feb+Mar+Apr+May = 74. Both are ≥ 59.

A backfill run on 2026-12-01 (view starts 2026-06-01) fetches February–December 2026: **74 bars before the view** for
each code (live probe).

`--months 11` is passed by the Job only. The CLI default stays 6, so `docs/operations.md:9-11` stays true.

### External behaviour proof (rule: prove external behaviour before dispatch)

**Single-month probes.** Read-only `curl` from m4-air, 2026-12-01 12:45–12:50 UTC, generic curl User-Agent, at least
4 s apart. These are the endpoints the backfill uses: `stockdemo/export.py:71` (TWSE) and `:78` (FinMind, for OTC and
for months whose TWSE call raised).

| Request | HTTP | Time | Result |
|---|---|---|---|
| TWSE `STOCK_DAY?response=json&date=20260201&stockNo=2330` | 200 | 1.57 s | `stat: OK`, title `115年02月 2330 台積電 各日成交資訊`, 12 rows, first `115/02/02` |
| TWSE same, `date=20260101` | 200 | 0.12 s | `stat: OK`, 21 rows `115/01/02`…`115/01/30` |
| TWSE same, `date=20260301` / `20260401` / `20260501` | 200 | — | `stat: OK`, 22 / 20 / 20 rows |
| TWSE `STOCK_DAY` `date=20260101&stockNo=0050` (ETF) | 200 | — | `stat: OK`, 21 rows |
| FinMind `TaiwanStockPrice&data_id=6488&start_date=2026-02-01&end_date=2026-02-28` | 200 | 0.59 s | `msg: success`, 12 rows, first `2026-02-02` |

- `parse_stock_day` and `parse_finmind` at `9c3d5255` parsed the February probes into 12 rows each.
- TPEx is not used by backfill. Daily runs read its latest day only.

**V5B-E2 live backfill probe** (Claude, m4-air, 2026-12-01 12:57:23–12:59:52 UTC, Python 3.13.6, tw-stock-demo
`9c3d5255` `stockdemo/` code; the loader's own User-Agent and pacing):
- **Run:** `stockdemo.export backfill --months 11` exited 0 in **149 s**. That is 44 TWSE `STOCK_DAY` calls with the
  43 × 3 s sleeps (129 s) plus about 20 s of request time, and 11 FinMind calls for 6488.
- **stderr:** 11 lines, exactly the expected `TWSE 6488 <month>: OTC uses FinMind` notices. No TWSE or FinMind
  failures.
- **Output:** `bars.csv` had 995 rows. Loading it into throwaway `postgres:17-alpine` with `sql/schema.sql` +
  `sql/load.sql` gave 995 rows after the first load and **995 after the second**.
- **Per code:** 0050, 2317, 2330, 2454 (source `twse`) and 6488 (source `finmind`) each have min `2026-02-02`, max
  `2026-12-01`, 199 bars, **74 before 2026-06-01**.
- **Per month:** all 11 months are present, and each month's count is equal across the five codes: Feb 12, Mar 22,
  Apr 20, May 20, Jun 21, Jul 22, Aug 21, Sep 20, Oct 19, Nov 21, Dec 1. FinMind's OTC bars for 6488 match the TWSE
  trading days exactly.

**Rate limits**
- **TWSE:** TWSE blocks rapid calls (`docs/data-sources.md:36`). The loader waits 3 s before every TWSE call after the
  first (`stockdemo/export.py:72`).
- **FinMind:** "Limit amount of request, 300/hour" without a token, 600/hour with one (FinMind quickstart,
  `https://finmind.github.io/quickstart/`, "流量限制", fetched 2026-12-01). A run makes 11 calls, at worst 55 if every
  TWSE month also falls back. Both are well under 300/hour.

### Requests and duration per backfill run

There are 4 TWSE tickers (2330, 2317, 2454, 0050) and 1 OTC ticker (6488) (`stockdemo/config.py:6`).

| | `--months 6` (today) | `--months 11` |
|---|---|---|
| TWSE `STOCK_DAY` | 24 | 44 |
| FinMind | 6 | 11 |
| Minimum TWSE sleep | 69 s | 129 s |
| Measured run | — | 149 s |

`activeDeadlineSeconds` is 1800 (`deploy/jobs.yaml:62`). In the worst case every request times out
(`fetch.get_json`: 20 s timeout, 1 retry after 1 s), which is about 44 s per TWSE month plus its FinMind fallback. At
11 months that can exceed 1800 s, and the Job is then killed (`backoffLimit: 1`). See operator question 1.

### Silent gaps

`parse_stock_day` returns `[]` for a JSON reply without `data` (`stockdemo/parse.py:46-53`). A throttle or no-data
reply therefore drops a month **without** an exception, so there is no FinMind fallback and no stderr line. The tests
cannot see this. V5B-E2 (done, above) and V5B-E3 check that each code has 11 months with equal counts across codes.

### Idempotence and interplay with the hub jobs

- **No duplicates.** `daily_bar` has primary key `(code, trade_date)` (`sql/schema.sql:1`). `sql/load.sql:3` upserts
  with `ON CONFLICT(code,trade_date) DO UPDATE`, so re-runs update in place and cannot duplicate. This is confirmed by
  `tests/test_sql.py:48-53` and the V5B-E2 second load.
- **Runs on every sync.** The backfill is an ArgoCD `Sync` hook with `BeforeHookCreation` (`deploy/jobs.yaml:58-59`).
  It runs on every sync of the tw-stock-demo app, including the v0.0.5 pin bump: 55 upstream requests and about
  2.5 min per sync.
- **Overlap with the daily job.** The daily CronJob `stock-demo-daily` runs at `30 7 * * 1-5` UTC
  (`deploy/jobs.yaml:8`). If a sync's backfill overlaps it, both upsert by key with the same prices, and the last
  writer sets `source`. The backfill writes header-only valuation and flows CSVs (`stockdemo/export.py:81`), so those
  tables are untouched.

## Change 1 — the backfill Job asks for 11 months (`deploy/jobs.yaml:84`)

`command: [python, -m, stockdemo.export, backfill, --out, /work, --months, "11"]`

- Quote `"11"`: Kubernetes `command` items are strings, and a bare `11` is a YAML integer that the API server rejects.
- Change nothing else in the file: `activeDeadlineSeconds`, `backoffLimit`, the hooks, the CronJob and the load
  container stay as they are. `tests/test_assets.py:123` asserts 1800.

## Change 2 — tests (`tests/test_export.py`)

Locate files from the test file: `root = Path(__file__).resolve().parents[1]`, as `tests/test_sql.py:95` does. Do not
use the working directory.

- **New `test_backfill_job_requests_eleven_months`:**
  - parse `root / "deploy/jobs.yaml"` with `yaml.safe_load_all`;
  - `yaml = pytest.importorskip("yaml")` is allowed only if `make test` on m4 does not skip it (PyYAML is installed
    there; Claude checks the skip count is 0 for this test);
  - take the `Job` named `stock-demo-backfill` and its initContainer `export`;
  - assert `command == ["python", "-m", "stockdemo.export", "backfill", "--out", "/work", "--months", "11"]` and that
    every item is a `str`;
  - assert the CronJob's export command is still `["python", "-m", "stockdemo.export", "daily", "--out", "/work"]`.
- **New `test_backfill_eleven_months_are_consecutive_and_paced`:**
  - set `STOCKDEMO_TICKERS=2330:tse,6488:otc`;
  - monkeypatch `ex.fetch.get_json` to record URLs and return `{"data": []}`;
  - read `today = datetime.date.today()` once, immediately before calling `ex.backfill(tmp_path, months=11,
    sleeper=sleeps.append)`;
  - compute the expected months from `today` exactly as `backfill` does: start at `(today.year, today.month)`, step
    back 10 times, then reverse, oldest first. This uses the local date, as `stockdemo/export.py:61` does; do not use
    UTC;
  - assert the TWSE URLs' `date` values equal those 11 months as `YYYYMM01`, and the FinMind URLs for `data_id=6488`
    have `start_date` on the 1st of the same 11 months;
  - assert `sleeps == [3] * 10`.

  This test passes on today's code as well. It is a positive control showing the argument means what Why assumes; it
  is not a must_not.

## Change 3 — docs

- **`docs/architecture.md:42-44`:**
  - replace "Backfill (Job `stock-demo-backfill`, run once):" with "Backfill (Job `stock-demo-backfill`, an ArgoCD
    Sync hook that runs on every sync):";
  - replace "for the last N months (default 6)" with "for the last 11 months (the Job passes `--months 11`; the CLI
    default is 6), so the default 6-month view starts with at least 59 earlier bars for MA60".
- **`docs/data-sources.md` (Rate limits, after `:36`):** add "A backfill run makes 44 TWSE `STOCK_DAY` requests (4
  listed stocks × 11 months; about 2.5 minutes with the 3 s pacing) and 11 FinMind requests for 6488 (FinMind allows
  300 unauthenticated requests per hour); it runs on every ArgoCD sync (Sync hook)."
- **`docs/development.md:14`** (`tests/test_export.py` row): append ", the backfill Job's 11-month argument and
  consecutive months".

## What NOT to Do

- Touch only the files in `## Files`.
- Do not change:
  - `stockdemo/` (the CLI default stays 6), `sql/`;
  - `dashboards/`, `tests/test_assets.py`, `tests/test_sql.py`, `docs/data-model.md`, `docs/operations.md`,
    `CHANGELOG.md` (the parent owns those);
  - `activeDeadlineSeconds`, `backoffLimit`, the hook annotations.
- No network in tests.

## Files

| File | Change |
|---|---|
| `deploy/jobs.yaml` | edit `:84` (Change 1) |
| `tests/test_export.py` | edit (Change 2: two new tests) |
| `docs/architecture.md` | edit `:42-44` (Change 3) |
| `docs/data-sources.md` | edit after `:36` (Change 3) |
| `docs/development.md` | edit `:14` (Change 3) |

## Contract readers

The backfill Job command and its `--months` value. Grep of tw-stock-demo at `9c3d5255` for `backfill`, `--months`,
`jobs.yaml`, `test_export`, 2026-12-01.

- **writer:** `deploy/jobs.yaml:84` — edited.
- **reader of the argument:** `stockdemo/export.py:85` (`--months`, `type=int`). argparse converts the string `"11"`.
- **readers of `deploy/jobs.yaml`:**
  - `tests/test_assets.py:107-123` reads the load containers, the script, volumes, `backoffLimit` and
    `activeDeadlineSeconds`, not the export initContainer command; unchanged;
  - `tests/test_sql.py:111` rewrites the load command; unchanged;
  - `kustomization.yaml` lists the file as a resource; unchanged;
  - `tests/test_export.py` — new tests.
- **docs:**
  - `docs/architecture.md:42-44` and `docs/development.md:14` — updated;
  - `docs/operations.md:9-11` (CLI default 6) — still true;
  - `docs/operations.md:57` (re-running the Job) — unchanged.
- **hub:** ArgoCD syncs the manifest. k3d-manager pins the source at
  `scripts/etc/argocd/applicationsets/tw-stock-demo.yaml:30`; Claude bumps it after merge. No k3d-manager reader of the
  Job command (grep of `scripts/`, `bin/`: none).

## Acceptance

```yaml
must:
  - id: V5B-M1
    text: the backfill Job runs stockdemo.export backfill with --months 11 (string items); the daily CronJob command is unchanged
  - id: V5B-M2
    text: backfill(months=11) requests 11 consecutive months ending in the current local month, for TWSE and FinMind, with 3 s between TWSE calls
  - id: V5B-M3
    text: a real 11-month backfill gives every code 11 months of bars, each month's count equal across the five codes, at least 59 bars before the default view's start, and the same row count after loading twice; on the hub the same holds after the v0.0.5 sync
  - id: V5B-M4
    text: docs/architecture.md, docs/data-sources.md and docs/development.md state 11 months, the request counts and that the backfill runs on each sync
must_not:
  - id: V5B-N1
    text: a backfill Job without --months 11 (the v0.0.4 manifest) passes the tests (red on 9c3d5255)
  - id: V5B-N2
    text: a backfill Job whose --months value is a YAML integer, or whose CronJob command changed, passes the tests (red on 9c3d5255 only because the argument is absent; the real proof is the two V5B-E1 mutants bare 11 and CronJob changed)
evidence:
  - id: V5B-E1
    proves: [V5B-M1, V5B-M2, V5B-N1, V5B-N2]
    kind: offline
    command: >-
      make test and make lint (Claude on m4); both new tests run (0 skipped). test_backfill_job_requests_eleven_months
      is red on the 9c3d5255 manifest. Mutants, each making it fail: "11" → "10"; "11" → bare 11; --months removed;
      the daily command given --months 11. test_backfill_eleven_months_are_consecutive_and_paced passes on 9c3d5255
      and on the change, and fails with the backfill sleep changed from 3 to 1
    intent: >-
      Pending operator approval. The tests now fail if the backfill job stops asking for 11 months of history or
      if the setting is written in a way Kubernetes would reject.
  - id: V5B-E2
    proves: [V5B-M3]
    kind: live
    command: >-
      Live probe by Claude before dispatch (done 2026-12-01, m4-air, Python 3.13.6, stockdemo/ at 9c3d5255; it is a
      dispatch condition): one run of stockdemo.export backfill --months 11 against the real TWSE and FinMind
      (44 + 11 requests at the loader's pacing), then the CSVs are loaded twice into throwaway postgres:17-alpine with
      sql/schema.sql + sql/load.sql. Checks: exit 0 and only the expected OTC notices on stderr; equal row counts
      after both loads; per code min(trade_date) in the first week of month (today - 10 months) and at least 59 bars
      before (today - 6 months); SELECT code, date_trunc('month', trade_date), count(*) GROUP BY 1, 2 shows 11 months
      per code with counts equal across the five codes per month. Result: 149 s, rc 0, 995 rows twice, 2026-02-02 to
      2026-12-01, 74 pre-view bars per code, all 11 months equal across codes
    intent: >-
      Pending operator approval. A real 11-month backfill fetches every month for every stock at the polite pace,
      with no month silently missing, and loading it twice does not create duplicates.
  - id: V5B-E3
    proves: [V5B-M3]
    kind: live
    command: >-
      After the operator merges the v0.0.5 PR and runs make hub-deploy (Claude bumps the pin and runs make
      hub-promote-status first). Read-only checks through the operator's hub pane:
      kubectl -n stock-demo get job stock-demo-backfill shows Complete;
      the export container log has only OTC notices (any other line is named);
      psql in stock-demo-pg-0: SELECT code, min(trade_date), count(*) FILTER (WHERE trade_date < now() - interval '6 months') FROM daily_bar GROUP BY code
      shows min(trade_date) in the first week of month (sync month - 10) and at least 59 pre-view bars per code;
      SELECT code, date_trunc('month', trade_date), count(*) FROM daily_bar GROUP BY 1, 2
      shows counts equal across the five codes for every month from (sync month - 10).
      Operator screenshot of /d/tw-stock-demo, default 6-month range: candles and all four MA lines span the whole
      chart.
    intent: >-
      Pending operator approval. On the hub, the default six-month chart starts full from its left edge, with every
      moving-average line drawn all the way across and no month missing.
  - id: V5B-E4
    proves: [V5B-M4]
    kind: offline
    command: Claude reads the docs diff against Changes 1-2 and the request table in Why
    intent: >-
      Pending operator approval. The docs say how far back history goes, that it reloads on each deploy sync, and
      how many requests a backfill makes to the exchange.
interface:
  - deploy/jobs.yaml Job stock-demo-backfill export command (--months 11)
```

## Pre-fix red record (Claude, m4-air, 2026-12-01)

- At `9c3d5255` the Job command is `[python, -m, stockdemo.export, backfill, --out, /work]` (`deploy/jobs.yaml:84`),
  with no `--months`. The planned equality assertion fails on it, so N1 is red.
- N2 is red on `9c3d5255` only because the argument is absent. The two V5B-E1 mutants (bare `11`; CronJob command
  changed) are what prove it.
- The consecutive-months test passes on `9c3d5255`. It is the positive control.

## Review dispositions (Fable, rev 1 → rev 2, 2026-12-01)

Fable blind review: NEEDS FIXES. Fable confirmed the arithmetic, the quoting, idempotence and that no file overlaps
the parent. All 11 findings adopted; Claude re-checked the cited lines at `9c3d5255`.

1. **Flaky month test — adopted.** `backfill()` uses local `dt.date.today()` (`stockdemo/export.py:61`). The test now
   reads `datetime.date.today()` once, right before the call, and builds the expected months the same way.
2. **Missing middle month invisible — adopted.** `parse_stock_day` returns `[]` silently (`stockdemo/parse.py:46-53`).
   E2 and E3 now require 11 months per code with equal counts across codes. The live run shows FinMind (6488) matches
   TWSE trading days exactly, so no legitimate difference was found.
3. **"run once" wording — adopted.** The `docs/architecture.md:42` edit now says it is a Sync hook that runs on every
   sync.
4. **E2 is not offline — adopted.** E2 is relabelled as a live probe by Claude before dispatch and made a dispatch
   condition. It was **run now** (149 s, rc 0, 995 rows twice, 74 pre-view bars per code, all months equal). The run
   also corrected rev 1: 11 months fetched on 2026-12-01 starts in **February**, not January (74 bars before the
   view, not 95).
5. **FinMind limit — adopted.** Cited: 300/hour unauthenticated (FinMind quickstart, fetched 2026-12-01). Removed
   from the operator questions.
6. **N2 red only by absence (nit) — adopted.** The two mutants are named as the real proof. The yaml test must not
   skip on m4.
7. **Test paths (nit) — adopted.** Files are located with `Path(__file__).resolve().parents[1]`
   (`tests/test_sql.py:95`).
8. **Vacuous duplicate check (nit) — adopted.** Removed from E3; equal-after-second-load stays in E2.
9. **`docs/development.md:14` (nit) — adopted.** Added to Change 3 and Files; there is no overlap with the parent.
10. **Parent CHANGELOG names 0.0.5b (nit) — adopted.** The header notes that Claude removes the clause if 0.0.5b
    does not land.
11. **Intent approval (nit) — kept pending.**

## Worker definition of done

`make test` green (report pass/skip counts and each skip reason), `make lint` clean. No network. The worktree `.git` is
read-only: do not commit; list the changed files in your last message.

## Open questions for the operator

1. **Worst-case Job duration.** With TWSE fully down, 11 months of timeouts can exceed the Job's 1800 s deadline and
   the run is killed. There is no data harm, and the daily job keeps loading. Recommended: keep 1800 s for v0.0.5;
   raising it means changing `tests/test_assets.py:123`, which the parent spec owns.
2. **Requests on every sync.** The backfill re-runs on each ArgoCD sync: 55 requests, about 2.5 min (measured 149 s).
   Recommended: accept for v0.0.5, since syncs are rare (pin bumps). A later change could skip months already in the
   table.
