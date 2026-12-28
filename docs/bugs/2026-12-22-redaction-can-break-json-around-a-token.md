# Redaction can break a JSON or XML line around a token

**Status:** OPEN — captured, not triaged
**Priority:** P3 (proposed; no secret is shown, but a machine cannot read the line)
**Classified:** P3 by Neon (gemini-4-neon-medium, blind, doc only), 2026-12-27 — agrees: "Cosmetic log formatting break around redacted tokens; secrets stay hidden and no functionality or security is lost."
**Introduced by:** pre-existing
**Should have been caught by:** offline test
**Introducing change reviewed:** unknown
**Waiting on:** operator decision — since 2026-12-22
**Prior art:** docs/bugs/2026-12-12-webhook-redact-misses-tokens-joined-to-text.md — read, other defect in the same file;
similarity search not run (no embeddings key on m4).

## What happened

Claude, m4, 2026-12-22, `scripts/lib/webhook/redact.py` at `3f28d894`, made-up value: `{"auth": "Bearer secret123"}` becomes
`{"auth": "Bearer ***REDACTED***`. The value pattern is `\S+`, so it also takes the closing `"}`. The same happens after
`password=` and `aws_secret_access_key=`.

A narrower value pattern is not a simple fix: two tries in v1.52.0 batch 1 (rev 3 and rev 4) showed values that are hidden
today. See `docs/reviews/2026-12-22-batch1-redact-r4-neon.md`.
