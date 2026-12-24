# GitHub Copilot Instructions — k3d-manager

k3d-manager is a modular Bash utility for managing local Kubernetes development clusters.
Use the rules below to shape all code suggestions and PR reviews.

---

## Architecture

- **Entry point**: `scripts/k3d-manager` — dispatcher with lazy plugin loading.
- **Core libraries**: `scripts/lib/system.sh`, `scripts/lib/core.sh`, `scripts/lib/agent_rigor.sh`.
- **Plugins**: `scripts/plugins/` — sourced on demand, no side effects at source time.
- **Privilege escalation**: always via `_run_command --prefer-sudo` or `--require-sudo` — never bare `sudo`.
- **OS detection**: always via `_detect_platform` — never inline `_is_mac`/`_is_debian_family` dispatch chains.
- **Secret backends**: interface in `scripts/lib/secret_backends/` — Vault is complete, others stubbed.
- **Cluster providers**: `scripts/lib/providers/` — `k3d`, `orbstack`, `k3s-aws`, `k3s-oci`, `k3s-gcp`, `k3s-az`, `k3s-hostinger`. **v1.28.0+: parallel multi-cloud supported** — multiple providers can be active concurrently. Provider-scoped state stored under `${_ACG_STATE_DIR}/<provider>/` via `scripts/lib/provider.sh` helpers (`_acg_record_provider`, `_acg_unrecord_provider`, `_acg_list_active_providers`). `bin/require-unambiguous-provider` gate refuses bare `make down/status` when ≥2 providers live + no explicit `CLUSTER_PROVIDER`. Self-resolution: explicit env > active-provider file (legacy fallback) > reachable-context probe > default `k3s-aws`.
- **ACG plugin**: `scripts/plugins/acg.sh` — `acg_get_credentials`, `acg_provision`, `acg_status`, `acg_extend`, `acg_watch`, `acg_teardown`. Manages Pluralsight ACG sandbox lifecycle via CloudFormation + k3sup (AWS) or GCP.
- **GCP plugin**: `scripts/plugins/gcp.sh` — `gcp_login`, `gcp_get_credentials`. OAuth automation via CDP; GCE cluster provisioning via k3sup.
- **Playwright**: `scripts/lib/foundation/scripts/lib/acg/playwright/` — static Node.js scripts: `acg_credentials.js` (AWS/GCP credential extraction), `acg_extend.js` (sandbox TTL extend), `gcp_login.js` (Google OAuth flow automation). All connect to Chrome via CDP (`localhost:9222`). Source of truth is `wilddog64/lib-foundation` (the standalone `lib-acg` repo was absorbed into lib-foundation as of v1.8.0); pulled into k3d-manager as part of the lib-foundation git subtree under `scripts/lib/foundation/`.
- **Browser automation**: `scripts/plugins/gemini.sh` — `_browser_launch`. Launches Chrome with `--remote-debugging-port=9222 --password-store=basic`. On Linux, `--no-sandbox` is added only when running as root (`$EUID -eq 0`) or `ANTIGRAVITY_CHROME_NO_SANDBOX=1`. As of v1.8.0 the Copilot-review functions invoke the Go-based Antigravity CLI (`agy --dangerously-skip-permissions`) — the retired `@google/gemini-cli` is no longer used; public `gemini_*` names are retained.
- **ACG module (absorbed)**: `scripts/lib/foundation/scripts/lib/acg/` — ACG/GCP Playwright automation library, now part of lib-foundation (`wilddog64/lib-foundation`). Contains `scripts/plugins/acg.sh`, `scripts/plugins/gcp.sh`, `scripts/lib/cdp.sh`, `playwright/` scripts, and `scripts/vars.sh`. k3d-manager stubs in `scripts/plugins/acg.sh`, `scripts/plugins/gcp.sh`, and `scripts/plugins/gemini.sh`, plus `bin/cluster-up`/`bin/cluster-refresh`, repoint here. The standalone `scripts/lib/acg/` subtree and its `lib-acg` git remote were removed in v1.8.0.
- **Tunnel**: `scripts/plugins/tunnel.sh` — `tunnel_start`, `tunnel_stop`, `tunnel_status`. autossh + launchd; forward tunnel (k3s API :6443) + reverse tunnel (Vault :8200).
- **Vault plugin**: `scripts/plugins/vault.sh` — `vault_init`, `vault_install_unseal_watchdog` (Tier 3 P2a in-cluster unseal watchdog CronJob), `configure_vault_app_auth_for_context` (provider-agnostic Kubernetes auth for app clusters, v1.10.0+), `vault_deploy_hub_into_context` (hub-Vault relocation into app cluster, v1.10.0+). Vault server lifecycle and app-cluster auth config; portable across providers (EKS/AKS/ACG/Azure/OCI/Hostinger).
- **AWS helpers**: `scripts/plugins/aws.sh` — `aws_import_credentials`.
- **Shopping Cart plugin**: `scripts/plugins/shopping_cart.sh` — `add_ubuntu_k3s_cluster`, `deploy_shopping_cart_data`, `shopping_cart_sync_vault_backed_secrets`, `shopping_cart_load_ghcr_pat_*`, `shopping_cart_resolve_ghcr_pat`, `shopping_cart_create_ghcr_pull_secret`, `shopping_cart_create_vault_bridge`, `shopping_cart_install_helm_and_eso`, `shopping_cart_apply_vault_token_and_cluster_secret_store`, `shopping_cart_seed_sandbox_vault_kv`, `shopping_cart_prepare_*`, `shopping_cart_reconcile_*`, `register_shopping_cart_apps`, `deploy_app_cluster`. Manages full-stack shopping-cart app deployment with ESO credential sync, Vault integration, and ArgoCD GitOps.
- **OCI Storage plugin**: `scripts/lib/providers/k3s-oci-storage.sh` — `oci_backup` (etcd snapshot → OCI object storage), `oci_restore` (restore from OCI object storage → etcd). Auto-backup runs after `k3s-oci` deploy. Snapshot names validated against `^k3s-etcd-[0-9]{8}-[0-9]{6}\.db$` pattern.
- **Copilot plugin**: `scripts/plugins/copilot.sh` — `copilot_triage_pod <ns> <pod>` (collects kubectl describe + logs → Copilot diagnosis), `copilot_draft_spec '<desc>'` (collects git context → scaffolds a `docs/bugs/` spec). Both require `K3DM_ENABLE_AI=1`. Route through `_ai_agent_review` in `scripts/lib/system.sh` and keep `_copilot_review` as the backend implementation.
- **Observability plugin**: `scripts/plugins/observability.sh` — `deploy_observability` (Hub kube-prometheus-stack + Trivy via ArgoCD), `deploy_observability_acg` (ACG minimal Prometheus + Trivy via ArgoCD), `observability_status`, `trivy_scan_report`, `_observability_seed_grafana_if_absent` (idempotent Grafana KV seed, self-heal on rebuild, v1.29.0+). Hub Grafana federates ACG Prometheus via `host.internal:19090`; `bin/acg-up` Step 14 starts the port-forward (`acg-prom-pf.pid`); `bin/acg-down` kills it. ApplicationSets: `scripts/etc/argocd/applicationsets/observability.yaml` (Hub) and `observability-acg.yaml` (ACG). Helm values under `scripts/etc/helm/observability/`.
- **Vector store (v1.39.0+)**: a single-instance pgvector Postgres in the `vectordb` namespace, deployed by `scripts/etc/argocd/applicationsets/vectordb.yaml` over `scripts/etc/argocd/vectordb/` (StatefulSet, Service, PVC on local-path, ExternalSecret). Producers and consumers are stdlib-only Python: `scripts/index-docs.py` (`make index-docs`) embeds the tracked `docs/bugs`, `docs/issues`, `docs/plans` and `docs/retro` trees, `scripts/find-similar-docs.py` (`make find-similar-docs`) ranks prior art, and `scripts/lib/hermes/prior_art.py` is the Hermes-side reader. There is **no Postgres driver** — `psql` is reached inside the pod. `bin/k3dm-vectordb-status` reports health and `bin/k3dm-vectordb-metrics` publishes index freshness. Alerts: `scripts/etc/prometheus/rules/vectordb.yaml`. Guide: `docs/guides/vector-store.md`.
- **Public endpoint probes (v1.39.0+)**: a hub blackbox exporter (`scripts/etc/helm/observability/blackbox-exporter-values.yaml`) probes the seven Cloudflare public hostnames every 60s with separate UI and authenticated modules and explicit User-Agent headers (Cloudflare 1010-blocks a default UA). Probe targets take the hostname suffix from `${CF_DOMAIN}` in `scripts/etc/vars.sh` rather than hard-coding it. Rules: `scripts/etc/prometheus/rules/public-endpoint{s,-probes}.yaml`. How-to: `docs/howto/public-endpoint-alerts.md`.
- **Test-suite metrics (v1.39.0+)**: `bin/k3dm-test-metrics` parses a `make test-all` log and pushes `k3dm_test_*` series to the Pushgateway for the `k3dm Tests` dashboard; `make test-metrics` always exits 0 because the suite's real status travels in `k3dm_test_exit_code`, not the target's exit code.
- **Hermes Phase-1 plugin** (v1.29.0+): `bin/k3dm-hermes` — off-hub, laptop-side read-only monitoring agent. Five stdlib-only sensors (ESO sync via webhook, ArgoCD per-app health via get-only `hermes` account, public-endpoint reachability, node/data-layer via webhook, GitHub Actions CI read-only API). Deterministic multi-signal correlator (≥2 degraded in-window, anti-flap debounce), budgeted LLM (non-Claude default, 10/day cap, deterministic fallback). Installed via lib-foundation **v0.4.15** `_install_hermes_agent`/`_uninstall_hermes_agent` (off-hub launchd agent, bounded `StartInterval`, jitter). Read-only access model: webhook bearer token (reused), ArgoCD `hermes` get-only account in `scripts/etc/argocd/values.yaml.tmpl`, user-minted GitHub fine-grained read-only PAT. No mutation path, no direct kube-apiserver credential, no kubeconfig. Guide: `docs/guides/hermes.md`. Agent entry: `bin/k3dm-hermes` (no-arg poll cycle) plus `preflight` (v1.31.0+, scope-check tool), `list` / `approve <action-id>` (v1.30.0+, Phase 2 repairs) subcommands; configuration is env-var driven (no config-file flag). Install: `bin/k3dm-hermes-setup`, uninstall: `bin/k3dm-hermes-setup --uninstall`.
- **Image signing plugin**: `scripts/plugins/signing.sh` — `signing_init` (seed/rotate cosign keypair into Vault + ESO + Keychain backup), `signing_status` (verify key presence), `signing_rotate_key` (regenerate keypair), `deploy_image_signing` (install Kyverno + verifyImages policy). Three-latch CVE-loop: BUILD signs and attests, PROMOTE verifies attestation, ADMIT (Kyverno) enforces signature + attestation. Shipped inert by default; staged Audit→Enforce (v1.27.0+).
- **Istio Ambient plugin**: `scripts/plugins/istio_ambient.sh` — `deploy_istio_ambient` (v1.16.0+). Applies the istio-ambient ApplicationSet to deploy Istio in ambient mode (ztunnel + istio-cni, zero sidecar containers, HBONE/mTLS). Substrate-aware: resolves CNI conf/bin directories to Cilium defaults (`/etc/cni/net.d`, `/opt/cni/bin`) or k3s flannel paths via `AMBIENT_CNI_CONF_DIR`/`AMBIENT_CNI_BIN_DIR` environment variables.
- **Keycloak plugin**: `scripts/plugins/keycloak.sh` — `deploy_keycloak`, `test_keycloak`, `keycloak_seed_smoke_user` (v1.17.0+). Keycloak lifecycle, LDAP federation, and the login-verification smoke identity: `keycloak_seed_smoke_user` seeds a k3d-manager-owned `k3dm-smoke` public client (direct-access-grant enabled) plus a local user, storing the generated password in the `identity/k3dm-smoke-user` Secret. It exists because the app-owned `frontend` client has `directAccessGrantsEnabled=false`, so a password grant can never succeed against it. Idempotent — re-run to restore after an app-owned realm reconcile. Seeded users MUST carry the Keycloak 24+ required User Profile attributes (`email`, `firstName`, `lastName`, `emailVerified`) or the direct-grant mint fails `invalid_grant "Account is not fully set up"`.
- **E2E testing plugins**: `scripts/plugins/e2e.sh` (Tier 1 local vCluster), `scripts/plugins/e2e_remote.sh` (Tier 2 ACG/Stripe acceptance), `scripts/plugins/smoke.sh` (unified `make smoke` target; Tier 1 & Tier 2 health probes, skip-tier semantics). E2E logs routed through Hermes deterministic triage (v1.36.0+), failure classification stable across suite updates.
- **Hub snapshot plugin**: `scripts/plugins/hub_snapshot.sh` — `hub_snapshot_capture`, `hub_snapshot_list`, `hub_snapshot_restore` (v1.36.0+). Captures hub state (PVCs + snapshots) to M2 remote via rsync; Loki recovery record stored in Vault for unattended `hub_recovery_restore` (v1.33.0+). Idempotent capture, checksum-verified transfer, retention policy driven by `K3DM_SNAPSHOT_RETENTION_DAYS`.
- **Hub recovery plugin**: `scripts/plugins/hub_recovery.sh` — `hub_recovery_plan`, `hub_recovery_validate`, `hub_recovery_targets`, `hub_recovery_restore` (v1.33.0+). Kine control-plane recovery for the seven durable hub local-path claims, keyed on stable `(namespace, claim)` identity rather than PVC UID. `plan`, `validate` and `targets` are **read-only**; `validate` is fail-closed and requires exactly one source tree per approved claim. `restore` renders by default and only copies under an explicit `--confirm` — it never recreates a cluster or deletes a volume. Review any change here for that confirm gate and for the read-only guarantee of the other three.
- **Health smoke login checks**: `bin/k3dm-webhook` `_smoke_test_logins` — verifies **real logins** (credentialed token POST / authed request) for Keycloak, Frontend, ArgoCD, Grafana rather than fetching health pages, which false-green on a stale-session HTTP 200. Grading contract: 2xx→pass, a smoke-client `401`/`403`→skip (`ok=None`, audience-strict deployment), anything else→fail.
- **Webhook modules (v1.37.0+)**: `bin/k3dm-webhook` is the entrypoint; the implementation lives in `scripts/lib/webhook/` — `policy.py` (authorization + the explicit route table), `auth.py`, `smoke.py` (browser-emulating SSO client), `agent.py` (AI invocation, role-gated cluster-mutation decision, prompt-injection filter), `lifecycle.py` (long-running orchestration), `status.py` (read-only reporting), plus `config.py`, `make_targets.py`, `proc.py`, `render.py`. Dependencies are injected by the entrypoint — a module must not reach back into it. Review any change here against three rules the decomposition established: an **unknown actor role normalizes to `reader`**, never `admin` (the requirement side keeps its `admin` default); POST authorization enforces the route's `min_role` floor with the effective requirement the **stricter** of floor and dynamic policy; and every request is audited **exactly once**, including requests with no dynamic policy. `cmd[0]` at every spawn site must stay a literal, and request-derived argv must stay constrained by anchored, metacharacter-free `fullmatch` patterns — that invariant is what makes the four dismissed CodeQL `posix_spawn` alerts false positives, so a change that loosens it turns them real.
- **Remaining plugins** (no dedicated bullet above, all in `scripts/plugins/`): `argocd.sh` (`deploy_argocd`, `deploy_argocd_applicationsets`, `register_app_cluster`, `argocd_check_values_branch`, `argocd_reclaim_release_ownership`, `argocd_reconcile_app_cluster_registrations`, the `argocd_sync_*_secret` family), `azure.sh` (`create_az_sp`, `deploy_azure_eso`, `eso_akv`), `cert-manager.sh` (`deploy_cert_manager`), `eso.sh` (`deploy_eso`), `ldap.sh` (`deploy_ldap`, `deploy_ad`, `ldap_get_user_password`), `loadtest.sh` (`loadtest_run`, `loadtest_status`), `smb-csi.sh` (`deploy_smb_csi`), `ssm.sh` (`ssm_wait`, `ssm_exec`, `ssm_tunnel`), `vcluster.sh` (`vcluster_create`, `vcluster_destroy`, `vcluster_use`, `vcluster_list`), `hello.sh` (`hello`, dispatcher smoke test), `hub_data.sh` (`hub_data_export`, `hub_data_restore`, `hub_data_export_setup`, `hub_data_export_schedule`, `hub_data_prune`, `hub_data_verify_vault_paths`; age-encrypted hub claim exports), and `jenkins.sh` (`deploy_jenkins` — **deprecated**, disabled by default and not deployed; do not suggest extending it).
- **Hub deployment ref (v1.43.15+)**: the hub runs only code promoted to `deploy/hub`. `bin/k3dm-hub-promote` or the promote authority backs promotes; authority calls must not pass `BREAK_GLASS` or `SKIP_CHECK_RUNS`, and clients must not use environment overrides. `bin/k3dm-hub-promote` backs `make hub-promote REF=<commit-ish>` (requires green GitHub check runs on the commit, a typed `promote` confirmation on a TTY, a `--force-with-lease` push and a `hub-promote/<UTC>` tag; `BREAK_GLASS=1` skips only the containment refusal; `SKIP_CHECK_RUNS=1` with a reason skips the check-run gate; both are recorded in the tag; containment recognises squash-merged releases by merged-PR head ancestry), `make hub-rollback` (lists the commits it removes before asking) and `make hub-promote-status`. `deploy_argocd_applicationsets` and `argocd_check_values_branch` default `K3D_MANAGER_BRANCH` to `deploy/hub`, and `make platform-ops` applies the promoted tree, not the checkout. `bin/k3dm-repo-sync` (five-minute `com.k3d-manager.repo-sync` LaunchAgent, `make install-repo-sync`) fast-forwards the checkouts listed for the machine's role in `scripts/etc/machine/repos.list` (role from `~/.config/k3d-manager/machine-role`; a missing or empty file is an error, never a default `worker`, v1.44.0+), never merges or stashes, and only reports pending deploy steps. On the hub it keeps the root checkout on `origin/deploy/hub`: when that is not a fast-forward it writes a create-only backup ref `refs/k3dm/repo-sync-backup/<UTC>` and then `reset --hard`s, skipping the reset (`skipped:dirty`) for tracked changes or an added path that would overwrite an untracked file; every other checkout stays fast-forward only (`scripts/etc/machine/deploy-paths.tsv`). How-to: `docs/howto/hub-promote.md`.
- **Convenience scripts**: `bin/acg-up`, `bin/acg-down`, `bin/acg-refresh`, `bin/acg-status`, `bin/acg-sync-apps`, `bin/rotate-ghcr-pat`, `bin/cluster-status`, `bin/cluster-status-summary` — orchestrate plugin calls for common one-shot operations. `bin/cluster-status` is the backend for Make targets `make status` (concise service-health summary, default), `make status-full` (detailed diagnostics), and `make status-json` (stable machine-readable output); accepts `--service <name>` for single-service focus (v1.24.1+).

