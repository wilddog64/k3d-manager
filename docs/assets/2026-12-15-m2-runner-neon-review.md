## Verdict

**NOT READY**

The isolation model (sealed `--network none`, `--read-only`, non-root, `--cap-drop ALL`, no mounts, stdin/stdout-only data plane, stderr-only host status plane) and the overall two-child split are sound, but there are **5 blocking defects** (a live-job-killing sweep race, a status-line contract mismatch on refusals, missing SSH keepalives that break lost-job detection on lid-close/Wi-Fi drop, an unspecified mixed-file path, and a bash 4 vs bash 3.2 contradiction) that must be fixed in the specs before dispatch.

---

## Findings

### BLOCKING

1. **Sweep runs before lock acquisition, killing a live concurrent job; lock also leaks on post-lock refusals; `docker_down` is misreported as `image_mismatch`**
   - **Evidence:** [v1.51.0-console-mac-test-runner-child-a-m2-job-server.md](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.51.0/review-m2-runner-neon/docs/plans/v1.51.0-console-mac-test-runner-child-a-m2-job-server.md#L30-L35)
   - **How to show:** Start Job 1 (holds `$REMOTE_TEST_DIR/lock`, runs container `k3dm-rt-aaa` with `label=k3dm.remote-test=1`). Start Job 2 concurrently: Step 2 runs `docker rm -f` on every container with `label=k3dm.remote-test=1` *before* Step 3 tries `mkdir "$REMOTE_TEST_DIR/lock"`, killing Job 1's live container before Job 2 refuses itself with `busy`. Second, Step 3 runs `mkdir "$REMOTE_TEST_DIR/lock"` before checking `no_image`, `image_mismatch`, and `docker_down`, while the lock-cleanup trap is only installed in Step 4—any of those three refusals leaks the lock for `REMOTE_TEST_TIMEOUT + 120` s. Third, Step 3 runs `docker image inspect` before `docker version`, so a stopped Docker daemon reports `image_mismatch` instead of `docker_down`.
   - **Fix:** Reorder Steps 2–4: (a) refuse `off`, `battery`, `memory`, `e2e_busy`, `no_image`, `docker_down` (`docker version`), `image_mismatch` (`docker image inspect`) *before* touching the lock or containers; (b) clear a stale lock (`> REMOTE_TEST_TIMEOUT + 120` s) if present, then atomically `mkdir "$REMOTE_TEST_DIR/lock"` (or refuse `busy`) and immediately install the `EXIT HUP INT TERM PIPE` trap; (c) only *after* holding the lock, sweep leftover containers labelled `k3dm.remote-test=1`; (d) print `K3DM-REMOTE-TEST accepted` and run the container. Add a test proving a second concurrent `serve` refuses `busy` without calling `docker rm -f` on the first job's container.

2. **Result-line contract mismatch on `refused` / `error` and missing `reason` / exit-code definitions**
   - **Evidence:** [v1.51.0-console-mac-test-runner.md](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.51.0/review-m2-runner-neon/docs/plans/v1.51.0-console-mac-test-runner.md#L91), [v1.51.0-console-mac-test-runner-child-a-m2-job-server.md](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.51.0/review-m2-runner-neon/docs/plans/v1.51.0-console-mac-test-runner-child-a-m2-job-server.md#L31-L40), [v1.51.0-console-mac-test-runner-child-b-m4-client.md](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.51.0/review-m2-runner-neon/docs/plans/v1.51.0-console-mac-test-runner-child-b-m4-client.md#L27-L33) and [L38-L45](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.51.0/review-m2-runner-neon/docs/plans/v1.51.0-console-mac-test-runner-child-b-m4-client.md#L38-L45)
   - **How to show:** Parent:91 requires `input_sha256=<64 hex>` and `image=<sha256:64 hex>` on every status line, and child B `result.py:28` requires every field with valid tokens or returns `None`. On `refused` (e.g., `battery`, `off`, `no_image`), `remote_test_serve` has not read stdin (no 64-hex hash) and on `no_image`/`image_mismatch` has no valid image ID. `result.py` will therefore parse every refusal as `None` instead of `refused`. In addition, `client.py:32-33` kills `ssh` and returns `unreachable` if no `K3DM-REMOTE-TEST accepted` arrives within 5 s, but `remote_test_serve` never prints `accepted` on a refusal (it prints `status=refused` and exits 75). Finally, neither child specifies the `reason=<token>` for `passed`/`failed`/`timeout`/`truncated`, the condition for `docker_failed` (e.g. `rc == 125`), or `remote_test_serve`'s shell exit codes for non-`refused` outcomes.
   - **Fix:** Explicitly define: (a) `input_sha256=none`, `input_bytes=0`, `image=none` are allowed on `status=refused` and `status=error` (while `status=passed` still strictly requires 64-hex `input_sha256 == sent_sha256`, `rc=0`, and `image=sha256:<64 hex>`); (b) exact `reason` tokens for every status (e.g., `ok`, `exit_nonzero`, `timeout`, `output_truncated`, `input_too_large`, `docker_failed`); (c) `client.py` treats early exit with a valid `status=refused` line (without `accepted`) as `refused_<r>`, not `unreachable`; (d) `remote_test_serve` shell exit codes (0 for `passed`, 75 for `refused`, container rc or non-zero for `failed`/`timeout`/`truncated`/`error`).

3. **Missing SSH keepalives (`ServerAliveInterval`) breaks lost-job detection (`M2` / `E3`) on silent Wi-Fi drop or lid close**
   - **Evidence:** [v1.51.0-console-mac-test-runner.md](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.51.0/review-m2-runner-neon/docs/plans/v1.51.0-console-mac-test-runner.md#L75) and [L162](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.51.0/review-m2-runner-neon/docs/plans/v1.51.0-console-mac-test-runner.md#L162); [v1.51.0-console-mac-test-runner-child-b-m4-client.md](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.51.0/review-m2-runner-neon/docs/plans/v1.51.0-console-mac-test-runner-child-b-m4-client.md#L31) and [L67](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.51.0/review-m2-runner-neon/docs/plans/v1.51.0-console-mac-test-runner-child-b-m4-client.md#L67)
   - **How to show:** In `E3`, a test sleeps 120 s and Wi-Fi is turned off (or the M2 lid closed) at 30 s. `ConnectTimeout=5` only bounds the initial handshake. Without `ServerAliveInterval`, no TCP RST is sent on a silent drop, so `ssh` on the M4 hangs for OS TCP timeout instead of exiting and triggering the M4 rerun.
   - **Fix:** Add `-o ServerAliveInterval=15 -o ServerAliveCountMax=3` (detects a dead peer in ~45 s) to the Transport SSH options in the parent spec, child B `client.py`, and child B test 13.

4. **Mixed remote-eligible and local-only file lists are unspecified in child B**
   - **Evidence:** [v1.51.0-console-mac-test-runner-child-b-m4-client.md](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.51.0/review-m2-runner-neon/docs/plans/v1.51.0-console-mac-test-runner-child-b-m4-client.md#L22-L23) and [L38-L45](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.51.0/review-m2-runner-neon/docs/plans/v1.51.0-console-mac-test-runner-child-b-m4-client.md#L38-L45)
   - **How to show:** `job.py` splits inputs via `eligible(files) -> (remote, local)`, but `client.py`'s decision table only specifies "all remote" or "every file local-only". A mixed `FILES` list forces the worker to invent behaviour and collides with `where=m2,m4` (reserved for lost-then-rerun).
   - **Fix:** Specify one rule (recommended: if `local` is non-empty, run the whole invocation on M4 with `where=m4 reason=local` and print which files caused local execution; or define split execution with distinct `where=`/`reason=` and combined exit code) and add a test for a mixed list.

5. **Direct contradiction on bash version in child A**
   - **Evidence:** [v1.51.0-console-mac-test-runner-child-a-m2-job-server.md](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.51.0/review-m2-runner-neon/docs/plans/v1.51.0-console-mac-test-runner-child-a-m2-job-server.md#L21) vs [L129](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.51.0/review-m2-runner-neon/docs/plans/v1.51.0-console-mac-test-runner-child-a-m2-job-server.md#L129)
   - **How to show:** Line 21 says "So the plugin may use bash 4", while Acceptance `A-E1` (line 129) requires `bats scripts/tests/plugins/remote_test.bats (bash 5 and /bin/bash 3.2)`. If the worker uses bash 4 syntax in `scripts/plugins/remote_test.sh`, the `/bin/bash 3.2` gate fails when `remote_test.bats` sources the plugin.
   - **Fix:** Remove "So the plugin may use bash 4" and require bash 3.2 compatibility in `scripts/plugins/remote_test.sh` (nothing in the plugin requires bash 4).

---

### SHOULD

1. **Child A pipeline hazards: truncation detection, status precedence, `>(...)` async flush race, and watchdog FD leak**
   - **Evidence:** [v1.51.0-console-mac-test-runner-child-a-m2-job-server.md](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.51.0/review-m2-runner-neon/docs/plans/v1.51.0-console-mac-test-runner-child-a-m2-job-server.md#L35-L40)
   - **Why it matters:**
     - `head -c $((REMOTE_TEST_MAX_OUTPUT + 1))` alone does not tell the script whether output exceeded `REMOTE_TEST_MAX_OUTPUT`, and closing the pipe gives `docker run` SIGPIPE (`rc=141`), which would be misreported as `failed` unless byte counting is wired and status precedence (`input_too_large` > `timeout` > `truncated` > `docker_failed` > `failed` > `passed`) is specified.
     - Implementing `tee` into `shasum -a 256` and byte count with bash `>(...)` process substitutions races the next line reading the hash/byte files because bash does not wait for `>(...)` before continuing.
     - A background watchdog `( sleep "$REMOTE_TEST_TIMEOUT"; ... ) &` that inherits stdout/stderr or fails to kill its `sleep` child will keep the SSH session open for 900 s after a fast job finishes.
   - **Fix:** Specify status precedence explicitly, require counting output bytes to detect truncation, warn against unwaited `>(...)` (use explicit FIFOs/background PIDs + `wait`), and require redirecting the watchdog's FDs (`</dev/null >/dev/null 2>&1`) and killing the `sleep` child on normal exit.

2. **Dockerfile PEP 668 / `--user` pitfall and missing `/tmp/home` inside tmpfs**
   - **Evidence:** [v1.51.0-console-mac-test-runner-child-a-m2-job-server.md](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.51.0/review-m2-runner-neon/docs/plans/v1.51.0-console-mac-test-runner-child-a-m2-job-server.md#L37) and [L50-L55](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.51.0/review-m2-runner-neon/docs/plans/v1.51.0-console-mac-test-runner-child-a-m2-job-server.md#L50-L55); [.github/workflows/ci.yml](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.51.0/review-m2-runner-neon/.github/workflows/ci.yml#L224)
   - **Why it matters:** On `ubuntu:24.04` (Python 3.12), `pip install` fails with PEP 668 unless `--break-system-packages` or a venv is used; copying CI's `--user` installs into `/root/.local`, which UID `10001` cannot read. Also, `/tmp` is a fresh tmpfs at runtime, so `/tmp/home` does not exist when `entry.py` starts.
   - **Fix:** Specify installing pip packages into a world-readable venv (e.g. `/opt/remote-test/venv` on `PATH`) or with `--break-system-packages` globally, and have `entry.py` create `/tmp/home` (`os.makedirs("/tmp/home", exist_ok=True)`) before running pytest.

3. **Capture gaps (C2, C3, C4, C5) and missing `-T` on SSH**
   - **Evidence:** [v1.51.0-console-mac-test-runner.md](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.51.0/review-m2-runner-neon/docs/plans/v1.51.0-console-mac-test-runner.md#L75) and [L113-L120](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.51.0/review-m2-runner-neon/docs/plans/v1.51.0-console-mac-test-runner.md#L113-L120)
   - **Fix:**
     - Add `-T` to the Transport `ssh` options (prevents a user's `RequestTTY yes` from merging stdout/stderr and matches C3).
     - **C2:** also test reaching `host.docker.internal` / OrbStack host IP, and verify `--memory-swap 2g`, `--pids-limit 512`, `--ipc none`, and `--log-driver none` succeed without error/warning under OrbStack Docker 29.
     - **C3:** note that killing local `ssh` tests a clean TCP FIN disconnect, not a silent Wi-Fi drop (which relies on `ServerAliveInterval` on M4 and `ClientAliveInterval` / watchdog on M2).
     - **C4:** include `scripts/tests/lib/test_*.py` (2 files) and `scripts/tests/observability/test_*.py` (3 files), which also match the eligibility regex.
     - **C5:** also capture `pmset -g batt` and `memory_pressure` over non-interactive SSH on the M2 (M4 shapes were captured, not M2's), check `sshd -T` for `AcceptEnv`/`PermitUserEnvironment`/`ClientAliveInterval`, and test `m2jump` with `ClearAllForwardings=yes` against the existing `RemoteForward` lines.

4. **Contract readers omissions**
   - **Evidence:** [v1.51.0-console-mac-test-runner.md](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.51.0/review-m2-runner-neon/docs/plans/v1.51.0-console-mac-test-runner.md#L125-L131); [v1.51.0-console-mac-test-runner-child-b-m4-client.md](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.51.0/review-m2-runner-neon/docs/plans/v1.51.0-console-mac-test-runner-child-b-m4-client.md#L69)
   - **Missing entries found by grep:**
     - `~/.k3dm/e2e/runner.lock`: reader [bin/dr-drill:194](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.51.0/review-m2-runner-neon/bin/dr-drill#L194).
     - `~/.ssh/authorized_keys`: readers/writers [bin/k3dm-machine-setup:556-641](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.51.0/review-m2-runner-neon/bin/k3dm-machine-setup#L556-L641) and [bin/hub-cutover:431-475](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.51.0/review-m2-runner-neon/bin/hub-cutover#L431-L475).
     - Plugin lookup: [scripts/lib/help/utils.sh:91](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.51.0/review-m2-runner-neon/scripts/lib/help/utils.sh#L91) (note: only discovers functions declared as `^function [a-z]`).
     - Land path guard (child B test 15): add `bin/k3dm-codex-land-pending` and [Makefile:624](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.51.0/review-m2-runner-neon/Makefile#L624) (`codex-land-pending`) alongside `codex-land` (`:620`).

5. **Buildability & test coverage gaps**
   - **Evidence:** [v1.51.0-console-mac-test-runner-child-a-m2-job-server.md](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.51.0/review-m2-runner-neon/docs/plans/v1.51.0-console-mac-test-runner-child-a-m2-job-server.md#L24), [L30](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.51.0/review-m2-runner-neon/docs/plans/v1.51.0-console-mac-test-runner-child-a-m2-job-server.md#L30), [L61-L74](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.51.0/review-m2-runner-neon/docs/plans/v1.51.0-console-mac-test-runner-child-a-m2-job-server.md#L61-L74); [v1.51.0-console-mac-test-runner-child-b-m4-client.md](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.51.0/review-m2-runner-neon/docs/plans/v1.51.0-console-mac-test-runner-child-b-m4-client.md#L31-L34) and [L49](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.51.0/review-m2-runner-neon/docs/plans/v1.51.0-console-mac-test-runner-child-b-m4-client.md#L49)
   - **Fix:**
     - Specify `remote-test.env` format as plain `KEY=VALUE` lines (no `export`) so both bash `source` and Python parsing agree, and add a Child A test for rejecting a group/world-writable `remote-test.env`.
     - Store an epoch timestamp in `$REMOTE_TEST_DIR/lock/ts` for portable macOS/Linux stale-lock age checks (avoiding BSD `stat -f` vs GNU `stat -c` drift), and add a Child A test for stale-lock recovery.
     - Specify exact CLI flags for `bin/k3dm-remote-test` (e.g., `[--ref REF] [--patch FILE] [--local] -- <files...>`).
     - In `run_local`, use `sys.executable -m pytest` (or the fallback chain in [Makefile:1792-1801](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.51.0/review-m2-runner-neon/Makefile#L1792-L1801)) rather than assuming `python3` on `PATH` has `pytest`, and catch `BrokenPipeError` in `run_remote`'s stdin-writer thread when M2 refuses early without reading stdin.

---

### NIT

1. **Container & key-install hardening**
   - **Evidence:** [v1.51.0-console-mac-test-runner-child-a-m2-job-server.md](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.51.0/review-m2-runner-neon/docs/plans/v1.51.0-console-mac-test-runner-child-a-m2-job-server.md#L37) and [L42-L44](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.51.0/review-m2-runner-neon/docs/plans/v1.51.0-console-mac-test-runner-child-a-m2-job-server.md#L42-L44)
   - **Fix:** Add `--pull never` and `nosuid,nodev` on both `--tmpfs` mounts (keep exec enabled—tests execute stub scripts in temp dirs). In `remote_test_key_install`, reject multi-line files before stripping `\n` and ensure a trailing newline exists before appending to `~/.ssh/authorized_keys`.

---

## Checked and Found Fine

- **Isolation (Q1):** `--network none --read-only --tmpfs /work:rw,size=768m... --tmpfs /tmp:rw,size=256m... --user 10001:10001 --cap-drop ALL --security-opt no-new-privileges --cpus 2 --memory 2g --memory-swap 2g --pids-limit 512 --ipc none --log-driver none` with no host mounts and no Docker socket prevents host file reads, Docker socket access, and post-exit surviving processes (PID 1 exit destroys the PID namespace); total tmpfs (1 GiB) is bounded by `--memory 2g` in cgroups v2. Checked the repo: zero symlinks exist, so `entry.py`'s no-link rule will not break `src.tar`.
- **Forced command & dispatcher startup (Q2):** `restrict` + explicit `no-*` options match [scripts/plugins/e2e_remote.sh:826](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.51.0/review-m2-runner-neon/scripts/plugins/e2e_remote.sh#L826). Verified [scripts/k3d-manager:1-100](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.51.0/review-m2-runner-neon/scripts/k3d-manager#L1-L100) and [L549-L585](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.51.0/review-m2-runner-neon/scripts/k3d-manager#L549-L585) plus all sourced libs (`provider.sh`, `system.sh`, `system_overrides.sh`, `cluster_provider.sh`, `test.sh`, `core.sh`, `help/utils.sh`): none read stdin or print to stdout at source time; only `running under bash version ...` goes to stderr (`:38`).
- **Stream separation & hash check (Q3):** Routing container stdout+stderr to host stdout and host status lines to host stderr prevents container output from forging status lines (once `-T` is added). Hashing stdin via `tee` into `docker run -i` also catches a broken container that exits 0 before reading all stdin (hash mismatch).
- **Name collisions & line references (Q7):** Confirmed zero existing hits for `remote_test`, `remote-test`, `REMOTE_TEST` across `bin/`, `scripts/`, `Makefile`. Confirmed line citations for `Makefile` `.PHONY` (`:208`), `codex-land` (`:620`), `fast-gate` (`:1779`), `help` (`:2457-2458`), `system.sh` promtool checksum (`:874-885`) and plugin lookup (`:1476`).
- **Intents (Q8):** `E1`, `E2`, `E3`, `A-E1`, and `B-E1` are honest about what is proven offline with stubs vs live on the M2 (`E2` could optionally also probe `host.docker.internal`).
- **Open questions (Q8):**
  1. **E2E lock:** Agree with the recommendation to keep `remote_test_serve` read-only on `runner.lock`. `e2e_remote.sh:1058-1072` unlocks based on `pgrep -f e2e_verify_vcluster` and a 7200 s max age, and `bin/dr-drill:194` also reads `runner.lock`; sharing write ownership would couple incompatible lock contracts.
  2. **Off switch:** Agree with the recommendation (file `~/.k3dm/remote-test/off` checked at start + key removal as hard off). If the operator wants `make remote-test-off` to abort an in-flight job too, killing labelled containers there is clean because M4 will detect `lost` and rerun locally once.

---

## Files Changed

None (read-only review).
