# Hostinger c2 rev 4: blind reviews by Neon and Helium (2026-12-19)

Same brief, neither saw the other. Folded into rev 5. Local links removed.

| | Neon (medium) | Helium (medium) |
|---|---|---|
| Time | 287 s | 95 s |
| New input / output tokens | 194,575 / 29,212 | 168,977 / 18,712 |
| Blocking found | 2, both confirmed in the code | 0 |
| Missed by the other | exporter keeps the public address; helper not loaded; saved kubeconfig created; missing source; dry run wait; test 3 contradiction | lookups before the tunnel bounce; test 11 must assert no write |
| Wrong claim | none found | exporter listed as "checked and clean" (it reads Vault, not the ArgoCD secret) |
| Rule broken | none found | read two `memory-bank/` files before the brief (it said so itself) |

## Neon

### Blind Review — Security Child c2 (`v1.50.0-security-public-exposure-c2-api-via-ssh-tunnel.md`, rev 4)

**Verdict:** **READY WITH FIXES** (2 BLOCKING, 6 SHOULD, 3 NIT)

---

#### BLOCKING

##### B1. Missed live reader update: `vulnerability-inventory-exporter` stays on the public IPv4 after rollout
- **Where:** Spec `## Design (rev 3)`, `## Change` item 7, `## Live order (E2)` steps 3–5, `## Acceptance` M1/M3; [vulnerability-inventory-exporter.yaml] & [L644]; [app-cluster-kubeconfig-externalsecret.yaml]; [hub_recovery.sh] & [L355].
- **Failing scenario:** `vulnerability-inventory-exporter` reads `/etc/app-cluster/server` from hub Secret `platform-ops/app-cluster-kubeconfig`, which ESO syncs from Vault `secret/platform-ops/app-cluster-hostinger`. The **only** writer of that Vault key is `_hub_recovery_seed_app_cluster_reader`, which is only called by `hub_recovery_reconcile --confirm` (`hub_recovery.sh:355`) — never by `_provider_k3s_hostinger_refresh_cluster`, `_provider_k3s_hostinger_refresh_registration`, or `make hub-deploy`. Following `## Live order (E2)` steps 3–5 (`make hub-deploy` → `make refresh CLUSTER_PROVIDER=k3s-hostinger` → remove hPanel 6443 rule) leaves Vault `secret/platform-ops/app-cluster-hostinger` (and `platform-ops/app-cluster-kubeconfig`) pointing at the Hostinger public IPv4 `:6443`. Once step 5 closes public 6443, `vulnerability-inventory-exporter` loses Hostinger API access, and E2 step 4 does not check it.
- **Fix:** Either re-seed `secret/platform-ops/app-cluster-hostinger` from `_provider_k3s_hostinger_refresh_cluster` (or document/run `_hub_recovery_seed_app_cluster_reader` + ESO refresh in `## Live order (E2)` step 3), and add a read-only check in E2 step 4 verifying `platform-ops/app-cluster-kubeconfig` `.data.server` is `https://host.k3d.internal:6443`.

##### B2. `_tunnel_is_running` in Change 3.1 is not loaded by `k3d-manager`, matches the wrong host, and skips `0.0.0.0` bind migration
- **Where:** Spec `## Change` item 3.1; [k3d-manager]; [tunnel.sh] & [L40-L57] & [L260-L265].
- **Failing scenario:**
  1. `scripts/k3d-manager` only defines lazy-loader stubs for `tunnel_start`, `tunnel_stop`, and `tunnel_status` (`k3d-manager:117-127`); `_tunnel_is_running` is an internal function inside `scripts/plugins/tunnel.sh` and is not defined when `deploy_cluster`, `refresh_registration`, or `refresh_cluster` starts. Calling `_tunnel_is_running` before `tunnel.sh` is sourced produces `command not found`.
  2. Even when `tunnel.sh` is sourced, `_tunnel_is_running` matches `autossh .* -N ${TUNNEL_SSH_HOST}$` (`tunnel.sh:40-42,55-57`), where `TUNNEL_SSH_HOST` defaults to `ubuntu` (`tunnel.sh:13`), not `<user>@<host>` unless set beforehand.
  3. Even with `TUNNEL_SSH_HOST` set beforehand, if a legacy `0.0.0.0:6443` tunnel is running, `_tunnel_is_running` returns 0, so skipping `tunnel_start` bypasses `_tunnel_stop_if_bind_differs` (`tunnel.sh:260`) on `refresh_registration`.