---

## Review Focus

### Shell Injection (OWASP A03)
- All variable expansions in command arguments must be double-quoted: `"$var"`, not `$var`.
- Never pass user-supplied or external input to `eval`.
- Use `--` to separate options from arguments where arguments may contain hyphens.
- Variables expanded via `envsubst` in `*.yaml.tmpl` files must not contain shell metacharacters.

### Cloud-session request path (v1.38.0+)
- A request header may only ever **narrow** a role. The credential sets the maximum — `_request_role` takes the credential's role as a ceiling. Any code that lets a header raise a role is a privilege-escalation bug.
- Every route's `min_role` must actually be **read** on the path that serves the request. `do_GET` carried `min_role` metadata for two releases without ever comparing it, and the gate that fixed it initially missed `/api/v1/health?...` because the route resolved to `None` for the query form. A gate that is correct only for the paths that happen to exist today is not a gate.
- The `cloud-requests` branch is **untrusted input**. Its bytes may come from a compromised cloud session and must never reach argv, a shell string, `eval`, or an AI prompt.
- The action allowlist in `bin/k3dm-cloud-bridge` is the security boundary. Each action hard-codes its HTTP method and binds every parameter to a compiled anchored pattern, so a parameter cannot be declared without validation. Never derive the method from the request file; never add an `operator`/`admin` action, nor `ask`/`analyze`.
- Any new push-triggered workflow must be branch-scoped and must never include `cloud-requests` in its trigger set.
- Neither webhook token may be placed in a cloud environment, a third-party secret store, or the repo. The reader token reads env then Keychain only — a `TOKEN_FILE` fallback would collapse the two roles into one shared secret.
- Cloud-runner actions (`gated()` in `bin/k3dm-cloud-bridge`: `sandbox-up`, `sandbox-down`, `make-e2e`, `make-e2e-remote`) run only after an operator Approve decision drained from the Slack relay (v1.46.0+). Flag any path that runs a gated action without a matching admitted approval, lets the request file mark itself approved, or adds an action to the cloud-runner tier without adding it to `gated()`.
- A `notify_route` value is an alias, never a channel ID: it must match `ALIAS_RE` and resolve through the operator's route map (`K3DM_SLACK_NOTIFICATION_ROUTES` or Keychain `k3dm-slack-notification-routes`, `scripts/lib/webhook/notify_routes.py`). Flag code that accepts a raw channel from the request, logs the map contents, or falls back to a default channel when a named alias fails to resolve.

