# Architecture: Weekly Hub DR Drill

## Purpose

The drill proves, every week, that the hub's data can be restored. It restores the encrypted
Vault, Keycloak and LDAP claims into a throwaway `dr-drill` k3d cluster on the M2, checks them
(V0–V7), records the restore time (RTO) and the data age (RPO), and publishes the result to the
hub's monitoring. The production hub on the M4 is only read, never changed.
Daily exports run from launchd at 03:30 with a pinned hub context and a
short-lived list-only Kubernetes-authenticated Vault token; they do not read
the unseal shards.

How to run it: [`docs/howto/hub-dr-drill.md`](../howto/hub-dr-drill.md).
Design decisions: [`docs/plans/v1.43.0-hub-dr-drill.md`](../plans/v1.43.0-hub-dr-drill.md).

## Components

```mermaid
flowchart LR
    subgraph M4["M4 (production hub host)"]
        Hub["k3d-cluster hub<br/>Vault · Keycloak · OpenLDAP"]
        Export["launchd 03:30<br/>hub_data_export_scheduled"]
        Login["list-only Vault login<br/>hub-data-inventory"]
        Publish["launchd daily 09:00<br/>com.k3d-manager.dr-drill-publish"]
        Recipient["age public key<br/>scripts/etc/dr/age-recipient.txt"]
        PGW["Pushgateway :19094<br/>job k3dm-dr-drill"]
        Prom["Prometheus<br/>DRDrillFailed · DRDrillStale"]
        ShardsM4["Keychain<br/>k3dm-vault-unseal-dr"]
    end

    subgraph GH["GitHub: wilddog64/k3dm-hub-data (private)"]
        Snap["snapshots branch<br/>*.tar.age · pv-pvc.yaml<br/>inventory.json · SHA256SUMS"]
        Results["results branch<br/>&lt;run_timestamp&gt;.json"]
        Fresh["drill-freshness workflow<br/>(main branch, scheduled)"]
    end

    subgraph M2["M2 (drill host)"]
        Drill["launchd Sunday 05:00<br/>com.k3d-manager.dr-drill"]
        Identity["Keychain<br/>k3dm-hub-data-age (identity)"]
        ShardsM2["Keychain<br/>k3dm-vault-unseal-dr"]
        DrillHub["dr-drill k3d cluster<br/>default-deny egress"]
        Result["~/.k3dm/dr-drill/&lt;ts&gt;.json"]
    end

    Hub -->|"read claims"| Export
    Login --> Export
    Recipient --> Export
    Export -->|"push (m4-write key)"| Snap
    Snap -->|"fetch (m2-read key)"| Drill
    Identity -->|"decrypt"| Drill
    ShardsM2 -->|"unseal"| DrillHub
    Drill -->|"build, restore, verify"| DrillHub
    Drill --> Result
    Result -->|"ssh m2jump (read)"| Publish
    Publish -->|"commit"| Results
    Publish -->|"push metrics"| PGW
    PGW --> Prom
    Results --> Fresh
    ShardsM4 -.->|"one-time manual copy"| ShardsM2
```

## Drill sequence

```mermaid
sequenceDiagram
    autonumber
    participant Op as Operator
    participant M4
    participant Repo as k3dm-hub-data
    participant M2 as M2 bin/dr-drill
    participant DH as dr-drill cluster

    Op->>M4: make hub-data-export
    M4->>Repo: age-encrypted export to snapshots
    Note over M2: Aqua LaunchAgent runs Sunday at 05:00; caffeinate keeps the Mac awake
    M2->>M2: bin/dr-drill-unattended
    M2->>Repo: Phase 1 preflight: clone snapshots, find newest export
    M2->>M2: refuse if on the M4, <10 GB, or export >26 h old; ask before deleting a leftover dr-drill cluster
    M2->>DH: Phase 2 build hub (own kubeconfig, egress denied)
    M2->>DH: Phase 3 restore each claim onto its recorded node
    M2->>DH: Phase 4 V0 egress denied, then unseal (V1), verify V2–V7
    M2->>M2: Phase 5 write result JSON
    M2->>DH: Phase 6 delete cluster (kept with DR_DRILL_KEEP=1)
    Note over M4: Aqua LaunchAgent runs daily at 09:00
    M4->>M4: bin/dr-drill-publish
    M4->>M2: copy newest result (ssh m2jump)
    M4->>Repo: commit to results
    M4->>M4: push metrics to Pushgateway
```

## Hub restore sequence

```mermaid
sequenceDiagram
    autonumber
    participant Op as Operator on M4
    participant Engine as hub_data_recover
    participant Argo as ArgoCD
    participant Hub as k3d-cluster
    participant Repo as encrypted export
    Op->>Engine: type selected export timestamp
    Engine->>Engine: validate context, serverlb, node and export
    Engine->>Argo: pause parent, then shopping-cart-identity
    Engine->>Repo: decrypt claims through age process substitution
    Engine->>Hub: replace claims, unseal Vault, re-point Kubernetes auth
    Engine->>Hub: restart Keycloak and force-sync ExternalSecrets
    Engine->>Hub: verify metadata, identity digests, placement and V8
    Engine->>Argo: resume child, then parent with recorded policies
    Engine-->>Op: report.json with checks and RTO
```

The full `hub-recover-all` path is approval-first: preflight clones the
snapshots branch once into the run directory, selects the export, and records
its exact directory before `hub-recover` runs. A resumed run uses that same
directory. Checkpoints support `RESUME`; interrupted destructive steps 4 and 6
require `REDO_STEP`. The V8 check waits for ExternalSecrets to clear
`SecretSyncedError`. `report.json` records the export timestamp, checkpoint
states/return codes, approval, target, V1/V2/V3/V4/V5/V8 results, ArgoCD resume
status, and RTO. Inventory format 2 carries Vault `current_version` metadata,
image majors, and hashed Keycloak/LDAP identity proofs, never secret values.

