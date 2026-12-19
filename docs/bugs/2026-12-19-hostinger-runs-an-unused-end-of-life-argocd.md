# The Hostinger app cluster runs an unused ArgoCD v2.14.2 with full cluster rights and no more security fixes

**Status:** OPEN — captured 2026-12-19 (Claude); not classified, not triaged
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

## To settle in the spec (option 1)

- **Which clusters still need `platform-helm`?** It selects `environment In [dev, infra, prod]`; ACG sandboxes may get the same unused ArgoCD. Check before the ApplicationSet is removed altogether.
- `scripts/plugins/argocd.sh:1768` writes `environment`, `argocd-chart-version` and `argocd-replicas` on the cluster Secret. Find every reader of `environment` before changing it: other ApplicationSets may select on it.
- The webhook also reads and writes `argocd-chart-version` (`bin/k3dm-webhook:525-546`, `scripts/lib/webhook/lifecycle.py:293`, test `scripts/tests/lib/webhook.bats:805-811`): that function changes the version of exactly this unused ArgoCD, so decide whether it goes too.
- The hub Application has `prune: false`: removing the generator alone can leave the 9 pods, the cluster roles and the Secrets behind. Name each resource to delete, and the order.
- Keep the namespace `cicd` and the three `argoproj.io` CRDs until it is proven that nothing else needs them; `argocd-manager-role` belongs to the **hub's** access to Hostinger and must stay.
- Live steps by the operator, one at a time; prove afterwards that the hub still syncs every Hostinger app.
