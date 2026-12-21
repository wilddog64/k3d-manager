# Shared-budget limits, part 1: one test run at a time on m4

**Status:** PLANNED — rev 1, 2026-12-20 (Claude); next: Neon blind review, then intents TL-E1 and TL-E2
**Release:** v1.52.0, part of the exception plan `docs/plans/shared-budget-limits.md` (child B; policy answers of the operator are recorded there)
**Worker:** Luna (`gpt-6-luna`); **Verifier:** Claude

## Why

On 2026-12-20 a push test gate ran 905 s and failed while other test runs used the same cores, and nothing recorded who else was running. Test runs on m4 take turns from now on. The operator decided: wait at most 30 minutes, then stop and name the holder; tests only, not whole sessions; when the lock folder cannot be written, warn and run.

## Facts (Claude, m4, 2026-12-20, read at `4c1ee519`)

| # | Fact | Proof |
|---|---|---|
| F1 | The push gate runs `scripts/ci/fast_gate.sh` once per pushed base, or once without a base; `make` runs it too | `.githooks/pre-push:71`, `:73`, `Makefile:1780` |
| F2 | The gate starts itself again in `--worker` mode for every suite; it goes to the repository root with `cd "$tree"` before any work | `scripts/ci/fast_gate.sh:117`-`:121`, `:128`, `:258`, `:261` |
| F3 | `run_limited` starts each suite in a new session (`setsid`) and kills it only on its own time limit. A signal to the gate's process group does not reach the suites | `scripts/ci/fast_gate.sh:3`-`:30` |
| F4 | `land` runs `--test CMD` and then the worktree's own fast gate, when it has one. Both run with `land_env`, which sets `K3DM_STATE_DIR` to a folder of that one task; a dispatched worker gets the same setting | `bin/k3dm-codex-dispatch:1671`-`:1675`, `:1695`, `:1707`, `:413`-`:417` |
| F5 | Both steps are `elif ! (...)`, which loses the exit code; the first sends all output to the test log | `:1695`, `:1707` |
| F6 | A land refusal with reason `tests` or `fast-gate` counts as a failure of the worker; other reasons do not | `:582`, `bin/k3dm-dispatch-metrics:3021`, `:1407` |
| F7 | The worktree can belong to another repository, which has no `bin/k3dm-test-lock` | `--repo` of `start`; `scripts/tests/bin/codex_dispatch_cross_repo.bats` |
| F8 | The fixture of the gate's tests has no `bin/` folder and uses the real `HOME`; the dispatch test helpers use a scratch `HOME` | `scripts/tests/lib/fast_gate.bats:4`-`:10`, `scripts/tests/bin/codex_dispatch_helpers.bash:6` |
| F9 | CI collects BATS files only from `scripts/tests/{lib,core,plugins,etc,bin}` and pytest files only from `scripts/tests/hermes` and `scripts/tests/bin/test_*.py`; it does not run the gate itself | `scripts/ci/test_shard.sh:24`-`:25`, `Makefile:1822` |
| F10 | `/usr/bin/python3` on m4 is 3.9.6; the managed one is newer. Python opens files as not inheritable, and `subprocess` closes other descriptors in the child | read on m4; Python 3.4 and later (PEP 446) |

## Change

