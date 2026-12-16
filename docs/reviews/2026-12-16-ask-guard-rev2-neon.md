# Neon blind review — combined /ask guard fix rev 2 (2026-12-16)

Dispatch `review-ask-guard-rev2-neon`, `gemini-4-neon-medium`. Links stripped. Folded by Claude after verifying R1-R8 collision (`ask_bash_scope.bats:775`) and line numbers.

### Review: Combined `/ask` guard fix rev 2 ([v1.51.0-fix-ask-guard-rm-guard-and-quote-escape.md])

#### 1. Part R (exact rebuilt block cut-out, regex unchanged; bash 3.2)
- **Design & security:** Sound. Splitting at the first literal occurrence of `'unsetenv'; } >/dev/null 2>&1 || true && `, capturing `G` via `^\{ \{ \\builtin test -x (/[A-Za-z0-9._/+-]+/\.claude/rm-guard/[0-9a-f]{32})/rm && ` under `LC_ALL=C` ([k3dm-ask-bash]), rebuilding the two exact block strings from `G` and single-quoted literals, stripping at most once via `[[ "$rest" == "$b"* ]]` and `_ask_cc_p="$pre${rest#"$b"}"`, and leaving `"$@"` untouched if `_ask_cc_re` does not match guarantees no altered or repeated block is accepted or silently dropped from the refusal log.
- **Prototype verified under `/bin/bash` 3.2.57 and `bash` 5.3.20:** All four fixtures (`2.1.337`, `2.1.347`, `2.1.348`, `2.1.339-quoted`) match and decode identically in both shells; backslash-dropped (`builtin` for `\builtin`), double-backslash (`\\builtin`), and single-byte (`|| ;;`) tampers are refused in both shells. `shellcheck -S warning` is clean on single-quoted block literals.
- No blockers found in Part R.

#### 2. Interaction between Parts Q and R
- **Clean:** Part R runs before `=~ $_ask_cc_re` and before Part Q's decode, splits on the first occurrence of `'unsetenv'; } >/dev/null 2>&1 || true && ` (always the prelude's own `unsetenv` group), and neither `G` nor the two block literals contain `'`. `_ask_cc_re` capture group numbering is unchanged (`BASH_REMATCH[4]` remains the inner command). Existing callers of `cc_prelude` in [ask_bash_scope.bats] have no conflict (`P4` is the only one with single quotes and intentionally exercises `'"'"'`).

#### 3. Tests Q1–Q3, R1–R6
- **should-fix** — [v1.51.0-fix-ask-guard-rm-guard-and-quote-escape.md:80,86,93-115,147,166,179]: **Test ID collision with existing `R1`–`R8`.** [ask_bash_scope.bats:775-866] already defines `@test "R1: ..."` through `@test "R8: ..."` (raw seal-status path tests). Reusing `R1`–`R6` in the same file makes `bats --filter '^R[1-6]:'` / `--filter R1:` collide during pre-fix red checks and mutant runs (`E1`). Rename the new rm-guard tests to a distinct prefix (e.g., `RM1`–`RM6` or `RG1`–`RG6`).
- **should-fix** — [v1.51.0-fix-ask-guard-rm-guard-and-quote-escape.md:110]: **`R6(e)` produces a bash syntax error (`checkhash;;`) and `R6` has no positive control for its canary tamper.** Because the 2.1.347 fixture already ends that command with `checkhash;`, inserting `; touch $TEST_REPO/canary` after `checkhash;` yields `checkhash;; touch ...`. Change `(e)` to insert ` touch $TEST_REPO/canary;` after `checkhash;` (or `; touch $TEST_REPO/canary` before `;`). For `(f)` (`|| touch $TEST_REPO/canary;` in place of `|| :;`), add a positive control (`run /bin/bash -c "$p"` with `TEST_CC_CWD` rewrite, as in `Q3` and `R5`) proving `$TEST_REPO/canary` is created when unguarded.
- **nit** — [v1.51.0-fix-ask-guard-rm-guard-and-quote-escape.md:108-115]: Consider adding a `R6` case that drops a backslash (`builtin` for `\builtin` inside the block) to directly guard bash 3.2 literal matching of `\` in `"$b"`.
- **nit** — [v1.51.0-fix-ask-guard-rm-guard-and-quote-escape.md:37]: Proven fact 3 says "all 15 tampered forms listed under test R6", while lines 108–115 now list 22 cases (`a1`–`a6`, `b`–`q`).

#### 4. Files, Contract readers, What NOT to Do, Acceptance, Rules/gates
- **Acceptance & `must_not`:** `N1` (`R1`–`R4`), `N2` (`Q1`, `P4`), and `N3` (`Q2`) are all genuinely red on pre-fix [k3dm-ask-bash]; `Files`, `What NOT to Do`, and `Rules` gates are complete and consistent.
- **nit** — [v1.51.0-fix-ask-guard-rm-guard-and-quote-escape.md:179]: Mutant `(r1)` (`strip any rest matching ^\{ \{ .*\} 2>/dev/null \|\| :; \} && `) lists `(R6 e,f,g,k red)`, but `R6(f)` replaces `|| :;` with `|| touch $TEST_REPO/canary;` so `(r1)` still refuses `R6(f)`. Drop `f` from `(r1)`'s parenthetical (or widen `(r1)` to `^\{ \{ .*\} && `).
- **nit** — [v1.51.0-fix-ask-guard-rm-guard-and-quote-escape.md:120-122]: Stale line numbers in `Contract readers` — `agent.py:729,1008` are now [agent.py:789] and [agent.py:1069-1082], and `bin/k3dm-webhook:3465-3470` is now [k3dm-webhook:3608-3614].

**Files changed:** none (read-only review; `git status --short` clean).

ready after fixes
