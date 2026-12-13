# App-cluster Vault login: gaps found by the code review

**Status:** OPEN — captured 2026-12-13 from Astra's review of `768edec7`; Duet's review is still to come, then one spec for both
**Priority:** P2 (security track; none is reachable with today's settings and policy, but each weakens a promise of the plan)
**Introduced by:** `768edec7`; the mode fallback in finding 1 is pre-existing
**Should have been caught by:** spec
**Introducing change reviewed:** yes (Astra, after landing)
**Branch:** `k3d-manager-v1.50.0`
**Depends on:** the seeder overwrite fix landed (same file)
**Blocks:** the hub update that makes the limited login live
**Waiting on:** operator decision — since 2026-12-13
**Prior art:** `docs/plans/v1.50.0-security-app-cluster-vault-login-a.md` (the plan under review)

| # | Finding | Checked by Claude | Decision |
|---|---|---|---|
| 1 | `HUB_VAULT_CSS_AUTH=TOKEN` (any unknown word) skips the new token, keeps the old Secret and returns 0 (`shopping_cart.sh:587-603`, `:753-763`) | reproduced, fakes only | fix: refuse an unknown mode |
| 2 | a failed revoke is hidden (`true` after a double bar); the rollback message says the token was revoked (`vault_app_token.sh:229-239`) | reproduced | fix: say it failed, with the accessor; a switch that worked still returns 0, with a clear warning |
| 3 | failback saves the new profile although External Secrets is not installed on the app cluster and nothing was switched (`k3s-hostinger.sh:998-1009`, `vault.sh:1383-1397`) | confirmed by reading; the plan's test 21 wants return 0 for a refresh, and says nothing about a failback | fix for the failback only: do not save the profile |
| 4 | the write check covers only `minio/credentials` (`vault_app_token.sh:124-132`) | reproduced | fix: check every needed key for "no write" |
| 5 | `_shopping_cart_seed_token_ensure` can show the token when called by itself under `set -x` (`shopping_cart.sh:788-795`) | confirmed by reading; all four callers turn tracing off first | fix, one line |
| 6 | key names with a space or `*` are split before the check (`for key in $keys`) | confirmed by reading; no such key exists | fix: read line by line |
| 7 | a failed existence check overwrites a password | known | `2026-12-13-seeder-overwrites-existing-password-when-read-fails.md`, in work |
| 8 | the test that looks for other writers of the Secret cannot see a manifest on stdin, the form production uses (`vault_app_token.bats:478-486`) | confirmed by reading | fix: search for a manifest named `vault-token` too, with a planted one as control |

**Policy (finding 2):** a switch that works but cannot cancel the old token finishes with a clear warning that names the old token's accessor, return code 0, and never says the
token was revoked (operator, 2026-12-13: "yes", to: "should a switch that works, but can't cancel the old token, finish with a clear warning instead of a failure?").