### Privilege Escalation
- Bare `sudo` calls in production code are a bug — all privilege escalation must go through `_run_command`.
- `_run_command --prefer-sudo` for operations that may succeed without sudo.
- `_run_command --require-sudo` for operations that always need root.
- Flag any multi-attempt permission cascades (trying the same operation 2+ times with escalating privilege).
- When reviewing shell scripts, check that every privileged operation is routed through `_run_command`; only the runner internals may call `sudo` directly.
- Root installers (`bin/k3dm-web-console-sshd`, `bin/k3dm-web-console-totp`, `bin/k3dm-promote-authority`) run only from a tree staged by the root-owned bootstrap `bin/k3dm-verified-stage` (v1.45.1+), never from the operator-writable checkout. Flag any change that lets them source a library from the checkout, fetch at install time, or keep a sudo ticket alive after a stage or run (`docs/howto/verified-stage.md`).
- When reviewing shell scripts, call out unquoted variables, direct `eval`, ad hoc `sudo`, and commands that will fail non-interactively in CI.

### Operator SSH config and tailnet policy (v1.46.0+)
- Providers write sandbox SSH aliases only to `~/.ssh/k3dm-sandbox.conf` through lib-foundation `_ssh_fragment_*` helpers. Flag any code that edits the operator's main `~/.ssh/config`, or that makes a cloud VM before the GCP/Azure Include preflight passes.
- `docs/howto/tailscale/policy.hujson` is pinned exactly by `scripts/tests/bin/test_tailscale_policy.py`. Flag a wildcard, CIDR, auth key, tailnet name or address, or real login in the policy, and any change to its grants that does not update the test's expected values in the same commit.

