# tw-stock-demo v0.0.2 M2b — wire tw-stock-demo into the hub (ApplicationSet, Vault password, Grafana datasource)

**Status:** READY — intents approved 2026-11-30; Argon/Neon spec review findings to apply before dispatch
**Tracked:** k3d-manager `k3d-manager-v1.47.0` as OOB hub wiring for tw-stock-demo (no release-plan slot; operator to confirm)
**Parent:** M2 (hub deploy); sibling [`tw-stock-demo-v0.0.2-m2a-hub-ready.md`](tw-stock-demo-v0.0.2-m2a-hub-ready.md) (lands and is tagged `v0.0.2` first)
**Approval:** operator 2026-11-30 — "let's first focus on stock demo"; earlier choice "Hub, own namespace (Recommended)"; repo made public ("Make it public (Recommended)")
**Repo / branch:** `wilddog64/k3d-manager`, task branch from `k3d-manager-v1.47.0`
**Risk:** medium (adds an Application, an AppProject destination and a Vault secret on the live hub; nothing existing changes)
**Implementer:** Luna (codex, `gpt-6-luna`). **Verifier:** Claude, from `## Acceptance` only; live check by Claude (read-only) after the operator's promote.
**Filed:** 2026-11-30
**Intent approved:** operator, 2026-11-30
**Intent approval words:** "approved" (M2a E1–E2, M2b E1–E3 as shown; re-ask if a review changes the wording)

## Hub facts (read-only, operator's hub pane, 2026-11-30 15:26–15:31 PST)

- ArgoCD namespace `cicd`; ApplicationSets are applied from `scripts/etc/argocd/applicationsets/*.yaml`, and
  `bin/k3dm-hub-deploy` re-applies them when that directory changes. **It does not re-apply AppProjects.**
- No ArgoCD repository Secrets exist: ArgoCD reads public repos only. tw-stock-demo was made public for this.
- ClusterSecretStore `vault-backend` is `Valid`/`Ready` (used by vectordb from its own namespace).
- Prometheus `monitoring/kube-prometheus-stack-prometheus`: `serviceMonitorSelector` `release: kube-prometheus-stack`,
  `serviceMonitorNamespaceSelector` `{}` (all namespaces).
- Grafana `monitoring/kube-prometheus-stack-grafana`: dashboard sidecar `LABEL=grafana_dashboard`, `LABEL_VALUE=1`,
  `NAMESPACE=ALL`; datasource sidecar `LABEL=grafana_datasource`, `LABEL_VALUE=1`, `RESOURCE=both`, no `NAMESPACE` (so
  only `monitoring`).
- Default StorageClass `local-path`; nodes at 5–19 % memory.

## Change

### 1. ApplicationSet `scripts/etc/argocd/applicationsets/tw-stock-demo.yaml` (new)

Same shape as `vectordb.yaml` (list generator element `hub`, `goTemplate: true`, label
`k3dm.k3d.io/rollout-stage: hub`, project `platform`, destination in-cluster namespace `stock-demo`), with **two
sources** so ArgoCD treats it as one Application and the sync waves order across both:

```yaml
      sources:
        - repoURL: https://github.com/wilddog64/tw-stock-demo
          targetRevision: v0.0.2
          path: .
        - repoURL: https://github.com/wilddog64/k3d-manager
          targetRevision: '${K3D_MANAGER_BRANCH}'
          path: scripts/etc/argocd/tw-stock-demo
          directory: {}
      syncPolicy:
        automated: {prune: true, selfHeal: true}
        syncOptions: [CreateNamespace=true, ServerSideApply=true]
        retry: {limit: 5, backoff: {duration: 30s, factor: 2, maxDuration: 5m}}
```

`targetRevision` for tw-stock-demo is a **tag**, never `main` or `HEAD` (a new app version is a reviewed one-line bump).

### 2. Hub-only manifests `scripts/etc/argocd/tw-stock-demo/` (new)

- `externalsecret-pg.yaml`: namespace `stock-demo`, annotation `argocd.argoproj.io/sync-wave: "-1"`, store
  `vault-backend` (ClusterSecretStore), target Secret `stock-demo-pg` (`creationPolicy: Owner`), keys `password` and
  `grafana_password` from Vault key `stock-demo/postgres`, properties `password` and `grafana_password`.
- `externalsecret-grafana-datasource.yaml`: namespace **`monitoring`**, same store, target Secret
  `tw-stock-demo-grafana-datasource` with template label `grafana_datasource: "1"` and one data key:

