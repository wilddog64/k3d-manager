# App-cluster Vault login: gaps found by the code review

**Status:** LIVE-VERIFIED 2026-12-14 — hub at `2fc359c6`, one Hostinger refresh by the operator: rc 0, no warning, all 20 ExternalSecrets Ready again with a new refresh time
**Live evidence:** 2026-12-14 · run make-refresh-20261214T0240Z · env hub-m5-to-ubuntu-hostinger · scenario refresh-limited-login-20-externalsecrets-synced · commit 34f29e76b691fb2003a29585f471536226ec027d · proves E2
**Priority:** P2 (security track; none is reachable with today's settings and policy, but each weakens a promise of the plan)
**Introduced by:** `768edec7`; the mode fallback in finding 1 is pre-existing
**Should have been caught by:** spec
**Introducing change reviewed:** yes (Astra and Duet, after landing)
**Branch:** `k3d-manager-v1.50.0`
**Depends on:** the seeder overwrite fix landed (same file)
**Blocks:** the hub update that makes the limited login live
**Intent approval words:** "approved" (2026-12-13, to: "do you approve leaving the old login with a warning, the two checks for the Vault login review fixes, and landing the root token fix with the one extra test file?")
**Intent approved:** operator, 2026-12-13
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
| no time limit on `kubectl get`, `create`, `replace` and `exec` in the switch (`vault_app_token.sh:41, 43, 193, 235, 253, 299-310`) | confirmed: only the ExternalSecret reads have one | fix with an own time limit: `--request-timeout` does not cover `exec` (proof below) |
| a failure before the store step leaves an old root token in place | true, and what the plan's table says ("unchanged"); replacing it blindly would stop every sync | keep |
| Kubernetes mode never removes an old `vault-token` | true; but it is the default only under the `hostinger` profile, not for Hostinger in general (`scripts/etc/vault/vars.sh:88-98`); the laptop profile uses the limited token | leave it and warn (policy question 1) |
| the writer test misses more forms | same as finding 8 | fix |
| test 9 removes `readback.fail` at once | the stub sets it again when the write is attempted (`vault_app_token.bats:103`), so the case is real; the line does nothing | remove the line |
| an empty refresh time shifts the fields (`IFS` tab) | confirmed by reading; needs a Ready rule without a refresh time | fix: print the Ready field first |
| two refreshes in one second look like none | possible; ends in a false time-out and a rollback, never in a wrong success | fix: wait one second before the forced sync |
| `identity_policies` are not looked at | confirmed | fix: a token with any is not "limited" |
| sync check passes when no rule is Ready; `_err` exits | by design: a new cluster has none; callers expect the exit | keep |
| older leaks: temp `curl` config, no trace guard at `shopping_cart.sh:342`, `--from-literal` in the seed helpers | the config file is mode 600 and removed; the rest is in `2026-12-13-vault-seed-puts-secret-values-in-argv.md` | not here |

## Policy question (answered)

1. **An old `vault-token` in Kubernetes mode** (`shopping_cart.sh:753-763` never looks at it). Not in use today: the hub's saved profile for Hostinger is `laptop` (read 2026-12-13), and the first
   refresh after the hub update replaces the old value there. Options: (a) leave it and print a warning that names the Secret and how to remove it (recommended: an automatic failover
   must not delete a Secret while the hub Vault is down and the token cannot be checked); (b) remove it after the new store syncs.
   Answer: (a), leave it and warn (operator, 2026-12-13: "approved").

## Proven before dispatch (2026-12-13, m4, kubectl v1.37.4, fake API server that accepts and never answers)

- `--request-timeout=4s` ends `get` and `create` after 4 s, but `kubectl exec` still hung after 108 s once the exec request was sent. A server that does not even answer `/api` is retried 5 times (20 s).
- `perl -e 'alarm ...; exec kubectl'` does not work: the Go runtime ignores SIGALRM.
- The helper below returns 124 after the limit, keeps stdin, output and return codes, and leaves no process behind, in bash 5.3 and 3.2.

## Change

1. **Time limit.** New `_vault_app_limited <command...>` in `vault_app_token.sh`: start the command in the background with `<&0`; start
   `perl -e 'sleep shift; kill "TERM", shift' "${VAULT_APP_CALL_LIMIT:-60}" "$pid" </dev/null >/dev/null 2>&1 &`; `wait`; stop the timer; 143 becomes 124. Do not use the `sleep` program: the test
   stubs replace it. Every `kubectl` call in `vault_app_token.sh` and in the `_shopping_cart_app_*` functions goes through it. A timed-out store write takes the existing read-back path.
2. **Revoke says what happened.** `_vault_app_revoke_raw` returns the real result. `_vault_app_token_revoke <tokenvar> <which>` prints on failure
   `[vault] WARNING: could not cancel the <which> app-cluster token (accessor <accessor or unknown>); it is read-only and ends by itself within 32 days`. All callers
   (`vault_app_token.sh:110, 142, 175`, `shopping_cart.sh:654, 704, 739, 742`) use it. The texts "was revoked" and "the new one revoked" appear only after a successful revoke. The return code
   of the switch does not depend on the revoke.
3. **Unknown mode.** `HUB_VAULT_CSS_AUTH` other than `token` or `kubernetes` stops before any cluster call, return 1, and names the variable and the two allowed words.
4. **Key check.** `_vault_app_token_validate` reads the keys line by line, and asks for capabilities once per key: the answer must contain `read` and nothing besides `read` and `list`.
   This replaces the single check on `minio/credentials`.
5. **Limited means limited.** `_vault_app_token_is_limited` also refuses a token with a non-empty `identity_policies`.
6. **Sync proof.** `_vault_app_sync_rule_state` prints the Ready field first and the time second, so an empty time cannot shift the fields. One second passes between reading the old times and the
   forced sync.
7. **Nothing switched, nothing saved.** When the External Secrets CRD or deployment is absent, `_hostinger_reconcile_vault_cluster_store` still returns 0 for a refresh, and sets
   `_HOSTINGER_STORE_SKIPPED=1` (0 otherwise). The failover (`vault.sh:1383-1397`) then says that nothing was switched, keeps the saved profile and returns 1.
8. **Trace guard.** `_shopping_cart_seed_token_ensure` turns tracing off before its first line, not after it.
9. **Kubernetes mode.** After a successful switch in this mode, look whether `secrets/vault-token` exists on the app cluster. If it does, print
   `[acg-up] WARNING: Secret secrets/vault-token is still on <context> and no longer used; remove it with: kubectl --context <context> -n secrets delete secret vault-token`.
   Never read its value, never delete it; a failed lookup is a warning too, and the return code stays 0.
10. **Tests.** The writer test also finds `kubectl -n secrets create secret`, options before the verb, `apply`, `_kubectl`, and a manifest with `kind: Secret` and `name: vault-token`.
   Remove the line in `vault_app_token.bats:398` that does nothing.

## Files

| File | Change |
|---|---|
| `scripts/plugins/vault_app_token.sh` | 1, 2, 4, 5, 6 |
| `scripts/plugins/shopping_cart.sh` | 1, 2, 3, 8, 9 |
| `scripts/lib/providers/k3s-hostinger.sh` | 7 |
| `scripts/plugins/vault.sh` | 7 |
| `scripts/tests/plugins/vault_app_token.bats` | 10, tests 1 to 8 and 12 |
| `scripts/tests/plugins/vault_app_token_integration.bats` | tests 9 and 10 |
| `scripts/tests/plugins/vault_failover.bats` | test 11 |
| `CHANGELOG.md` | one line |

## Contract readers

- `HUB_VAULT_CSS_AUTH`: written by `scripts/etc/vault/vars.sh:105` (`token` or `kubernetes`) and by an operator's environment; read by `shopping_cart.sh:749`. Unset still means `token`.
- `_hostinger_reconcile_vault_cluster_store`: called by `vault.sh:1385` (reads the new flag) and `k3s-hostinger.sh:1239` (unchanged).
- The saved profile file: written by `vault.sh:1392-1394`, read by `scripts/etc/vault/vars.sh:60-88`. Format unchanged.

## Tests

1. `a kubectl call that never answers ends the switch with a message` (one case each for exec, replace and get; limit 1 second; control: a slow but working call passes)
2. `a switch that works but cannot cancel the old token returns 0 and warns with its accessor`
3. `a rollback that cannot cancel the new token does not say it was revoked` (control: a working revoke says so)
4. `an unknown login mode stops before any cluster call` (`TOKEN`, `kube`, empty string is `token`)
5. `a token that can write any needed key is refused` (write right planted on the first, a middle and the last key)
6. `a key name with a space or a star is checked as one key`
7. `a token with identity policies is not treated as limited`
8. `a ready rule without a refresh time, and two refreshes in the same second, are judged correctly`
9. `the seed credential loader shows no token when called by itself under set -x`
10. `a refresh without External Secrets still returns 0 and marks that nothing was switched`
11. `a failover that switched nothing keeps the saved profile and returns 1`
12. `a switch in kubernetes mode warns about a left-over vault-token and does not read or delete it` (control: no warning when the Secret is absent)

The writer test keeps its name and gets one planted writer per form. Stubs run the command they receive and compare by position.

## Acceptance

```yaml
must:
  - id: RF-M1
    text: "Every cluster call of the switch ends within its limit, and the result follows the plan's failure table."
  - id: RF-M2
    text: "A token that could not be cancelled is reported with its accessor; a switch that worked still returns 0."
  - id: RF-M3
    text: "Only a token that reads the needed keys, writes none of them and has no extra policy is stored or treated as limited."
must_not:
  - id: RF-N1
    text: "The output says a token was revoked when the revoke failed (red on pre-fix)."
  - id: RF-N2
    text: "An unknown mode, or a cluster without External Secrets during a failover, is reported as a successful switch or saved as the new profile (red on pre-fix)."
  - id: RF-N3
    text: "A hanging kubectl call blocks the switch forever (red on pre-fix)."
evidence:
  - id: RF-E1
    proves: [RF-M1, RF-M2, RF-M3, RF-N1, RF-N2, RF-N3]
    kind: offline
    intent: "Shows that the Vault login switch never hangs, never claims something it did not do, and refuses a login that can do more than read the needed secrets."
    text: "Tests 1 to 12 in bash 5 and, for vault_app_token.bats, bash 3.2; red on pre-fix; one mutant per change; and the switch against a throwaway Vault 1.18.3, with one failed cancel."
  - id: RF-E2
    proves: [RF-M1, RF-M2]
    kind: live
    intent: "Shows on Hostinger, after the hub update, that the switch to the limited login works and all secrets still sync."
    text: "One refresh started by the operator: return code 0, the stored token is limited, every ExternalSecret that was Ready is Ready again with a new refresh time."
interface:
  - scripts/plugins/vault_app_token.sh
  - scripts/plugins/shopping_cart.sh
  - scripts/lib/providers/k3s-hostinger.sh
  - scripts/plugins/vault.sh
```

## Rules for the worker

Write the 12 named tests first, with bodies that run the changed functions; a test that does not call them does not count. Run only the three bats files above, `shopping_cart.bats`, `shopping_cart_seed_idempotent.bats`, `provider_contract.bats`, `bats_negation_lint.bats` and
`shellcheck -S warning` on the four scripts; not `make test` or `make test-pytest`. No bats line starts with `! `. At the end put the pre-fix scripts back temporarily, run the
new tests, list which go red, then restore your fixed scripts. The final state is the fix.

## What NOT to do

- No live cluster commands, no Keychain reads, no real token in a test.
- Do not change the policy text, the fixed key list, the token period, the failover thresholds or the seeded values.
- Do not remove an old root token when a step before the store fails: the cluster would lose every secret sync.

## Fix record

**Fix commit:** `34f29e76`

(Luna, two rounds; Claude replaced the time-limit helper with a simpler one).
Checks by Claude, m4, 2026-12-13: 59 test files in bash 5, 1,155 ok, 0 failed; 12 of 12 new tests red on the code before the fix; each change broken on purpose was caught, except one break that changes nothing; a throwaway Vault 1.18.3 with a working
cancel, a refused cancel (warning, switch completes), a hanging call (stops after the limit, old login stays) and an unknown mode. `vault.sh` cannot be loaded by bash 3.2 (`declare -A`), before and after this fix, so two of the test files run
in bash 5 only.
