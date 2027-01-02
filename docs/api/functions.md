# Public Functions Reference

The pre-commit secret argument check is documented in [the secret arguments guide](../howto/secret-arguments-check.md).

All functions callable via `./scripts/k3d-manager <function> [args]`.

Use `-h` or `--help` with any function for a brief usage message:

```bash
./scripts/k3d-manager create_cluster -h
./scripts/k3d-manager deploy_vault -h
```

## Core

| Function | Location | Description |
|---|---|---|
| `create_cluster` | `scripts/lib/core.sh` | Create a cluster for the active provider |
| `destroy_cluster` | `scripts/lib/core.sh` | Delete the active provider's cluster |
| `deploy_cluster` | `scripts/lib/core.sh` | Provider-aware bootstrap (k3d or k3s) plus Istio |
| `expose_ingress` | `scripts/lib/core.sh` | Expose the cluster ingress externally |
| `setup_ingress_forward` | `scripts/lib/core.sh` | Set up port-forwarding for the ingress |
| `status_ingress_forward` | `scripts/lib/core.sh` | Show ingress forward status |
| `remove_ingress_forward` | `scripts/lib/core.sh` | Tear down ingress port-forwarding |

## Tests

| Function | Location | Description |
|---|---|---|
| `test_istio` | `scripts/lib/test.sh` | Run Istio validation tests |
| `test_vault` | `scripts/lib/test.sh` | Run Vault smoke tests |
| `test_eso` | `scripts/lib/test.sh` | Run ESO smoke tests |
| `test_jenkins` | `scripts/lib/test.sh` | Run Jenkins smoke tests |
| `test_jenkins_smoke` | `scripts/lib/test.sh` | Run full Jenkins smoke test suite |
| `test_keycloak` | `scripts/plugins/keycloak.sh` | Run Keycloak smoke tests |
| `keycloak_seed_smoke_user` | `scripts/plugins/keycloak.sh` | Seed the k3d-manager-owned `k3dm-smoke` Keycloak client + user (direct-access-grant enabled) and store the generated credential in the `identity/k3dm-smoke-user` Secret, so the health smoke can verify a real login without depending on app-owned client config; idempotent — re-run to restore after a realm reconcile (v1.17.0+) |
| `test_cert_rotation` | `scripts/lib/test.sh` | Validate TLS certificate rotation |
| `test_nfs_connectivity` | `scripts/lib/test.sh` | Check network connectivity to NFS |
| `test_nfs_direct` | `scripts/lib/test.sh` | Directly mount NFS for troubleshooting |

## Plugins

