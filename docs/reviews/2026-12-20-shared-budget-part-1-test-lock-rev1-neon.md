# Neon blind review: test lock on m4 (shared budget, part 1), rev 1 (2026-12-20)

**Reviewer:** `gemini-4-neon-high`, dispatch `review-test-lock-neon`, brief `docs/plans/review-2026-12-20-shared-budget-part-1-test-lock.md`
**Result taken over in:** `docs/plans/shared-budget-limits-part-1-test-lock.md` rev 2

**Verdict: NOT READY**

The overall design (a standalone Python `flock` wrapper, `fast_gate.sh` re-exec, `land` integration, and `test-lock-timeout` ledger reason) is the right shape for part 1, but rev 1 has **8 blocking defects** — including a live-proven signal teardown race that breaks TL-N4 and G7, inherited `K3DM_TEST_LOCK_*` leakage that breaks G4 during `land` and lets 5 existing dispatch BATS suites touch a caller's lock folder, two hollow `must_not` tests (L11 and D6) that let their TL-N3 mutants pass, a `shlex.join`-before-regex secret leak (TL-N5), and a pre-existing bash 3.2 failure in `codex_dispatch_land.bats:60` that blocks the spec's own Rules gate.

---

### Verification of Brief Items 1–7

#### 1. Facts table (`F1`–`F10`)
- **F1** — Confirmed: [.githooks/pre-push]:71-73 and [Makefile]:1779-1780.
- **F2** — Mostly confirmed: [scripts/ci/fast_gate.sh]:117-128 and [scripts/ci/fast_gate.sh]:258-261. Minor precision: `unset GIT_DIR ...` and the `core.bare` refusal at `:122-127` run *before* `cd "$tree"` at `:128` (good — a bare repo refuses without waiting on the lock).
- **F3** — Confirmed: [scripts/ci/fast_gate.sh]:3-30 calls `POSIX::setsid()` (`:8`) and installs only `$SIG{ALRM}` (`:10`).
- **F4** — Confirmed: [bin/k3dm-codex-dispatch]:413-417, [bin/k3dm-codex-dispatch]:1671-1675, `:1695`, `:1707`.
- **F5** — Confirmed: [bin/k3dm-codex-dispatch]:1695 and `:1707` both use `elif ! (...)`, discarding the exact exit code; `:1695` redirects `>"$validation" 2>&1`.
- **F6** — Confirmed for worker failure charging: [bin/k3dm-codex-dispatch]:582, [bin/k3dm-dispatch-metrics]:1407, `:3021`. Note that other `land_refused` readers omit reason filtering and are missing from `## Contract readers` (see NB4).
- **F7** — Confirmed: [scripts/tests/bin/codex_dispatch_cross_repo.bats]:7-16 and [scripts/tests/bin/codex_dispatch_project.bats]:25-33 have no `bin/k3dm-test-lock`.
- **F8** — Confirmed: [scripts/tests/lib/fast_gate.bats]:3-10 has no `bin/` and inherits `HOME`; [scripts/tests/bin/codex_dispatch_helpers.bash]:6 sets `HOME="$BATS_TEST_TMPDIR/home"` (as does [scripts/tests/bin/codex_dispatch_project.bats]:7), **but neither isolates `K3DM_TEST_LOCK_*`** (see B3).
- **F9** — Confirmed: [scripts/ci/test_shard.sh]:24-25, [Makefile]:1822, and [.github/workflows/ci.yml]:188-238. Note also [Makefile]:1691-1696: `make lint-python` runs `ruff check` on extensionless `#!*python*` files too, so `bin/k3dm-test-lock` is linted in CI.
- **F10** — Confirmed on `m4-air.local`: `/usr/bin/python3 --version` is `Python 3.9.6`; PEP 446 + `close_fds=True` apply. However, Python 3.9 lacks `subprocess.Popen(..., process_group=0)` (added in 3.11) — see NB1.

---

### Blocking Findings

