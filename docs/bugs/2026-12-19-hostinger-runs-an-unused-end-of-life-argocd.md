# The Hostinger app cluster runs an unused ArgoCD v2.14.2 with full cluster rights and no more security fixes

**Status:** OPEN — captured 2026-12-19 (Claude); not classified, not triaged; operator chose removal 2026-12-19, fix spec not written yet
**Priority:** P2 (proposed; a security finding is never below P2)
**Waiting on:** operator decision — since 2026-12-19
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

No other ApplicationSet selects on `environment`.

## Open question (operator)

Remove the copy on Hostinger only, or stop installing it on sandboxes too? Recommended: both, so `platform-helm` and its labels go completely. The Slack command `/argocd-upgrade` would then have nothing to change and is removed in a second step.
