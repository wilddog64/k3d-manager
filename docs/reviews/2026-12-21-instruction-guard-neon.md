**Verdict: READY WITH FIXES**

### Blocking findings

1. **Broken landed test omitted from `Files` (`scripts/tests/bin/codex_dispatch_cross_repo.bats:128-131`):** Commits `memory-bank/blocked.md`, runs `dispatch land --slug cross-scope --no-test`, and asserts `[[ "$output" == *"task changes are out of scope"* ]]`. Because `_dispatch_land` checks `_dispatch_instruction_files` (`bin/k3dm-codex-dispatch:1575-1591`) before `_dispatch_scope_verdict` (`bin/k3dm-codex-dispatch:1624`), adding `memory-bank/*` makes line 130 fail with `instruction files require --allow-instruction-files`, breaking line 131.
   - **Fix:** Add `scripts/tests/bin/codex_dispatch_cross_repo.bats` to `## Files` and pass `--allow-instruction-files` on line 130 (or test an ordinary out-of-scope file alongside an instruction-file refusal check).

2. **`### Files` heading breaks `dispatch start` (`docs/bugs/2026-12-21-dispatch-land-instruction-guard-misses-memory-bank-and-rules.md:47`):** `_dispatch_spec_files` (`bin/k3dm-codex-dispatch:947`) matches `^## Files[[:space:]]*$` only; `dispatch start` (`bin/k3dm-codex-dispatch:1182`) refuses specs without an H2 `## Files`.
   - **Fix:** Change `### Files` to `## Files`.

3. **`IG-N1` stays green pre-fix without `--allow-out-of-scope` (`docs/bugs/2026-12-21-dispatch-land-instruction-guard-misses-memory-bank-and-rules.md:56-62,84-88`):** `_dispatch_scope_verdict` (`bin/k3dm-codex-dispatch:993`) already refuses `memory-bank/*` even when listed in `## Files`, so a verifier testing `IG-N1` from `## Acceptance` alone without `--allow-out-of-scope` sees `land` exit 2 pre-fix. Likewise `IG-4` and `IG-5` cannot exit 0 against `v9.9.9-demo.md` (`scripts/tests/bin/codex_dispatch_helpers.bash:38-45`) without `--allow-out-of-scope` (plus pushing `origin` and `--superseding` if landing multiple tasks in one `@test`, per `bin/k3dm-codex-dispatch:1609-1623,1654`).
   - **Fix:** State `--allow-out-of-scope` explicitly in `IG-N1`, `IG-N2`, and `IG-1`–`IG-5` (and separate `@test`s or push+`--superseding` in `IG-4`/`IG-5`).

4. **Missing session-start trusted-context script (`scripts/lib/urgent_bugs.py:214-217`):** `.claude/settings.json:45-55` invokes `.claude/hooks/urgent-bugs.sh` on every `SessionStart` (no matcher); `.claude/hooks/urgent-bugs.sh:5` runs `python3 "$project/scripts/lib/urgent_bugs.py"`, which injects `hookSpecificOutput.additionalContext` into every Claude session (importing `scripts/lib/hermes/prior_art.py` at `:32,163`). Guarding `.claude/*` alone leaves this execution and context-injection path open.
   - **Fix:** Add `scripts/lib/urgent_bugs.py` (and `scripts/lib/hermes/prior_art.py`) to `_dispatch_instruction_files`, or record an explicit exclusion.

5. **Rename and non-ASCII under-match (`bin/k3dm-codex-dispatch:1009-1011`):** `git diff --name-only` detects renames by default and prints only the post-image path, so `git mv docs/process/rules.md docs/note.md` (or `memory-bank/activeContext.md`) bypasses the guard without `--allow-instruction-files`. Default `core.quotepath=true` also wraps non-ASCII paths in `"..."`, missing `memory-bank/*`.
   - **Fix:** Use `git -C "$worktree" -c core.quotepath=false diff --no-renames --name-only` at lines 1009–1011.

### Non-blocking findings

- **Shadowed test coverage (`scripts/tests/bin/codex_dispatch_scope.bats:20-24`):** Uses `memory-bank/x.md`, so lines 22 and 24 will exit 2 at `:1576` without exercising out-of-scope (`:1624`) or dirty (`:1592`) checks. Switch to `b.txt`.
- **Committed delete diff quirk (`bin/k3dm-codex-dispatch:1580-1585`):** `ls-files --error-unmatch` fails on a committed `git rm`, falling through to `git diff --no-index` (still exits 2).
- **Doc drift (`.github/copilot-instructions.md:148`):** Enumerates guarded paths verbatim; list in Contract readers or update later.
- **Bash 3.2:** No incompatibilities found.

Changed files: none (read-only review).

