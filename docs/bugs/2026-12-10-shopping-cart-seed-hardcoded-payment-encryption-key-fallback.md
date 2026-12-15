# Shopping-cart seed writes a hardcoded, public payment encryption key when no canonical Vault source exists

**Status:** LANDED — `8c953fde` (2026-12-10): the seed generates the payment encryption key instead of using a fixed one
**Priority:** P2 (security finding, standing track: a public repo carries a fixed crypto key that any fresh environment adopts; no live exposure proven)
**Introduced by:** 6ce5ef1f (2026-04-04, `bin/acg-up` seed); carried into `scripts/plugins/shopping_cart.sh` (f8bad52d, 2026-05-28); kept as the fallback branch by f28a4539 (the 2026-09-20 fix)
**Should have been caught by:** review
**Introducing change reviewed:** unknown
**Triage:** fix now → v1.50.0 (landed before triage; corrected 2026-12-13)
**Branch:** k3d-manager-v1.50.0
**Waiting on:** live check — since 2026-12-13 (next sandbox seed)
**Prior art:** docs/bugs/2026-09-20-seed-clobbers-real-payment-secrets.md (exact-slug + manual read; find-similar-docs not run: embeddings credential unavailable, Keychain rc 36) — read, same line named at :72-75 as "hardcoded shared secret"; that fix stopped the overwrite but kept the literal as the fallback

## Finding (Claude, adversary-checks slice 1 triage, m4, 2026-12-10)

adversary-checks `secret-exposure` run `20261209T122108Z` on `wilddog64/k3d-manager@89bfd814` (gitleaks 8.30.1),
rule `generic-api-key`, 4 hits on `scripts/plugins/shopping_cart.sh` (and copies in `bin/acg-up` history and three docs).
At HEAD, `scripts/plugins/shopping_cart.sh:821`, in the `payment/encryption` branch:

```
      _vault_kv_put '{"key":"<40-char base64 literal>"}' payment/encryption
```

It runs when `payment/encryption` is absent in Vault and `_seed_source_data` returns nothing. Every environment seeded
that way (a fresh sandbox, a hub rebuild without a canonical source) encrypts payment data with a key published in a
public repo. The neighbouring `postgres/*` branches already generate (`openssl rand -base64 24`, `:809`).

## Fix direction

Generate the fallback the same way (`openssl rand -base64 32`), never a literal; test that two fallback runs produce
different keys and that no literal key remains (static check on the file). Whether any live Vault still holds the
published key is the operator's to check (compare by hash on the host; never print it); if it does, rotate it and
re-encrypt or accept data loss (demo data, Stripe test mode).

## Exit condition

No literal key in `shopping_cart.sh`; the fallback generates; adversary-checks rerun shows no `payment/encryption` hit at HEAD; operator has answered the live-key question.

## Update — 2026-12-13 (Claude, m4)

The fix landed on 2026-12-10 and the header was not updated; the 2026-12-13 groom listed it for v1.50.1 by mistake. It ships in
v1.50.0.
