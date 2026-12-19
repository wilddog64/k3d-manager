#!/usr/bin/env bash
set -euo pipefail

# Hub recovery preflight. This module deliberately maps durable local-path
# claims by namespace/claim, never by an old PVC UID or Docker volume name.

HUB_RECOVERY_SOURCE_DIR="${HUB_RECOVERY_SOURCE_DIR:-}"
HUB_RECOVERY_LOCAL_PATH_ROOT="${HUB_RECOVERY_LOCAL_PATH_ROOT:-/var/lib/rancher/k3s/storage}"
HUB_RECOVERY_TAR_BIN="${HUB_RECOVERY_TAR_BIN:-tar}"
HUB_RECOVERY_DOCKER_BIN="${HUB_RECOVERY_DOCKER_BIN:-docker}"
HUB_RECOVERY_K3D_CLUSTER="${HUB_RECOVERY_K3D_CLUSTER:-k3d-cluster}"

VAULT_PLUGIN="$PLUGINS_DIR/vault.sh"
if [[ -r "$VAULT_PLUGIN" ]]; then
  # shellcheck disable=SC1090
  source "$VAULT_PLUGIN"
fi
ARGOCD_PLUGIN="$PLUGINS_DIR/argocd.sh"
if [[ -r "$ARGOCD_PLUGIN" ]]; then
  # shellcheck disable=SC1090
  source "$ARGOCD_PLUGIN"
fi
KEYCLOAK_PLUGIN="$PLUGINS_DIR/keycloak.sh"
if [[ -r "$KEYCLOAK_PLUGIN" ]]; then
  # shellcheck disable=SC1090
  source "$KEYCLOAK_PLUGIN"
fi
SIGNING_PLUGIN="$PLUGINS_DIR/signing.sh"
if [[ -r "$SIGNING_PLUGIN" ]]; then
  # shellcheck disable=SC1090
  source "$SIGNING_PLUGIN"
fi
# shellcheck source=scripts/lib/cloudflared_render.sh
source "$SCRIPT_DIR/lib/cloudflared_render.sh"

function _hub_recovery_frontend_origin_provider() {
  local hub_context="$1" app_context="$2"
  if [[ -n "${HUB_RECOVERY_FRONTEND_PROVIDER:-}" ]]; then
    printf '%s\n' "$HUB_RECOVERY_FRONTEND_PROVIDER"
  elif _kubectl --no-exit -- --context "$app_context" -n shopping-cart-apps get deployment frontend >/dev/null 2>&1; then
    printf '%s\n' k3s-hostinger
  elif _kubectl --no-exit -- --context "$hub_context" -n shopping-cart-apps get deployment frontend >/dev/null 2>&1; then
    printf '%s\n' k3d
  else
    printf '%s\n' k3s-hostinger
    _warn "[hub-recovery] no frontend deployment found; leaving origin on permanent app cluster"
  fi
  return 0
}

function _hub_recovery_sync_vault_root_token() {
  _no_trace _hub_recovery_sync_vault_root_token_untraced "$@"
}

function _hub_recovery_sync_vault_root_token_untraced() {
  local hub_context="$1" root_token="" readback_token=""
  if ! _is_mac; then
    _info "[hub-recovery] Vault root token Keychain sync skipped (macOS only)"
    return 0
  fi
  root_token=$(_kubectl -- --context "$hub_context" -n secrets get secret vault-root -o jsonpath='{.data.root_token}' 2>/dev/null | base64 --decode 2>/dev/null || true)
  if [[ -n "$root_token" ]]; then
    printf 'add-generic-password -U -s %s -a %s -w %s\n' "k3dm-vault-root-token" "$hub_context" "$root_token" | _no_trace security -i >/dev/null
    if ! readback_token=$(_no_trace security find-generic-password -s "k3dm-vault-root-token" -a "$hub_context" -w 2>/dev/null); then
      _err '[hub-recovery] Keychain service k3dm-vault-root-token could not be read back; unlock the login keychain: security unlock-keychain, then re-run make hub-recover'
      return 1
    fi
    if [[ "$readback_token" != "$root_token" ]]; then
      _err '[hub-recovery] Keychain service k3dm-vault-root-token did not retain the Vault root token; unlock the login keychain: security unlock-keychain, then re-run make hub-recover'
      return 1
    fi
    return 0
  fi
  root_token=$(_no_trace security find-generic-password -s "k3dm-vault-root-token" -a "$hub_context" -w 2>/dev/null || true)
  if [[ -z "$root_token" ]]; then
    _err "[hub-recovery] Vault root token is absent from both cluster and Keychain"
    return 1
  fi
  local secret_json=""
  if ! secret_json=$(printf '%s' "$root_token" | jq -Rs '{apiVersion:"v1",kind:"Secret",metadata:{name:"vault-root",namespace:"secrets"},type:"Opaque",stringData:{root_token:.}}'); then
    _err '[hub-recovery] failed to write Secret vault-root'
    return 1
  fi
  printf '%s\n' "$secret_json" | _kubectl -- --context "$hub_context" apply -f - || { _err '[hub-recovery] failed to write Secret vault-root'; return 1; }
}