### Platform Detection
- `_detect_platform` is the single source of truth for OS detection in `core.sh`.
- Flag inline dispatch chains (`if _is_mac; elif _is_debian_family; elif ...`) with more than 2 branches — these should route through `_detect_platform`.
- `linux` returned by `_detect_platform` means an unsupported generic Linux — do not route it into Debian or RedHat install paths.
- **`base64` decode flag:** use `base64 --decode` — it is the only spelling accepted by BOTH GNU coreutils and BSD/macOS. Do **not** suggest `base64 -D` or a `--decode || -D` fallback: `-D` is rejected by GNU coreutils (`invalid option`), so the fallback arm can only fail on Linux, and in a pipeline (`cmd | base64 --decode || base64 -D`) the fallback re-runs with no stdin of its own and silently decodes nothing. `-d` also works on current macOS but is not the house form. (Measured v1.17.0 — see `docs/issues/2026-07-24-copilot-pr107-review-findings.md`.)

### Secret Hygiene (OWASP A02)
- Vault tokens and passwords must never appear in `kubectl exec` command strings — they would be visible in `/proc/*/cmdline` and logs.
- New sensitive CLI flags (e.g. `--token`, `--password`, `--secret`) must be registered in `_args_have_sensitive_flag` in `system.sh`.
- No hardcoded credentials, tokens, or IP addresses in any file.
- Test credentials (`alice/password`, etc.) are dev-only — flag if they appear outside test files.
- **Xtrace secret-leak guard (v1.29.0+):** When `set -x` debugging is active, Bash echoes the fully-expanded calling line BEFORE function bodies execute. Functions that load secrets from Keychain or Vault must wrap the sensitive operations in `set +x` / `set -x` guards, including the password generation, variable assignment, and any subshell that uses the secret. Pattern: `{ set +x; <secret-load>; <use-secret>; set -x; }`. Without this guard, the secret appears in logs even if the function has its own internal `set +x` guards. Precursors: `scripts/plugins/observability.sh:_observability_seed_grafana_if_absent` (v1.29.0 commit `60c01632`) and `scripts/plugins/signing.sh:_signing_restore_vault_from_keychain`.

