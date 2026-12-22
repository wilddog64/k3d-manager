# Neon review brief: v1.52.0 batch 1 rev 4, redaction of joined tokens (spec, third look)

**Status:** review brief, 2026-12-22
**Repo / branch:** `k3d-manager` `k3d-manager-v1.52.0`, read only
**Intent approval words:** "next review just go to fable/neo and send intents back to me. this does not need to ask approval" (operator, 2026-12-15, standing rule for reviews)
**Intent approved:** operator, 2026-12-15
**Intent:** An independent reviewer looks for a secret that the redaction hides today and would show after this change, a normal name it would change, or a test that would pass without the fix, before the build is corrected.
**Reviewer role:** blind, read-only; do not read `memory-bank/`, `docs/reviews/*.md` or other review briefs

## Task

Review `docs/plans/v1.52.0-batch-1-redact-joined-tokens.md` (rev 4) against `scripts/lib/webhook/redact.py` at the branch head.
Every probe must end by itself: put a time limit on each command. Made-up values only. Answer:

1. Build the patterns of Change 1 to 3 in a scratch copy. Find a realistic line where today's code hides a secret value and
   the new patterns show it. Try quotes, escaped quotes, nested JSON, shell, YAML, XML, HTTP headers, line ends.
2. Are the cases left out as ambiguous or "accepted" ones that real logs hold?
3. Does `_VALUE` break a JSON or XML line that is valid today, or run slowly on a long line?
4. Does the compare script test what it claims? Which kind of line does it not generate?
5. Is each mutant 1 to 16 red on the named test? Which must_not has no failing case?

Report only findings that make the spec wrong, unsafe or not buildable, each with the exact input and both outputs.
Write the review as your final message.

## Files

Read only; the review writes nothing.

- `docs/plans/v1.52.0-batch-1-redact-joined-tokens.md`
- `docs/reviews/2026-12-22-batch1-redact-old-new-compare.py`
- `scripts/lib/webhook/redact.py`
- `scripts/tests/bin/test_redact.py`
