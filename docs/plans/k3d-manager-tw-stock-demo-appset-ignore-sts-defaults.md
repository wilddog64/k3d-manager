# k3d-manager — tw-stock-demo ApplicationSet ignores the StatefulSet's server-defaulted claim fields (stop the false OutOfSync)

**Status:** LIVE-VERIFIED — deploy/hub 5a461afe, 2026-12-05T12:27Z: StatefulSet stock-demo-pg Synced, hub-tw-stock-demo Synced/Healthy (Claude read-only); was LANDED — 7335abeb (auto: land 2026-12-04; verify pending); (rev 2, Neon NEEDS FIXES all taken) — branch `k3d-manager-v1.49.0`; intents approved (operator "approved", 2026-12-05)
**Source:** `docs/tw-stock-demo/bugs/2026-11-30-tw-stock-demo-argocd-outofsync-while-healthy.md` (Recurrence 2026-12-05)
**Operator decision (2026-12-05):** "go with your recommendation for both"; companion: `docs/plans/tw-stock-demo-v0.0.19-backfill-hook-cleanup.md`
**Intent approved:** operator, 2026-12-05
**Review:** Neon (blind, `v149-tsd-argocd-noise-spec-neon`, 2026-12-05): NEEDS FIXES — bash 3.2 test file, `RespectIgnoreDifferences` under SSA, namespace and retention-policy scope, exact-equality test, CHANGELOG section; all taken in rev 2
**Implementer:** Luna (codex). **Verifier:** Claude.
**Risk:** low (one ApplicationSet's diff settings and a new manifest-only BATS file)

## Context (inlined)

`scripts/etc/argocd/applicationsets/tw-stock-demo.yaml` (template spec) has no `ignoreDifferences`; its
`syncPolicy.syncOptions` are `[CreateNamespace=true, ServerSideApply=true]` (line 38). The app deploys into
`stock-demo` and `monitoring` (`scripts/etc/argocd/tw-stock-demo/externalsecret-grafana-datasource.yaml:5`).
tw-stock-demo's `deploy/postgres.yaml` gives StatefulSet `stock-demo-pg` one `volumeClaimTemplates` entry with only
`metadata.name`, `spec.accessModes` and `spec.resources`. The live object on the hub (read-only capture, m5,
ArgoCD v3.5.5, 2026-12-05) carries server defaults on that entry — `apiVersion: v1`, `kind: PersistentVolumeClaim`,
`spec.volumeMode: Filesystem`, `status: {phase: Pending}` — and ArgoCD lists the StatefulSet OutOfSync, which keeps
`hub-tw-stock-demo` OutOfSync and fires Hermes (`scripts/lib/hermes/sensors.py:458`).

Precedent on the same hub: `scripts/etc/argocd/applicationsets/data-git.yaml:39-48` ignores these claim fields for the
shopping-cart data StatefulSets (client-side apply, with `RespectIgnoreDifferences`). Under `ServerSideApply=true`,
`ignoreDifferences` alone suppresses the diff; `RespectIgnoreDifferences=true` would copy live defaults (including
`status`) into the apply payload, so it is **not** added (as `istio-ambient.yaml:70-104`: `ignoreDifferences` + SSA,
no `RespectIgnoreDifferences`). `volumeClaimTemplates` is immutable on a StatefulSet, so ignoring its defaulted fields
hides no change ArgoCD could apply. `.spec.persistentVolumeClaimRetentionPolicy` (mutable, not in the live capture's
drift) is **not** ignored.

If E2 still shows the StatefulSet OutOfSync, the next step is the annotation
`argocd.argoproj.io/compare-options: ServerSideDiff=true` (as `vectordb.yaml` and `istio-ambient.yaml`), in a follow-up.

## Change

1. `scripts/etc/argocd/applicationsets/tw-stock-demo.yaml`, template `spec`, after `sources:` and before `syncPolicy:`:

   ```yaml
         ignoreDifferences:
           - group: apps
             kind: StatefulSet
             name: stock-demo-pg
             namespace: stock-demo
             jqPathExpressions:
               - .spec.volumeClaimTemplates[].spec.storageClassName
               - .spec.volumeClaimTemplates[].spec.volumeMode
               - .spec.volumeClaimTemplates[].status
               - .spec.volumeClaimTemplates[].apiVersion
               - .spec.volumeClaimTemplates[].kind
   ```

   `syncOptions` stays exactly `[CreateNamespace=true, ServerSideApply=true]`.
2. New file `scripts/tests/plugins/argocd_tw_stock_demo_appset.bats`, modelled on `argocd_cve_pin_appset.bats`
   (`setup` sources only `../python_yaml.bash`; no plugin is sourced). One test, "stock-demo ApplicationSet ignores
   only the Postgres StatefulSet's defaulted claim fields": load the file with `$(k3dm_python_yaml)` and assert, by
   whole-value equality, `spec.template.spec.ignoreDifferences == [<the entry above as a dict>]`,
   `spec.template.spec.syncPolicy.syncOptions == ["CreateNamespace=true", "ServerSideApply=true"]`, and
   `"ignoreApplicationDifferences" not in spec`. The file passes under bash 5 and bash 3.2.
3. `docs/howto/tw-stock-demo-hub.md`: one sentence after line 17: "The ApplicationSet ignores the fields Kubernetes
   fills in on the Postgres StatefulSet's volume claim template, so the app does not show OutOfSync after every sync."
4. `CHANGELOG.md`: a bullet under `## [Unreleased]` → `### Fixed` (create the subsection if absent).

## Files

| File | Change |
|---|---|
| `scripts/etc/argocd/applicationsets/tw-stock-demo.yaml` | 1 |
| `scripts/tests/plugins/argocd_tw_stock_demo_appset.bats` (new) | 2 |
| `docs/howto/tw-stock-demo-hub.md` | 3 |
| `CHANGELOG.md` | 4 |

## What NOT to do

- Do not change the pin (`targetRevision` line 30), sources, destination, project, syncOptions, automated policy, retry
  or any other ApplicationSet. Do not add `RespectIgnoreDifferences`. Do not ignore whole `spec`, `spec.template`,
  `spec.replicas` or `persistentVolumeClaimRetentionPolicy`.
- Do not edit `scripts/tests/plugins/argocd_tw_stock_demo.bats` (it sources `argocd.sh` → `vault.sh`, which needs
  bash 4: pre-existing, out of scope). Do not weaken or delete any assertion. Do not edit the frozen run spec. Do not commit.

## Contract readers

Readers of `scripts/etc/argocd/applicationsets/tw-stock-demo.yaml`: ArgoCD on the hub (after `make hub-deploy`,
`appsets-reapply`); `scripts/tests/plugins/argocd_tw_stock_demo.bats:10-31` (pin, namespace, project, stage,
`preserveResourcesOnDeletion` by grep/awk — unaffected, still pass under bash 5); `docs/howto/tw-stock-demo-hub.md:3,15`
(describe the pin, unaffected). Writers: tw-stock-demo version bumps edit line 30 only (unaffected).

## Acceptance

```yaml
must:
  - id: M1
    text: The tw-stock-demo ApplicationSet template carries exactly the one ignoreDifferences entry (apps/StatefulSet, name stock-demo-pg, namespace stock-demo, the five claim expressions); syncOptions are unchanged; nothing else in the file changes.
  - id: M2
    text: argocd_tw_stock_demo_appset.bats passes under bash 5 and bash 3.2; argocd_tw_stock_demo.bats still passes under bash 5.
must_not:
  - id: N1
    text: The ApplicationSet leaves the Postgres StatefulSet's defaulted claim fields compared (no ignoreDifferences).   # red on pre-fix under the new test, both shells
  - id: N2
    text: The ignore rule widens beyond those claim defaults (another entry or kind, no name or namespace, an extra key such as jsonPointers, a broader path), or the sync options change (e.g. RespectIgnoreDifferences added).
interface:
  - scripts/etc/argocd/applicationsets/tw-stock-demo.yaml template spec.ignoreDifferences and syncPolicy.syncOptions
evidence:
  - id: E1
    kind: offline
    proves: [M1, M2, N1, N2]
    command: the new bats file in both shells and argocd_tw_stock_demo.bats under bash 5 by Claude; pre-fix ApplicationSet under the new test (red, both shells); mutants - drop name, drop namespace, add .spec.replicas, add a second entry (kind Deployment), add a jsonPointers key, add RespectIgnoreDifferences=true (each red)
    intent: "Proves before release that the tw-stock-demo app ignores only the Postgres volume-claim fields Kubernetes fills in, and nothing broader."
  - id: E2
    kind: live
    proves: [M1, N1]
    command: after the release reaches deploy/hub, Claude reads (read-only) hub-tw-stock-demo's resource statuses - the StatefulSet stock-demo-pg is Synced - and with the companion v0.0.19 deployed the app is Synced/Healthy and Hermes argocd is healthy
    intent: "Shows on the hub that the tw-stock-demo app reads Synced after a deploy, so Hermes stops raising an incident for it."
```