| Function | Location | Description |
|---|---|---|
| `deploy_vault` | `scripts/plugins/vault.sh` | Deploy HashiCorp Vault |
| `hub_recovery_reconcile` | `scripts/plugins/hub_recovery.sh` | Reconcile a post-rebuild hub cluster by restoring captured local-path PV claims, mirroring Vault root token + ArgoCD credentials, applying durable in-cluster registration, ESO policies, CVE reader Vault role, Keycloak/LDAP bootstrap, and provider-aware Cloudflare config. Runs plan/validate/targets internally; interactive prompts for sensitive writes via `--confirm` (v1.33.0+) |
| `hub_recovery_plan` | `scripts/plugins/hub_recovery.sh` | Read-only render of the seven durable hub local-path claim sources captured for a Kine control-plane recovery; uses stable `(namespace, claim)` identity rather than PVC UID. |
| `hub_recovery_validate` | `scripts/plugins/hub_recovery.sh` | Read-only fail-closed validation of the captured Kine database/token/PV export and exactly one source tree for each of the seven approved durable claims. |
| `hub_recovery_targets` | `scripts/plugins/hub_recovery.sh` | Read-only resolve of the current PV claim references, node affinity, and local-path targets into the exact target-map format accepted by recovery restore. |
| `hub_recovery_restore` | `scripts/plugins/hub_recovery.sh` | Render, or with explicit `--confirm` copy, the validated source claims into an exact new-target map after stateful consumers have been stopped. Does not recreate a cluster or delete a volume. |
| `hub_snapshot_capture` | `scripts/plugins/hub_snapshot.sh` | Capture hub state (PVCs + kine snapshot) locally and transfer to M2 remote storage via rsync; checksum-verified, with Loki recovery record written to Vault for unattended restore (v1.36.0+) |
| `hub_snapshot_list` | `scripts/plugins/hub_snapshot.sh` | List remote hub snapshots on M2 storage; read-only (v1.36.0+) |
| `hub_snapshot_guard_delete` | `scripts/plugins/hub_snapshot.sh` | Pre-delete guard used by `bin/cluster-down`: refuses to delete hub data unless M2 is reachable and holds a verified, recent snapshot; `DISCARD_HUB_DATA=1` overrides (v1.42.0+) |
| `hub_snapshot_retain_pvs` | `scripts/plugins/hub_snapshot.sh` | Set `persistentVolumeReclaimPolicy: Retain` on the hub's seven data PVs so deleting claims does not delete data (v1.42.0+) |
| `hub_snapshot_schedule` | `scripts/plugins/hub_snapshot.sh` | Install the `com.k3d-manager.hub-snapshot` LaunchAgent that runs a hub snapshot every Sunday at 02:30 local time; `make snapshot-schedule` (v1.43.8+) |
| `hub_snapshot_unschedule` | `scripts/plugins/hub_snapshot.sh` | Unload and remove the weekly snapshot LaunchAgent; `make snapshot-unschedule` (v1.43.8+) |
| `hub_snapshot_scheduled` | `scripts/plugins/hub_snapshot.sh` | Entry point the LaunchAgent calls: takes the snapshot lock (skips if a capture is already running) and runs `hub_snapshot_capture`, whose prune removes verified snapshots older than `K3DM_SNAPSHOT_MAX_AGE_DAYS` (30) while keeping the newest three (v1.43.8+) |
| `vault_dr_shards_save` | `scripts/plugins/vault.sh` | Save durable Vault unseal shards in the DR Keychain service. |
| `vault_dr_shards_export` | `scripts/plugins/vault.sh` | Stream the durable shard bundle for the operator's one-time transfer. |
| `vault_dr_shards_import` | `scripts/plugins/vault.sh` | Read a shard bundle from stdin into the DR Keychain service. |
| `hub_data_export` | `scripts/plugins/hub_data.sh` | Create an age-encrypted claim export in the data repository. |
| `hub_data_restore` | `scripts/plugins/hub_data.sh` | Verify and restore an encrypted export with node pre-binding. |
| `hub_data_export_setup` | `scripts/plugins/hub_data.sh` | Create the export service account and list-only Vault role, then self-test the login. |
| `hub_data_export_scheduled` | `scripts/plugins/hub_data.sh` | The LaunchAgent entry point: lock, export with batch-mode SSH, push `k3dm-hub-data-export` metrics. |
| `hub_data_export_schedule` | `scripts/plugins/hub_data.sh` | Render and bootstrap the 03:30 daily export LaunchAgent. |
| `hub_data_export_unschedule` | `scripts/plugins/hub_data.sh` | Boot out the daily export LaunchAgent. |
| `hub_data_prune` | `scripts/plugins/hub_data.sh` | Apply export retention on the `snapshots` branch; never prunes the newest or the last drill-proven export. |
| `hub_data_verify_vault_paths` | `scripts/plugins/hub_data.sh` | Check every Vault path in an export inventory exists after a restore; fails closed. |
| `configure_vault_app_auth_for_context` | `scripts/plugins/vault.sh` | Provider-agnostic Kubernetes auth configuration for app cluster; resolves kubeconfig context to cluster name before CA/server lookup (v1.10.0+) |
| `vault_install_unseal_watchdog` | `scripts/plugins/vault.sh` | Deploy in-cluster Vault auto-unseal watchdog CronJob (Tier 3 P2a); replays Shamir shard on `vault status` exit-code trigger |
| `vault_deploy_hub_into_context` | `scripts/plugins/vault.sh` | Provision hub Vault inside an app cluster with least-privilege `app-cluster-reader` policy and kubernetes-auth ClusterSecretStore (v1.10.0+) |
| `vault_seed_hub_into_context` | `scripts/plugins/vault.sh` | Mirror the canonical app-cluster secrets from the source-of-truth Vault into an app context's in-cluster Vault, with keyring + native k8s Secret backups (Tier 3 P3, v1.11.0+) |
| `vault_failover_hub_into_context` | `scripts/plugins/vault.sh` | Probe the active hub Vault and, on sustained failure, flip `HUB_VAULT_PROFILE`, re-seed the in-cluster Vault, and reconcile the app-cluster ClusterSecretStore; `--probe-only` checks health without flipping (Tier 3 P4, v1.11.0+) |
| `vault_install_failover_watchdog` | `scripts/plugins/vault.sh` | Install the `com.k3d-manager.vault-failover` LaunchAgent (StartInterval 300s) that runs `vault_failover_hub_into_context` against an app context (Tier 3 P4, v1.11.0+) |
| `deploy_eso` | `scripts/plugins/eso.sh` | Deploy External Secrets Operator |
| `deploy_argocd` | `scripts/plugins/argocd.sh` | Deploy ArgoCD |
| `deploy_argocd_bootstrap` | `scripts/plugins/argocd.sh` | Bootstrap ArgoCD with initial apps |
| `deploy_argocd_applicationsets` | `scripts/plugins/argocd.sh` | Surgically reapply **all** ApplicationSets so each `$values` source is pinned to the hub deployment ref (`${K3D_MANAGER_BRANCH}`, default `deploy/hub` since v1.43.15; previously the checked-out branch); does NOT redeploy the image updater or platform-ops (unlike `deploy_argocd_bootstrap`); self-verifies with `argocd_check_values_branch` unless `--no-verify`. Run via `make appsets-reapply`; rerun only when ApplicationSet manifests change, since promotion moves `deploy/hub` itself (v1.29.0+) |
| `argocd_check_values_branch` | `scripts/plugins/argocd.sh` | Report ArgoCD Applications whose `$values` source `targetRevision` has drifted from the expected ref (default `deploy/hub` since v1.43.15; `make appsets-check`); returns 1 on drift, 2 if Applications cannot be read (v1.18.0+) |
| `argocd_upgrade` | `scripts/plugins/argocd.sh` | Upgrade the hub Argo CD Helm release to the pinned `ARGOCD_HELM_CHART_VERSION` (or `--to <version>`); refuses a non-hub context, an unreachable hub, a non-deployed release or a downgrade without `--allow-downgrade`; `--dry-run` previews. Run via `make argocd-upgrade` (v1.43.7) |
| `argocd_reclaim_release_ownership` | `scripts/plugins/argocd.sh` | Dry-run by default; with `--confirm`, strips `argocd-controller` managedFields entries and the `argocd.argoproj.io/instance` label from ArgoCD Helm release ConfigMaps/Secrets/ServiceAccounts (left by an Application that rendered the argo-cd chart into the hub) so `helm upgrade argocd` no longer hits SSA conflicts, and deletes orphan ServiceAccounts; orphan ConfigMaps/Secrets are only reported (v1.34.0+) |
| `argocd_reconcile_app_cluster_registrations` | `scripts/plugins/argocd.sh` | Reconcile every app cluster declared in `scripts/etc/argocd/app-clusters.tsv` back into the hub, so a hub rebuild no longer silently drops a registration; `make status` reports a `REGISTRATION GAP` when one is missing (v1.37.0+) |
| `argocd_sync_webhook_token_secret` | `scripts/plugins/argocd.sh` | Read the `k3dm-webhook-token` value from macOS Keychain and create/update the `cicd/k3dm-webhook-token` Secret idempotently; called automatically from `deploy_argocd_platform_ops` so the webhook secret survives cluster rebuild; token is never passed via argv, only stdin under `_no_trace` (v1.18.0+) |
| `argocd_sync_notifications_slack_secret` | `scripts/plugins/argocd.sh` | Copy the platform-ops Slack incoming-webhook URL from the Keychain item `k3dm-platform-ops-slack-url` into the `platform-ops-notifications` Secret (namespace arg, default `platform-ops`); no-op when the item is absent; the value goes through a temp patch file under `_no_trace`, never argv (v1.43.12) |
| `deploy_argocd_platform_ops` | `scripts/plugins/argocd.sh` | Deploy the `platform-ops` namespace, RBAC, CVE-scan CronJob, and notification Secret for the ArgoCD CVE auto-patch pipeline; CronJob runs on the Hub cluster and patches cluster secrets directly (no webhook dependency); notification channels (SendGrid/PagerDuty/email) enable only when their env vars are set; invoked by `make platform-ops` (v1.18.0+) |
| `app_cve_scan_trigger` | `scripts/plugins/observability.sh` | Trigger the app-cluster CVE scan CronJob, wait for the manually created Job, and report its outcome; additive only, exposed to Slack `/k3dm` for operator-role callers (v1.37.0+) |
| `deploy_istio_ambient` | `scripts/plugins/istio_ambient.sh` | Deploy Istio ambient mesh on the app cluster via ArgoCD ApplicationSet; applies ztunnel + istio-cni with substrate-aware CNI directory configuration (Cilium or k3s flannel) (v1.16.0+) |
| `smoke_run` | `scripts/plugins/smoke.sh` | Run unified smoke health checks with tiered Tier-1/Tier-2 semantics; skip-tier gates prevent a lower tier's absence from failing the run; report passes/skipped/failures in JSON (v1.36.0+) |
| `deploy_keycloak` | `scripts/plugins/keycloak.sh` | Deploy Keycloak identity provider |
| `deploy_jenkins` | `scripts/plugins/jenkins.sh` | Deploy Jenkins |
| `deploy_ldap` | `scripts/plugins/ldap.sh` | Deploy OpenLDAP directory service |
| `deploy_ad` | `scripts/plugins/ldap.sh` | Deploy Active Directory schema (local dev) |
| `deploy_smb_csi` | `scripts/plugins/smb-csi.sh` | Deploy SMB CSI driver |
| `create_az_sp` | `scripts/plugins/azure.sh` | Create an Azure service principal |
| `deploy_azure_eso` | `scripts/plugins/azure.sh` | Deploy Azure ESO resources |
| `eso_akv` | `scripts/plugins/azure.sh` | Manage Azure Key Vault ESO integration |
| `configure_vault_argocd_repos` | `scripts/plugins/argocd.sh` | Configure Vault-managed deploy keys for ArgoCD repos |
| `deploy_cert_manager` | `scripts/plugins/cert-manager.sh` | Install cert-manager and configure ACME ClusterIssuers |
| `add_ubuntu_k3s_cluster` | `scripts/plugins/shopping_cart.sh` | Export Ubuntu kubeconfig and register cluster in ArgoCD |
| `deploy_shopping_cart_data` | `scripts/plugins/shopping_cart.sh` | Wait for ArgoCD to create data-layer StatefulSets; poll PostgreSQL/MinIO readiness; apply and wait for Vault-backed ExternalSecrets |
| `shopping_cart_sync_vault_backed_secrets` | `scripts/plugins/shopping_cart.sh` | Sync Vault-managed credentials to Kubernetes ExternalSecrets for data services |
| `shopping_cart_resolve_ghcr_pat` | `scripts/plugins/shopping_cart.sh` | Resolve GitHub Container Registry PAT from env, Vault, or gh CLI |
| `shopping_cart_create_ghcr_pull_secret` | `scripts/plugins/shopping_cart.sh` | Create Kubernetes image pull secret for GHCR in all required namespaces |
| `shopping_cart_create_vault_bridge` | `scripts/plugins/shopping_cart.sh` | Establish Vault connectivity bridge (reverse SSH tunnel) to app cluster |
| `shopping_cart_install_helm_and_eso` | `scripts/plugins/shopping_cart.sh` | Install Helm and External Secrets Operator on app cluster |
| `shopping_cart_apply_vault_token_and_cluster_secret_store` | `scripts/plugins/shopping_cart.sh` | Configure Vault token secret and SecretStore on app cluster for ESO |
| `shopping_cart_seed_sandbox_vault_kv` | `scripts/plugins/shopping_cart.sh` | Seed Vault KV store with shopping-cart database and service credentials |
| `shopping_cart_reconcile_product_catalog` | `scripts/plugins/shopping_cart.sh` | Reconcile ArgoCD ApplicationSet drift for product-catalog application |
| `shopping_cart_reconcile_order_service` | `scripts/plugins/shopping_cart.sh` | Reconcile ArgoCD ApplicationSet drift for order-service application |
| `register_shopping_cart_apps` | `scripts/plugins/shopping_cart.sh` | Apply shopping cart ArgoCD Application CRs |
| `deploy_app_cluster` | `scripts/plugins/shopping_cart.sh` | Install k3s on EC2 via k3sup and merge kubeconfig |
| `hello` | `scripts/plugins/hello.sh` | Example plugin |
| `tunnel_start` | `scripts/plugins/tunnel.sh` | Start autossh SSH tunnel with launchd persistence; unscoped agents require an explicit `TUNNEL_SSH_HOST` and refuse to repoint to a different host unless `TUNNEL_FORCE_HOST=1` |
| `tunnel_stop` | `scripts/plugins/tunnel.sh` | Stop the SSH tunnel and unload launchd job |
| `tunnel_status` | `scripts/plugins/tunnel.sh` | Show tunnel process and launchd status |
| `acg_get_credentials` | `scripts/plugins/acg.sh` | Extract AWS credentials from Pluralsight Cloud Access via Playwright persistent context and write to `~/.aws/credentials` |
| `acg_import_credentials` | `scripts/plugins/acg.sh` | Deprecated alias for `aws_import_credentials` — use `aws_import_credentials` instead |
| `acg_provision` | `scripts/plugins/acg.sh` | Provision ACG sandbox 3-node cluster via CloudFormation (server + 2 agents); `--recreate` tears down and re-provisions |
| `acg_status` | `scripts/plugins/acg.sh` | Show ACG instance state, public IP, and k3s health |
| `acg_extend` | `scripts/plugins/acg.sh` | Open ACG sandbox page to extend TTL (+4h) |
| `acg_watch` | `scripts/plugins/acg.sh` | Background TTL watcher — extends sandbox TTL every 3.5h while EC2 instance is alive |
| `acg_teardown` | `scripts/plugins/acg.sh` | Delete ACG CloudFormation stack and remove ubuntu-k3s kubeconfig context |
| `aws_import_credentials` | `scripts/plugins/aws.sh` | Write AWS credentials from stdin to `~/.aws/credentials`; supports CSV, quoted/unquoted export, Pluralsight label, and credentials file formats |
| `gemini_install` | `scripts/plugins/gemini.sh` | Verify the browser-automation stack is installed (Antigravity CLI `agy`, IDE, Playwright MCP) — retargeted from the retired `@google/gemini-cli` in v1.8.0 |
| `gemini_trigger_copilot_review` | `scripts/plugins/gemini.sh` | Trigger GitHub Copilot coding agent task via Playwright CDP automation |
| `gemini_poll_task` | `scripts/plugins/gemini.sh` | Poll a Copilot coding agent task until complete; print full output verbatim |
| `acg_extend_playwright` | `scripts/plugins/acg.sh` | Extend ACG sandbox TTL via Playwright automation (public dispatcher entry point for `_acg_extend_playwright`) |
| `acg_restart` | `scripts/plugins/acg.sh` | Delete the expired ACG sandbox and start a fresh one via Playwright/CDP automation, then extract credentials; recovers from an expired sandbox with no manual clicks (v1.16.0+) |
| `acg_check_ttl` | `scripts/lib/foundation/scripts/lib/acg/acg.sh` | Read ACG sandbox TTL via Playwright and print remaining minutes; returns -1 if unparseable |
| `ssm_wait` | `scripts/plugins/ssm.sh` | Wait until an EC2 instance is registered and reachable via SSM (polls `ssm describe-instance-information`) |
| `ssm_exec` | `scripts/plugins/ssm.sh` | Run a shell command on an EC2 instance via SSM `send-command`; prints command output/results after execution |
| `ssm_tunnel` | `scripts/plugins/ssm.sh` | Open an SSM port-forward tunnel to an EC2 instance (wraps `aws ssm start-session --document-name AWS-StartPortForwardingSession`) |
| `register_app_cluster` | `scripts/plugins/argocd.sh` | Register the app cluster (ubuntu-k3s) as an ArgoCD managed cluster |
| `vcluster_create` | `scripts/plugins/vcluster.sh` | Create a virtual Kubernetes cluster inside the infra cluster; exports kubeconfig to `~/.kube/vclusters/<name>.yaml` |
| `vcluster_destroy` | `scripts/plugins/vcluster.sh` | Delete a vCluster and remove its kubeconfig file |
| `vcluster_use` | `scripts/plugins/vcluster.sh` | Merge vCluster kubeconfig into `~/.kube/config` and switch active context |
| `vcluster_list` | `scripts/plugins/vcluster.sh` | List all vClusters in the active namespace |
| `vcluster_up` | `scripts/plugins/vcluster.sh` | Create or verify the isolated `throwaway-vc` k3d host cluster and vCluster without changing `~/.kube/config`; network policies inside the vCluster are enforced. Run `make vcluster-down` before upgrading a cluster created before this change (`make vcluster-up`) |
| `vcluster_down` | `scripts/plugins/vcluster.sh` | Remove only the isolated `throwaway-vc` host cluster and its kubeconfigs (`make vcluster-down`) |
| `e2e_verify_vcluster` | `scripts/plugins/e2e.sh` | Tier 1 e2e: stand up the shopping-cart substrate in a throwaway vCluster, run the Playwright api+flows suite as an in-cluster Job, write an exit-code-faithful JSON summary, and tear the vCluster down on success or failure. Optional arg = candidate image ref for the service under test |
| `e2e_verify_sandbox` | `scripts/plugins/e2e.sh` | Tier 2 e2e: run the Stripe Playwright flow in a self-contained ACG `ubuntu-k3s` sandbox with disposable in-sandbox ArgoCD, deploy-time substrate overrides, `tier=sandbox`/`project=stripe` reporting, and no hub registration or teardown |
| `e2e_prune_images` | `scripts/plugins/e2e.sh` | Prune local Docker images older than `--days N` (default `E2E_IMAGE_PRUNE_DAYS` or 30) that are not part of the E2E working set. **Dry run by default** — `--apply` is required to remove anything. Never removes an image the `scripts/etc/e2e` substrate pulls, the test-runner image, an image backing any container, or a `repo:tag` matching `E2E_IMAGE_PRUNE_KEEP`; uses `docker image rm` without `-f` so a still-referenced image is skipped, and leaves dangling images to `docker image prune` |
| `e2e_runner_preflight` | `scripts/plugins/e2e_remote.sh` | Gate a remote runner and print a structured `status=` result (available / unreachable / …). Read-only — never starts a run |
| `e2e_runner_bootstrap` | `scripts/plugins/e2e_remote.sh` | Bring a remote runner to a dispatch-ready state (start OrbStack, reconcile the cluster, verify the vCluster CLI), then run `e2e_runner_preflight` |
| `e2e_runner_status` | `scripts/plugins/e2e_remote.sh` | Read-only runner reachability + capacity report (cpu idle, free memory, free disk). Never mutates |
| `e2e_runner_dispatch` | `scripts/plugins/e2e_remote.sh` | Run the Tier 1 harness on an allowlisted remote runner (`make e2e-remote RUNNER=m2 [DIGEST=…]`). Prepares an e2e-owned clean clone pinned to the dispatched M4 commit, refuses unpushed commits and malformed repository URLs, and copies the run summary and per-test failure sidecar back beside the dispatch transcript. No local fallback (v1.34.0+) |
| `e2e_runner_health` | `scripts/plugins/e2e_remote.sh` | Report hub health and runner availability as **distinct** lines so a hub outage is distinguishable from a runner outage. A merely unavailable runner is a warning (exit 0) unless `E2E_RUN_REQUESTED=1` or `E2E_FRESHNESS_ALERT=1`; a hub outage is always non-zero |
| `e2e_runner_replay` | `scripts/plugins/e2e_remote.sh` | Explicit, bounded replay (from the M4) of a runner's retained `publication_pending` results. Never runs automatically |
| `e2e_runner_unlock` | `scripts/plugins/e2e_remote.sh` | Clear a **stale** runner lock after bounded age and no-live-run checks. Refuses a fresh lock or one whose runner still has an E2E process running; never automatic |
| `e2e_runner_publish_back` | `scripts/plugins/e2e_remote.sh` | Runs **on the runner**: push a finished run's result to the M4 hub, synthesizing a failed summary when the run left none and retaining the result as `publication_pending` when no M4 target is reachable. Always returns 0 so it cannot mask the E2E exit code |
| `e2e_runner_publish_replay` | `scripts/plugins/e2e_remote.sh` | Runs **on the runner**: bounded replay of retained `publication_pending` files only. Renames a published marker so a re-run is idempotent; never creates new results |
| `e2e_result_publish` | `scripts/plugins/e2e_remote.sh` | The SSH **forced command** for the dedicated M2 publisher principal and the only writer of the hub e2e-result ConfigMap for remote runs. Reads exactly one JSON result document on stdin, validates it, ignores `SSH_ORIGINAL_COMMAND`, accepts no kubeconfig/namespace/manifest/kubectl argument from the caller, assigns the hub context internally, and is idempotent per run id |
| `e2e_result_publisher_install` | `scripts/plugins/e2e_remote.sh` | Install the restricted `authorized_keys` entry for the M2 publisher principal: forces `e2e_result_publish`, disables pty/forwarding/shell, idempotent via a marker comment. Never installs a personal or admin key |
| `ldap_get_user_password` | `scripts/plugins/ldap.sh` | Retrieve an LDAP user's current password from Vault |
| `copilot_triage_pod` | `scripts/plugins/copilot.sh` | Collect `kubectl describe pod` + last 100 log lines and pass to `_ai_agent_review` for diagnosis; backend selected by `AI_REVIEW_FUNC`; requires `K3DM_ENABLE_AI=1` |
| `copilot_draft_spec` | `scripts/plugins/copilot.sh` | Collect recent git log + changed files and pass to `_ai_agent_review` to scaffold a `docs/bugs/` spec; backend selected by `AI_REVIEW_FUNC`; requires `K3DM_ENABLE_AI=1` |
| `deploy_observability` | `scripts/plugins/observability.sh` | Apply Hub `observability` ApplicationSet — kube-prometheus-stack 67.9.0 + Trivy Operator 0.24.1 with ServiceMonitor scraping to local k3d; Grafana federates ACG Prometheus via `host.internal:19090` |
| `observability_apply_private_overlay` | `scripts/plugins/observability.sh` | Validate and apply private monitoring Probe and PrometheusRule files to the hub (`make private-overlay`); no-op when the private folder is absent |
| `deploy_observability_acg` | `scripts/plugins/observability.sh` | Apply ACG `observability-acg` ApplicationSet — minimal Prometheus (NodePort 30090, no Grafana) + Trivy Operator 0.24.1 with ServiceMonitor scraping to ubuntu-k3s |
| `observability_install_prometheus_rotator` | `scripts/plugins/observability.sh` | Install and load the macOS LaunchAgent `com.k3d-manager.prometheus-credential-rotator` from its plist template; no-op off macOS or when `launchctl`/`kubectl` is missing; `K3DM_AGENT_LOAD=0` writes the plist without loading it (v1.43.12) |
| `observability_install_prometheus_auth_proxy` | `scripts/plugins/observability.sh` | Install and load only the Prometheus auth proxy LaunchAgent (`make install-prometheus-auth-proxy`) (v1.51.2) |
| `observability_status` | `scripts/plugins/observability.sh` | Show pod status for `monitoring` and `trivy-system` namespaces on both Hub (k3d) and ACG (ubuntu-k3s) |
| `observability_seed_grafana` | `scripts/plugins/observability.sh` | Public entrypoint: seed the Grafana Vault KV store with fresh admin credentials if absent (idempotent fresh-generate strategy); callable during cluster bring-up for self-healing after Vault raft wipe on rebuild (v1.29.0+) |
| `observability_alertmanager_config` | `scripts/plugins/observability.sh` | Apply the Alertmanager config to the hub by default (`make alertmanager-config`) or Hostinger (`make alertmanager-config CONTEXT=ubuntu-hostinger`); only these two contexts are accepted, and the Hostinger config omits Slack (v1.42.0+) |
| `alertmanager-slack-secret` | `Makefile` | Read and validate the Hub-only urgent-alert Slack incoming webhook URL, then store it in Vault without a Keychain copy |
| `trivy_scan_report` | `scripts/plugins/observability.sh` | Print VulnerabilityReport summary (namespace, name, critical, high counts) for both Hub and ACG clusters |
| `signing_init` | `scripts/plugins/signing.sh` | Initialize cosign keypair: generate or restore from Keychain backup (prefer restore if available), write to Vault `secret/cosign/signing`, mirror public key via ESO, backup private key to Keychain, install read-only Vault policy |
| `signing_status` | `scripts/plugins/signing.sh` | Report cosign key material status: `vault_key` (present/absent), `keychain_backup` (present/absent), `eso_public_secret` (present/absent) |
| `signing_rotate_key` | `scripts/plugins/signing.sh` | Regenerate cosign keypair and rotate the Vault store; public key re-mirrored via ESO; old private key discarded (v1.27.0+) |
| `signing_restore` | `scripts/plugins/signing.sh` | Restore cosign key material from Keychain backup into Vault; non-destructive if Vault key already present; idempotent, safe to run anytime (e.g. after cluster rebuild wipes Vault raft). Logs in to Vault automatically (v1.29.0+) |
| `deploy_image_signing` | `scripts/plugins/signing.sh` | Deploy Kyverno `verifyImages` ClusterPolicy for the CVE-loop ADMIT latch; ships inert in `Audit` mode; enforcement gated behind `SIGNING_ALLOW_ENFORCE=1` (v1.27.0+) |
| `oci_backup` | `scripts/lib/providers/k3s-oci-storage.sh` | Create etcd snapshot via `kubectl exec` and push to OCI object storage; validates snapshot name format and runs automatically after `k3s-oci` deploy |
| `oci_restore` | `scripts/lib/providers/k3s-oci-storage.sh` | Pull etcd snapshot from OCI object storage and restore to running k3s cluster via `kubectl exec`; verifies download and validates snapshot integrity before restore |

