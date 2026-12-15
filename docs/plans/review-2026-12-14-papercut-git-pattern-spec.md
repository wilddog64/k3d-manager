# Review brief — paper-cut git pattern fix for the CodeQL finding (read-only)

**Status:** READY — 2026-12-14 (Claude)
**Reviewer:** Neon (`gemini-4-neon-medium`), blind: do not read any other review output, `memory-bank/`, or anything under `docs/assets/` named `*-review.md`.
**Approval:** operator 2026-12-14: "yes" (to writing the fix spec for the CodeQL finding and sending it to Luna)
**Intent approval words:** "yes" (review run only; the spec's own intents are asked separately)
**Intent approved:** operator, 2026-12-14
**Intent:** An independent reviewer confirms the small fix for the flagged pattern can be built as written and changes no result of the paper-cut classifier.

## What to review

1. Can one worker build it from the spec alone? Name anything that must be guessed.
2. Is the word-based helper exactly equivalent to `_GIT_SUB` for every input `classify()` can pass it (the `rest` group of `_WATCH`)? Look for whitespace kinds, empty input, an odd number of option words, and `-C` as a value.
3. Does `PG-N1` go red on today's code through the named test, and is each listed expected result true today?
4. Callers and readers of `_GIT_SUB` and `classify()`: grep them all.
5. Could the new code still be flagged by CodeQL `py/redos` or another query?
6. Are the intents honest about what each piece of evidence shows?

## Files

- `docs/bugs/2026-12-14-papercut-git-pattern-flagged-by-codeql.md`
- `scripts/lib/papercut.py`
- `scripts/tests/bin/test_papercut.py`
- `scripts/tests/bin/test_papercut_hook.py`
- `bin/k3dm-papercut-hook`

## Rules

Read-only: no file edits, commits, network calls, Keychain, live clusters or hosts. Do not print real secrets.

## Output

A verdict: READY / READY WITH FIXES / NOT READY. Findings as BLOCKING / SHOULD / NIT with file:line evidence and a concrete fix. Say what you checked and found fine.
