# k3d-manager — tw-stock-demo ApplicationSet ignores the StatefulSet's server-defaulted fields (stop the false OutOfSync)

**Status:** READY — dispatch after PR #169 merges; branch `k3d-manager-v1.49.0`; intents approved (operator "approved", 2026-12-05); Neon spec review next
**Source:** `docs/tw-stock-demo/bugs/2026-11-30-tw-stock-demo-argocd-outofsync-while-healthy.md` (Recurrence 2026-12-05)
**Operator decision (2026-12-05):** "go with your recommendation for both"; companion: `docs/plans/tw-stock-demo-v0.0.19-backfill-hook-cleanup.md`
**Intent approved:** operator, 2026-12-05
**Implementer:** Luna (codex). **Verifier:** Claude.
**Risk:** low (one ApplicationSet's diff settings and a BATS test)

## Context (inlined)

`scripts/etc/argocd/applicationsets/tw-stock-demo.yaml` (template spec) has no `ignoreDifferences`; its
`syncPolicy.syncOptions` are `[CreateNamespace=true, ServerSideApply=true]` (line 38). tw-stock-demo's
`deploy/postgres.yaml` gives StatefulSet `stock-demo-pg` one `volumeClaimTemplates` entry with only
`metadata.name`, `spec.accessModes` and `spec.resources`. The live object on the hub (read-only capture, m5,
ArgoCD v3.5.5, 2026-12-05) carries server defaults on that entry — `apiVersion: v1`, `kind: PersistentVolumeClaim`,
`spec.volumeMode: Filesystem`, `status: {phase: Pending}` — and ArgoCD lists the StatefulSet OutOfSync, which keeps
`hub-tw-stock-demo` OutOfSync and fires Hermes (`scripts/lib/hermes/sensors.py:458`).

Precedent on the same hub and ArgoCD: `scripts/etc/argocd/applicationsets/data-git.yaml:39-48,63` ignores exactly these
fields for the shopping-cart data StatefulSets with `RespectIgnoreDifferences=true`, and those apps are Synced.
`volumeClaimTemplates` is immutable on a StatefulSet, so ignoring its defaulted fields hides no change ArgoCD could
apply.

## Change

1. `scripts/etc/argocd/applicationsets/tw-stock-demo.yaml`, template `spec`, after `sources:` and before `syncPolicy:`:

   ```yaml
         ignoreDifferences:
           - group: apps
             kind: StatefulSet
             name: stock-demo-pg
             jqPathExpressions:
               - .spec.persistentVolumeClaimRetentionPolicy
               - .spec.volumeClaimTemplates[].spec.storageClassName
               - .spec.volumeClaimTemplates[].spec.volumeMode
               - .spec.volumeClaimTemplates[].status
               - .spec.volumeClaimTemplates[].apiVersion
               - .spec.volumeClaimTemplates[].kind
   ```

   and add `RespectIgnoreDifferences=true` to the existing `syncOptions` list (keep its flow style and order, append at the end).
2. `scripts/tests/plugins/argocd_tw_stock_demo.bats`: new test "stock-demo ApplicationSet ignores only the Postgres
   StatefulSet's defaulted claim fields": parse the file with `k3dm_python_yaml` (as other suites do), assert the
   template's `ignoreDifferences` is exactly the one entry above (group, kind, name, the six expressions in order) and
   `syncOptions` is exactly `[CreateNamespace=true, ServerSideApply=true, RespectIgnoreDifferences=true]`.
3. `docs/howto/tw-stock-demo-hub.md`: one sentence after line 17: "The ApplicationSet ignores the fields Kubernetes
   fills in on the Postgres StatefulSet's volume claim template (as the data-layer apps do), so the app does not show
   OutOfSync after every sync."
4. `CHANGELOG.md`: a Fixed bullet in the target release's section.

## Files

| File | Change |
|---|---|
| `scripts/etc/argocd/applicationsets/tw-stock-demo.yaml` | 1 |
| `scripts/tests/plugins/argocd_tw_stock_demo.bats` | 2 |
| `docs/howto/tw-stock-demo-hub.md` | 3 |
| `CHANGELOG.md` | 4 |

## What NOT to do

- Do not change the pin (`targetRevision` line 30), sources, destination, project, automated policy, retry or any other
  ApplicationSet. Do not ignore whole `spec`, `spec.template` or `spec.replicas`.
- Do not weaken or delete any other assertion. Do not edit the frozen run spec. Do not commit.

## Contract readers

Readers of `scripts/etc/argocd/applicationsets/tw-stock-demo.yaml`: ArgoCD on the hub (after `make hub-deploy`,
`appsets-reapply`); `scripts/tests/plugins/argocd_tw_stock_demo.bats:10-31` (pin, namespace, project, stage,
`preserveResourcesOnDeletion` by grep/awk — unaffected, still pass); `docs/howto/tw-stock-demo-hub.md:3,15` (describe
the pin, unaffected). Writers: tw-stock-demo version bumps edit line 30 only (unaffected).

## Acceptance

```yaml
must:
  - id: M1
    text: The tw-stock-demo ApplicationSet template carries exactly the one ignoreDifferences entry for StatefulSet stock-demo-pg with the six expressions, and syncOptions gains RespectIgnoreDifferences=true; nothing else in the file changes.
  - id: M2
    text: scripts/tests/plugins/argocd_tw_stock_demo.bats passes under bash 5 and bash 3.2.
must_not:
  - id: N1
    text: The ApplicationSet leaves the Postgres StatefulSet's defaulted claim fields compared (no ignoreDifferences).   # red on pre-fix under the new test
  - id: N2
    text: The ignore rule widens beyond the StatefulSet's claim defaults (another kind, no name, or a broader path).
interface:
  - scripts/etc/argocd/applicationsets/tw-stock-demo.yaml template spec.ignoreDifferences and syncPolicy.syncOptions
evidence:
  - id: E1
    kind: offline
    proves: [M1, M2, N1, N2]
    command: the bats file in both shells by Claude; pre-fix ApplicationSet under the new test (red); mutants - drop name (red), add .spec.replicas (red), drop RespectIgnoreDifferences (red)
    intent: "Proves before release that the tw-stock-demo app ignores only the Postgres volume-claim fields Kubernetes fills in, and nothing broader."
  - id: E2
    kind: live
    proves: [M1, N1]
    command: after the release reaches deploy/hub, Claude reads (read-only) hub-tw-stock-demo's resource statuses - the StatefulSet stock-demo-pg is Synced - and with the companion v0.0.19 deployed the app is Synced/Healthy and Hermes argocd is healthy
    intent: "Shows on the hub that the tw-stock-demo app reads Synced after a deploy, so Hermes stops raising an incident for it."
```
