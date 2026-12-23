# Neon review: v1.51.1 batch 4a rev 1 (spec), 2026-12-23

Links removed; text is otherwise verbatim.

Reviewed read-only against `k3d-manager-v1.51.1` at `a23685f1` on `m4-air.local`.

## Findings

### F1 — Blocking: Project task in the current release folder contradicts `## Facts`, emits `state: exited successfully`, and can be accepted by `k3dm-codex-land-pending`
- **Section:** `## Facts` (`docs/plans/v1.51.1-batch-4a-dispatch-status-every-version.md:24-25`), `## Change` items 3–4 (`:39-46`), `## Contract readers` (`:76`), `## What NOT to do` (`:118`)
- **Code:** bin/k3dm-codex-dispatch, bin/k3dm-codex-dispatch, bin/k3dm-codex-land-pending
- **Issue:**
  1. `## Facts` says Loop 1 lists "k3d-manager tasks of one version", but Loop 1 (`bin/k3dm-codex-dispatch:1506-1541`) does **not** filter out project tasks (line 1538 explicitly prints `project: $(<"$run/project")`).
  2. Under Change 3 + 4 as written (Loop 1 unfiltered on `${rel#k3d-manager-}`, Loop 2 skipping `${rel#k3d-manager-}`), a project task placed in the current release folder (e.g. `start --project dirused --version v1.51.1 --spec docs/plans/... --branch feat`) runs through Loop 1 and `_dispatch_task_state`, printing `state: exited successfully` instead of `state: exited (0)`.
  3. Because `bin/k3dm-codex-land-pending:68-80` checks `$_lp_worktree_root/$version/$slug`, `$run/spec`, and `grep -qx 'state: exited successfully'`, it will accept that project task in the current release folder, commit the project worktree, land it into the project repo via `_dispatch_resolve_version`, and then record k3d-manager's HEAD SHA in the spec and `memory-bank/progress.md` and push `k3d-manager-v1.51.1`.
  4. Conversely, if an implementer reads `## Facts` literally and filters Loop 1 to k3d-manager tasks while keeping Loop 2 skipping `${rel#k3d-manager-}`, any project task in the current release folder becomes **hidden**; if Loop 1 stays unfiltered and Loop 2 stops skipping the current release, it is **listed twice**.
- **Way to show it:** In a scratch git repo on `k3d-manager-v1.44.2`, create `$K3DM_WORKTREE_ROOT/v1.44.2/same-proj{,.run}` with `project=dirused` and `exit=0`, then run `bin/k3dm-codex-dispatch status same-proj`. Output contains both `state: exited successfully` and `project: dirused`.
- **Fix:** Correct `## Facts` and specify that Loop 1 handles only k3d-manager tasks in `${rel#k3d-manager-}` (no non-empty `project` file, or `k3d-manager` in it), while Loop 2 lists project tasks across **every** `v*` folder (including `${rel#k3d-manager-}`) and live k3d-manager tasks only in `version != ${rel#k3d-manager-}`.

### F2 — Blocking: Change 4 hides `starting` tasks in other version folders and leaves a TOCTOU path for `state: exited successfully` in Loop 2
- **Section:** `## Change` item 4 (`docs/plans/v1.51.1-batch-4a-dispatch-status-every-version.md:41-46`), `## Acceptance` (`B4-M1`, `B4-N1`, `B4-N2`)
- **Code:** bin/k3dm-codex-dispatch, bin/k3dm-codex-dispatch, bin/k3dm-orbstack-upgrade, bin/k3dm-codex-land-pending
- **Issue:**
  1. Change 4 bullet 2 lists a non-current-release task without a `project` file (both k3d-manager tasks in `v1.52.0` and `--repo` cross-repo tasks dispatched without `--project`) only when `_dispatch_worker_matches_start` succeeds. `_dispatch_worker_matches_start` requires `-s "$run/start"` (`:323`), so a `starting` task (`$run/pid` alive, `$run/start` not yet written, `:1524-1525`) in `v1.52.0` is **hidden** from `status` and missed by `bin/k3dm-orbstack-upgrade:52` (which explicitly checks `^state: (running|starting|stalled)`).
  2. Change 4 bullet 2 does not state how `state:` is obtained. In both bullets, if Loop 2 checks `[[ ! -f "$run/exit" && ! -f "$run/landed" ]]` and then calls `state="$(_dispatch_task_state "$task" "$run")"`, a worker writing `$run/exit` with `0` between those two steps causes `_dispatch_task_state` to print `exited successfully`. For a matching slug in `v0.0.5` or `v1.52.0` while `v1.51.1/$slug` exited nonzero, `bin/k3dm-codex-land-pending:79` (`grep -qx 'state: exited successfully'`) would accept the failing `v1.51.1` task.