#### B1 — Signal teardown race releases the lock while `run_limited` and `setsid` suites are still running (Item 3, breaks TL-N4 & G7)
- **Evidence:** In [scripts/ci/fast_gate.sh]:136, `:258`, `:261`, `fast_gate.sh` has only an `EXIT` trap (`rm -rf "$work"`) and runs `xargs -0 -n 3 -P "$jobs" /bin/bash scripts/ci/fast_gate.sh --worker "$work"`. Live probe on `m4-air.local` (`/bin/bash` 3.2.57 running `printf ... | xargs -0 -n 1 -P 2` -> `perl` with `setsid` and a 0.5 s `SIGTERM` cleanup handler): sending `SIGTERM` to `-pgid` causes the direct child (`fast_gate.sh`) to exit in **0.002 s** while `pgrp_alive=True` and both `perl` (`run_limited`) cleanup handlers are still running (`PERL_DONE` arrives 0.5 s later).
- **Impact:**
  1. If `k3dm-test-lock` waits only for `proc.wait(timeout=10)` (its direct child PID), it returns at 0.002 s, unlinks `test-lock.holder`, and **releases the lock while `run_limited` and the `setsid` suites are still alive** — violating TL-N4. The same happens for any command whose leader exits on `SIGTERM` faster than its process-group children.
  2. In **G7**, `kill -TERM -$pgid; wait $gate_pid` returns at 0.002 s before `perl` finishes `ps` and `kill -KILL`, making `"no process of the suite is left"` racy/flaky.
  3. In `run_limited` ([scripts/ci/fast_gate.sh]:16), `open my $ps, "-|", "ps", "-axo", "pid=,ppid=" or die "ps: $!\n";` aborts *before* `kill "KILL", -$pid` (`:21`) if `open` fails (e.g., restricted `PATH` or sandbox).
- **Fix:**
  1. In Change 1 (`Signals`), require `k3dm-test-lock` on INT/TERM/HUP to send the signal to `-pgid`, wait until **both** the direct child has been reaped **and** `os.killpg(pgid, 0)` raises `ProcessLookupError` (polling e.g. every 0.05 s up to 10 s), then send `SIGKILL` to `-pgid` and wait for the group to drain (with a short bound) before removing `test-lock.holder` and releasing `flock`.
  2. In Change 2 (`run_limited`), install INT/TERM/HUP handlers *before* `fork()` (checking for an early signal after `fork()`), cancel `alarm 0` before cleanup, and replace `open my $ps, ... or die` with `if (open my $ps, ...)` so `kill "KILL", -$pid` always executes even if `ps` fails.
  3. In G7, wait (bounded, e.g. up to 5 s) for the gate's process group to empty before asserting the suite PID is gone.

#### B2 — Fixed 5 s poll interval violates the 5 s test cap in L2, lets the TL-N4 mutant pass L8, and hits PEP 475 on signal-while-waiting (Items 2, 3, 6)
- **Evidence:** Change 1 specifies `"Try again every 5 s, or sooner if less time is left"`.
  - **L2** (`holder for 2 s, K3DM_TEST_LOCK_WAIT=10`): `min(5, 10) = 5 s`. The waiter sleeps 5.0 s even though the holder ends at 2 s, violating `"No test waits longer than 5 s"` on every run.
  - **L8** (`TL-N4`, mutant `lock released before the command ended`): the holder's child ignores `INT`/`TERM` for 1 s and writes its end time at `t = 1 s`. If the next run is already waiting in a 5 s sleep, it wakes at `t ≈ 5 s > 1 s` and **passes even when the mutant releases the lock at `t = 0 s`**.
  - **L8** (`A signal while waiting: exit at once`): under Python 3.5+ (PEP 475), `time.sleep(5)` automatically retries on `EINTR` when a Python signal handler returns normally (flag-only handler), so the waiter sleeps the full 5 s instead of exiting at once.
- **Fix:**
  1. Lower the poll interval to `0.5 s` (or `0.25 s`; negligible overhead over 30 min, fixes L2 and makes L8 catch the mutant reliably), or make it `0.5 s` default.
  2. In Change 1, specify that the signal handler during lock wait interrupts the sleep immediately (e.g., raises an internal `_Interrupted(signum)` exception or waits via `select` on a `signal.set_wakeup_fd` pipe) and exits `128 + signal` without starting the command or writing a log line.
  3. In L8, explicitly require the next run to start waiting (or start polling) while the holder is still alive, before the 1 s child exit completes, so the mutant always starts before the child's end time.

