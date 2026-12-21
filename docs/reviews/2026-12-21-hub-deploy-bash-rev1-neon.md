# Neon review: hub deploy bash fix, rev 1

Reviewer `gemini-4-neon-high`, 2026-12-21, blind, read only. Local file links shortened; text unchanged.

**Verdict: NOT READY**

Reviewed `docs/bugs/2026-12-21-hub-deploy-empty-pending-array-unbound-under-bash-3-2.md` (rev 1) read-only against this repository (`m4-air.local`). No files were modified, and neither `bin/k3dm-hub-deploy` nor `make hub-deploy` was executed.

---

### Blocking findings

1. **Blocking — Stage 2 handoff drops back to bash 3.2 (breaks older promoted commits, explicit bash 4+ callers, fd 9 isolation, and B4)**
   - **Proof:** `bin/k3dm-hub-deploy#L182-L187`, `bin/k3dm-hub-deploy#L36-L45`, `scripts/tests/bin/hub_deploy.bats#L217-L220`.
   - Stage 1 re-execs itself into bash >= 4 without updating `PATH`, acquires `run.lock` on fd 9, and then hands off to Stage 2 via `exec env K3DM_HUB_DEPLOY_PREV="$old" "$REPO_ROOT/bin/k3dm-hub-deploy" "$new" [--approval "$approval_id"]`. When `/bin/bash` 3.2 is first on `PATH`, the kernel invokes Stage 2 under `/bin/bash` 3.2 again:
     - Promoting or rolling back to any pre-fix commit that already has `K3DM_HUB_DEPLOY_PREV` passes line 182 and crashes in Stage 2 with `pending[@]: unbound variable` *after* `deploy/hub` has moved.
     - Starting Stage 1 with an explicit bash 4+ binary outside the two fixed paths (and without `K3DM_BASH_BIN`) succeeds through promote, then fails Stage 2 with exit 2.
     - In **B4**, even on `fixture-base`, `BASE_SHA` contains `K3DM_HUB_DEPLOY_PREV`, so Stage 1 (started with bash 4+) hands off to Stage 2 under `/bin/bash` 3.2, which then execs the `K3DM_BASH_BIN` stub and writes the marker—causing B4 to fail under a bash 3.2 `PATH`.
     - Stage 2's candidate probe runs under bash 3.2 while holding locked `run.lock` on fd 9 (without `9>&-`).
   - **Smallest fix:** Invoke Stage 2 with the already-verified interpreter `"$BASH"` at `bin/k3dm-hub-deploy#L186-L187`:
     ```bash
     if [[ -n "$approval_id" ]]; then exec env K3DM_HUB_DEPLOY_PREV="$old" "$BASH" -- "$REPO_ROOT/bin/k3dm-hub-deploy" "$new" --approval "$approval_id"; fi
     exec env K3DM_HUB_DEPLOY_PREV="$old" "$BASH" -- "$REPO_ROOT/bin/k3dm-hub-deploy" "$new"
     ```

2. **Blocking — `hub_deploy.bats` injects its `stage2` trace line between line 1 and line 2 (ahead of the bash-4 guard)**
   - **Proof:** `scripts/tests/bin/hub_deploy.bats#L229-L233` and `M5` at `scripts/tests/bin/hub_deploy.bats#L562-L563`.
   - `setup()` builds `CHANGED_SHA` with `{ sed -n '1p' ...; printf 'printf "stage2 ..." >> "$CALLS"\n'; sed -n '2,$p' ...; }`. With the bash-4 guard placed right after line 1, the injected `stage2` line lands *before* the guard. Any bash 3.2 run of `CHANGED_SHA` (direct stage-2 runs like `M5`, or Stage 1 → Stage 2 without finding 1) executes the `stage2` line twice (once in bash 3.2, once after `exec` in bash 4+) and logs to `$CALLS` even before an exit-2 refusal.
   - *(Note: `Makefile#L1693` and `scripts/lib/foundation/scripts/lib/agent_rigor.sh#L45-L47` also read line 1 of `bin/*`, but only to detect `#!...python`, so they are unaffected.)*
   - **Smallest fix:** Update `scripts/tests/bin/hub_deploy.bats#L231` to insert the `stage2` trace line immediately after `set -euo pipefail` instead of after line 1.