### `acg_get_credentials`

Extracts AWS credentials from the Pluralsight Cloud Sandbox "Cloud Access" panel via Playwright `launchPersistentContext` (persisted auth dir `~/.local/share/k3d-manager/playwright-auth`) and writes them to `~/.aws/credentials` under `[default]`. Falls back with instructions to use `acg_import_credentials` if Playwright extraction fails. Set `PLURALSIGHT_EMAIL` to assist Google Password Manager auto-fill when the session has expired.

**Usage:** `./scripts/k3d-manager acg_get_credentials [sandbox-url]`

### `aws_import_credentials`

Reads an AWS credentials block from stdin and writes to `~/.aws/credentials` under `[default]`. Supports multiple input formats:

| Format | Example |
|---|---|
| CSV (IAM Download) | `Access key ID,Secret access key` header + data row |
| Quoted export | `export AWS_ACCESS_KEY_ID="AKIA..."` |
| Unquoted export | `export AWS_ACCESS_KEY_ID=AKIA...` |
| Pluralsight label | `AWS Access Key ID: AKIA...` |
| Credentials file | `[default]` block passthrough |

**Usage:** `pbpaste | ./scripts/k3d-manager aws_import_credentials`

### `acg_import_credentials`

Deprecated alias for `aws_import_credentials`. Kept for backwards compatibility.

