# `scrub_credentials` misses tokens that follow a letter, digit or underscore

**Status:** OPEN — captured; triaged 2026-12-20 (carry → v1.52.0); security track
**Priority:** P2 (proposed; security finding, never parked below P2)
**Classified:** P2 by Neon (gemini-4-neon-medium, blind, doc only), 2026-12-20 — agrees: "Credential redaction misses tokens after escaped newlines in JSON logs; security gap without active leak."
**Introduced by:** pre-existing
**Should have been caught by:** offline test
**Introducing change reviewed:** unknown
**Triage:** carry → v1.52.0 — operator, groom 2026-12-20 (debt release: "cleanup all our debt than move on to next")
**Branch:** `k3d-manager-v1.52.0`
**Waiting on:** dispatch — since 2026-12-20 (groom: carry → v1.52.0, debt release)
**Prior art:** `docs/bugs/2026-12-12-webhook-redact-misses-slack-token-shapes.md` — read, same file, different cause (that one adds missing Slack shapes and already avoids this gap for Slack tokens; it does not change the older patterns)

## What happened

Found 2026-12-12 while a v1.50.0 plan 4 test put two made-up tokens side by side; confirmed by Claude on m4 with made-up
values at `ec981daa`.

The patterns in `scripts/lib/webhook/redact.py:16-27` start with `\b`, which needs a non-word character before the token. A
token right after a letter, a digit or `_` is not matched. The case that can happen in practice is a JSON or escaped log,
where a line break is the two characters backslash and `n`, so the token follows the letter `n`:

| Type | After a space | After an escaped line break | After `X_` |
|---|---|---|---|
| GitHub, Vault, Stripe, `whsec_`, AWS key id, JWT, Bearer | hidden | **not hidden** | **not hidden** |

`name=value` pairs with a secret-like name are still caught by the key=value pattern. No real leak is known; no log was searched.

## Fix options (for triage)

1. Drop the leading `\b` where the prefix is distinctive (`ghp_` and family, `github_pat_`, `sk_live_` and family, `whsec_`, `AKIA`/`ASIA`, `hvs.`), and allow
   an escaped `\n`, `\r` or `\t` before `eyJ` and `Bearer`. Needs controls for ordinary words. Same file as the Slack fix, so land that first.
