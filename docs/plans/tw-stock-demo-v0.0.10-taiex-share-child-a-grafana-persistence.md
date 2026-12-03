# tw-stock-demo v0.0.10 TAIEX share — child A: persist the hub Grafana's database

**Status:** LIVE-VERIFIED — 2026-12-03: PVC Bound, Recreate, no init containers; share survived a rollout restart (48d49b13, promoted in 9f330b85)
**Parent:** `docs/plans/tw-stock-demo-v0.0.10-taiex-share-dashboard.md` (Changes 1-3 LANDED tw-stock-demo `ce02251`)
**Intent approved:** operator, 2026-12-02
**Intent approval words:** "approved" (parent rev 2 intents and evidence E2 "The hub Grafana will keep its database, including the share, across restarts, without a root init container; ACG clusters are unaffected.")
**Approval:** enabling work for the parent (CLAUDE.md "Enabling work rides with its parent"): no WIP slot, no cap count.
**Repo / branch:** `k3d-manager`, `k3d-manager-v1.48.0`
**Risk:** medium — changes the hub Grafana's storage and rollout strategy (live effect only after the operator's hub deploy)
**Implementer:** Luna (codex). **Verifier:** Claude.

## Why (parent contract, inlined)

The friend's external share link is stored in Grafana's own database. On the hub that database lives in an `emptyDir`,
so any Grafana pod restart (the credential rotator restarts it) deletes the share and breaks the link. This child moves
the database to a persistent volume.

## Change 1 — `scripts/etc/helm/observability/kube-prometheus-stack-values.yaml`, under `grafana:`

Add, after `admin:` (chart `kube-prometheus-stack` 67.9.0, Grafana subchart 8.8.2; facts read by Claude with `helm pull`
and `helm template`, 2026-12-02):

```yaml
  persistence:
    enabled: true
    type: pvc
    size: 1Gi
    accessModes:
      - ReadWriteOnce
  initChownData:
    enabled: false
  deploymentStrategy:
    type: Recreate
```

- No `storageClassName`: the hub default `local-path` creates the directory `0777` (precondition P2), so UID/GID 472
  writes it without the subchart's root `init-chown-data` container (`busybox:1.31.1`, no digest, `runAsUser: 0`),
  which `initChownData.enabled: false` removes.
- `Recreate`: an RWO volume cannot be mounted by an old and a new pod at once. The rendered Deployment has no
  `rollingUpdate` (precondition P3); the live one does, so the operator's one-time `kubectl patch` runs before the first
  sync (parent "Operator steps"; not part of this change).
- Do not touch the ACG values file, the credential rotator, or `admin:`.

## Change 2 — `scripts/tests/plugins/observability_grafana_persistence.bats` (new)

Style of `scripts/tests/plugins/observability_grafana_image.bats` (`yq -r` on `VALUES`). Tests:

1. `.grafana.persistence` equals exactly `{enabled: true, type: pvc, size: 1Gi, accessModes: [ReadWriteOnce]}`
   (compare `yq -o=json -I=0` output to the literal).
2. `.grafana.initChownData.enabled` is `false` (the literal boolean, not absent).
3. `.grafana.deploymentStrategy` equals exactly `{"type":"Recreate"}` (no `rollingUpdate` key).
4. The ACG values file `scripts/etc/helm/observability/kube-prometheus-stack-acg-values.yaml` has no
   `.grafana.persistence`, `.grafana.initChownData` or `.grafana.deploymentStrategy` key.
5. Fixture control: the first test asserts `VALUES` resolves to the hub file and that `.grafana.image.tag` is `12.4.15`
   (the file the other Grafana test reads).

## Files

| File | Change |
|---|---|
| `scripts/etc/helm/observability/kube-prometheus-stack-values.yaml` | Change 1 |
| `scripts/tests/plugins/observability_grafana_persistence.bats` | Change 2 (new) |
| `scripts/etc/helm/observability/kube-prometheus-stack-acg-values.yaml` | read only (test 4) |

## Contract readers

- **Hub Grafana `/var/lib/grafana`** — readers: Grafana; the rotator (`grafana-credential-rotator.yaml:124-127`, restart
  then `grafana cli admin reset-admin-password --password-from-stdin`, works on a persisted DB); `bin/hub-restore:249`
  (health check on `127.0.0.1:3001`). Writer: Grafana. All unchanged.
