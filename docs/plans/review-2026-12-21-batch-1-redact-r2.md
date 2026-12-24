# Neon review brief: v1.52.0 batch 1 rev 2, redaction after escapes, colour and URL codes (spec, second look)

**Status:** review brief, 2026-12-21
**Repo / branch:** `k3d-manager` `k3d-manager-v1.52.0`, read only
**Intent approval words:** "next review just go to fable/neo and send intents back to me. this does not need to ask approval" (operator, 2026-12-15, standing rule for reviews)
**Intent approved:** operator, 2026-12-15
**Intent:** An independent reviewer checks that the rewritten fix hides tokens after escaped line breaks, colour codes and URL codes without hiding ordinary names or breaking JSON and XML, before anything is built.
**Reviewer role:** blind, read-only; do not read `memory-bank/`, `docs/reviews/` or other review briefs

## Task

Review rev 2 of `docs/plans/v1.52.0-batch-1-redact-joined-tokens.md` against `scripts/lib/webhook/redact.py` at the branch
head. Run the boundary group of Change 1 with made-up values. Answer:

1. Which token shape of `redact.py` is still missed after `\n`, `\r`, `\t` (two characters), a colour code or `%XX`?
2. Which ordinary text (identifiers, file names, URLs, base64, hex, log lines) would now change? Are the 22 controls
   enough?
3. Does any change break JSON or XML around a token, or change output for text with no token?
4. Is the scope limit (tokens glued to a letter, digit or `_` stay shown) stated so a reader cannot miss it?
5. Which must_not has no test that fails on the current code; does each mutant fail the named test?

Report only findings that make the spec wrong, unsafe or not buildable, each with section, file:line and a way to show it.
Write the review as your final message.

## Files

Read only; the review writes nothing.

- `docs/plans/v1.52.0-batch-1-redact-joined-tokens.md`
- `scripts/lib/webhook/redact.py`
