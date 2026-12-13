# Model price file still holds Argon's pre-2026-12-01 rate

**Status:** CLOSED — won't-fix, the feature or model is retired (operator, groom 2026-12-13 ("go with your suggestion")); reopen with a Recurrence section if it matters again
**Priority:** P3 (proposed) — Argon is retired (2026-12-01), so only cost figures for any Argon run after that date are low
**Introduced by:** pre-existing (the file's own note records the change date; nobody applied it)
**Should have been caught by:** none
**Introducing change reviewed:** unknown
**Triage:** close, won't-fix — operator, groom 2026-12-13 ("go with your suggestion")
**Prior art:** exact-slug and identifier greps (docs/bugs, docs/issues): none; `make find-similar-docs` not run (m4, no local index)
**Filed:** 2026-12-08

## What happened

Found by the 2026-12-08 documentation audit. `scripts/etc/agent/codex-model-prices.json:13` holds
`"gemini-4-argon": {"input": 2.00, "cached_input": 0.10, "output": 10.00}`, while the same file's `source` note (line 5)
says Argon "rises to 4.00/0.20/20.00 from 2026-12-01". The file has one rate per model, with no effective date.

## Fix options (for triage)

Update the rate, or close as won't-fix since Argon is retired and no run uses it after 2026-12-01 (check the ledger).