### Least Privilege (OWASP A01)
- New Vault policies must grant only the minimum required paths (`read` unless `write` is explicitly needed).
- New Kubernetes ServiceAccounts must not use `cluster-admin` — use namespace-scoped Role + RoleBinding.
- Every new deployed service must use its own namespace — never `default`.

### Multi-Cloud / Kubeconfig Portability
- **Kubeconfig context ≠ cluster name:** in kubeconfig, a context name and its cluster name are independent fields. When reading cluster server/CA from kubeconfig, always resolve `.contexts[?(@.name=="<context>")].context.cluster` first to get the cluster name, then query `.clusters[?(@.name=="<cluster-name>")]`. Never key `.clusters[]` directly on the context name — this breaks on EKS/AKS/GCP where names differ. See `configure_vault_app_auth_for_context` for correct pattern.
- **Base64 portability:** `base64 -d` is GNU-only; use `base64 --decode || base64 -D` dual-flag fallback for macOS/BSD compatibility. Precedent: `scripts/lib/identity_tools.sh:36`.

### Cryptographic Failures (OWASP A02)
- `insecureSkipVerify: true` and `TRUST_ALL_CERTIFICATES` are dev-only — flag if introduced in production paths.
- Vault PKI leaf cert TTL must stay ≤720h — flag increases without justification.
- Never add `--insecure` or `-k` to scripts that may run against production endpoints.