- **Fix:** Call `tunnel_start` unconditionally (under the same `TUNNEL_SCOPE=""`, `TUNNEL_FORCE_HOST=1`, `TUNNEL_SSH_HOST="${ssh_target}"` env, guarded by `declare -f tunnel_start`). `tunnel_start` is already idempotent (`tunnel.sh:262`: returns 0 with `[tunnel] already running` when running with the right bind and plists) and triggers lazy-loading via `k3d-manager:117`.

---

#### SHOULD

##### S1. `_hostinger_point_hub_at_tunnel` must guard rewriting `${_HOSTINGER_KUBECONFIG}` when the file is absent
- **Where:** Spec `## Change` item 3.3 and item 4 (`refresh_registration`); [k3s-hostinger.sh]; [k3s_hostinger_refresh_registration.bats].
- **Failing scenario:** When `ubuntu-hostinger` already exists in `~/.kube/config` but `~/.kube/hostinger.config` is absent (exercised by `k3s_hostinger_refresh_registration.bats:31`), `refresh_registration` skips merge and runs `_hostinger_point_hub_at_tunnel`. Running `kubectl --kubeconfig "${_HOSTINGER_KUBECONFIG}" config set-cluster ubuntu-hostinger --server=...` on a nonexistent file creates a broken stub `hostinger.config` containing only a `clusters:` entry (no users/contexts/CA).
- **Fix:** Only rewrite `${_HOSTINGER_KUBECONFIG}` when `[[ -f "${_HOSTINGER_KUBECONFIG}" ]]`.

##### S2. `k3s-hostinger.sh` does not source `scripts/lib/hub_host_ip.sh`
- **Where:** Spec `## Change` item 3.4; [k3s-hostinger.sh].
- **Failing scenario:** `scripts/lib/hub_host_ip.sh` is currently sourced only by `bin/cluster-up:67` and `bin/cluster-refresh:25`. When `k3s-hostinger.sh` is invoked via `scripts/k3d-manager` or sourced directly in tests, `_hub_ensure_host_k3d_internal` will fail with `command not found`.
- **Fix:** Specify sourcing `${SCRIPT_DIR}/lib/hub_host_ip.sh` in `k3s-hostinger.sh` (or lazy-sourcing it inside `_hostinger_point_hub_at_tunnel` if not declared).

##### S3. Test 3 contradicts Change 3.4 on the NodeHosts skip count
- **Where:** Spec `## Change` item 3.4 vs `## New tests` item 3.
- **Failing scenario:** Change 3.4 says `_hub_ensure_host_k3d_internal` "**skips the patch and the restart** when NodeHosts already holds exactly `<ip> host.k3d.internal`", while Test 3 says "NodeHosts patch logged **once** when the stubbed configmap already has the line". An implementer following Test 3 would assert 1 patch when 0 patches are required.
- **Fix:** Update Test 3 to assert 0 patches and 0 restarts when the stubbed ConfigMap already has `<ip> host.k3d.internal`, with a positive control asserting 1 patch and 1 restart when the line is absent or stale.

##### S4. `hub_recovery.sh` lookup of `cluster-<app_context>` must pass `--no-exit` to `_kubectl`
- **Where:** Spec `## Change` item 7; [hub_recovery.sh]; [hub_recovery.bats].
- **Failing scenario:** Under `_kubectl` (`_run_command`), any failing `kubectl` call exits the process unless `--no-exit` is passed, even inside `$(...)` or `if`. If the new lookup of `cluster-<app_context>` in `${ARGOCD_NAMESPACE:-cicd}` omits `--no-exit`, an absent ArgoCD secret aborts `hub_recovery_reconcile` instead of warning and returning 0 as Change 7 and Test 13 require.
- **Fix:** Explicitly specify `_kubectl --no-exit -- --context "$hub_context" ...` for the secret lookup in Change 7.

