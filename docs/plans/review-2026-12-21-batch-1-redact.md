# Neon review brief: v1.52.0 batch 1, redaction catches tokens joined to text (spec)

**Status:** review brief, 2026-12-21
**Repo / branch:** `k3d-manager` `k3d-manager-v1.52.0`, read only
**Intent approval words:** "next review just go to fable/neo and send intents back to me. this does not need to ask approval" (operator, 2026-12-15, standing rule for reviews)
**Intent approved:** operator, 2026-12-15
**Intent:** An independent reviewer looks for a token shape this fix still misses, an ordinary word it would wrongly hide, or a test that would pass without the fix, before anything is built.
**Reviewer role:** blind, read-only; do not read `memory-bank/`, `docs/reviews/` or other review briefs

## Task

Review `docs/plans/v1.52.0-batch-1-redact-joined-tokens.md` against its bug doc and `scripts/lib/webhook/redact.py` at the
branch head. Answer:

1. Are the facts true (file:line, and the proof in fact 2 when you run it with made-up values)?
2. After Change 1–3, which token shape in that file is still missed after a letter, digit, `_` or an escaped break?
3. Which ordinary words or log text (URLs, base64, hex hashes, file names, code identifiers) would now be hidden that
   are not secrets? Are the controls in `test_joined_token_ordinary_words_unchanged` enough?
4. Can a pattern change make the scrub slow on long output (catastrophic backtracking)?
5. Is a caller under "Contract readers" missing, or does one parse the text after scrubbing?
6. Which must_not has no test that fails on the current code?

Report only findings that make the spec wrong, unsafe or not buildable, each with section, file:line and a way to show it.
Write the review as your final message.

## Files

Read only; the review writes nothing.

- `docs/plans/v1.52.0-batch-1-redact-joined-tokens.md`
- `scripts/lib/webhook/redact.py`
