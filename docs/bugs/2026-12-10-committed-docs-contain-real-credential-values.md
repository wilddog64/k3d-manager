# Two committed docs quote what look like real credential values (Jenkins admin, shopping-cart order database)

**Status:** LANDED — `8c953fde` redacted both docs; the operator checked Hostinger 2026-12-13 and none of the old values is in use
**Priority:** P2 (security finding, standing track: real-looking values in a public repo's history; services local/dev, Jenkins not deployed, current validity unknown)
**Introduced by:** 6e7c0ca5 (2026-02-27, Jenkins doc) and faa00331 (2026-05-31, ESO stale-secrets doc)
**Should have been caught by:** review
**Introducing change reviewed:** unknown
**Triage:** operator action, no release — operator, groom 2026-12-13 ("go with your suggestion")
**Waiting on:** scheduled run — since 2026-12-13 (next adversary-checks run shows no hit at HEAD for these two files)
**Prior art:** none above threshold (exact-slug glob; find-similar-docs not run: embeddings credential unavailable, Keychain rc 36)

## Finding (Claude, adversary-checks slice 1 triage, m4, 2026-12-10)

From adversary-checks run `20261209T122108Z` on `wilddog64/k3d-manager@89bfd814`. Values were classified by shape only
(never printed):

| File (still at HEAD) | Rule | What is there |
|---|---|---|
| `docs/issues/2026-02-27-jenkins-admin-password-zsh-glob.md:38` | curl-auth-user | `curl -u <jenkins admin user>:<24 chars>`: mixed case, digits, symbols incl. a glob character, entropy 4.33; the doc never calls it an example |
| `docs/bugs/v1.5.0-bugfix-eso-stale-secrets-force-refresh.md:17-19` | generic-api-key | three `password =` / `DB_PASSWORD =` values (31 and 32 chars, mixed case + digits) for `postgres-orders-admin`, `postgres-orders-readwrite`, `order-service-secrets` |

Jenkins is deprecated and not deployed. The order-database passwords came from Vault; the seed reuses an existing
`postgres/orders` secret or copies it from the canonical source (`scripts/plugins/shopping_cart.sh:769-775`), so a value
from May may still be live on the hub.

## Fix direction

Redact both at HEAD (`<REDACTED>`). History stays public — rewriting a public shared branch needs a force-push, which
is forbidden — so the real fix is rotation of any value still in use: the operator compares the hub's `postgres/orders`
password with the documented one by hash on the host (never printed) and rotates if equal. Jenkins: none needed unless
the old instance is revived.

## Exit condition

Both docs redacted; operator has answered whether the order-database password is live and rotated it if so; adversary-checks rerun shows no hit at HEAD for these files.

## Update — 2026-12-13 (Claude, m4)

The values remain in public history. A checker that prints only Secret names is ready for the operator (kept files on m4,
`check-old-credentials.py`); tested with a stub cluster: no match, a match inside a URL, and an unreadable cluster.

Operator run, m4, 2026-12-13, `check-old-credentials.py ubuntu-hostinger`: 3 old values found in history, 71 Secrets checked, 5 of
them for orders, "none of the old values is in use here". No rotation needed there. The hub cluster itself was not checked.
