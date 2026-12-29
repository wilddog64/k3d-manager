# Brief: review the spec "Bug-count questions, part B" before the build

**Status:** review brief, 2026-12-28
**Repo / branch:** `k3d-manager`, `k3d-manager-v1.52.0`, read only
**Intent approval words:** "next review just go to fable/neo and send intents back to me. this does not need to ask approval" (operator, 2026-12-15, standing rule for reviews)
**Intent approved:** operator, 2026-12-15
**Reviewer role:** blind, read-only; change no file; do not run whole test suites

Read `docs/plans/v1.52.0-bug-count-query-translation-b-model-and-sources.md` and the files below. Another agent wrote it. It lets a model translate a Slack question about bugs into a small object; code computes the number.

Answer these questions, each with file and line:

1. **Wrong numbers:** find a question, in English or Chinese, and an answer of the model that passes `parse_query` and the check in item 4, and gives a count of something else than the question asks. Which small rule in code would stop it?
2. **Lost numbers:** find an ordinary question for which the model is right and the check in item 4 refuses it all the same.
3. **`P0-P1` in `reply()`:** which lines of `reply()` compare or print `query.priority` and are not covered by item 6?
4. **The source line:** is it always true, also after the cutting in `reply()` and in `_reply()`? Does the text stay within `MAX_REPLY_CHARS`?
5. **`/ask <agent>`:** what else changes there when the model is asked first (thread text, time, the limit of two at once, failures)?
6. **Tests:** which `must_not` could stay green with the fault still in the code?

Report only what you can show. At most 12 findings, the most serious first, each: `BLOCKER`, `MAJOR` or `MINOR`, file:line, what goes wrong, the smallest repair. Last line exactly one of: `VERDICT: READY`, `VERDICT: READY WITH FIXES`, `VERDICT: NOT READY`.

## Files

- `docs/plans/v1.52.0-bug-count-query-translation-b-model-and-sources.md`
- `scripts/lib/webhook/bug_count.py`
- `scripts/lib/webhook/ask_docs.py`
- `scripts/lib/webhook/agent.py`
- `scripts/tests/bin/test_bug_count.py`
- `scripts/tests/bin/test_ask_docs.py`
