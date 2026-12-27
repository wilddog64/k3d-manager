# The second AI program of the alert analysis has no key on the hub, so there is no backup

**Status:** LANDED — `2af68303`, `docs/plans/v1.51.2-alert-analysis-gemini-key.md`; gemini answered a test alert on the hub 2026-12-27 (captured 2026-12-25)
**Priority:** P2 (proposed; `agy` works, but if it fails, the alert has no diagnosis)
**Triage:** next work after our own CI is workable, not at the Sunday groom — operator, 2026-12-24
**Introduced by:** pre-existing (the order `agy,gemini` is from v1.40.0)
**Should have been caught by:** live check
**Introducing change reviewed:** unknown
**Waiting on:** live check — since 2026-12-27
**Prior art:** `docs/bugs/2026-12-01-webhook-ai-analysis-defaults-to-withdrawn-flash-model.md` (exact read) — same function, another fault

## What happened

Hub webhook log, 2026-12-23T21:30:32Z: `AI analysis unavailable: agy: unknown-model; gemini: exit 41`. Exit 41 of `gemini` is `FATAL_AUTHENTICATION_ERROR`. It is set to use an API key and has none, since 2026-12-05 or before. The webhook gives no key to an AI program on purpose (`scripts/lib/webhook/agent.py` `_agent_env`).

## Decision (operator, 2026-12-25)

`gemini` first, with a key of its own from the Keychain (`k3dm-gemini-api-key`, account `k3dm`, saved by the operator on the hub 2026-12-25T12:39:15Z); `agy` is the backup ("we will use agy as backup", then "ok" to the order). Claude is not used here.

## Fix

`docs/plans/v1.51.2-alert-analysis-gemini-key.md`
