# tw-stock-demo v0.0.21 child L — full public history of 加權指數

**Status:** LANDED — tw-stock-demo@8e34ede7 (auto: land 2026-12-17; verify pending); (intents approved 2026-12-16) — rev 3, 2026-12-16 (Claude); rev 2 folded Fable and Neon rev 1 (`docs/reviews/2026-12-16-tw-stock-child-l-m-rev1-fable-neon.md`) and the customer's answer (b); rev 3 folds Neon rev 2 (`docs/reviews/2026-12-16-tw-stock-child-l-rev2-n-rev1-neon.md`, 2 blockers, code facts re-checked by Claude); intents pending
**Parent:** `docs/plans/tw-stock-demo-v0.0.21-realtime-intraday-demo.md`; consumers: child K (240-day average), later MACD; **sibling:** child N (`docs/plans/tw-stock-demo-v0.0.21-child-n-full-history-panel-speed.md`) keeps panels 3 and 5 fast once this history exists — **L and N deploy together**
**Approval:** friend, 2026-12-13, on how many years: "1. 能補多久就補多久"; 2026-12-16 panels 3/5 period: "用 b 好了" (full history)
**Intent approved:** operator, 2026-12-16
**Intent approval words:** "approved" (all evidence intents as listed in chat, verbatim from this spec)
**Repo / branch:** `wilddog64/tw-stock-demo`, `v0.0.21` (base: `960e1d5c`, child J landed)
**Worker:** Luna (`gpt-6-luna`) via `bin/k3dm-codex-dispatch --project tw-stock-demo`
**Risk:** low-medium (new nightly job against the exchange; insert-only into an existing table)

## Goal

The demo host's database holds every official daily bar of 加權指數 the exchange publishes, from 1999-01-05 on, filled
by a polite nightly job that keeps its progress. Public, delayed data only.

## Proofs

| # | Claim | Proof |
|---|---|---|
| P1 | `MI_5MINS_HIST` starts at 1999-01-05; earlier dates answer `查詢日期小於88年1月5日` | m4, 2026-12-13, for 1998-12 and 1999-01 |
| P2 | Today only 11 months are loaded (about 220 trading days), too few for a 240-day average | `deploy/jobs.yaml`, `--months 11` |
| P3 | The backfill Job cannot simply ask for more: it runs at every deploy, stops after 1,800 s, and asks per share too | `deploy/jobs.yaml:56-63`, `stockdemo/export.py`, `deploy/demo-host/deploy.sh` |
| P4 | 1999-01 to 2026-11 is 335 months; at one request per 5 s that is about 28 minutes | arithmetic |
| P5 | Dates before 2011 come with a **two-digit** ROC year: a live 1999-01 capture has `" 88/01/05"` (21 rows); `roc_date` (`stockdemo/parse.py:6-12`) accepts only 7 or 8 digits and rejects them | Fable/Neon capture 2026-12-16; code at `960e1d5c` |
| P6 | `fetch.get_json` retries once after 1 s by default (`stockdemo/fetch.py:7,17`), which would break the pace | code |
| P7 | Child J's live writer runs two containers side by side sharing an `emptyDir` `/work` (python without the DB password, `postgres` loader with it), hardened (`runAsNonRoot` 65534, read-only root, drop ALL, seccomp, AppArmor patch in the overlay) | `deploy/demo-host/app/index-live.yaml:13-51`, `app/kustomization.yaml` patches |
| P8 | `deploy.sh restore --to stockdemo` suspends `stock-demo-daily` and `stock-demo-pg-backup`, refuses while their Jobs run, and resumes them on exit | `deploy/demo-host/deploy.sh:132-152` |
| P9 | The backfill asks the exchange every 3 s at deploy time; the daily job runs 12:30 UTC (20:30 Taipei) | `deploy/jobs.yaml:8-9`, `stockdemo/export.py` |
| P10 | `parse_taiex_hist(data)` already parses this endpoint's reply (`stockdemo/parse.py:81-89`): it returns `[]` both for `stat != "OK"` and for no usable rows, so it cannot by itself tell refused from empty | code at `960e1d5c` |
| P11 | The two containers have separate process namespaces and no API access; they share only `/work` | `index-live.yaml` (no `shareProcessNamespace`, no token) |
| P12 | Up to 2018 the exchange traded on make-up Saturdays, so a month can have 24 trading days | Neon rev 2 review |
| P13 | `pg-backup` labels its Jobs through `jobTemplate.metadata.labels` (`deploy/demo-host/app/pg-backup.yaml:20-22`); a Job made by `kubectl create job --from=cronjob/…` has no owner reference and a free name | code; Neon rev 2 |