function _hub_recovery_ensure_eso_apps_role() {
  local ldap_vars_file="$SCRIPT_DIR/etc/ldap/vars.sh" role_json
  # shellcheck disable=SC1090
  source "$ldap_vars_file"
  _vault_ensure_eso_apps_policy secrets vault secret || return 1
  role_json=$(_vault_exec --no-exit secrets "vault read -format=json auth/kubernetes/role/${LDAP_ESO_ROLE}" vault 2>/dev/null || true)
  if ! printf '%s' "$role_json" | jq -e '.data.token_policies | index("eso-apps")' >/dev/null 2>&1; then
    _vault_configure_secret_reader_role secrets vault "$LDAP_ESO_SERVICE_ACCOUNT" "$LDAP_NAMESPACE" "$LDAP_VAULT_KV_MOUNT" "$LDAP_VAULT_POLICY_PREFIX" "$LDAP_ESO_ROLE" || return 1
  fi
}

function _hub_recovery_restore_signing() {
  local hub_context="$1" kubeconfig=""
  kubeconfig=$(mktemp -t hub-recovery-signing.XXXXXX) || kubeconfig=""
  if [[ -z "$kubeconfig" || ! -f "$kubeconfig" ]]; then
    _warn "[hub-recovery] could not create a temporary kubeconfig for cosign signing restore; continuing"
    return 0
  fi
  if ! _kubectl -- --context "$hub_context" config view --minify --flatten > "$kubeconfig" 2>/dev/null || [[ ! -s "$kubeconfig" ]]; then
    rm -f "$kubeconfig"
    _warn "[hub-recovery] could not pin kubeconfig for cosign signing restore; continuing"
    return 0
  fi
  if ! ( KUBECONFIG="$kubeconfig" signing_restore ); then
    _warn "[hub-recovery] cosign signing restore failed; continuing recovery"
  fi
  rm -f "$kubeconfig"
}