**Usage:** `pbpaste | ./scripts/k3d-manager acg_import_credentials`

### `acg_provision`

Provisions the ACG sandbox EC2 instance. Requires `--confirm`. With `--recreate`, tears down any existing instance first.

**Usage:** `./scripts/k3d-manager acg_provision --confirm [--recreate]`

### `acg_watch`

Starts a background loop that extends the ACG sandbox TTL via `_acg_extend_playwright` every `interval_seconds` (default 12600 = 3.5h). Stops automatically when the EC2 instance is gone.

**Usage:** `acg_watch [interval_seconds]` (typically called as `acg_watch &` from `_provider_k3s_aws_deploy_cluster`)

### `signing_init`

Idempotently seeds the cosign signing key pair. If Vault `secret/cosign/signing` already holds `cosign.key`, does nothing. Otherwise generates a password-encrypted key pair, writes `cosign.key`/`cosign.password`/`cosign.pub` to Vault, backs the private key + password up to the macOS Keychain (`k3d-manager-signing`), applies the read-only verifier Vault policy, grants ESO read, and projects `cosign.pub` into the admission namespace as the `cosign-public-key` Secret via ESO. Key material never appears in argv/logs. Source: `scripts/plugins/signing.sh`.

**Usage:** `./scripts/k3d-manager signing_init [vault_ns] [vault_release]`

