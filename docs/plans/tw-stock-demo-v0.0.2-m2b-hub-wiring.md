# tw-stock-demo v0.0.2 M2b — wire tw-stock-demo into the hub (ApplicationSet, Vault password, Grafana datasource)

**Status:** LANDED — d97fc544 (auto: land 2026-11-30; verify pending); rev 3 (Fable review and re-review findings applied 2026-11-30); intents approved 2026-11-30; dispatch after M2a lands (the pinned SHA below is filled from M2a's landed head)
**Tracked:** k3d-manager `k3d-manager-v1.47.0` as enabling work for the tw-stock-demo M2 parent — no release-plan slot (operator 2026-11-30: "OOB, no slot"). No other open dispatch touches `scripts/plugins/argocd.sh`.
**Parent:** M2 (hub deploy); sibling [`tw-stock-demo-v0.0.2-m2a-hub-ready.md`](tw-stock-demo-v0.0.2-m2a-hub-ready.md) (lands first)
**Approval:** operator 2026-11-30 — "let's first focus on stock demo"; earlier choice "Hub, own namespace (Recommended)"; repo made public ("Make it public (Recommended)"); promote-gate coupling "Accept coupling (Recommended)"
**Repo / branch:** `wilddog64/k3d-manager`, task branch from `k3d-manager-v1.47.0`
**Risk:** medium (adds an Application, an AppProject destination, a Vault secret and a Vault policy prefix on the live hub; nothing existing changes)
**Implementer:** Luna (codex, `gpt-6-luna`). **Verifier:** Claude, from `## Acceptance` only; live check by Claude (read-only) after the operator's promote.
**Filed:** 2026-11-30
**Intent approved:** operator, 2026-11-30
**Intent approval words:** "approved" (M2a E1–E2, M2b E1–E3 as shown; re-ask if a review changes the wording)

## Hub facts (read-only, operator's hub pane on m5)

2026-11-30 15:26–15:31 PST:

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

2026-11-30 16:10 PST (added for rev 2):

- Vault server `v1.20.1` (`kubectl -n secrets exec vault-0 -- vault version`).
- Datasource sidecar `quay.io/kiwigrid/k8s-sidecar:1.28.0`, `METHOD=WATCH`, `REQ_URL=http://localhost:3000/api/admin/provisioning/datasources/reload`,
  `REQ_METHOD=POST`, `REQ_USERNAME`/`REQ_PASSWORD` from a Secret ref (read at container start). Its last 200 log lines
  show reload POSTs failing with `Connection refused` (Grafana not yet listening). **A reload from a new Secret is not
  proven on this hub**, so the rollout carries a named Grafana restart step and E3 checks the datasource via the API.
- tw-stock-demo has **branches** `v0.0.1`, `v0.0.2` and no tags (`git ls-remote`, m4); a tag `v0.0.2` would share its
  short name with the branch, so this spec pins a commit SHA.

## Upstream behaviour (Vault v1.20.1 source, `github.com/hashicorp/vault` tag `v1.20.1`, read 2026-11-30)

- `command/kv_get.go:171-181`: a missing secret prints `No value found at <path>` and returns **2**; any request error
  prints `Error reading <path>: …` and also returns **2**. The exit code cannot tell them apart; the stderr text can.
- `command/util.go:103-104`: with `-field=<name>`, a secret without that field prints `Field "<name>" not present in
  secret` and returns **1**.
- `command/kv_put.go:77,189-191`: `-cas=<n>` sets the write's check-and-set option; `-cas=0` writes only if the key does
  not exist yet. `kv_put.go:54,141` and `kv_patch.go:60,178`: a lone `-` argument reads the data as JSON from stdin.

## Change

### 1. ApplicationSet `scripts/etc/argocd/applicationsets/tw-stock-demo.yaml` (new)

Same shape as `vectordb.yaml` (list generator element `hub`, `goTemplate: true`, label
`k3dm.k3d.io/rollout-stage: hub`, project `platform`, destination in-cluster namespace `stock-demo`), with **two
sources** so ArgoCD treats it as one Application and the sync waves order across both, and
`syncPolicy.preserveResourcesOnDeletion: true` on the ApplicationSet (as `data-git.yaml:21`), so deleting the set never
deletes the namespace, PVC or the monitoring Secret:

```yaml
  syncPolicy:
    preserveResourcesOnDeletion: true
  template:
    spec:
      sources:
        - repoURL: https://github.com/wilddog64/tw-stock-demo
          targetRevision: ccab875a711eec2124ca1d5919419c82ca58ed91  # tw-stock-demo v0.0.2 (M2a + M2a.1 landed head)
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

`targetRevision` for tw-stock-demo is a **40-hex commit SHA** (the comment names the tag), never a branch, tag name,
`main` or `HEAD`. Claude filled in the landed head after M2a and its PR #3 review fixes M2a.1 (`ccab875`, 2026-11-30, PR wilddog64/tw-stock-demo#3; the running M2b dispatch was started with `9fe07ab` and Claude bumps it at verification) on tw-stock-demo branch
`v0.0.2` before dispatch (PRs #1 and #2 there were merged with merge commits, so the commit stays reachable from
`main`; it is tagged `v0.0.2` after the PR merges). The repo also allows squash and rebase merges: merge M2a's PR with
a merge commit; if it is ever squashed, keep branch `v0.0.2` until the tag exists and bump the SHA to the tagged commit. A new app version is a reviewed one-line SHA bump.

### 2. Hub-only manifests `scripts/etc/argocd/tw-stock-demo/` (new)

- `externalsecret-pg.yaml`: namespace `stock-demo`, annotation `argocd.argoproj.io/sync-wave: "-1"`, store
  `vault-backend` (ClusterSecretStore), target Secret `stock-demo-pg` (`creationPolicy: Owner`), keys `password` and
  `grafana_password` from Vault key `stock-demo/postgres`, properties `password` and `grafana_password`.
- `externalsecret-grafana-datasource.yaml`: namespace **`monitoring`**, same store, target Secret
  `tw-stock-demo-grafana-datasource` with template label `grafana_datasource: "1"`, **exactly one** `data` entry
  (secretKey `grafana_password`, remoteRef key `stock-demo/postgres`, property `grafana_password`), **no `dataFrom`**,
  and one template data key:

```yaml
      tw-stock-demo-datasource.yaml: |
        apiVersion: 1
        datasources:
          - name: TW Stock (Postgres)
            uid: tw-stock-pg
            type: grafana-postgresql-datasource
            url: stock-demo-pg.stock-demo.svc:5432
            user: grafana_ro
            jsonData: {database: stockdemo, sslmode: disable, postgresVersion: 1700, maxOpenConns: 4, maxIdleConns: 2}
            secureJsonData: {password: "{{ .grafana_password }}"}
```

  The owner password never reaches the `monitoring` namespace or Grafana. `maxOpenConns: 4` keeps Grafana under
  `grafana_ro`'s `CONNECTION LIMIT 5` (M2a).

### 3. AppProject `scripts/etc/argocd/projects/platform.yaml.tmpl`

Add destination `namespace: stock-demo`, `server: https://kubernetes.default.svc` next to `vectordb`.

### 4. ESO Vault policy prefix `scripts/etc/ldap/vars.sh`

Append `stock-demo` to the `LDAP_VAULT_POLICY_PREFIX` default (`vars.sh:79`):
`ldap,keycloak,observability,platform-ops,vectordb,stock-demo`. Without it `vault-backend` (role `eso-ldap-directory`,
`scripts/plugins/eso.sh:184`) gets 403 on `secret/stock-demo/postgres`, both ExternalSecrets stay `SecretSyncedError`,
wave -1 never goes healthy and nothing deploys (fourth occurrence of
`docs/bugs/v1.4.5-bugfix-eso-ldap-policy-missing-keycloak.md`).

### 5. Vault seed and prerequisites (`scripts/plugins/argocd.sh`)

**`_argocd_seed_stock_demo_postgres`** (same Vault pod/namespace variables as `_argocd_seed_vectordb_postgres`,
`argocd.sh:611`, but **not** its probe order — that function probes before logging in):

1. `_vault_login "$ns" "$release"` **first**.
2. Probe without ever capturing a value. `_vault_exec_stream` merges the pod's stderr into its stdout
   (`__vault_exec_kubectl_run`, `scripts/plugins/vault.sh:47,50`) and prints it on failure too (`vault.sh:126`), so the
   redirect must happen **inside the pod**: `err=$(_vault_exec_stream --no-exit --pod "$pod" "$ns" "$release" -- sh -c
   'vault kv get -mount=secret -field=password stock-demo/postgres 2>&1 >/dev/null') || rc=$?`. The value goes to the
   pod's `/dev/null`; only the error text comes back.
   - exit 0 → present; go to step 4.
   - stderr contains `No value found at` → absent; go to step 3.
   - anything else → `_err` and return non-zero, **no write**.
3. Absent: one write, values generated inside the pod, check-and-set so it cannot overwrite:
   `sh -c 'P=$(LC_ALL=C tr -dc "A-Za-z0-9" < /dev/urandom | head -c 32); G=$(… same …); printf "{\"password\":\"%s\",\"grafana_password\":\"%s\"}" "$P" "$G" | vault kv put -cas=0 -mount=secret stock-demo/postgres -'`.
   Done.
4. Present: probe `vault kv get -mount=secret -field=grafana_password stock-demo/postgres` the same way (inside
   `sh -c '… 2>&1 >/dev/null'`). Exit 0 → nothing to do. stderr contains `not present in secret` → patch only that key via stdin:
   `sh -c 'G=$(…); printf "{\"grafana_password\":\"%s\"}" "$G" | vault kv patch -mount=secret stock-demo/postgres -'`.
   Anything else → `_err`, non-zero, no write.

Every `kv get` runs inside a `sh -c` string that ends `2>&1 >/dev/null`; no `key=value` password argument; no random
generation (`urandom`, `openssl`, `RANDOM`) outside the single-quoted `sh -c` strings; never `_vault_exec_stream
--stdin`; no secret in a local variable of the bash function, an argument or a log. Never rotate an existing value.

**Bootstrap:** call the seed in `deploy_argocd_bootstrap` right after the vectordb seed (`argocd.sh:1084`), with the
same warn-and-continue handling (`_argocd_seed_stock_demo_postgres || _warn …`).

**`deploy_tw_stock_demo_prereqs`** (public, `-h` help), defined **above `deploy_argocd_bootstrap`** (so the existing
order test `argocd_vectordb.bats:110`, which takes the *last* bare `_argocd_deploy_appproject` line, still finds the
bootstrap call). Run as `./scripts/k3d-manager deploy_tw_stock_demo_prereqs --confirm` (the dispatcher's deploy guard,
`scripts/k3d-manager:536-543`, exits 1 without `--confirm` or `--dry-run`). Steps:

1. Source `scripts/etc/ldap/vars.sh`; fail with `_err` if the resolved `LDAP_VAULT_POLICY_PREFIX` (an exported value
   overrides the default) does not contain `stock-demo`. Then re-write the ESO reader policy with the hub-recovery arguments
   (`hub_recovery.sh:85`): `_vault_configure_secret_reader_role "$ns" "$release" "$LDAP_ESO_SERVICE_ACCOUNT"
   "$LDAP_NAMESPACE" "$LDAP_VAULT_KV_MOUNT" "$LDAP_VAULT_POLICY_PREFIX" "$LDAP_ESO_ROLE"` (it merges the role's
   existing policies, `vault.sh:2333`, so `eso-apps` stays). Besides the policy it also re-writes
   `auth/kubernetes/config`, a ClusterRoleBinding and the role itself (`vault.sh:2303-2337`), exactly as `deploy_ldap`
   and hub recovery do.
2. `_argocd_seed_stock_demo_postgres`.
3. `_argocd_deploy_appproject` (applies `platform` and `shopping-cart` from the checkout).

Dry run: the dispatcher guard strips `--dry-run` and exports `DRY_RUN=1` (`scripts/k3d-manager:517-533`), so the
function never sees the flag. It checks `_dry_run_active` (convention at `argocd.sh:1284`): print the three steps, run
none of them (no Vault write, no apply).
Any step failing returns non-zero.

### 6. Docs

New `docs/howto/tw-stock-demo-hub.md` (no hub app list exists; checked 2026-11-30): what runs, namespace,
ApplicationSet, Vault key `secret/stock-demo/postgres`, the policy prefix, the prerequisite command, how to bump the
pinned SHA (the backfill Job is a Sync hook, so a bump re-runs it), the rollback below, and the promote-gate coupling:
a Degraded `hub-tw-stock-demo` (for example a failed CronJob run or Postgres down) stops `make hub-deploy` at
`appsets-reapply` (`argocd.sh:1232`, `:2191`) — fix the demo, then re-run. A failed backfill hook fails the sync
operation, not the app's health; the next sync re-creates it.

## Tests (`scripts/tests/plugins/argocd_tw_stock_demo.bats`, new; BATS, no cluster)

| ID | Test |
|---|---|
| M2b-T1 | ApplicationSet: hub-scoped (no app-cluster selector), destination namespace `stock-demo`, project `platform`, rollout stage `hub`, `preserveResourcesOnDeletion: true` at `spec.syncPolicy` (before `template:`, as `data-git.yaml:20-21`), not under the template |
| M2b-T2 | tw-stock-demo source `targetRevision` matches `^[0-9a-f]{40}$` (anchored on the value, comment stripped); k3d-manager source uses `${K3D_MANAGER_BRANCH}` |
| M2b-T3 | `externalsecret-pg.yaml`: store `vault-backend`/ClusterSecretStore, key `stock-demo/postgres`, target `stock-demo-pg`, sync wave `-1`, namespace `stock-demo` |
| M2b-T4 | datasource ExternalSecret: namespace `monitoring`, label `grafana_datasource: "1"`, uid `tw-stock-pg`, user `grafana_ro`; exactly one `data` entry, its `property: grafana_password`; no line matching `property: password$`; no `dataFrom`; no user `stockdemo`; `jsonData` has `maxOpenConns: 4` |
| M2b-T5 | `platform.yaml.tmpl` lists destination `stock-demo` on the in-cluster server; existing destinations unchanged (count + 1, `vectordb` still present) |
| M2b-T6 | seed with stubbed `_vault_login` and `_vault_exec_stream` (recording argv, order and stdin-ness; the stub prints Vault's messages on **stdout**, as the real helper does): (a) absent (`No value found at`) → login before the first probe, then exactly one `kv put` with `-cas=0`; (b) present with both keys → no write; (c) present without `grafana_password` (`not present in secret`) → exactly one `kv patch … -` with no `grafana_password=` in argv; (d) probe fails with another error (`Error reading … permission denied`) → no write, non-zero; in every case no 32-char literal in recorded argv and the stub is never called with `--stdin`. Plus one case through the **real** `_vault_exec_stream` with a stubbed `_kubectl` that writes `No value found at secret/data/stock-demo/postgres` to stderr and exits 2 → the seed takes the "absent" path |
| M2b-T7 | static, on the seed's function body: every `kv get` sits inside a single-quoted `sh -c` string ending `2>&1 >/dev/null`; no `urandom`, `openssl` or `RANDOM` outside those strings; no `--stdin`; `_vault_login` appears before the first `kv get` |
| M2b-T8 | `deploy_argocd_bootstrap` calls the stock-demo seed after the vectordb seed and before `_argocd_deploy_appproject`; `deploy_tw_stock_demo_prereqs` is defined above `deploy_argocd_bootstrap`; with stubs it calls the policy re-write, seed and AppProject in that order; `-h`, and `DRY_RUN=1` with no arguments, call none of them; positive control `DRY_RUN=0` calls all three; a prefix override without `stock-demo` fails before any call |
| M2b-T9 | the ESO policy prefix in `scripts/etc/ldap/vars.sh` contains `stock-demo`, and both ExternalSecrets' `remoteRef` keys start with a listed prefix (pattern of `argocd_vectordb.bats:87`) |
| M2b-T10 | no manifest under `scripts/etc/argocd/tw-stock-demo/` has a line matching `^kind: Secret$`, a literal password, or namespace `default` |

## What NOT to Do

- No secret value in any file, argument, log or test output; no `kind: Secret` in manifests.
- Do not point ArgoCD at a tw-stock-demo branch, tag name, `main` or `HEAD`; do not add repository credentials.
- Do not change existing AppProject destinations, existing ApplicationSets, the vectordb seed, or the existing entries of
  `LDAP_VAULT_POLICY_PREFIX` (append only).
- Do not change `argocd_check_values_branch` or the promote gate (operator accepted the coupling).
- No ClusterRole, no `cluster-admin`, nothing in `default`.
- No live cluster commands in tests or by the worker.

## Files

| File | Change |
|---|---|
| `scripts/etc/argocd/applicationsets/tw-stock-demo.yaml` | new |
| `scripts/etc/argocd/tw-stock-demo/externalsecret-pg.yaml` | new |
| `scripts/etc/argocd/tw-stock-demo/externalsecret-grafana-datasource.yaml` | new |
| `scripts/etc/argocd/projects/platform.yaml.tmpl` | edit |
| `scripts/etc/ldap/vars.sh` | edit (append prefix) |
| `scripts/plugins/argocd.sh` | edit |
| `scripts/tests/plugins/argocd_tw_stock_demo.bats` | new |
| `scripts/tests/plugins/argocd_vectordb.bats` | trap test, must still pass unchanged (line 110 order check) |
| `docs/howto/tw-stock-demo-hub.md` | new |

## Contract readers

Grep 2026-11-30 on `k3d-manager-v1.47.0` (`7b185455`).

| Contract | Readers / writers | Change |
|---|---|---|
| `scripts/etc/argocd/applicationsets/*.yaml` | `argocd.sh:1218` `_argocd_validate_appset_rollout_stages` (stage must be `hub`/`app-cluster`); `argocd.sh:1265` `_argocd_appset_stage_names`; `argocd.sh:1259-1263` `_argocd_appset_in_stage`; `argocd.sh:1314` `deploy_argocd_applicationsets`; `argocd.sh:1533` `_argocd_deploy_applicationsets`; `bin/k3dm-hub-deploy:200` (re-apply when the directory changes); `Makefile:521` `appsets-reapply`. Unaffected (fixed allowlists): `k3s-hostinger.sh:920`, `dev_hub.sh:440` | one more file, stage `hub` |
| Hub promote gate | `argocd.sh:1232` `_argocd_confirm_applicationset_stage hub` → `argocd_check_values_branch` (`:2099`; repo filter `:2158` checks only k3d-manager sources; `:2191` fails on any owned Application with health `Degraded`) | the k3d-manager source uses `${K3D_MANAGER_BRANCH}`, so the pin check passes; a Degraded demo blocks `hub-deploy` (accepted, documented) |
| AppProject `platform` | `argocd.sh:1104` `_argocd_deploy_appproject` (bootstrap, and now `deploy_tw_stock_demo_prereqs`) | one more destination |
| `LDAP_VAULT_POLICY_PREFIX` | writer `scripts/etc/ldap/vars.sh:79`; readers `ldap.sh:1136`, `hub_recovery.sh:85`, new `deploy_tw_stock_demo_prereqs`; test `argocd_vectordb.bats:87` | append `stock-demo` |
| Vault `secret/stock-demo/postgres` | new; writer `_argocd_seed_stock_demo_postgres`; readers the two ExternalSecrets via role `eso-ldap-directory` | new key |
| Secret `stock-demo-pg` keys `password`, `grafana_password` | tw-stock-demo `deploy/postgres.yaml`, `deploy/jobs.yaml` (M2a) | created by ESO |
| Grafana datasource uid `tw-stock-pg` | tw-stock-demo `dashboards/tw-stock-demo.json` | provided |
| Dispatcher deploy guard | `scripts/k3d-manager:536-543` (every `deploy_*` needs `--confirm` or `--dry-run`) | new `deploy_` function follows it |

## Acceptance

`must_not` items are red on pre-fix code only because the files do not exist yet; the E2 mutants carry the proof.

```yaml
must:
  - id: M2b-M1
    text: one hub Application deploys tw-stock-demo at a pinned commit plus the hub-only ExternalSecrets, ordered by sync waves, and deleting the ApplicationSet keeps the resources
  - id: M2b-M2
    text: the Postgres passwords are generated inside Vault once and never rotated, ESO may read them, and an existing hub gets them with one command
  - id: M2b-M3
    text: Grafana gets a datasource tw-stock-pg in monitoring that logs in as grafana_ro
must_not:
  - id: M2b-N1
    text: ArgoCD tracking a tw-stock-demo branch, tag name, main or HEAD
  - id: M2b-N2
    text: the owner password (property password or user stockdemo) in the Grafana datasource
  - id: M2b-N3
    text: a re-run of the seed rotating an existing password, including when the existence probe fails for another reason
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
    proves: [M2b-N1, M2b-N2, M2b-N3, M2b-N4]
    kind: offline
    command: Claude mutants (a) targetRevision main, (b) datasource uses property password, (c) seed always writes, (d) probe moved before _vault_login, (e) -cas=0 removed, (f) non-not-found probe error treated as absent, (g) patch passes grafana_password=<value> as an argument, (h) stock-demo dropped from the policy prefix, (i) password generated in the bash function and piped with --stdin, (j) probe redirect moved outside the pod
    intent: >-
      I break each rule on purpose and confirm a test catches it.
  - id: M2b-E3
    proves: [M2b-M1, M2b-M2, M2b-M3]
    kind: live
    command: after the operator's promote and prereqs command, Claude checks read-only on the hub (Application Synced/Healthy and status.sync.revisions[0] equals the pinned SHA, both ExternalSecrets Ready and no 403 for stock-demo in the ESO controller log, Jobs complete, rows in daily_bar, GET /api/datasources/uid/tw-stock-pg returns type grafana-postgresql-datasource and its health check passes, dashboard present, metrics scraped)
    intent: >-
      I confirm on the real hub that the demo is running, the data loaded, and the dashboard shows the K-line chart.
interface:
  - ./scripts/k3d-manager deploy_tw_stock_demo_prereqs --confirm
```

## Live rollout (operator, after M2a is landed and tagged and M2b is landed and on the release branch)

1. `make hub-promote-status` (Claude confirms CI is green on the head first).
2. `make hub-deploy REF=<head>`: promotes; the ApplicationSet directory changed, so the ApplicationSets are re-applied
   and Application `hub-tw-stock-demo` appears. It cannot sync yet (the project does not allow `stock-demo`); its health
   is Unknown, not Degraded, so the promote gate passes.
3. On the hub, confirm the checkout has the new command (`command grep -c '^function deploy_tw_stock_demo_prereqs'
   scripts/plugins/argocd.sh` prints 1; the hub checkout can lag the promote), then review AppProject drift: `ARGOCD_NAMESPACE=cicd envsubst '$ARGOCD_NAMESPACE' < scripts/etc/argocd/projects/platform.yaml.tmpl | kubectl diff --server-side -f -`
   and the same for `shopping-cart.yaml.tmpl` (the render `_argocd_deploy_appproject` uses, `argocd.sh:1121-1122`)
   (expect only the `stock-demo` destination; stop if anything else differs). Then
   `./scripts/k3d-manager deploy_tw_stock_demo_prereqs --confirm` (re-writes the ESO policy, Kubernetes auth config,
   ClusterRoleBinding and role, seeds Vault, updates the AppProject). The application controller refreshes the app when the AppProject changes and the automated sync starts;
   `retry` covers a slow ESO sync (about 12 minutes of budget).
4. If after the ExternalSecrets are Ready the datasource `tw-stock-pg` is absent in Grafana, restart Grafana:
   `kubectl -n monitoring rollout restart deploy/kube-prometheus-stack-grafana` (the sidecar's reload is unproven, see
   Hub facts).
5. Claude checks E3 read-only. Live quotes can only be checked Sunday–Thursday 17:00–21:35 Pacific.

**Rollback** (explicit steps; `make hub-rollback` alone only moves `deploy/hub` and leaves the ApplicationSet in place,
whose second source then disappears and the app goes to ComparisonError with workloads still running):

1. `kubectl -n cicd delete applicationset tw-stock-demo` — `preserveResourcesOnDeletion: true` keeps the namespace,
   PVC, Secrets and workloads.
2. `make hub-rollback` if the platform ref must also go back.
3. To remove the demo entirely: `kubectl delete namespace stock-demo` and
   `kubectl -n monitoring delete externalsecret,secret tw-stock-demo-grafana-datasource` (the Vault key and the
   policy prefix may stay; they are inert).

## Worker definition of done

BATS green under bash 5 and bash 3.2, `shellcheck -S warning scripts/plugins/argocd.sh` clean. Do not commit; list the
changed files in your last message.