function _hub_recovery_seed_app_cluster_reader() {
  local hub_context="$1" app_context="$2" server ca_data bearer_token root_token payload
  if ! _kubectl --no-exit -- --context "$app_context" get namespace platform >/dev/null 2>&1; then
    _warn "[hub-recovery] app context '${app_context}' unavailable; skipping CVE reader seed"
    return 0
  fi
  server=$(_kubectl -- --context "$app_context" config view -o "jsonpath={.clusters[?(@.name==\"${app_context}\")].cluster.server}" 2>/dev/null || true)
  if [[ "$server" =~ ^https://(127\.[0-9.]+|localhost|\[::1\])(:[0-9]+)?$ ]]; then
    local argocd_ns="${ARGOCD_NAMESPACE:-cicd}" encoded_server=""
    encoded_server=$(_kubectl --no-exit -- --context "$hub_context" -n "$argocd_ns" get secret "cluster-${app_context}" -o jsonpath='{.data.server}' 2>/dev/null || true)
    if [[ -z "$encoded_server" ]]; then
      _warn "[hub-recovery] ArgoCD cluster secret unavailable; skipping CVE reader seed"
      return 0
    fi
    server=$(printf '%s' "$encoded_server" | base64 --decode 2>/dev/null || true)
    if [[ -z "$server" ]]; then
      _warn "[hub-recovery] ArgoCD cluster server unavailable; skipping CVE reader seed"
      return 0
    fi
  fi
  ca_data=$(_kubectl -- --context "$app_context" -n platform get secret hub-cve-inventory-reader-token -o jsonpath='{.data.ca\.crt}' 2>/dev/null || true)
  bearer_token=$(_kubectl -- --context "$app_context" -n platform get secret hub-cve-inventory-reader-token -o jsonpath='{.data.token}' 2>/dev/null | base64 --decode 2>/dev/null || true)
  payload=$(jq -n --arg server "$server" --arg caData "$ca_data" --arg bearerToken "$bearer_token" '{server:$server,caData:$caData,bearerToken:$bearerToken}')
  if ! printf '%s' "$payload" | jq -e '.server != "" and .caData != "" and .bearerToken != ""' >/dev/null; then
    _warn "[hub-recovery] CVE reader ServiceAccount Secret unavailable; skipping seed"
    return 0
  fi
  root_token=$(_kubectl -- --context "$hub_context" -n secrets get secret vault-root -o jsonpath='{.data.root_token}' 2>/dev/null | base64 --decode 2>/dev/null || true)
  [[ -n "$root_token" ]] || { _err "[hub-recovery] Vault root token unavailable for CVE reader seed"; return 1; }
  printf '%s\n%s\n' "$root_token" "$payload" | _no_trace _kubectl -- --context "$hub_context" -n secrets exec -i vault-0 -- sh -c 'read -r VAULT_TOKEN; export VAULT_TOKEN; vault kv put -mount=secret platform-ops/app-cluster-hostinger -'
}

function _hub_recovery_scale_openldap() {
  local hub_context="$1" replicas target_replicas="${HUB_RECOVERY_OPENLDAP_REPLICAS:-1}"
  replicas=$(_kubectl -- --context "$hub_context" -n identity get sts openldap -o jsonpath='{.spec.replicas}' 2>/dev/null || true)
  if [[ "$replicas" == "0" ]]; then
    _kubectl -- --context "$hub_context" -n identity scale sts openldap --replicas="$target_replicas" || return 1
    _kubectl -- --context "$hub_context" -n identity rollout status sts/openldap --timeout=180s
  fi
}

function _hub_recovery_replay_identity_hook() {
  local hub_context="$1" phase="" elapsed
  _kubectl -- --context "$hub_context" -n cicd patch application shopping-cart-identity --type merge -p '{"operation":{"initiatedBy":{"username":"hub_recovery_reconcile"},"sync":{"prune":false,"syncStrategy":{"hook":{}}}}}' || return 1
  for ((elapsed=0; elapsed<300; elapsed+=5)); do
    phase=$(_kubectl -- --context "$hub_context" -n cicd get application shopping-cart-identity -o jsonpath='{.status.operationState.phase}' 2>/dev/null || true)
    [[ "$phase" == "Succeeded" ]] && return 0
    sleep 5
  done
  _err "[hub-recovery] identity hook replay did not succeed (phase: ${phase:-unknown})"
  return 1
}

function _hub_recovery_ensure_identity_bootstrap() {
  local hub_context="$1"
  local app_file="${SCRIPT_DIR}/etc/argocd/identity/shopping-cart-identity-application.yaml"
  local oidc_es="${HUB_RECOVERY_INFRA_ROOT:-${SCRIPT_DIR}/../../shopping-carts/shopping-cart-infra}/argocd/config/argocd-secret.yaml"
  if ! _kubectl --no-exit --context "$hub_context" -n cicd get application shopping-cart-identity >/dev/null 2>&1; then
    _info "[hub-recovery] shopping-cart-identity Application missing; applying ${app_file}"
    _kubectl --context "$hub_context" apply -f "$app_file" || return 1
  fi
  if [[ -f "$oidc_es" ]]; then
    _kubectl --context "$hub_context" apply -f "$oidc_es" || return 1
  else
    _warn "[hub-recovery] ${oidc_es} not found; ArgoCD SSO needs ExternalSecret cicd/argocd-oidc-secret from shopping-cart-infra"
  fi
}

function _hub_recovery_retry_failed_identity_sync() {
  local hub_context="$1" phase
  if ! phase=$(_kubectl --no-exit --context "$hub_context" -n cicd \
    get application shopping-cart-identity -o jsonpath='{.status.operationState.phase}' 2>/dev/null); then
    _warn "[hub-recovery] could not read shopping-cart-identity sync phase; continuing recovery"
    return 0
  fi
  if [[ "$phase" != "Failed" && "$phase" != "Error" ]]; then
    return 0
  fi
  if ! _kubectl --no-exit --context "$hub_context" -n cicd patch application shopping-cart-identity \
    --type merge -p '{"operation":{"sync":{}}}' >/dev/null; then
    _warn "[hub-recovery] failed to request a retry for shopping-cart-identity; continuing recovery"
    return 0
  fi
  _info "[hub-recovery] requested a retry for failed shopping-cart-identity sync"
  return 0
}

function _hub_recovery_mirror_argocd_admin() {
  local hub_context="$1" root_token payload_file password_file argocd_url="${HUB_RECOVERY_ARGOCD_URL:-https://argocd.3ai-talk.org}" code
  local __attempt
  root_token=$(_kubectl -- --context "$hub_context" -n secrets get secret vault-root -o jsonpath='{.data.root_token}' 2>/dev/null | base64 --decode 2>/dev/null || true)
  [[ -n "$root_token" ]] || { _err "[hub-recovery] Vault root token unavailable for ArgoCD admin mirror"; return 1; }
  password_file=$(mktemp)
  payload_file=$(mktemp)
  trap 'trap - RETURN; rm -f "'"${password_file}"'" "'"${payload_file}"'" 2>/dev/null || true' RETURN
  if printf '%s\n' "$root_token" | _no_trace _kubectl -- --context "$hub_context" -n secrets exec -i vault-0 -- sh -c 'read -r VAULT_TOKEN; export VAULT_TOKEN; vault kv get -mount=secret -field=password argocd/admin' > "$password_file" 2>/dev/null && [[ -s "$password_file" ]]; then
    jq -n --arg username admin --rawfile password "$password_file" '{username:$username,password:($password|rtrimstr("\n"))}' > "$payload_file"
    code=$(curl -s -o /dev/null -w '%{http_code}' -H 'User-Agent: k3dm-hub-recovery/1' -H 'Content-Type: application/json' --data @"$payload_file" "${argocd_url}/api/v1/session" || true)
    if [[ "$code" == "200" ]]; then
      return 0
    fi
    if [[ "$code" == "000" || "$code" =~ ^5[0-9][0-9]$ ]]; then
      _warn "[hub-recovery] ArgoCD unreachable while checking Vault ArgoCD admin password (HTTP ${code:-000}); keeping Vault value"
      return 0
    fi
    _info "[hub-recovery] Vault ArgoCD admin password rejected by ArgoCD; replacing it from argocd-initial-admin-secret"
  fi
  for __attempt in $(seq 1 10); do
    _kubectl -- --context "$hub_context" -n cicd get secret argocd-initial-admin-secret -o jsonpath='{.data.password}' 2>/dev/null | base64 --decode 2>/dev/null > "$password_file" || true
    [[ -s "$password_file" ]] && break
    sleep "${HUB_RECOVERY_MIRROR_RETRY_DELAY:-6}"
  done
  if [[ ! -s "$password_file" ]]; then
    _warn "[hub-recovery] argocd-initial-admin-secret unavailable; cannot mirror ArgoCD admin password into Vault"
    return 0
  fi
  jq -n --arg username admin --rawfile password "$password_file" '{username:$username,password:($password|rtrimstr("\n"))}' > "$payload_file"
  code=$(curl -s -o /dev/null -w '%{http_code}' -H 'User-Agent: k3dm-hub-recovery/1' -H 'Content-Type: application/json' --data @"$payload_file" "${argocd_url}/api/v1/session" || true)
  if [[ "$code" != "200" ]]; then
    _warn "[hub-recovery] argocd-initial-admin-secret password rejected by ArgoCD (HTTP ${code:-000}); not mirroring into Vault"
    return 0
  fi
  { printf '%s\n' "$root_token"; cat "$payload_file"; } | _no_trace _kubectl -- --context "$hub_context" -n secrets exec -i vault-0 -- sh -c 'read -r VAULT_TOKEN; export VAULT_TOKEN; vault kv put -mount=secret argocd/admin -' >/dev/null || return 1
  _info "[hub-recovery] ArgoCD admin password mirrored into Vault secret/argocd/admin"
}

function hub_recovery_argocd_admin_resync() {
  local hub_context="${HUB_RECOVERY_HUB_CONTEXT:-k3d-k3d-cluster}"
  _hub_recovery_mirror_argocd_admin "$hub_context"
}

function _hub_recovery_install_cloudflared_config() {
  local hub_context="$1" app_context="$2" provider config_dir="${HOME}/.cloudflared" config_file="${HOME}/.cloudflared/config.yml" source_file="$SCRIPT_DIR/etc/cloudflared/config.yml" table="$SCRIPT_DIR/etc/cloudflared/origins.tsv" rendered timestamp
  rendered=$(mktemp -t hub-recovery-cloudflared.XXXXXX)
  trap 'trap - RETURN; rm -f "'"${rendered}"'" 2>/dev/null || true' RETURN
  provider=$(_hub_recovery_frontend_origin_provider "$hub_context" "$app_context")
  _info "[hub-recovery] cloudflared frontend origin: ${provider}"
  _hub_recovery_render_cloudflared_config "$provider" "$source_file" "$table" > "$rendered"
  if ! cmp -s "$rendered" "$config_file"; then
    mkdir -p "$config_dir"
    if [[ -f "$config_file" ]]; then
      timestamp=$(date -u +%Y%m%dT%H%M%SZ)
      cp "$config_file" "${config_file}.bak.${timestamp}"
    fi
    cp "$rendered" "$config_file"
  fi
  trap - RETURN
  rm -f "$rendered"
  _info "[hub-recovery] reload with: launchctl kickstart -k \"gui/$(id -u)/com.k3d-manager.cloudflare-tunnel\""
}

function _hub_recovery_render_serverlb_values() {
  sort -k1,1r -k2,2 | awk '
    $1 == "server" { servers[++ns] = $2; upstreams[++nu] = $2 }
    $1 == "agent" { upstreams[++nu] = $2 }
    END {
      if (ns == 0) exit 1
      print "ports:"
      print "  6443.tcp:"
      for (i = 1; i <= ns; i++) print "  - " servers[i]
      print "  80.tcp:"
      for (i = 1; i <= nu; i++) print "  - " upstreams[i]
      print "  443.tcp:"
      for (i = 1; i <= nu; i++) print "  - " upstreams[i]
      print "settings:"
      print "  workerConnections: 1024"
    }'
}

function _hub_recovery_serverlb_upstream_pairs() {
  awk '
    /^[^ ]/ { in_ports = ($1 == "ports:"); key = ""; next }
    in_ports && /^  [0-9]+\.tcp:/ { key = $1; sub(/:$/, "", key); next }
    in_ports && key != "" && /^  - / { print key "|" $2 }
  ' | sort
}

function _hub_recovery_ensure_serverlb_upstreams() {
  local hub_context="$1" cluster="${2:-$HUB_RECOVERY_K3D_CLUSTER}"
  local lb="k3d-${cluster}-serverlb" nodes desired current rendered attempt
  if ! nodes=$("$HUB_RECOVERY_DOCKER_BIN" ps -a --filter "label=k3d.cluster=${cluster}" --format '{{.Label "k3d.role"}} {{.Names}}'); then
    _err "[hub-recovery] cannot list k3d containers for ${cluster}"
    return 1
  fi
  if ! desired=$(printf '%s\n' "$nodes" | _hub_recovery_render_serverlb_values); then
    _err "[hub-recovery] no k3d server container found for ${cluster}"
    return 1
  fi
  if ! current=$("$HUB_RECOVERY_DOCKER_BIN" exec "$lb" cat /etc/confd/values.yaml 2>/dev/null); then
    _err "[hub-recovery] cannot read ${lb}:/etc/confd/values.yaml"
    return 1
  fi
  if [[ "$(printf '%s\n' "$current" | _hub_recovery_serverlb_upstream_pairs)" == "$(printf '%s\n' "$desired" | _hub_recovery_serverlb_upstream_pairs)" ]]; then
    _info "[hub-recovery] ${lb} upstreams match k3d nodes"
    return 0
  fi
  _warn "[hub-recovery] ${lb} upstreams drifted from k3d nodes; rewriting values.yaml and restarting ${lb}"
  rendered=$(mktemp -t hub-recovery-serverlb.XXXXXX)
  printf '%s\n' "$desired" > "$rendered"
  if ! "$HUB_RECOVERY_DOCKER_BIN" cp "$rendered" "${lb}:/etc/confd/values.yaml"; then
    rm -f "$rendered"
    _err "[hub-recovery] failed to copy values.yaml into ${lb}"
    return 1
  fi
  rm -f "$rendered"
  if ! "$HUB_RECOVERY_DOCKER_BIN" restart "$lb" >/dev/null; then
    _err "[hub-recovery] failed to restart ${lb}"
    return 1
  fi
  # shellcheck disable=SC2034
  for attempt in {1..30}; do
    if _kubectl --no-exit --quiet --context "$hub_context" get --raw /readyz >/dev/null 2>&1; then
      _info "[hub-recovery] ${lb} restarted; host API ready"
      return 0
    fi
    sleep "${HUB_RECOVERY_SERVERLB_WAIT_SECONDS:-2}"
  done
  _err "[hub-recovery] host API not ready after restarting ${lb}"
  return 1
}

function _hub_recovery_reconcile_hostnet_drift() {
  local hub_context="$1" drift_script="${HOSTNET_DRIFT_BIN:-${SCRIPT_DIR}/../bin/k3dm-hostnet-drift}"
  if ! "$drift_script" --context "$hub_context" --fix; then
    _warn "[hub-recovery] host-network IP drift reconciliation failed; continuing recovery"
  fi
}

function hub_recovery_reconcile() {
  if [[ "${1:-}" == "--help" ]]; then
    echo "Usage: hub_recovery_reconcile [--confirm]"
    return 0
  fi
  local confirm=0 hub_context="${HUB_RECOVERY_HUB_CONTEXT:-k3d-k3d-cluster}" app_context="${HUB_RECOVERY_APP_CONTEXT:-ubuntu-hostinger}"
  if [[ "${1:-}" == "--confirm" ]]; then confirm=1
  elif [[ -n "${1:-}" ]]; then _err "[hub-recovery] only --confirm is accepted"; return 1; fi
  local -a steps=("Identity Application + ArgoCD OIDC secret" "k3d serverlb upstreams" "Host-network IP drift" "Vault root token ↔ Keychain" "ESO policy" "Cosign signing key" "Hub registration" "CVE reader credential" "OpenLDAP replicas" "Identity hook replay" "Smoke user" "ArgoCD admin Vault mirror" "Cloudflare origins" "Other app-cluster registrations")
  local index
  if (( ! confirm )); then
    for index in "${!steps[@]}"; do printf '%d. %s\n' "$((index + 1))" "${steps[index]}"; done
    return 0
  fi
  keycloak_smoke_vault_preseed || _warn "[hub-recovery] smoke-user Vault preseed failed; continuing recovery"
  _hub_recovery_ensure_identity_bootstrap "$hub_context" || return 1
  _hub_recovery_retry_failed_identity_sync "$hub_context"
  _hub_recovery_ensure_serverlb_upstreams "$hub_context" || return 1
  _hub_recovery_reconcile_hostnet_drift "$hub_context"
  _hub_recovery_sync_vault_root_token "$hub_context" || return 1
  _hub_recovery_ensure_eso_apps_role || return 1
  _hub_recovery_restore_signing "$hub_context"
  ARGOCD_APP_CLUSTER_SERVER=https://kubernetes.default.svc ARGOCD_APP_CLUSTER_NAME="${HUB_RECOVERY_HUB_CLUSTER_NAME:-k3d-cluster}" ARGOCD_APP_CLUSTER_SECRET_NAME=ubuntu-k3s-app-cluster ARGOCD_APP_CLUSTER_PROVIDER=k3d ARGOCD_NAMESPACE=cicd register_app_cluster || return 1
  argocd_reconcile_app_cluster_registrations || true
  _hub_recovery_seed_app_cluster_reader "$hub_context" "$app_context" || return 1
  _hub_recovery_scale_openldap "$hub_context" || return 1
  _hub_recovery_replay_identity_hook "$hub_context" || return 1
  KEYCLOAK_BASE_URL="${KEYCLOAK_BASE_URL:-https://keycloak.3ai-talk.org}" keycloak_seed_smoke_user || return 1
  _hub_recovery_mirror_argocd_admin "$hub_context" || return 1
  _hub_recovery_install_cloudflared_config "$hub_context" "$app_context"
}

function _hub_recovery_records() {
  cat <<'EOF'
server-0|secrets|data-vault-0|node-server-0-storage
agent-1|identity|postgres-keycloak-pvc|node-agent-1-storage
agent-0|identity|data-openldap-0|node-agent-0-storage
agent-0|monitoring|prometheus-kube-prometheus-stack-prometheus-db-prometheus-kube-prometheus-stack-prometheus-0|node-agent-0-storage
agent-1|monitoring|storage-loki-0|node-agent-1-storage
EOF
}

function _hub_recovery_retired_claims() {
  cat <<'EOF'
identity|ldap-data-pvc
identity|ldap-config-pvc
EOF
}

function _hub_recovery_source_dir() {
  local source_dir="${1:-$HUB_RECOVERY_SOURCE_DIR}"
  if [[ -z "$source_dir" || ! -d "$source_dir" ]]; then
    echo "Hub recovery source directory is required and must exist." >&2
    return 1
  fi
  printf '%s\n' "$source_dir"
}

function _hub_recovery_validate_files() {
  local source_dir="$1" required
  local -a required=(server-db/state.db server-token pv-pvc.yaml)
  for required in "${required[@]}"; do
    if [[ ! -e "$source_dir/$required" ]]; then
      echo "Missing required recovery input: $required" >&2
      return 1
    fi
  done
}

function _hub_recovery_claim_tree() {
  local source_dir="$1" namespace="$2" claim="$3" storage_dir="$4"
  local -a matches=()
  mapfile -t matches < <(find "$source_dir/$storage_dir" -mindepth 1 -maxdepth 1 -type d \
    -name "pvc-*_${namespace}_${claim}" -print | sort)
  if (( ${#matches[@]} != 1 )); then
    echo "Expected exactly one source tree for ${namespace}/${claim}; found ${#matches[@]}." >&2
    return 1
  fi
  printf '%s\n' "${matches[0]}"
}

function _hub_recovery_validate_claims() {
  local source_dir="$1" node namespace claim storage_dir tree
  local -a trees=()
  while IFS='|' read -r node namespace claim storage_dir; do
    tree="$(_hub_recovery_claim_tree "$source_dir" "$namespace" "$claim" "$storage_dir")" || return 1
    trees+=("$tree")
    if ! grep -Fq -- "name: $claim" "$source_dir/pv-pvc.yaml"; then
      echo "PV/PVC export does not contain claim name ${claim}." >&2
      return 1
    fi
  done < <(_hub_recovery_records)
  local found_count
  local -a retired_args=()
  local retired_namespace retired_claim
  while IFS='|' read -r retired_namespace retired_claim; do
    retired_args+=(! -name "pvc-*_${retired_namespace}_${retired_claim}")
  done < <(_hub_recovery_retired_claims)
  found_count=$(find "$source_dir"/node-*-storage -mindepth 1 -maxdepth 1 -type d \
    -name 'pvc-*' "${retired_args[@]}" -print | wc -l | tr -d ' ')
  if [[ "$found_count" != "${#trees[@]}" ]]; then
    echo "Recovery source has ${found_count} PVC trees; expected ${#trees[@]}." >&2
    return 1
  fi
}

function hub_recovery_plan() {
  if [[ "${1:-}" == "--help" ]]; then
    echo "Usage: hub_recovery_plan <captured-recovery-directory>"
    return 0
  fi
  local source_dir node namespace claim storage_dir tree
  source_dir="$(_hub_recovery_source_dir "${1:-}")" || return 1
  _hub_recovery_validate_files "$source_dir" || return 1
  while IFS='|' read -r node namespace claim storage_dir; do
    tree="$(_hub_recovery_claim_tree "$source_dir" "$namespace" "$claim" "$storage_dir")" || return 1
    printf 'RESTORE node=%s claim=%s/%s source=%s\n' "$node" "$namespace" "$claim" "${tree#"$source_dir/"}"
  done < <(_hub_recovery_records)
}

function hub_recovery_validate() {
  if [[ "${1:-}" == "--help" ]]; then
    echo "Usage: hub_recovery_validate <captured-recovery-directory>"
    return 0
  fi
  local source_dir
  source_dir="$(_hub_recovery_source_dir "${1:-}")" || return 1
  _hub_recovery_validate_files "$source_dir" || return 1
  _hub_recovery_validate_claims "$source_dir" || return 1
  local _claim_count
  _claim_count="$(_hub_recovery_records | grep -c '^[^[:space:]]')"
  echo "Hub recovery source validated: ${_claim_count} logical claims, one source tree each."
}

function _hub_recovery_target_path() {
  local targets_file="$1" node="$2" namespace="$3" claim="$4"
  local -a matches=()
  mapfile -t matches < <(awk -F '|' -v n="$node" -v ns="$namespace" -v c="$claim" \
    '$1 == n && $2 == ns && $3 == c { print $5 }' "$targets_file")
  if (( ${#matches[@]} != 1 )); then
    echo "Expected exactly one target for ${namespace}/${claim}; found ${#matches[@]}." >&2
    return 1
  fi
  printf '%s\n' "${matches[0]}"
}

function _hub_recovery_target_node() {
  awk -F '|' -v n="$2" -v ns="$3" -v c="$4" '$1 == n && $2 == ns && $3 == c { print $4 }' "$1"
}

function _hub_recovery_validate_targets() {
  local targets_file="$1" node namespace claim storage_dir target target_node logical_node
  if [[ ! -r "$targets_file" ]]; then
    echo "Recovery target map is required and must be readable." >&2
    return 1
  fi
  while IFS='|' read -r node namespace claim storage_dir; do
    target="$(_hub_recovery_target_path "$targets_file" "$node" "$namespace" "$claim")" || return 1
    target_node="$(_hub_recovery_target_node "$targets_file" "$node" "$namespace" "$claim")"
    logical_node="$(_hub_recovery_logical_node "$target_node")" || return 1
    if [[ "$target" != "$HUB_RECOVERY_LOCAL_PATH_ROOT"/pvc-*"_${namespace}_${claim}" || "$logical_node" != "$node" ]]; then
      echo "Invalid or absent target for ${namespace}/${claim}." >&2
      return 1
    fi
  done < <(_hub_recovery_records)
}

function _hub_recovery_restore_one() {
  local source_tree="$1" target="$2" target_node="$3" node="$4" namespace="$5" claim="$6" apply="$7"
  printf 'RESTORE node=%s claim=%s/%s target=%s\n' "$node" "$namespace" "$claim" "$target"
  if [[ "$apply" == "1" ]]; then
    "$HUB_RECOVERY_TAR_BIN" -C "$source_tree" -cpf - . | "$HUB_RECOVERY_DOCKER_BIN" exec -i "$target_node" "$HUB_RECOVERY_TAR_BIN" -C "$target" -xpf -
  fi
}

function _hub_recovery_logical_node() {
  local hostname="$1"
  case "$hostname" in
    *-server-0) printf '%s\n' server-0 ;;
    *-agent-0) printf '%s\n' agent-0 ;;
    *-agent-1) printf '%s\n' agent-1 ;;
    *-agent-2) printf '%s\n' agent-2 ;;
    *) echo "Unsupported recovery node hostname: $hostname" >&2; return 1 ;;
  esac
}

function _hub_recovery_pv_target() {
  local pv_json="$1" namespace="$2" claim="$3" output
  output=$(jq -r --arg ns "$namespace" --arg claim "$claim" '
    [.items[] | select(.spec.claimRef.namespace == $ns and .spec.claimRef.name == $claim)
      | [([.spec.nodeAffinity.required.nodeSelectorTerms[].matchExpressions[]?
           | select(.key == "kubernetes.io/hostname") | .values[]] | first), .spec.local.path] | @tsv][]
  ' <<<"$pv_json")
  if [[ "$(printf '%s\n' "$output" | sed '/^$/d' | wc -l | tr -d ' ')" != "1" ]]; then
    echo "Expected exactly one PV target for ${namespace}/${claim}." >&2
    return 1
  fi
  printf '%s\n' "$output"
}

function hub_recovery_targets() {
  if [[ "${1:-}" == "--help" ]]; then
    echo "Usage: hub_recovery_targets [kube-context=k3d-k3d-cluster]"
    return 0
  fi
  local context="${1:-k3d-k3d-cluster}" pv_json node namespace claim storage_dir target node_name path logical_node
  pv_json="$(_kubectl --quiet -- --context "$context" get pv -o json)" || return 1
  while IFS='|' read -r node namespace claim storage_dir; do
    target="$(_hub_recovery_pv_target "$pv_json" "$namespace" "$claim")" || return 1
    IFS=$'\t' read -r node_name path <<<"$target"
    logical_node="$(_hub_recovery_logical_node "$node_name")" || return 1
    if [[ "$logical_node" != "$node" || -z "$path" ]]; then
      echo "PV target node mismatch for ${namespace}/${claim}." >&2
      return 1
    fi
    printf '%s|%s|%s|%s|%s\n' "$node" "$namespace" "$claim" "$node_name" "$path"
  done < <(_hub_recovery_records)
}

function hub_recovery_restore() {
  if [[ "${1:-}" == "--help" ]]; then
    echo "Usage: hub_recovery_restore <captured-recovery-directory> <new-targets.tsv> [--confirm]"
    return 0
  fi
  local source_dir="${1:-}" targets_file="${2:-}" apply=0
  if [[ "${3:-}" == "--confirm" ]]; then
    apply=1
  elif [[ -n "${3:-}" ]]; then
    echo "Only --confirm is accepted as the third argument." >&2
    return 1
  fi
  source_dir="$(_hub_recovery_source_dir "$source_dir")" || return 1
  _hub_recovery_validate_files "$source_dir" || return 1
  _hub_recovery_validate_claims "$source_dir" || return 1
  _hub_recovery_validate_targets "$targets_file" || return 1
  local node namespace claim storage_dir source_tree target target_node
  while IFS='|' read -r node namespace claim storage_dir; do
    source_tree="$(_hub_recovery_claim_tree "$source_dir" "$namespace" "$claim" "$storage_dir")" || return 1
    target="$(_hub_recovery_target_path "$targets_file" "$node" "$namespace" "$claim")" || return 1
    target_node="$(_hub_recovery_target_node "$targets_file" "$node" "$namespace" "$claim")"
    _hub_recovery_restore_one "$source_tree" "$target" "$target_node" "$node" "$namespace" "$claim" "$apply"
  done < <(_hub_recovery_records)
  if (( ! apply )); then
    echo "Dry-run only. Re-run with --confirm after stateful consumers are scaled down. Then run: hub_recovery_reconcile --confirm"
  fi
}
