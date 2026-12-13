# The sandbox seeder replaces an existing Vault password when it cannot read it

**Status:** OPEN — captured 2026-12-13
**Priority:** P2 (proposed; loses data, but needs a failed read at the wrong moment, and Vault keeps old versions)
**Introduced by:** pre-existing
**Should have been caught by:** offline test
**Introducing change reviewed:** unknown
**Waiting on:** operator decision — since 2026-12-13
**Prior art:** `docs/bugs/2026-09-20-seed-clobbers-real-payment-secrets.md` (found by slug) — read, different root cause: that fix added the existence check, which this bug defeats.
Similarity search: best 0.82 `docs/bugs/2026-07-07-acg-up-vault-kv-put-swallows-http-status.md`, same helper family, the write side

## What happens

`_vault_kv_exists` (`scripts/plugins/shopping_cart.sh`) returns "no" for every `curl` failure, not only for a missing key (HTTP 404). A timeout, a
sealed Vault, a refused login or a dropped tunnel all look like "this secret does not exist". The seeder then copies the value from the source Vault or
makes a new random password, writes it over the old one, and returns 0. The seeder writes to the hub's Vault by default, so services that still use the old
password stop logging in. The Stripe and PayPal keys take the same path: with no source value, a placeholder would replace the real key.

Reproduced 2026-12-13 on m4 with fake tools only, on the Vault login a1 worktree (the check is the same on the release branch): `redis/cart` held a password,
the read failed, the write worked. Result: return code 0, password overwritten. Not seen live.

## Fix direction

- Tell three answers apart: found (200), missing (404), unknown (anything else). Unknown stops the seeder and writes nothing.
- As a second guard, write generated values with KV v2 `cas: 0`, which Vault refuses when the key already has a version. Prove this on a throwaway Vault first.
- Callers to check: every `_vault_kv_exists` in `scripts/plugins/` and `bin/cluster-up`.
- Same file as Vault login a1, so it starts after that lands.