### Supply Chain (OWASP A08)
- GitHub Actions steps must pin to a version tag (`@v4`) — never `@main` or `@latest`.
- Container image references in `*.yaml.tmpl` must use a pinned tag, not `latest`.

### ACG / Playwright / Browser Automation
- AWS credentials (`AWS_ACCESS_KEY_ID`, `AWS_SECRET_ACCESS_KEY`, `AWS_SESSION_TOKEN`) must never appear in log output — even at INFO level. Use redacted placeholders or omit entirely.
- `PLURALSIGHT_EMAIL` and `PLURALSIGHT_PASSWORD` must never be logged or echoed.
- `acg_provision`, `acg_teardown` must check for existing resources before creating/deleting — "resource already exists" is not an error (`--soft` pattern or describe-stacks check).
- CloudFormation stack operations must always check stack existence before delete: `describe-stacks` → if None, skip.
- Playwright selectors (`input[aria-label="Copyable input"]`) are fragile — flag hardcoded positional index fallbacks that assume a fixed UI layout without a comment explaining why.
- For Playwright scripts that may attach via CDP: in the `finally` block, only call `browserContext.close()` when the context was launched by the script (`!_cdpBrowser`). Never call `browser.close()` on a CDP-attached session — it shuts down the entire Chrome process and disrupts other sessions.
- Chrome must always be launched with `--password-store=basic` and a dedicated `--user-data-dir` — flag any launch path that omits these flags.
- `GHCR_PAT` and GitHub PATs must be passed via stdin or env var — never as CLI arguments visible in `ps aux`.

