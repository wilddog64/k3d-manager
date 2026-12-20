# Cluster status hides ordinary words such as a user name as if they were secrets

**Status:** OPEN — captured, triaged 2026-12-13
**Priority:** P3 (proposed)
**Classified:** P3 by Neon (gemini-4-neon-medium, blind, doc only), 2026-12-20 — agrees: "Cosmetic over-redaction of non-secret usernames and realm names in Slack output."
**Introduced by:** pre-existing
**Should have been caught by:** live check
**Introducing change reviewed:** unknown
**Triage:** carry → v1.51.0 — operator, groom 2026-12-13 ("go with your suggestion")
**Branch:** k3d-manager-v1.51.0
**Waiting on:** dispatch — since 2026-12-13
**Prior art:** `docs/bugs/2026-10-07-ask-docs-redacts-iso-dates-as-phone.md` — read, different root cause (a pattern, not a registered value)

## What happened

The `/cluster-status` details on 2026-12-13 read "Grafana login: ***REDACTED*** via Vault observability/grafana" and also hid parts of Secret names
(`identity/***REDACTED***-user`). `_redact_secrets` in `bin/k3dm-webhook` replaces every registered value of four characters or more; a registered value
that is also an ordinary word hides that word everywhere.

## To check first

Whether the registered value is only a user name, or whether some stored password equals that word. The second would be a weak credential and raises
the priority. Presence and equality checks only; never print the value.

## Recurrence — 2026-12-15 (Claude, from an operator screenshot)

Slack thread for hub job `99457225` (`make find-similar-docs`), 2026-12-15 16:10 PST: "drift from admin console" was
posted as "drift from `***REDACTED***` console", and a listed bug title lost "shopping-cart" to the same marker.

Answer to "To check first" (from code; no value read): the ordinary words come from `_smoke_secret`, which registers
every value it reads from a Kubernetes secret (`scripts/lib/webhook/smoke.py:148`), including non-secrets:
`smoke.py:274` `KEYCLOAK_ADMIN` (the Keycloak admin user name), `smoke.py:381` the smoke user's `username`,
`smoke.py:383` its `realm`. The masked words match a user name and a realm, so nothing here points to a weak password.
Fix direction: a `register=False` path in `_smoke_secret` for user names and the realm; register passwords and tokens only.
(A duplicate doc filed earlier on 2026-12-15 was folded in here: the dedup grep searched `_register_secret`/`_smoke_secret`,
and this doc names only `_redact_secrets`.)
