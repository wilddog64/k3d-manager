# The Hostinger app cluster runs an unused ArgoCD v2.14.2 with full cluster rights and no more security fixes

**Status:** OPEN — captured 2026-12-19 (Claude); not classified, not triaged; operator chose removal 2026-12-19, fix spec rev 2 (Claude), Neon's review folded in (`docs/reviews/2026-12-19-remove-unused-argocd-neon.md`); intents approved 2026-12-19; step 1 landed `2c8231f9` (HA-E1 done: 194 tests, 7 breaks red), not live: the copy still runs on Hostinger until the live order below
**Priority:** P2 (proposed; a security finding is never below P2)
**Classified:** P2 by Neon (gemini-4-neon-medium, blind, doc only), 2026-12-20 — agrees: "Unused EOL ArgoCD with cluster-admin rights and known CVEs inside cluster; not publicly exposed."
**Triage:** carry → v1.51.1 — operator, groom 2026-12-20 (debt release: "cleanup all our debt than move on to next") (was v1.52.0; bug batches go in a patch release, operator, 2026-12-23)
**Waiting on:** live check — since 2026-12-19
**Branch:** `k3d-manager-v1.51.1`
**Implementer:** Luna; **Verifier:** Claude; builds after `argocd-image-patch-luna` has landed (same file `scripts/plugins/argocd.sh`)
**Intent approval words:** "Approved" (operator, 2026-12-19, to "Do you approve these two checks for removing the unused ArgoCD, so Luna can build the code change after the security patch is merged?"; HA-E1 and HA-E2; every live step is asked separately)
**Intent approved:** operator, 2026-12-19
**Introduced by:** pre-existing (Helm chart argo-cd 7.8.1, installed about 150 days ago by the hub's `platform-helm` ApplicationSet)
**Should have been caught by:** none (nothing checks the ArgoCD version on app clusters; the daily advisory check planned in `docs/plans/argocd-ha-zero-downtime-upgrade.md` A6 should cover it)
**Introducing change reviewed:** unknown
**Prior art:** exact-slug glob, `ls docs/bugs docs/issues | grep -i argocd` — related, not the same: `docs/bugs/2026-12-19-hub-argocd-lacks-security-fixes-since-v3-5-5.md` (hub), `docs/bugs/2026-10-22-acg-appsets-applied-to-hostinger-argocd-from-current-context.md` (the two stray ApplicationSets below). `make find-similar-docs` not run

## What was found

Claude, m4, read only, context `ubuntu-hostinger`, 2026-12-19 about 10:30 PST.

| Question | Answer |
|---|---|
| Version | `quay.io/argoproj/argocd:v2.14.2`, chart 7.8.1, namespace `cicd`, 9 pods, about 230 MiB of memory |
| Who installed it | The hub: tracking id `ubuntu-hostinger-platform`, from `scripts/etc/argocd/applicationsets/platform-helm.yaml`; `selfHeal: true`, `prune: false` |
| What does it manage | **Nothing:** 0 Applications. Two stray ApplicationSets, 80 days old (`grafana-dashboards-acg`, `observability-acg`), that generate none. The Hostinger apps are deployed by the hub's own ArgoCD |
| Reachable from outside | Not by a route or a service: only ClusterIP services, no Ingress, no VirtualService |
| Reachable from inside | Yes, from every pod: `cicd` has no NetworkPolicy |
| Rights | ClusterRole `argocd-ubuntu-hostinger-application-controller` allows every verb on every resource |
| Login | The built-in `admin` account is on and `argocd-initial-admin-secret` still exists; anonymous access is not enabled |

Advisories of `argoproj/argo-cd` (read through `gh api` the same day): the fixes of 2026-10-07, 2026-11-20, 2026-11-24 and 2026-12-15 exist for 3.x only; the last 2.14 release is v2.14.21 of 2025-11-04. v2.14.2 is in the affected range of, among
others, "A single unauthenticated request crashes the API server" (high), the unauthenticated webhook crashes fixed in 2.14.20 (high), and "A Kustomize remote ref can run commands in the repo-server" (critical).

## Risk

Low chance, high damage: an attacker needs a foothold in a pod on Hostinger first. From there this ArgoCD is an extra way to rights over the whole cluster. It brings no benefit in return.
With the hub's patch (v3.5.13) done, this would be the oldest ArgoCD we run.

## Options (operator)

1. **Remove it (recommended).** Nothing uses it, and it frees about 230 MiB. `platform-helm` must stop selecting Hostinger first, or the hub installs it again.
2. Upgrade it to the hub's version and patch it with every hub upgrade: twice the work for a program without a task.
3. Leave it, with a NetworkPolicy that blocks all traffic to it: the rights and the old version stay.

**Decision:** "approved" (operator, 2026-12-19, to "Which do you choose for the unused ArgoCD on Hostinger: A, B or C?"). Claude read it as A, remove it, the recommended option, and said so. It covers writing the plan only; no live step is approved.

## Findings for the spec (Claude, m4, 2026-12-19, read only)

**What the removal deletes.** 140 resource types plus Secret names were searched on `ubuntu-hostinger` for the tracking id `ubuntu-hostinger-platform:`; all were readable. 43 resources in `cicd` and 6 cluster-wide
(3 ClusterRoles, 3 ClusterRoleBindings) carry it, and all belong to ArgoCD. **None is in another namespace.** This must be checked again right before the live step: until 2026-07 this Application also
tracked shop services (`docs/issues/2026-07-02-ubuntu-hostinger-platform-reconciles-stale-shopping-cart-resources.md`), and deleting it then would have deleted them.

**How the hub deletes it** (argo-cd source at v3.5.5, the hub's version):
- An Application made by an ApplicationSet gets the resources finalizer unless `preserveResourcesOnDeletion` is set (`applicationset/utils/utils.go:299-301`); `platform-helm.yaml` does not set it. So deleting the Application
  deletes its resources; `prune: false` concerns syncs. Whether the live Application has the finalizer was not read (m4 cannot reach the hub).
- CRDs and resources with `helm.sh/resource-policy: keep` are skipped (`controller/appcontroller.go:1333-1342`); the three `argoproj.io` CRDs stay.

**Left behind, to remove by name:** Secrets `argocd-initial-admin-secret` and `argocd-redis` (no tracking id), ApplicationSets `grafana-dashboards-acg` and `observability-acg` (no finalizer, no Applications).
**Must stay:** `argocd-manager` (ServiceAccount in `kube-system`), `argocd-manager-role` and its binding: the hub's access to Hostinger.

**Order.** The code change must reach the hub first: `make refresh CLUSTER_PROVIDER=k3s-hostinger` applies `platform-helm.yaml` again (`scripts/lib/providers/k3s-hostinger.sh:974-1012`). Reapplying never deletes a retired ApplicationSet, so the live one needs its own step.

**Sandboxes get the same copy.** `register_app_cluster` labels every remote cluster `environment: dev` by default (`scripts/plugins/argocd.sh:1766-1770`), and `bin/cluster-up:1044-1047` creates the `argocd-redis` Secret for it. No reader of a sandbox's own ArgoCD was found in `bin`, `scripts` or `Makefile`.

**Readers of `platform-helm` and its labels** (grep, tests excluded):

| Place | Use |
|---|---|
| `scripts/plugins/argocd.sh:92` | bootstrap counts as ready only if the ApplicationSet exists |
| `scripts/plugins/argocd.sh:1768` | writes the three labels |
| `scripts/lib/providers/k3s-hostinger.sh:938,977` | refresh annotates the Application and applies the ApplicationSet |
| `bin/cluster-preflight:63,80-86,236,525` | renders and applies a copy |
| `bin/cluster-up:1044-1047` | Redis Secret on the sandbox |
| `bin/k3dm-webhook:525-546,1033-1058`, `scripts/lib/webhook/lifecycle.py:250-293` | `/argocd-upgrade` changes only this copy's chart version; stage `infra` finds no cluster |
| `scripts/etc/argocd/platform-ops/cve-scan.sh:34-92,164-190` | stages `dev` and `prod` patch the chart label; without one they skip |
| `scripts/lib/providers/k3s-oci.sh:621-669` | descoped provider |
| `platform-ops/prometheusrule.yaml:37,50`, `grafana-dashboard-argocd.yaml:79,93,109` | match the Application's name by pattern; without it they show and alert nothing; step 2 |

No other ApplicationSet selects on `environment`.

**Scope decision:** "Yes" (operator, 2026-12-19, to "Should the plan also stop installing this unused ArgoCD on your AWS sandboxes, and then remove the Slack command `/argocd-upgrade`?").

## Two steps, and why in this order

A refresh registers the cluster again (`k3s-hostinger.sh:1301`, `:222`) with `kubectl apply`, which drops labels that are no longer written. While the live `platform-helm` ApplicationSet exists, a cluster without the `environment` label leaves its list,
and the hub deletes the Application and everything it installed, unasked and unchecked. So the labels stay until the live ApplicationSet is gone.

- **Step 1 (this spec):** nothing in the repo creates `platform-helm` any more; then the operator deletes the live one.
- **Step 2 (own spec, after HA-E2):** remove the three labels, `/argocd-upgrade` with its API route, the chart stages of `cve-scan.sh`, the `platform` part of the name patterns in `prometheusrule.yaml:37`, `:50` and `grafana-dashboard-argocd.yaml:79`, `:93`, `:109` with `argocd_metrics_servicemonitor.bats` and `docs/howto/argocd-alerts.md:31`, and the leftovers in `bin/cluster-preflight:132`, `:194-198`, `:604`. `make argocd-upgrade` (the hub) stays.

## Change (step 1)

1. Delete `scripts/etc/argocd/applicationsets/platform-helm.yaml`. `_argocd_deploy_applicationsets` finds files by glob, so it needs no change.
2. `scripts/plugins/argocd.sh:92`: drop `applicationset/platform-helm` from `required_resources`.
3. `scripts/lib/providers/k3s-hostinger.sh`: drop `platform-helm.yaml` from the list (`:977`), correct the message (`:1015`), drop the annotate of `<context>-platform` (`:938-939`).
   `_hostinger_clear_stale_platform_tracking_ids` otherwise stays: it protects shop resources until the Application is gone.
4. `bin/cluster-preflight`: remove `_cluster_preflight_render_platform_appset`, its call, its apply, `PREFLIGHT_PLATFORM_APPSET_NAME` and its delete. The two `delete application` lines in the cleanup stay, for leftovers of older runs.
   `PREFLIGHT_PROJECT_NAME` (an AppProject) stays.
5. `bin/cluster-up:1043-1052`: remove the `argocd-redis` block, including the creation of `cicd` on the sandbox.
6. `docs/architecture/shopping-cart-deployment.md:77`, `:122`: remove the entry.
7. `register_app_cluster` is **not** changed. `k3s-oci.sh` is descoped and not changed.

## Files

- `scripts/etc/argocd/applicationsets/platform-helm.yaml` (deleted)
- `scripts/plugins/argocd.sh`
- `scripts/lib/providers/k3s-hostinger.sh`
- `bin/cluster-preflight`
- `bin/cluster-up`
- `docs/architecture/shopping-cart-deployment.md`
- `scripts/tests/plugins/argocd.bats` (`:144-166`: exactly 3 calls, `KUBECTL_EXIT_CODES=(0 0 1)`; new tests 1, 4)
- `scripts/tests/lib/provider_contract.bats` (`:553` 5 becomes 4, `:569-570`, `:583`, `:615` 4 becomes 3, `:695`; new test 2)
- `scripts/tests/bin/cluster_preflight_pin_guard.bats` (`:11`, `:23`; new test 3)
- `scripts/tests/bin/cluster_up.bats` (new test 5)

## New tests

1. `the app clusters get no ArgoCD of their own` (`argocd.bats`): no file in `applicationsets/` has both `chart: argo-cd` and an ApplicationSet kind; control: the same search finds `kind: ApplicationSet` in `services-git.yaml`.
2. `a Hostinger refresh does not apply platform-helm` (`provider_contract.bats`): exit status 0 (checked first; HA-b stops with 1 because the file is gone) and the rendered output lacks `name: platform-helm`; control: it has `name: services-git`.
3. `preflight applies no platform-helm clone` (`cluster_preflight_pin_guard.bats`): the apply log lacks `platform-helm.yaml`; control: it has `observability-acg.yaml`.
4. `registration keeps the environment label until step 2` (`argocd.bats`): the rendered Secret still has `environment`, `argocd-chart-version`, `argocd-replicas`.
5. `cluster-up creates no ArgoCD secret on the sandbox` (`cluster_up.bats`): `argocd-redis` and `create namespace cicd --context ubuntu-k3s` are absent from `bin/cluster-up`; control: `Step 10b/14` is present.

Mutants for the verifier: HA-a (file restored) red on 1; HA-b (list entry restored) red on 2; HA-c (preflight apply restored) red on 3; HA-d (labels removed) red on 4; HA-e (Redis block restored) red on 5;
HA-f (`required_resources` entry restored) red on the changed test at `argocd.bats:144`.

## Contract readers

The table above lists every reader of `platform-helm` and its labels. Writer of the ApplicationSet: the template, through `argocd.sh:1606`, `k3s-hostinger.sh:974` and `cluster-preflight:525`; all three stop. Label readers keep working because the labels stay.

## Rules

bash 3.2 and bash 5; shellcheck clean; LF endings; no change outside `## Files`; `run !` for negative checks, never `set +e` in a test.

## What NOT to Do

- Do not run `kubectl`, `helm` or `make` targets against a cluster.
- Do not remove or rename the cluster Secret labels, `/argocd-upgrade`, the `argoproj.io` CRDs, or anything named `argocd-manager`.
- Do not change `memory-bank/`, `CLAUDE.md`, `AGENTS.md` or `GEMINI.md`. Do not commit with `--no-verify`. No PR.

## Definition of Done

- [ ] Changes 1-6, 5 new tests green, the changed suites green in both shells, shellcheck clean; report the files changed.

## Live order (operator on m5, one step at a time, each asked separately)

0. The change is on the hub, and no sandbox is running.
1. **Claude, read only, from m4:** repeats the tracking-id search. Any resource outside `cicd`, or any cluster-wide one that is not `argocd-ubuntu-hostinger-*`: stop.
2. Operator, read only: list the Applications owned by `platform-helm`. Expected: exactly `ubuntu-hostinger-platform`, with the finalizer `resources-finalizer.argocd.argoproj.io`. **Finalizer missing: stop**, the delete would leave all 49 resources running.
   **Another Application: stop.** A stale sandbox registration (`ubuntu-k3s-platform`) would hang while deleting, because its cluster is gone; clean up that registration first, then start again at 1. Save the health of all Applications.
3. Operator: `kubectl --context k3d-k3d-cluster -n cicd delete applicationset platform-helm`. The command returns at once; the rest follows in the background.
   **Wait** until the Application `ubuntu-hostinger-platform` is gone from the hub (operator) and no `argocd-*` pod is left in `cicd` on Hostinger (Claude, from m4). Not done after 10 minutes: stop and look, remove no finalizer by hand.
4. Operator, only after 3 is complete. **The same four names exist on the hub, and m5 uses the hub by default: never run these without `--context ubuntu-hostinger`.**
   - `kubectl --context ubuntu-hostinger -n cicd delete applicationset grafana-dashboards-acg observability-acg`
   - `kubectl --context ubuntu-hostinger -n cicd delete secret argocd-initial-admin-secret argocd-redis`

   Namespace and CRDs stay.
5. Claude, read only: no ArgoCD pod on Hostinger; `argocd-manager` still there. Operator: every other Application as healthy as in 2, then one `make refresh CLUSTER_PROVIDER=k3s-hostinger` that does not bring it back.

**Back:** check out the previous template and apply it on the hub; the chart installs again. No data is lost: this ArgoCD has no Applications and no volume.

## Acceptance

```yaml
must:
  - id: M1
    text: Nothing in the repo installs an ArgoCD on an app cluster, Hostinger or sandbox.
  - id: M2
    text: The unused ArgoCD is gone from Hostinger and stays gone after a refresh, and the hub still manages every Hostinger app.
must_not:
  - id: N1
    text: A Hostinger refresh, an ApplicationSet reapply or a preflight applies platform-helm again.
    red_on_prefix: tests 1, 2 and 3 red on the current code
  - id: N2
    text: Registering a cluster drops the labels while the live ApplicationSet can still exist, so the hub deletes the Application without a check.
    red_on_prefix: invariant; mutant HA-d red on test 4
  - id: N3
    text: The hub counts as not ready because platform-helm is missing.
    red_on_prefix: the changed test at argocd.bats:144 red on the current code
evidence:
  - id: HA-E1
    proves: [M1, N1, N2, N3]
    kind: offline
    how: "tests 1-5, the changed suites and mutants HA-a..HA-f, run by Claude in bash 5 and 3.2"
    intent: "Claude shows with tests that nothing installs the extra ArgoCD on Hostinger or a sandbox any more, and that an ordinary refresh cannot delete anything by surprise."
  - id: HA-E2
    proves: [M2]
    kind: live
    how: "live order 1-5; operator runs the deletes, Claude checks before and after, read only"
    intent: "You delete the unused ArgoCD from Hostinger after Claude has checked that only its own parts will go. Afterwards your shop works as before, the hub still manages every app, and the next refresh does not bring it back."
interface: []
```