### `signing_status`

Reports `vault_key`, `keychain_backup`, and `eso_public_secret` presence; returns non-zero if any is absent. Source: `scripts/plugins/signing.sh`.

### `signing_rotate_key`

Generates a fresh key pair and re-seeds Vault + Keychain + ESO pub Secret. Warns that previously-signed images must be re-signed or the old public key retained for an overlap window. Source: `scripts/plugins/signing.sh`.

### `deploy_image_signing`

Installs Kyverno (pinned chart `SIGNING_KYVERNO_HELM_CHART_VERSION`, A08) and applies the `verify-first-party-images` cosign `verifyImages` ClusterPolicy, scoped to `ghcr.io/wilddog64/*` images in the `shopping-cart-apps`/`shopping-cart-payment` namespaces only. The public key is injected at apply time from the in-cluster `cosign-public-key` ESO Secret. Staged **Audit → Enforce** (decision D2): `--audit` (default) reports would-be-blocks; `--enforce` blocks unsigned first-party pods and is gated behind `SIGNING_ALLOW_ENFORCE=1` (flip only after Audit is clean). Run against the **app cluster** context, not the hub. Source: `scripts/plugins/signing.sh`. See `docs/howto/image-signing.md`.

**Usage:** `./scripts/k3d-manager deploy_image_signing [--audit|--enforce]`