#### B3 — Inherited `K3DM_TEST_LOCK_*` variables break G4 during `land`, break D5, and let 5 existing dispatch BATS suites touch a caller's lock folder (Items 4, 5)
- **Evidence:**
  - Change 3 passes `K3DM_TEST_LOCK_BIN=${K3DM_TEST_LOCK_BIN:-$_dispatch_script_dir/k3dm-test-lock}` to `fast_gate.sh`, and Change 1 exports `K3DM_TEST_LOCK_HELD=<pid>`.
  - Change 2 (`fast_gate.sh`) unsets only `K3DM_FAST_GATE_LOCKED`, leaving `K3DM_TEST_LOCK_BIN` and `K3DM_TEST_LOCK_HELD` in the environment of every worker suite (compare [scripts/ci/fast_gate.sh]:32, which unsets `BASE` in `worker()`).
  - When `land` runs `fast_gate.sh` on this repo, `fast_gate.sh` runs `scripts/tests/lib/fast_gate_lock.bats` with `K3DM_TEST_LOCK_BIN` still set to the real repo lock. In **G4** (`no lock in the repository`), `${K3DM_TEST_LOCK_BIN:-$tree/bin/k3dm-test-lock}` uses the inherited `K3DM_TEST_LOCK_BIN` instead of `$tree/bin/k3dm-test-lock`, so G4 never prints `fast-gate: no test lock in this repository` and **fails**.
  - Existing dispatch tests running `land --test` — [scripts/tests/bin/codex_dispatch_land.bats]:432-466, [scripts/tests/bin/codex_dispatch_cross_repo.bats]:33-217, [scripts/tests/bin/codex_dispatch_metrics.bats]:64, [scripts/tests/bin/codex_dispatch_ledger.bats]:306 (all via [scripts/tests/bin/codex_dispatch_helpers.bash]:6) and [scripts/tests/bin/codex_dispatch_project.bats]:7, `:94` — set only `HOME="$BATS_TEST_TMPDIR/home"`. If `K3DM_TEST_LOCK_DIR` is set in the caller environment, all 5 suites ignore scratch `HOME` and **contend on the caller's real lock folder**; if `K3DM_TEST_LOCK_DIR` + `K3DM_TEST_LOCK_HELD` are inherited from an outer lock, **D5** treats the run as a nested call and writes **0 lines** instead of 1.
- **Fix:**
  1. In Change 2 (`scripts/ci/fast_gate.sh`), unset `K3DM_TEST_LOCK_BIN` in `worker()` right beside `unset BASE` (`:32`) (or right after unsetting `K3DM_FAST_GATE_LOCKED`).
  2. Add `scripts/tests/bin/codex_dispatch_helpers.bash` and `scripts/tests/bin/codex_dispatch_project.bats` to `## Files` (removing `"helpers unchanged"`), and unset `K3DM_TEST_LOCK K3DM_TEST_LOCK_BIN K3DM_TEST_LOCK_DIR K3DM_TEST_LOCK_HELD K3DM_TEST_LOCK_WAIT K3DM_FAST_GATE_LOCKED` in their `setup()` and in `fast_gate_lock.bats:setup()` (and assert scratch `HOME` in D5/D6).

#### B4 — Both TL-N3 `must_not` tests (L11 and D6) fail to catch their named mutants (Item 6)
- **Evidence:**
  1. **L11** (`lock folder from K3DM_STATE_DIR`): the preamble requires `"Every test sets HOME and K3DM_TEST_LOCK_DIR below tmp_path"`, and L11 says `"two calls with different K3DM_STATE_DIR and the same K3DM_TEST_LOCK_DIR still exclude each other"`. A buggy implementation `os.environ.get("K3DM_TEST_LOCK_DIR") or os.environ.get("K3DM_STATE_DIR") or default` **passes L11** (because `K3DM_TEST_LOCK_DIR` is set), yet uses `K3DM_STATE_DIR` in real `land` runs where `K3DM_TEST_LOCK_DIR` is unset!
  2. **D6** (`lock taken from the worktree`): spec only says `"a land in another repository uses the lock beside the dispatch script"`. If written with a `K3DM_TEST_LOCK_BIN` stub (like D1–D4), a mutant `${K3DM_TEST_LOCK_BIN:-$task/bin/k3dm-test-lock}` **passes D6**.
- **Fix:**
  1. Exempt **L11** from setting `K3DM_TEST_LOCK_DIR`: run L11 with `K3DM_TEST_LOCK_DIR` **unset**, the same scratch `HOME` (asserted under `tmp_path`), and two different `K3DM_STATE_DIR` directories; assert both calls exclude each other and write to `$HOME/.local/state/k3d-manager/test-lock.jsonl` while neither `K3DM_STATE_DIR` contains lock files.
  2. Require **D6** to run with `K3DM_TEST_LOCK_BIN` **unset**, place an executable decoy `$WORK_REPO/bin/k3dm-test-lock` (e.g. writing a marker and exiting 99) in the cross-repo worktree, and assert `land` succeeds, the decoy marker is absent, and `$HOME/.local/state/k3d-manager/test-lock.jsonl` has a line from the real lock beside `bin/k3dm-codex-dispatch`.

