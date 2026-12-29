# ask-docs bug count ignores "high pri" without saying so, and ends with "Sources: none" under a list of sources

**Status:** LIVE-VERIFIED 2026-12-29 — part A `10e16828`, part B `43831c0e`; both questions right in Slack
**Priority:** P2 (Neon classified P2 on 2026-12-20, higher than the P3 proposed; the higher stands until the operator decides)
**Classified:** P2 by Neon (gemini-4-neon-medium, blind, doc only), 2026-12-20 — differs from P3: "Silently returns wrong bug counts for common English and Chinese phrasings; exact priority wording works around it."
**Triage:** carry → v1.52.0 — operator, groom 2026-12-27 ("yes" to "into v1.52.0, grouped by file") (was: carry → v1.51.1)
**Introduced by:** pre-existing
**Should have been caught by:** review
**Introducing change reviewed:** unknown
**Fixed in:** part A landed `10e16828`, 2026-12-28: no number any more for a question that was not understood in full. Part B landed `43831c0e`, 2026-12-29: Chinese and free wording, and a true source line. Live checks BQ-E2 and BB-E3 passed 2026-12-29
**Live evidence:** 2026-12-29 · run slack-ask-docs · env hub · scenario bug-count-high-pri-and-chinese · commit dc42406a · proves fix
**Fix commit:** 43831c0efbcd5edc0c801e24e30c7853a19d2c18
**Branch:** `k3d-manager-v1.52.0`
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

## Chinese questions are never counted (operator, Slack, 2026-12-18 about 19:45 PST)

`ask-docs 這個版本有多少個bugs?` and `ask-docs v1.51.0有多少個bug?` went to the document search. The replies were in Traditional
Chinese and admitted that they had no number, but cited old plans. Run on m4 against `bug_count.match()`:

| Question | count word | "bug" found | version found | result |
|---|---|---|---|---|
| `how many bugs in v1.51.0?` (control) | yes | yes | yes | counted |
| `v1.51.0有多少個bug?` | no | **no** | **no** | search |
| `v1.51.0 有多少個 bug ?` | no | yes | yes | search |
| `count bugs v1.51.0有多少` | yes | yes | **no** | **counts all releases** |

3. Only English count words are known.
4. The patterns use `\b`. In Python a Chinese character is a word character, so there is no word boundary between it and `bug` or
   `v1.51.0` when they touch. English words next to Chinese are not found, and in the last row the release is dropped silently.
5. Bold text is shown with its asterisks (`*7 個 bugs*（…`): Slack did not render it where the bold touches a full-width character.

## Same shortcut in `/ask claude`, and worse wordings (2026-12-18, about 20:20 PST)

`/ask claude how many high pri bugs in v1.51.0?` gave the same wrong count ("Counted, not asked (claude was not consulted)"): `scripts/lib/webhook/agent.py:797`
calls the same `match()` before the agent. Run against `match()` on m4: `how many bugs not fixed in v1.51.0` asks for the **fixed** ones, and `how many vault bugs in
v1.51.0` for all bugs.

## Fix options (for triage)

**Decided (operator, 2026-12-18, "yes"):** the shortcut answers only when it understood every word; everything else goes to the model. In the
v1.52.0 plan, items 1a, 2 and 7. The notes below are from before that decision.


- Item 2 is already planned: `docs/plans/v1.52.0-bug-count-query-translation.md` (counted-doc sources).
- Item 1 is **not** covered by that plan as written: this question matches the present matcher, and the plan asks the model only when
  the matcher misses. It is the same class as its "P2 and P3" amendment (a wrong answer, not a fall-through). Noted in the plan
  as a case to cover: `match()` returns None when a priority word other than `P0` to `P3` is present.
- Items 3 and 4 also break that plan's gate (item 2 there needs `_BUG_RE` and an English count word), so it would not help Chinese as
  written. Boundaries on ASCII letters and digits only, for example `(?<![A-Za-z0-9])bugs?(?![A-Za-z0-9])`, fix item 4.
- Small step before that, without new matcher words: say "Counted all priorities" when none was recognised.