## Trust boundaries

| Item | Lives on | Never |
|---|---|---|
| age identity (decrypt key) | M2 Keychain + Bitwarden note | on the M4 (except a real restore), in git, in logs |
| age public key | git (`scripts/etc/dr/age-recipient.txt`) | — (not a secret) |
| Vault unseal shards | Keychain `k3dm-vault-unseal-dr` on both Macs | in the export, in git; a drill never writes them |
| Export contents | GitHub, encrypted | plaintext Kubernetes Secrets (`state.db` is not exported) |
| Write access to the data repo | M4 deploy key `m4-write` | the M2 (read-only key `m2-read`) |
| Metrics | M4 → hub Pushgateway | pushed from the M2 |
| Keychain credential access | M2 `security` shim + `credential-allowlist.tsv` | service/account values, `-w` values and stdin secrets in logs |

The drill cluster gets a default-deny egress policy in every drill namespace before any workload
starts. It allows only DNS, traffic between pods in the drill namespaces (ESO to Vault, Keycloak to
Postgres and LDAP), and the drill cluster's own API server (its `kubernetes` endpoint, as a
/32 on the API port). Vault needs the API server: it writes its init state to its pod labels and does
not answer `operator init` until that write finishes. Check V0 proves egress is blocked before Vault is unsealed, so restored data cannot leave
the M2.

The drill runs Keycloak's postgres from `scripts/etc/dr/postgres-keycloak.yaml`, not from
`shopping-cart-infra`: the hub's manifests need a kustomize-generated ConfigMap and an
ExternalSecret password, and the drill applies neither. Postgres starts without a password because
the restored data directory is already initialised. Keycloak itself does not run in the drill; V3
reads the realm's users straight from postgres. The image major version must match the hub's.

## Monitoring

- **Alerts:** `DRDrillFailed`, `DRDrillStale`, `HubDataExportFailed`, `HubDataExportStale`, and
  `HubDataExportNeverRan`,
  both email only (`platform-warning`).
- **Independent check:** the data repo's scheduled `drill-freshness` workflow fails, and GitHub
  emails, when the newest result is older than 8 days or failed. It works even if the M4 is down.
- **Dashboard:** `k3dm DR Drill`, planned for v1.55.0
  (`docs/plans/v1.55.0-dr-drill-dashboard.md`).

## Failure modes

| Symptom | Where it shows | Meaning |
|---|---|---|
| `leftover drill cluster exists` | Phase 1 | A kept cluster from an earlier run; answer `[y/N]` to delete it, or set `DR_DRILL_REPLACE=1`; no keeps the cluster and its kubeconfig |
| `leftover drill cluster could not be deleted` | Phase 1 | The leftover `dr-drill` cluster remains listed after deletion was requested; resolve it with `k3d cluster delete dr-drill` on the M2 |
| `failed: phase2` | result JSON | The drill hub did not build; read the `[hub-up]` step that failed |
| `[dr-drill] refusing: target is not the drill cluster (...)` | drill output | kubeconfig, context, serverlb port or restore target is not isolated; no destructive step runs |
| `checks.V9: false` / `credentials_unexpected` | result JSON | audit observed a Keychain service/account outside the allowlist; investigate before enforce mode |
| `operator init … cannot be recovered` | Phase 2 | Vault initialised but the keys were lost; delete the cluster and rerun |
| `could not record the inventory` | `make hub-data-export` on the M4 | The Vault, Keycloak or LDAP count failed; nothing was pushed. Fix that service, then export again |
| `unable to scale <workload>` | Phase 3 | A restored workload is missing from the drill hub. Postgres comes from `scripts/etc/dr/postgres-keycloak.yaml`; Vault and LDAP from `hub-up` Steps 3–4 |
| `failed: unseal` | result JSON | Read the line above it. `vault-0 is not Running` or `API did not answer`: the restored Vault did not start in `DR_DRILL_VAULT_START_S`. `vault operator unseal failed`: the indented lines under it are Vault's or kubectl's error. `cipher: message authentication failed` means the M2 Keychain shard does not match the export's Vault; repeat the shard copy. `not a base64 or hex unseal key`: the copied shard was changed in transit (a CR, a space, a quote); repeat the shard copy with the file unchanged |
| `the inventory records no Vault paths` | Phase 4, V2 | The export predates the v1.43.0 inventory fix; run `make hub-data-export` on the M4 again |
| `could not generate a Vault root token` / `vault kv list secret/ …` | `make hub-data-export` or V2 | The step named failed; nothing was pushed (export) or V2 is false (drill) |
| `Vault login as hub-data-export failed` | `make hub-data-export` | Re-run `make hub-data-export-setup`; the export uses the list-only Kubernetes auth role |
| `cannot read drill results` / `prune failed` | scheduled export log | Results could not be fetched or a kept export failed manifest verification; nothing is pruned |
| `Vault path missing after restore: secret/<name>` | Phase 4, V2 | The restored Vault lacks a path the hub had when exported |
| `failed: V0` | result JSON | A drill pod reached the internet; the egress policy is not working |
| restore stops before approval | Terminal | Context/serverlb identity, node, export compatibility, or typed approval failed; no destructive call was made |
| ArgoCD auto-sync returned during pause | Terminal and report | Parent self-healed the child; restore stops before claim replacement and resumes recorded policies |
| V8 `SecretSyncedError` | report.json | An ExternalSecret did not converge after the refresh; do not declare the restore complete |
