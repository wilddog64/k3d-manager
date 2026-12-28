# Brief: review the spec "Bug-count questions, part A" before the build

**Status:** review brief, 2026-12-28
**Repo / branch:** `k3d-manager`, `k3d-manager-v1.52.0`, read only
**Intent approval words:** "next review just go to fable/neo and send intents back to me. this does not need to ask approval" (operator, 2026-12-15, standing rule for reviews)
**Intent approved:** operator, 2026-12-15
**Reviewer role:** blind, read-only; change no file; do not run whole test suites

Read `docs/plans/v1.52.0-bug-count-query-translation-a-every-word.md` and the files below. Another agent wrote it. It decides when a Slack question about bugs gets a number.

Answer these questions, each with file and line:

1. **Still wrong numbers:** find a question, in English or Chinese, that gets a wrong or incomplete count with the rule as written. Look at the fixed set of words, the punctuation at which words are cut, "last N releases" beside other words, and the two ways (count and list) together. Give the exact question and the result.
2. **Lost right numbers:** find an ordinary question that counts correctly today and would no longer do so, beyond the two that the spec names.
3. **The way without the word "bug"** (`_is_omitted_noun_bug_count`): does the new rule fit it, or do the two lists of words contradict each other?
4. **The fixed line** in `ask_docs.answer()`: does each return of the function keep status, metadata, sources and the length limit? Can the line appear for a question that asks for no number?
5. **Callers:** is a reader of `match()` or of the answer missing in the spec?
6. **Tests:** which `must_not` could stay green with the fault still in the code?

Report only what you can show. At most 12 findings, the most serious first, each: `BLOCKER`, `MAJOR` or `MINOR`, file:line, what goes wrong, the smallest repair. Last line exactly one of: `VERDICT: READY`, `VERDICT: READY WITH FIXES`, `VERDICT: NOT READY`.

## Files

- `docs/plans/v1.52.0-bug-count-query-translation-a-every-word.md`
- `scripts/lib/webhook/bug_count.py`
- `scripts/lib/webhook/ask_docs.py`
- `scripts/lib/webhook/agent.py`
- `scripts/tests/bin/test_bug_count.py`
- `scripts/tests/bin/test_ask_docs.py`
