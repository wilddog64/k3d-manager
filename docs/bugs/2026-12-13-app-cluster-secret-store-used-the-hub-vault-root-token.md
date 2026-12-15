# App clusters were given the hub Vault root token

**Status:** LIVE-VERIFIED 2026-12-14 — a full Hostinger refresh now issues and stores the limited login by itself; the sandbox path is tested offline only and is seen at the next sandbox start
**Fix commit:** `34f29e76`
**Live evidence:** 2026-12-14 · run make-refresh-20261214T0240Z · env hub-m5-to-ubuntu-hostinger · scenario refresh-limited-login-20-externalsecrets-synced · commit 34f29e76b691fb2003a29585f471536226ec027d · proves E2
**Priority:** P1 (security)
**Introduced by:** 1a8307c6
**Should have been caught by:** review
**Introducing change reviewed:** unknown
**Triage:** fix now → v1.50.0 — operator, groom 2026-12-13 ("go with your suggestion")
**Branch:** `k3d-manager-v1.50.0`
**Prior art:** `docs/bugs/2026-07-12-vault-per-context-auth-mount-phase1.md` (exact-slug pass and grep; similarity search not available on this Mac) — wrote the read-only policy this store never used

## What happened

`shopping_cart_apply_vault_token_and_cluster_secret_store` (`scripts/plugins/shopping_cart.sh:602-612`) copied the hub's root token into
`secrets/vault-token` on the app cluster, because `HUB_VAULT_CSS_AUTH` defaults to `token`. Whoever could read Secrets there controlled the whole hub Vault.
The same code runs for ACG sandboxes. Found while answering "what hinder vault root token rotation?" (operator).

## Containment (live evidence, `ubuntu-hostinger`)

- The stored token is now a read-only orphan token (policy `app-cluster-reader`, 32 days). The Secret was replaced, so no copy is left in its annotations.
- `cosign/signing` also holds the private signing key, and Vault grants whole entries. The public key now has its own entry, `cosign/public`.
- 18:09Z: 20 of 20 ExternalSecrets synced after the switch; the store is `Valid`.
- **Until part a is live on the hub:** no Hostinger refresh (terminal or Slack), no sandbox start, no Vault profile failback. Each would copy the root token
  again or reset the policy.

- **The failback can happen without anyone (corrected 18:11Z):** LaunchAgent `com.k3d-manager.vault-failover` is loaded on the hub Mac and runs every 300 s. Its log shows
  4 automatic switches, 2 of them hostinger to laptop, the last on 2026-12-10; that direction runs the same code and would store the root token again.
  Current profile: laptop, healthy. The containment holds only while the watchdog does not fail back, so it should be paused until part a is live (operator).

## Fix

Part a: [`v1.50.0-security-app-cluster-vault-login-a.md`](../plans/v1.50.0-security-app-cluster-vault-login-a.md). Part b: daily renewal, metric and alert, due well before
2027-01-14, when the contained token expires. Then: replace the root token, and plan the replacement of the signing key, which the root token could read.
