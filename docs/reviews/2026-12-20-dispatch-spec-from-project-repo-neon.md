# Neon review: dispatch spec from the project repository, rev 1 (gemini-4-neon-high, 2026-12-20)

**Verdict: READY WITH FIXES**

The core design (`PROJECT:PATH` prefix, reading the spec from the project's pushed branch into a mode-600 temporary file, keeping bare specs unchanged, and deferring external readers to child 2) is sound, but six blocking defects need to be fixed before dispatch.

---

## Blocking findings

### B1. The `## Rules` bash 3.2 gate fails on base HEAD — including every `dirused` start in T1–T8
- **Evidence:**
  - `k3dm-codex-dispatch`: `version="v${BASH_REMATCH[1]}.${BASH_REMATCH[2]}.$((10#"${BASH_REMATCH[3]}" + 1))"` fails on macOS `/bin/bash` 3.2 (`PATH="/bin:$PATH"`) with `10#"4" + 1: syntax error: invalid arithmetic operator`. Confirmed live by running `PATH="/bin:$PATH" bats --filter 'project P2' scripts/tests/bin/codex_dispatch_project.bats` (P2 and P4 fail). Because `codex_dispatch_project_spec.bats` reuses the `dirused` (`scheme=tag`, tag `v0.0.4`) fixture without `--version`, T1, T2, T5, T6, T7, and T8 will all crash here under `/bin/bash` 3.2.
  - `k3dm-codex-dispatch`: `_dispatch_prune` uses `local -A seen=()` (bash 4+ associative array), which fails under `/bin/bash` 3.2 (`local: -A: invalid option`). Confirmed live by running `PATH="/bin:$PATH" bats --filter 'prune' scripts/tests/bin/codex_dispatch_scope.bats` (2 of 3 fail). So `bats scripts/tests/bin/codex_dispatch*.bats` cannot pass under `/bin/bash` 3.2 as written.
- **Fix:** Add to Change (in `bin/k3dm-codex-dispatch`): remove the quotes inside arithmetic at line 1159 (`$((10#${BASH_REMATCH[3]} + 1))`, safe because `BASH_REMATCH[3]` matched `[0-9]+`). For `_dispatch_prune` at line 2216, either fix dedup without `local -A` (e.g., `sort -u` or a `case` check) or narrow the bash 3.2 rule gate to `codex_dispatch_project_spec.bats` and `codex_dispatch_project.bats` while keeping the full glob on bash 5.

### B2. T6 does not catch Mutant 5 (or deletion of Change 7) — Mutant 5 is equivalent on T6
- **Evidence:** `k3dm-codex-dispatch` (`_dispatch_scope_verdict`). Line 988 (`[[ "$path" == "$spec" || "$path" == memory-bank/* ]]`) is only load-bearing when the spec's `## Files` section *itself* matches the spec path. In T6, `docs/plans/dirused-demo.md` lists only `a.txt` in `## Files`. Under Mutant 5 (comparing against `dirused:docs/plans/dirused-demo.md`), line 988 does not match, but line 991–994 still rejects `docs/plans/dirused-demo.md` as unmatched (`out-of-scope: docs/plans/dirused-demo.md`), so T6 still passes.
- **Fix:** In T6's refusal subcase, use a spec whose `## Files` lists both `a.txt` and `docs/plans/dirused-demo.md` (or `docs/plans/*.md`), mirroring `codex_dispatch_scope.bats`. Then Change 7's stripped self-spec check is the only guard blocking the edit, and Mutant 5 causes `land` to succeed (T6 turns red).

### B3. TOCTOU race when `origin/$target` moves between fetch, mode check, blob read, and `worktree add`
- **Evidence:** `k3dm-codex-dispatch` (`git fetch`), `L1193` (`ls-tree origin/{ref}`), and `L1248-L1249` (`rev-parse origin/$target` and `worktree add ... origin/$target`). Change 2 reads `origin/$target` by mutable ref name across `ls-tree` and `show`, then lines 1248–1249 re-resolve `origin/$target` for `run/base`, `run/spec-base`, and the worktree. If another `fetch`/`start`/`land` updates `refs/remotes/origin/$target` in between, the mode check can inspect commit A while the blob read or worktree uses commit B (allowing a symlink/unapproved spec past the check or making `run/spec-base` disagree with `run/spec.md`).
- **Fix:** Right after `git fetch` at line 1138, resolve `target_sha="$(git -C "$task_repo" rev-parse --verify "refs/remotes/origin/$target^{commit}")"` once. Use `$target_sha` for:
  1. Non-recursive `git -C "$task_repo" ls-tree --full-tree "$target_sha" -- "$spec_rel"` — verifying non-empty output, exact mode `100644`, type `blob`, exact path `$spec_rel`, and capturing `$blob_sha`;
  2. Writing the temp file via `git -C "$task_repo" cat-file blob "$blob_sha"` (reads the exact verified blob);
  3. Comparing the checkout's `hash-object` against `$blob_sha`;
  4. Overlap `ls-tree -r --name-only "$target_sha"`, `worktree add ... "$target_sha"`, `run/base`, and (for colon specs) `run/spec-base`.

### B4. Change 3's `git hash-object` check mishandles symlinks and directories in the project checkout
- **Evidence:** Change 3 states: "If the project checkout has a file at `PATH` (or a link) and its `git hash-object` differs from the blob on `origin/$target`". `git hash-object` follows symlinks:
  - A symlink in the checkout pointing to a file with the same bytes hashes to the **same** blob SHA and is silently accepted.
  - A broken symlink (`-L` true, `-e` false) is skipped if checked with `[[ -e ... ]]`, or crashes with exit 128 under `set -euo pipefail` if passed to `git hash-object`.
  - A directory at `PATH` also causes `git hash-object` to exit 128 instead of exit 2 with the required error message.
- **Fix:** Check `if [[ -e "$task_repo/$spec_rel" || -L "$task_repo/$spec_rel" ]]; then`: if `[[ -L "$task_repo/$spec_rel" || ! -f "$task_repo/$spec_rel" ]]`, immediately fail with exit 2 and `spec in the project checkout differs from origin/$target; commit and push it`; otherwise compare `git -C "$task_repo" hash-object -- "$spec_rel"` with `$blob_sha`.

### B5. Narrow Mutant 2 ("read the project's working file") is not killed by T1–T8, and Change 3's "another branch checked out" path is untested
- **Evidence:** In T1–T8, `dirused` remains on branch `feat` where `$DIRUSED/docs/plans/dirused-demo.md` exists and matches `origin/feat`. If Mutant 2 replaces only the blob read (`cat-file`/`show`) with reading `$task_repo/$spec_rel` while leaving Change 2 and Change 3 intact, T3 cases 9–10 are still refused by Change 3 before reading the file, and T1/T2 read identical bytes — so all of T1–T8 pass. At the same time, Change 3's rule "No file there (another branch is checked out): go on" has no test.
- **Fix:** Add a test (in T1, T2, or a new T9) that checks out another branch in `dirused` (e.g., `main` without `docs/plans/dirused-demo.md`) while `origin/feat` has the spec, and asserts `start` exits 0 and `run/spec.md` matches the `origin/feat` blob. This covers Change 3's branch rule and kills narrow Mutant 2.

### B6. Change 1 check order vs `git fetch`, plus Change 4 / T4 temp-path rewriting, `## Files` error text, and `TMPDIR` / `EXIT`-trap details
- **Evidence:**
  1. **Order of checks:** `k3dm-codex-dispatch` runs `git -C "$task_repo" fetch` (which writes objects and updates `refs/remotes/origin/$target`) *before* `L1164` where `--spec` is currently validated. Also, `L1104` clears `project=""` when `--project k3d-manager` is passed. If the worker validates colon-form `--spec` near line 1164, it violates Change 1's "before any `git` call that writes".
  2. **Temp-path leak in `spec_intent.py`:** `spec_intent.py` prints the path argument it was given (`spec-intent: <tmp>: <gap>` / `cannot read spec: ... '<tmp>'`), and "What NOT to do" forbids editing files outside `bin/k3dm-codex-dispatch`.
  3. **Missing `$spec` in `## Files` error:** `k3dm-codex-dispatch` prints `spec has no backticked path in its ## Files section` with **no** `$spec`. T4 says "a document without an approved intent is refused with the `spec-intent` text, and one without a Files path is refused; the text has `dirused:docs/plans/` and no temporary path", which is contradictory unless line 1178 includes `$spec` (or T4 clarifies that `dirused:docs/plans/` is checked on `spec-intent` only).
  4. **`TMPDIR` and `EXIT` trap:** In `codex_dispatch_project.bats`, `setup()` does not isolate `TMPDIR`, so T4 checking "no temporary file is left in `TMPDIR`" will see unrelated files on macOS and Linux CI unless T4 runs `dispatch` with a dedicated empty `TMPDIR="$BATS_TEST_TMPDIR/tmp"`. And inside `_dispatch_start`, putting a `local tmp_spec` in a `trap ... EXIT` fails with `unbound variable` under `set -u` when `_dispatch_start` returns normally.
- **Fix:**
  - Specify in Change 1 that colon-form validation runs immediately after option/project validation and **before** `if [[ -n "$repo" ]]` (line 1129) / `git fetch` (line 1138).
  - Specify in Change 4: create the temp file via `mktemp "${TMPDIR:-/tmp}/k3dm-spec.XXXXXX"` (portable macOS/Linux, mode 0600), track it in a script-level variable cleared on an `EXIT` trap, rewrite `"$tmp_spec"` to `"$spec"` in `spec_intent_output` for both rc 1 and rc 2 (without `sed` `:` delimiter since `$spec` contains `:`), and explicitly state whether line 1178 appends `: $spec` (no existing test matches exact equality on that line).
  - Specify in T4 that `dispatch` is invoked with an empty scratch `TMPDIR` under `$BATS_TEST_TMPDIR`.

---

## Non-blocking findings

### NB1. Missing or slightly inaccurate entries in "Contract readers" and "Facts"
- **Evidence:**
  - **Missing — overlap check of a later dispatch:** `k3dm-codex-dispatch` reads `run/spec`, `run/spec.md`, `run/spec-sha256`, and `run/spec-base`. On the happy path `run/spec.md` + hash succeeds; on the fallback (`:1209-L1212`), `git(manager, 'show', f'{base}:{spec_name}')` fails closed (`unreadable`) for a project spec.
  - **Missing — `bin/k3dm-codex-land-pending`:** `k3dm-codex-land-pending` and `L82` join `run/spec` onto `$_lp_root` (fails cleanly with `spec not found`; tool is already k3d-manager-only).
  - **Missing — `_dispatch_prior_art_lookup`:** `k3dm-codex-dispatch` reads `run/spec.md` (without checking `run/spec-sha256`, minor inaccuracy in Fact 2), and `L153` (`os.path.normpath(path) == os.path.normpath(spec)`) will not self-exclude a leftover k3d-manager copy at `PATH` in the vector DB because of the `PROJECT:` prefix (advisory only).
  - **Missing — `_dispatch_handoff`:** `k3dm-codex-dispatch` checks `-f "$_dispatch_run_dir/spec"` (existence only; unaffected).
  - **Missing — `scripts/lib/trex_bugs.py`:** `trex_bugs.py` and `L76` call `urgent_bugs.spec_targets` / `fix_states` (returns `None`, consistent with "next child").
  - **Omitted metric in `bin/k3dm-dispatch-metrics`:** `k3dm-dispatch-metrics` emits `k3dm_dispatch_task_spec` only when `SPEC_PATH_RE.fullmatch(spec)` matches, so it is omitted for `PROJECT:PATH` (missing from the table's parenthetical list). Also, `plan_state` (`L3225`) never reads document text; only `bin/k3dm-vectordb-metrics` (`L367`) does.
  - **Fact 2 wording:** `resume` (`k3dm-codex-dispatch`) does not read `run/spec`, `run/spec.md`, or `run/spec-sha256`; `land` also changes (Changes 7 & 8).
  - **`scripts/lib/trex_steps.py` effect:** `trex_steps.py` skips review runs whose brief is `PROJECT:PATH`, and `L112-L133` leaves `plan_path=None`, so `--parent`-linked reviews also do not attach (`plan`, `review`, `approve` are `unknown`; `title` falls back to `slug`).
- **Fix:** Update "Contract readers" and Fact 2 to reflect these exact behaviors.

### NB2. Change 8 (`_dispatch_mark_plan_landed`) ambiguity on bugs, `--review-pending`, and review/verify roles
- **Evidence:** `k3dm-codex-dispatch` returns silently for `review_pending != 0`, non-plan specs (`docs/bugs/*`), and `role` in `{review, verify}` (verified by `codex_dispatch_land.bats`). Change 8 says `_dispatch_mark_plan_landed` prints `land: plan status not updated (spec is in <PROJECT>); set it by hand` "for a project document" without stating whether `PROJECT:docs/bugs/*.md`, `--review-pending`, or `role=review|verify` stay silent.
- **Fix:** State that the `review_pending`, `docs/plans/*.md` (checked on the stripped `PATH`), and `role != review && role != verify` guards still run first, so only landed build plans (`PROJECT:docs/plans/*.md`) print the message.

### NB3. Unspecified error texts for T3 cases 1–6, plus stronger mode/link coverage in T3
- **Evidence:** T3 says "Each case checks its own error text", but Change 1 defines no error messages for cases 1–6 (wrong project, no `--project`, `k3d-manager:`, `../x.md`, `a/b.md`, `README.md`). Also, T3's `origin/feat` symlink case fails `spec_intent.py` even without a mode check (Mutant 6 is caught only by matching the exact error string), and T3 omits an executable (`100755`) file, a folder (`040000`), and a working-tree symlink (Change 3).
- **Fix:** Define the error strings (or required substrings) for Change 1's refusals, and add an executable (`chmod +x`) valid-content spec and a working-tree symlink case to T3 so Change 2's `100644` check and Change 3's link check are proven at the exit-code level too.

### NB4. Explicit worker guard for `run/spec-base` on bare specs with `--project` / `--repo`
- **Evidence:** `k3dm-codex-dispatch` writes `$head` to `run/spec-base` for `[[ -n "$repo" ]]`, asserted by `codex_dispatch_cross_repo.bats`. If a worker replaces `$head` with `$remote` unconditionally, cross-repo and bare-spec project dispatches break.
- **Fix:** Explicitly state in Change 6 that `run/spec-base` is `$target_sha` only for `PROJECT:PATH` specs and stays `$head` for bare specs.

### NB5. Minor worker-guess items (Change 9, portable `stat`, Change 3 other-branch caveat)
- **Evidence:**
  - `CHANGELOG.md` currently starts with `## [1.51.0] - 2026-12-20` (no `## [Unreleased]` or `## [1.52.0]` heading yet); the worker has to guess which heading/subsection to add to.
  - `k3dm-codex-dispatch` has `--spec PATH`; specify exact usage wording (e.g., `--spec PATH|PROJECT:PATH`).
  - If T4 verifies mode 600, `stat -f` (macOS) vs `stat -c` (Linux) breaks cross-platform CI; use Python `os.stat` or `ls -l`.
  - If the project checkout is on another branch (e.g., `main`) that still has an *older* revision of `PATH`, Change 3 will fail closed with "differs from origin/<branch>; commit and push it". That is safe, and worth one sentence in `docs/howto/codex-dispatch.md`.

---

## Summary of review checklist (items 1–6)

1. **Facts:** Fact 1 (`_dispatch_start` lines 1164–1274), Fact 3 (`run/spec` and ledger `spec`), and Fact 4 (`SPEC_PATH_RE` at `bin/k3dm-dispatch-metrics:46`, `BUG_SPEC_RE` at `:45`, `_run_spec_url` at `:1375-1386`, `PLAN` at `scripts/lib/trex_steps.py:9`, `urgent_bugs.spec_targets` at `scripts/lib/urgent_bugs.py:130-147`) all match the repository. Fact 2 has minor inaccuracies (NB1: `resume` doesn't read `spec.md`, `_dispatch_prior_art_lookup` doesn't check `spec-sha256`, and `land` also changes).
2. **Contract readers:** `resume`, `abandon`, `close`, and `prune` do not read `run/spec`, `run/spec-base`, or ledger `spec`. `status` calls `_dispatch_task_spec` + `_dispatch_scope_verdict` in its first loop (`bin/k3dm-codex-dispatch:1495`) and is covered by Change 7. Missing readers/caveats are in NB1 (later overlap check fallback, `k3dm-codex-land-pending`, `_dispatch_prior_art_lookup` self-exclusion, `_dispatch_handoff`, `trex_bugs.py`, `k3dm_dispatch_task_spec`). Shell quoting of `:` is safe in `jq --arg`, `basename` (slashes follow `:`), `[[ == ]]`, and `${spec#*:}` (double-colon paths are rejected by the `PATH` regex); avoid `sed s:...` when rewriting `spec_intent_output`.
3. **Wrong/unpushed/unapproved document:** Three gaps found — TOCTOU on mutable `origin/$target` (B3), `git hash-object` following symlinks / crashing on broken links and dirs (B4), and Change 1 check ordering before `git fetch` (B6). Paths with `..`, leading `-`, newlines (verified `NOMATCH` in both `/bin/bash` 3.2 and bash 5), and subdirectories are all blocked by the Change 1 regex.
4. **k3d-manager / bare-spec project dispatch unchanged?** Yes, provided Change 6 preserves `run/spec-base` = `$head` for bare specs (NB4) and Change 1 only alters `--spec` values containing `:`.
5. **`must_not`, mutants, bash 3.2 & Linux CI:** T6 does not kill Mutant 5 (B2); narrow Mutant 2 is not killed by T1–T8 (B5); T4 needs isolated `TMPDIR` and clear `## Files` text (B6); `/bin/bash` 3.2 fails on base HEAD at lines 1159 and 2216 (B1).
6. **Worker guesses:** Change 1 error texts (NB3), Change 4 temp-path rewrite + `## Files` text + global `EXIT` trap var (B6), Change 6 bare-spec `spec-base` (NB4), Change 8 bugs/`--review-pending`/review roles (NB2), and Change 9 `CHANGELOG.md` heading + usage string (NB5).

---

**Files changed:** none (read-only spec review; working tree clean).