### Idempotency
- Every public function must be safe to run more than once.
- "Resource already exists" → skip, not error.
- "Helm release already deployed" → upgrade, not re-install.

### Test Reachability (v1.35.0+)
- A new BATS suite must be reachable by the dispatcher's **directory discovery** (`scripts/tests/{lib,core,plugins,etc}`), never added to a hand-maintained file list. A hand-maintained list is how `scripts/tests/plugins/e2e_image_prune.bats` stayed dark in CI while `make test` was red locally.
- A suite placed in `scripts/tests/bin/` is run by `make test-bin`, **not** `make test` — the two are different runner roots. "make test is green" is not "the suite is green"; only `make test-all` covers both.
- A new `bin/` script should come with a `scripts/tests/bin/*.bats` case. Credential-rotation scripts are the priority — silent failure there is expensive.
- A new Python module under `scripts/lib/hermes/` or a new `bin/` Python script must be covered by `make test-pytest` or `make test-python-unit`. Neither ran in any automated path before v1.35.0.
- Flag any test that reads host state (`uname`, `date`, `$HOME`, the real clock) without stubbing it. Such a test passes on the author's macOS workstation and fails on the Linux CI runner — or, worse, passes on both and asserts nothing.
- Flag a timeout loop whose deadline is checked **before** the first attempt. `date +%s` is integer-second, so a pre-test guard can expire before one probe is issued and report failure having asked nothing. The budget bounds how long to keep retrying, never whether to try.

### Assertion Strength (v1.36.0+)

A green test proves nothing about a test that asserts nothing. These three patterns all pass while gating nothing, so a passing CI run cannot surface any of them — they have to be caught in review.

- **Flag `run <binary>` followed by a non-zero-status assertion.** `run rg …` + `[ "$status" -ne 0 ]` is satisfied by exit **127** — command not found. If the binary is absent from the runner, the case is not merely red, it is **vacuously green**: it passes for the wrong reason and would keep passing if the behaviour under test disappeared. Two such cases shipped in `argocd_reclaim_release_ownership.bats` and `argocd_appset_live_overrides.bats` and survived until v1.35.0 lit up the dark suites. Require either a positive assertion about `output`, or an explicit guard that the binary exists (`command -v <bin>` + `skip`). Only `grep`, `awk`, `sed`, `python3` and the repo's own scripts may be assumed present.
- **Flag `grep -F` of a whole line of source code.** Pinning an entire statement gates its *formatting*, not its behaviour: the test breaks when the line is reformatted, reordered or extended, while telling you nothing about whether the requirement still holds. Assert the tokens that carry the meaning — `grep -E` over the stable parts, a per-element membership loop for a collection literal, or `declare -F <name>` where the suite already sources the file under test (strictly stronger than matching a `function …()` signature, because it proves the function actually loaded). This applies to Python, JavaScript and `*.sh.tmpl` targets too, not just shell.
- **Flag a narrowed assertion that dropped a token the test's name claims.** When a whole-line assertion is replaced by a narrower one, the replacement must still assert every *requirement* the original did — narrowing, never weakening. Matching a distinctive substring is how you locate the statement; it is not how you decide what to assert about it. The check is the `@test` name: a token that name claims must survive, a token it does not claim may go. Three regressions of this kind reached review in PR #129 — a payload gate that dropped `namespace`, a relay gate that dropped `payload` and `meta`, and an ask-transcript gate that dropped `delete=False` (with `delete=True` the transcript the test "captures" is destroyed on close). All three still matched a distinctive token and all three stayed green. Ask for mutation evidence: the assertion must fail against a copy of the source with that token removed.

---

### Hub promotion and repo sync (v1.43.15+)

