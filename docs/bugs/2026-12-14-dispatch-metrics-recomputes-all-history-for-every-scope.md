# Each dispatch event keeps a processor core busy for 2 to 4 minutes

**Status:** LANDED — `30cc580b`, 2026-12-14; same numbers on real history, 16% of the processor time; next real updates on m4 not yet watched
**Priority:** P2
**Introduced by:** 401e4eca (v1.43.5, cost per scope) and 82c1d9c8 (v1.43.14, release loop)
**Should have been caught by:** review
**Introducing change reviewed:** unknown
**Waiting on:** live check — since 2026-12-14
**Intent approved:** operator, 2026-12-14
**Intent approval words:** "Approved two checks", to: same numbers with at most a quarter of the processor time on our real history, and shared costs stay right and a changed document is noticed by the next run
**Branch:** `k3d-manager-v1.50.0`
**Risk:** low (same numbers, computed once; proven by comparing the full output)
**Worker:** Luna (`gpt-6-luna`) via `bin/k3dm-codex-dispatch`
**Prior art:** `docs/bugs/2026-10-23-usage-backfill-spawns-one-metrics-export-per-event.md` (by name) — read by title only, different root cause (number of runs, not the cost of one); similarity search not available on this Mac

## Symptom

The operator, 2026-12-14 06:22 PST: "m4 seems to be warm up". `bin/k3dm-dispatch-metrics` was at 99% of a core for more than 3 minutes. It runs at every start, exit, land, close and mark, so a busy morning means many such runs.

## Cause (profile of one `--dry-run` on m4, 2026-12-14, cProfile; 336 s with the profiler, about 200 s without)

There are 53 scopes (3 time windows and 50 releases), 82,868 Claude records and 82,676 turns. The program goes through all of them for each scope.

| Where | Profiled time | What is repeated |
|---|---|---|
| `_render_claude` (`:494`) | 151 s | per scope and record: every task is compared with the record's time, although the tasks and records are the same for all 53 |
| `any(start <= _timestamp(turn.get("ts")) <= end ...)` (`:3205`) | 84 s | the same time text is parsed again for every interval and release: 69 million parses |
| `_live_status_commit_timestamp` (`:1306`) | 41 s | `git log` and `git show` per spec, asked for the same spec by two callers and again for every scope: 416 processes |
| `_claude_rollup` (`:173`) | 27 s | reads all logs once; left alone here |

Luna's own logs (896 MB in 30 days) are not the cause: about 3 s.

## Change

`bin/k3dm-dispatch-metrics`, no change to any metric name, label, value or order:

1. `_timestamp`: text values are parsed once per distinct text (`functools.lru_cache`, bounded, 262144 entries). Numbers, booleans and bad values behave as now.
2. The release loop in `render`: the turn's and the boundary's time is taken once, outside the `any(...)`.
3. `_render_claude`: the overlaps of each record with `all_tasks` are computed once per run and shared by all scopes that pass the same records and tasks. The order of additions stays, so that the sums are the same to the last digit.
4. `_live_status_commit_timestamp`: one answer per (repo, spec) within one run. Nothing is kept between runs.

## Files

| File | Change |
|---|---|
| `bin/k3dm-dispatch-metrics` | above |
| `scripts/tests/bin/test_dispatch_metrics.py` | the tests below |

The changelog line is added by Claude after landing, because paper-cut B holds that file. Do not edit it.

## Tests (names exact)

1. `test_shared_work_is_done_once`: a ledger with 6 releases of 5 landed tasks each and 400 Claude records. Counted with spies: the text parser runs at most once per distinct time text; the git command runs at most once per spec for `log`. Red on the old code.
2. `test_overlap_costs_match_a_plain_reference`: records inside no task, one task, and two overlapping tasks of different releases, records exactly on a task's start and end, an unpriced model. The output of every scope equals a small reference written in the test (the old loop). Control: a record moved out of the task changes the output.
3. `test_live_status_is_not_kept_between_runs`: two `render` calls in one process with a commit to the spec between them give the new answer in the second.

## What NOT to do

- No change to `_claude_rollup`, to the caches on disk, to when the program runs, or to any threshold. No new dependency, no threads. Do not run the program against the real push address; use `--dry-run` with scratch caches.

## Acceptance

```yaml
must:
  - id: DM-1
    text: One update on this Mac's real history takes at most a quarter of the processor time it takes today.
must_not:
  - id: DM-N1
    text: Any published number, name, label or line order changes.
  - id: DM-N2
    text: An answer about a spec is reused in a later run.
evidence:
  - id: DM-E1
    proves: [DM-1, DM-N1]
    kind: offline
    intent: Run the old and the new program on the same copy of our real history with the same clock, without publishing. The two outputs must be identical, and the new one must use at most a quarter of the processor time.
    command: by Claude, both versions with --dry-run, scratch caches and a fixed clock; compare the outputs byte for byte
  - id: DM-E2
    proves: [DM-N1, DM-N2]
    kind: offline
    intent: Tests show that costs shared between overlapping jobs stay right, and that a changed document is noticed by the next run.
    command: python3 -m pytest -q scripts/tests/bin/test_dispatch_metrics.py
interface:
  - bin/k3dm-dispatch-metrics --dry-run
```

## Result (Claude, m4, 2026-12-14)

| Check | Result |
|---|---|
| Old and new program on the same frozen copy of the real history (364 Claude logs), fixed clock | identical, 5,830,941 bytes; the 7 live `k3dm_claude_quota_` lines were left out |
| Processor time, children included | 280.8 s before, 45.2 s after (16%; the goal was 25%) |
| The old program against the new tests | `test_shared_work_is_done_once` red |
| Planted faults | 5 of 6 caught |
| Landing gate (metrics tests, `make lint-python`) | passed |

**Test gap:** the fault not caught stores the overlaps under the number of tasks instead of under the task list itself. No test gives one run two different task lists of the same length. The delivered code uses the list itself, so the published numbers are not affected.

An earlier comparison showed differences in the one-day window. Its inputs were copied separately for each program; with frozen inputs there are none.
