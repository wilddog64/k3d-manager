# The hub-to-app-cluster secret copy puts secret values in process arguments

**Status:** LANDED — all parts of batch 2b on 2026-12-23: 2b-1 `baf49b49` and `9a73c4f8`, 2b-1a `56a0cfeb`, 2b-2 `e6dba4f3`, 2b-3 `74d28c97`; offline tested; live checks VS-E4a, VS-E4b, VS-E4c open
**Priority:** P2 (proposed; security, so not parked below P2)
**Classified:** P2 by Neon (gemini-4-neon-medium, blind, doc only), 2026-12-20 — agrees: "Passes secret payloads and tokens in process arguments visible via `ps` on the local host."
**Introduced by:** pre-existing
**Should have been caught by:** review
**Introducing change reviewed:** unknown
**Triage:** carry → v1.51.1 — operator, groom 2026-12-20 (debt release: "cleanup all our debt than move on to next") (was v1.52.0; bug batches go in a patch release, operator, 2026-12-23)
**Branch:** `k3d-manager-v1.51.1`
**Waiting on:** live check — since 2026-12-23
**Prior art:** `docs/bugs/2026-11-23-app-cluster-token-in-kubectl-argv.md` (exact-slug pass only; similarity search not available on this Mac) — same class, different call sites

## What happens (from the code, not seen live)

- `scripts/plugins/vault.sh:1234` passes each secret's JSON to `curl -d`.
- `scripts/plugins/vault.sh:1247-1254` passes all 14 to `kubectl create secret --from-literal`.
- `scripts/plugins/shopping_cart.sh:289` passes the GitHub token to `jq --arg` (added 2026-12-13).
- `scripts/plugins/shopping_cart.sh:679` (`_vault_kv_put`) passes the payload to `curl -d`.

While these run, any process of the same Mac can read the values with `ps`. The Vault tokens are already kept out of the arguments.

## Fix direction

Send the payloads through stdin (`curl --data-binary @-`, `kubectl apply -f -` with a Secret built by `jq` from stdin).