1. **`bin/k3dm-test-lock -- CMD [ARGS...]`** (`#!/usr/bin/env python3`, standard library, works on Python 3.9; logic in `scripts/lib/test_lock.py`).
   - **Folder:** `K3DM_TEST_LOCK_DIR`, default `$HOME/.local/state/k3d-manager`. It never reads `K3DM_STATE_DIR` (F4).
   - **Lock:** `fcntl.flock`, exclusive, on `test-lock`. That file is never deleted. The descriptor is not inherited by the command.
   - **Holder file** `test-lock.holder`: one JSON object with `pid` (the wrapper), `cmd`, `cwd`, `start` (epoch seconds). It is written after the lock is taken, to a temporary file and then `os.replace`, and removed before the lock is released. Whoever takes the lock replaces an old holder file without an error.
   - **`cmd`:** the arguments joined with `shlex.join`, then changed: the value of every `NAME=value` with a name of letters, digits and `_` becomes `***`; the value after or in `--password`, `--token` and `--username` becomes `***`; control characters become spaces; then cut to 200 characters. No other environment data is written.
   - **Order of work:** try the lock without waiting.
     - Lock taken: write the holder file, run the command with `K3DM_TEST_LOCK_HELD=<wrapper pid>`, return its exit code.
     - Lock not free, and `K3DM_TEST_LOCK_HELD` is equal to the holder file's `pid`: this is a nested call. Run the command at once, write nothing.
     - Lock not free otherwise: print once `test lock held by PID <pid> since <YYYY-MM-DD HH:MM:SS>: <cmd>` (or `test lock held by an unknown process` if the holder file is missing or damaged). Try again every 5 s, or sooner if less time is left, by a monotonic clock, for at most `K3DM_TEST_LOCK_WAIT` seconds (default 1800; not a whole number of 0 or more: exit 2).
     - Time over: print `test lock still held after <n> s by PID <pid> since <time>: <cmd>`, do not start the command, exit 75.
   - **Folder or files cannot be created or written:** print `test lock unavailable: <folder>` and run the command.
   - **Log** `test-lock.jsonl`: one line for each `free`, `waited` or `timeout`: `ts` (epoch seconds), `wait_seconds` (whole number), `outcome`, `cmd` (first 80 characters of the changed text). Nested calls, unavailable folders and an interrupted wait write no line. A failed write of the log never stops the command.
   - **All messages go to stderr.** Exit codes: 2 wrong use (no `--`, no command), 127 command not found, 126 not executable, `128 + signal` for a command ended by a signal.
   - **Signals:** the command runs in its own process group. On INT, TERM or HUP the wrapper sends the signal to that group, waits up to 10 s, then sends KILL to the group, and only then removes the holder file and releases the lock; exit `128 + signal`. While it waits for the lock, a signal ends it at once and the command does not start.
   - **Known limit:** a KILL of the wrapper itself releases the lock while the command may still run. Write this in the module's docstring.
2. **`scripts/ci/fast_gate.sh`**
   - After `cd "$tree"` and never in `--worker` mode: if `K3DM_FAST_GATE_LOCKED` is `1`, unset it and go on. Otherwise, if `K3DM_TEST_LOCK` is not `0`, use `${K3DM_TEST_LOCK_BIN:-$tree/bin/k3dm-test-lock}`: when it is executable, `exec` it with `-- env K3DM_FAST_GATE_LOCKED=1 /bin/bash scripts/ci/fast_gate.sh "$@"`; when it is not, print `fast-gate: no test lock in this repository` to stderr and go on. The marker stops a loop; `K3DM_TEST_LOCK_HELD` is not used here.
   - `run_limited`: on INT, TERM and HUP do the same kill of all descendants as on the time limit, then exit `128 + signal`, so no suite runs on after the lock is free (F3). The time-limit behaviour and its text stay.
3. **`bin/k3dm-codex-dispatch`, `land` only.** Lock command: `${K3DM_TEST_LOCK_BIN:-$_dispatch_script_dir/k3dm-test-lock}`, never the one in the worktree (F7); passed on to the gate as `K3DM_TEST_LOCK_BIN`, not used when `K3DM_TEST_LOCK=0`.
   - The `--test` step goes through the lock with the same `land_env`. Only the test command's own output goes to `$validation`; the lock's messages go to the terminal.
   - The gate step takes the lock by itself (change 2). Its output still goes to the terminal and to `land-fast-gate.log`.
   - Keep the real exit code of each step. Exit 75 from either: ledger event `land_refused` with `reason` `test-lock-timeout` (no `validation`), and the error `test lock timeout; nothing was tested, run land again`. Every other non-zero code acts as today.
   - The two steps take the lock one after the other. The land lock is held meanwhile, up to one more hour in the worst case; accepted.
4. **`scripts/lib/trex_steps.py`:** one more sentence in `sentences` at `:289`: `"test-lock-timeout": "Another test run used the computer too long."`
5. **`docs/process/rules.md`:** new heading `### One heavy test run at a time on m4` at the end of `## Environment Constraints`, at most 4 lines: hand-run `bats`, `cargo test`, `pytest` of whole suites and mutant loops go through `bin/k3dm-test-lock --`; a push or land that may wait 30 minutes runs in the background; `K3DM_TEST_LOCK=0` turns the lock off for one gate or land run (operator decision each time).

## New tests