3. **Blocking — `K3DM_BASH_BIN` probe accepts non-bash executables (silent false success), leaks stdin/stderr, and breaks `scripts/k3d-manager` downstream**
   - **Proof:** Spec `Change#L36-L41`; `bin/k3dm-hub-deploy#L29`, `L206-L212#L206-L212`; `Makefile#L27`, `L575#L575`, `L1532#L1532`; `scripts/k3d-manager#L18-L29`; `scripts/tests/bin/hub_deploy.bats#L670`; `bin/install-sudoers.sh#L13-L18`.
   - Four concrete defects with the proposed `K3DM_BASH_BIN` check on a hub-mutating script:
     1. **Silent false success:** `"$candidate" -c '((BASH_VERSINFO[0] >= 4))'` only tests exit code 0. Verified on `m4-air.local`: `/usr/bin/true -c '((BASH_VERSINFO[0] >= 4))'` exits `0`, so `K3DM_BASH_BIN=/usr/bin/true` passes the probe and `exec`s `/usr/bin/true`, exiting `0` silently with no role check, promote, or reconcile.
     2. **Directory / stdin / stderr leaks:** `[[ -x /tmp ]]` is true on bash 3.2 (verified on `m4-air.local`), causing `/tmp -c ...` to print an error to stderr before fallback. Without `</dev/null >/dev/null 2>&1`, a non-bash candidate can also emit stderr/stdout noise or consume piped confirmation input (as in `hub_deploy.bats:670`).
     3. **Downstream infinite loop / relative-path breakage in `scripts/k3d-manager`:** `bin/k3dm-hub-deploy` calls `make appsets-reapply`, `appsets-check`, and `platform-ops`, whose recipes run under `SHELL := /bin/bash` (3.2) and invoke `./scripts/k3d-manager` (after `cd "$$_tmp"` at `Makefile:575,1532`). `scripts/k3d-manager:18-29` `exec`s `$K3DM_BASH_BIN` **without** checking `BASH_VERSINFO[0] >= 4` (only `!= "$BASH"`). If `K3DM_BASH_BIN` holds a rejected old-bash wrapper/symlink (as in B2) and stays exported, `bin/k3dm-hub-deploy` falls through to Homebrew bash and then `scripts/k3d-manager` infinite-loops; if `K3DM_BASH_BIN` is a relative path, it breaks inside `$$_tmp`.
     4. **Policy / attack surface:** Accepting `K3DM_BASH_BIN` executes an arbitrary caller-supplied binary before `k3dm-require-role`, argument validation, and `run.lock` on a script that moves `deploy/hub` and handles `--approval <id>`. (Compare `bin/install-sudoers.sh:13-18`, which omits `K3DM_BASH_BIN`.)
   - **Smallest fix:** Ask the operator whether `K3DM_BASH_BIN` should be supported on `bin/k3dm-hub-deploy` at all (if not, probe only `/opt/homebrew/bin/bash` and `/usr/local/bin/bash`, `unset K3DM_BASH_BIN`, and test re-exec via a patched copy like B3). If `K3DM_BASH_BIN` is kept: require an absolute regular executable file (`[[ "$candidate" == /* && -f "$candidate" && -x "$candidate" ]]`), verify the probe's **stdout** prints a bash major version `>= 4` with `</dev/null 2>/dev/null` (e.g. `_v="$("$candidate" -c 'printf "%s" "${BASH_VERSINFO[0]:-}"' </dev/null 2>/dev/null || true)"; [[ "$_v" =~ ^[0-9]+$ ]] && (( _v >= 4 ))`), and export `K3DM_BASH_BIN="$candidate"` (or `unset K3DM_BASH_BIN` when rejecting an unusable value) before `exec` so `scripts/k3d-manager` cannot loop.

