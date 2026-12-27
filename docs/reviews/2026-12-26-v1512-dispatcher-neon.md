# Blind review by Neon: v1.51.2 spec for the dispatcher, rev 1

Reviewer: `gemini-4-neon-medium`, read only, 2026-12-26, at `a48f6a3f`. Links are written as paths; the text is unchanged.

1. **blocking** — `bin/k3dm-codex-dispatch:L2292-L2295` / `docs/plans/v1.51.2-batch-4b-5-dispatcher.md:L30`: `_dispatch_prune` uses `local -A seen=()` (bash 4+ associative array) and expands `"${candidates[@]}"` under `set -u` (`:2293`), both of which fail on macOS `/bin/bash` (3.2.57). The spec requires `DP-E1` and `What NOT to do` (`:85`, `:92`) to pass in both bash 3.2 and bash 5, so every `prune` test will fail in bash 3.2 unless `_dispatch_prune` is fixed.
   **Fix:** Add to Change 2 that `_dispatch_prune` must replace `local -A seen=()` with bash 3.2-compatible deduplication (e.g., a newline-delimited string check) and guard `"${candidates[@]}"` when empty (`((${#candidates[@]} == 0)) || for arg in "${candidates[@]}"; do`).

2. **blocking** — `docs/plans/v1.51.2-batch-4b-5-dispatcher.md:L74-L81`: Four of the eight `must_not` items are already green on HEAD, which conflicts with the `AGENTS.md` rule that each `must_not` test must be shown red on the pre-fix code:
   - `prune removes a task with commits that are not in the archive tag, with uncommitted changes, or without any ref` — on HEAD, `prune` keeps all tasks when `origin/<branch>` is gone (`no release branch`).
   - `a file in a neighbour folder with the same beginning (dir2/ for the row dir/), or any file for the rows "/" and "./", is in scope` — on HEAD, `case "$path" in $pattern)` (`:998-1000`) matches no files for `dir/`, `/`, or `./`.
   - `a row with * and / at the end matches more than its own text` — on HEAD, `case "ab/x" in a*/)` does not match because no git path ends with `/`.
   - `a commit that the agy agent makes in its own round, first or later, goes unnoticed` — on HEAD, `HEAD != $(<"$run/base")` (`:454`) already flags commits in every round.
   **Fix:** Mark those four explicitly as post-fix safety invariants (verified red against a naive implementation or mutant rather than HEAD) so the worker does not stall trying to make them fail on HEAD.

3. **should fix** — `docs/plans/v1.51.2-batch-4b-5-dispatcher.md:L38-L40`, `docs/plans/v1.51.2-batch-4b-5-dispatcher.md:L79`, `bin/k3dm-codex-dispatch:L1755-L1757`, `bin/k3dm-codex-dispatch:L1779`: Change 6 leaves three details ambiguous:
   - **Order with `$lock_bin` and `$validation`:** Existing tests `D1` and `D2` (`scripts/tests/bin/codex_dispatch_land.bats:L517-L574`) require lock stderr to stay out of `$validation` and lock timeout (rc 75) to avoid creating `$validation`. Wrapping `tripwire.sh` outside `$lock_bin` breaks that or drops `[tripwire]` messages from `$validation`.
   - **`-f` vs `-x`:** "If the task has `scripts/tests/tripwire.sh`" does not state whether to test `-x` (like `fast_gate.sh` at `:1775`) or `-f` and invoke via `bash`.
   - **Fast gate coverage in `## Acceptance`:** Change 6 requires `KUBECONFIG=/dev/null` on both `--test` and the fast gate (`:1779`), but `## Acceptance` (`:79`) only checks `--test`.
   **Fix:** State that `env KUBECONFIG=/dev/null` is set after `$_dispatch_clean_env --`, `tripwire.sh` wraps `bash -c "$test_cmd"` *inside* `$lock_bin` after `exec >"$2" 2>&1` (and directly after `env KUBECONFIG=/dev/null` when unlocked), specify `-f` with `bash "$task/scripts/tests/tripwire.sh"` (or `-x`), and add the fast-gate `KUBECONFIG=/dev/null` check to `## Acceptance`.

4. **should fix** — `docs/plans/v1.51.2-batch-4b-5-dispatcher.md:L29-L33`, `bin/k3dm-codex-dispatch:L1259-L1267`: Change 1 defines a bash helper and Change 3 applies it to `start`, but the open-task check in `start` runs inside an inline `python3` heredoc (`PYOVERLAP`, `:1224-1267`), which cannot call a bash function directly. In addition, `:1261-1262` (`old_ref` / `git ls-tree`) is outside the `try`/`except` block at `:1244-1258`, so an unreadable ref or missing `old_repo` raises an unhandled traceback and triggers the generic `could not inspect open dispatch specs` error (`:1267`) without naming the task.
   **Fix:** Specify that `PYOVERLAP` resolves `old_tracked` in Python using the same order (`refs/remotes/origin/<old_ref>`, `refs/tags/archive/<old_ref>`, then `$run/base`) inside a `try`/`except` that emits `{"unreadable": "<version>/<slug>"}` when none can be read.

5. **should fix** — `docs/plans/v1.51.2-batch-4b-5-dispatcher.md:L33`, `bin/k3dm-codex-dispatch:L1540`: Change 3 says "`status SLUG` uses the helper and prints no git error", but does not specify what `:1540` (`git -C "$task" log --oneline "origin/$task_target..HEAD" || true`) should do when the helper returns 1 (neither `origin/<target>` nor `archive/<target>` exists). Interpolating an empty ref into `"$ref..HEAD"` would fail or produce unintended output.
   **Fix:** Specify that when the helper succeeds, `status` runs `git -C "$task" log --oneline "$ref..HEAD" || true`; when it returns 1, `status` either skips `git log` or falls back to `$run/base` if present.

6. **minor** — `docs/plans/v1.51.2-batch-4b-5-dispatcher.md:L34-L35`, `bin/k3dm-codex-dispatch:L1127`: Change 4 refuses a `review-*` spec "without `--role`" and notes "`--role verify` stays allowed", which leaves `--role build` ambiguous (at `:1127`, `build` is a valid `--role` and still counts as a build task in `dispatch_overlap.py:85`).
   **Fix:** Clarify whether `--role build` on a `review-*` spec is also refused (allowing only `review` and `verify`) or stays allowed.

7. **minor** — `docs/plans/v1.51.2-batch-4b-5-dispatcher.md:L62`: `Contract readers` for `$run/base` omits `start`'s overlap check, which already reads `run/'base'` at `bin/k3dm-codex-dispatch:L1249` and will also read it at `:1262` under Change 3.
   **Fix:** Add `start` (`:1249`, `:1262`) to the `$run/base` readers line.

VERDICT: READY WITH FIXES