## Change

### 1. `stockdemo/parse.py` — `roc_date` (two-digit ROC years)

Accept a 6-digit date (after removing `/` and spaces) as `YY MM DD` with year `YY + 1911`, only for `YY` 88-99
(1999-2010). Everything else is unchanged: 7 and 8 digits as today; any other length or non-digit raises. All existing
callers (`parse.py:41,51,70,107,116,125,130,142`) keep their behaviour for today's inputs.

### 2. `stockdemo/index_history.py` (new; standard library; runs in the `fetch` container)

- Writes `/work/alive` (epoch seconds, via `.part` and rename) at start and before every request.
- Waits up to 120 s for `/work/have.csv` (written by the loader); missing, 0 bytes, or malformed (header
  `month,rows`, `month` = `YYYY-MM`, rows a non-negative integer) → END with failure, exit non-zero, **asks nothing**.
  A header-only file is valid: the table is empty and every month is missing.
- Months wanted: 1999-01 up to **last month in Taipei time** (fixed UTC+8; Taiwan has no DST); months outside that range
  in `have.csv` are ignored. A month is present when it has at least one row, **except** the oldest month present
  **when it is later than 1999-01**: that one is asked again, since the backfill may have started mid-month (this job
  loads whole months, so it creates no other partial months). Once 1999-01 is present nothing is re-asked.
  Order: newest missing first.
- Each request: `fetch.get_json(url, retries=0)`, then at least **5 s** before the next request, whatever the outcome
  (with the 3 s backfill, at most 3 requests per 5 s if they overlap).
