# Neon blind review — /ask rm-guard fix spec rev 1 (2026-12-16)

Dispatch `review-ask-rmguard-neon`, `gemini-4-neon-medium`. Links flattened to plain paths.

### Blind Spec Review — `/ask` rm-guard prelude fix (rev 1)

Reviewed [2026-12-08-ask-claude-every-command-refused-claude-code-shell-prelude.md] (docs/bugs/2026-12-08-ask-claude-every-command-refused-claude-code-shell-prelude.md line 158) against [bin/k3dm-ask-bash] (bin/k3dm-ask-bash line 56), [ask_bash_scope.bats] (scripts/tests/bin/ask_bash_scope.bats line 587), and the four prelude fixtures (`2.1.337`, `2.1.339`, `2.1.347`, `2.1.348`).

---

#### 1. Regex tightness & bash `=~` ERE semantics

- **Design is sound:** Anchored `^...$` under `LC_ALL=C` ([bin/k3dm-ask-bash:9] (bin/k3dm-ask-bash line 9)) with unquoted `$_ask_cc_re` ([bin/k3dm-ask-bash:61] (bin/k3dm-ask-bash line 61)) rejects trailing newlines in both macOS `/bin/bash` 3.2.57 and `bash` 5.3.20, and no shell metacharacters appear in `G`'s character class `/[A-Za-z0-9._/+-]+/\.claude/rm-guard/[0-9a-f]{32}`. Because `G` allows `.` and `/`, degenerate paths like `/a/../b/.claude/rm-guard/<32hex>` or nested `/.claude/rm-guard/` segments match `G` (same as the existing `source` path at [bin/k3dm-ask-bash:57] (bin/k3dm-ask-bash line 57)), which is harmless because the prelude is discarded and never executed. Because the rm-guard block contains no single quote `'`, there is no ambiguity with `eval '(${_ask_cc_q})'`.
- **`should-fix`** — [bug doc:167-172] (docs/bugs/2026-12-08-ask-claude-every-command-refused-claude-code-shell-prelude.md line 167): Call out ERE escaping of the `${...}` and literal metacharacters explicitly. In double-quoted `_ask_cc_re` (as at [bin/k3dm-ask-bash:57] (bin/k3dm-ask-bash line 57)), `"${PATH:+:$PATH}"` and `PATH="/bin:${PATH-}"` require escaping `$`, `{`, `}`, and **`+`** (in `:+:`, an unescaped `+` is an ERE quantifier matching `::`, `:::`, etc. instead of literal `:+:`), plus `\.` in `\.claude`, `\|\|` in `|| :;`, and `\\` in `\builtin`. Recommend defining the rm-guard fragment in single quotes or explicitly noting the ERE escapes, and adding P12 cases for `\.` and `\+` (see #3).
- **`nit`** — [bug doc:173-174] (docs/bugs/2026-12-08-ask-claude-every-command-refused-claude-code-shell-prelude.md line 173): Specify that when the same-directory check fails, the wrapper simply skips `set -- -c "$_ask_cc_inner"` and falls through with the original `"$@"` (which is then refused by the denylist at [bin/k3dm-ask-bash:136] (bin/k3dm-ask-bash line 136), [:171] (bin/k3dm-ask-bash line 171), [:177] (bin/k3dm-ask-bash line 177)), and that when no rm-guard block is present (2.1.337/2.1.339), all `G` capture groups are empty (`"" == ""`) so existing preludes still pass under `set -u` (verified on `/bin/bash` 3.2.57 and `bash` 5.3.20).

---

#### 2. Group-index shift

- **Sound as specified:** Adding static capture groups before `eval '(${_ask_cc_q})'` shifts `BASH_REMATCH[4]` ([bin/k3dm-ask-bash:62] (bin/k3dm-ask-bash line 62)) by a fixed constant regardless of whether the optional `source`, `failglob`, or rm-guard groups matched. Naming the index in one variable ([bug doc:175-176] (docs/bugs/2026-12-08-ask-claude-every-command-refused-claude-code-shell-prelude.md line 175)) and testing both non-rm-guard (P1–P8) and rm-guard (P9, P10, P13) preludes prevents an off-by-one group index (index − 1 yields `G`, index + 1 yields only the last char/escape from `([^']|'\\'')`).
- **`nit`** — [bug doc:175-176] (docs/bugs/2026-12-08-ask-claude-every-command-refused-claude-code-shell-prelude.md line 175): If Q1 accepts 2.1.348, also run a quoted inner command (`echo 'a b'`) through 2.1.348 (in P10 or P13) so both branches are proven to extract the exact inner group.

---

#### 3. Tests P9–P13

- **`blocker`** — [bug doc:195-198] (docs/bugs/2026-12-08-ask-claude-every-command-refused-claude-code-shell-prelude.md line 195) (P11 inner command `echo "$PATH"` is unconditionally refused out-of-scope): [bin/k3dm-ask-bash:276] (bin/k3dm-ask-bash line 276) denies any command matching `\$[a-zA-Z_]` with `_deny_scope`. `echo "$PATH"` matches `\$[a-zA-Z_]` and will exit 1 (`❌ Out of scope`) instead of running! Replace `echo "$PATH"` with `printenv PATH` (as A7 does at [ask_bash_scope.bats:578] (scripts/tests/bin/ask_bash_scope.bats line 578)) and assert `[ "$status" -eq 0 ]` plus a non-empty `PATH` output so a refusal cannot vacuously satisfy "canary absent, printed PATH does not start with the guard dir".
- **`blocker`** — [bug doc:195-198] (docs/bugs/2026-12-08-ask-claude-every-command-refused-claude-code-shell-prelude.md line 195) (P11 positive control vs `ask_bash` version mismatch): P11 builds the **2.1.347** prelude, runs the positive control on the **2.1.348** form so `G/rm` touches the canary, and then runs `ask_bash` on the 2.1.347 prelude. The 2.1.347 block only runs `\builtin test -x` / `\builtin test -r` and never executes `G/rm`, so running `ask_bash` only on 2.1.347 does not prove `ask_bash` prevented `G/rm` from running. When Q1 accepts 2.1.348, P11 must run `ask_bash` on **both** 2.1.347 and 2.1.348 (or at least 2.1.348 for the `rm`-canary + `PATH` check, and 2.1.347 for `PATH`). If Q1 rejects 2.1.348, P11 only has the `PATH` positive control on 2.1.347 (and P10 proves 2.1.348 is refused whole).
- **`should-fix`** — [bug doc:195-198] (docs/bugs/2026-12-08-ask-claude-every-command-refused-claude-code-shell-prelude.md line 195) (P11 `/tmp/claude-6205-cwd` side effect): Running the fixture under plain `/bin/bash -c` writes `/tmp/claude-6205-cwd`. Substitute a per-test `$TEST_CC_CWD` path cleaned up in `teardown` (matching P2 at [ask_bash_scope.bats:614-622] (scripts/tests/bin/ask_bash_scope.bats line 614)).
- **`should-fix`** — [bug doc:199-202] (docs/bugs/2026-12-08-ask-claude-every-command-refused-claude-code-shell-prelude.md line 199) (P12 gaps that let weakened guards survive):
  1. Case (a) ("the three `G` paths differ") should explicitly test **both** `G1 != G2` and `G1 != G3`, and (if Q1 accepts 2.1.348) on **2.1.348** as well — otherwise a bug checking only `G1 == G2`, only `G1 == G3`, or only the 2.1.347 branch's `G2` capture group slips through.
  2. Case (d) (`export PATH=/tmp/evil"${PATH:+:$PATH}"`) changes only the third `G`, so it is already rejected by the same-directory check even if the regex for `G` were loosened. Replace all three `G` occurrences with `/tmp/evil` so (d) independently tests the `/.claude/rm-guard/<32hex>` path constraint.
  3. Add cases for ERE-metacharacter escaping: `/Users/cliang/Xclaude/rm-guard/<32hex>` in all three positions (catches unescaped `.` in `\.claude`), and `"${PATH::$PATH}"` (catches unescaped `+` in `:+:`).
  4. If Q1 accepts 2.1.348, add a 2.1.348-specific tamper case (e.g., `PATH="/tmp:${PATH-}"` or extra arg on `G/rm -f >/dev/null`).
  5. Assert that the logged command (`$3`) contains `builtin` (matching P6 at [ask_bash_scope.bats:669] (scripts/tests/bin/ask_bash_scope.bats line 669)) to confirm whole-prelude refusal.

---

#### 4. Files, Contract readers, What NOT to do, Acceptance, Q1

- **Files** ([bug doc:181-188] (docs/bugs/2026-12-08-ask-claude-every-command-refused-claude-code-shell-prelude.md line 181)): Accurate; both `2.1.347` and `2.1.348` fixtures exist and contain the `echo PROBE_MARK_$((6*7))` marker expected by `cc_prelude_v`. (`nit`: [bin/k3dm-ask-bash] (bin/k3dm-ask-bash line 56) unwrap block spans lines 56–68, not 56–66.)
- **Contract readers** ([bug doc:212-218] (docs/bugs/2026-12-08-ask-claude-every-command-refused-claude-code-shell-prelude.md line 212)): Verified — `_ask_cc_` appears only in `bin/k3dm-ask-bash:56-66`, and all four named bats suites exist.
- **What NOT to do** ([bug doc:206-210] (docs/bugs/2026-12-08-ask-claude-every-command-refused-claude-code-shell-prelude.md line 206)): Clear and complete.
- **`should-fix`** — **Acceptance & Q1 consistency** ([bug doc:163] (docs/bugs/2026-12-08-ask-claude-every-command-refused-claude-code-shell-prelude.md line 163), [:229-236] (docs/bugs/2026-12-08-ask-claude-every-command-refused-claude-code-shell-prelude.md line 229)): `E1` lists `pre-fix red (P9, P10, P13)`, while `N1` only covers 2.1.347 (`# red on pre-fix: P9, P13`). After Q1 is answered (and before dispatch), resolve the conditional wording across Change 1, P10, P11, P12, `N1`, and `E1` (if 2.1.348 is accepted, add 2.1.348 to `N1` / `N2` and include P11 once `[ "$status" -eq 0 ]` is asserted; if 2.1.348 is rejected, drop `P10` from `E1`'s `pre-fix red` list).

---

**Files changed:** None (read-only review; `git status --short` clean).

**Verdict:** ready after fixes
