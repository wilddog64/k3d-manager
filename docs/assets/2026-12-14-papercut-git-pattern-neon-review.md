# Neon review — paper-cut git pattern spec (2026-12-14)

## Verdict: **READY WITH FIXES**

The proposed replacement in [2026-12-14-papercut-git-pattern-flagged-by-codeql.md](../bugs/2026-12-14-papercut-git-pattern-flagged-by-codeql.md) is behaviorally equivalent to `_GIT_SUB` for every input `classify()` can pass, removes the flagged regex cleanly, and has honest intents. One concrete gap in Test 3 requires a small spec edit before dispatch so the worker does not have to guess.

---

## Findings

### SHOULD

1. **Test 3 references "both CodeQL example shapes", but only one shape is given in the spec.**
   - **Evidence:** [2026-12-14-papercut-git-pattern-flagged-by-codeql.md](../bugs/2026-12-14-papercut-git-pattern-flagged-by-codeql.md) (rev 1, L25) lists only one CodeQL example (`\t-C` followed by many `\tx22!\t-C`), whereas [lines 63-65](../bugs/2026-12-14-papercut-git-pattern-flagged-by-codeql.md) (rev 1, L63-L65) require `test_classify_crafted_long_input_is_fast` to test "both CodeQL example shapes repeated to 4,096 characters, with `git` in front". Because a dispatched worker has no GitHub API access, it cannot look up alert 45 and would have to guess the second shape.
   - **Concrete fix:** Paste the exact second CodeQL example shape (from alert 45) into `## Symptom` or inline both exact Python string expressions in Test 3 (`## Tests`).

### NIT

2. **Reuse `SUBS["git"]` and name the `None` return value explicitly.**
   - **Evidence:** [2026-12-14-papercut-git-pattern-flagged-by-codeql.md](../bugs/2026-12-14-papercut-git-pattern-flagged-by-codeql.md) (rev 1, L43) lists the 7 subcommands inline and says "otherwise return nothing", while [papercut.py](../../scripts/lib/papercut.py#L13) already defines `SUBS["git"] = ("commit", "push", "merge", "rebase", "pull", "am", "cherry-pick")`.
   - **Concrete fix:** Note in `## Change` that the helper checks `words[i] in SUBS["git"]` (avoiding a duplicate list) and returns `None` on no match.

---

## What Was Checked and Found Fine

1. **Buildability from the spec alone:** Aside from the missing second CodeQL example shape in Test 3, the change, file scope, constraints (`What NOT to do`), and acceptance criteria are unambiguous and self-contained.
2. **Exact equivalence to `_GIT_SUB` for every `rest` from `_WATCH`:**
   - **Whitespace kinds:** Verified in Python across all Unicode code points (`0x0..0x10FFFF`): `re.match(r"^\s$", ch)` and `str.split()` match the exact same character set (`0` differences).
   - **Leading whitespace:** `_WATCH` in [papercut.py](../../scripts/lib/papercut.py#L42) requires `(?=\s|$)` immediately before `([^;&|\n]*)`, so `rest` is always either `""` or starts with whitespace.
   - **Edge cases:** Verified empty/whitespace-only input, odd option counts (`git -C`, `git -C /p`, `git -C commit`, `git -C -C -C commit`), `-C`/`-c` as an option value (`git -C -C commit` → `("git", "commit")`), and trailing delimiters like `)` (`git -C /p commit)` → `None`). Exhaustive differential test over all token combinations of length `0..4` from `["-C", "-c", "-Cx", "commit", "push", "status", "x", "commit)", "a=b"]` and separators `[" ", "\t", "  ", "\v", "\f", "\r", "\u00a0"]` produced `0` differences.
3. **`PG-N1` pre-fix red & Test 1 expectations:**
   - The literal string `(?:\s+-[Cc]\s+\S+)*` is present on [papercut.py](../../scripts/lib/papercut.py#L43), so `test_git_pattern_has_no_nested_repeat` fails on today's code.
   - All 8 input/expected pairs in `test_git_options_before_subcommand` ([2026-12-14-papercut-git-pattern-flagged-by-codeql.md](../bugs/2026-12-14-papercut-git-pattern-flagged-by-codeql.md) (rev 1, L57-L60)) match today's `papercut.classify()` output.
4. **Callers and readers (repo-wide `git grep`):**
   - `_GIT_SUB`: only defined at [papercut.py](../../scripts/lib/papercut.py#L43) and used at [papercut.py](../../scripts/lib/papercut.py#L54). No other code file references it.
   - `papercut.classify`: only called at [k3dm-papercut-hook](../../bin/k3dm-papercut-hook#L43) and in [test_papercut.py](../../scripts/tests/bin/test_papercut.py#L52-L91).
5. **CodeQL / static analysis risk:** The replacement helper uses no regexes, no new imports (preserving Python 3.9 AST and forbidden-import checks in [test_papercut.py](../../scripts/tests/bin/test_papercut.py#L424-L448)), and a strictly bounded `while` loop (`i += 2` while `i + 1 < len(words)`). `re` remains used elsewhere in `papercut.py`. No `py/redos` or other CodeQL query is triggered by the new helper.
6. **Intents (`PG-E1`, `PG-E2`):** Both are honest. `PG-E1` accurately scopes its claim to tested commands and the removal of the flagged pattern text; `PG-E2` accurately specifies checking that GitHub CodeQL turns green and alerts 44 and 45 transition to `fixed`, not `dismissed`.

---

## Baseline Test Output (Read-Only)

Command: `python3 -m pytest -q scripts/tests/bin/test_papercut.py scripts/tests/bin/test_papercut_hook.py`
```text
...............                                                          [100%]
15 passed in 2.99s
```

## Files Changed

None (read-only review; `git status --short` is clean).