`scripts/tests/bin/test_test_lock.py` (pytest). Every test sets `HOME` and `K3DM_TEST_LOCK_DIR` below `tmp_path`, removes `K3DM_TEST_LOCK_HELD`, and asserts the folder is below `tmp_path` first. Commands are short `python3 -c` programs. No test waits longer than 5 s.
- **L1 `test_free_lock_runs_and_returns_the_exit_code`** — codes 0 and 7; marker file written; holder file gone after; one `free` line each.
- **L2 `test_second_run_waits_for_the_first`** — holder for 2 s, `K3DM_TEST_LOCK_WAIT=10`: the message with the holder's PID comes once, on stderr; both commands write start and end times that do not overlap; one `waited` line with `wait_seconds` of at least 1.
- **L3 `test_time_over_does_not_start_the_command`** — `K3DM_TEST_LOCK_WAIT=2`: exit 75 in less than 4 s, message names PID and start, marker absent, one `timeout` line. Control: L1's marker.
- **L4 `test_nested_call_does_not_wait_for_its_parent`** — the command is `bin/k3dm-test-lock` again, `K3DM_TEST_LOCK_WAIT=2`: inner marker written, exit 0, one log line in total.
- **L5 `test_old_nested_mark_does_not_pass_the_lock`** — `K3DM_TEST_LOCK_HELD=1` while another process holds the lock, wait 2: exit 75. With the lock free: runs, one `free` line.
- **L6 `test_old_or_damaged_holder_file`** — a dead PID and a file with half a JSON object, lock free: runs, no error. Damaged file, lock held: `unknown process` message, no traceback.
- **L7 `test_no_secret_values_are_written`** — environment `SECRET_X=abc123`, command with `TOKEN=def456`, `--token ghi789` and `--password=jkl012`. The command copies the holder file while it runs. The copy has the wrapper's PID and `TOKEN=***` (control), and neither the copy, the log nor a waiter's message has any of the four values.
- **L8 `test_interrupt_stops_the_command_before_the_lock_is_free`** — INT and TERM: the child ignores the first signal for 1 s and writes its end time; the next run starts after it; exit 130 and 143. A signal while waiting: exit at once, marker absent, no log line.
- **L9 `test_lock_folder_cannot_be_written`** — the folder's parent is a normal file: `test lock unavailable`, command runs, its exit code is returned.
- **L10 `test_command_that_leaves_a_child_frees_the_lock`** — the command starts a child in its own session that sleeps 3 s and ends itself: the next run gets `free` at once.
- **L11 `test_task_state_folder_is_not_used`** — two calls with different `K3DM_STATE_DIR` and the same `K3DM_TEST_LOCK_DIR` still exclude each other.
- **L12 `test_wrong_use`** — no `--`, no command, wait `abc`: exit 2; unknown command: 127, and the next run gets `free`.

`scripts/tests/lib/fast_gate_lock.bats` (same fixture steps as `fast_gate.bats`, scratch `HOME`; stub lock writes its arguments and then runs them):
- **G1** the gate goes through the stub exactly once and its checks run; **G2** `K3DM_TEST_LOCK=0`: stub not called, checks run; **G3** `--worker` mode never calls the stub (the count in G1 covers it: assert 1 with two suites); **G4** no lock in the repository: message, checks run; **G5** started from a subfolder: works; **G6** stub exits 75: the gate exits 75; **G7** a suite that sleeps and writes a file at its end: TERM to the gate's process group, the file never appears and no process of the suite is left (control: without the signal the file appears).

`scripts/tests/lib/fast_gate.bats`: `setup` exports `K3DM_TEST_LOCK=0`; no other line changes.

`scripts/tests/bin/codex_dispatch_land.bats` (stub through `K3DM_TEST_LOCK_BIN`; helpers unchanged):
- **D1** `land` calls the stub for `--test`, the test command sees the task's `K3DM_STATE_DIR`, the test output is in `land-test.log`, and a line that the stub prints to stderr is on the terminal and not in that log; **D2** the stub exits 75: refused, `test lock timeout`, one `land_refused` with `test-lock-timeout`, none with `tests` or `fast-gate`, target branch not moved; **D3** the test command exits 7: refused with `tests` as before; **D4** the gate step exits 75: as D2; **D5** without `K3DM_TEST_LOCK_BIN`, the real lock runs in the scratch `HOME` and writes one line there.

`scripts/tests/bin/codex_dispatch_cross_repo.bats`: **D6** a land in another repository uses the lock beside the dispatch script.

`scripts/tests/bin/test_trex_steps.py`: **T1** the new reason gives the new sentence.

## Files

| File | Change |
|---|---|
| `bin/k3dm-test-lock` | new |
| `scripts/lib/test_lock.py` | new |
| `scripts/ci/fast_gate.sh` | change 2 |
| `bin/k3dm-codex-dispatch` | change 3, `land` only |
| `scripts/lib/trex_steps.py` | one sentence |
| `docs/process/rules.md` | one short section |
| `scripts/tests/bin/test_test_lock.py` | new |
| `scripts/tests/lib/fast_gate_lock.bats` | new |
| `scripts/tests/lib/fast_gate.bats` | one line in `setup` |
| `scripts/tests/bin/codex_dispatch_land.bats` | D1 to D5 |
| `scripts/tests/bin/codex_dispatch_cross_repo.bats` | D6 |
| `scripts/tests/bin/test_trex_steps.py` | T1 |

