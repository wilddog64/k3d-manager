# `make argocd-upgrade` reports failure on two field conflicts, after most of the upgrade is already applied

**Status:** OPEN — 2026-12-19 (Claude); fix spec rev 1, proven on a throwaway cluster, not reviewed yet
**Priority:** P2 (proposed)
**Severity:** Medium
**Introduced by:** pre-existing
**Should have been caught by:** spec
**Introducing change reviewed:** unknown
**Waiting on:** operator decision — since 2026-12-19
**Prior art:** `docs/issues/2026-06-29-argocd-helm-ssa-conflict-sso-cm.md` (same conflict on `argocd-rbac-cm`, found by name search) — known since June, not carried into `argocd_upgrade`

## Evidence (hub, operator's run on m5 read from the terminal; page probe from m4, every 2 to 3 s)

- 16:57:50 PST `make argocd-upgrade` started; ended after 47 s with `helm failed; rollback hint: helm rollback argocd 4 -n cicd`.
- Helm named two objects in namespace `cicd`:
  - Secret `argocd-secret`: labels `app.kubernetes.io/component` and `app.kubernetes.io/instance`, owned by `externalsecrets.external-secrets.io/argocd-oidc-secret`.
  - ConfigMap `argocd-rbac-cm`: `.data.policy.csv`, owned by `kubectl-client-side-apply`.
- The public page: `v3.5.5` until 16:59:24, HTTP 502 from 16:59:26 to 16:59:33, `v3.5.13` from 16:59:35.

## Cause

1. Helm v4.3.3 `pkg/kube/client.go:575-655` collects update errors and goes on with the other objects. So the images changed although the command failed. It returns before it deletes objects that left the chart.
2. Three writers disagree. The External Secret in `shopping-cart-infra` (`argocd/config/argocd-secret.yaml`) sets other labels on `argocd-secret` than the chart. `bin/cluster-up:1589-1591` applies the `argocd-rbac-cm.yaml` of that repository, which lacks the three Hermes lines of our `values.yaml.tmpl`.
3. The trial cluster had neither of these writers, so it passed (`docs/captures/2026-12-19-argocd-upgrade-trial/README.md`).

## Effect

- All five parts run v3.5.13 and no app is unhealthy (read on the hub, 17:02 PST).
- The command stopped before its own checks, and Helm revision 5 is `failed` (revision 4 still `deployed`). `argocd_upgrade` refuses a release that is not `deployed`, so the next upgrade is blocked until this is repaired.
- Running the printed rollback would bring back v3.5.5 and its known holes. The hint is wrong for this case.

## Proof

`docs/captures/2026-12-19-argocd-field-conflict-trial/README.md`: failure and repair on a throwaway cluster.

## Fix, part A: one value for each field (two repositories)

1. `shopping-cart-infra`, `argocd/config/argocd-secret.yaml`: template labels `app.kubernetes.io/instance: argocd` and `app.kubernetes.io/component: server`, as the chart sets them.
2. `shopping-cart-infra`: delete `argocd/config/argocd-rbac-cm.yaml` and its line in `docs/architecture.md`. The chart values of this repository hold the policy, with the Hermes lines.
3. `bin/cluster-up:1587-1591`: no longer apply `argocd-rbac-cm.yaml`. `argocd-cm.yaml` stays.
4. A test compares the two labels in the External Secret with the chart's when the other checkout is present, and checks that `cluster-up` does not write `argocd-rbac-cm`.

## Fix, part B: `argocd_upgrade` (`scripts/plugins/argocd.sh:413-500`)

1. **Look before changing.** Before the upgrade and in `--dry-run`: render with the same arguments as the real upgrade, pass it on standard input to `kubectl apply --server-side --dry-run=server --field-manager=helm -f -`. On a conflict: stop, change nothing, name object, field and owner. Any other error of this step also stops.
2. **A failed release can be repaired.** Accept the state `failed` when an earlier revision is `deployed`. `already at` must not end the command while the release is `failed`.
3. **Honest message after a Helm error.** Read the images of the five parts and say which version runs. The rollback hint names the last `deployed` revision, comes last, and says that it brings back the older version.
4. No `--force-conflicts`, no `--take-ownership`.

## Live repair on the hub (operator, after A and B are on the hub; each step asked separately)

1. Apply the corrected External Secret; wait until the labels of `argocd-secret` have changed.
2. Apply the policy once more with `kubectl apply`, now with the chart's text, so that the old owner holds the same value.
3. `make argocd-upgrade DRY_RUN=1`: no conflict. Then `make argocd-upgrade`: release `deployed`, still v3.5.13.
4. Log in through Keycloak once; Hermes reads the applications.

## Acceptance

```yaml
must:
  - id: M1
    text: A conflict is found before anything changes, with object, field and owner.
  - id: M2
    text: A release left failed by such a conflict is repaired by running the command again.
must_not:
  - id: N1
    text: The upgrade changes the cluster when the trial apply reports a conflict or fails.
    red_on_prefix: test with a conflict in the trial apply, red on the code before the fix
  - id: N2
    text: After a Helm error the command advises a rollback without saying what runs.
    red_on_prefix: test of the message, red on the code before the fix
  - id: N3
    text: The command forces ownership, or accepts a failed release that was never deployed.
    red_on_prefix: mutants that add --force-conflicts and that drop the check of the earlier revision
evidence:
  - id: FC-E1
    proves: [M1, M2, N1, N2, N3]
    kind: offline
    how: "unit tests red on the old code, mutants, and trial.sh on a throwaway cluster with the fixed command, by Claude"
    intent: "Claude shows on a throwaway cluster that the upgrade command finds a conflict before it changes anything, and repairs an upgrade that was left half finished."
  - id: FC-E2
    proves: [M2]
    kind: live
    how: "operator runs the live repair steps on m5; Claude compares release state, version, applications and login"
    intent: "You run the repair on m5. Afterwards Helm lists the upgrade as complete, ArgoCD still shows v3.5.13, your login works and every app is healthy."
interface:
  - "make argocd-upgrade [DRY_RUN=1]: stops on a conflict before any change"
```
