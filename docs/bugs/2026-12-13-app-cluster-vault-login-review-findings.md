# App-cluster Vault login: gaps found by the code review

**Status:** OPEN — captured 2026-12-13 from the reviews of `768edec7` by Astra and Duet; one spec for both is next
**Priority:** P2 (security track; none is reachable with today's settings and policy, but each weakens a promise of the plan)
**Introduced by:** `768edec7`; the mode fallback in finding 1 is pre-existing
**Should have been caught by:** spec
**Introducing change reviewed:** yes (Astra and Duet, after landing)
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

## Duet's review (2026-12-13, pasted by the operator; bats not run there)

It agrees that no path writes the root token into `vault-token`, and that a rollback restores only a token proven limited. Checked by Claude:

| Point | Check | Decision |
|---|---|---|
| a failed revoke is silent | same as finding 2 | fix |
| no time limit on `kubectl get`, `create`, `replace` and `exec` in the switch (`vault_app_token.sh:41, 43, 193, 235, 253, 299-310`) | confirmed: only the ExternalSecret reads have one | fix: `--request-timeout=30s` on get, create and replace; whether it limits `exec` needs proof first |
| a failure before the store step leaves an old root token in place | true, and what the plan's table says ("unchanged"); replacing it blindly would stop every sync | keep |
| Kubernetes mode never removes an old `vault-token` | true; but it is the default only under the `hostinger` profile, not for Hostinger in general (`scripts/etc/vault/vars.sh:88-98`); the laptop profile uses the limited token | fix: in Kubernetes mode, remove a `vault-token` that is not proven limited, after the new store syncs |
| the writer test misses more forms | same as finding 8 | fix |
| test 9 removes `readback.fail` at once | the stub sets it again when the write is attempted (`vault_app_token.bats:103`), so the case is real; the line does nothing | remove the line |
| an empty refresh time shifts the fields (`IFS` tab) | confirmed by reading; needs a Ready rule without a refresh time | fix: print the Ready field first |
| two refreshes in one second look like none | possible; ends in a false time-out and a rollback, never in a wrong success | fix: wait one second before the forced sync |
| `identity_policies` are not looked at | confirmed | fix: a token with any is not "limited" |
| sync check passes when no rule is Ready; `_err` exits | by design: a new cluster has none; callers expect the exit | keep |
| older leaks: temp `curl` config, no trace guard at `shopping_cart.sh:342`, `--from-literal` in the seed helpers | the config file is mode 600 and removed; the rest is in `2026-12-13-vault-seed-puts-secret-values-in-argv.md` | not here |