## Running Tests

```bash
./scripts/k3d-manager test all            # run all suites
./scripts/k3d-manager test core           # run the core suite
./scripts/k3d-manager test plugins        # run the plugins suite
./scripts/k3d-manager test lib            # run the lib suite
./scripts/k3d-manager test install_k3d    # run a single .bats file
./scripts/k3d-manager test install_k3d --case "_install_k3d exports INSTALL_DIR"
./scripts/k3d-manager test -v install_k3d --case "_install_k3d exports INSTALL_DIR"
```

Failed runs keep logs in `scratch/test-logs/<suite>/<case-hash>/<timestamp>.log`.

## Installation Helpers

### `_ensure_antigravity_ide`

Installs the Antigravity IDE if not already present.

| Platform | Method |
|---|---|
| macOS | `brew install --cask antigravity` |
| Debian/Ubuntu | `apt-get install -y antigravity` |
| RedHat/Fedora | `dnf install -y antigravity` |

Returns 0 if installed; calls `_err` if all methods fail.

### `_ensure_antigravity_mcp_playwright`

Ensures Antigravity is configured to launch the Playwright MCP server. Requires `jq`.
- Determines `mcp_config.json` path via `_antigravity_mcp_config_path()`
- Creates the file if missing
- Adds the `playwright` entry `{ "command": "npx", "args": ["-y", "@playwright/mcp@<version>"] }` if not already present; version is read from `PLAYWRIGHT_MCP_VERSION` env var (defaults to a pinned version defined in the helper — does **not** float to `latest`)

