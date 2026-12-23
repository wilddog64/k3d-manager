# Shared-budget limits: m4 test lock and GitHub budget floor

**Status:** PLANNED — rev 3, 2026-12-20 (Claude): Neon said NOT READY on rev 2 (`docs/reviews/2026-12-20-shared-budget-limits-rev2-neon.md`); all findings taken over, split into four parts. This file is the parent: decisions and drafts of parts 2 to 4. It is not dispatched itself
**Release:** v1.51.1 (was v1.52.0; moved with the branch, operator, 2026-12-23), exception plan outside the 5-plan count (operator, 2026-12-20: "I want to make an exception on this as th will affect how PR or review to be effective. I'd like to see it being implmented rather than wait for next Sunday grooming")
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

## Parts

One dispatch works in one repository, and a change below `.claude/` needs its own landing step, so child B has four parts.

| Part | Document | Repository | Can start |
|---|---|---|---|
| 1. Test lock | `docs/plans/shared-budget-limits-part-1-test-lock.md` | k3d-manager | after its review and intents TL-E1, TL-E2 |
| 2. GitHub floor helper and the lock row in the monthly report | draft below | k3d-manager | after child A and part 1 have landed |
| 3. GitHub floor in `agent-files` | draft below | adversary-checks | after part 2, so both use the same message text |
| 4. Earlier claims in the session note | draft below | k3d-manager | after part 1; the operator approves the instruction-file landing |

Intents of rev 2: SB-E1 is now TL-E1 and SB-E4 is now TL-E2. SB-E2, SB-E3, SB-E5 and SB-E6 stay with parts 2 to 4 and are asked when those parts are ready.

## Facts for parts 2 to 4 (Claude, m4, 2026-12-20)

- GitHub bulk readers: `bin/k3dm-process-size` (child A, not landed yet; its budget rule is change 2 and test T9 there) and adversary-checks `adversary_checks/github_read.py:35` `get()`, called by `checks/agent_files.py:532`, pages read in `_read_pages` (`:535`). `bin/k3dm-dispatch-metrics` has no `gh` call.
- Other `gh` callers that may use the helper later (not changed here): `bin/k3dm-hub-promote`, `scripts/lib/trex_projects.py`, `scripts/lib/waiting_queue.py`, `scripts/lib/hermes/preflight.py`, `scripts/lib/hermes/repairs.py`.
- Duplicate work seen: 2026-12-16/17 a stuck session and its recovered copy both ran the session crons and committed the same check twice (`22c282e3`, `8f356760`); 2026-12-20 after `/clear` the old session's background work kept running and the new session almost started a second review of the same brief.
- `.claude/hooks/handoff-on-clear.sh` runs only after `/clear` (`.claude/settings.json:34`, `:42`), has no time limit and no test.
- Process shapes on m4, 2026-12-20 22:58 (names and flags only): one interactive session with the plain command `claude`; Claude's background shells start with `/bin/zsh -c source` and contain `shell-snapshots`. Other programs can have `claude` in their path (a test program below `/private/tmp/claude-501/`), so only the file name of the first word counts. Not seen yet, to capture before part 4: a resumed or forked session, a daemon, a background session.

## Part 2 draft: GitHub floor helper and the lock row

- **`scripts/lib/github_floor.py`** (k3d-manager): `check_floor(min_remaining=1000, gh="gh") -> int` runs `gh api rate_limit` (GET), reads `resources.core.remaining` and `reset`; under the floor it raises `GitHubBudgetLow` whose message is "GitHub budget low: <remaining> left, resets <local time>". A failed `gh` call raises `GitHubBudgetUnknown` (never "ok by default"). `bin/k3dm-process-size` uses it for the child A rider (exit 3, no report; `--no-github` skips the check).
- **Contention row.** `scripts/lib/process_size.py` (child A) reads `test-lock.jsonl` for the month: acquires, `waited` count, median and max wait, `timeout` count. The report gets a row "m4 test lock" and, when the month and the month before both have 0 `waited` and 0 `timeout`, the line "Lock: no contention two months running; candidate to drop (operator, 2026-12-20)".

To write into the spec (Neon B9, B10):
- `check_floor` follows child A word for word: `GitHub budget unknown` when `gh` fails or `remaining` is not a whole number (`True` is not a number), `resets unknown` when `reset` is not a number, time as `%Y-%m-%d %H:%M %Z`, messages on stderr, no post on exit 3, a 15 s limit for the `gh` call.
- The "candidate to drop" line needs a readable log and at least one run in **both** months. A missing log gives `not read`, never 0.
- The row's cells: runs, waited, median and longest wait (of `waited` lines only, `n/a` without one), timeouts; the change column compares `waited`. Log path from `--lock-log`, default the part 1 folder. Bad lines are counted and shown. The Slack post keeps its 8 lines.

Tests:
k3d-manager, `scripts/tests/bin/test_github_floor.py` (stub `gh` on `PATH`, JSON from a real `gh api rate_limit` capture — host m4, date in a comment, numbers edited):
- F1 remaining 4000 → returns 4000. F2 remaining 999 → `GitHubBudgetLow`, message has 999 and the reset time. F3 stub exits 1 → `GitHubBudgetUnknown`. F4 `bin/k3dm-process-size` with remaining 999 → exit 3, no file under `--out`; with 4000 → report written (positive control). F4 uses a scratch `--repo`, `--ledger`, `HOME` and lock folder, and asserts that the stub was called once, for `rate_limit` only.

