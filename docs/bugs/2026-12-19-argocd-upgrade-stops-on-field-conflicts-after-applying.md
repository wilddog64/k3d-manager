# `make argocd-upgrade` reports failure on two field conflicts, after most of the upgrade is already applied

**Status:** LIVE-VERIFIED — 2026-12-20: the operator's repair on the hub (FC-E2): preview without conflict, release `deployed` (revision 6), still v3.5.13, login works, 31 of 31 apps healthy, Hermes reads them (10:11 PST, after the upgrade). Left as a follow-up: part A step 2, `shopping-cart-infra` deletes its copy of the policy
**Fix commit:** `f3b5db96`
**Live evidence:** 2026-12-20 · run operator-argocd-repair-0943-pst · env hub-m5 · scenario failed-release-repaired · commit f3b5db96 · proves fix
**Live evidence detail:** `docs/captures/2026-12-20-argocd-live-repair/README.md`
**Earlier status:** `f3b5db96` 2026-12-19 (part A step 1 and part B; Luna, three correction rounds; Claude's real trial on a throwaway cluster: conflict named with its owner, nothing changed, failed release repaired, second run good). Open: part A steps 2 and 3 in `shopping-cart-infra`, then the live repair (FC-E2). Fix spec rev 2, proven on a throwaway cluster, Neon's review folded in (`docs/reviews/2026-12-19-argocd-field-conflicts-neon.md`), FC-E1 approved
**Priority:** P2 (proposed)
**Severity:** Medium
**Branch:** `k3d-manager-v1.51.0`
**Implementer:** Luna (part B and part A step 1); **Verifier:** Claude
**Intent approval words:** "approved" (operator, 2026-12-19, to "Do you approve this check, so Luna can build the Helm repair: 'Claude shows on a throwaway cluster that the upgrade command finds a conflict before it changes anything, and repairs an upgrade that was left half finished'?"; FC-E1). FC-E2 and every live step are asked separately.
**Intent approved:** operator, 2026-12-19
**Introduced by:** pre-existing
**Should have been caught by:** spec
**Introducing change reviewed:** unknown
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

## Fix, part A: one value for each field (two repositories, in this order)

1. `bin/cluster-up:1587-1591`: no longer apply `argocd-rbac-cm.yaml`; correct the comment. `argocd-cm.yaml` and the patch after it stay: the hub showed no conflict on `argocd-cm`, the patch sets the chart's URL and login settings, and the check in part B finds a later difference.
2. Only when 1 is on the hub: `shopping-cart-infra` deletes `argocd/config/argocd-rbac-cm.yaml` and its line in `docs/architecture.md` (older scripts read the file). Our chart values hold the policy, with the Hermes lines.
3. `shopping-cart-infra`, `argocd/config/argocd-secret.yaml`: template labels `app.kubernetes.io/instance: argocd` and `app.kubernetes.io/component: server`, as the chart sets them. The same file is used by `hub_recovery.sh:172` and `bin/hub-new:57,144`, which need no change.

Steps 2 and 3 follow the spec and branch rules of that repository. Luna's task is step 1 and part B.

## Fix, part B: `scripts/plugins/argocd.sh`

1. **Shared values helper.** Take the rendering of `values.yaml.tmpl` out of `_argocd_helm_deploy_release` into one function: file from `mktemp`, mode 0600, the same list of allowed variables for `envsubst` as today (without the list, `$oidc` would be lost). Every caller removes the file on every way out; no `trap … RETURN`.
2. **Look before changing**, `_argocd_upgrade_trial_apply`, in `--dry-run` and before every real upgrade:
   - `_helm template "$release" "$ARGOCD_HELM_CHART_REF" -n "$namespace" --version "$target" --is-upgrade --no-hooks` with the same `--set-string` values, image tag and values file as the upgrade; plus `--api-versions monitoring.coreos.com/v1` when the CRD `servicemonitors.monitoring.coreos.com` exists. Into a second 0600 temporary file. Its exit code is checked by itself; an empty result is an error.
   - `_kubectl --no-exit -n "$namespace" apply --server-side --dry-run=server --field-manager=helm -f <file>`.
   - Conflict or any other error: end with 1 before the upgrade. Print only `kubectl`'s error text, without its advice to use `--force-conflicts`. Never print the rendered chart or put it in the snapshot folder: it contains Secret objects.
3. **Repair a failed release.**
   - Read `helm history "$release" -n "$namespace" -o json`. No answer, no valid JSON or an empty list: refuse.
   - Accept only the state `deployed`, or `failed` when the history has a `deployed` revision. Refuse every other state, and any history entry that is `pending-*` or `uninstalling`.
   - `revision` and `previous` come from the newest `deployed` entry of the history (today: from the newest entry, which is the failed one). They go into `metadata.json` and every rollback hint.
   - `already at` ends the command only when the state is `deployed`.
   - When repairing, print the applications that are not `Synced` and `Healthy` before the upgrade: the check afterwards does not count them as worse.
4. **Honest message after a Helm error.** Read the images of the five parts. Say "Helm reported an error, but <n> of 5 parts already run <version>", or that the images could not be read. Then: "fix the cause and run the command again". The rollback hint comes last and names the version that it brings back.
5. No `--force-conflicts`, `--take-ownership` or `--force`.

## Files

| File | Change |
|---|---|
| `scripts/plugins/argocd.sh` | part B |
| `bin/cluster-up` | part A, step 1 |
| `scripts/tests/plugins/argocd_upgrade.bats` | tests below |
| `scripts/tests/bin/cluster_up_argocd_policy.bats` | new, test 10 |
| `docs/howto/hub-argocd-upgrade.md` | the check, the repair, the new message |

## Tests

The stub for `kubectl apply` answers with the conflict text of `docs/captures/2026-12-19-argocd-field-conflict-trial/README.md`; `helm history` with the shape recorded there. Non-final `[[ ]]` end with `|| false`.

1. A conflict stops the real upgrade: exit 1, no `helm upgrade` call, object, field and owner in the output, no `--force-conflicts` in it.
2. The same with `--dry-run`.
3. `helm template` fails, gives nothing, or `kubectl` fails without a conflict: exit 1, no `helm upgrade`, no line of the rendered chart (canary) in the output or the snapshot folder, no temporary file left.
4. The arguments of the trial apply: all flags of B2; the values file holds `$oidc.keycloak.clientSecret`; with and without the CRD.
5. State `failed`, same chart, wanted image already running: `helm upgrade` is called and the command ends well (control: state `deployed` ends with `already at`).
6. `failed` without an earlier `deployed`; `pending-upgrade`, `pending-install`, `pending-rollback`, `uninstalling`, `uninstalled`, `superseded`, `unknown`; a `pending-upgrade` entry in the history; history fails, is empty or no JSON: refused, no `helm upgrade`.
7. State `failed` at revision 5 with 4 `deployed`: `metadata.json` and the hint name 4; `previous` is the chart of revision 4.
8. Helm fails with five, two and no parts on the wanted version, and with unreadable images: the message says so, and the rollback hint is the last line.
9. The existing test "dry run snapshots baseline without upgrade or apply" keeps its meaning: no `helm upgrade`, no `kubectl apply` without `--dry-run=server`, and one with it.
10. `bin/cluster-up` does not name `argocd-rbac-cm.yaml` and still applies `argocd-cm.yaml`.

Mutants for the verifier: FC-a trial apply left out of the real upgrade (1); FC-b left out of the dry run (2); FC-c exit code of `helm template` ignored (3); FC-d `--dry-run=server` dropped (9); FC-e `--no-hooks`, `--is-upgrade`, `-n` or the field manager dropped (4, one each); FC-f `already at` not tied to `deployed` (5); FC-g earlier `deployed` not required (6); FC-h `pending-*` in the history accepted (6); FC-i revision from the failed entry (7); FC-j fixed text "0 of 5" (8); FC-k `--force-conflicts` added (1 or 4).

## Contract readers

- `argocd/config/argocd-rbac-cm.yaml`: read only by `bin/cluster-up:1591`.
- `argocd/config/argocd-secret.yaml`: `scripts/plugins/hub_recovery.sh:172`, `bin/hub-new:57,144`.
- `_argocd_helm_deploy_release`: `argocd_upgrade` and `deploy_argocd`; what a first install does stays as it is.
- `metadata.json`: written by `argocd_upgrade`; nothing in the repository reads it.

## Live repair on the hub (operator; each step asked separately; after part A step 1 and part B are on the hub)

1. Update `shopping-cart-infra` on m5 and apply the corrected External Secret; wait until `argocd-secret` carries the two new labels. Read labels only, never data.
2. Give the policy its one value: render the ConfigMap `argocd-rbac-cm` with `helm template` from the chart and our values, and pass only this object to `kubectl apply -n cicd -f -`. Exact command in the how-to, tried on the throwaway cluster first.
3. `make argocd-upgrade DRY_RUN=1`: no conflict. Then `make argocd-upgrade`: release `deployed`, still v3.5.13.
4. Log in through Keycloak once; Hermes reads the applications.

If External Secrets or the policy step run again in between, they write the same values.

## Acceptance

```yaml
must:
  - id: M1
    text: A conflict is found before anything changes, with object, field and owner.
  - id: M2
    text: A release left failed by such a conflict is repaired by running the command again.
  - id: M3
    text: A new hub gets the access rules from one place only, with the Hermes lines.
must_not:
  - id: N1
    text: The upgrade changes the cluster when the trial apply reports a conflict or fails.
    red_on_prefix: test with a conflict in the trial apply, red on the code before the fix
  - id: N2
    text: After a Helm error the command advises a rollback without saying what runs.
    red_on_prefix: test of the message, red on the code before the fix
  - id: N3
    text: The command forces ownership, accepts a release in an unclear state, or prints the rendered chart.
    red_on_prefix: mutants FC-g, FC-h and FC-k red on tests 1, 4 and 6; canary in test 3
evidence:
  - id: FC-E1
    proves: [M1, M2, M3, N1, N2, N3]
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