#### B5 — `cmd` redaction after `shlex.join` leaks secret values containing spaces (TL-N5) and corrupts `--flag=value` options (Items 2, 6)
- **Evidence:** Change 1 specifies `"the arguments joined with shlex.join, then changed: the value of every NAME=value with a name of letters, digits and _ becomes ***; the value after or in --password, --token and --username becomes ***"`.
  - `shlex.join(["cmd", "--token", "ghi 789"])` -> `cmd --token 'ghi 789'`.
  - `shlex.join(["cmd", "TOKEN=def 456"])` -> `cmd 'TOKEN=def 456'`.
  - `shlex.join(["cmd", "--password=jkl 012"])` -> `cmd '--password=jkl 012'`.
  A whitespace-delimited regex after `shlex.join` replaces only the first word and leaks `789'`, `456'`, `012'`. Conversely, an unanchored `[A-Za-z0-9_]+=` regex after `shlex.join` also clobbers ordinary flags like `--junitxml=/tmp/x`.
- **Fix:** Specify redaction in two passes *before* `shlex.join`:
  1. Per-argument pass on `argv`: if an arg is `--password`, `--token`, or `--username`, replace the *next* arg with `***`; if it starts with `--password=`, `--token=`, or `--username=`, replace everything after `=` with `***`; if it matches `^[A-Za-z0-9_]+=.*$`, replace everything after `=` with `***`.
  2. Inner-string pass on each remaining argument (for single-arg payloads like `bash -c 'TOKEN=def456 ...'` from `land`): scrub token-boundary `NAME=value` (preceded by start/whitespace/quote, not `-`) and `--(password|token|username)(=|\s+)\S+` (and single/double-quoted values after them).
  3. Join with `shlex.join`, replace ASCII control characters (`\x00-\x1f`, `\x7f`) with spaces, and cut to 200 chars.
  4. Extend **L7** to also include `--username`, a space-containing secret (`--token 'ghi 789'`), and a `bash -c 'TOKEN=def456 ...'` command.

#### B6 — Order-of-work TOCTOU races when a holder ends between steps (Item 2)
- **Evidence:**
  1. **Stale `K3DM_TEST_LOCK_HELD` passes after `SIGKILL`:** If holder PID 100 is `SIGKILL`ed, `test-lock.holder` remains with `{"pid": 100, ...}`. When new holder PID 200 takes `flock` and before PID 200's `os.replace("test-lock.holder")` completes, a leftover descendant of PID 100 (carrying `K3DM_TEST_LOCK_HELD=100`) sees `flock` busy + `holder.pid == 100` and **runs concurrently with PID 200**.
  2. **Holder exits between failed `flock` and reading `test-lock.holder`:** Waiter B's `flock(LOCK_EX | LOCK_NB)` fails, then holder A unlinks `test-lock.holder` and releases `flock`, then B reads missing `test-lock.holder` -> prints spurious `test lock held by an unknown process` (and if `K3DM_TEST_LOCK_WAIT=0`, times out immediately even though the lock is free).
  3. **Missing timeout fallback text:** Change 1 defines `test lock held by an unknown process` for the initial wait message, but defines no fallback for the timeout message (`test lock still held after <n> s by PID <pid> since <time>: <cmd>`) if `test-lock.holder` is missing or damaged at timeout.