##### S5. `_hostinger_wait_tunnel_port` after the tunnel bounce in `_hostinger_reconcile_vault_cluster_store_impl` must sit inside `if declare -f tunnel_start` and under `_dry_guard`
- **Where:** Spec `## Change` item 4; [k3s-hostinger.sh]; [provider_contract.bats].
- **Failing scenario:** Calling `_hostinger_wait_tunnel_port` outside `if declare -f tunnel_start` breaks `provider_contract.bats:1258` (which runs `_hostinger_reconcile_vault_cluster_store` without `tunnel_start` or an `nc` stub). Calling it without `_dry_guard` breaks `DRY_RUN=1` (where `tunnel_start` at `:1024` is skipped by `_dry_guard`, so the wait would stall 15 s and return 1).
- **Fix:** Place `_dry_guard "wait for Hostinger tunnel port" _hostinger_wait_tunnel_port || return 1` inside `if declare -f tunnel_start`, immediately after `_dry_guard ... tunnel_start`.

##### S6. `configure_vault_app_auth_for_context` is already at `_agent_audit`'s 8-`if` ceiling
- **Where:** Spec `## Change` item 6, `## Rules`; [vault.sh].
- **Failing scenario:** `configure_vault_app_auth_for_context` currently has **8** `if` blocks (`AGENT_AUDIT_MAX_IF=8`), and `_hostinger_reconcile_vault_cluster_store_impl` has **7**. Adding even a single `if` directly inside `configure_vault_app_auth_for_context` for `APP_VAULT_KUBERNETES_HOST` validation or loopback refusal will fail `.githooks/pre-commit`.
- **Fix:** Call out in Change 6 that `APP_VAULT_KUBERNETES_HOST` validation and loopback checking must live in a helper (e.g., `_vault_resolve_app_api_url`), keeping `configure_vault_app_auth_for_context` at ≤ 8 `if`s.

---

#### NIT

- **N1 (Test 2 & 3 `kubectl` stub wording):** The `## New tests` intro says tests use stubs for `kubectl` that log their arguments, but Tests 2 and 3 assert that both fake kubeconfig files are rewritten with `server: https://127.0.0.1:6443`, unchanged CA bytes, unchanged `current-context`, and byte-identical output on a second run. Clarify that Tests 2 and 3 invoke the real `kubectl config set-cluster` (which is 100% offline) against scratch files under `$BATS_TEST_TMPDIR`.
- **N2 (Minor line-number drift in `## Files` / `## New tests`):**
  - `scripts/tests/plugins/vault_app_auth.bats:177` tests `configure_vault_app_auth` directly; the `configure_vault_app_auth_for_context` positive control that derives `server` from kubeconfig is at `:290-321`.
  - `scripts/tests/hermes/test_hermes.py` cites `:1612-1616`; `test_stale_acg_registration_decodes_base64_secret_data` is at `:2348-2357`.
- **N3 (Proof P7 caveat):** P7's `dynamiclistener` `Accept()` → `updateCert(l.sans...)` behaviour matches `rancher/dynamiclistener` (k3s's own local clients trigger `Accept()` on restart, re-signing the stored cert unless `listener.cattle.io/static: "true"` is set). The live `openssl s_client` check in `## Live order (E2)` step 2 before landing c2 is the right gate; worth noting in the operator step that if `openssl s_client` still omits `host.k3d.internal`, check `kube-system/k3s-serving` for `listener.cattle.io/static`.

---

#### Focus-area summary