### `_antigravity_browser_ready`

Waits for Antigravity (launched with `--remote-debugging-port=9222`) to expose the WebSocket endpoint. Defined in `scripts/lib/foundation/scripts/lib/system.sh`. This is the only `_antigravity_*` probe helper left; the ACG browser path uses `_browser_launch` and `_cdp_browser_ready` below.

```
_antigravity_browser_ready [timeout_seconds]
```

Returns 0 when port 9222 responds to `curl -sf http://localhost:9222/json`; otherwise calls `_err` after the timeout.

### `_browser_launch`

Ensures the Playwright-managed Chromium CDP endpoint is available, launching it when needed and then running the ACG session check. Defined in `scripts/lib/foundation/scripts/lib/acg/cdp.sh`. The browser profile is `pw-profile` (`PLAYWRIGHT_AUTH_DIR`).

### `_cdp_browser_ready`

Waits for the CDP endpoint (`PLAYWRIGHT_CDP_HOST` / `PLAYWRIGHT_CDP_PORT`, default `127.0.0.1:9222`) to respond to `curl -sf .../json`; otherwise calls `_err` after the timeout.

```
_cdp_browser_ready [timeout_seconds]
```

### `_cdp_ensure_acg_session`

Checks whether the user is logged into Pluralsight's Cloud Playground in the CDP browser (via Playwright). Called by `_browser_launch`. Set `K3DM_ACG_SKIP_SESSION_CHECK=1` to bypass it (for example in CI, or when Playwright cannot launch).

| Env Var | Default | Description |
|---|---|---|
| `K3DM_ACG_SKIP_SESSION_CHECK` | `0` | Set to `1` to bypass the Pluralsight session check (useful for CI or if Playwright cannot launch) |

### `_install_tailscale_app`

Installs the Tailscale Standalone app (bundle `io.tailscale.ipn.macsys`) with `brew install --cask tailscale-app`; macOS only. Wrapped by `make install-tailscale` (lib-foundation v0.5.11+, k3d-manager v1.46.0+).

- Refuses, without changing anything, when the Homebrew `tailscale` formula is installed or `/Applications/Tailscale.app` is the App Store variant (`io.tailscale.ipn.macos`) or an unknown bundle.
- Returns 0 without reinstalling when the Standalone app is already present.
- `TAILSCALE_APP_DIR` overrides the app path (default `/Applications/Tailscale.app`).

Runbook: [`docs/howto/tailscale-break-glass.md`](../howto/tailscale-break-glass.md). Source: `scripts/lib/foundation/scripts/lib/system.sh`.