- Parsing: first check the reply is a dict and `stat == "OK"` (else **refused**), then `parse_taiex_hist`.
- Result per month, each logged once: **ok** (at least one row parsed, and every row passes `0 < low <= min(open, close)`,
  `max(open, close) <= high`, date inside the asked month) → write `/work/month-YYYY-MM.csv.part`, then rename to
  `.csv`; **refused** (the exchange's `stat` is not OK) or **odd** (shape or row check fails) → write nothing for that
  month and go on to older months; **transport failure** (network/HTTP/JSON) → counts toward a limit of 3 in a row,
  which ends the run.
- At the end write `/work/END` via `/work/END.part` and rename, one line:
  `exit=<0|1> ok=<n> refused=<n> odd=<n> transport=<n>`. Exit 1 if any month was refused, odd, or the transport limit
  was hit; 0 otherwise (including "nothing missing": no request at all).
- Never asks for a month before 1999-01.

### 3. `stockdemo/index_history_load.sh` (new; runs in the `load` container)

- Waits at most 90 s for the database (shorter than the fetcher's 120 s for `have.csv`), else exit non-zero.
- Writes `/work/have.csv` from `index_bar` (`code='TAIEX'`, per month: `to_char(trade_date,'YYYY-MM'), count(*)`) via a
  temp file and rename.
- Loop: load every `/work/month-YYYY-MM.csv` whose name matches exactly `^month-[0-9]{4}-(0[1-9]|1[0-2])\.csv$` (other
  names refused and logged), one transaction per file: `\copy` into a typed temp table (`trade_date date`, `open/high/low/close numeric`),
  refuse more than 31 rows (P12), insert into `index_bar` (`code='TAIEX'`, prices; `volume`, `value`, `trades` null,
  `source='twse-hist'`) `ON CONFLICT (code, trade_date) DO NOTHING`; delete the file after commit. A file whose load
  fails (too many rows, bad CSV) stops the loop: the loader moves it to `/work/failed-<name>`, logs it, and exits
  non-zero after the views refresh (child N).
- Ends when `/work/END` exists and no validly named month file is left: exit 0 if END says `exit=0`, else 1.
- **Fetcher gone:** if there is no END, no month file, and `/work/alive` is missing or older than 120 s (above the 20 s
  request timeout plus the 5 s pace), exit non-zero after loading what is there.
- After the last load, if at least one month was loaded in this run (also on any failure path), refresh child N's
  views once.

### 4. `deploy/demo-host/app/index-history.yaml` (new) and overlay

CronJob `stock-demo-index-history`, label `app: stock-demo-index-history` on the CronJob **and** in
`jobTemplate.metadata.labels` (as `pg-backup.yaml:20-22`), schedule `10 3 * * *` with
`timeZone: Asia/Taipei`, `concurrencyPolicy: Forbid`, `successfulJobsHistoryLimit: 1`, `failedJobsHistoryLimit: 3`; Job
`backoffLimit: 0`, `activeDeadlineSeconds: 3600`; pod `restartPolicy: Never`, two containers `fetch` and `load` exactly
as `index-live.yaml`'s `build`/`load` (same pinned images, security contexts, resources, `app`/`work`/`tmp` volumes); the
password only in `load`. ConfigMap `stock-demo-index-history-app` (overlay-only `configMapGenerator`) with
`index_history.py`, `index_history_load.sh`, `parse.py`, `fetch.py`, `__init__.py`, `config.py`. Overlay:
`resources` gains `index-history.yaml`; an AppArmor patch like `stock-demo-daily`'s. Not in the root kustomization.

### 5. `deploy/demo-host/deploy.sh` — restore

`restore --to stockdemo` treats `stock-demo-index-history` like `stock-demo-daily`: suspended first (`:144-146`, a third
flag `history_patch` next to `daily_patch`/`backup_patch`), an active Job with `app == stock-demo-index-history`, a name
`stock-demo-index-history-*` or owner `stock-demo-index-history` refuses the restore (`:151`; the label catches the
manual first run, P13), resumed in `restore_recover` (`:137`) only if this run suspended it.

### 6. Docs

README (demo host; no exchange host names there — the host-identifier scan, `tests/test_demo_host.py:1000`): the job, its schedule, starting it once by hand after the first deploy
(`kubectl -n stock-demo create job --from=cronjob/stock-demo-index-history index-history-first`), and that rolling back
the deploy removes the CronJob (rows already loaded stay). `docs/data-sources.md`: the history source and pace.
CHANGELOG: one line. The run window (03:10-04:10 Taipei) overlaps `pg-backup` at 04:00 Taipei; safe, since `pg_dump` takes a snapshot and child N refreshes concurrently.

## Contract readers

| Contract | Readers and writers |
|---|---|
| `index_bar` (`TAIEX`) | writers: backfill, daily, **new: this job (insert only, `source='twse-hist'`)**; readers: the two existing dashboards (panels 1, 2, 4 windowed by time or `LIMIT`; panels 3 and 5 over **all** rows — child N), child J's previous close (`index_live_load.sh:41`), child K |
| `roc_date` | callers `stockdemo/parse.py:41,51,70,107,116,125,130,142` (all 7/8-digit inputs today) |
| restore's suspended-job list | `deploy.sh:132-152`; tests `tests/test_demo_host.py` restore cases |
| overlay resources and AppArmor patches | `tests/test_demo_host.py:66-77` (`test_overlay_matches_root_inputs` — `index-history.yaml` joins `index-live.yaml` as overlay-only), `tests/test_demo_host_apparmor.py:48,58` (workload lists) |

## Files

| File | Change |
|---|---|
| `stockdemo/parse.py` | `roc_date` only |
| `stockdemo/index_history.py`, `stockdemo/index_history_load.sh`, `deploy/demo-host/app/index-history.yaml`, `tests/test_index_history.py` | new |
| `deploy/demo-host/app/kustomization.yaml` | resource, configMapGenerator, AppArmor patch |
| `deploy/demo-host/deploy.sh` | restore (section 5) |
| `deploy/demo-host/README.md`, `docs/data-sources.md`, `CHANGELOG.md` | section 6 |
| `tests/test_parse_roc_date.py` | new (no `roc_date` tests exist today) |
| `tests/test_demo_host.py`, `tests/test_demo_host_apparmor.py` | the overlay/workload lists and the restore tests' expected calls only |
| `stockdemo/parse.py` `parse_taiex_hist` | reused, unchanged |
| `tests/test_sql.py` | new cases (real Postgres) |

## Tests (each by this name)

1. `test_roc_date_two_digit_years`: `" 88/01/05"` → 1999-01-05, `"99/12/31"` → 2010-12-31; `"87/12/31"`, `"00/01/01"`, `"8801"` raise; 7/8-digit cases unchanged.
2. `test_asks_only_for_missing_months`: the oldest present month asked again when later than 1999-01; nothing re-asked once 1999-01 is present; months outside the range in `have.csv` ignored.
3. `test_nothing_missing_asks_nothing`: no request, exit 0, END written.
4. `test_missing_or_bad_have_csv_asks_nothing` (missing, 0 bytes, bad header, bad month, negative rows; each non-zero, no request). Positive control: header-only → every month 1999-01..last month asked.
5. `test_pace_is_at_least_five_seconds` (fake clock and sleeper; includes after failures).
6. `test_no_hidden_retry`: the real `fetch.get_json` with a failing stub opener: one call per month, no 1 s sleep.
7. `test_months_in_taipei_time` (2026-12-01 00:30 Taipei = 2026-11-30 16:30 UTC → last month is 2026-11).
8. `test_never_asks_before_1999`.
9. `test_refused_and_odd_months_skip_and_continue` (one case per kind, including `stat` OK with zero usable rows → odd; older months still asked; exit non-zero; END line exact; control: a good month is written).
10. `test_three_transport_failures_end_the_run` (and two in a row then success continues).
11. `test_each_month_file_is_atomic` (`.part` then rename; a crash leaves no `.csv`).
12. `test_loader_refuses_unexpected_file_names` (shell, real `sh`).
13. `test_history_never_changes_existing_rows` (real Postgres; positive control: a `DO UPDATE` mutant changes them).
14. `test_loader_keeps_progress_when_fetcher_stops` (real Postgres; fetcher killed after two months with no END → those two months stay, loader exits non-zero once `alive` is stale; control: a fresh `alive` keeps it waiting).
14a. `test_loader_stops_on_a_bad_month_file` (32 rows → moved to `failed-`, non-zero, no loop; control: 24 rows load).
15. `test_existing_dashboards_windowed_panels_unchanged_by_old_rows` (real Postgres; panels 1, 2, 4 return the same rows with and without 1999-2010 history; the recent fixture holds at least 60 rows before the window so `ma60` is defined in both).
16. `test_restore_suspends_and_resumes_the_history_job` (and refuses while its Job runs: a CronJob-owned one, and a manual one found by label only).
17. `test_history_job_is_on_the_demo_host_only` (overlay has it; root does not).
18. `test_history_job_hardening` (backoffLimit 0, restartPolicy Never, timeZone, deadline, security contexts equal to index-live's, password only in `load`, AppArmor patch present).

## What NOT to do

- No change to the backfill Job, `--months`, `schema.sql`, `load.sql`, the dashboards (child N), or the public demo.
- No share history. No live cluster access. No retry inside `get_json` for this job.
- Do not write any machine name in files or tests (host-identifier scans).

## Acceptance

```yaml
must:
  - id: IH-1
    text: After complete runs the database holds an official bar for every trading day the exchange publishes from 1999-01-05 to last month.
  - id: IH-2
    text: A run that is stopped (deadline, crash) keeps every month it finished; the next night continues.
must_not:
  - id: IH-N1
    text: The job changes or removes a bar that is already there.   # test 13 (DO UPDATE mutant red)
  - id: IH-N2
    text: The job asks the exchange more often than once in 5 seconds, or for a month it already has (other than the oldest, while it is later than 1999-01).   # tests 2, 3, 5, 6; mutants: 3 s sleep; retries=1; drop the have-check; re-ask 1999-01
  - id: IH-N3
    text: Dates before 2011 are rejected or misread.   # red on pre-fix: test 1
  - id: IH-N4
    text: A missing or malformed have.csv leads to requests.   # test 4; mutant: treat missing have.csv as empty
evidence:
  - id: IH-E1
    proves: [IH-1, IH-2, IH-N1, IH-N2, IH-N3, IH-N4]
    kind: offline
    intent: Show that the history loader fills only what is missing, politely, keeps its progress if stopped, reads the old two-digit dates correctly, and never touches prices already saved.
    command: by Claude on m4 - python3 -m pytest -q tests/test_index_history.py tests/test_parse_roc_date.py tests/test_demo_host.py tests/test_demo_host_apparmor.py && make test-sql && make lint, shellcheck on index_history_load.sh, pre-fix red (test 1; tests 2-18 and 14a new), the named mutants
  - id: IH-E2
    proves: [IH-1]
    kind: live
    intent: On your friend's VM, show that the index history reaches back to January 1999.
    command: after L and N deploy and the first manual run completes - select min(trade_date), count(*) from index_bar where code = 'TAIEX' → min = 1999-01-05, count >= 6,900; and select count(*) from index_bar where code='TAIEX' and trade_date between '1999-01-01' and '1999-01-31' → 21
interface:
  - CronJob stock-demo-index-history on the demo host
  - stockdemo.parse.roc_date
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