```yaml
      tw-stock-demo-datasource.yaml: |
        apiVersion: 1
        datasources:
          - name: TW Stock (Postgres)
            uid: tw-stock-pg
            type: grafana-postgresql-datasource
            url: stock-demo-pg.stock-demo.svc:5432
            user: grafana_ro
            jsonData: {database: stockdemo, sslmode: disable, postgresVersion: 1700}
            secureJsonData: {password: "{{ .grafana_password }}"}
```

  from Vault key `stock-demo/postgres` property `grafana_password` only (the owner password never reaches Grafana).

### 3. AppProject `scripts/etc/argocd/projects/platform.yaml.tmpl`

Add destination `namespace: stock-demo`, `server: https://kubernetes.default.svc` next to `vectordb`.

### 4. Vault seed and prerequisites (`scripts/plugins/argocd.sh`)

- `_argocd_seed_stock_demo_postgres`: modelled on `_argocd_seed_vectordb_postgres` (`scripts/plugins/argocd.sh:611`).
  If `secret/stock-demo/postgres` is absent, write `password` and `grafana_password`, each 32 random alphanumerics
  generated **inside the Vault pod** (same `sh -c … /dev/urandom …` pattern), never in a local variable, argv or log. If
  present without `grafana_password`, add only that with `vault kv patch`. Never rotate an existing value.
- Call it in `deploy_argocd_bootstrap` right after the vectordb seed (`scripts/plugins/argocd.sh:1084`), with the same
  warn-and-continue handling.
- Public `deploy_tw_stock_demo_prereqs` (with `-h` help): runs the seed, then `_argocd_deploy_appproject`. This is the
  one command the operator runs on an existing hub, because `hub-deploy` does not re-apply AppProjects or seed Vault.

### 5. Docs

New `docs/howto/tw-stock-demo-hub.md` (no hub app list exists; checked 2026-11-30): what runs, namespace, ApplicationSet,
Vault key `secret/stock-demo/postgres`, the prerequisite command, how to bump the pinned tag, and rollback.

## Tests (`scripts/tests/plugins/argocd_tw_stock_demo.bats`, new; BATS, no cluster)