- **Way to show it:**
  - Create `$K3DM_WORKTREE_ROOT/v1.52.0/w{,.run}` with `$run/pid` set to a live `sleep` PID and no `$run/start`. On `k3d-manager-v1.51.1`, `_dispatch_worker_matches_start` returns 1, so `status` omits `w` and `bin/k3dm-orbstack-upgrade` does not see `state: starting`.
  - In a mock/race where `$run/exit` (`0`) appears between Loop 2's `! -f "$run/exit"` guard and `_dispatch_task_state`, Loop 2 emits `state: exited successfully`.
- **Fix:** State explicitly that Loop 2 computes `state` once with `_dispatch_task_state` (after cheap `! -f "$run/exit" && ! -f "$run/landed"` for non-project tasks) and never emits `exited successfully` from Loop 2: for other-version k3d-manager tasks, emit only when `state` is `running`, `stalled *`, or `starting`; for project tasks, map any `exited*` returned by the helper back to `exited (<rc>)` (or never let the project branch emit `exited successfully`).

### F3 — Blocking: T3 is false-green on the current code as specified
- **Section:** `## Tests` T3 (`docs/plans/v1.51.1-batch-4a-dispatch-status-every-version.md:97-98`), line `151` ("Red on the present code: T1, T2, T3, T5, T6")
- **Code:** scripts/tests/bin/codex_dispatch_project.bats, bin/k3dm-codex-dispatch
- **Issue:** `codex_dispatch_project.bats` `setup()` does **not** create `$K3DM_WORKTREE_ROOT/v1.44.2`. If T3 creates only `$K3DM_WORKTREE_ROOT/v0.0.5/<slug>` as written, `_dispatch_latest_version_dir` selects `v0.0.5` on the current code, so Loop 1 runs on `v0.0.5` and **already** prints `state: running` (live) and `state: terminated unexpectedly` (dead), while Loop 2 prints `state: unknown` and (with `exit` 0) `state: exited (0)`. Substring assertions for those three states will pass on the pre-fix code.
- **Way to show it:** In a scratch fixture on `k3d-manager-v1.44.2` with only `v0.0.5/p` (`project=dirused`, live PID in `start`, no `v1.44.2/`), `bin/k3dm-codex-dispatch status` prints `state: running` (Loop 1) followed by `state: unknown` (Loop 2). Creating `v1.44.2/` makes it print only `state: unknown`.
- **Fix:** Require T3 to create `$K3DM_WORKTREE_ROOT/v1.44.2` (so `v0.0.5` is not the highest folder on the current code) and assert that `task:` appears once and `state: unknown` does not appear.

### F4 — Blocking: `B4-N2` has no red pre-fix test for its "same name land" clause, no `status` test for an *old* release folder, and no test for an absent current-release folder
- **Section:** `## Tests` T2, T4 (`docs/plans/v1.51.1-batch-4a-dispatch-status-every-version.md:94-101`), `## Acceptance` (`B4-N2`, `:133-134`), line `151`
- **Code:** bin/k3dm-codex-dispatch, bin/k3dm-codex-land-pending
- **Issue:**
  1. `B4-N2` says: "A finished task of an old release fills the status list, or lets another task with the same name land." T4 only tests a project task in `v0.0.5` (`exit` `0`) against a current-release task (`exit` `1`), which already passes on the current code (spec line 151 notes T4 is an invariant).
  2. By contrast, having `same` with `exit` `1` in the current release (`v1.44.2`) and `same` with `exit` `0` in a higher release folder (`v1.52.0`) **is red on the current code** (`status same` prints `state: exited successfully` from `v1.52.0/same`, which causes `land-pending` to accept the failing `v1.44.2/same`) and turns green with the fix — yet neither T2 nor T4 tests it.
  3. Neither T2 nor T4 places a finished k3d-manager task in an **older** release folder (e.g. `v1.0.0`) and checks `status` omits it (T2 puts `done` only in `v10.0.0`; T1 checks `stalled`, not `status`). Also, in T2, if `done` lacks a live `start`, a mutant that omits `! -f "$run/exit"` while keeping `_dispatch_worker_matches_start` would not fail T2.
  4. Change 3 ("If the folder does not exist, the loop prints nothing and the second loop still runs") has no test in T1–T6; an early `[[ -d "$version_dir" ]] || return 0` would pass all six tests while hiding every task when a new release branch is cut before its first dispatch.
