# tw-stock-demo v0.0.21 child L2: the history loader waits for the fetcher's first heartbeat

**Status:** OPEN — spec rev 2 (Claude, 2026-12-17; Neon rev 1 READY, findings 1-3 folded: docs/reviews/2026-12-17-tw-stock-child-l2-rev1-neon.md); P1 fix for docs/bugs/2026-12-17-tw-stock-index-history-loader-exits-before-fetcher-heartbeat.md
**Parent:** docs/plans/tw-stock-demo-v0.0.21-child-l-index-history.md (enabling work, rides with child L)
**Branch:** tw-stock-demo `v0.0.21`, base `e4b5b118`
**Deadline:** deployed by 2026-12-17 10:30 PST, else the CronJob is suspended before its 11:10 PST run (operator, 07:32)
**Intent approved:** L2-E1, L2-E2 (operator, 2026-12-17)
Operator replied "Approved" at about 07:55 PST.

## Goal

The first import after deploy `e4b5b118` failed: both containers of the history pod start together, and the loader
read `$WORK/alive` before the fetcher had written it, then exited `fetcher gone` one second in. A missing heartbeat at
startup must mean "not started yet", not "gone".

## Proof (live, 2026-12-17, kgi-vm, deploy e4b5b118)

`kubectl -n stock-demo create job --from=cronjob/stock-demo-index-history index-history-first` at 15:26:40Z:
`load` terminated 15:26:41Z exit 1, log `fetcher gone`; `fetch` running, `2026-02: ok` … (8 log lines). Job deleted
by Claude about 15:27:30Z; nothing inserted.

## Change (only `stockdemo/index_history_load.sh`)

1. New setting `INDEX_HISTORY_START_GRACE`, default `120` (seconds; same as the fetcher's own `have.csv` wait). Reject a
   value that is not a whole number of seconds the same way the script fails today (message to stderr, exit 1).
2. Record the time right after `have.csv` is moved into place (`:26`).
3. At the heartbeat check (`:61-66`): when `$WORK/alive` is missing or empty and the grace since that time has not
   passed, keep waiting (sleep `$PAUSE`, loop again). After the grace, exit `fetcher gone` as today.
4. Unchanged: a non-numeric heartbeat still exits at once; a heartbeat older than 120 s still exits `fetcher gone`;
   month loading, `END` handling, `failed-` renames and the exit status are untouched.

Keep POSIX `sh` (the image runs BusyBox `ash` as `/bin/sh`), `set -u`, no new tools. Compare as
`[ "$((now - ready))" -lt "$START_GRACE" ]` (the variable outside `$(( ))`).

## Files

| File | Change |
|---|---|
| `stockdemo/index_history_load.sh` | the grace above |
| `tests/test_sql.py` | the two new tests below |

## Tests (each by this name, in tests/test_sql.py, using the existing `live_postgres` fixture)

1. `test_loader_waits_for_the_fetchers_first_heartbeat` — start the loader with `INDEX_HISTORY_START_GRACE=30`,
   `INDEX_HISTORY_PAUSE=0.2` and no `alive` file. Wait (with `history_wait`) until `have.csv` exists, which proves the
   loader has reached its heartbeat check; then sleep 1 s and assert the loader is still running (`poll() is None`).
   Only then write `alive` (current time), one valid
   `month-1999-01.csv`, then `END` with `exit=0 ok=1 refused=0 odd=0 transport=0`. Assert the loader exits 0 and the
   month's row is in `index_bar`. Red on pre-fix (loader exits 1 `fetcher gone` before `alive` exists).
2. `test_loader_gives_up_when_the_fetcher_never_starts` — positive control: `INDEX_HISTORY_START_GRACE=2`, no `alive`
   ever. Assert the loader exits 1 with `fetcher gone` on stderr, within 20 s. Also: `INDEX_HISTORY_START_GRACE=abc`
   exits 1 at once with a message naming the setting, before any wait.

Existing `test_loader_keeps_progress_when_fetcher_stops` and `test_loader_stops_on_a_bad_month_file` must stay green.
They run only under `make test-sql` (Postgres container); the plain pytest run skips them.

## What NOT to do

- Do not touch `stockdemo/index_history.py`, the CronJob YAML, the fetcher's pace or the SQL.
- Do not make the loader wait forever, and do not change the 120 s staleness rule for a heartbeat that did exist.
- Do not edit `CHANGELOG.md` (Claude adds the line at land).

## Acceptance

```yaml
must:
  - id: L2-1
    text: At startup the loader waits up to the grace for the fetcher's first heartbeat, then loads normally.   # test 1
must_not:
  - id: L2-N1
    text: The loader exits "fetcher gone" before the grace has passed when no heartbeat exists yet.   # test 1 red on pre-fix; mutant: grace check removed
  - id: L2-N2
    text: The loader waits forever when the fetcher never starts.   # test 2; mutant: no exit after the grace. Invariant: green on pre-fix (pre-fix exits at once)
evidence:
  - id: L2-E1
    proves: L2-1
    kind: offline
    intent: "The fixed loader, started before the fetcher has said it is alive, waits and then loads the month (tests 1-2 under make test-sql, plus pre-fix red and two mutants)."
  - id: L2-E2
    proves: L2-1
    kind: live
    by: claude (operator pre-approved the 10:30 deploy and the import start)
    intent: "After deploying the fix, the first history import on the demo VM runs to the end: the job completes, the loader did not exit early, and the fetch log shows months loading back toward 1999."
interface:
  - stockdemo/index_history_load.sh env INDEX_HISTORY_START_GRACE (new, default 120)
```

## Contract readers

`INDEX_HISTORY_START_GRACE` is new; `grep -rn INDEX_HISTORY_ stockdemo deploy tests` at e4b5b118 shows readers of
`INDEX_HISTORY_WORK` and `INDEX_HISTORY_PAUSE` only in `index_history_load.sh:3-4` and tests; the CronJob YAML sets
neither, so the default 120 applies in the cluster. No writer changes.
