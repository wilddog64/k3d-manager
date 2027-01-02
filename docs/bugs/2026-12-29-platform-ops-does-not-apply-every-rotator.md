# `make platform-ops` does not apply every credential rotator in its folder

**Status:** LANDED — part 1 on `k3d-manager-v1.52.1`, 2026-12-30, offline tested (six planted mistakes caught); part 2 repaired in v1.52.0
**Fix commit:** 170f26c6
**Priority:** P2
**Introduced by:** pre-existing
**Should have been caught by:** offline test
**Introducing change reviewed:** unknown
**Branch:** `k3d-manager-v1.52.1`
**Policy choice:** operator, 2026-12-30: "yes" to "Should `make platform-ops` only update the Keycloak password job where it already exists?"
**Intent approved:** standing approval, 2026-12-30
**Intent approval words:** all four points hold: one commit undoes it; the build touches no live system; the one choice about a password was made by the operator, see the line above; it repairs a recorded bug
**Worker:** Luna; **Verifier:** Claude
**Prior art:** docs/bugs/2026-11-01-rotators-outside-platform-ops-miss-release-deploy.md — read; same kind of gap, repaired there for Grafana and LDAP only
**Triage:** patch → v1.52.1 (security track)

## What happened

Found by reading the code, 2026-12-29.

1. `scripts/etc/argocd/platform-ops/keycloak-credential-rotator.yaml` lies in the platform-ops folder, but `_argocd_platform_ops_rotators` (`scripts/plugins/argocd.sh`) applies only the ArgoCD, Grafana and LDAP rotators. The Keycloak one is applied only by a full Keycloak deploy (`_keycloak_apply_credential_rotator`), so a refresh of platform-ops does not update it.
2. In the same manifest, a failed write of the old value during a rollback was ignored, so the alert "rollback failed" was not sent.

## Direction

1. Decided: update only, never a first start. See the fix below.
2. Done: the failed write counts as a failed rollback. Two tests run the script of the job with stubs: the alert is sent when the write fails (red on the old manifest), and not sent when the rollback is complete.

## Fix for part 1

1. `scripts/plugins/argocd.sh`, new function `_argocd_apply_existing_keycloak_rotator NAMESPACE`: looks with
   `_kubectl --no-exit -n NAMESPACE get cronjob keycloak-credential-rotator --ignore-not-found -o name`.
   - The look fails: error text, return 1. It is not known, so it is not "absent".
   - Empty answer: `[argocd] Keycloak rotator: not installed here, left alone`, return 2 (see 2). Nothing is applied and no Vault role is written.
   - Found: calls `_keycloak_apply_credential_rotator` and returns its result.
2. `_argocd_platform_ops_rotators`: loads the plugin `keycloak` beside `observability` and `ldap`, and calls
   `_argocd_platform_ops_rotator Keycloak "${KEYCLOAK_NAMESPACE:-identity}" _argocd_apply_existing_keycloak_rotator`. The helper prints
   `Keycloak rotator: applied` also when the job was left alone; so in that case the new function returns 2, and `_argocd_platform_ops_rotator`
   prints for 2 `skipped (not installed)` and returns 0. The other three never return 2.
3. `scripts/plugins/keycloak.sh:181`, `_keycloak_apply_credential_rotator`: a failed apply returns 1 at once and does not go on to the
   Vault role; a failed Vault role returns 1 after its `_err`. A missing manifest stays a no-op. `deploy_keycloak` (line 140) stops when it returns an error.
4. `docs/howto/rotate-service-credentials.md:46`: names Keycloak: updated only where it is installed; the first installation comes from the
   Keycloak deploy, because a first rotation changes the admin password.
5. The line for the changelog is written by Claude after the landing; the worker does not touch that file (another build has it).

What NOT to do: no change in any `*-credential-rotator.yaml`; no command against a real cluster or Vault; no new option to force the first
installation; do not load a plugin a second way; do not git add, commit or push; do not touch `memory-bank/`.

## Files

| File | Change |
|---|---|
| `scripts/plugins/argocd.sh` | items 1 and 2 |
| `scripts/plugins/keycloak.sh` | item 3 |
| `scripts/tests/plugins/platform_ops_rotators.bats` | the new tests |
| `scripts/tests/plugins/keycloak_credential_rotator.bats` | tests for item 3; the existing ones stay as they are |
| `scripts/tests/plugins/argocd_platform_ops_notifications_slack.bats` | only if its stubs need the new plugin; no assertion is removed |
| `docs/howto/rotate-service-credentials.md` | item 4 |

## Contract readers

- `_argocd_platform_ops_rotators`: one caller, `deploy_argocd_platform_ops` (`scripts/plugins/argocd.sh:2338`), reads the return code; unchanged.
- `_keycloak_apply_credential_rotator`: writer of the CronJob and of the Vault role `keycloak-rotation`; callers `scripts/plugins/keycloak.sh:140` (now stops on an error) and the new function.
- CronJob `keycloak-credential-rotator` in `identity`: read by its own manifest and by the new look; name unchanged.

## Acceptance

```yaml
must:
  - id: M1
    text: where the Keycloak rotator exists, platform-ops applies its present manifest and its Vault role
  - id: M2
    text: a failed look, a failed apply and a failed Vault role each make platform-ops end with an error and name Keycloak
  - id: M3
    text: every *-credential-rotator.yaml in scripts/etc/argocd/platform-ops is reached from _argocd_platform_ops_rotators; a planted extra manifest in a scratch copy is red
must_not:
  - id: N1
    text: platform-ops creates the Keycloak rotator or its Vault role where the CronJob does not exist
    red_on_prefix: invariant (the old code never applies it); mutant that skips the look is red
  - id: N2
    text: a look that failed counts as "not installed"
    red_on_prefix: no look before this change, the test for the error fails; mutant that ignores the exit code is red
  - id: N3
    text: after a failed apply the Vault role is written all the same
    red_on_prefix: the old _keycloak_apply_credential_rotator goes on to the Vault role, the test is red
evidence:
  - id: PO-E1
    kind: offline
    proves: [M1, M2, M3, N1, N2, N3]
    command: by Claude - both bats files under bash 5 and bash 3.2 with stubs for kubectl and Vault, each must_not red as named, shellcheck
    intent: "Tests show that make platform-ops updates the Keycloak password job where it is installed, never starts it where it is not, and says so with an error when something fails."
interface:
  - _argocd_apply_existing_keycloak_rotator NAMESPACE   # 0 applied, 1 error, 2 not installed
```
