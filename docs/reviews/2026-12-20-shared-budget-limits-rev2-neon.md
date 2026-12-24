# Neon blind review: shared-budget limits, rev 2 (2026-12-20)

**Reviewer:** `gemini-4-neon-high`, dispatch `review-shared-budget-neon`, brief `docs/plans/review-2026-12-20-shared-budget-limits.md`
**Result taken over in:** `docs/plans/shared-budget-limits.md` rev 3 and `docs/plans/shared-budget-limits-part-1-test-lock.md`

**Verdict: NOT READY**

Reviewed [shared-budget-limits.md] (rev 2) blind against this repository and [process-size-check.md] (child A, rev 3), per [review-2026-12-20-shared-budget-limits.md]. Machine verified: `m4-air.local`. Claims about `adversary-checks` files are marked **not checked**.

---

## Blocking findings

### B1. Reusing `K3DM_STATE_DIR` breaks the shared lock on `land` and inside dispatched workers, and conflicts with existing `K3DM_STATE_DIR` contracts
- **Evidence:**
  - [bin/k3dm-codex-dispatch]:1671-1675 sets `"K3DM_STATE_DIR=$run/state/state"` in `land_env`, and [bin/k3dm-codex-dispatch]:413-417 sets the same per-task `K3DM_STATE_DIR=$run/state/state` for every dispatched worker.
  - Existing scripts already use `K3DM_STATE_DIR` with default `$HOME/.local/share/k3d-manager` (or `.../state`), not `$HOME/.local/state/k3d-manager`: [bin/k3dm-cleanup]:4, [scripts/etc/vault/vars.sh]:64, [scripts/plugins/argocd.sh]:497, [scripts/plugins/password_bundle.sh]:5, [scripts/plugins/vault.sh]:1375. None are listed in `## Contract readers` ([shared-budget-limits.md]:101-111).
  - Because `land` passes `land_env` ("same environment"), `<lock>` would lock `$run/state/state/test-lock` (private to that one task!) instead of the shared m4 lock. Two lands, or a land + `git push`, would never exclude each other, and `test-lock.jsonl` entries would be lost in throwaway run dirs where `process_size.py` never sees them.
- **Fix:** Use a dedicated env var `K3DM_TEST_LOCK_DIR` (default `${XDG_STATE_HOME:-$HOME/.local/state}/k3d-manager` or `$HOME/.local/state/k3d-manager`) in `test_lock.py`, `process_size.py`, `handoff-on-clear.sh`, and tests. Do not put `K3DM_TEST_LOCK_DIR` in `land_env`, and run `"$lock" -- env "${land_env[@]}" ...` in `bin/k3dm-codex-dispatch` so the lock stays host-wide while task state remains isolated.

### B2. Spec cannot be dispatched or landed as one task (multi-repo + unbackticked `## Files` + protected `.claude/` path)
- **Evidence:**
  - **Two repos in one spec:** `## Files` ([shared-budget-limits.md]:98) includes `adversary-checks` files alongside `k3d-manager`. [bin/k3dm-codex-dispatch]:430-436 runs Codex in a single worktree (`--sandbox workspace-write -C "$worktree"`). A single dispatch cannot edit two repositories.
  - **Unbackticked `## Files` entry:** `## Files` ([shared-budget-limits.md]:97) says `existing land test file, \`scripts/tests/bin/test_process_size.py\``. `_dispatch_spec_files` ([bin/k3dm-codex-dispatch]:945-947) only extracts backticked paths, so editing `scripts/tests/bin/codex_dispatch_land.bats` (or `codex_dispatch_cross_repo.bats`) will be refused as out-of-scope at `land`.
  - **Instruction-file gate:** `.claude/hooks/handoff-on-clear.sh` matches `.claude/*` in `_dispatch_instruction_files` ([bin/k3dm-codex-dispatch]:1016) and is refused at `land` ([bin/k3dm-codex-dispatch]:1572-1586) unless `--allow-instruction-files` is passed.