- **Fix:**
  1. In the nested-call check, validate `type(pid) is int and pid > 0 and str(pid) == held` **and** verify PID is alive (`os.kill(pid, 0)` succeeds; `ProcessLookupError` rejects a dead/SIGKILLed holder's PID). Even better: also require `pid` to match a live ancestor or include a per-acquisition nonce in `test-lock.holder` and `K3DM_TEST_LOCK_HELD` (`<pid>:<nonce>`).
  2. When `flock` fails and `test-lock.holder` is missing, retry `flock(LOCK_EX | LOCK_NB)` once (after e.g. 50 ms) before concluding the holder is unknown or timing out at `WAIT=0`.
  3. Specify the timeout fallback text when the holder file is missing/damaged/malformed: `test lock still held after <n> s by an unknown process`, and require strict JSON schema/type checks (`dict`, `int` not `bool` for `pid`, `int`/`float` not `bool` for `start`, `str` for `cmd`, control chars scrubbed on read too).

#### B7 — Spec's `Rules` gate requires `bats` under `/bin/bash` 3.2 on `codex_dispatch_land.bats`, which already fails on bash 4+ syntax at line 60 (Items 5, 6, 7)
- **Evidence:** [scripts/tests/bin/codex_dispatch_land.bats]:60 contains `slug="leave-${status_value,,}"`. Tested on `m4-air.local`: `/bin/bash -c 'status_value=LANDED; echo "leave-${status_value,,}"'` exits 1 with `bad substitution`. (The shell scripts themselves, `scripts/ci/fast_gate.sh` and `bin/k3dm-codex-dispatch`, pass `/bin/bash -n` and `shellcheck -S warning` cleanly.)
- **Fix:** Either authorize replacing `${status_value,,}` at `codex_dispatch_land.bats:60` with `$(printf '%s' "$status_value" | tr '[:upper:]' '[:lower:]')` (the file is already in `## Files`), or explicitly note that pre-existing test `:60` is bash-4+ and run bash 3.2 on `fast_gate.bats`, `fast_gate_lock.bats`, `codex_dispatch_cross_repo.bats`, and the new D1–D5 tests (via `--filter`).

#### B8 — Change 3 (`land`) under `set -euo pipefail`: `tail` crash on missing `$validation`, dangling `land-test.log` symlink on exit 75, and `K3DM_TEST_LOCK=0` exit-75 collision (Item 4)
- **Evidence:** In [bin/k3dm-codex-dispatch]:1679-1710 (under `set -euo pipefail`, `:4`):
  1. Line `1690` runs `ln -sfn "${validation##*/}" "$run/land-test.log"` *before* running `--test`. Because Change 3 redirects only the test command's own output to `$validation` (not the lock's), a lock timeout (exit 75) never creates `$validation`, leaving `$run/land-test.log` as a **dangling symlink** (overwriting any previous attempt's symlink).
  2. Line `1696` runs `tail -n 20 "$validation"` unconditionally on non-zero exit. If `$lock_bin` fails before invoking the test command (e.g., exit 127/2 from a bad `K3DM_TEST_LOCK_BIN`), `$validation` does not exist and `tail` aborts the script under `set -e` before recording `land_refused` or calling `_dispatch_error`.
  3. Change 3 says `"Exit 75 from either: ledger event land_refused with reason test-lock-timeout..."` without gating on `K3DM_TEST_LOCK != 0`. When `K3DM_TEST_LOCK=0`, the lock is disabled, so a test command exiting 75 (`EX_TEMPFAIL`) would be misclassified as `test-lock-timeout`.
- **Fix:** Specify in Change 3:
  1. For `--test`, wrap without `eval` (Security Rule A03), e.g.:
     `"$lock_bin" -- bash -c 'exec >"$2" 2>&1; exec bash -c "$1"' _ "$test_cmd" "$validation"`
     and create/update `ln -sfn "${validation##*/}" "$run/land-test.log"` only when `$validation` is actually created (e.g., inside the wrapped command before `exec`, or right after when `[[ -e "$validation" ]]`), so exit 75 leaves any prior `land-test.log` intact.
  2. Capture exact exit codes without `!` under `set -euo pipefail` (verified in both `/bin/bash` 3.2.57 and `bash` 5.3.20 that `pipefail` preserves `75` through `2>&1 | tee "$run/land-fast-gate.log"` when `tee` succeeds):
     - `test_rc=0; (cd "$task" && ...) || test_rc=$?`
     - `gate_rc=0; (cd "$task" && env "${land_env[@]}" ... scripts/ci/fast_gate.sh "origin/$target" 2>&1 | tee "$run/land-fast-gate.log") || gate_rc=$?`
  3. Guard `[[ -f "$validation" ]] && tail -n 20 "$validation"` on non-timeout failures.
  4. Treat exit 75 as `test-lock-timeout` **only** when `${K3DM_TEST_LOCK:-1} != 0`.
  5. State explicitly that `test-lock-timeout` emits `land_refused` (`reason="test-lock-timeout"`, no `validation`), calls `_dispatch_schedule_metrics` (matching `tests`/`fast-gate`), and exits 2 via `_dispatch_error "test lock timeout; nothing was tested, run land again"`.

---

### Non-Blocking Findings

- **NB1 — Python 3.9 runtime trap (`process_group=0` is Python 3.11+ only):** `python3 -m py_compile` with `/usr/bin/python3` (3.9.6) checks syntax only and will NOT catch `subprocess.Popen(..., process_group=0)` (`TypeError` at runtime on 3.9.6). **Fix:** Specify `preexec_fn=os.setpgrp` (or `start_new_session=True`) in Change 1 and add a `/usr/bin/python3 bin/k3dm-test-lock -- /usr/bin/python3 -c 'pass'` smoke run (with scratch `K3DM_TEST_LOCK_DIR`) to `Rules`.
- **NB2 — Cleaner `fast_gate.sh` `exec` command line:** Change 2's `exec "$lock_bin" -- env K3DM_FAST_GATE_LOCKED=1 /bin/bash scripts/ci/fast_gate.sh "$@"` causes `cmd` redaction to record `env K3DM_FAST_GATE_LOCKED=*** /bin/bash scripts/ci/fast_gate.sh ...`, consuming 30 of the 80 characters in `test-lock.jsonl`. **Fix:** Use `K3DM_FAST_GATE_LOCKED=1 exec "$lock_bin" -- /bin/bash scripts/ci/fast_gate.sh "$@"` — `k3dm-test-lock` (and G1's stub) pass the env var through to the child, and the holder/log `cmd` starts cleanly with `/bin/bash scripts/ci/fast_gate.sh`.
- **NB3 — `fast_gate.sh` Change 2 placement relative to `managed_python_bin`:** [scripts/ci/fast_gate.sh]:129-133 prepends `managed_python_bin` to `PATH`. **Fix:** State that Change 2 goes immediately after `cd "$tree"` (`:128`) and *before* `:129-133` so `PATH` is not prepended twice on re-exec.
- **NB4 — Missing `land_refused` readers in `## Contract readers`:** Add [bin/k3dm-dispatch-metrics]:1146 (`_dispatch_state` sets `"refused"` on any `land_refused`), [bin/k3dm-dispatch-metrics]:1613 (`reason == "tests"`), [bin/k3dm-trex-source]:130 (`last == "land_refused"` -> `"error", "land refused"`), [scripts/lib/trex_exchange.py]:227, and [scripts/lib/trex_steps.py]:196, `:201`. None need code changes beyond Change 4 (`trex_steps.py:289`). Also note [scripts/tests/lib/commit_email_allowlist.bats]:15 copies `fast_gate.sh` without `bin/`, though every `pre-push` test there sets `K3DM_SKIP_FAST_GATE=1` (`:209-282`) so it does not break today.
- **NB5 — Worker ambiguities to pin down in Change 1 & Change 3 (Item 7):**
  - Timezone for `<YYYY-MM-DD HH:MM:SS>` and `<time>`: specify local time (matching parts 2 & 4).
  - `K3DM_TEST_LOCK_WAIT` parsing: require ASCII `^[0-9]+$` (Python `int()` accepts `+5`, spaces, and Unicode digits like `٥`); state whether empty `""` uses default 1800 or exits 2; validate before touching the lock folder.
  - `K3DM_TEST_LOCK_DIR`: treat empty `""` as default; read `os.environ.get("HOME")` before `expanduser("~")` so a scratch `HOME` cannot fall back to `/etc/passwd`.
  - Holder-file write failure after `flock` succeeds: clarify whether to release lock + print `test lock unavailable: <folder>` + run command, or keep lock + warn.
  - `test-lock.jsonl`: specify `wait_seconds = 0` for `free`, `int(elapsed)` (or `round`) for `waited`/`timeout` and `<n>`, write on acquire (or on timeout) with a single `O_APPEND` write, and clarify whether exit 126/127 still writes the `free`/`waited` line.
  - `land --test` when `$lock_bin` is not executable (e.g. broken `K3DM_TEST_LOCK_BIN`): state whether `land` fails via `_dispatch_error` or falls back like `fast_gate.sh`.
  - Minor scope observation: `cwd` in `test-lock.holder` has no reader in parts 1–4 (harmless to keep for debugging, safe to drop if simplifying).
  - Minor UX wording: if `--test` passes and the gate step hits exit 75, `"test lock timeout; nothing was tested, run land again"` is slightly inaccurate (acceptable if kept unified, or say `"fast gate was not run"`).

---

### Completion Summary (Read-Only Review)
- **Host verified:** `m4-air.local` (`hostname && uname -n`)
- **Files modified:** none (read-only review; `git status --short` clean; `memory-bank/` and `docs/reviews/` untouched)
- **Secrets / credentials / tests:** no files changed, no credentials introduced, no tests modified or weakened.