4. **Blocking — `bin/k3dm-hub-promote` still runs under `/bin/bash` 3.2 and crashes on `mapfile`**
   - **Proof:** `bin/k3dm-hub-deploy#L140`, `L152#L152`; `bin/k3dm-hub-promote#L1`, `L534#L534` (and `L341#L341`, `L359#L359`, `L411#L411`); stubbed out in `scripts/tests/bin/hub_deploy.bats#L48`.
   - Because `bin/k3dm-hub-deploy` does not change `PATH`, calling `"$REPO_ROOT/bin/k3dm-hub-promote" promote "$ref"` starts `bin/k3dm-hub-promote` (`#!/usr/bin/env bash`) under `/bin/bash` 3.2. Whenever `deploy/hub` has an uncontained commit (e.g., a CVE image pin), `bin/k3dm-hub-promote:534` runs `mapfile -t uncontained <<< "$uncontained_text"`, which aborts with `mapfile: command not found` (exit 127) instead of listing uncontained commits/carry-over commands and breaks `BREAK_GLASS=1`. `hub_deploy.bats` hides this because it replaces `k3dm-hub-promote` with a stub.
   - *(Checked other child scripts started by `bin/k3dm-hub-deploy`: `bin/k3dm-require-role`, `bin/launchd-reload`, `Makefile` `install-*` / `restart-webhook` recipes are bash 3.2 safe; `bin/k3dm-promote-client` is Python 3; `scripts/k3d-manager` has its own bash-4 re-exec.)*
   - **Smallest fix:** Invoke `"$BASH" "$REPO_ROOT/bin/k3dm-hub-promote"` at `bin/k3dm-hub-deploy#L140` and `L152#L152` (and/or replace the four `mapfile` calls in `bin/k3dm-hub-promote` with `while IFS= read -r` loops in this or a linked bug so `make hub-promote`/`hub-rollback`/`hub-promote-status` also work under `Makefile:27`'s `SHELL := /bin/bash`).

5. **Blocking — Test B3 fails on Linux CI (`ubuntu-24.04`) and omits ref/path requirements**
   - **Proof:** Spec `New tests#L50-L56`; `.github/workflows/ci.yml#L177`, `L204#L204`; `scripts/ci/test_shard.sh#L49`; `scripts/tests/bin/install_sudoers.bats#L19-L21`.
   - B1 and B2 skip when `/bin/bash` is version 4+, but B3 has no skip guard. On Ubuntu 24.04 CI, `/bin/bash` is bash 5.2, so B3 will not enter the `< 4` branch, will run the deploy, exit `0`, write `calls` and `$STATE_DIR`, and fail CI. In addition, B3 does not specify passing a valid ref (without one, pre-fix also exits `2` with no `calls` or state folder!) or placing the modified copy inside `$WORK/bin/` (outside `$WORK/bin/`, `REPO_ROOT` resolution fails before `calls`/`$STATE_DIR` on pre-fix) or asserting that the two fixed paths were actually replaced.
   - **Smallest fix:** Specify that B3 runs `/bin/bash` (skipping when `/bin/bash` is version 4+), places the modified copy in `$WORK/bin/`, asserts both fixed paths were replaced, and passes a valid ref (`fixture-base`).

6. **Blocking — Test B2 cannot fail on pre-fix code (`HB-N2`) and does not prove the loop guard ran**
   - **Proof:** Spec `New tests B2#L53` and `Acceptance HB-N2#L78-L79`.
   - On pre-fix `bin/k3dm-hub-deploy`, `K3DM_BASH_BIN` is never read, so an old stub is never used for the script and the run ends immediately without looping—B2 passes green on pre-fix code, violating the `must_not` red-on-pre-fix contract. Moreover, unless the stub delegates script invocations to `/bin/bash "$@"` and records `-c` probes separately, B2 neither proves a real loop would occur without the version check nor distinguishes "probed and rejected `K3DM_BASH_BIN`" from "ignored `K3DM_BASH_BIN`".
   - **Smallest fix:** Have B2 pass a valid ref (`fixture-base`) with a `K3DM_BASH_BIN` stub that logs `-c` probes, delegates script calls to `/bin/bash "$@"` (with a recursion cap/timeout), and assert: (a) the stub received the `-c` probe, (b) it was not used for the script call, and (c) the script completed via fallback bash 4+ with `status -eq 0` (which is red on pre-fix bash 3.2).

7. **Blocking — Test B4 does not assert successful execution and lacks a positive control on Linux CI**
   - **Proof:** Spec `New tests B4#L57`; `bin/k3dm-hub-deploy#L186-L187`.
   - Beyond breaking under bash 3.2 `PATH` due to Finding 1, B4 only checks that the stub's marker is absent—it does not assert `status -eq 0` (so an immediate error passes for the wrong reason), passes on pre-fix code, and runs without its positive control (B1) on Linux CI where B1 skips.
   - **Smallest fix:** Require B4 to pass a valid ref (`fixture-base`), assert `status -eq 0` alongside marker absence, and note explicitly that B4 is a no-re-exec invariant paired with B1 as its positive control on macOS (bash 3.2).

---

### Small findings

1. **Small — Error message points to `./install.sh`, which is non-executable and Linux `apt-get`-only**
   - **Proof:** `install.sh#L1-L5` (mode `0644`, only runs `sudo apt-get install -y shellcheck bats jq`) vs spec `Change#L39` and `bin/install-sudoers.sh#L15`.
   - **Smallest fix:** Change the message to match `bin/install-sudoers.sh:15`, e.g. `[hub-deploy] ERROR: bash 4.0 or newer is required; install with 'brew install bash'` (adding `or set K3DM_BASH_BIN` only if `K3DM_BASH_BIN` is retained).

2. **Small — `HB-N3` does not run under bash 3.2 in default `bats` / `make test-bin` runs, and B1 omits `--approval` and `K3DM_HUB_DEPLOY_PREV`**
   - **Proof:** `scripts/tests/bin/hub_deploy.bats#L886-L905` invokes `"$WORK/bin/k3dm-hub-deploy"` via `PATH` (bash 5 when Homebrew is first on `PATH`, so `"unrelated child"` never exercises bash 3.2 unless `PATH` is overridden externally); `bin/k3dm-hub-deploy#L18` and `L23#L23` handle `--approval <id>` and `K3DM_HUB_DEPLOY_PREV`.
   - **Smallest fix:** Extend B1 to also check `fixture-changed --approval p123-abcdef12` with `K3DM_HUB_DEPLOY_PREV` set (confirming all 3 args and the env var survive re-exec), and add a `/bin/bash`-invoked `SLEEP_CHILD=1` lock test (or explicitly require running `hub_deploy.bats` with `/bin/bash` first on `PATH` in `HB-E1`).

3. **Small — Missing `--` before `"$0"` in `exec` and minor count inaccuracies in the bug doc**
   - **Proof:** Spec `Change#L37` (`exec "$candidate" "$0" "$@"` omits `--`, per `AGENTS.md` Injection A03); `Cause#L26` omits unguarded array expansions at `bin/k3dm-hub-deploy#L233`, `L246#L246`, and `L302#L302`; `Second defect#L32` counts 67 `9>&-` lines (actual: 66).
   - **Smallest fix:** Use `exec "$candidate" -- "$0" "$@"` (and align B1's stub argument assertion with `--`) and update the counts in the bug doc.

---

### Completion Report

- **Files changed:** None (`git status --short` is empty; read-only review).
- **Commands / probes run (read-only only; `bin/k3dm-hub-deploy` and `make hub-deploy` were NOT run):**
  - `hostname && uname -n`:
    ```text
    m4-air.local
    m4-air.local
    ```
  - Read-only bash 3.2 probes:
    ```text
    GNU bash, version 3.2.57(1)-release (arm64-apple-darwin26)
    true_rc=0
    dir_x_rc=0
    slice_rc=0
    ```
  - `git status --short`: (empty — no changes)
- **Shellcheck:** N/A (no `.sh` files modified).
- **Credentials / secrets:** Confirmed none added or modified (no files changed).
- **Tests:** Confirmed no test was deleted, skipped, or weakened.