- **Fix:** Split into separate dispatches (see Section 8 below), name exact backticked paths in every `## Files` table (e.g. `` `scripts/tests/bin/codex_dispatch_land.bats` ``), and isolate the `.claude/hooks/handoff-on-clear.sh` change in its own small spec noting `--allow-instruction-files` at land.

### B3. New test paths are in non-existent directories never collected by `make test`, `make test-bin`, `make test-pytest`, `make test-all`, or CI
- **Evidence:**
  - `scripts/tests/ci/fast_gate_lock.bats` ([shared-budget-limits.md]:64): `scripts/tests/ci/` does not exist; `Makefile` ([Makefile]:1643, [Makefile]:1996-2010) and CI ([scripts/ci/test_shard.sh]:25) only discover BATS under `scripts/tests/{lib,core,plugins,etc,bin}`. Existing `fast_gate` tests are in [scripts/tests/lib/fast_gate.bats].
  - `scripts/tests/hooks/test_handoff_on_clear.py` ([shared-budget-limits.md]:72): `scripts/tests/hooks/` does not exist; `make test-pytest` ([Makefile]:1822), `make test-all` ([Makefile]:2030-2036, [Makefile]:2250-2253), and CI ([.github/workflows/ci.yml]:238) only collect `scripts/tests/hermes` and `scripts/tests/bin/test_*.py`.
- **Fix:** Move `fast_gate_lock.bats` to `scripts/tests/lib/fast_gate_lock.bats` (or add to `scripts/tests/lib/fast_gate.bats`) and move `test_handoff_on_clear.py` to `scripts/tests/bin/test_handoff_on_clear.py`.

### B4. Existing `scripts/tests/lib/fast_gate.bats` (and CI `test` shards) will fail when `fast_gate.sh` re-execs `bin/k3dm-test-lock`
- **Evidence:**
  - [scripts/tests/lib/fast_gate.bats]:4-10 builds `$fixture` with only `scripts/ci/fast_gate.sh` and `scripts/tests/tripwire.sh` — it does **not** copy `bin/k3dm-test-lock`, and it does **not** isolate `HOME` or `K3DM_STATE_DIR`.
  - If `scripts/ci/fast_gate.sh` unconditionally `exec`s `bin/k3dm-test-lock`, every non-`--worker` test in `fast_gate.bats` will fail with `No such file or directory`.
  - Also, `scripts/ci/fast_gate.sh` does `cd "$tree"` at [scripts/ci/fast_gate.sh]:128 after `unset GIT_DIR ...` (`:121`). Re-execing before `cd "$tree"` breaks invocation from subdirectories.
- **Fix:** Specify exact resolution in `scripts/ci/fast_gate.sh`: after `cd "$tree"` (and skipping `--worker`), resolve `lock_bin="${K3DM_TEST_LOCK_BIN:-$tree/bin/k3dm-test-lock}"`; only re-exec when `[[ -x "$lock_bin" ]]` (if missing, print a warning or skip — and state which behavior is required so fixture repos without `bin/k3dm-test-lock` keep working). Also update `scripts/tests/lib/fast_gate.bats` (or `K3DM_TEST_LOCK=0` in its `setup()`) if needed so existing tests never touch the real host lock dir.