- **Way to show it:** In a scratch repo on `k3d-manager-v1.44.2` with `v1.44.2/same` (`exit=1`) and `v1.52.0/same` (`exit=0`), `bin/k3dm-codex-dispatch status same` outputs `state: exited successfully` on the current code.
- **Fix:** Add to T2 an old-release finished task (`v1.0.0/old-done` with `exit` `0`, and give `v10.0.0/done` a live `start` + `exit` `0`), extend T4 with `v1.52.0/same` (`exit` `0`) plus a current-release project task (`exit` `0`, red pre-fix and after F1 fix), and add a test (or sub-check in T2/T3) where the current release folder does not exist yet while another `v*` folder has a live task.

### F5 — Minor: Undefined precedence in Loop 2 when both `landed` and `exit` exist (or `violation` + `exit`) on a project task
- **Section:** `## Change` item 4 bullet 1 (`docs/plans/v1.51.1-batch-4a-dispatch-status-every-version.md:42-43`)
- **Code:** bin/k3dm-codex-dispatch, bin/k3dm-codex-dispatch
- **Issue:** In Loop 1 (`:1509-1514`), `landed` takes precedence over `exit`, and `violation` overrides `exit`. In existing Loop 2 (`:1554-1555`), `[[ ! -f "$run/exit" ]] || state="exited ($exit_code)"` runs *after* `landed`, overwriting `landed` when both exist, and ignores `$run/violation`. Change 4 bullet 1 ("With `exit` or `landed` its state words stay as today (`exited (0)`, `landed`)") does not state whether `landed` should win over `exit` (matching `_dispatch_task_state`) or keep line 1554–1555's inverted order.
- **Way to show it:** Create `v0.0.5/p{,.run}` with `project=dirused`, `landed`, and `exit=0`; existing Loop 2 prints `state: exited (0)` while Loop 1 prints `state: landed`.
- **Fix:** Specify `if [[ -f "$run/landed" ]]; then state=landed; elif [[ -f "$run/exit" ]]; then ...` (and optionally check `violation`, which cannot match `exited successfully`).

---

## Direct Answers to the Review Questions

1. **Facts (`file:line`) and Contract readers:**
   - Verified true: `bin/k3dm-codex-dispatch:1474` (`_dispatch_latest_version_dir`), callers `:1482` (`_dispatch_stalled`) and `:1503` (`_dispatch_status`); `bin/k3dm-dispatch-stall-watch:85,87,103`; `bin/k3dm-orbstack-upgrade:51-52`; `bin/k3dm-codex-land-pending:78-79`; `Makefile:618`; `bin/k3dm-trex-source:88`, `scripts/lib/urgent_bugs.py:198`, `.claude/hooks/handoff-on-clear.sh:41`.
   - **Inaccurate fact:** `## Facts:24-25` states Loop 1 is "k3d-manager tasks of one version", whereas `bin/k3dm-codex-dispatch:1506-1541` lists all tasks in that version folder, including project tasks (`:1538`). See **F1**.
   - **Missing contract readers:** None found across `bin/`, `scripts/`, `Makefile`, `.claude/`, `.github/`. No program calls `open --count`.
2. **Release `v1.51.1` with folder `v1.52.0` — hidden or duplicated tasks:**
   - **Project task in `v1.51.1` (current release folder):** Listed once by Loop 1 under literal Change 3+4, **not** twice and **not** hidden, but misclassified as `state: exited successfully` on `exit` `0` (see **F1**). If an implementer filters Loop 1 per `## Facts` without updating Loop 2's skip of `${rel#k3d-manager-}`, it is **hidden**; if Loop 2 drops the skip while Loop 1 stays unfiltered, it is **listed twice**.
   - **Run folder without a `project` file in `v1.52.0` (k3d-manager or `--repo` cross-repo without `--project`):**
     - `starting` (`$run/pid` alive, no `$run/start` yet): **hidden** from `status` (and `orbstack-upgrade`) because `_dispatch_worker_matches_start` requires `-s "$run/start"` (see **F2**).
     - `terminated unexpectedly` (dead PID in `$run/start`, no `exit`/`landed`): **hidden** from `status` even though open/unfinished (acceptable only if the spec explicitly accepts hiding crashed tasks of other releases).
     - `exited` / `VIOLATION` / `landed`: intentionally hidden from `status` to avoid listing old finished tasks.
     - `running` / `stalled`: listed once in Loop 2 with `version: v1.52.0`.
