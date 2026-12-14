# tw-stock-demo v0.0.21 child J — today's live TAIEX row: writer and gap filling

**Status:** DRAFT — rev 1, 2026-12-13 (Claude); not reviewed; intents pending
**Parent:** `docs/plans/tw-stock-demo-v0.0.21-realtime-intraday-demo.md`; **contract:** child I (`GET /state`); consumer: child K
**Approval:** as child I
**Intent approved:** (pending)
**Repo / branch:** `wilddog64/tw-stock-demo`, `v0.0.21` (base: child I's landed head)
**Worker:** Luna (`gpt-6-luna`) via `bin/k3dm-codex-dispatch --project tw-stock-demo`
**Risk:** medium

## Goal

Every few seconds one database row holds today's open, high, low and last value of 加權指數, built from KGI's values. If the program missed part of the day, the missing part is filled from the exchange's public page and the row says so.

## Policy answers (operator, 2026-12-13, "sounds good" to the recommendation)

Gaps may be filled from the exchange's public page, with a small note on the chart.

## Proofs

| # | Claim | Proof |
|---|---|---|
| P1 | Open, high, low, last from the 5-second values equal the official bar when the 09:00:00 row is skipped | 2026-12-11 file, 3,240 values (parent) |
| P2 | The public page gives open, high, low, last, date and time: `getStockInfo.jsp?ex_ch=tse_t00.tw`, fields `o h l z y d t` | m4, 2026-12-13 17:20 PST: `{"z":"37624.75","t":"09:20:00","o":"37321.96","h":"37811.58","l":"37321.96","y":"36814.39"}` |
| P3 | That page can be a minute or more behind | same day: at 17:13 PST (09:13) it still showed `09:12:00`; at 17:29 it showed `09:28:00` |
| P4 | The official daily row is loaded at 20:30 Taipei by `stock-demo-daily` into `index_bar` code `TAIEX` | `deploy/jobs.yaml`, `sql/load.sql` |

## Change

### §1 `sql/index_live.sql` (demo host only; never added to `schema.sql`, which the public hub copy also loads)

```sql
CREATE TABLE IF NOT EXISTS index_live (code text NOT NULL, trade_date date NOT NULL, open numeric NOT NULL, high numeric NOT NULL, low numeric NOT NULL, last numeric NOT NULL, last_time time NOT NULL, coverage text NOT NULL CHECK (coverage IN ('full','filled','incomplete')), PRIMARY KEY (code, trade_date));
CREATE TABLE IF NOT EXISTS index_live_status (code text PRIMARY KEY, state text NOT NULL, updated_at timestamptz NOT NULL);
GRANT SELECT ON index_live, index_live_status TO grafana_ro;
```

Rows older than 10 days are deleted. `index_bar` is never written: the official bar replaces today's candle by itself (child K prefers `index_bar` for a date it has).

### §2 `stockdemo/index_live.py` (Python standard library only)

- Every 2 s: `GET http://kgi-collector.kgi-collector.svc.cluster.local:8080/state`, timeout 3 s, at most 256 KB read. The answer is **untrusted**: wrong version, code, date, type, order, time outside 090005–133500 or a value outside
  15% of the previous one is refused and counted; the last good row stays.
- Merge the ticks into its own list for today, keyed by time, so a restarted collector does not lose the morning. The list is kept in `/work/ticks.json` (emptyDir) and survives a container restart.
- `open` = first tick at or before 09:00:10; `high`, `low`, `last` from all ticks.
- **Hole:** no tick by 09:00:10, or more than 15 s between two neighbours, or (inside the session) more than 15 s since the last one. While a hole is not filled: `coverage = incomplete`.
- **Filling:** for a finished hole, read the public page at most once a minute until its date is today and its time is at least 60 s after the hole's end. Then `high = max(own, page high)`, `low = min(own, page low)`; `open` = the page's
  open only when the opening tick itself is missing; `last` always stays KGI's. `coverage = filled`. The page's values pass the same 15% check. Never read the page when there is no hole.
- Writes `/work/row.csv` and `/work/status.csv` by write-then-rename. Status is written every round: `live`, `lost`, `refused`, `off`, or `unreachable` when the collector does not answer.

### §3 `deploy/demo-host/app/index-live.yaml`

Deployment `stock-demo-index-live`, label `app: stock-demo-index-live`, 1 replica, `Recreate`, no service account token, the security settings of the other demo-host pods, AppArmor `stock-demo-default`. Container `build`: the python image, no
password. Container `load`: the postgres image, `PGPASSWORD` from `stock-demo-pg`, applies `index_live.sql` once, then every 2 s loads the two files if they changed (`\copy` into a temp table, then upsert), and exits non-zero after
30 failed rounds in a row. Added only to the demo host's kustomization.

## Contract readers

| Contract | Readers and writers |
|---|---|
| `GET /state` | writer: child I; reader: §2 |
| `index_live`, `index_live_status` | writer: §3; reader: child K's dashboard |
| label `app: stock-demo-index-live` | written here; read by child I's ingress policy |

## Files

| File | Change |
|---|---|
| `stockdemo/index_live.py`, `sql/index_live.sql`, `deploy/demo-host/app/index-live.yaml` | new |
| `deploy/demo-host/app/kustomization.yaml` | resource and two ConfigMap files |
| `tests/test_index_live.py`, `tests/fixtures/taiex_5s_20261211.json`, `tests/fixtures/mis_taiex_20261214.json` | new (public data; source and date in `tests/fixtures/README.md`) |
| `tests/test_sql.py` | new cases only |
| `docs/data-model.md`, `docs/data-sources.md`, `CHANGELOG.md`, `tests/fixtures/README.md` | describe the two tables, the private boundary and the filling rule |
| `tests/test_demo_host.py` | only where it lists the overlay's workloads or ConfigMap files |

## Tests (each by this name)

1 `test_day_equals_official_bar` · 2 `test_open_tick_missing_uses_page_open_and_says_filled` · 3 `test_hole_is_filled_only_after_page_passes_it` (page time before, inside, 59 s and 60 s after) · 4 `test_page_failure_stays_incomplete` ·
5 `test_no_hole_never_reads_the_page` · 6 `test_last_is_always_kgi` · 7 `test_collector_restart_keeps_the_morning` · 8 `test_own_restart_keeps_the_morning` · 9 `test_bad_answers_change_nothing` (one case per refused kind, 300 KB body; control:
a good answer changes the row) · 10 `test_status_is_written_every_round_also_when_unreachable` · 11 `test_page_is_read_at_most_once_a_minute` · 12 `test_new_day_starts_empty` · 13 `test_sql_upsert_grants_and_cleanup` (in `test_sql.py`,
real Postgres) · 14 `test_live_table_is_not_in_the_public_copy` (root kustomization, `schema.sql`, the public dashboards and `live.py` do not mention it; control: the overlay does) · 15 `test_build_container_has_no_password`.

## What NOT to do

- No change to the public demo: `schema.sql`, `load.sql`, `live.py`, `deploy/live.yaml`, the existing dashboards. No live value in a Prometheus metric.
- No write to `index_bar`. No raw ticks in the database. No new Python package. No live cluster access.

## Acceptance

```yaml
must:
  - id: IL-1
    text: With complete values the row's open, high, low and last equal the exchange's official bar for that day.
  - id: IL-2
    text: A missed part of the day is filled from the public page and the row is marked filled; until then it is marked incomplete.
  - id: IL-3
    text: A restart of either program keeps what was already received today.
must_not:
  - id: IL-N1
    text: A live KGI value reaches the public demo, its database schema, its dashboards or a metric.
  - id: IL-N2
    text: A malformed or impossible answer from the collector or the page changes the row.
  - id: IL-N3
    text: The page replaces KGI's last value, or is read when nothing is missing.
evidence:
  - id: IL-E1
    proves: [IL-1, IL-2, IL-3, IL-N1, IL-N2, IL-N3]
    kind: offline
    intent: Replay a real past trading day, with and without missing parts, and show that the saved day matches the exchange's official numbers.
    command: python3 -m pytest -q tests/test_index_live.py && make test-sql
  - id: IL-E2
    proves: [IL-1]
    kind: live
    intent: After the first full live day, compare our saved day with the exchange's official numbers.
    command: compare index_live with index_bar for that date
interface:
  - tables index_live and index_live_status as in section 1
```