### B5. Lock signal handling leaks `run_limited`'s `setsid` children as CPU-burning orphans, and `K3DM_TEST_LOCK_HELD` / lock-file races are under-specified
- **Evidence:**
  - **`setsid` orphan leak:** [scripts/ci/fast_gate.sh]:8 spawns every suite with `POSIX::setsid()`, putting each `bats`/`pytest` process in a **new session and process group**. `run_limited` only installs `$SIG{ALRM}` ([scripts/ci/fast_gate.sh]:10) — no `INT`/`TERM` handler. When `bin/k3dm-test-lock` forwards `SIGINT`/`SIGTERM` to `fast_gate.sh`'s process group, `fast_gate.sh`, `xargs`, and `perl` exit and **the lock is released while all `setsid` `bats`/`pytest` suites keep running on m4**.
  - **Leaked `K3DM_TEST_LOCK_HELD`:** Change 1 sets `K3DM_TEST_LOCK_HELD=<own pid>` and skips locking whenever `K3DM_TEST_LOCK_HELD` is set, without checking whether `<own pid>` actually holds `test-lock`. Any background child that outlives the wrapper (or an ambient shell) inherits `K3DM_TEST_LOCK_HELD` and permanently bypasses the lock. (Note also: G2 sets `K3DM_TEST_LOCK_HELD=1`, which conflicts with validating a real holder PID unless aligned.)
  - **Concurrent file/FD races:** The spec does not specify:
    1. `test-lock` must **never** be unlinked (unlinking lets a second caller lock a new inode concurrently).
    2. Lock FD must be `O_CLOEXEC` / `close_fds=True` (via `subprocess.Popen`, never `exec`), otherwise inherited FDs in surviving children keep `flock` held after the wrapper exits.
    3. `test-lock.holder` must be written atomically (temp file + `os.replace`) *after* acquiring `flock`, and unlinked *before* releasing `flock` (otherwise a racing waiter reads truncated JSON or has its new holder file deleted by the exiting holder). Waiters must handle missing/corrupt `test-lock.holder` without crashing.
    4. Forwarding signals (`SIGINT`, `SIGTERM`, `SIGHUP`) must put the child in its own process group (`process_group=0`), wait for the child to exit before removing `test-lock.holder`/releasing `flock`, and handle signals received *while waiting* (exit cleanly without starting the command or writing `timeout`).
- **Fix:**
  - Add `$SIG{INT}` and `$SIG{TERM}` cleanup handlers in `run_limited` ([scripts/ci/fast_gate.sh]:10-24) that run the same descendant+`-pgid` kill logic as `$SIG{ALRM}` before exiting.
  - Specify `O_CLOEXEC`/`close_fds=True`, never unlinking `test-lock`, atomic `os.replace` for `test-lock.holder`, unlink-before-unlock, corrupt/missing holder fallback, `process_group=0` + wait-before-unlock for `SIGINT`/`SIGTERM`/`SIGHUP`, and clean exit on signal during wait.
  - Validate `K3DM_TEST_LOCK_HELD`: treat it as nested only when the lock is currently held AND `test-lock.holder`'s `pid` matches `K3DM_TEST_LOCK_HELD` (aligning L4 and G2: e.g., `fast_gate.sh` always delegates to `bin/k3dm-test-lock`, or L4/G2 test both valid holder PID and stale/dead PID!).

### B6. `bin/k3dm-codex-dispatch land` exit-75 capture, stderr visibility, ledger reason, and L8 stubbing are broken or unspecified
- **Evidence:**
  - **Exit code 75 is lost under `elif ! (...)`:** [bin/k3dm-codex-dispatch]:1695 and [bin/k3dm-codex-dispatch]:1707 both use `elif ! (...); then`, which turns exit 75 into `$?=0`. At `:1707`, `2>&1 | tee "$run/land-fast-gate.log"` also requires preserving `pipefail` to observe exit 75.
  - **Wait message hidden on step 1:** `:1695` redirects `>"$validation" 2>&1`, swallowing `"test lock held by PID ..."` into `land-test.log` for up to 30 minutes instead of showing it on the terminal.
  - **Ledger `land_refused` reason unspecified:** `:1697` emits `reason=tests` and `:1708` emits `reason=fast-gate`. Both [bin/k3dm-codex-dispatch]:582 and [bin/k3dm-dispatch-metrics]:3021 charge `reason in ("tests", "fast-gate")` to the worker's stall/failure streak, and [scripts/lib/trex_steps.py]:279-297 maps `reason` to user-facing text. Charging a lock timeout as `tests` or `fast-gate` would corrupt worker stall metrics.
  - **L8 stubbing:** [scripts/tests/bin/codex_dispatch_helpers.bash]:109 runs the live repo's `bin/k3dm-codex-dispatch` directly (`$BATS_TEST_DIRNAME/../../../bin/k3dm-codex-dispatch`), so L8 cannot drop a stub `bin/k3dm-test-lock` beside it without overwriting the real binary. Every other external helper in `bin/k3dm-codex-dispatch` has an env override (`K3DM_DISPATCH_METRICS_BIN` at `:252`, `K3DM_PAPERCUT_BIN` at `:469`, etc.).