| ID | Test |
|---|---|
| M2b-T1 | ApplicationSet: hub-scoped (no app-cluster selector), destination namespace `stock-demo`, project `platform`, rollout stage `hub` |
| M2b-T2 | tw-stock-demo source `targetRevision` matches `^v[0-9]+\.[0-9]+\.[0-9]+$`; never `main`, `HEAD` or empty; k3d-manager source uses `${K3D_MANAGER_BRANCH}` |
| M2b-T3 | `externalsecret-pg.yaml`: store `vault-backend`/ClusterSecretStore, key `stock-demo/postgres`, target `stock-demo-pg`, sync wave `-1`, namespace `stock-demo` |
| M2b-T4 | datasource ExternalSecret: namespace `monitoring`, label `grafana_datasource: "1"`, uid `tw-stock-pg`, user `grafana_ro`; references `grafana_password` and **never** the property `password` alone or user `stockdemo` |
| M2b-T5 | `platform.yaml.tmpl` lists destination `stock-demo` on the in-cluster server; existing destinations unchanged (count + `vectordb` still present) |
| M2b-T6 | seed function with a stubbed `_vault_exec_stream`: absent → one `kv put` whose generated values come from inside the pod command (no 32-char literal in the stub's recorded argv); present with both keys → no write; present without `grafana_password` → one `kv patch` naming only `grafana_password` |
| M2b-T7 | `deploy_argocd_bootstrap` calls the stock-demo seed after the vectordb seed and before `_argocd_deploy_appproject` (order check with stubs); `deploy_tw_stock_demo_prereqs -h` prints usage and changes nothing |
| M2b-T8 | no manifest under `scripts/etc/argocd/tw-stock-demo/` contains a Secret object, a literal password, or namespace `default` |

## What NOT to Do

- No secret value in any file, argument, log or test output; no `kind: Secret` in manifests.
- Do not point ArgoCD at tw-stock-demo `main`/`HEAD`; do not add repository credentials.
- Do not change existing AppProject destinations, ApplicationSets or the vectordb seed.
- No ClusterRole, no `cluster-admin`, nothing in `default`.
- No live cluster commands in tests or by the worker.

## Files

| File | Change |
|---|---|
| `scripts/etc/argocd/applicationsets/tw-stock-demo.yaml` | new |
| `scripts/etc/argocd/tw-stock-demo/externalsecret-pg.yaml` | new |
| `scripts/etc/argocd/tw-stock-demo/externalsecret-grafana-datasource.yaml` | new |
| `scripts/etc/argocd/projects/platform.yaml.tmpl` | edit |
| `scripts/plugins/argocd.sh` | edit |
| `scripts/tests/plugins/argocd_tw_stock_demo.bats` | new |
| `docs/howto/tw-stock-demo-hub.md` | new |

## Contract readers

| Contract | Readers / writers (grep 2026-11-30) | Change |
|---|---|---|
| `scripts/etc/argocd/applicationsets/*.yaml` | `scripts/plugins/argocd.sh:1268` `_argocd_deploy_applicationsets` (applies every file; stage label filter `:1262–1270`); `bin/k3dm-hub-deploy:200` (re-apply when the directory changes); `Makefile:521` `appsets-reapply` | one more file, stage `hub` |
| AppProject `platform` | `scripts/plugins/argocd.sh:1104` `_argocd_deploy_appproject` (bootstrap only) | one more destination |
| Vault `secret/stock-demo/postgres` | new; writer `_argocd_seed_stock_demo_postgres`; readers the two ExternalSecrets | new key |
| Secret `stock-demo-pg` keys `password`, `grafana_password` | tw-stock-demo `deploy/postgres.yaml`, `deploy/jobs.yaml` (M2a) | created by ESO |
| Grafana datasource uid `tw-stock-pg` | tw-stock-demo `dashboards/tw-stock-demo.json` | provided |
| `argocd_check_values_branch` (`scripts/plugins/argocd.sh:2099`) | checks only k3d-manager sources (`:2158` repo filter) | the k3d-manager source uses `${K3D_MANAGER_BRANCH}`, so it passes |

## Acceptance

```yaml
must:
  - id: M2b-M1
    text: one hub Application deploys tw-stock-demo at a pinned tag plus the hub-only ExternalSecrets, ordered by sync waves
  - id: M2b-M2
    text: the Postgres passwords are generated inside Vault once and never rotated, and an existing hub gets them with one command
  - id: M2b-M3
    text: Grafana gets a datasource tw-stock-pg in monitoring that logs in as grafana_ro
must_not:
  - id: M2b-N1
    text: ArgoCD tracking tw-stock-demo main or HEAD
  - id: M2b-N2
    text: the owner password (property password or user stockdemo) in the Grafana datasource
  - id: M2b-N3
    text: a re-run of the seed rotating an existing password
  - id: M2b-N4
    text: a generated password passing through a local variable, argument or log
evidence:
  - id: M2b-E1
    proves: [M2b-M1, M2b-M2, M2b-M3, M2b-N1, M2b-N2, M2b-N3, M2b-N4]
    kind: offline
    command: bats scripts/tests/plugins/argocd_tw_stock_demo.bats scripts/tests/plugins/argocd_vectordb.bats scripts/tests/plugins/argocd.bats (bash 5 and bash 3.2) and shellcheck
    intent: >-
      The hub runs one pinned version of the stock demo, the database passwords are created inside Vault once and kept,
      and Grafana only ever gets the read-only login.
  - id: M2b-E2
    proves: [M2b-N1, M2b-N2, M2b-N3]
    kind: offline
    command: Claude mutants (a) targetRevision main, (b) datasource uses property password, (c) seed always writes
    intent: >-
      I break each rule on purpose and confirm a test catches it.
  - id: M2b-E3
    proves: [M2b-M1, M2b-M2, M2b-M3]
    kind: live
    command: after the operator's promote and prereqs command, Claude checks read-only on the hub (Application Synced/Healthy, Jobs complete, rows in daily_bar, Grafana datasource and dashboard present, metrics scraped)
    intent: >-
      I confirm on the real hub that the demo is running, the data loaded, and the dashboard shows the K-line chart.
interface:
  - ./scripts/k3d-manager deploy_tw_stock_demo_prereqs
```

## Live rollout (operator, after M2a is tagged `v0.0.2` and M2b is landed and on the release branch)

1. `make hub-promote-status` (Claude confirms CI is green on the head first).
2. `make hub-deploy REF=<head>`: promotes; the ApplicationSet directory changed, so the ApplicationSets are re-applied
   and Application `hub-tw-stock-demo` appears (it cannot sync yet: the project does not allow `stock-demo`).
3. On the hub: `./scripts/k3d-manager deploy_tw_stock_demo_prereqs` (seeds Vault, updates the AppProject). ArgoCD's
   retry then syncs.
4. Claude checks E3 read-only. Live quotes can only be checked Sunday–Thursday 17:00–21:35 Pacific.

Rollback: `make hub-rollback` removes the ApplicationSet; the namespace and PVC stay until deleted by hand.

## Worker definition of done

BATS green under bash 5 and bash 3.2, `shellcheck -S warning scripts/plugins/argocd.sh` clean. Do not commit; list the
changed files in your last message.