## Contract readers

| Contract | Readers and writers | After |
|---|---|---|
| `test-lock`, `test-lock.holder`, `test-lock.jsonl` in `K3DM_TEST_LOCK_DIR` | writer `scripts/lib/test_lock.py`; later readers: part 2 (report) and part 4 (session note) | new |
| `K3DM_TEST_LOCK_DIR`, `K3DM_TEST_LOCK_WAIT`, `K3DM_TEST_LOCK_HELD` | `scripts/lib/test_lock.py` | new |
| `K3DM_TEST_LOCK`, `K3DM_TEST_LOCK_BIN`, `K3DM_FAST_GATE_LOCKED` | `scripts/ci/fast_gate.sh`; the first two also `bin/k3dm-codex-dispatch` | new |
| `K3DM_STATE_DIR` | `bin/k3dm-codex-dispatch:416`, `:1673` and its present readers | not touched, not read by the lock |
| exit code of `scripts/ci/fast_gate.sh` | `.githooks/pre-push:71`, `:73`; `Makefile:1780`; `bin/k3dm-codex-dispatch:1707` | 75 is new: the push stops, `make` fails, `land` refuses as in change 3 |
| ledger `land_refused.reason` | `bin/k3dm-codex-dispatch:582`; `bin/k3dm-dispatch-metrics:1407`, `:1589`, `:3021`; `bin/k3dm-dispatch-logs:59`; `scripts/lib/trex_steps.py:279` | new value `test-lock-timeout`: not charged to the worker and not counted as a test failure; only `trex_steps.py` changes |

## Rules

- New pytest files green; `bats` on the four BATS files green under bash 5 and under `/bin/bash` 3.2; `shellcheck -S warning` on the two shell files; `python3 -m py_compile` with `/usr/bin/python3` on the new Python; `ruff check` on it.
- A test that needs `ps` or signals and cannot run in your sandbox: say so by name. Do not weaken it.

## What NOT to do

- Do not lock whole sessions, `git` commands or reads.
- Do not run a real test suite inside the new tests. Do not touch the real `~/.local/state/k3d-manager`.
- Do not change `land_env`, `.githooks/pre-push`, `Makefile` or `bin/k3dm-dispatch-metrics`.
- Do not start the command when the wait is over, in any mode.
- Do not touch `memory-bank/`. If a step cannot be done as written, stop and report which one and why.

## Mutants (Claude, one at a time)

Run anyway after the time is over (L3); no nested rule (L4); any `K3DM_TEST_LOCK_HELD` passes (L5); lock folder from `K3DM_STATE_DIR` (L11); lock descriptor inherited (L10); lock released before the command ended (L8); values not changed to `***` (L7); `run_limited` without the signal part (G7); no loop marker (G1); exit 75 treated as `tests` (D2); lock taken from the worktree (D6).

## Acceptance

```yaml
must:
  - id: TL-M1
    text: Two test runs that use the lock never run at the same time on m4; the second waits at most 30 minutes, then stops and names who holds the lock.
  - id: TL-M2
    text: A push gate and both test steps of a land use the same lock, also for a land in another repository.
must_not:
  - id: TL-N1
    text: A command starts after the wait is over and the lock is still held. (L3)
  - id: TL-N2
    text: A nested run waits for its own parent, or an old nested mark passes the lock. (L4, L5)
  - id: TL-N3
    text: Two lands use two different locks. (L11, D6)
  - id: TL-N4
    text: The lock is free while a stopped test run still works. (L8, G7)
  - id: TL-N5
    text: The lock's files or messages hold a secret value from the environment or from a NAME=value argument. (L7)
  - id: TL-N6
    text: A lock timeout is recorded as a failed test of the worker. (D2, D4)
evidence:
  - id: TL-E1
    proves: [TL-M1, TL-M2, TL-N1, TL-N2, TL-N3, TL-N4, TL-N5, TL-N6]
    mode: offline
    intent: With made-up commands, Claude shows that a second test run waits for the first, stops after the time limit with the number and command of the first, that a run inside a land does not wait for itself, and that nothing runs on after you stop a test run.
  - id: TL-E2
    proves: [TL-M1, TL-M2]
    mode: live
    intent: On m4, Claude starts a push while a land test runs. The push prints "test lock held by PID ..." and starts its tests only after the land test ends. Claude shows you both outputs with their times.
interface:
  - "bin/k3dm-test-lock -- CMD [ARGS...]  (exit 75: time over, command not started)"
  - "K3DM_TEST_LOCK=0 | K3DM_TEST_LOCK_WAIT=<s> | K3DM_TEST_LOCK_DIR=<folder>"
```