- **Fix:**
  - Capture `rc=0; (...) || rc=$?` for both steps (`pipefail` intact on `:1707`); on `rc == 75`, refuse with `_dispatch_error "test lock timeout ..."` and either emit no `land_refused` event or emit `reason=test-lock-timeout` (never `tests` or `fast-gate`, and state which in the spec).
  - Support `${K3DM_TEST_LOCK_BIN:-$_dispatch_script_dir/k3dm-test-lock}` in `bin/k3dm-codex-dispatch` (and test default resolution in a scratch copy or assert default path).
  - Decide whether `land` step 1 passes lock status messages to stderr/terminal (e.g. via `tee` or fd) instead of hiding them in `land-test.log`.

### B7. Target anchor in `docs/process/rules.md` does not exist
- **Evidence:** Change 2 ([shared-budget-limits.md]:41) instructs: "`docs/process/rules.md`: one line under the one-heavy-job rule: hand-run `bats`, `cargo test` and mutant loops go through `bin/k3dm-test-lock --`." There is **no** "one-heavy-job rule" in [docs/process/rules.md] (the only match for `heavy` is `Planning load` at [docs/process/rules.md]:57; "One heavy job at a time on m4" exists only in `memory-bank/activeContext.md`).
- **Fix:** Name the exact heading/section in `docs/process/rules.md` (or create a new subsection under `## Environment Constraints` / `## Claude Session Rules` and specify whether `CLAUDE.md` also gets the summary line per [docs/process/rules.md]:5-6).

### B8. Session-start claim rider (Change 6) lacks real macOS `ps`/`lsof` proof, has Bash 3.2/macOS/Linux traps, and can stall `/clear`
- **Evidence:**
  - **Unproved external process shapes:** Change 6 ([shared-budget-limits.md]:46-50) matches exact prefixes (`claude`, `claude --resume ...`, `claude --continue ...`, excluding `bg-spare`/`bg-pty-host`; and `/bin/zsh -c source` + `shell-snapshots`) without any read-only m4 `ps -axo pid=,ppid=,lstart=,command=` capture in the spec (required by [docs/process/rules.md]:25-31). On macOS, `argv[0]` is often a full path (`/Users/.../claude` or `/opt/homebrew/bin/claude`), interactive sessions can start with flags like `claude --fork-session` or `claude --model ...`, and Claude's shell wrapper may include `-l` or quotes before `source`.
  - **Latency / timeout trap:** Change 6 says `each part is limited to 10 lines and to 2 s (ps and file reads only)` yet calls `lsof -a -d cwd -p PID -Fn` per PID. On macOS, 10 sequential `lsof` calls at up to 2 s each = **20 s** stall on `/clear` ([.claude/settings.json]:42 has no `timeout` on `handoff-on-clear.sh`). Also, macOS has no `/usr/bin/timeout`, BSD `date -j` differs from GNU `date -d` on Ubuntu CI, and Bash 3.2 has no `declare -A`.
  - **Read-only lock probe & secret/newline safety:** Checking whether `test-lock` is held must open `test-lock` read-only (`O_RDONLY`, never creating it) with `LOCK_SH | LOCK_NB` (if `FileNotFoundError`, not held). Also, `test-lock.holder`'s `cmd` (200 chars of raw argv) is echoed into Claude's `SessionStart` context without newline/control-char sanitization or secret redaction (e.g. if a user ran `bin/k3dm-test-lock -- bash -c 'TOKEN=xyz ...'`).
