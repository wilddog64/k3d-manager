# ask-docs bug count ignores "high pri" without saying so, and ends with "Sources: none" under a list of sources

**Status:** OPEN — captured, not triaged
**Priority:** P3 (proposed; Neon classifies)
**Introduced by:** pre-existing
**Should have been caught by:** review
**Introducing change reviewed:** unknown
**Waiting on:** operator decision — since 2026-12-18
**Branch:** `k3d-manager-v1.51.0`
**Detected by:** operator (Slack, 2026-12-18 about 19:35 PST)
**Prior art:** `docs/bugs/2026-10-27-ask-docs-priority-count-requires-bugs-word.md` — read, same matcher, other wording; `docs/bugs/2026-10-30-ask-docs-bug-count-does-not-link-fixed-docs.md` — read, quotes the same "Sources: none" line and left it. Identifier pass on `Sources: none`; similarity search not run (Keychain locked in this shell)

## What happened

`ask-docs: how many high pri bugs in v1.51.0?` answered "v1.51.0: 43 bug docs — 16 fixed, 27 open", listed P2 and P3 docs,
and ended with "Sources: none".

1. **The filter was dropped without a word.** `_PRIORITY_RE` (`scripts/lib/webhook/bug_count.py:16`) knows only `P0` to `P3`. The
   answer does not say that it counted every priority, so 43 reads as the number of high-priority bugs. The right answer, from
   `scripts/bug-tally.py --ref origin/k3d-manager-v1.51.0 --release v1.51.0 --json --counts-only` on m4 at the same time: P0 none;
   P1 5 (3 fixed, 2 open).
2. **"Sources: none" is false.** The count route calls `_reply(..., [], ...)` (`scripts/lib/webhook/ask_docs.py:254`), and `_reply`
   prints "Sources: none" for an empty list (`:211`), although the answer above it links the documents it counted.

Workaround: ask with the exact priority, "how many P1 bugs in v1.51.0".

## Fix options (for triage)

- Item 2 is already planned: `docs/plans/v1.52.0-bug-count-query-translation.md` (counted-doc sources).
- Item 1 is **not** covered by that plan as written: this question matches the present matcher, and the plan asks the model only when
  the matcher misses. It is the same class as its "P2 and P3" amendment (a wrong answer, not a fall-through). Noted in the plan
  as a case to cover: `match()` returns None when a priority word other than `P0` to `P3` is present.
- Small step before that, without new matcher words: say "Counted all priorities" when none was recognised.