- **Nothing may re-target hub Applications away from `deploy/hub`.** Flag any applier, Hermes repair or helper that derives the ApplicationSet values ref from `git rev-parse --abbrev-ref HEAD` or the checkout branch; three appliers and Hermes repair r9 did exactly that before v1.43.15. A shared ref is a contract: a change to it must list every reader and writer (for example the CVE promoter, which commits image pins to the branch its app tracks).
- **`deploy/hub` moves only through `bin/k3dm-hub-promote` or the promote authority.** Flag a plain or unleased force-push to it, an authority call passing `BREAK_GLASS` or `SKIP_CHECK_RUNS`, a client with an environment override, a promote or rollback without the TTY confirmation, a promote that skips the check-run gate without `SKIP_CHECK_RUNS=1` and its reason being recorded, or a promote that treats uncontained commits as contained without a merged-PR ancestry match or `BREAK_GLASS=1`, and a rollback that discards commits without listing them first.
- **Repo sync is fast-forward only (except the hub root) and never deploys.** `bin/k3dm-repo-sync` must skip a checkout that is ahead, detached, mid-operation or not a fast-forward (and leave a blocked `merge --ff-only` as `blocked`) rather than merge, reset or stash, and must report deploy steps (`platform-ops`, `webhook-restart`) instead of running them. The one exception is the hub's root checkout, which follows `deploy/hub`: flag any reset there that is not preceded by a successfully written create-only `refs/k3dm/repo-sync-backup/<UTC>` ref, that runs with tracked changes or an untracked-path collision, or any path that resets a non-hub or non-root checkout. `--check` (`K3DM_REPO_SYNC_CHECK=1`) must not fetch.
- **Agent install targets must honour `K3DM_AGENT_LOAD=0`.** An `install-*` target run with it set writes the plist only; it must not `launchctl bootout` the live agent (bootout is label-scoped, so a scratch `HOME` does not protect the real one). Tests stub `launchctl`.
- **Agent instruction files are outside a worker's scope.** `bin/k3dm-codex-dispatch land` refuses worker edits to `CLAUDE.md`, `AGENTS.md`, `GEMINI.md`, `.mcp.json`, `.envrc`, `.github/copilot-instructions.md`, `.claude/`, `.codex/`, `.gemini/`, top-level `memory-bank/`, `docs/process/rules.md`, `scripts/lib/urgent_bugs.py`, `scripts/lib/hermes/__init__.py` and `scripts/lib/hermes/prior_art.py` unless `--allow-instruction-files` is passed; do not suggest widening `--allow-out-of-scope` to cover them.

### Vector store, embeddings, and probes (v1.39.0+)

- **No credential value may be created, echoed, logged or committed on this path.** The embeddings
  API key reaches the process only via `K3DM_EMBEDDINGS_API_KEY`, a keychain read performed by the
  code itself, or the in-pod Vault read, and it must appear only in an `x-goog-api-key` request
  header. The `vectordb/postgres` password is generated at runtime **inside the Vault pod** and sent
  on stdin — never argv, never a `kubectl exec` command string, never a literal in a template or a
  test. Flag any change that widens either path, including one that adds a fourth copy of a
  credential rather than a fourth *source* consulted in a documented order.
- **Retrieval is advisory and must stay advisory.** `make index-docs` and `make find-similar-docs`
  exit 0 on a missing credential, an unreachable store or an empty index, because they sit in the
  path that files a bug. Any change that lets either fail a caller is a regression, not a
  hardening.
- **The store is a rebuildable cache, not a system of record.** Flag anything that implies
  durability guarantees for it — a `reclaimPolicy: Retain`, a backup obligation, a restore
  procedure. Losing the index costs one re-index, and saying otherwise creates an operational
  duty that does not exist.
- **A message that cannot distinguish two causes with opposite remedies is the defect.** This
  release fixed the same shape four times. A bare `HTTP 429` cannot say whether a per-minute
  throttle (clears in seconds) or a spent per-day allowance (cannot clear until the day rolls
  over) is in force, and the answer is in the response **body** (`RetryInfo`, `quotaId`), not the
  `Retry-After` header — so a header-only reader silently falls back to guessing. Flag an error
  path that raises a message before parsing the detail it needs, and flag a retry policy that
  treats a per-request rate limit as an outage and discards completed work.
- **Never report `kubectl exec`'s exit-code trailer in place of the pod's own error.** `command
  terminated with exit code N` is appended as the **last** line of stderr, so reading the last
  line discards the real message — a read of an unwritten Vault path said `exit code 2` instead of
  `No value found at secret/data/embeddings/gemini`.
- **`envsubst` must be given an explicit variable list.** `envsubst '$CF_DOMAIN'` substitutes only
  that variable; a bare `envsubst` clobbers every other `${...}` in the manifest, including ones a
  controller is meant to resolve. Probe and rules manifests must also **fail loudly** on a failed
  `apply` — `apply … >/dev/null && _info` reports success it never verified.
- **Image references must not be double-qualified.** A registry prefix in both the chart's
  `repository` and its `registry` value yields an unpullable name that no template test catches;
  assert the rendered reference, not the value in isolation.

---

## Skip / Do Not Flag

- Pre-existing `shellcheck` warnings (SC2164 `pushd`/`popd`, etc.) in lines that were **not changed** by the PR.
- `_is_mac` / `_is_wsl` guards used as simple feature-skip (1–2 branch guards) — these are legitimate, not bloat.
- `AD_TLS_CONFIG=TRUST_ALL_CERTIFICATES` and `insecureSkipVerify: true` in existing dev config files — already documented as dev-only.
- Test stubs and helper overrides in `scripts/tests/` — these intentionally override production functions.
- `set -euo pipefail` absence in sourced library files (`scripts/lib/`) — these are sourced, not executed directly.

---

## Code Style
- Public functions: no leading underscore.
- Private/helper functions: prefix with `_`.
- All new bash scripts must have `set -euo pipefail`.
- LF line endings only — no CRLF.
- No inline comments unless logic is non-obvious.