- **Fix:**
  - Capture real read-only `ps -axo pid=,ppid=,lstart=,command=` and `lsof -n -P -a -d cwd -p ... -Fn` samples on m4 before dispatch (covering `claude`, daemons/`bg-spare`/`bg-pty-host`, and background shell-snapshot processes) and base the matchers on `os.path.basename(argv[0]) == "claude"` + the captured daemon exclusions.
  - Implement the earlier-claims helper in Python 3 stdlib (invoked by `handoff-on-clear.sh` with `|| printf ...`), using `LC_ALL=C ps -axo pid=,ppid=,lstart=,command=` (`timeout=2`), a **single** batched `lsof -n -P -a -d cwd -p pid1,pid2,... -Fn` (`timeout=2`), `datetime.strptime`, and `O_RDONLY` + `LOCK_SH | LOCK_NB` for `test-lock`.
  - Sanitize `cmd` from `test-lock.holder` (strip control chars/newlines and redact known secret patterns as in [bin/k3dm-dispatch-metrics]:917).

### B9. Contention row (Change 5) and `github_floor.py` (Change 3) have contract gaps against Child A ([process-size-check.md])
- **Evidence:**
  - **False "candidate to drop" on missing/empty log:** Change 5 ([shared-budget-limits.md]:44) prints `"Lock: no contention two months running; candidate to drop (operator, 2026-12-20)"` whenever both months have `0 waited` and `0 timeout`. If `test-lock.jsonl` is missing (historical months, or all of Child A's existing T1–T9 tests!) or had 0 acquires, this falsely recommends dropping the lock — and violates Child A's `PS-N3` (never guess an unreadable source as 0).
  - **Table schema & path unspecified:** Child A's report table has 4 columns (`Measure | month before | month | change`, [process-size-check.md]:54). Change 5 does not specify: how 5 stats (`acquires`, `waited`, `median`, `max`, `timeout`) map to one `"m4 test lock"` row and its `change` column; where `process_size.py` reads `test-lock.jsonl` from (env var vs new CLI flag); `ts` format in `test-lock.jsonl` (epoch vs ISO); whether `timeout` entries count in median/max wait; or how bad JSON lines in `test-lock.jsonl` are reported.
  - **`github_floor.py` vs Child A Change 2:** Child A ([process-size-check.md]:69) specifies `resets unknown` if `reset` is non-numeric, `"GitHub budget unknown"` on failed `gh` or non-numeric `remaining` (watch Python `isinstance(True, int)`), stderr output, and no `--post` on exit 3. Child B ([shared-budget-limits.md]:42-43) omits the exact message of `GitHubBudgetUnknown`, non-numeric/bool checks, `resets unknown`, and the exact `<local time>` format required by `SB-M2` ("same message in both repos").
- **Fix:**
  - Require `test-lock.jsonl` readable AND `acquires > 0` in both months to emit `"Lock: no contention two months running; candidate to drop (operator, 2026-12-20)"`; emit `not read` if missing/unreadable.
  - Specify the exact cell format and `change` value for `"m4 test lock"`, the lock-log path (`--lock-log` defaulting to `${K3DM_TEST_LOCK_DIR:-$HOME/.local/state/k3d-manager}/test-lock.jsonl`), `ts` as epoch seconds (matching `ledger.jsonl`), median/max over `waited` only (`n/a` when `waited == 0`), and confirm `--post` stays at its 8 lines unchanged.
  - Specify exact `check_floor` error text (`"GitHub budget unknown"`), `<local time>` format (`%Y-%m-%d %H:%M %Z`), `resets unknown` fallback, `type(val) is int` check, and a `subprocess.run` timeout (e.g. 15 s).

### B10. `must_not` test gaps: L4 hangs 30 min on its mutant, L7 reads a deleted file, F4 lacks isolation and page-call assertions
- **Evidence:**
  - **L4 (SB-N2):** [shared-budget-limits.md]:57 omits `K3DM_TEST_LOCK_WAIT=2`, so the named mutant `"ignore K3DM_TEST_LOCK_HELD"` will hang for 1800 s (30 min) instead of timing out quickly.
  - **L7 (SB-N4):** [shared-budget-limits.md]:61 checks `test-lock.holder`, but L1 specifies `holder file gone after`. Reading `test-lock.holder` after the command returns is vacuous unless the wrapped command snapshots `test-lock.holder` *while running* and asserts it exists and contains the command (positive control).
  - **F4 (SB-N3):** [shared-budget-limits.md]:63 does not specify passing scratch `--repo`, `--ledger`, `HOME`, and lock dir (so F4 would read the real repo and real `~/.local/share/k3d-manager/worktrees/ledger.jsonl`), nor does it assert the `gh` stub logged only `api rate_limit` and zero page reads.
- **Fix:** Set `K3DM_TEST_LOCK_WAIT=2` in L4; require L7 to capture and assert `test-lock.holder` mid-run with a positive control; require F4 to isolate `--repo`/`--ledger`/`HOME`/`K3DM_TEST_LOCK_DIR` and assert call count == 1 (`api rate_limit`) on remaining 999 (and add a failed-`gh` case or cross-reference Child A's T9).

---

## Non-blocking findings

- **N1. Fact error — `scripts/lib/coord_activity.py` does not call `gh`:** [shared-budget-limits.md]:26 lists `scripts/lib/coord_activity.py` under "Other `gh` callers". [scripts/lib/coord_activity.py]:162 only matches command tokens in transcripts; its only `subprocess.run` is `git rev-parse --git-common-dir` (`:207`). Remove it from Facts (and optionally note actual `gh` callers `scripts/lib/bug_review/evidence.py:93` and `bin/k3dm-image-pin-drift:32`).
- **N2. `bin/k3dm-codex-dispatch land` holds `.land.lock` across two separate 30-min lock acquisitions:** At [bin/k3dm-codex-dispatch]:1630-1712, `.land.lock` is held while `--test` waits up to 30 min, releases `test-lock`, then `fast_gate.sh` waits up to another 30 min (up to 60 min total, blocking other lands on that version and increasing `target_moved_during_land` risk). Either accept and note this, or acquire `test-lock` once around both steps.
- **N3. Claude Bash tool timeout (max 600 s) < 1800 s lock wait:** Neither `.githooks/pre-push`, `Makefile:1780`, nor `bin/k3dm-codex-dispatch` has an outer timeout, and `FAST_GATE_SUITE_TIMEOUT` (900 s) runs *inside* the lock, so repo timeouts are unaffected. However, a synchronous Claude Bash call (120 s default, 600 s max) waiting on a 30-min lock will time out in the tool harness. Document using background execution or shorter `K3DM_TEST_LOCK_WAIT` when Claude runs pushes/lands.
- **N4. `handoff-on-clear.sh` only fires on `/clear`, not fresh session start:** [.claude/settings.json]:34-42 keeps `"matcher": "clear"`. Policy text ("a new session sees...") and `SB-M4` ("at start") read broader than `/clear` only; clarify `SB-M4` wording to "after `/clear`" (matching `SB-E6` and `What NOT to do`).
- **N5. Minor test hygiene items:**
  - `L9` (`mode 500` dir) is writable if tests ever run as root; using a regular file as parent (`tmp_path / "blocker" / "state"`) fails reliably even as root.
  - `H1`: specify whether `--resume X --fork-session` prints `forked` only or `resumed, forked` (H1 implies `forked`).
  - `H2`: add a negative case for a `< 60 s` background shell (computed relative to `now`, not hardcoded) so the `older than 60 s` filter is tested.
  - `H5`: also cover `lsof` failing while `ps` succeeds, and clarify that `"not read"` does **not** collapse into `- Earlier claims: none`.
  - `G2` (`K3DM_TEST_LOCK_HELD=1` -> stub not called) is green on pre-fix code (because pre-fix `fast_gate.sh` never calls the stub); note that G1 is its pre-fix-red positive control and L4 is the pre-fix-red test for SB-N2.
  - `bin/k3dm-test-lock` wait loop should sleep `min(5, remaining)` against `time.monotonic()` so `K3DM_TEST_LOCK_WAIT=2` in L3 exits in ~2 s instead of 5 s, and should specify stderr for all lock status messages so wrapped command stdout is never polluted.

---

## Brief checklist (1–9)

1. **Facts check:**
   - Push gate `.githooks/pre-push:71,:73`, `Makefile:1780`, `scripts/ci/fast_gate.sh:3,:258,:261`: **verified** (`run_limited` also wraps `shellcheck`/`yamllint`/`docs` at `:76`).
   - Land tests `bin/k3dm-codex-dispatch:1695,:1707`, cross-repo worktree without `bin/k3dm-test-lock`: **verified** (`t-rex` using `--test 'cargo test'`: consistent with docs, live ledger **not checked**).
   - Hand-run tests unwrapped today: **verified**.
   - GitHub bulk readers: child A rider in [process-size-check.md]:67-69 **verified** (`bin/k3dm-process-size` not landed yet); `bin/k3dm-dispatch-metrics` has no `gh` call (`:357` runs `git log`) **verified**; `adversary-checks` `github_read.py:35` / `checks/agent_files.py:532,:535` **not checked**.
   - Other `gh` callers: `bin/k3dm-hub-promote:131,:225`, `scripts/lib/trex_projects.py:136,:272`, `scripts/lib/waiting_queue.py:70,:167`, `scripts/lib/hermes/preflight.py:28,:39`, `scripts/lib/hermes/repairs.py:215` **verified**; `scripts/lib/coord_activity.py` **refuted** (N1).
   - Duplicate work: commits `22c282e3` and `8f356760` **verified** in `git log`; 2026-12-20 `/clear` incident **not checked** in code.
   - Session-start hook `.claude/hooks/handoff-on-clear.sh` (`:20-33,:35,:40-44,:46,:52`), `.claude/settings.json:34,:42`, no test today: **verified**.
   - Python 3 `fcntl.flock` on m4: **verified** (Python 3.15.3, `hasattr(fcntl, "flock") == True`).
   - Change 2 reference to "the one-heavy-job rule" in `docs/process/rules.md`: **refuted** (B7).
2. **The lock:** See **B1** (`K3DM_STATE_DIR` collision) and **B5** (`O_CLOEXEC`/`close_fds=True`, never unlink `test-lock`, atomic `test-lock.holder` + unlink-before-unlock, `run_limited`'s `POSIX::setsid()` orphans on `SIGINT`/`SIGTERM`, `K3DM_TEST_LOCK_HELD` leak into surviving children, signal handling during wait).
3. **Callers, deadlocks, timeouts:** All repo callers checked (`.githooks/pre-push:71,:73`, `Makefile:1780`, `bin/k3dm-codex-dispatch:1695,:1707`, `scripts/ci/fast_gate.sh:258,:261`, `Makefile:621`, `scripts/tests/lib/fast_gate.bats`, `scripts/tests/bin/codex_dispatch_*.bats`). No deadlock between `.land.lock` (fail-fast at `:1630`) and `test-lock`, and `FAST_GATE_SUITE_TIMEOUT` runs inside the lock. Blocking bugs in **B1**, **B4**, **B6**; caveats in **N2**, **N3**.
4. **Bash 3.2/5, macOS & Linux CI:** CI ([.github/workflows/ci.yml]) runs `test_shard.sh` and `make test-pytest` on `ubuntu-24.04` (does not run `fast_gate.sh` directly, only via `fast_gate.bats`). CI breaks on `fast_gate.bats` unless **B4** is fixed, and CI skips both new test files unless **B3** is fixed. Bash 3.2 empty `"$@"` under `set -u` verified safe on macOS 3.2.57; Change 6 needs Python 3 stdlib (not Bash 3.2/BSD `date -j`/missing `timeout`) to work on both macOS and Ubuntu CI (**B8**).
5. **Session-start block:** See **B8** (secret/newline risk in `test-lock.holder` `cmd`, unproved macOS `ps` shapes for `claude`/daemons/`shell-snapshots`, 10×`lsof` latency, read-only `O_RDONLY` + `LOCK_SH|LOCK_NB` probe, ancestor walk with `os.getpid()`/`$$` under subshells) and **N4**/**N5**.
6. **Each `must_not` & isolation:** SB-N1 ok (note default 1800 check); SB-N2 needs `K3DM_TEST_LOCK_WAIT=2` in L4 (**B10**) and note G2 is green pre-fix (**N5**); SB-N3 needs F4 isolation + call-count assertion (**B10**; A1/A3 **not checked**); SB-N4 needs mid-run `test-lock.holder` read + positive control in L7 (**B10**); SB-N5/SB-N6 go red pre-fix and on mutants once moved to `scripts/tests/bin/test_handoff_on_clear.py` (**B3**). Isolation also requires `K3DM_TEST_LOCK_DIR` in `codex_dispatch_helpers.bash`, `fast_gate.bats`, `fast_gate_lock.bats`, `test_handoff_on_clear.py`, and `test_process_size.py`.
7. **Agreement with Child A:** See **B9** (`test-lock.jsonl` missing/0-acquire false "candidate to drop", table schema/path/`ts` format, `GitHubBudgetUnknown` message, `resets unknown`, `<local time>` format, bool guard, `--post` unchanged).
8. **Size / split:** **Must split** (cannot be one dispatch — **B2**):
   - **B1 (`k3d-manager`, no Child A dep):** `bin/k3dm-test-lock`, `scripts/lib/test_lock.py`, `scripts/ci/fast_gate.sh` (incl. `run_limited` INT/TERM), `bin/k3dm-codex-dispatch`, `docs/process/rules.md`, `scripts/tests/bin/test_test_lock.py`, `scripts/tests/lib/fast_gate_lock.bats`, `scripts/tests/bin/codex_dispatch_land.bats`, `scripts/tests/bin/codex_dispatch_helpers.bash`.
   - **B2 (`k3d-manager`, after Child A lands):** `scripts/lib/github_floor.py`, `bin/k3dm-process-size`, `scripts/lib/process_size.py`, `scripts/tests/bin/test_github_floor.py`, `scripts/tests/bin/test_process_size.py`.
   - **B3 (`adversary-checks`, independent):** `adversary_checks/github_read.py`, `adversary_checks/checks/agent_files.py`, `tests/test_github_floor.py`.
   - **B4 (`k3d-manager`, after B1, landed with `--allow-instruction-files`):** `.claude/hooks/handoff-on-clear.sh`, `scripts/tests/bin/test_handoff_on_clear.py`.
9. **Worker guesswork summary:** Lock dir env var (`K3DM_TEST_LOCK_DIR` vs `K3DM_STATE_DIR`), stdout vs stderr for lock messages, `bin/k3dm-test-lock` usage/bad-arg exit codes & missing binary exit code (127) & signal exit code (`128+sig`), `test-lock.jsonl` `ts`/`wait_seconds` types & `cmd` join format, `fast_gate.sh` behavior when `bin/k3dm-test-lock` is absent, `land` exit-75 ledger event & exit code & `K3DM_TEST_LOCK_BIN` override, exact `docs/process/rules.md` target heading, exact `m4 test lock` table cell/change/missing-file format & `--lock-log` path, `github_floor.py` `GitHubBudgetUnknown` text & `<local time>` format, and `handoff-on-clear.sh` exact line formats / `"not read"` vs `"none"` / `resumed`+`forked` precedence / real macOS `ps` patterns.

---

## Completion report
- **Files modified:** None (read-only spec review; `git status --short` clean).
- **Rules gates / shellcheck / tests:** Not applicable (read-only review brief; no files modified).
- **Secrets / tests confirmation:** No files changed; no credential, token, or secret introduced; no test deleted or weakened.