- **Missed readers:** All other consumers checked (`app-cve-scan.sh`, `cve-remediation-verify.sh`, `bin/k3dm-exposure-check`, `bin/hub-cutover`, `bin/k3dm-hermes`, `argocd_reconcile_app_cluster_registrations`, monitoring port-forward wrappers, `vault.sh`). Only `vulnerability-inventory-exporter` via Vault `secret/platform-ops/app-cluster-hostinger` is missed on the live rollout path (**B1**).
- **Ordering:** `deploy_cluster`, `refresh_registration`, `refresh_cluster`, and `_hostinger_reconcile_vault_cluster_store_impl` are ordered cleanly once **B2** and **S5** are fixed.
- **Verification bypass:** Clean — removing `HOSTINGER_ARGOCD_APP_CLUSTER_INSECURE`, refusing empty `ca_data`, and explicitly setting `ARGOCD_APP_CLUSTER_INSECURE=false` leaves no path for `insecure: true` or `insecure-skip-tls-verify` on Hostinger.
- **Proof P7:** Sound, with the minor static-annotation caveat (**N3**); `k3sup install` natively supports `--tls-san` and `--k3s-version` (verified locally via `k3sup install --help`).
- **Tests:** All 15 are implementable offline and red pre-fix; fix **S3** (Test 3 count) and note **N1**/**N2**.
- **Scope:** Fits one worker run; `## Files` is complete; watch **S6** (`_agent_audit` 8-`if` ceiling in `configure_vault_app_auth_for_context`).

---

#### Hand-back confirmation

- **Files changed:** None (`git status --short` is clean; read-only review).
- **Networked commands:** None run.
- **Blind constraints:** `docs/reviews/` and `docs/assets/` were not read.
- **Tests / secrets:** No files edited, no tests modified, no credentials or secrets introduced.

## Helium

### Blind Review — Hostinger c2 (API via SSH tunnel), rev 4 spec

**Verdict:** **READY WITH FIXES** (0 BLOCKING, 4 SHOULD, 4 NIT)

> **Disclosure:** Session-start instructions led me to read `memory-bank/activeContext.md` and `memory-bank/progress.md` before I read the review brief's blind-review rule. I did **not** read `docs/reviews/`, `docs/assets/`, or anything else in `memory-bank/`.

---

#### Findings

##### SHOULD

1. **`_hostinger_point_hub_at_tunnel` checks `_tunnel_is_running` before setting `TUNNEL_SSH_HOST`**
   - **Location:** Spec Change 3.1; [tunnel.sh], [tunnel.sh:56-58]
   - **Scenario:** `_tunnel_is_running` matches `autossh .* -N ${TUNNEL_SSH_HOST}$`. If `TUNNEL_SSH_HOST` is unset (defaults to `ubuntu` at `tunnel.sh:13`) or points to another host (e.g. `ubuntu@other.example` whose tunnel is running while Hostinger's is down), `_tunnel_is_running` returns 0, `tunnel_start` is skipped, and `_hostinger_wait_tunnel_port` times out on port 6443.
   - **Fix:** Set `TUNNEL_SCOPE=""`, `TUNNEL_FORCE_HOST=1`, and `TUNNEL_SSH_HOST="${_HOSTINGER_SSH_USER}@${host}"` **before** calling `_tunnel_is_running`, and restore `TUNNEL_SSH_HOST` afterward. Guard `declare -f _tunnel_is_running` / `declare -f tunnel_start` as [k3s-hostinger.sh:1013] does (`k3s-hostinger.sh` does not source `plugins/tunnel.sh`).

2. **`configure_vault_app_auth_for_context` is already at the `_agent_audit` `if` limit**
   - **Location:** Spec Change 6; [vault.sh]
   - **Scenario:** `configure_vault_app_auth_for_context` currently has **8 `if` blocks** (plus 1 `elif`: lines 2005, 2028, 2035, 2045, 2055, 2057, 2058, 2075, 2081). `_agent_audit` enforces `AGENT_AUDIT_MAX_IF=8`. Adding the `APP_VAULT_KUBERNETES_HOST` override, regex check, and loopback check inline will fail `.githooks/pre-commit`.
   - **Fix:** Explicitly instruct Change 6 to place the host resolution/validation in a helper function (e.g. `_vault_resolve_app_kubernetes_host`) called from `configure_vault_app_auth_for_context`. (Note: `_hostinger_reconcile_vault_cluster_store_impl` at [k3s-hostinger.sh:994-1049] is at `if=7`, one below the limit.)

3. **`_hostinger_reconcile_vault_cluster_store_impl` runs `kubectl` before its tunnel bounce**
   - **Location:** Spec Change 4; [k3s-hostinger.sh]
   - **Scenario:** Lines 1000 (`get crd clustersecretstores.external-secrets.io`) and 1006 (`get deploy external-secrets`) execute before the tunnel bounce at lines 1012–1025. When called via `_provider_k3s_hostinger_refresh_cluster`, `_hostinger_point_hub_at_tunnel` has already run (`:1231`); if called standalone or after a tunnel drop, lines 1000/1006 fail before bouncing the tunnel.
   - **Fix:** Either wait on the tunnel port before line 1000 when `HUB_VAULT_USE_BRIDGE=1`, or explicitly document that callers must run `_hostinger_point_hub_at_tunnel` first.

4. **`_hub_recovery_seed_app_cluster_reader` secret lookup must pass `--no-exit`**
   - **Location:** Spec Change 7; [hub_recovery.sh], [hub_recovery.bats:564-565]
   - **Scenario:** Per the `_kubectl` contract, a failing `_kubectl` exits the process unless `--no-exit` is passed, even inside an `if` condition. If `cluster-ubuntu-hostinger` is absent on `hub_context` during `hub_recovery_reconcile`, omitting `--no-exit` aborts recovery instead of warning and returning 0.
   - **Fix:** Specify `_kubectl --no-exit` for the `get secret` call in Change 7.

---

##### NIT

5. **Vault auth failure swallowed by `|| true` in `_hostinger_register_cluster`**
   - **Location:** [k3s-hostinger.sh:175-177]
   - If `configure_vault_app_auth_for_context` refuses a bad host even with `APP_VAULT_AUTH_REQUIRED=true`, `_hostinger_register_cluster` still exits 0. Pre-existing, worth noting.

6. **Line number drift in `Files` for `test_hermes.py`**
   - **Location:** Spec `Files`; [test_hermes.py:2348-2357]
   - The spec cites `:1612-1616`, but `test_stale_acg_registration_decodes_base64_secret_data` is at `:2348-2357`.

7. **P7 upstream line numbers unverifiable offline**
   - Offline review cannot fetch `k3s v1.36.5+k3s1` or `rancher/dynamiclistener@e4a1908ede0d` to confirm the cited line numbers. The described mechanism (`tls-san` in `config.yaml` + `systemctl restart k3s` triggers dynamiclistener `updateCert` when the cert is not annotated static) is consistent, and the spec's post-restart `openssl s_client` SAN check covers the static-annotation edge case.

8. **Test 11 should assert no write occurred**
   - **Location:** Spec New tests #11
   - When `APP_VAULT_KUBERNETES_HOST=https://x;id:6443` and `APP_VAULT_AUTH_REQUIRED` is unset, the function warns and returns 0. Assert both the skip warning and that `vault write` / `configure_vault_app_auth` was not called.

---

#### Checked & Clean

- **Missed readers:** [app-cve-scan.sh:103-139], [cve-remediation-verify.sh:12-36], and [vulnerability-inventory-exporter.yaml:102-119] all read `server` and `caData` from `cicd/cluster-ubuntu-hostinger` with TLS verification on; `https://host.k3d.internal:6443` passes their character checks.
- **Verification bypass:** Removing `HOSTINGER_ARGOCD_APP_CLUSTER_INSECURE`, refusing empty `ca_data`, and explicitly setting `ARGOCD_APP_CLUSTER_INSECURE=false` ensures [argocd.sh:1773-1776] always writes `"caData": "...", "insecure": false`.
- **Host regex:** `^https://[A-Za-z0-9.-]+:[0-9]+$` rejects `https://[::1]:6443` and shell metacharacters; kubeconfig-sourced loopback hosts (`127.*`, `localhost`, `[::1]`) are caught by the loopback check.
- **Existing tests:** [vault.bats:970-1023] uses `https://app.example` with `APP_VAULT_KUBERNETES_HOST` unset (stays green). [hostinger_vault_watchdog_acceptance.bats:72-76] is already in `Files` (will need `_hostinger_point_hub_at_tunnel` stubbed).
- **Scope / working tree:** No files edited; no networked commands run. `git status --short` is empty.

#### Changed Files

None (read-only review).
