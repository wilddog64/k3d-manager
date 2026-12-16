# Webhook Slack output masks ordinary words ("admin", "shopping-cart") because smoke registers usernames and the realm as secrets

**Status:** OPEN — captured, not triaged
**Priority:** P3 (proposed; Neon classifies)
**Introduced by:** unknown
**Should have been caught by:** unknown
**Introducing change reviewed:** unknown
**Waiting on:** operator decision — since 2026-12-15
**Prior art:** docs/bugs/2026-09-17-webhook-register-secret-coverage-audit.md (identifier grep `_register_secret`) — read, different concern (secrets left unregistered; CLOSED); find-similar-docs not run

## What happened

Operator screenshot, Slack thread for hub job `99457225` (`make find-similar-docs`), 2026-12-15 16:10 PST: the query
"... drift from admin console" was posted as "... drift from `***REDACTED***` console", and a listed bug title
("Hostinger lost its hub ArgoCD registration — shopping-cart workloads orphaned ...") lost "shopping-cart" to the same
marker.

The marker comes from `_redact_secrets` (`bin/k3dm-webhook:1437`), which masks every value given to `_register_secret`
(`bin/k3dm-webhook:1419`, any string of 4+ characters) in all later job output. The smoke helper `_smoke_secret`
registers every value it reads from a Kubernetes secret (`scripts/lib/webhook/smoke.py:148`), including values that are
not secret:

- `smoke.py:274` `KEYCLOAK_ADMIN` (the Keycloak admin username);
- `smoke.py:381` the smoke user's `username`;
- `smoke.py:383` the smoke user's `realm`.

Values were not read (presence and code only); that these words are those values is inferred from the masking and the
call sites. Passwords are not implicated: a masked word is a username or realm, not a weak password.

Effect: cosmetic and diagnostic. Any hub job output naming the admin user or the realm is garbled in Slack, which can
hide useful text (a bug title, a namespace, a URL path).

## Fix options (for triage)

1. Give `_smoke_secret` a `register=False` path for usernames and the realm; register only passwords and tokens.
2. Keep registering everything, but skip values in a small allowlist of known non-secret identifiers. Weaker: it hides
   the cause.