3. **Can `bin/k3dm-codex-land-pending` accept the wrong task after the change?**
   - **Yes**, via two paths: (a) deterministically for a project task placed in the current release folder (`v1.51.1`) with `exit` `0` and a k3d-manager spec path (see **F1**); (b) via a TOCTOU race in Loop 2 when a same-slug task in `v0.0.5` or `v1.52.0` writes `exit` `0` between Loop 2's `! -f "$run/exit"` check and `_dispatch_task_state` (see **F2**).
4. **Order of checks in `_dispatch_task_state` and bash 3.2 + `set -euo pipefail`:**
   - For Loop 1, moving lines `1509-1528` into `_dispatch_task_state TASK RUN` preserves the exact check order (`landed` → `exit` (`violation` → `0` → nonzero) → `_dispatch_worker_matches_start` (`stalled` → `running`) → `-s "$run/start"` → `-f "$run/pid" && kill -0` → `unknown`).
   - Tested under both `/bin/bash` (3.2.57) and `bash` (5.3.20) with `set -euo pipefail`: `if`/`elif` suppresses `set -e` inside `_dispatch_worker_matches_start` (including `pipefail` in `_dispatch_process_start`) and `_dispatch_stall_probe`, empty/bad/dead `pid` files fall through cleanly to `unknown`, empty `exit` files work, and missing version-folder globs do not abort. One implementation pitfall to keep as today (`:1516`): declare `local stall_values` before `if stall_values="$(_dispatch_stall_probe ...)"` (combining `local` with assignment masks exit status 1 and turns every live task into `stalled`).
   - For Loop 2 (project tasks), existing lines `1554-1555` check `landed` before `exit` without `elif`, inverting precedence relative to Loop 1 (`:1509-1511`). See **F5**.
5. **Cost of `stalled` over ~1,400 run folders every few minutes:**
   - Acceptable. `scripts/etc/launchd/com.k3d-manager.dispatch-stall-watch.plist.tmpl:11` runs every 300 s. Benchmarked on this M4 over 1,400 `.run` folders (50 `v*` dirs, 20 un-exited dead-pid tasks, 50 `stall-handled-*` markers): ~65–70 ms per `stalled` scan (~135 ms for `--live` + `stalled`) and ~25–28 ms for the `v*/*.run/stall-handled-*` retry glob in both bash 3.2 and bash 5 (~160 ms total per 5-minute tick), because the pure-bash `[[ -d "$run" && ! -f "$run/exit" && ! -f "$run/landed" ]]` and `[[ -d "$task" ]]` guards skip finished folders with zero forks.
6. **Untested `must_not` on current code & unnamed breaking existing tests:**
   - **`must_not` without a red pre-fix test:** `B4-N2`'s "lets another task with the same name land" clause (T4 is an invariant that passes on current code), and T3 is also false-green on current code unless `v1.44.2/` is created in the test fixture. See **F3** and **F4**.
   - **Existing tests that break besides the two named (`E2` and `M6` in `dispatch_stall_state.bats`):** None found. Checked all tests calling `status`, `stalled`, or `open` (`dispatch_stall_state.bats`, `dispatch_stall_watch.bats`, `codex_dispatch_project.bats`, `codex_dispatch.bats`, `codex_dispatch_worker.bats`, `codex_dispatch_scope.bats`, `codex_dispatch_agy.bats`, `codex_dispatch_resume.bats`, `codex_dispatch_land.bats`, `codex_land_pending.bats`, `orbstack_upgrade.bats`, `test_waiting_queue.py`).

## Verdict

**READY WITH FIXES** — fix F1–F4 (and clarify F5) in the spec before dispatching to Luna.

---

**Files changed:** none (read-only review; `git status --short` is clean).
**Gates:** none run (review brief is read-only and has no `## Rules` gates).
