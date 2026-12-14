# tw-stock-demo v0.0.21 child J — today's live TAIEX row: writer and gap filling

**Status:** LANDED — tw-stock-demo@e1dafcf7 (auto: land 2026-12-14; verify pending); rev 2, 2026-12-13 (Claude); Neon and Fable blind reviews of rev 1 folded in; dispatched to Luna 2026-12-14
**Parent:** `docs/plans/tw-stock-demo-v0.0.21-realtime-intraday-demo.md`; **contract:** child I (`GET /state`); consumer: child K
**Approval:** as child I
**Customer approval (stock part):** the friend, 2026-12-13 18:07 PST, "可以", to four points in Chinese: the saved day must equal the exchange's numbers; older than 30 seconds shows 連線中斷; a missing closing value is filled from the exchange with a note; the finished chart looks like the accepted one and is compared with their own KGI software on the first trading day
**Intent approved:** operator, 2026-12-14
**Intent approval words:** "approved", to: KGI prices stay private, bad data does no damage, a restart loses nothing, and backups still work; stock part: see the customer approval above
**Repo / branch:** `wilddog64/tw-stock-demo`, `v0.0.21` (base: child I's landed head `17575485`)
**Worker:** Luna (`gpt-6-luna`) via `bin/k3dm-codex-dispatch --project tw-stock-demo`
**Risk:** medium

## Goal

Every few seconds one database row holds today's open, high, low and last value of 加權指數, built from KGI's values. If the program missed part of the day, the missing part is filled from the exchange's public page and the row says so. The
database also answers one question for the chart: is this value live, closed, or lost?

## Policy answers

Missing data is filled from the exchange's public page, with a small note on the chart (friend, 2026-12-13: "1.補資料").

## Proofs

| # | Claim | Proof |
|---|---|---|
| P1 | Open, high, low, last from the 5-second values equal the official bar when the 09:00:00 row (the previous close) is skipped. The first real value is 09:00:05, the last 13:30:00, one every 5 s without exception | 2026-12-11 file, 3,240 values (parent) |
| P2 | The public page gives open, high, low, last, previous close, date and time: `getStockInfo.jsp?ex_ch=tse_t00.tw`, fields `o h l z y d t` | m4, 2026-12-13 17:20 PST: `{"z":"37624.75","t":"09:20:00","o":"37321.96","h":"37811.58","l":"37321.96","y":"36814.39"}` |
| P3 | The page's low and high do not include the previous close sent at 09:00:00 | same answer: `l` 37321.96 although `y` is 36814.39 |
| P4 | The page can be a minute or more behind | same day: at 17:13 PST (09:13) it showed `09:12:00`; at 17:29 `09:28:00` |
| P5 | The official daily row is loaded at 20:30 Taipei by `stock-demo-daily` into `index_bar` code `TAIEX` | `deploy/jobs.yaml`, `sql/load.sql` |
| P6 | On a fresh install every workload but the backfill Job starts first; only that Job creates `index_bar` and the role `grafana_ro` | `deploy/demo-host/deploy.sh` `apply_deploy`, `sql/roles.sql` |
| P7 | Taiwan's daily price limit for shares is 10%, so the index cannot move 15% from the previous close in a day | exchange rule |

Not proven yet, checked on the first live days: that KGI sends values from 13:25 to 13:30, and that the page keeps the old date on a market holiday. If either is wrong the chart says 連線中斷, never a wrong price.

## Change

### §1 `sql/index_live.sql` (demo host only; never added to `schema.sql`, which the public hub copy also loads)

```sql
CREATE TABLE IF NOT EXISTS index_live (code text NOT NULL, trade_date date NOT NULL, open numeric NOT NULL, high numeric NOT NULL, low numeric NOT NULL, last numeric NOT NULL, last_time time NOT NULL, coverage text NOT NULL CHECK (coverage IN ('full','filled','incomplete')), PRIMARY KEY (code, trade_date), CHECK (low > 0 AND low <= open AND open <= high AND low <= last AND last <= high));
CREATE TABLE IF NOT EXISTS index_live_status (code text PRIMARY KEY, state text NOT NULL, updated_at timestamptz NOT NULL);
```

`GRANT SELECT` to `grafana_ro` only when that role exists (P6; `roles.sql` grants all tables when it runs later). Rows older than 10 days are deleted. `index_bar` is never written. Both tables use the code
`TAIEX`, like `index_bar`; `IX0001` is only KGI's name.

Function `index_live_display(p_code text, p_now timestamptz) RETURNS text`, `STABLE`, plain SQL: the only place that decides what the chart may call live. With `t` = `p_now` in Taipei, `row` = today's `index_live` row, `age` = the **older** of
the two ages `p_now - updated_at` and `p_now - (trade_date + last_time)`; first match wins:

| # | Condition | Result |
|---|---|---|
| 1 | weekend, or `t` before 09:00:35, or `index_bar` (`TAIEX`) has today, or `state = holiday` with `updated_at` at most 30 min old | `closed` |
| 2 | `row` exists and its `last_time` is 13:30:00 or later | `closed` |
| 3 | `state = live`, `row` exists, `age` at most 30 s | `live` |
| 4 | everything else (also no status row, no today row, a value from the future by more than 30 s) | `lost` |

So a connection that died at 13:15 stays `lost` after the close until the last value has been filled in, and never turns into `closed` by the clock alone.

### §2 `stockdemo/index_live.py` (Python standard library only)

- **What the collector sends** (child I, landed; `collector/Core.cs`, `tests/test_kgi_collector.py`): `{"v":1,"code":"IX0001","date":"2026-12-14","state":"live","unknown_types":0,"dropped":0,"ticks":[[90005,3732196],[90010,3740112]]}`. A tick is two
  whole numbers: the time as HHMMSS without a leading zero (90005 is 09:00:05) and the value times 100. States: `off`, `connecting`, `live`, `lost`, `stopped`, `refused`, `no_library`. At most 4,000 ticks.
- **Asking.** Every 2 s: `GET http://kgi-collector.kgi-collector.svc.cluster.local:8080/state`, timeout 3 s, at most 256 KB read. The answer is untrusted. The whole answer is refused when version, code, types or `state` are wrong or `date` is not
  today in Taipei. Within a good answer a single tick is skipped and counted when its time is not a valid time from 090005 to 133500, its value is more than 15% away from the **previous close**, it lies more than 30 s in the future, or it contradicts a value already kept for that
  time. One bad tick never blocks the others. A change of the refusal reason is logged once, not every round.
- **Previous close.** From `/work/prev.csv` (§3): the newest `index_bar` close before today. Without it no row is written and the state is `lost`.
- **Keeping.** Ticks are merged into the program's own list for today, keyed by time, and saved with the filled values in `/work/day.json` (write, rename), so a restart of either program keeps the morning. A new Taipei date starts empty.
- **Row.** `open` is the 09:00:05 value, or the first own value as long as that one is missing; `high`, `low` from all ticks and filled values; `last` and `last_time` from KGI's newest tick.
- **Hole.** The 09:00:05 value is missing (from 09:00:35 on), or two neighbours are more than 5 s apart, or the newest tick is more than 30 s old inside the session, or the session is over and the newest tick is before 13:30:00. A hole that is
  not filled means `coverage = incomplete`, also after the close.
- **Filling.** A hole that ended, or any hole after 13:30:30, is filled from the page once the page's date is today and its time is at least the hole's end plus 60 s, or 13:30:00 if that is earlier. Then `high = max(own, page)`, `low =
  min(own, page)`, and `open` = the page's only when 09:00:05 is missing. **Only** when KGI's last value of the day is missing after the close do `last` and `last_time` come from the page (`z`, 13:30:00). If the page changed nothing, `coverage` is `full`
  again (the numbers are confirmed); else `filled`.
- **The page.** Read in its own thread, at most once a minute, timeout 5 s, 64 KB, normal certificate check, so a slow page never delays the 2 s round. Accepted only when every price is within 15% of the previous close and `l <= o <= h`,
  `l <= z <= h`. It is read only for a hole or for the holiday check.
- **Holiday.** From 09:05, with no tick today: two page answers at least a minute apart that carry another date give state `holiday`; then the page is read every 10 minutes. A tick, or a page with today's date, ends it.
- **Writing.** `/work/row.csv` when there is a row, `/work/status.csv` every round, both write-then-rename. `state` is `live` (the collector said so), `holiday`, or `lost` (anything else, also when it does not answer). The collector's own word is
  logged on change, so a refusal is visible to the operator.

### §3 `deploy/demo-host/app/index-live.yaml`

Deployment `stock-demo-index-live`, label `app: stock-demo-index-live`, 1 replica, `Recreate`, no service account token; uid, gid, fsGroup 65534 for both containers, `runAsNonRoot`, seccomp `RuntimeDefault`, read-only root, no privilege
escalation, drop ALL; emptyDirs `/work` and `/tmp`; small limits. AppArmor comes from a patch in the kustomization, as for the other workloads.

- Container `build`: the python image of the other workloads, runs §2. No database password.
- Container `load`: the postgres image, `PGPASSWORD` from `stock-demo-pg`. Runs `stockdemo/index_live_load.sh`: waits for the database, applies `index_live.sql`, writes `/work/prev.csv` every minute (no `index_bar` yet: no file, no error), and every
  2 s loads the two files if they changed (`\copy` into a temp table, upsert). Exits non-zero after 30 failed rounds in a row.

### §4 `deploy/demo-host/deploy.sh`

`restore <dump> --to stockdemo` also scales `stock-demo-index-live` to 0 before the restore, waits for its pod to go, and brings it back in `restore_recover`, exactly as for Grafana; a missing Deployment is skipped. Otherwise its writes block
`DROP TABLE`.

## Contract readers

| Contract | Readers and writers |
|---|---|
| `GET /state` | writer: child I; reader: §2 |
| `index_live`, `index_live_status`, `index_live_display` | writer: §3; reader: child K's dashboard; also in the nightly dump (`pg-backup.yaml`, whole database) |
| `index_bar` | writer: backfill and daily jobs, unchanged; new reader: §1, §3 |
| label `app: stock-demo-index-live` | written here; read by child I's ingress policy |

## Files

| File | Change |
|---|---|
| `stockdemo/index_live.py`, `stockdemo/index_live_load.sh`, `sql/index_live.sql`, `deploy/demo-host/app/index-live.yaml` | new |
| `deploy/demo-host/app/kustomization.yaml` | resource, own ConfigMap for the three files, AppArmor patch |
| `deploy/demo-host/deploy.sh` | §4 |
| `tests/test_index_live.py`, `tests/fixtures/mis_taiex_20261214.json` | new (public data, source in `tests/fixtures/README.md`); the day file is child I's |
| `tests/test_sql.py`, `tests/sql/` | new cases only |
| `tests/test_demo_host_apparmor.py` | only `test_every_demo_pod_template_uses_profile`: the new file and the new name in `seen` |
| `tests/test_demo_host.py` | only the lists of the overlay's workloads and ConfigMap files, and the restore tests' expected calls; `test_kgi_collector_netpol`: compare the whole `egress` list of `allow-dns`, so that a second rule fails (gap found by the child I check) |
| `docs/data-model.md`, `docs/data-sources.md`, `CHANGELOG.md`, `tests/fixtures/README.md` | the two tables, the private boundary, the filling rule |

Any other existing test that needs a change: stop and report.

## Tests (each by this name)

`tests/test_index_live.py`:
1 `test_day_equals_official_bar` · 2 `test_missing_opening_value_uses_page_open` (09:00:05 removed, 09:00:10 present: not `full` before the page, right open after it) · 3 `test_one_missing_value_is_a_hole` ·
4 `test_hole_is_filled_only_after_page_passes_it` (page time before, inside, 59 s and 60 s after) · 5 `test_page_that_changes_nothing_keeps_full` · 6 `test_stop_at_1315_stays_incomplete_until_the_close_is_filled` (clock to 13:41 with the page
down: `incomplete`; page at 13:30:00: last value and time from it, `filled`) · 7 `test_page_failure_stays_incomplete` · 8 `test_complete_day_never_reads_the_page` · 9 `test_last_is_kgi_while_kgi_has_it` · 10
`test_slow_page_does_not_delay_the_round` · 11 `test_restart_of_either_side_keeps_the_morning_and_the_filled_values` · 12 `test_bad_first_value_does_not_block_the_day` (1.00, then real values) · 13 `test_bad_answers_change_nothing` (one case per
refused kind, 300 KB body; control: a good answer changes the row) · 14 `test_repeated_or_late_tick_does_not_block` · 15 `test_bad_page_changes_nothing` (wrong date, `l > o`, 15.1% away) · 16 `test_no_previous_close_writes_no_row` ·
17 `test_status_every_round_also_when_unreachable` · 18 `test_page_at_most_once_a_minute` · 19 `test_new_day_starts_empty` · 20 `test_holiday_needs_two_answers_and_ends_with_a_tick` · 21 `test_weekend_logs_once` ·
22 `test_live_table_is_not_in_the_public_copy` (root kustomization, `schema.sql`, `load.sql`, public dashboards, `live.py`; no metric or ServiceMonitor in the new files; control: the overlay has them) · 23 `test_build_container_has_no_password`.

`tests/test_sql.py`, real Postgres:
24 `test_index_live_before_and_after_roles` (fresh database: no error; after `roles.sql` `grafana_ro` can read and call, not write) · 25 `test_index_live_load_rounds` (runs the real script: upsert, unchanged file not loaded, missing `index_bar`, exit
after 30 failures) · 26 `test_index_live_display_table` (each row of §1's table; 30 and 31 s for each of the two ages **alone**; 13:25:05 stalled at 13:29:50 is `lost`; 13:15 stalled at 13:41 is `lost`; weekend; a session time zone of
Los Angeles) · 27 `test_index_live_cleanup`.

`tests/test_demo_host.py`: 28 `test_restore_pauses_the_live_writer` (also brought back after a failed restore; missing Deployment skipped).

## What NOT to do

- No change to the public demo: `schema.sql`, `load.sql`, `live.py`, `deploy/live.yaml`, the existing dashboards. No live value in a metric.
- No write to `index_bar`. No raw ticks in the database. No new Python package. No live cluster access.

## Acceptance

```yaml
must:
  - id: IL-1
    text: With complete values the row's open, high, low and last equal the exchange's official bar for that day.
  - id: IL-2
    text: A missed part of the day, even one value, is marked incomplete until the public page has confirmed or filled it.
  - id: IL-3
    text: A restart of either program keeps what was already received or filled today.
  - id: IL-4
    text: A database restore works while the live writer is deployed.
must_not:
  - id: IL-N1
    text: A live KGI value reaches the public demo, its database schema, its dashboards or a metric.
  - id: IL-N2
    text: A malformed or impossible value from the collector or the page changes the row, or blocks the good values after it.
  - id: IL-N3
    text: The page replaces a last value that KGI sent, or is read when nothing is missing.
  - id: IL-N4
    text: The database calls a value live when the value or the last check is older than 30 seconds.
evidence:
  - id: IL-E1
    proves: [IL-1, IL-2, IL-3, IL-4, IL-N1, IL-N2, IL-N3, IL-N4]
    kind: offline
    intent: Replay a real past trading day, with and without missing parts, and show that the saved day matches the exchange's official numbers and that an old price is never called live.
    command: python3 -m pytest -q tests/test_index_live.py tests/test_demo_host.py && make test-sql
  - id: IL-E2
    proves: [IL-1]
    kind: live
    intent: After the first full live day, compare our saved day with the exchange's official numbers.
    command: compare index_live with index_bar for that date
interface:
  - tables index_live and index_live_status and function index_live_display as in section 1
```