- **Deployment strategy** — reader: ArgoCD server-side apply (`observability.yaml:88`); the one-time operator patch handles
  the live `rollingUpdate` field.

## What NOT to do

- No `storageClassName`, no init container of our own, no change to the ACG values, rotator, `admin:` or image pins.
- No `rollingUpdate: null` in the values (the render already omits it; P3).

## Acceptance

```yaml
must:
  - id: M1
    text: "hub values: grafana.persistence exactly {enabled true, type pvc, size 1Gi, accessModes [ReadWriteOnce]}, initChownData.enabled false, deploymentStrategy exactly {type Recreate}"
  - id: M2
    text: "the rendered hub Grafana Deployment mounts a PVC at /var/lib/grafana, strategy Recreate with no rollingUpdate, and no init-chown-data container; the ACG render is unchanged"
must_not:
  - id: N1
    text: "the hub Grafana runs a root init container or loses its database on restart (emptyDir)"
    red_on_prefix: "today's values: tests 1-3 fail (keys absent); today's render shows storage emptyDir and RollingUpdate (P3, recorded in the parent)"
  - id: N2
    text: "the ACG values change"
    red_on_prefix: "invariant: test 4, pinned by a mutant adding persistence to the ACG file"
evidence:
  - id: E1
    proves: [M1, N1, N2]
    kind: offline
    command: "Claude: bats scripts/tests/plugins/observability_grafana_persistence.bats and observability_grafana_image.bats under bash 5 and 3.2; tests 1-3 red on pre-change values; mutants each red (count asserted): size 2Gi; initChownData true; strategy RollingUpdate; persistence added to the ACG file"
    intent: "The values can't drift back to a throw-away database or a root init container without a test failing."
  - id: E2
    proves: [M2]
    kind: offline
    command: "Claude: helm template kube-prometheus-stack 67.9.0 with the hub values (and separately the ACG values) — PVC at /var/lib/grafana, strategy Recreate without rollingUpdate, no init containers; ACG render byte-identical to before"
    intent: "The hub Grafana will keep its database, including the share, across restarts, without a root init container; ACG clusters are unaffected."
interface:
  - "PVC monitoring/kube-prometheus-stack-grafana (1Gi, default StorageClass)"
```

## Worker definition of done

Changes 1-2; `bats scripts/tests/plugins/observability_grafana_persistence.bats scripts/tests/plugins/observability_grafana_image.bats`
green. The sandbox has no network, so no `helm pull`; Claude runs E2. Last message: diff, exact commands and counts.

## Rollout notes (2026-12-03, live on the hub)

- **Result:** PVC `kube-prometheus-stack-grafana` Bound (1Gi, `local-path`); pod `…-64979857c5-…` 3/3 Running with the
  `storage` volume on the PVC and no init containers; strategy `{"type":"Recreate"}`; app `kube-prometheus-stack`
  Synced / Healthy / Succeeded. Read-only checks by Claude in the operator's hub pane.
- **Spec defect 1 (operator step):** the one-time patch here only removed `rollingUpdate`. While the type is still
  `RollingUpdate`, the API server defaults `rollingUpdate` back, so that patch is a no-op. The working patch sets the
  type in the same request: `[{"op":"remove","path":"/spec/strategy/rollingUpdate"},{"op":"replace","path":"/spec/strategy/type","value":"Recreate"}]`
  (server dry-run printed `{"type":"Recreate"}` before it was applied).
- **Spec defect 2 (not foreseen):** with `local-path` (`WaitForFirstConsumer`) the PVC stays Pending until a pod uses
  it. The first sync ran before the patch; its Deployment step failed (`spec.strategy.rollingUpdate: Forbidden`) and the
  operation then waited forever for the PVC to become healthy. Recovery: end the operation
  (`kubectl -n cicd patch application kube-prometheus-stack --type merge -p '{"status":{"operationState":{"phase":"Terminating"}}}'`),
  then `make fix-sync APP=kube-prometheus-stack`. The hub's `argocd` CLI has no server configured; ArgoCD apps live in
  namespace `cicd`.