child A report, `scripts/tests/bin/test_process_size.py` (add): P1 a made-up `test-lock.jsonl` with 3 `free`, 2 `waited` (60, 300 s), 1 `timeout` → row values; P2 two months of only `free` → the "candidate to drop" line; one `waited` → no such line. P3 no log file: `not read`, no "candidate" line.

Intents: SB-E2 (this repository's half) "With a fake GitHub budget of 999, the process-size tool and adversary-checks agent-files both stop before reading and print "GitHub budget low"; with 4000 both read."; SB-E3 "A made-up lock log gives the right waits in the report, and two quiet months give the "candidate to drop" line."

## Part 3 draft: GitHub floor in adversary-checks

- **adversary-checks `adversary_checks/github_read.py`**: the same `check_floor` contract (threshold 1000, same message text), called once before the first page of `agent-files`; under the floor the check reports one error "GitHub budget low ..." and reads no page. The `gh_bin` default and the path checks of `get()` stay as they are.

Tests: adversary-checks, `tests/test_github_floor.py`: A1 remaining 999 → `agent-files` reports one "GitHub budget low" error and the page stub is never called; A2 remaining 4000 → pages read (positive control); A3 `gh` fails → error "GitHub budget unknown", no page read.

Intent: SB-E2, the `agent-files` half.

## Part 4 draft: earlier claims in the session note

- **Claim rider: earlier claims in the session-start hook.** `.claude/hooks/handoff-on-clear.sh` adds one block to "Live state", after the open dispatches, titled "- Earlier claims (check before starting the same work):". All reads are local and read-only; each part is limited to 10 lines and to 2 s (`ps` and file reads only); a part that fails prints "not read", and the hook still exits 0.
   - **Other Claude sessions:** from `ps -axo pid=,ppid=,lstart=,command=`, the processes whose command is `claude`, `claude --resume ...` or `claude --continue ...` (daemon, `bg-spare` and `bg-pty-host` processes left out), minus the hook's own ancestor chain. Each line: PID, start time, and `resumed`/`forked` when the command has `--resume`/`--fork-session`. No other argument text.
   - **Background shells from earlier sessions:** processes whose command starts with `/bin/zsh -c source` and contains `shell-snapshots`, older than 60 s, not in the hook's ancestor chain. Each line: PID, start time and working directory (`lsof -a -d cwd -p PID -Fn`, path only). **Never** the command text (it can hold values the operator typed).
   - **Test lock:** when `test-lock.holder` exists and its lock is held, "test lock held by PID <pid> since <start>: <cmd>" (the holder's own 200-character field, change 1).
   - None of the three found: one line "- Earlier claims: none".

To write into the spec (Neon B8, N4, N5):
- A Python 3 helper, standard library, called by the hook; any failure gives `not read` and never `none`. One `ps` call and one `lsof` call for all PIDs, 2 s each, so `/clear` waits at most about 4 s.
- Session match: the file name of the first word is `claude`. Proof first: a capture of the real shapes named above.
- The lock is tested read-only and shared (`LOCK_SH`, never creates the file). The holder's `cmd` is already changed to `***` by part 1; control characters are removed again before printing.
- `--fork-session` with `--resume` prints `forked` only. A shell younger than 60 s is not listed (its own test).
- "At start" means after `/clear`; a fresh start is not covered.
- Lands with the instruction-file approval, which only the operator gives.

Tests:
k3d-manager, `scripts/tests/bin/test_handoff_on_clear.py` (pytest; runs the hook with `CLAUDE_PROJECT_DIR` set to a scratch repo with a made-up `memory-bank/activeContext.md`, assert it first; stub `ps` and `lsof` on `PATH` from a real read-only capture on m4, host and date in a comment, values edited; `K3DM_TEST_LOCK_DIR` in `tmp_path`):
- H1 one other interactive `claude --resume X --fork-session` and two daemon processes → one session line marked `forked`; the daemon lines are absent.
- H2 one old `/bin/zsh -c source ...shell-snapshots... eval 'TOKEN=abc123 make up'` → one shell line with PID, start and cwd; the output does not contain `abc123`, `TOKEN` or `eval` (positive control: the PID is present).
- H3 a held test lock with a holder file → the holder line; a holder file with the lock free → no holder line.
- H4 nothing found → exactly "- Earlier claims: none"; the hook output is valid JSON and the handoff text is unchanged.
- H5 `ps` stub exits 1 → "not read" for that part, exit 0, JSON valid.
- H6 the hook's own ancestor chain (stub `ps` lists the hook's PID chain as `claude`) is not reported.
- H7 `lsof` fails and `ps` works: PID and start are printed, folder `not read`.

Intents: SB-E5 "With made-up processes, the start-of-session note lists a forked Claude session, an old background shell (number, start time and folder only, never its command) and the test-lock holder, and still works when the process list cannot be read."; SB-E6 "You start a long command in one Claude session on m4, then run /clear in another. The new session's start note shows the first session and its running shell, and Claude says so before it starts any work."

## What NOT to do (all parts)

- Do not lock whole sessions, `git` commands or reads; tests only (operator, 2026-12-20).
- Do not print the command text of another process, and do not stop or signal one.
- Do not change other `gh` callers, the ledger or `.githooks/pre-push`.
