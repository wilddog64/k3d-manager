# Shared-budget limits: m4 test lock and GitHub budget floor

**Status:** PLANNED — rev 2, 2026-12-20 (Claude: facts read again after `4f919169`, land's second gate, worker mode and other repositories added); next: Neon blind review, then intents
**Release:** v1.52.0, exception plan outside the 5-plan count (operator, 2026-12-20: "I want to make an exception on this as th will affect how PR or review to be effective. I'd like to see it being implmented rather than wait for next Sunday grooming")
**Child of the exception plan:** B of two. Added by the operator, 2026-12-20: "can we combine this with the previous request?" (after the video's tragedy-of-the-commons chapter). Child A: `docs/plans/process-size-check.md`. B lands after A (B adds a row to A's report).
**Policy answers (operator, 2026-12-20, cards):**
- Lock wait: "Wait, max 30 min (Recommended)".
- Size: "Smaller B (Recommended)" — the lock covers test runs only (push test gate, `cargo test`, `bats`, land tests), not whole sessions; the monthly report shows m4 contention; the lock is dropped if two months show none.
- Floor scope: "Two plus a shared helper" — after Claude found that `bin/k3dm-dispatch-metrics` makes no GitHub calls (it reads the ledger and `git log` only, `bin/k3dm-dispatch-metrics:357`), the floor goes in the two GitHub bulk readers (child A's `bin/k3dm-process-size`, adversary-checks `agent-files`) through a helper that other `gh` callers can use later.
- Helper home: "One per repo, same contract (Recommended)" — `scripts/lib/github_floor.py` in k3d-manager and a function in adversary-checks `adversary_checks/github_read.py`; same threshold, exit code and message; no new cross-repo link.
- Lock timeout: "Stop, show who holds it (Recommended)" — after 30 minutes the run exits with an error that names the holder's command, PID and start time; it does not start.
- Claim rider (operator, 2026-12-20: "yes", to Claude's proposal after the bystander chapter of the same video: "add rule 2 (the session-start claim list) to child B as a rider"): a new session sees the claims of earlier ones before it starts the same work.
- Lock folder not writable (Luna's sandbox): "Run without lock, warn (Recommended)" — print "test lock unavailable" and run the command.
**Worker:** Luna (`gpt-6-luna`); **Verifier:** Claude

## Why

m4 is one shared machine for Claude, Luna and the operator. On 2026-12-20 a push test gate ran 905 s and failed while a t-rex mutant run and attach-under-load runs competed for the same cores; the cause was lost because nothing recorded who else was running. GitHub's core API budget (5000 per hour) is the second shared budget: a full-month bulk read can take a large part of it and leave the hub's promote and waiting-queue reads short. Clear limits that the tools enforce cost less than rules that people must remember.

## Facts (Claude, m4, 2026-12-20)

- Push test gate: `.githooks/pre-push:71` (once per pushed base, in a loop) and `:73` run `scripts/ci/fast_gate.sh`; `make` runs it too (`Makefile:1780`); the gate starts itself again in `--worker` mode (`scripts/ci/fast_gate.sh:258`, `:261`); the gate runs `bats` and `pytest` suites under `run_limited` (`scripts/ci/fast_gate.sh:3`, default 900 s per suite, `FAST_GATE_SUITE_TIMEOUT`).
- Land tests: `bin/k3dm-codex-dispatch:1695` runs `bash -c "$test_cmd"` in the task worktree (the `--test CMD` of `land`), and `:1707` then runs the worktree's own `scripts/ci/fast_gate.sh` when it has one. The worktree can belong to another repository (`--repo`), which has no `bin/k3dm-test-lock`. t-rex lands use `--test 'cargo test'`.
- Hand-run test commands (Claude's verification: `bats`, `cargo test`, mutant loops) go through no wrapper today.
- GitHub bulk readers: child A `bin/k3dm-process-size` (spec rider: reads `gh api rate_limit` first, exit 3 "GitHub budget low" under 1000); adversary-checks `adversary_checks/github_read.py:35` `get()` (called by `checks/agent_files.py:532`, paged reads in `_read_pages`, `:535`). `bin/k3dm-dispatch-metrics` has no `gh` call.
- Other `gh` callers that may use the helper later (not changed here): `bin/k3dm-hub-promote`, `scripts/lib/coord_activity.py`, `scripts/lib/trex_projects.py`, `scripts/lib/waiting_queue.py`, `scripts/lib/hermes/preflight.py`, `scripts/lib/hermes/repairs.py`.
- Duplicate work seen: 2026-12-16/17 a stuck session and its recovered fork both ran the session crons and committed the PC-E2 check twice (`22c282e3`, `8f356760`); 2026-12-20 after `/clear` the old session's background chain kept running and the new session almost started a second Neon review of the same brief (stopped only by the unpushed-HEAD check).
- Session-start hook: `.claude/hooks/handoff-on-clear.sh` (matcher `clear`, `.claude/settings.json:34` and `:42`) prints the handoff and a "Live state" block: staleness (`:20`-`:33`), uncommitted changes (`:35`), open dispatches (`:40`-`:44`), hub ref (`:46`), last progress lines (`:52`). It has no test today.
- Python 3 on m4 has `fcntl.flock`; no external lock tool is needed.

## Change

1. **`bin/k3dm-test-lock -- CMD [ARGS...]`** (Python 3, standard library; logic in `scripts/lib/test_lock.py`). Lock file `${K3DM_STATE_DIR:-$HOME/.local/state/k3d-manager}/test-lock` (`fcntl.flock`, exclusive). Holder file `test-lock.holder` beside it: JSON with `pid`, `cmd` (the first 200 characters of the command, no environment), `cwd`, `start` (ISO time).
   - Lock free: write the holder file, set `K3DM_TEST_LOCK_HELD=<own pid>` in the child's environment, run the command, return its exit code, remove the holder file, release.
   - `K3DM_TEST_LOCK_HELD` already set (a nested call, for example a land test that runs the fast gate): run the command at once, take no lock, write nothing.
   - Lock held: print once "test lock held by PID <pid> since <start>: <cmd>", then poll every 5 s for at most `K3DM_TEST_LOCK_WAIT` seconds (default 1800). Lock got: run as above. Time out: print "test lock still held after <n> s by PID <pid> since <start>: <cmd>" and exit 75; the command does not start.
   - A holder file whose PID is gone and whose lock is free is stale: replace it, no error.
   - Every acquire appends one line to `test-lock.jsonl`: `ts`, `wait_seconds`, `outcome` (`free`, `waited`, `timeout`), `cmd` (first 80 characters). Nested calls append nothing.
   - Lock folder cannot be created or written (Luna's sandbox): print "test lock unavailable: <dir>" once, run the command, append nothing.
   - The process group gets the signals the wrapper gets (Ctrl-C stops the test run and releases the lock).
2. **Callers.** `scripts/ci/fast_gate.sh` main: re-exec itself through `bin/k3dm-test-lock` when `K3DM_TEST_LOCK_HELD` is unset and `K3DM_TEST_LOCK` is not `0` (CI sets nothing; the lock dir is per host, so CI is never blocked). `--worker` mode never re-execs. `bin/k3dm-codex-dispatch:1695`: run the land test as `<lock> -- bash -c "$test_cmd"` (same environment, same output file), where `<lock>` is the absolute path of `bin/k3dm-test-lock` beside the running dispatch script, not the one in the task worktree; `:1707`: the land's fast gate goes through the same `<lock>`. The two steps take the lock one after the other. Exit 75 from either step refuses the land with "test lock timeout", not "tests failed". `docs/process/rules.md`: one line under the one-heavy-job rule: hand-run `bats`, `cargo test` and mutant loops go through `bin/k3dm-test-lock --`.
3. **`scripts/lib/github_floor.py`** (k3d-manager): `check_floor(min_remaining=1000, gh="gh") -> int` runs `gh api rate_limit` (GET), reads `resources.core.remaining` and `reset`; under the floor it raises `GitHubBudgetLow` whose message is "GitHub budget low: <remaining> left, resets <local time>". A failed `gh` call raises `GitHubBudgetUnknown` (never "ok by default"). `bin/k3dm-process-size` uses it for the child A rider (exit 3, no report; `--no-github` skips the check).
4. **adversary-checks `adversary_checks/github_read.py`**: the same `check_floor` contract (threshold 1000, same message text), called once before the first page of `agent-files`; under the floor the check reports one error "GitHub budget low ..." and reads no page. The `gh_bin` default and the path checks of `get()` stay as they are.
5. **Contention row.** `scripts/lib/process_size.py` (child A) reads `test-lock.jsonl` for the month: acquires, `waited` count, median and max wait, `timeout` count. The report gets a row "m4 test lock" and, when the month and the month before both have 0 `waited` and 0 `timeout`, the line "Lock: no contention two months running; candidate to drop (operator, 2026-12-20)".

6. **Claim rider: earlier claims in the session-start hook.** `.claude/hooks/handoff-on-clear.sh` adds one block to "Live state", after the open dispatches, titled "- Earlier claims (check before starting the same work):". All reads are local and read-only; each part is limited to 10 lines and to 2 s (`ps` and file reads only); a part that fails prints "not read", and the hook still exits 0.
   - **Other Claude sessions:** from `ps -axo pid=,ppid=,lstart=,command=`, the processes whose command is `claude`, `claude --resume ...` or `claude --continue ...` (daemon, `bg-spare` and `bg-pty-host` processes left out), minus the hook's own ancestor chain. Each line: PID, start time, and `resumed`/`forked` when the command has `--resume`/`--fork-session`. No other argument text.
   - **Background shells from earlier sessions:** processes whose command starts with `/bin/zsh -c source` and contains `shell-snapshots`, older than 60 s, not in the hook's ancestor chain. Each line: PID, start time and working directory (`lsof -a -d cwd -p PID -Fn`, path only). **Never** the command text (it can hold values the operator typed).
   - **Test lock:** when `test-lock.holder` exists and its lock is held, "test lock held by PID <pid> since <start>: <cmd>" (the holder's own 200-character field, change 1).
   - None of the three found: one line "- Earlier claims: none".

## New tests

k3d-manager, `scripts/tests/bin/test_test_lock.py` (pytest; `K3DM_STATE_DIR` set to `tmp_path/state`, assert it first; commands are `python3 -c` one-liners, never real test suites):
- L1 free lock: runs the command, passes its exit code (0 and 7), holder file gone after, one `free` line.
- L2 held lock: a holder process keeps the lock for 2 s; the second call with `K3DM_TEST_LOCK_WAIT=10` prints the holder's PID and command once, then runs; one `waited` line with `wait_seconds` ≥ 1.
- L3 timeout: holder keeps the lock; `K3DM_TEST_LOCK_WAIT=2` → exit 75, message names PID and start, a marker file the command would write does not exist, one `timeout` line. Positive control: the same marker is written in L1.
- L4 nested: with `K3DM_TEST_LOCK_HELD` set and the lock held by another process, the command runs at once and no line is appended.
- L5 stale holder: a holder file with a dead PID and a free lock → runs, no error.
- L6 interrupt: SIGINT to the wrapper stops the child and the lock is free after (a next call gets `free`).
- L9 lock folder not writable (`K3DM_STATE_DIR` a mode-500 folder, restored in `finally`): prints "test lock unavailable", the command runs (marker written).
- L7 holder file has no environment values: run with `SECRET_X=abc` in the environment; the holder file and the jsonl do not contain `abc`.

k3d-manager, `scripts/tests/bin/test_github_floor.py` (stub `gh` on `PATH`, JSON from a real `gh api rate_limit` capture — host m4, date in a comment, numbers edited):
- F1 remaining 4000 → returns 4000. F2 remaining 999 → `GitHubBudgetLow`, message has 999 and the reset time. F3 stub exits 1 → `GitHubBudgetUnknown`. F4 `bin/k3dm-process-size` with remaining 999 → exit 3, no file under `--out`; with 4000 → report written (positive control).

k3d-manager, BATS `scripts/tests/ci/fast_gate_lock.bats`: G1 with a stub `bin/k3dm-test-lock` that records its argv, `fast_gate.sh` re-execs through it once; G2 with `K3DM_TEST_LOCK_HELD=1` the stub is not called; G3 with `K3DM_TEST_LOCK=0` the stub is not called; G4 `--worker` mode does not call the stub.

k3d-manager, land: L8 in the existing land test file: a land with `--test 'true'` calls `bin/k3dm-test-lock` (stub beside the dispatch script) with `-- bash -c true`, then with `-- scripts/ci/fast_gate.sh origin/<target>`; a land in another repository's worktree uses the same stub; a stub that exits 75 refuses the land with "test lock timeout".

adversary-checks, `tests/test_github_floor.py`: A1 remaining 999 → `agent-files` reports one "GitHub budget low" error and the page stub is never called; A2 remaining 4000 → pages read (positive control); A3 `gh` fails → error "GitHub budget unknown", no page read.

child A report, `scripts/tests/bin/test_process_size.py` (add): P1 a made-up `test-lock.jsonl` with 3 `free`, 2 `waited` (60, 300 s), 1 `timeout` → row values; P2 two months of only `free` → the "candidate to drop" line; one `waited` → no such line.

k3d-manager, `scripts/tests/hooks/test_handoff_on_clear.py` (pytest; runs the hook with `CLAUDE_PROJECT_DIR` set to a scratch repo with a made-up `memory-bank/activeContext.md`, assert it first; stub `ps` and `lsof` on `PATH` from a real read-only capture on m4, host and date in a comment, values edited; `K3DM_STATE_DIR` in `tmp_path`):
- H1 one other interactive `claude --resume X --fork-session` and two daemon processes → one session line marked `forked`; the daemon lines are absent.
- H2 one old `/bin/zsh -c source ...shell-snapshots... eval 'TOKEN=abc123 make up'` → one shell line with PID, start and cwd; the output does not contain `abc123`, `TOKEN` or `eval` (positive control: the PID is present).
- H3 a held test lock with a holder file → the holder line; a holder file with the lock free → no holder line.
- H4 nothing found → exactly "- Earlier claims: none"; the hook output is valid JSON and the handoff text is unchanged.
- H5 `ps` stub exits 1 → "not read" for that part, exit 0, JSON valid.
- H6 the hook's own ancestor chain (stub `ps` lists the hook's PID chain as `claude`) is not reported.

## Files

| File | Change |
|---|---|
| `bin/k3dm-test-lock` | new |
| `scripts/lib/test_lock.py` | new |
| `scripts/lib/github_floor.py` | new |
| `scripts/ci/fast_gate.sh` | re-exec through the lock |
| `bin/k3dm-codex-dispatch` | land test and land fast gate through the lock (lines 1695 and 1707 and their refusal text only) |
| `bin/k3dm-process-size`, `scripts/lib/process_size.py` | floor through the helper; contention row |
| `docs/process/rules.md` | one line (hand-run tests through the lock) |
| `.claude/hooks/handoff-on-clear.sh` | earlier-claims block (change 6) |
| `scripts/tests/hooks/test_handoff_on_clear.py` | new |
| `scripts/tests/bin/test_test_lock.py`, `scripts/tests/bin/test_github_floor.py` | new |
| `scripts/tests/ci/fast_gate_lock.bats` | new |
| existing land test file, `scripts/tests/bin/test_process_size.py` | L8; P1, P2 |
| adversary-checks `adversary_checks/github_read.py`, `adversary_checks/checks/agent_files.py`, `tests/test_github_floor.py` | floor; new test |

## Contract readers

| Contract | Readers and writers | After |
|---|---|---|
| `${K3DM_STATE_DIR}/test-lock`, `test-lock.holder`, `test-lock.jsonl` | new; writer `scripts/lib/test_lock.py`; reader `scripts/lib/process_size.py` | new |
| env `K3DM_TEST_LOCK_HELD`, `K3DM_TEST_LOCK`, `K3DM_TEST_LOCK_WAIT`, `K3DM_STATE_DIR` | new; set by `test_lock.py`, read by `test_lock.py` and `scripts/ci/fast_gate.sh` | new |
| `scripts/ci/fast_gate.sh` (exit codes, output) | callers `.githooks/pre-push:71`, `:73`, `Makefile:1780`, `bin/k3dm-codex-dispatch:1707`; itself with `--worker` (`:258`, `:261`) | unchanged except exit 75 on lock timeout |
| `land --test CMD` | `bin/k3dm-codex-dispatch:1695` | same command, same environment, now under the lock |
| `gh api rate_limit` | new readers `scripts/lib/github_floor.py`, adversary-checks `github_read.py` | read-only GET |
| `bin/k3dm-process-size` exit 3 | child A | unchanged meaning; now from the helper |
| SessionStart `additionalContext` of `handoff-on-clear.sh` | writer `.claude/hooks/handoff-on-clear.sh`; reader Claude at session start (`.claude/settings.json:34` and `:42`) | one new block; existing lines unchanged |

## Rules

- `python3 -m pytest` on the new test files green; `bats scripts/tests/ci/fast_gate_lock.bats` green under bash 5 and `/bin/bash` 3.2; `ruff check` on new Python; `make test-pytest` green; adversary-checks `python3 -I -m pytest tests/test_github_floor.py` green.
- Python standard library only; `gh` only as GET `rate_limit`.
- Every must_not test is red on the code before the change and on its named mutant.

## What NOT to do

- Do not lock whole sessions, `git` commands or reads; tests only (operator, 2026-12-20).
- Do not run a real test suite inside the lock tests; do not touch the real `~/.local/state/k3d-manager`.
- Do not change the hook's matcher, its other blocks, or print any process command text other than the test-lock holder field; do not kill or signal any process.
- Do not change other `gh` callers, `bin/k3dm-dispatch-metrics`, the ledger or `.githooks/pre-push`.
- Do not skip hooks, do not open a pull request, do not touch `memory-bank/`.
- If a step cannot be done as written, stop and report which step and why.

## Acceptance

```yaml
must:
  - id: SB-M1
    text: Two test runs on m4 never load it at the same time; the second waits at most 30 minutes, then stops and names who holds the lock.
  - id: SB-M2
    text: The two GitHub bulk readers stop before reading when fewer than 1000 core requests are left, with the same message in both repos.
  - id: SB-M3
    text: The monthly report shows m4 lock contention and says when the lock is a candidate to drop.
  - id: SB-M4
    text: A new session sees, at start, the other Claude sessions, the background shells of earlier sessions and the test-lock holder.
must_not:
  - id: SB-N1
    text: A test command starts after the 30-minute wait ends with the lock still held. (L3 marker; mutant "run anyway on timeout".)
  - id: SB-N2
    text: A nested call (land test that runs the fast gate) waits for its own parent's lock. (L4, G2; mutant "ignore K3DM_TEST_LOCK_HELD" makes L4 time out.)
  - id: SB-N3
    text: A bulk reader reads GitHub pages when the budget is under the floor or unknown. (F2, F3, A1, A3; mutant "floor returns ok on gh error".)
  - id: SB-N4
    text: The lock records environment values. (L7; mutant "holder cmd from os.environ".)
  - id: SB-N5
    text: The session-start hook prints the command text of a background shell. (H2; mutant "print the full ps command".)
  - id: SB-N6
    text: A failed process read stops the hook or breaks its JSON. (H5; mutant "set -e on ps failure".)
evidence:
  - id: SB-E1
    proves: [SB-M1, SB-N1, SB-N2, SB-N4]
    mode: offline
    intent: With made-up commands, a second test run waits for the first, stops after the time limit with the holder's PID and command, and a nested run inside a land test does not wait for itself.
  - id: SB-E2
    proves: [SB-M2, SB-N3]
    mode: offline
    intent: With a fake GitHub budget of 999, the process-size tool and adversary-checks agent-files both stop before reading and print "GitHub budget low"; with 4000 both read.
  - id: SB-E3
    proves: [SB-M3]
    mode: offline
    intent: A made-up lock log gives the right waits in the report, and two quiet months give the "candidate to drop" line.
  - id: SB-E4
    proves: [SB-M1]
    mode: live
    intent: On m4, Claude starts a push while a land test runs. The push prints "test lock held by PID ..." and starts its tests only after the land test ends. You see both in the terminal.
  - id: SB-E5
    proves: [SB-M4, SB-N5, SB-N6]
    mode: offline
    intent: With made-up processes, the start-of-session note lists a forked Claude session, an old background shell (number, start time and folder only, never its command) and the test-lock holder, and still works when the process list cannot be read.
  - id: SB-E6
    proves: [SB-M4]
    mode: live
    intent: You start a long command in one Claude session on m4, then run /clear in another. The new session's start note shows the first session and its running shell, and Claude says so before it starts any work.
interface:
  - "bin/k3dm-test-lock -- CMD [ARGS...]  (exit 75 on timeout)"
  - "K3DM_TEST_LOCK=0 / K3DM_TEST_LOCK_WAIT=<s> / K3DM_STATE_DIR=<dir>"
  - "scripts/lib/github_floor.py check_floor(min_remaining=1000)"
```
