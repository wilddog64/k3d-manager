#!/usr/bin/env bash
set -euo pipefail

# shellcheck source=/dev/null
source "${SCRIPT_DIR:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}/lib/foundation/scripts/lib/ssh_fragment.sh"
# shellcheck source=/dev/null
_shopping_cart_plugin_dir="${BASH_SOURCE[0]%/*}"
[[ "${_shopping_cart_plugin_dir}" == "${BASH_SOURCE[0]}" ]] && _shopping_cart_plugin_dir="."
# shellcheck disable=SC1091
source "${_shopping_cart_plugin_dir}/vault_app_token.sh"

: "${_vault_local_port:=}"

# --- Tier 3 P3: seed target / canonical source / backup targets ----------------------
# SEED_VAULT_ADDR/TOKEN and SEED_VAULT_SOURCE_ADDR/TOKEN are resolved at call time inside
# shopping_cart_seed_sandbox_vault_kv, defaulting to the laptop Vault port-forward on
# ${_vault_local_port}. They are intentionally NOT given ':=' defaults here: this plugin is
# sourced before bin/cluster-up assigns _vault_local_port, so a source-time default would
# freeze an empty port into the URL (curl → :80 → HTTP 404 → exit 22). Any exported override
# is still honored by the ':-' fallbacks at the call site.
# Keychain (macOS) / secret-tool (Linux) backup service; per-key account = the Vault KV path.
: "${SEED_KEYCHAIN_SERVICE:=k3d-manager-app-cluster-secrets}"
# Native in-cluster disaster-recovery copy.
: "${SEED_K8S_BACKUP_NS:=secrets}"
: "${SEED_K8S_BACKUP_NAME:=vault-seed-backup}"

function _shopping_cart_prune_orphan_default_entries() {
  local _refs
  _refs=$(kubectl config view \
    -o jsonpath='{range .contexts[*]}{.context.cluster}{"\n"}{end}' 2>/dev/null || true)
  if printf '%s\n' "${_refs}" | grep -x "default" >/dev/null; then
    _info "[shopping_cart] Keeping kubeconfig cluster 'default' — still referenced by a context"
  else
    kubectl config delete-cluster default &>/dev/null || true
  fi
  _refs=$(kubectl config view \
    -o jsonpath='{range .contexts[*]}{.context.user}{"\n"}{end}' 2>/dev/null || true)
  if printf '%s\n' "${_refs}" | grep -x "default" >/dev/null; then
    _info "[shopping_cart] Keeping kubeconfig user 'default' — still referenced by a context"
  else
    kubectl config delete-user default &>/dev/null || true
  fi
}

function add_ubuntu_k3s_cluster() {
  local ssh_host="${UBUNTU_K3S_SSH_HOST:-ubuntu}"
  local ssh_user="${UBUNTU_K3S_SSH_USER:-ubuntu}"
  local remote_kubeconfig="${UBUNTU_K3S_REMOTE_KUBECONFIG:-/home/${ssh_user}/.kube/k3s.yaml}"
  local local_kubeconfig="${UBUNTU_K3S_LOCAL_KUBECONFIG:-${HOME}/.kube/k3s-ubuntu.yaml}"
  local ssh_target="${ssh_user}@${ssh_host}"
  local _tunnel_port="${TUNNEL_SANDBOX_LOCAL_PORT:-16443}"

  if [[ ! "${_tunnel_port}" =~ ^[0-9]+$ ]]; then
    _err "[shopping_cart] TUNNEL_SANDBOX_LOCAL_PORT must be numeric: ${_tunnel_port}"
    return 1
  fi

  case "${remote_kubeconfig}" in
    (*[!A-Za-z0-9_./-]*)
      _err "[shopping_cart] Unsafe characters in UBUNTU_K3S_REMOTE_KUBECONFIG: ${remote_kubeconfig}"
      return 1
      ;;
  esac

  _info "[shopping_cart] Exporting Ubuntu k3s kubeconfig from ${ssh_target}"
  mkdir -p "$(dirname "${local_kubeconfig}")"

# shellcheck disable=SC2029
  if ! ssh "${ssh_target}" "cat ${remote_kubeconfig}" 2>/dev/null \
      | sed -e 's|https://localhost:|https://127.0.0.1:|g' -e "s|https://127.0.0.1:6443|https://127.0.0.1:${_tunnel_port}|g" > "${local_kubeconfig}"; then
    _err "[shopping_cart] Failed to export kubeconfig from ${ssh_target}:${remote_kubeconfig}"
    _err "[shopping_cart] Ensure ${ssh_user} can read ${remote_kubeconfig} on ${ssh_host}"
    return 1
  fi
  chmod 600 "${local_kubeconfig}"

  _info "[shopping_cart] Verifying connectivity to Ubuntu k3s through local tunnel at 127.0.0.1:${_tunnel_port}"
  if ! KUBECONFIG="${local_kubeconfig}" _run_command -- kubectl get nodes; then
    _err "[shopping_cart] Cannot reach Ubuntu k3s API through local tunnel at 127.0.0.1:${_tunnel_port}"
    return 1
  fi

  _info "[shopping_cart] Merging ubuntu-k3s context into ~/.kube/config"
  local _tmp_kube _tmp_merged
  _tmp_kube="${HOME}/.kube/ubuntu-k3s-tmp.yaml"
  _tmp_merged="${HOME}/.kube/config-merged-tmp.yaml"
  if kubectl config get-contexts ubuntu-k3s &>/dev/null; then
    kubectl config delete-context ubuntu-k3s &>/dev/null || true
    _info "[shopping_cart] Removed stale ubuntu-k3s context — will re-merge with fresh credentials"
  fi
  _shopping_cart_prune_orphan_default_entries
  cp "${local_kubeconfig}" "${_tmp_kube}"
  chmod 600 "${_tmp_kube}"
  local _src_context
  if ! _src_context=$(KUBECONFIG="${_tmp_kube}" kubectl config current-context 2>/dev/null); then
    _src_context=""
  fi
  if [[ -n "${_src_context}" && "${_src_context}" != "ubuntu-k3s" ]]; then
    KUBECONFIG="${_tmp_kube}" kubectl config rename-context "${_src_context}" ubuntu-k3s
  fi
  KUBECONFIG="${HOME}/.kube/config:${_tmp_kube}" kubectl config view --flatten > "${_tmp_merged}"
  mv "${_tmp_merged}" "${HOME}/.kube/config"
  chmod 600 "${HOME}/.kube/config"
  rm -f "${_tmp_kube}"
  _info "[shopping_cart] ubuntu-k3s context merged into ~/.kube/config"
}

function deploy_shopping_cart_data() {
  local repo_root
  if ! repo_root=$(git rev-parse --show-toplevel 2>/dev/null); then
    _err "[shopping_cart] Unable to determine repository root"
    return 1
  fi

  local infra_root="${repo_root}/../shopping-carts/shopping-cart-infra/data-layer"
  if [[ ! -d "${infra_root}" ]]; then
    _err "[shopping_cart] shopping-cart-infra data-layer not found: ${infra_root}"
    _err "[shopping_cart] Clone shopping-cart-infra under ../shopping-carts/"
    return 1
  fi

  _info "[shopping_cart] Data layer managed by ArgoCD — waiting for StatefulSets to appear (max 300s)..."

  local _sts_deadline
  _sts_deadline=$(( $(date +%s) + 300 ))
  for pg in postgresql-orders postgresql-payment postgresql-products; do
    until kubectl get statefulset/"${pg}" \
        -n shopping-cart-data --context ubuntu-k3s >/dev/null 2>&1; do
      if [[ $(date +%s) -ge ${_sts_deadline} ]]; then
        _err "[shopping_cart] StatefulSet ${pg} not created in shopping-cart-data within 300s of ArgoCD sync — check: kubectl get application data-layer -n cicd --context k3d-k3d-cluster"
        return 1
      fi
      _info "[shopping_cart] ${pg} not yet created by ArgoCD — waiting..."
      sleep 10
    done
  done

  _info "[shopping_cart] Waiting for PostgreSQL instances to be Ready..."
  for pg in postgresql-orders postgresql-payment postgresql-products; do
    kubectl rollout status statefulset/"${pg}" \
      -n shopping-cart-data --context ubuntu-k3s --timeout=120s
  done

  _info "[shopping_cart] Waiting for MinIO to be Ready..."
  kubectl rollout status statefulset/minio \
    -n shopping-cart-data --context ubuntu-k3s --timeout=300s


  _info "[shopping_cart] Creating rabbitmq-credentials secret..."
  kubectl create secret generic rabbitmq-credentials \
    --context ubuntu-k3s -n shopping-cart-data \
    --from-literal=username=guest \
    --from-literal=password=CHANGE_ME \
    --dry-run=client -o yaml | kubectl apply --context ubuntu-k3s -f -


  _info "[shopping_cart] Data layer deployed."
}

function shopping_cart_sync_vault_backed_secrets() {
  local repo_root _reconcile_output=""
  if ! repo_root=$(git rev-parse --show-toplevel 2>/dev/null); then
    _err "[shopping_cart] Unable to determine repository root"
    return 1
  fi

  local infra_root="${repo_root}/../shopping-carts/shopping-cart-infra/data-layer"
  if [[ ! -d "${infra_root}" ]]; then
    _err "[shopping_cart] shopping-cart-infra data-layer not found: ${infra_root}"
    _err "[shopping_cart] Clone shopping-cart-infra under ../shopping-carts/"
    return 1
  fi

  local _app_context
  _app_context="$(_shopping_cart_resolve_app_context)" || { _err "[acg-up] Could not resolve app-cluster context"; return 1; }

  _info "[shopping_cart] Waiting for ClusterSecretStore vault-backend to be Ready on ${_app_context}..."
  local _css_ready=0
  for _css_try in 1 2 3; do
    if kubectl wait --for=condition=Ready --timeout=90s \
        clustersecretstore/vault-backend --context "${_app_context}" 2>/dev/null; then
      _css_ready=1
      break
    fi
    _warn "[shopping_cart] ClusterSecretStore vault-backend not Ready after 90s (attempt ${_css_try}/3) — forcing reconcile..."
    kubectl annotate clustersecretstore vault-backend --context "${_app_context}" \
      "k3d-manager/reconcile-at=$(date -u +%Y%m%dT%H%M%SZ)" --overwrite >/dev/null 2>&1 || true
  done
  if (( _css_ready == 0 )); then
    _err "[shopping_cart] ClusterSecretStore vault-backend never became Ready after 3 attempts (270s total)"
    return 1
  fi

  _info "[shopping_cart] Applying Vault-backed ExternalSecrets for data, app, payment, and MinIO..."
  _run_command -- kubectl apply --context "${_app_context}" -f "${infra_root}/secrets/" || return 1
  if [[ -f "${infra_root}/minio/secret.yaml" ]]; then
    _run_command -- kubectl apply --context "${_app_context}" -f "${infra_root}/minio/secret.yaml" || return 1
  fi

  _info "[shopping_cart] Waiting for Vault-backed ExternalSecrets to become Ready..."
  local -a _existing_es=()
  _reconcile_output=$(shopping_cart_force_vault_secret_reconcile "${_app_context}") || {
    printf '[shopping_cart] failed to list/force-sync Vault-backed ExternalSecrets\n' >&2
    return 1
  }
  local _existing_es_file
  _existing_es_file=$(mktemp "${TMPDIR:-/tmp}/shopping-cart-es-list.XXXXXX") || return 1
  printf '%s\n' "${_reconcile_output}" > "${_existing_es_file}"
  mapfile -t _existing_es < "${_existing_es_file}" || { rm -f "${_existing_es_file}"; return 1; }
  rm -f "${_existing_es_file}"

  for externalsecret in "${_existing_es[@]}"; do
    namespace="${externalsecret%%/*}"
    name="${externalsecret##*/}"
    kubectl wait --for=condition=Ready --timeout=300s \
      externalsecret/"${name}" -n "${namespace}" --context "${_app_context}" \
      || { _err "[shopping_cart] ExternalSecret ${namespace}/${name} did not become Ready"; return 1; }
  done

  _info "[shopping_cart] Vault-backed ExternalSecrets synced."
}

function _shopping_cart_vault_externalsecrets() {
  printf '%s\n' \
    "shopping-cart-data/redis-cart" \
    "shopping-cart-data/redis-orders-cache" \
    "shopping-cart-data/postgres-orders-readwrite" \
    "shopping-cart-data/postgres-products-app" \
    "shopping-cart-data/postgres-products-readwrite" \
    "shopping-cart-data/rabbitmq-credentials" \
    "shopping-cart-data/minio-credentials" \
    "shopping-cart-apps/redis-cart-apps" \
    "shopping-cart-apps/redis-orders-cache-apps" \
    "shopping-cart-apps/order-service-secrets" \
    "shopping-cart-apps/product-catalog-secrets" \
    "shopping-cart-apps/ghcr-pull-secret" \
    "shopping-cart-payment/postgres-payment-app" \
    "shopping-cart-payment/payment-encryption-secret" \
    "shopping-cart-payment/payment-gateway-secrets"
}

function shopping_cart_force_vault_secret_reconcile() {
  local _app_context="${1:-$(_shopping_cart_resolve_app_context)}"
  local externalsecret namespace name _es_sync_ts
  _es_sync_ts=$(date +%s)

  while IFS= read -r externalsecret; do
    [[ -z "${externalsecret}" ]] && continue
    namespace="${externalsecret%%/*}"
    name="${externalsecret##*/}"
    if ! kubectl get externalsecret "${name}" -n "${namespace}" --context "${_app_context}" >/dev/null 2>&1; then
      _warn "[shopping_cart] ExternalSecret ${namespace}/${name} not found — skipping wait"
      continue
    fi
    kubectl annotate externalsecret "${name}" -n "${namespace}" --context "${_app_context}" \
      force-sync="${_es_sync_ts}" --overwrite >/dev/null \
      || _warn "[shopping_cart] Failed to annotate ${namespace}/${name} — sync may not trigger"
    printf '%s\n' "${externalsecret}"
  done < <(_shopping_cart_vault_externalsecrets)
}

function _shopping_cart_ghcr_pat_can_pull() {
  local _user="$1" _pat="$2"
  local _probe_repo="${GHCR_PROBE_REPO:-wilddog64/shopping-cart-basket}"
  local _netrc _hdr _token _http

  if [[ -z "${_user}" || -z "${_pat}" ]]; then
    return 1
  fi

  _netrc=$(mktemp) && chmod 0600 "${_netrc}"
  printf 'machine ghcr.io login %s password %s\n' "${_user}" "${_pat}" > "${_netrc}"
  _token=$(curl -s --netrc-file "${_netrc}" \
    "https://ghcr.io/token?service=ghcr.io&scope=repository:${_probe_repo}:pull" \
    | jq -r '.token // empty' 2>/dev/null || true)
  rm -f "${_netrc}"

  if [[ -z "${_token}" ]]; then
    return 1
  fi

  _hdr=$(mktemp) && chmod 0600 "${_hdr}"
  printf 'Authorization: Bearer %s\n' "${_token}" > "${_hdr}"
  _http=$(curl -s -o /dev/null -w '%{http_code}' -H "@${_hdr}" \
    "https://ghcr.io/v2/${_probe_repo}/tags/list" 2>/dev/null || true)
  rm -f "${_hdr}"

  [[ "${_http}" == "200" ]]
}

function _shopping_cart_store_ghcr_pat_in_vault() {
  local _pat="$1"
  local _hdr _body

  if [[ -z "${_vault_root_token:-}" || -z "${_pat}" ]]; then
    return 1
  fi

  _hdr=$(mktemp "${TMPDIR:-/tmp}/ghcr-pat.XXXXXX") && chmod 0600 "${_hdr}"
  printf 'X-Vault-Token: %s\n' "${_vault_root_token}" > "${_hdr}"
  _body=$(mktemp "${TMPDIR:-/tmp}/ghcr-pat.XXXXXX") && chmod 0600 "${_body}"
  if ! printf '%s' "${_pat}" | jq -Rs '{data: {token: .}}' > "${_body}"; then
    rm -f "${_hdr}" "${_body}"
    return 1
  fi

  curl -s -X POST -H "@${_hdr}" --data-binary "@${_body}" \
    "http://localhost:${_vault_local_port}/v1/secret/data/github/pat" >/dev/null || true

  rm -f "${_hdr}" "${_body}"
  return 0
}

function shopping_cart_load_ghcr_pat_from_env() {
  _ghcr_pat="${GHCR_PAT:-}"
  _github_user="${GITHUB_USERNAME:-wilddog64}"

  if [[ -z "${_ghcr_pat}" ]]; then
    return 1
  fi

  local _netrc
  _netrc=$(mktemp) && chmod 0600 "${_netrc}"
  # shellcheck disable=SC2064
  trap 'trap - RETURN; rm -f "'"${_netrc}"'" 2>/dev/null || true' RETURN
  printf 'machine api.github.com login %s password %s\n' "${_github_user}" "${_ghcr_pat}" > "${_netrc}"
  _pat_http=$(curl -s -o /dev/null -w "%{http_code}" --netrc-file "${_netrc}" "https://api.github.com/user" 2>/dev/null || true)
  rm -f "${_netrc}"
  if [[ "${_pat_http}" != "200" ]]; then
    _info "[acg-up] GHCR_PAT env var is invalid (HTTP ${_pat_http}) — falling back to Vault"
    _ghcr_pat=""
    return 1
  fi

  if ! _shopping_cart_ghcr_pat_can_pull "${_github_user}" "${_ghcr_pat}"; then
    _info "[acg-up] GHCR_PAT env var authenticates but cannot pull from ghcr.io — it is missing the read:packages scope; image pulls would 403. Falling back to Vault"
    _ghcr_pat=""
    return 1
  fi

  _info "[acg-up] using validated GHCR_PAT from env for ghcr-pull-secret"
  return 0
}

function shopping_cart_load_ghcr_pat_from_vault() {
  _info "[acg-up] GHCR_PAT not in env — checking Vault..."
  _vault_root_token=$(kubectl get secret vault-root -n secrets --context k3d-k3d-cluster -o jsonpath='{.data.root_token}' | base64 -d 2>/dev/null || true)
  if [[ -z "${_vault_root_token}" ]]; then
    return 1
  fi

  local _vault_hdr
  _vault_hdr=$(mktemp) && chmod 0600 "${_vault_hdr}"
  printf 'X-Vault-Token: %s\n' "${_vault_root_token}" > "${_vault_hdr}"
  _ghcr_pat=$(curl -s -H "@${_vault_hdr}" \
    "http://localhost:${_vault_local_port}/v1/secret/data/github/pat" \
    | jq -r '.data.data.token // empty' 2>/dev/null || true)
  rm -f "${_vault_hdr}"
  if [[ -z "${_ghcr_pat}" ]]; then
    return 1
  fi

  local _netrc
  _netrc=$(mktemp) && chmod 0600 "${_netrc}"
  # shellcheck disable=SC2064
  trap 'trap - RETURN; rm -f "'"${_netrc}"'" 2>/dev/null || true' RETURN
  printf 'machine api.github.com login %s password %s\n' "${_github_user}" "${_ghcr_pat}" > "${_netrc}"
  _pat_http=$(curl -s -o /dev/null -w "%{http_code}" --netrc-file "${_netrc}" "https://api.github.com/user" 2>/dev/null || true)
  rm -f "${_netrc}"
  if [[ "${_pat_http}" != "200" ]]; then
    _info "[acg-up] Vault PAT is expired (HTTP ${_pat_http}) — prompting for a new one"
    _ghcr_pat=""
    return 1
  fi

  if ! _shopping_cart_ghcr_pat_can_pull "${_github_user}" "${_ghcr_pat}"; then
    _info "[acg-up] Vault PAT authenticates but cannot pull from ghcr.io — it is missing the read:packages scope; trying the gh CLI token next"
    _ghcr_pat=""
    return 1
  fi

  _info "[acg-up] using PAT from Vault for ghcr-pull-secret"
  return 0
}

function shopping_cart_load_ghcr_pat_from_gh() {
  if ! command -v gh >/dev/null 2>&1; then
    return 1
  fi

  _gh_token=$(gh auth token 2>/dev/null || true)
  if [[ -z "${_gh_token}" ]]; then
    return 1
  fi

  if ! GH_TOKEN="${_gh_token}" gh api user >/dev/null 2>&1; then
    return 1
  fi

  if ! _shopping_cart_ghcr_pat_can_pull "${_github_user}" "${_gh_token}"; then
    _info "[acg-up] gh CLI token cannot pull from ghcr.io (missing read:packages) — NOT saving it to Vault; add the scope with: gh auth refresh -h github.com -s read:packages"
    return 1
  fi

  _ghcr_pat="${_gh_token}"
  _info "[acg-up] using gh CLI token for ghcr-pull-secret"
  if _shopping_cart_store_ghcr_pat_in_vault "${_ghcr_pat}"; then
    _info "[acg-up] gh CLI token saved to Vault for future runs"
  fi
  return 0
}

function shopping_cart_prompt_ghcr_pat() {
  if [[ ! -t 0 || ! -t 1 ]]; then
    return 1
  fi

  read -r -s -p "[acg-up] Paste GitHub PAT (repo + read:packages) and press Enter: " _ghcr_pat
  echo ""
  if [[ -z "${_ghcr_pat}" ]]; then
    return 1
  fi

  if ! _shopping_cart_ghcr_pat_can_pull "${_github_user}" "${_ghcr_pat}"; then
    local _netrc _pat_http
    _netrc=$(mktemp) && chmod 0600 "${_netrc}"
    printf 'machine api.github.com login %s password %s\n' "${_github_user}" "${_ghcr_pat}" > "${_netrc}"
    _pat_http=$(curl -s -o /dev/null -w "%{http_code}" --netrc-file "${_netrc}" "https://api.github.com/user" 2>/dev/null || true)
    rm -f "${_netrc}"
    if [[ "${_pat_http}" != "200" ]]; then
      _warn "[acg-up] the pasted token is rejected by GitHub (HTTP ${_pat_http}) — it is expired, revoked, or not a token; not saving it to Vault"
    else
      _warn "[acg-up] the pasted token is valid but cannot pull from ghcr.io — it is missing the read:packages scope (fine-grained PATs are not accepted by GHCR); not saving it to Vault"
    fi
    _ghcr_pat=""
    return 1
  fi

  if _shopping_cart_store_ghcr_pat_in_vault "${_ghcr_pat}"; then
    _info "[acg-up] new PAT saved to Vault"
  fi
  return 0
}

function shopping_cart_resolve_ghcr_pat() {
  _ghcr_pat=""
  _github_user="${GITHUB_USERNAME:-wilddog64}"

  if shopping_cart_load_ghcr_pat_from_env; then
    return 0
  fi
  if shopping_cart_load_ghcr_pat_from_vault; then
    return 0
  fi
  if shopping_cart_load_ghcr_pat_from_gh; then
    return 0
  fi
  if shopping_cart_prompt_ghcr_pat; then
    return 0
  fi

  _err "[acg-up] no credential that can pull from ghcr.io (env GHCR_PAT, Vault, gh CLI all failed) — run: gh auth refresh -h github.com -s read:packages  (or: pbpaste | bin/rotate-ghcr-pat with a classic PAT that has read:packages)"
}

function _shopping_cart_ensure_app_namespace() {
  local ctx="$1" ns="$2" found
  found="$(kubectl get namespace "$ns" --context "$ctx" --ignore-not-found -o name)" || return 1
  [[ -z "$found" ]] || return 0
  kubectl create namespace "$ns" --context "$ctx" >/dev/null
}

function shopping_cart_create_ghcr_pull_secret() {
  local ns _ctx
  _ctx="${APP_CONTEXT:-$(_acg_provider_context "$(_acg_resolve_provider)")}"
  local _auth _dockercfg
  _auth=$(printf '%s:%s' "${_github_user}" "${_ghcr_pat}" | base64 | tr -d '\n')
  _dockercfg=$(printf '{"auths":{"ghcr.io":{"auth":"%s"}}}' "${_auth}" | base64 | tr -d '\n')
  _auth=""
  for ns in shopping-cart-apps shopping-cart-payment shopping-cart-data; do
    _shopping_cart_ensure_app_namespace "${_ctx}" "$ns" || return 1
    case "$ns" in
      shopping-cart-data)
        kubectl label namespace "$ns" --context "${_ctx}" \
          app.kubernetes.io/component=data \
          app.kubernetes.io/part-of=shopping-cart \
          --overwrite >/dev/null ;;
      shopping-cart-apps)
        kubectl label namespace "$ns" --context "${_ctx}" \
          app.kubernetes.io/component=application \
          app.kubernetes.io/part-of=shopping-cart \
          --overwrite >/dev/null ;;
      shopping-cart-payment)
        kubectl label namespace "$ns" --context "${_ctx}" \
          app.kubernetes.io/component=payment \
          app.kubernetes.io/part-of=shopping-cart \
          --overwrite >/dev/null ;;
    esac
    kubectl apply --context "${_ctx}" -f - <<MANIFEST
apiVersion: v1
kind: Secret
metadata:
  name: ghcr-pull-secret
  namespace: ${ns}
type: kubernetes.io/dockerconfigjson
data:
  .dockerconfigjson: ${_dockercfg}
MANIFEST
    _info "[acg-up] ghcr-pull-secret applied in namespace: ${ns} (context ${_ctx})"
  done
  for ns in shopping-cart-apps shopping-cart-payment shopping-cart-data; do
    kubectl patch serviceaccount default -n "$ns" \
      --context "${_ctx}" \
      -p '{"imagePullSecrets": [{"name": "ghcr-pull-secret"}]}'
  done
  _dockercfg=""
}

function shopping_cart_provision_ghcr_pull_secret() {
  shopping_cart_resolve_ghcr_pat
  shopping_cart_create_ghcr_pull_secret
}

function shopping_cart_create_vault_bridge() {
  local _app_context
  _app_context="$(_shopping_cart_resolve_app_context)"
  if [[ -z "${_vault_node_ip:-}" ]]; then
    _vault_node_ip=$(kubectl get nodes --context "${_app_context}" \
      -l node-role.kubernetes.io/control-plane \
      --no-headers \
      -o jsonpath='{range .items[0].status.addresses[?(@.type=="InternalIP")]}{.address}{"\n"}{end}' 2>/dev/null \
      | awk 'NF { print $1; exit }' || true)
  fi
  if [[ -z "${_vault_node_ip}" ]]; then
    _err "[acg-up] Could not determine server node internal IP — vault-bridge Endpoints skipped"
    return 1
  fi

  kubectl create namespace secrets --context "${_app_context}" \
    --dry-run=client -o yaml \
    | kubectl apply --context "${_app_context}" -f - >/dev/null
  kubectl apply --context "${_app_context}" -f - <<EOF
apiVersion: v1
kind: Endpoints
metadata:
  name: vault-bridge
  namespace: secrets
subsets:
- addresses:
  - ip: ${_vault_node_ip}
  ports:
  - port: 8201
EOF
  _info "[acg-up] vault-bridge Endpoints → ${_vault_node_ip}:8201"
  kubectl apply --context "${_app_context}" -f - <<'SVCEOF'
apiVersion: v1
kind: Service
metadata:
  name: vault-bridge
  namespace: secrets
spec:
  ports:
  - port: 8201
    protocol: TCP
    targetPort: 8201
SVCEOF
  _info "[acg-up] vault-bridge Service applied (DNS: vault-bridge.secrets.svc.cluster.local:8201)"
}

function shopping_cart_install_helm_and_eso() {
  local _eso_version="${ESO_VERSION:-1.0.0}"
  _info "[acg-up] Installing helm + ESO on remote cluster..."
  # shellcheck disable=SC2029
  ssh ubuntu "ESO_VERSION=${_eso_version} bash -s" <<'REMOTE'
set -euo pipefail
SUDO="sudo"
if ! command -v helm >/dev/null 2>&1; then
  echo "[acg-up] helm not found — installing..."
  curl -fsSL https://raw.githubusercontent.com/helm/helm/v3.17.3/scripts/get-helm-3 | DESIRED_VERSION=v3.17.3 bash >/dev/null
fi
if ! $SUDO KUBECONFIG=/etc/rancher/k3s/k3s.yaml helm status external-secrets -n secrets >/dev/null 2>&1; then
  echo "[acg-up] ESO not installed — installing v${ESO_VERSION}..."
  $SUDO KUBECONFIG=/etc/rancher/k3s/k3s.yaml helm repo add external-secrets https://charts.external-secrets.io >/dev/null 2>&1
  $SUDO KUBECONFIG=/etc/rancher/k3s/k3s.yaml helm repo update >/dev/null 2>&1
  $SUDO KUBECONFIG=/etc/rancher/k3s/k3s.yaml helm install external-secrets external-secrets/external-secrets \
    -n secrets --create-namespace --set installCRDs=true --version "${ESO_VERSION}" >/dev/null
  echo "[acg-up] ESO v${ESO_VERSION} installed"
else
  echo "[acg-up] ESO already installed — skipping"
fi
REMOTE
}

function _shopping_cart_css_auth_block() {
  local mode="${1:-token}"
  if [[ "${mode}" == "kubernetes" ]]; then
    cat <<K8SAUTH
        kubernetes:
          mountPath: "${APP_K8S_AUTH_MOUNT:-kubernetes-app}"
          role: "${APP_ESO_VAULT_ROLE:-eso-app-cluster}"
          serviceAccountRef:
            name: "${APP_ESO_SA_NAME:-external-secrets}"
            namespace: "${APP_ESO_SA_NS:-secrets}"
K8SAUTH
  else
    cat <<TOKENAUTH
        tokenSecretRef:
          name: vault-token
          namespace: secrets
          key: token
TOKENAUTH
  fi
}

function _shopping_cart_app_webhook_wait() {
  local ctx="$1" ip=""
  for _ in $(seq 1 18); do
    ip=$(_vault_app_limited kubectl get endpoints external-secrets-webhook -n secrets --context "$ctx" -o jsonpath='{.subsets[0].addresses[0].ip}' 2>/dev/null || true)
    [[ -n "$ip" ]] && return 0
    sleep 10
  done
  _warn "[acg-up] ESO webhook is not ready on ${ctx}; continuing to the store operation"
  return 0
}

function _shopping_cart_app_namespace_ensure() {
  local ctx="$1"
  _vault_app_limited kubectl create namespace secrets --context "$ctx" --dry-run=client -o yaml | _vault_app_limited kubectl apply --context "$ctx" -f - >/dev/null
}

function _shopping_cart_app_previous_read() {
  local ctx="$1" encodedvar="$2" tokenvar="$3" presentvar="$4" statusvar="$5" encoded="" token="" err="" error_file="" state=error present=no had_xtrace=0
  [[ "$-" == *x* ]] && had_xtrace=1
  set +x
  error_file=$(mktemp "${TMPDIR:-/tmp}/vault-app-prev-error.XXXXXX") || { if (( had_xtrace )); then set -x; fi; return 1; }
  if encoded=$(_vault_app_limited kubectl get secret vault-token -n secrets --context "$ctx" -o jsonpath='{.data.token}' 2>"$error_file" ); then
    token=$(printf '%s' "$encoded" | base64 -d 2>/dev/null) || token=""
    state=present; present=yes
  else
    err=$(cat "$error_file" 2>/dev/null || true)
    case "$err" in *NotFound*) state=absent ;; *) state=error ;; esac
  fi
  rm -f "$error_file" 2>/dev/null || true
  printf -v "$encodedvar" '%s' "$encoded"
  printf -v "$tokenvar" '%s' "$token"
  printf -v "$presentvar" '%s' "$present"
  printf -v "$statusvar" '%s' "$state"
  encoded=""; token=""
  (( had_xtrace )) && set -x
  if [[ "$state" == error ]]; then printf '[acg-up] Could not read existing vault-token Secret\n' >&2; fi
  [[ "$state" != error ]]
}

function _shopping_cart_app_switch_write_token() {
  local ctx="$1" newvar="$2" previousvar="$3" previous_encodedvar="$4" previous_present="$5" store_state="" had_xtrace=0 rc=0
  [[ "$-" == *x* ]] && had_xtrace=1
  set +x
  if _vault_app_token_store "$ctx" "$newvar"; then rc=0
  else
    _vault_app_store_readback "$ctx" "$newvar" store_state "$previous_encodedvar" "$previous_present" || true
    case "$store_state" in
      new) rc=0 ;;
      old|absent) _vault_app_token_revoke "$newvar" new || true; printf '[acg-up] vault-token write failed; previous value remains unchanged\n' >&2; rc=1 ;;
      *) _shopping_cart_app_print_both_accessors "$newvar" "$previousvar"; rc=2 ;;
    esac
  fi
  (( had_xtrace )) && set -x
  return "$rc"
}

function _shopping_cart_app_apply_css() {
  local ctx="$1" mode="$2" css_server="${HUB_VAULT_CSS_SERVER:-http://vault-bridge.secrets.svc.cluster.local:8201}" mount="" auth_block="" stamp=""
  mount=$(_vault_app_auth_mount "$ctx") || return 1
  auth_block=$(APP_K8S_AUTH_MOUNT="$mount" _shopping_cart_css_auth_block "$mode") || return 1
  _vault_app_limited kubectl apply --context "$ctx" -f - <<CSSEOF >/dev/null || return 1
apiVersion: external-secrets.io/v1
kind: ClusterSecretStore
metadata:
  name: vault-backend
spec:
  provider:
    vault:
      server: "${css_server}"
      path: "secret"
      version: "v2"
      auth:
${auth_block}
CSSEOF
  stamp=$(date -u +%Y%m%dT%H%M%SZ) || return 1
  _vault_app_limited kubectl annotate clustersecretstore vault-backend --context "$ctx" "k3d-manager/reconcile-at=$stamp" --overwrite >/dev/null
}

function _shopping_cart_app_print_both_accessors() {
  local newvar="$1" oldvar="$2" new_accessor="" old_accessor=""
  _vault_app_token_accessor "$newvar" new_accessor || new_accessor=unknown
  if [[ -n "${!oldvar:-}" ]]; then _vault_app_token_accessor "$oldvar" old_accessor || old_accessor=unknown; else old_accessor=absent; fi
  printf '[acg-up] retained token accessors: previous=%s, new=%s\n' "$old_accessor" "$new_accessor" >&2
}

function _shopping_cart_app_rollback() {
  local ctx="$1" oldvar="$2" newvar="$3" snapshot="$4"
  if ! _vault_app_token_is_limited "$oldvar"; then
    printf '[acg-up] secrets are not syncing; previous token is absent or not proven limited\n' >&2
    return 1
  fi
  if ! _vault_app_token_store "$ctx" "$oldvar"; then _shopping_cart_app_print_both_accessors "$newvar" "$oldvar"; return 1; fi
  if ! _vault_app_sync_verify "$ctx" "$snapshot"; then
    _shopping_cart_app_print_both_accessors "$newvar" "$oldvar"
    printf '[acg-up] previous token restored, but secrets are not syncing\n' >&2
    return 1
  fi
  if _vault_app_token_revoke "$newvar" new; then
    printf '[acg-up] previous login was restored and the new one revoked\n' >&2
  else
    printf '[acg-up] previous login was restored, but the new token could not be cancelled\n' >&2
  fi
}

function _shopping_cart_app_switch_token() {
  local ctx="$1" snapshot_out="$2" previous_encoded_out="$3" previous_out="$4" present_out="$5" new_out="$6" write_rc_out="$7" stored_out="$8"
  # shellcheck disable=SC2034 # token_previous_state is set by indirect output only.
  local token_snapshot="__EMPTY__" encoded_previous="" old_token="" old_present=no token_previous_state="" new_token="" write_result=0 was_stored=0 rc=0
  _shopping_cart_app_webhook_wait "$ctx"
  token_snapshot=$(_vault_app_sync_snapshot "$ctx") || rc=1
  [[ -n "$token_snapshot" ]] || token_snapshot=__EMPTY__
  if (( rc == 0 )); then _shopping_cart_app_previous_read "$ctx" encoded_previous old_token old_present token_previous_state || rc=1; fi
  if (( rc == 0 )); then _vault_app_token_issue "$ctx" new_token || rc=1; fi
  if (( rc == 0 )); then _shopping_cart_app_namespace_ensure "$ctx" || { printf '[acg-up] failed to create secrets namespace\n' >&2; rc=1; }; fi
  if (( rc == 0 )); then
    if _shopping_cart_app_switch_write_token "$ctx" new_token old_token encoded_previous "$old_present"; then was_stored=1
    else write_result=$?; rc=1
    fi
  fi
  printf -v "$snapshot_out" '%s' "$token_snapshot"
  printf -v "$previous_encoded_out" '%s' "$encoded_previous"
  printf -v "$previous_out" '%s' "$old_token"
  printf -v "$present_out" '%s' "$old_present"
  printf -v "$new_out" '%s' "$new_token"
  printf -v "$write_rc_out" '%s' "$write_result"
  printf -v "$stored_out" '%s' "$was_stored"
  return "$rc"
}

function _shopping_cart_app_switch_finish() {
  local ctx="$1" mode="$2" snapshot="$3" oldvar="$4" newvar="$5" write_rc="$6" stored="$7" resultvar="$8" finish_rc="$9"
  if (( finish_rc == 0 )); then _shopping_cart_app_apply_css "$ctx" "$mode" || { printf '[acg-up] failed to apply or annotate vault-backend ClusterSecretStore\n' >&2; finish_rc=1; }; fi
  if (( finish_rc == 0 )) && [[ "$mode" == token ]]; then _vault_app_sync_verify "$ctx" "$snapshot" || finish_rc=1; fi
  if (( finish_rc != 0 )) && [[ "$mode" == token ]]; then
    if (( write_rc == 2 )); then :
    elif (( stored )); then _shopping_cart_app_rollback "$ctx" "$oldvar" "$newvar" "$snapshot" || finish_rc=1
    elif [[ -n "${!newvar:-}" && "$write_rc" == 0 ]]; then _vault_app_token_revoke "$newvar" new || true
    fi
  elif [[ "$mode" == token && -n "${!oldvar:-}" && "${!oldvar:-}" != "${!newvar:-}" ]]; then
    if _vault_app_token_is_limited "$oldvar"; then _vault_app_token_revoke "$oldvar" previous || true; fi
  fi
  printf -v "$resultvar" '%s' "$finish_rc"
}

function shopping_cart_apply_vault_token_and_cluster_secret_store() {
  # shellcheck disable=SC2034 # These are output variables set through Bash dynamic scope.
  local ctx="" mode="${HUB_VAULT_CSS_AUTH:-token}" had_xtrace=0 rc=0 lookup="" previous_encoded="" previous="" previous_present=no previous_state="" new="" snapshot="__EMPTY__" write_rc=0 stored=0
  case "$mode" in token|kubernetes) ;; *) printf '[acg-up] invalid HUB_VAULT_CSS_AUTH=%s; allowed values are token or kubernetes\n' "$mode" >&2; return 1 ;; esac
  ctx=$(_shopping_cart_resolve_app_context) || return 1
  [[ "$-" == *x* ]] && had_xtrace=1
  set +x
  if [[ "$mode" == token ]]; then
    _shopping_cart_app_switch_token "$ctx" snapshot previous_encoded previous previous_present new write_rc stored || rc=1
  else
    _shopping_cart_app_namespace_ensure "$ctx" || { printf '[acg-up] failed to create secrets namespace\n' >&2; rc=1; }
    if (( rc == 0 )); then _shopping_cart_app_webhook_wait "$ctx"; fi
  fi
  _shopping_cart_app_switch_finish "$ctx" "$mode" "$snapshot" previous new "$write_rc" "$stored" rc "$rc"
  if (( rc == 0 )) && [[ "$mode" == kubernetes ]]; then
    if lookup=$(_vault_app_limited kubectl get secret vault-token -n secrets --context "$ctx" 2>&1 >/dev/null); then
      printf '[acg-up] WARNING: Secret secrets/vault-token is still on %s and no longer used; remove it with: kubectl --context %s -n secrets delete secret vault-token\n' "$ctx" "$ctx" >&2
    else
      case "$lookup" in *NotFound*) ;; *) printf '[acg-up] WARNING: could not check whether Secret secrets/vault-token remains on %s\n' "$ctx" >&2 ;; esac
    fi
  fi
  if (( had_xtrace )); then set -x; fi
  if (( rc == 0 )); then
    _info "[acg-up] vault-token secret + ClusterSecretStore applied"
    return 0
  fi
  _err "[acg-up] failed to switch app-cluster Vault login or verify secret sync"
}

function _shopping_cart_resolve_app_context() {
  local _provider="k3s-aws"
  if declare -f _acg_resolve_provider >/dev/null 2>&1; then
    _provider="$(_acg_resolve_provider 2>/dev/null || printf '%s' k3s-aws)"
  fi
  if declare -f _acg_provider_context >/dev/null 2>&1; then
    _acg_provider_context "${_provider}"
    return 0
  fi
  printf '%s\n' "ubuntu-k3s"
}

function _seed_vault_header_file() {
  local _token="${1:?vault token required}" _hdr=""
  _hdr=$(mktemp) || return 1
  chmod 600 "${_hdr}"
  printf 'header = "X-Vault-Token: %s"\n' "${_token}" > "${_hdr}"
  printf '%s\n' "${_hdr}"
}

function _shopping_cart_seed_token_ensure() {
  local _had_xtrace=0
  [[ "$-" == *x* ]] && _had_xtrace=1
  set +x
  local _context="${HUB_VAULT_CONTEXT:-k3d-k3d-cluster}"
  [[ -n "${SEED_VAULT_TOKEN:-}" || -n "${_vault_root_token:-}" ]] && { [[ "$_had_xtrace" == 1 ]] && set -x; return 0; }
  _vault_root_token=$(kubectl get secret vault-root -n secrets --context "${_context}" -o jsonpath='{.data.root_token}' 2>/dev/null | base64 -d 2>/dev/null) || _vault_root_token=""
  if [[ -z "${_vault_root_token}" ]]; then
    [[ "$_had_xtrace" == 1 ]] && set -x
    _err "[acg-up] Could not load hub Vault credential for sandbox seeding"
    return 1
  fi
  [[ "$_had_xtrace" == 1 ]] && set -x
  return 0
}

function _vault_kv_put() {
  local _had_xtrace=0 _rc=0
  [[ "$-" == *x* ]] && _had_xtrace=1
  set +x
  _vault_kv_put_impl "$@" || _rc=$?
  [[ "$_had_xtrace" == 1 ]] && set -x
  return "$_rc"
}

function _vault_kv_put_impl() {
  _shopping_cart_seed_token_ensure || return 1
  local _payload="${1:?vault payload required}" _kv_path="${2:?vault path required}"
  local _seed_addr="${SEED_VAULT_ADDR:-http://localhost:${_vault_local_port}}"
  local _seed_token="${SEED_VAULT_TOKEN:-${_vault_root_token}}"
  local _seed_hdr="" _kv_out="" _kv_code="" _kv_body="" _rc=0
  _seed_hdr=$(_seed_vault_header_file "${_seed_token}") || { printf '[acg-up] could not create temp header file\n' >&2; return 1; }
  if _kv_out=$(printf '{"data":%s}' "${_payload}" | curl -s -w $'\n%{http_code}' -X POST \
    --config "${_seed_hdr}" \
    -H "Content-Type: application/json" \
    --data-binary @- \
    "${_seed_addr}/v1/secret/data/${_kv_path}"); then _rc=0; else _rc=$?; _kv_out=$'\n000'; fi
  rm -f "${_seed_hdr}" 2>/dev/null || true
  _kv_code="${_kv_out##*$'\n'}"
  _kv_body="${_kv_out%$'\n'*}"
  if (( _rc != 0 )) || [[ "${_kv_code}" != 2* ]]; then
    printf '[acg-up] Vault KV write to %s failed: HTTP %s (addr %s) — %s\n' "${_kv_path}" "${_kv_code}" "${_seed_addr}" "${_kv_body:-<empty response>}" >&2
    return 1
  fi
}

function _vault_kv_exists() {
  local _had_xtrace=0 _rc=0
  [[ "$-" == *x* ]] && _had_xtrace=1
  set +x
  _vault_kv_exists_impl "$@" || _rc=$?
  [[ "$_had_xtrace" == 1 ]] && set -x
  return "$_rc"
}

function _vault_kv_exists_impl() {
  local _path="${1:?vault path required}"
  _shopping_cart_seed_token_ensure || { printf '[acg-up] Vault KV existence check for %s failed: HTTP 000\n' "${_path}" >&2; return 2; }
  local _seed_hdr="" _code=""
  local _seed_addr="${SEED_VAULT_ADDR:-http://localhost:${_vault_local_port}}"
  local _seed_token="${SEED_VAULT_TOKEN:-${_vault_root_token}}"
  _seed_hdr=$(_seed_vault_header_file "${_seed_token}") || { printf '[acg-up] could not create temp header file for %s (HTTP 000)\n' "${_path}" >&2; return 2; }
  _code=$(curl -s -o /dev/null -w '%{http_code}' \
    --config "${_seed_hdr}" \
    "${_seed_addr}/v1/secret/data/${_path}" 2>/dev/null) || true
  rm -f "${_seed_hdr}" 2>/dev/null || true
  case "${_code}" in
    200) return 0 ;;
    404) return 1 ;;
    *) printf '[acg-up] Vault KV existence check for %s failed: HTTP %s\n' "${_path}" "${_code:-000}" >&2; return 2 ;;
  esac
}

function _vault_kv_get_field() {
  local _had_xtrace=0 _rc=0
  [[ "$-" == *x* ]] && _had_xtrace=1
  set +x
  _vault_kv_get_field_impl "$@" || _rc=$?
  [[ "$_had_xtrace" == 1 ]] && set -x
  return "$_rc"
}

function _vault_kv_get_field_impl() {
  _shopping_cart_seed_token_ensure || return 1
  local _path="${1:?vault path required}" _field="${2:?vault field required}"
  local _seed_addr="${SEED_VAULT_ADDR:-http://localhost:${_vault_local_port}}"
  local _seed_token="${SEED_VAULT_TOKEN:-${_vault_root_token}}"
  local _seed_hdr="" _output=""
  _seed_hdr=$(_seed_vault_header_file "${_seed_token}") || { printf '[acg-up] could not create temp header file\n' >&2; return 1; }
  _output=$(curl -sf \
    --config "${_seed_hdr}" \
    "${_seed_addr}/v1/secret/data/${_path}" \
    | jq -r --arg field "${_field}" '.data.data[$field] // empty')
  local _rc=$?
  rm -f "${_seed_hdr}" 2>/dev/null || true
  (( _rc == 0 )) && printf '%s\n' "${_output}"
  return "${_rc}"
}

function _shopping_cart_seed_payment_key() {
  local _enc_key=""
  _enc_key=$(openssl rand -base64 32) || { printf '[acg-up] could not generate payment/encryption key\n' >&2; return 1; }
  [ -n "${_enc_key}" ] || { printf '[acg-up] could not generate payment/encryption key\n' >&2; return 1; }
  [[ "${_enc_key}" =~ ^[A-Za-z0-9+/]{43}=$ ]] || { _err "[acg-up] generated payment/encryption key has the wrong shape"; return 1; }
  _vault_kv_put "{\"key\":\"${_enc_key}\"}" payment/encryption || return 1
}

function shopping_cart_seed_sandbox_vault_kv() {
  local _had_xtrace=0 _rc=0
  [[ "$-" == *x* ]] && _had_xtrace=1
  set +x
  shopping_cart_seed_sandbox_vault_kv_impl || _rc=$?
  [[ "$_had_xtrace" == 1 ]] && set -x
  return "$_rc"
}

function shopping_cart_seed_sandbox_vault_kv_impl() {
  _shopping_cart_seed_token_ensure || return 1
  _info "[acg-up] Seeding Vault KV with sandbox static secrets..."
  local _seed_addr="${SEED_VAULT_ADDR:-http://localhost:${_vault_local_port}}"
  local _seed_token="${SEED_VAULT_TOKEN:-${_vault_root_token}}"
  local _src_addr="${SEED_VAULT_SOURCE_ADDR:-${_seed_addr}}"
  local _src_token="${SEED_VAULT_SOURCE_TOKEN:-${_seed_token}}"
  local _src_hdr="" _src_json="" _stripe_sk=""
  _src_hdr=$(_seed_vault_header_file "${_src_token}") || { printf '[acg-up] could not create temp header file\n' >&2; return 1; }
  trap 'rm -f "'"${_src_hdr}"'" 2>/dev/null || true' RETURN
  _shopping_cart_seed_group_redis_postgres_payment || return 1
  _shopping_cart_seed_group_payments || return 1
  _shopping_cart_seed_group_identity || return 1
  _info "[acg-up] Vault KV seeded (redis, postgres, payment, rabbitmq, minio, ldap, keycloak sandbox secrets)"
}

function _shopping_cart_seed_source_data() {
  local path="$1" _code="" _body=""
  _body=$(curl -s -w $'\n%{http_code}' --config "${_src_hdr}" "${_src_addr}/v1/secret/data/${path}" 2>/dev/null) || _body=$'\n000'
  _code="${_body##*$'\n'}"
  _body="${_body%$'\n'*}"
  case "${_code}" in
    200) printf '%s\n' "${_body}" | jq -c '.data.data // empty' 2>/dev/null ;;
    404) return 0 ;;
    *) printf '[acg-up] source Vault read for %s failed: HTTP %s\n' "${path}" "${_code:-000}" >&2; return 1 ;;
  esac
}

function _shopping_cart_seed_group_redis_postgres_payment() {
  _shopping_cart_seed_group_redis || return 1
  _shopping_cart_seed_group_postgres || return 1
  _shopping_cart_seed_group_payment_encryption || return 1
}

function _shopping_cart_seed_group_redis() {
  local _src_json=""
  if _vault_kv_exists "redis/cart"; then
    _info "[acg-up] Reusing existing Vault secret redis/cart"
    _redis_pass_cart=$(_vault_kv_get_field "redis/cart" "password") || return 1
  else
    [[ $? -eq 1 ]] || return 1
    _src_json=$(_shopping_cart_seed_source_data "redis/cart") || return 1
    if [[ -n "${_src_json}" ]]; then
      _info "[acg-up] Copying redis/cart from canonical source Vault"
      _vault_kv_put "${_src_json}" redis/cart || return 1
      _redis_pass_cart=$(printf '%s' "${_src_json}" | jq -r '.password // empty')
    else
      _redis_pass_cart=$(openssl rand -base64 24 | tr -d '=+/') || return 1
      [ -n "${_redis_pass_cart}" ] || return 1
      _vault_kv_put "{\"password\":\"${_redis_pass_cart}\"}"                                         redis/cart || return 1
    fi
  fi

  if _vault_kv_exists "redis/orders-cache"; then
    _info "[acg-up] Reusing existing Vault secret redis/orders-cache"
    _redis_pass_orders=$(_vault_kv_get_field "redis/orders-cache" "password") || return 1
  else
    [[ $? -eq 1 ]] || return 1
    _src_json=$(_shopping_cart_seed_source_data "redis/orders-cache") || return 1
    if [[ -n "${_src_json}" ]]; then
      _info "[acg-up] Copying redis/orders-cache from canonical source Vault"
      _vault_kv_put "${_src_json}" redis/orders-cache || return 1
      _redis_pass_orders=$(printf '%s' "${_src_json}" | jq -r '.password // empty')
    else
      _redis_pass_orders=$(openssl rand -base64 24 | tr -d '=+/') || return 1
      [ -n "${_redis_pass_orders}" ] || return 1
      _vault_kv_put "{\"password\":\"${_redis_pass_orders}\"}"                                       redis/orders-cache || return 1
    fi
  fi
}

function _shopping_cart_seed_group_postgres() {
  local _src_json=""
  if _vault_kv_exists "postgres/orders"; then
    _info "[acg-up] Reusing existing Vault secret postgres/orders"
    _pg_pass_orders=$(_vault_kv_get_field "postgres/orders" "password") || return 1
  else
    [[ $? -eq 1 ]] || return 1
    _src_json=$(_shopping_cart_seed_source_data "postgres/orders") || return 1
    if [[ -n "${_src_json}" ]]; then
      _info "[acg-up] Copying postgres/orders from canonical source Vault"
      _vault_kv_put "${_src_json}" postgres/orders || return 1
      _pg_pass_orders=$(printf '%s' "${_src_json}" | jq -r '.password // empty')
    else
      _pg_pass_orders=$(openssl rand -base64 24 | tr -d '=+/') || return 1
      [ -n "${_pg_pass_orders}" ] || return 1
      _vault_kv_put "{\"username\":\"postgres\",\"password\":\"${_pg_pass_orders}\"}"                postgres/orders || return 1
    fi
  fi

  if _vault_kv_exists "postgres/products"; then
    _info "[acg-up] Reusing existing Vault secret postgres/products"
    _pg_pass_products=$(_vault_kv_get_field "postgres/products" "password") || return 1
  else
    [[ $? -eq 1 ]] || return 1
    _src_json=$(_shopping_cart_seed_source_data "postgres/products") || return 1
    if [[ -n "${_src_json}" ]]; then
      _info "[acg-up] Copying postgres/products from canonical source Vault"
      _vault_kv_put "${_src_json}" postgres/products || return 1
      _pg_pass_products=$(printf '%s' "${_src_json}" | jq -r '.password // empty')
    else
      _pg_pass_products=$(openssl rand -base64 24 | tr -d '=+/') || return 1
      [ -n "${_pg_pass_products}" ] || return 1
      _vault_kv_put "{\"username\":\"postgres\",\"password\":\"${_pg_pass_products}\"}"              postgres/products || return 1
    fi
  fi

  if _vault_kv_exists "postgres/payment"; then
    _info "[acg-up] Reusing existing Vault secret postgres/payment"
    _pg_pass_payment=$(_vault_kv_get_field "postgres/payment" "password") || return 1
  else
    [[ $? -eq 1 ]] || return 1
    _src_json=$(_shopping_cart_seed_source_data "postgres/payment") || return 1
    if [[ -n "${_src_json}" ]]; then
      _info "[acg-up] Copying postgres/payment from canonical source Vault"
      _vault_kv_put "${_src_json}" postgres/payment || return 1
      _pg_pass_payment=$(printf '%s' "${_src_json}" | jq -r '.password // empty')
    else
      _pg_pass_payment=$(openssl rand -base64 24 | tr -d '=+/') || return 1
      [ -n "${_pg_pass_payment}" ] || return 1
      _vault_kv_put "{\"username\":\"postgres\",\"password\":\"${_pg_pass_payment}\"}"               postgres/payment || return 1
    fi
  fi
}

function _shopping_cart_seed_group_payment_encryption() {
  local _src_json=""
  if _vault_kv_exists "payment/encryption"; then
    _info "[acg-up] Reusing existing Vault secret payment/encryption"
  else
    [[ $? -eq 1 ]] || return 1
    _src_json=$(_shopping_cart_seed_source_data "payment/encryption") || return 1
    if [[ -n "${_src_json}" ]]; then
      _info "[acg-up] Copying payment/encryption from canonical source Vault"
      _vault_kv_put "${_src_json}" payment/encryption || return 1
    else
      _no_trace _shopping_cart_seed_payment_key || return 1
    fi
  fi
}

function _shopping_cart_seed_group_payments() {
  _shopping_cart_seed_group_stripe || return 1
  _shopping_cart_seed_group_other_payments || return 1
}

function _shopping_cart_seed_group_stripe() {
  local _src_json="" _stripe_sk=""
  if _vault_kv_exists "payment/stripe"; then
    _info "[acg-up] Reusing existing Vault secret payment/stripe"
  else
    [[ $? -eq 1 ]] || return 1
    _src_json=$(_shopping_cart_seed_source_data "payment/stripe") || return 1
    if [[ -z "${_src_json}" ]]; then
      _stripe_sk="$(_no_trace security find-generic-password -s k3dm-stripe-sk-test -w 2>/dev/null || true)"
      if [[ -n "${_stripe_sk}" ]]; then
        _info "[acg-up] Restoring payment/stripe api_key from Keychain backup"
        _src_json=$(printf '%s' "${_stripe_sk}" | jq -Rsc '{api_key:.,webhook_secret:"whsec_placeholder"}') || return 1
      fi
    fi
    if [[ -n "${_src_json}" ]]; then
      _vault_kv_put "${_src_json}" payment/stripe || return 1
    else
      _warn "[acg-up] no Stripe key available — writing placeholder; Stripe calls will fail"
      _vault_kv_put '{"api_key":"sk_test_placeholder","webhook_secret":"whsec_placeholder"}' payment/stripe || return 1
    fi
  fi
}

function _shopping_cart_seed_group_other_payments() {
  local _src_json=""
  if _vault_kv_exists "payment/paypal"; then
    _info "[acg-up] Reusing existing Vault secret payment/paypal"
  else
    [[ $? -eq 1 ]] || return 1
    _src_json=$(_shopping_cart_seed_source_data "payment/paypal") || return 1
    if [[ -n "${_src_json}" ]]; then
      _info "[acg-up] Copying payment/paypal from canonical source Vault"
      _vault_kv_put "${_src_json}" payment/paypal || return 1
    else
      _vault_kv_put '{"client_id":"paypal_sandbox_client_id","client_secret":"paypal_sandbox_client_secret"}' payment/paypal || return 1
    fi
  fi
  if _vault_kv_exists "rabbitmq/default"; then
    _info "[acg-up] Reusing existing Vault secret rabbitmq/default"
    _rabbitmq_pass=$(_vault_kv_get_field "rabbitmq/default" "password") || return 1
  else
    [[ $? -eq 1 ]] || return 1
    _src_json=$(_shopping_cart_seed_source_data "rabbitmq/default") || return 1
    if [[ -n "${_src_json}" ]]; then
      _info "[acg-up] Copying rabbitmq/default from canonical source Vault"
      _vault_kv_put "${_src_json}" rabbitmq/default || return 1
      _rabbitmq_pass=$(printf '%s' "${_src_json}" | jq -r '.password // empty')
    else
      _rabbitmq_pass=$(openssl rand -base64 24 | tr -d '=+/') || return 1
      [ -n "${_rabbitmq_pass}" ] || return 1
      _vault_kv_put "{\"username\":\"rabbitmq\",\"password\":\"${_rabbitmq_pass}\"}"                 rabbitmq/default || return 1
    fi
  fi

  if _vault_kv_exists "minio/credentials"; then
    _info "[acg-up] Reusing existing Vault secret minio/credentials"
    _minio_root_user=$(_vault_kv_get_field "minio/credentials" "root-user") || return 1
    _minio_root_password=$(_vault_kv_get_field "minio/credentials" "root-password") || return 1
  else
    [[ $? -eq 1 ]] || return 1
    _src_json=$(_shopping_cart_seed_source_data "minio/credentials") || return 1
    if [[ -n "${_src_json}" ]]; then
      _info "[acg-up] Copying minio/credentials from canonical source Vault"
      _vault_kv_put "${_src_json}" minio/credentials || return 1
      _minio_root_user=$(printf '%s' "${_src_json}" | jq -r '.["root-user"] // empty')
      _minio_root_password=$(printf '%s' "${_src_json}" | jq -r '.["root-password"] // empty')
    else
      _minio_root_user="minioadmin"
      _minio_root_password=$(openssl rand -base64 24 | tr -d '=+/') || return 1
      [ -n "${_minio_root_password}" ] || return 1
      _vault_kv_put "{\"root-user\":\"${_minio_root_user}\",\"root-password\":\"${_minio_root_password}\"}" minio/credentials || return 1
    fi
  fi
}

function _shopping_cart_seed_group_identity() {
  _shopping_cart_seed_group_ldap || return 1
  _shopping_cart_seed_group_keycloak_admin || return 1
  _shopping_cart_seed_group_keycloak_clients || return 1
}

function _shopping_cart_seed_group_ldap() {
  local _src_json=""
  if _vault_kv_exists "ldap/admin"; then
    _info "[acg-up] Reusing existing Vault secret ldap/admin"
    _ldap_admin_pass=$(_vault_kv_get_field "ldap/admin" "admin_password") || return 1
    _ldap_readonly_pass=$(_vault_kv_get_field "ldap/admin" "readonly_password") || return 1
  else
    [[ $? -eq 1 ]] || return 1
    _src_json=$(_shopping_cart_seed_source_data "ldap/admin") || return 1
    if [[ -n "${_src_json}" ]]; then
      _info "[acg-up] Copying ldap/admin from canonical source Vault"
      _vault_kv_put "${_src_json}" ldap/admin || return 1
      _ldap_admin_pass=$(printf '%s' "${_src_json}" | jq -r '.admin_password // empty')
      _ldap_readonly_pass=$(printf '%s' "${_src_json}" | jq -r '.readonly_password // empty')
    else
      _ldap_admin_pass=$(openssl rand -base64 24 | tr -d '=+/') || return 1
      [ -n "${_ldap_admin_pass}" ] || return 1
      _ldap_readonly_pass=$(openssl rand -base64 24 | tr -d '=+/') || return 1
      [ -n "${_ldap_readonly_pass}" ] || return 1
      _vault_kv_put "{\"admin_password\":\"${_ldap_admin_pass}\",\"readonly_password\":\"${_ldap_readonly_pass}\"}" ldap/admin || return 1
    fi
  fi
}

function _shopping_cart_seed_group_keycloak_admin() {
  local _src_json=""
  if _vault_kv_exists "keycloak/admin"; then
    _info "[acg-up] Reusing existing Vault secret keycloak/admin"
    _kc_admin_pass=$(_vault_kv_get_field "keycloak/admin" "admin_password") || return 1
    _kc_db_pass=$(_vault_kv_get_field "keycloak/admin" "db_password") || return 1
    if [[ -z "${_kc_admin_pass}" || -z "${_kc_db_pass}" ]]; then
      _acg_fail "[acg-up] Vault secret keycloak/admin is missing admin_password or db_password — restore the secret before continuing"
    fi
  else
    [[ $? -eq 1 ]] || return 1
    _src_json=$(_shopping_cart_seed_source_data "keycloak/admin") || return 1
    if [[ -n "${_src_json}" ]]; then
      _info "[acg-up] Copying keycloak/admin from canonical source Vault"
      _vault_kv_put "${_src_json}" keycloak/admin || return 1
      _kc_admin_pass=$(printf '%s' "${_src_json}" | jq -r '.admin_password // empty')
      _kc_db_pass=$(printf '%s' "${_src_json}" | jq -r '.db_password // empty')
      if [[ -z "${_kc_admin_pass}" || -z "${_kc_db_pass}" ]]; then
        _acg_fail "[acg-up] Vault secret keycloak/admin is missing admin_password or db_password — restore the secret before continuing"
      fi
    else
      _kc_admin_pass=$(openssl rand -base64 24 | tr -d '=+/') || return 1
      [ -n "${_kc_admin_pass}" ] || return 1
      _kc_db_pass=$(openssl rand -base64 24 | tr -d '=+/') || return 1
      [ -n "${_kc_db_pass}" ] || return 1
      _vault_kv_put "{\"admin_password\":\"${_kc_admin_pass}\",\"db_password\":\"${_kc_db_pass}\"}" keycloak/admin || return 1
    fi
  fi
}

function _shopping_cart_seed_group_keycloak_clients() {
  local _src_json=""
  if _vault_kv_exists "keycloak/clients"; then
    _info "[acg-up] Reusing existing Vault secret keycloak/clients"
    _argocd_client_secret=$(_vault_kv_get_field "keycloak/clients" "argocd_client_secret") || return 1
    _order_client_secret=$(_vault_kv_get_field "keycloak/clients" "order_service_client_secret") || return 1
    _product_client_secret=$(_vault_kv_get_field "keycloak/clients" "product_catalog_client_secret") || return 1
    _grafana_client_secret=$(_vault_kv_get_field "keycloak/clients" "grafana_client_secret") || return 1
  else
    [[ $? -eq 1 ]] || return 1
    _src_json=$(_shopping_cart_seed_source_data "keycloak/clients") || return 1
    if [[ -n "${_src_json}" ]]; then
      _info "[acg-up] Copying keycloak/clients from canonical source Vault"
      _vault_kv_put "${_src_json}" keycloak/clients || return 1
      _argocd_client_secret=$(printf '%s' "${_src_json}" | jq -r '.argocd_client_secret // empty')
      _order_client_secret=$(printf '%s' "${_src_json}" | jq -r '.order_service_client_secret // empty')
      _product_client_secret=$(printf '%s' "${_src_json}" | jq -r '.product_catalog_client_secret // empty')
      _grafana_client_secret=$(printf '%s' "${_src_json}" | jq -r '.grafana_client_secret // empty')
    else
      _argocd_client_secret=$(openssl rand -base64 24 | tr -d '=+/') || return 1
      [ -n "${_argocd_client_secret}" ] || return 1
      _order_client_secret=$(openssl rand -base64 24 | tr -d '=+/') || return 1
      [ -n "${_order_client_secret}" ] || return 1
      _product_client_secret=$(openssl rand -base64 24 | tr -d '=+/') || return 1
      [ -n "${_product_client_secret}" ] || return 1
      _grafana_client_secret=$(openssl rand -base64 24 | tr -d '=+/') || return 1
      [ -n "${_grafana_client_secret}" ] || return 1
      _vault_kv_put "{\"argocd_client_secret\":\"${_argocd_client_secret}\",\"order_service_client_secret\":\"${_order_client_secret}\",\"product_catalog_client_secret\":\"${_product_client_secret}\",\"grafana_client_secret\":\"${_grafana_client_secret}\"}" keycloak/clients || return 1
    fi
  fi

  if _vault_kv_exists "keycloak/e2e"; then
    _info "[acg-up] Reusing existing Vault secret keycloak/e2e"
    _e2e_kc_client_secret=$(_vault_kv_get_field "keycloak/e2e" "client_secret") || return 1
    _e2e_kc_user_password=$(_vault_kv_get_field "keycloak/e2e" "user_password") || return 1
  else
    [[ $? -eq 1 ]] || return 1
    _src_json=$(_shopping_cart_seed_source_data "keycloak/e2e") || return 1
    if [[ -n "${_src_json}" ]]; then
      _info "[acg-up] Copying keycloak/e2e from canonical source Vault"
      _vault_kv_put "${_src_json}" keycloak/e2e || return 1
      _e2e_kc_client_secret=$(printf '%s' "${_src_json}" | jq -r '.client_secret // empty')
      _e2e_kc_user_password=$(printf '%s' "${_src_json}" | jq -r '.user_password // empty')
    else
      _e2e_kc_client_secret=$(openssl rand -base64 36 | tr -d '=+/') || return 1
      [ -n "${_e2e_kc_client_secret}" ] || return 1
      _e2e_kc_user_password=$(openssl rand -base64 36 | tr -d '=+/') || return 1
      [ -n "${_e2e_kc_user_password}" ] || return 1
      _vault_kv_put "{\"client_secret\":\"${_e2e_kc_client_secret}\",\"user_password\":\"${_e2e_kc_user_password}\"}" keycloak/e2e || return 1
    fi
  fi
}
function shopping_cart_prepare_infra_bootstrap() {
  _info "[acg-up] Step 5/12 — Creating ghcr-pull-secret in all app namespaces..."
  shopping_cart_resolve_ghcr_pat
  shopping_cart_create_ghcr_pull_secret
  _info "[acg-up] Step 6/12 — Creating vault-bridge Endpoints + Service in secrets namespace..."
  shopping_cart_create_vault_bridge
}

function shopping_cart_prepare_cluster_secrets_and_seed() {
  local _had_xtrace=0 _rc=0
  [[ "$-" == *x* ]] && _had_xtrace=1
  set +x
  shopping_cart_prepare_cluster_secrets_and_seed_impl || _rc=$?
  [[ "$_had_xtrace" == 1 ]] && set -x
  return "$_rc"
}

function shopping_cart_prepare_cluster_secrets_and_seed_impl() {
  _info "[acg-up] Step 8/12 — Installing helm + ESO on remote cluster..."
  shopping_cart_install_helm_and_eso || return 1
  _info "[acg-up] Step 9/12 — Applying vault-token secret + ClusterSecretStore on remote cluster..."
  shopping_cart_apply_vault_token_and_cluster_secret_store || return 1
  shopping_cart_seed_sandbox_vault_kv || return 1
  shopping_cart_sync_vault_backed_secrets || return 1
}

function shopping_cart_reconcile_product_catalog() {
  _info "[acg-up] Step 11b/14 — Reconciling PostgreSQL products password with Vault and seeding catalog..."
  # Use _pg_pass_products directly — ESO refreshInterval is 24h so the synced secret may lag
  # behind the Vault write that happened earlier in this run
  printf "ALTER USER postgres PASSWORD '%s';\n" "${_pg_pass_products}" | kubectl exec -i -n shopping-cart-data --context ubuntu-k3s postgresql-products-0 -- \
    psql -U postgres -v ON_ERROR_STOP=1 >/dev/null 2>&1 \
    && _info "[acg-up] PostgreSQL products password reconciled with Vault" \
    || _info "[acg-up] WARN: could not reconcile PostgreSQL products password"

  kubectl annotate externalsecret product-catalog-secrets \
    -n shopping-cart-apps --context ubuntu-k3s \
    force-sync="$(date +%s)" --overwrite >/dev/null 2>&1 \
    && _info "[acg-up] ESO force-sync triggered for product-catalog-secrets" \
    || _info "[acg-up] WARN: could not trigger ESO force-sync for product-catalog-secrets"

  if kubectl get deployment product-catalog \
      -n shopping-cart-apps --context ubuntu-k3s >/dev/null 2>&1; then
    _pc_db_pw=$(kubectl exec -n shopping-cart-apps --context ubuntu-k3s \
      deploy/product-catalog -- sh -c 'echo $DB_PASSWORD' 2>/dev/null | tr -d '[:space:]') || _pc_db_pw=""
    if [[ -n "${_pc_db_pw}" && "${_pc_db_pw}" != "${_pg_pass_products}" ]]; then
      _info "[acg-up] product-catalog DB_PASSWORD mismatch — restarting to pick up ESO secret..."
      kubectl rollout restart deployment/product-catalog \
        -n shopping-cart-apps --context ubuntu-k3s >/dev/null \
        || _info "[acg-up] WARN: could not restart product-catalog"
      kubectl rollout status deployment/product-catalog \
        -n shopping-cart-apps --context ubuntu-k3s --timeout=120s 2>/dev/null \
        || _info "[acg-up] WARN: product-catalog rollout did not finish within 120s"
    fi
  else
    _info "[acg-up] product-catalog not yet deployed — skipping DB_PASSWORD mismatch check"
  fi

  _product_count=$(kubectl exec -n shopping-cart-data --context ubuntu-k3s postgresql-products-0 -- \
    psql -U postgres -d products -tAc "SELECT COUNT(*) FROM products;" 2>/dev/null | tr -d '[:space:]') \
    || _product_count=0
  if [[ "${_product_count:-0}" -eq 0 ]]; then
    _info "[acg-up] Product DB is empty — running seed job..."
    _pc_kustomize_dir="${REPO_ROOT}/../shopping-carts/shopping-cart-product-catalog"
    if [[ -d "${_pc_kustomize_dir}/k8s/base" ]]; then
      kubectl delete job product-catalog-seed \
        -n shopping-cart-apps --context ubuntu-k3s --ignore-not-found >/dev/null 2>&1
      kubectl kustomize "${_pc_kustomize_dir}/k8s/base" \
        | kubectl apply --context ubuntu-k3s \
            --selector app.kubernetes.io/component=seed -f - >/dev/null
      _seed_done=false
      for _seed_i in $(seq 1 30); do
        _seed_complete=$(kubectl get job product-catalog-seed \
          -n shopping-cart-apps --context ubuntu-k3s \
          -o jsonpath='{.status.conditions[?(@.type=="Complete")].status}' 2>/dev/null)
        _seed_failed=$(kubectl get job product-catalog-seed \
          -n shopping-cart-apps --context ubuntu-k3s \
          -o jsonpath='{.status.conditions[?(@.type=="Failed")].status}' 2>/dev/null)
        if [[ "${_seed_complete}" == "True" ]]; then
          _seed_done=true
          break
        fi
        if [[ "${_seed_failed}" == "True" ]]; then
          _info "[acg-up] WARN: product-catalog seed job failed — check: kubectl logs -n shopping-cart-apps --context ubuntu-k3s -l app.kubernetes.io/component=seed"
          break
        fi
        sleep 10
      done
      _final_count=$(kubectl exec -n shopping-cart-data --context ubuntu-k3s postgresql-products-0 -- \
        psql -U postgres -d products -tAc "SELECT COUNT(*) FROM products;" 2>/dev/null | tr -d '[:space:]') \
        || _final_count=0
      if [[ "${_seed_done}" == "true" ]]; then
        _info "[acg-up] Product catalog seeded: ${_final_count:-0} products"
      else
        _info "[acg-up] WARN: seed did not complete within 300s — ${_final_count:-0} products in DB"
      fi
    else
      _info "[acg-up] WARN: shopping-cart-product-catalog not found at ${_pc_kustomize_dir} — skipping seed"
    fi
  else
    _info "[acg-up] Product catalog already has ${_product_count} products — skipping seed"
  fi
}

function shopping_cart_reconcile_order_service() {
  _info "[acg-up] Step 11a/14 — Reconciling PostgreSQL orders password with Vault..."
  if [[ -z "${_pg_pass_orders:-}" ]]; then
    _info "[acg-up] WARN: _pg_pass_orders is empty — skipping order-service password reconciliation"
    return 0
  fi

  printf "ALTER USER postgres PASSWORD '%s';\n" "${_pg_pass_orders}" | kubectl exec -i -n shopping-cart-data --context ubuntu-k3s postgresql-orders-0 -- \
    psql -U postgres -v ON_ERROR_STOP=1 >/dev/null 2>&1 \
    && _info "[acg-up] PostgreSQL orders password reconciled with Vault" \
    || _info "[acg-up] WARN: could not reconcile PostgreSQL orders password"

  kubectl annotate externalsecret order-service-secrets \
    -n shopping-cart-apps --context ubuntu-k3s \
    force-sync="$(date +%s)" --overwrite >/dev/null 2>&1 \
    && _info "[acg-up] ESO force-sync triggered for order-service-secrets" \
    || _info "[acg-up] WARN: could not trigger ESO force-sync for order-service-secrets"

  if kubectl get deployment order-service \
      -n shopping-cart-apps --context ubuntu-k3s >/dev/null 2>&1; then
    _os_db_pw=$(kubectl exec -n shopping-cart-apps --context ubuntu-k3s \
      deploy/order-service -- sh -c 'echo $DB_PASSWORD' 2>/dev/null | tr -d '[:space:]') || _os_db_pw=""
    if [[ -n "${_os_db_pw}" && "${_os_db_pw}" != "${_pg_pass_orders}" ]]; then
      _info "[acg-up] order-service DB_PASSWORD mismatch — restarting to pick up ESO secret..."
      kubectl rollout restart deployment/order-service \
        -n shopping-cart-apps --context ubuntu-k3s >/dev/null \
        || _info "[acg-up] WARN: could not restart order-service"
      kubectl rollout status deployment/order-service \
        -n shopping-cart-apps --context ubuntu-k3s --timeout=120s 2>/dev/null \
        || _info "[acg-up] WARN: order-service rollout did not finish within 120s"
    fi
  else
    _info "[acg-up] order-service not yet deployed — skipping DB_PASSWORD mismatch check"
  fi
}

function register_shopping_cart_apps() {
  local repo_root
  if ! repo_root=$(git rev-parse --show-toplevel 2>/dev/null); then
    _err "[shopping_cart] Unable to determine repository root"
    return 1
  fi

  local argocd_dir
  argocd_dir="${repo_root}/../shopping-carts/shopping-cart-infra/argocd/applications"

  if [[ ! -d "$argocd_dir" ]]; then
    _err "[shopping_cart] shopping-cart-infra applications not found: ${argocd_dir}"
    _err "[shopping_cart] Clone shopping-cart-infra under ../shopping-carts/"
    return 1
  fi

  _info "[shopping_cart] Applying ArgoCD applications from ${argocd_dir}"
  _run_command -- kubectl apply -f "${argocd_dir}/"
}

function _ensure_k3sup() {
  if _command_exist k3sup; then
    return 0
  fi
  _info "[shopping_cart] k3sup not found — installing..."
  if _command_exist brew; then
    _run_command --soft -- brew install k3sup
    if _command_exist k3sup; then
      return 0
    fi
  fi
  if _is_debian_family && _command_exist curl; then
    local _k3sup_installer
    _k3sup_installer="$(mktemp)"
    # shellcheck disable=SC2064
    trap 'trap - RETURN; rm -f "'"${_k3sup_installer}"'" 2>/dev/null || true' RETURN
    if ! curl -fsSL -o "${_k3sup_installer}" https://get.k3sup.dev; then
      rm -f "${_k3sup_installer}"
      _err "[shopping_cart] Failed to download k3sup installer from https://get.k3sup.dev"
    fi
    _run_command --soft --prefer-sudo -- sh "${_k3sup_installer}"
    rm -f "${_k3sup_installer}"
    if _command_exist k3sup; then
      return 0
    fi
  fi
  _err "[shopping_cart] k3sup not found and automatic installation failed — install manually: brew install k3sup"
}

function _ubuntu_k3s_trust_host() {
  local host="$1" attempts=0 key
  [[ -z "${host}" ]] && return 0
  mkdir -p "${HOME}/.ssh"
  touch "${HOME}/.ssh/known_hosts"
  until key=$(ssh-keyscan -T 5 "${host}" 2>/dev/null) && [[ -n "${key}" ]]; do
    (( ++attempts ))
    if (( attempts >= 24 )); then
      _warn "[shopping_cart] ssh-keyscan ${host} not ready after 120s — k3sup may prompt"
      return 0
    fi
    sleep 5
  done
  ssh-keygen -R "${host}" >/dev/null 2>&1 || true
  printf '%s\n' "${key}" >> "${HOME}/.ssh/known_hosts"
  _info "[shopping_cart] Trusted host key for ${host}"
}

function _ubuntu_k3s_wait_ssh_ready() {
  local host="$1" ssh_user="$2" ssh_key="$3"
  local budget="${K3DM_SSH_READY_TIMEOUT:-180}" started="${SECONDS}" elapsed remaining classification
  local ssh_stderr ssh_stderr_lower
  if [[ ! "${budget}" =~ ^[1-9][0-9]*$ ]]; then
    _err "[shopping_cart] K3DM_SSH_READY_TIMEOUT must be a positive integer"
    return 1
  fi
  while :; do
    elapsed=$(_ubuntu_k3s_elapsed_seconds "${started}")
    if (( elapsed >= budget )); then
      _err "[shopping_cart] SSH readiness failed for ${ssh_user}@${host} after ${elapsed}s (budget ${budget}s): ${classification:-no SSH probe completed}; not starting k3sup"
      return 1
    fi
    remaining=$((budget - elapsed))
    if ssh_stderr=$(ssh -i "${ssh_key}" -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null \
      -o BatchMode=yes -o "ConnectTimeout=${remaining}" "${ssh_user}@${host}" true 2>&1 >/dev/null); then
      return 0
    fi
    elapsed=$(_ubuntu_k3s_elapsed_seconds "${started}")
    classification="other SSH failure"
    ssh_stderr_lower=$(printf '%s' "${ssh_stderr}" | tr '[:upper:]' '[:lower:]')
    case "${ssh_stderr_lower}" in
      *"connection refused"*) classification="connection refused" ;;
      *"connection timed out"*|*"operation timed out"*|*"connect timeout"*) classification="connection timed out" ;;
      *"permission denied"*|*"authentication failed"*|*"no more authentication methods"*) classification="authentication rejected" ;;
      *"could not resolve hostname"*|*"name or service not known"*|*"temporary failure in name resolution"*) classification="hostname resolution failed" ;;
    esac
    if [[ "${classification}" == "hostname resolution failed" ]]; then
      _err "[shopping_cart] SSH readiness failed for ${ssh_user}@${host} after ${elapsed}s (budget ${budget}s): ${classification}; not starting k3sup"
      return 1
    fi
    if (( elapsed >= budget )); then
      _err "[shopping_cart] SSH readiness failed for ${ssh_user}@${host} after ${elapsed}s (budget ${budget}s): ${classification}; not starting k3sup"
      return 1
    fi
    remaining=$((budget - elapsed))
    if (( remaining > 10 )); then
      remaining=10
    fi
    _ubuntu_k3s_wait_sleep "${remaining}"
  done
}

function _ubuntu_k3s_elapsed_seconds() {
  printf '%s' "$((SECONDS - $1))"
}

function _ubuntu_k3s_wait_sleep() {
  sleep "$1"
}

function _k3sup_join_agent() {
  local agent_host="$1" server_ip="$2"
  local ssh_user="${UBUNTU_K3S_SSH_USER:-ubuntu}"
  local ssh_key="${UBUNTU_K3S_SSH_KEY:-${HOME}/.ssh/k3d-manager-key.pem}"
  local agent_ip
  command -v python3 >/dev/null 2>&1 && agent_ip="$(_ssh_fragment_hostname "${agent_host}")"
  : "${agent_ip:=${agent_host}}"
  _info "[shopping_cart] Joining agent ${agent_host} (${agent_ip}) to server ${server_ip}..."
  _ubuntu_k3s_trust_host "${agent_ip}"
  local _agent_extra_args="${K3S_KUBELET_RESERVED_ARGS:-}"
  [[ -n "${_agent_extra_args}" ]] || _agent_extra_args='--kubelet-arg=system-reserved=memory=256Mi --kubelet-arg=kube-reserved=memory=256Mi'
  _run_command -- k3sup join \
    --ip "${agent_ip}" \
    --server-ip "${server_ip}" \
    --user "${ssh_user}" \
    --ssh-key "${ssh_key}" \
    --k3s-version "${K3S_VERSION:-v1.32.0+k3s1}" \
    --k3s-extra-args "${_agent_extra_args}"
  _info "[shopping_cart] Agent ${agent_host} joined."
}

function _k3s_agent_address() {
  local agent_host="$1"
  local agent_ip=""
  command -v python3 >/dev/null 2>&1 && agent_ip="$(_ssh_fragment_hostname "${agent_host}")"
  printf '%s\n' "${agent_ip:-${agent_host}}"
}

# Resolve an agent's primary private IPv4 over SSH (k3s registers nodes by this
# address, not the ssh alias or public HostName). Empty on unreachable host.
function _k3s_agent_private_ip() {
  local agent_host="$1" agent_ip="$2"
  local ssh_user="${UBUNTU_K3S_SSH_USER:-ubuntu}"
  local ssh_key="${UBUNTU_K3S_SSH_KEY:-${HOME}/.ssh/k3d-manager-key.pem}"
  local target="${agent_ip:-${agent_host}}" priv_ip
  priv_ip=$(_run_command --soft --quiet -- ssh -i "${ssh_key}" \
    -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null \
    -o ConnectTimeout=5 -o BatchMode=yes "${ssh_user}@${target}" \
    'ip -4 route get 1.1.1.1 2>/dev/null | sed -n "s/.*src \([0-9.][0-9.]*\).*/\1/p" | head -n1' \
    2>/dev/null) || true
  printf '%s\n' "${priv_ip}"
}

# Ready iff a node's STATUS is exactly Ready AND its INTERNAL-IP (column 6 of
# `-o wide`) equals the agent's private IP — exact field match, no substring
# aliasing (ip-10-0-1-1 vs -17/-168).
function _k3s_agent_is_ready() {
  local local_kubeconfig="$1" agent_priv_ip="$2"
  [[ -n "${agent_priv_ip}" ]] || return 1
  local _nodes _name _status _roles _age _version _internal_ip
  _nodes=$(KUBECONFIG="${local_kubeconfig}" kubectl get nodes --no-headers -o wide 2>/dev/null || true)
  while IFS= read -r _node; do
    [[ -z "${_node}" ]] && continue
    read -r _name _status _roles _age _version _internal_ip _ <<< "${_node}"
    [[ "${_status}" == "Ready" && "${_internal_ip}" == "${agent_priv_ip}" ]] && return 0
  done <<< "${_nodes}"
  return 1
}

function _k3s_wait_agent_ready() {
  local local_kubeconfig="$1" agent_host="$2" agent_priv_ip="$3"
  local _attempt=0
  while ! _k3s_agent_is_ready "${local_kubeconfig}" "${agent_priv_ip}"; do
    _attempt=$((_attempt + 1))
    if (( _attempt >= 30 )); then
      _err "[shopping_cart] Agent ${agent_host} did not become Ready after 150s"
      return 1
    fi
    sleep 5
  done
  _info "[shopping_cart] Agent ${agent_host} is Ready."
}

function _k3sup_join_agent_worker() {
  local agent_host="$1" server_ip="$2" local_kubeconfig="$3" failure_file="$4"
  local agent_ip agent_priv_ip
  agent_ip=$(_k3s_agent_address "${agent_host}")
  agent_priv_ip=$(_k3s_agent_private_ip "${agent_host}" "${agent_ip}")
  if _k3s_agent_is_ready "${local_kubeconfig}" "${agent_priv_ip}"; then
    _info "[shopping_cart] Agent ${agent_host} already Ready — skipping join"
    return 0
  fi
  if ! _k3sup_join_agent "${agent_host}" "${server_ip}"; then
    printf '%s\n' "${agent_host}" >> "${failure_file}"
    return 1
  fi
  [[ -n "${agent_priv_ip}" ]] || agent_priv_ip=$(_k3s_agent_private_ip "${agent_host}" "${agent_ip}")
  if ! _k3s_wait_agent_ready "${local_kubeconfig}" "${agent_host}" "${agent_priv_ip}"; then
    printf '%s\n' "${agent_host}" >> "${failure_file}"
    return 1
  fi
}

function _k3sup_join_agents_parallel() {
  local hosts_csv="$1" server_ip="$2" local_kubeconfig="$3"
  if [[ -z "${local_kubeconfig}" ]]; then
    _err "[shopping-cart] _k3sup_join_agents_parallel requires a kubeconfig path"
    return 1
  fi
  local failure_file="${local_kubeconfig}.join-failures.$$"
  local -a _join_pids=() _agent_hosts
  local _agent_host _join_pid _join_rc=0
  : > "${failure_file}"
  IFS=',' read -ra _agent_hosts <<< "${hosts_csv}"
  for _agent_host in "${_agent_hosts[@]}"; do
    _k3sup_join_agent_worker "${_agent_host}" "${server_ip}" "${local_kubeconfig}" "${failure_file}" &
    _join_pids+=("$!")
  done
  for _join_pid in "${_join_pids[@]}"; do
    wait "${_join_pid}" || _join_rc=1
  done
  if [[ -s "${failure_file}" ]]; then
    _err "[shopping_cart] Agent join/readiness failures: $(tr '\n' ' ' < "${failure_file}")"
    rm -f "${failure_file}"
    return 1
  fi
  rm -f "${failure_file}"
  return "${_join_rc}"
}

function _setup_vault_bridge() {
  local ssh_host="${1}"
  local ssh_key="${2}"
  _info "[shopping_cart] Installing socat and vault-bridge systemd unit on ${ssh_host}..."
  # SC2087: single-quoted heredoc intentionally prevents local expansion
  # shellcheck disable=SC2087
_run_command -- ssh -i "${ssh_key}" -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null "${ssh_host}" bash <<'REMOTE'
set -euo pipefail
SUDO="sudo"
if ! command -v socat >/dev/null 2>&1; then
  $SUDO apt-get update -qq
  $SUDO apt-get install -y socat
fi
$SUDO tee /etc/systemd/system/vault-bridge.service >/dev/null <<'UNIT'
[Unit]
Description=Vault reverse tunnel bridge (socat)
After=network.target

[Service]
ExecStart=/usr/bin/socat TCP-LISTEN:8201,fork,bind=0.0.0.0 TCP:localhost:8200
Restart=always
RestartSec=5

[Install]
WantedBy=multi-user.target
UNIT
$SUDO systemctl daemon-reload
$SUDO systemctl enable vault-bridge
$SUDO systemctl restart vault-bridge
REMOTE
  _info "[shopping_cart] vault-bridge active on ${ssh_host}:8201"
}

_AMBIENT_CILIUM_VERSION="${AMBIENT_CILIUM_VERSION:-1.16.5}"
_AMBIENT_POD_CIDR="${AMBIENT_POD_CIDR:-10.42.0.0/16}"
_AMBIENT_ISTIO_VERSION="${AMBIENT_ISTIO_VERSION:-1.24.2}"

function _ambient_install_cilium() {
  local ssh_user="$1" external_ip="$2" ssh_key="$3"
  local -a ssh_cmd
  local remote_kubeconfig="/home/${ssh_user}/.kube/k3s.yaml"
  ssh_cmd=(ssh -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -i "${ssh_key}" "${ssh_user}@${external_ip}")

  # Idempotent — skip if already installed
  if "${ssh_cmd[@]}" "KUBECONFIG=${remote_kubeconfig} helm status cilium -n kube-system >/dev/null 2>&1" 2>/dev/null; then
    _info "[shopping_cart] Cilium already installed — skipping"
    return 0
  fi

  _info "[shopping_cart] Installing Cilium ${_AMBIENT_CILIUM_VERSION} (CNI for Istio ambient)..."
  # shellcheck disable=SC2029
  "${ssh_cmd[@]}" "
    if ! command -v helm >/dev/null 2>&1; then
      curl -fsSL https://raw.githubusercontent.com/helm/helm/v3.17.3/scripts/get-helm-3 | DESIRED_VERSION=v3.17.3 bash >/dev/null
    fi
    KUBECONFIG=${remote_kubeconfig} helm repo add cilium https://helm.cilium.io/ >/dev/null 2>&1 || true
    KUBECONFIG=${remote_kubeconfig} helm repo update >/dev/null 2>&1
    KUBECONFIG=${remote_kubeconfig} helm upgrade --install cilium cilium/cilium \
      --version '${_AMBIENT_CILIUM_VERSION}' \
      --namespace kube-system \
      --set operator.replicas=1 \
      --set cni.exclusive=false \
      --set kubeProxyReplacement=true \
      --set ipam.operator.clusterPoolIPv4PodCIDRList='{${_AMBIENT_POD_CIDR}}' \
      --set k8sServiceHost='${external_ip}' \
      --set k8sServicePort=6443
  "
  local attempts=0
  until "${ssh_cmd[@]}" "KUBECONFIG=${remote_kubeconfig} kubectl -n kube-system rollout status daemonset/cilium --timeout=10s >/dev/null 2>&1" 2>/dev/null; do
    attempts=$(( attempts + 1 ))
    if (( attempts >= 18 )); then
      _err "[shopping_cart] Cilium DaemonSet not ready after 3 min"
      return 1
    fi
    sleep 10
  done
  _info "[shopping_cart] Cilium ready"
}

function deploy_app_cluster() {
  if [[ "${1:-}" == "-h" || "${1:-}" == "--help" ]]; then
    cat <<'HELP'
Usage: deploy_app_cluster [--confirm]

Install k3s on the remote EC2 app cluster via k3sup, then merge its kubeconfig
into ~/.kube/config as the ubuntu-k3s context.

Does NOT register the cluster with ArgoCD — that requires a bearer token:
  ssh ubuntu kubectl create token argocd-manager -n kube-system --duration=8760h
Then run: ./scripts/k3d-manager register_app_cluster

Config (override via env or scripts/etc/k3s/vars.sh):
  UBUNTU_K3S_SSH_HOST          SSH host alias (default: ubuntu)
  UBUNTU_K3S_SSH_USER          SSH user       (default: ubuntu)
  UBUNTU_K3S_EXTERNAL_IP       Node IP        (default: SSH config HostName, then UBUNTU_K3S_SSH_HOST)
  UBUNTU_K3S_SSH_KEY           SSH key path   (default: ~/.ssh/k3d-manager-key.pem)
  UBUNTU_K3S_LOCAL_KUBECONFIG  Local kubeconfig path (default: ~/.kube/k3s-ubuntu.yaml)
HELP
    return 0
  fi

  if [[ "${1:-}" != "--confirm" && "${K3DM_DEPLOY_CONFIRMED:-0}" != "1" ]]; then
    _err "[shopping_cart] deploy_app_cluster requires --confirm to prevent accidental runs"
    return 1
  fi

  local local_kubeconfig="${UBUNTU_K3S_LOCAL_KUBECONFIG:-${HOME}/.kube/k3s-ubuntu.yaml}"

  [[ "${K3S_AWS_SSM_ENABLED:-false}" == "true" ]] && {
    _ssm_bootstrap_k3s "${local_kubeconfig}" || return 1
    return 0
  }

  local ssh_host="${UBUNTU_K3S_SSH_HOST:-ubuntu}"
  local ssh_user="${UBUNTU_K3S_SSH_USER:-ubuntu}"
  local external_ip="${UBUNTU_K3S_EXTERNAL_IP:-}"
  [[ -z "${external_ip}" ]] && command -v python3 >/dev/null 2>&1 && \
    external_ip="$(_ssh_fragment_hostname "${ssh_host}")"
  : "${external_ip:=${ssh_host}}"
  local ssh_key="${UBUNTU_K3S_SSH_KEY:-${HOME}/.ssh/k3d-manager-key.pem}"
  local kube_context="ubuntu-k3s"
  local kubeconfig_dir="${local_kubeconfig%/*}"

  local _server_ready=0
  if KUBECONFIG="${local_kubeconfig}" kubectl get nodes --no-headers 2>/dev/null | grep " Ready" >/dev/null; then
    _server_ready=1
    _info "[shopping_cart] k3s server already Ready — skipping server install"
  fi

  if (( _server_ready == 0 )); then
    _ensure_k3sup

    [[ -f "${ssh_key}" ]] || {
      _err "[shopping_cart] SSH key not found: ${ssh_key}"
      return 1
    }

    mkdir -p "${kubeconfig_dir}" "${HOME}/.kube"

  _info "[shopping_cart] Installing k3s on ${ssh_user}@${external_ip} via k3sup..."
  _ubuntu_k3s_trust_host "${external_ip}"
  _ubuntu_k3s_wait_ssh_ready "${external_ip}" "${ssh_user}" "${ssh_key}" || return 1
  local _k3s_extra_args='--disable traefik --disable servicelb'
  local _kubelet_reserved="${K3S_KUBELET_RESERVED_ARGS:-}"
  [[ -n "${_kubelet_reserved}" ]] || _kubelet_reserved='--kubelet-arg=system-reserved=memory=256Mi --kubelet-arg=kube-reserved=memory=256Mi'
  _k3s_extra_args="${_k3s_extra_args} ${_kubelet_reserved}"
  if [[ "${K3S_AMBIENT_MESH:-false}" == "true" ]]; then
    _k3s_extra_args="${_k3s_extra_args} --flannel-backend=none --disable-network-policy"
    _info "[shopping_cart] K3S_AMBIENT_MESH=true — flannel disabled; Cilium will be installed as CNI"
  fi
  _run_command -- k3sup install \
    --ip "${external_ip}" \
    --user "${ssh_user}" \
    --ssh-key "${ssh_key}" \
    --local-path "${local_kubeconfig}" \
    --context "${kube_context}" \
    --k3s-version "${K3S_VERSION:-v1.32.0+k3s1}" \
    --k3s-extra-args "${_k3s_extra_args}"

  # Copy system kubeconfig to user home so add_ubuntu_k3s_cluster can read it without sudo
  # SC2087: single-quoted heredoc intentionally prevents local expansion
  # shellcheck disable=SC2087
  _run_command -- ssh -i "${ssh_key}" -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null \
    -o ConnectTimeout=10 -o ServerAliveInterval=15 -o ServerAliveCountMax=4 "${ssh_user}@${external_ip}" bash <<'REMOTE'
SUDO="sudo"
mkdir -p "${HOME}/.kube"
$SUDO cp /etc/rancher/k3s/k3s.yaml "${HOME}/.kube/k3s.yaml"
$SUDO chown "$(id -u)":"$(id -g)" "${HOME}/.kube/k3s.yaml"
chmod 600 "${HOME}/.kube/k3s.yaml"
REMOTE

  [[ "${K3S_AMBIENT_MESH:-false}" != "true" ]] || \
    _ambient_install_cilium "${ssh_user}" "${external_ip}" "${ssh_key}" || return 1

  _info "[shopping_cart] Waiting for node to be Ready..."
  local attempts=0
  until KUBECONFIG="${local_kubeconfig}" kubectl get nodes 2>/dev/null | grep " Ready" >/dev/null; do
    (( attempts++ ))
    if (( attempts >= 30 )); then
      _err "[shopping_cart] Node did not become Ready after 150s"
      return 1
    fi
    sleep 5
  done
    _info "[shopping_cart] Node Ready."
  fi

  _info "[shopping_cart] Merging ubuntu-k3s context into ~/.kube/config"
  local tmp_kube tmp_merged
  tmp_kube="${HOME}/.kube/ubuntu-k3s.tmp"
  tmp_merged="${HOME}/.kube/config.tmp"
  if kubectl config get-contexts "${kube_context}" >/dev/null 2>&1; then
    kubectl config delete-context "${kube_context}" >/dev/null 2>&1 || true
    _info "[shopping_cart] Removed stale ${kube_context} context"
  fi
  cp "${local_kubeconfig}" "${tmp_kube}"
  chmod 600 "${tmp_kube}"
  KUBECONFIG="${tmp_kube}:${HOME}/.kube/config" kubectl config view --flatten > "${tmp_merged}"
  mv "${tmp_merged}" "${HOME}/.kube/config"
  chmod 600 "${HOME}/.kube/config"
  rm -f "${tmp_kube}"
  _info "[shopping_cart] ${kube_context} context merged into ~/.kube/config"

  if [[ -n "${UBUNTU_K3S_AGENT_HOSTS:-}" ]]; then
    _info "[shopping_cart] Joining agent nodes in parallel..."
    _k3sup_join_agents_parallel "${UBUNTU_K3S_AGENT_HOSTS}" "${external_ip}" "${local_kubeconfig}" || return 1
    _info "[shopping_cart] All agent nodes joined and Ready."
  fi

  _setup_vault_bridge "${ssh_host}" "${ssh_key}" || return 1

  _info "[shopping_cart] k3s install complete."
  _info ""
  _info "Next steps:"
  _info "  1. Get a bearer token:"
  _info "       ssh ${ssh_host} kubectl create token argocd-manager -n kube-system --duration=8760h"
  _info "  2. Register with ArgoCD:"
  _info "       ARGOCD_APP_CLUSTER_TOKEN=<token> ./scripts/k3d-manager register_app_cluster"
}

function _ssm_join_agent_worker() {
  local agent_alias="$1" server_ip="$2" k3s_token="$3" local_kubeconfig="$4" failure_file="$5"
  if _k3s_agent_is_ready "${local_kubeconfig}" "${agent_alias}" "${agent_alias}"; then
    _info "[shopping_cart] Agent ${agent_alias} already Ready — skipping SSM join"
    return 0
  fi
  local agent_id
  if ! agent_id=$(_ssm_get_instance_id "${agent_alias}"); then
    printf '%s\n' "${agent_alias}" >> "${failure_file}"
    return 1
  fi
  if ! ssm_wait "${agent_id}"; then
    printf '%s\n' "${agent_alias}" >> "${failure_file}"
    return 1
  fi
  _info "[shopping_cart] Joining agent ${agent_alias} to server ${server_ip} via SSM..."
  if ! ssm_exec "${agent_id}" \
      "curl -sfL https://get.k3s.io | K3S_URL=https://${server_ip}:6443 K3S_TOKEN=${k3s_token} sh -"; then
    printf '%s\n' "${agent_alias}" >> "${failure_file}"
    return 1
  fi
  if ! _k3s_wait_agent_ready "${local_kubeconfig}" "${agent_alias}" "${agent_alias}"; then
    printf '%s\n' "${agent_alias}" >> "${failure_file}"
    return 1
  fi
}

function _ssm_join_agents_parallel() {
  local hosts_csv="$1" server_ip="$2" k3s_token="$3" local_kubeconfig="$4"
  local failure_file="${local_kubeconfig}.ssm-join-failures.$$"
  local -a _join_pids=() _agent_hosts
  local _agent_host _join_pid _join_rc=0
  : > "${failure_file}"
  IFS=',' read -ra _agent_hosts <<< "${hosts_csv}"
  for _agent_host in "${_agent_hosts[@]}"; do
    _ssm_join_agent_worker "${_agent_host}" "${server_ip}" "${k3s_token}" \
      "${local_kubeconfig}" "${failure_file}" &
    _join_pids+=("$!")
  done
  for _join_pid in "${_join_pids[@]}"; do
    wait "${_join_pid}" || _join_rc=1
  done
  if [[ -s "${failure_file}" ]]; then
    _err "[shopping_cart] SSM agent join/readiness failures: $(tr '\n' ' ' < "${failure_file}")"
    rm -f "${failure_file}"
    return 1
  fi
  rm -f "${failure_file}"
  return "${_join_rc}"
}

function _ssm_bootstrap_k3s() {
  local local_kubeconfig="$1"
  local server_alias="${UBUNTU_K3S_SSH_HOST:-ubuntu}"
  local kube_context="ubuntu-k3s"

  local server_id
  server_id=$(_ssm_get_instance_id "${server_alias}") || return 1
  ssm_wait "${server_id}" || return 1

  _info "[shopping_cart] Installing k3s server on ${server_alias} via SSM..."
  local _k3s_exec='--disable traefik --disable servicelb'
  if [[ "${K3S_AMBIENT_MESH:-false}" == "true" ]]; then
    _err "[shopping_cart] K3S_AMBIENT_MESH=true with K3S_AWS_SSM_ENABLED=true is unsupported in this release — ambient requires Cilium before the SSM node-Ready wait"
    return 1
  fi
  ssm_exec "${server_id}" \
    "curl -sfL https://get.k3s.io | INSTALL_K3S_EXEC='${_k3s_exec}' sh -" \
    || return 1

  _info "[shopping_cart] Waiting for k3s node to be Ready..."
  local attempts=0
  until ssm_exec "${server_id}" \
      "kubectl get nodes --no-headers 2>/dev/null | grep ' Ready'" >/dev/null 2>/dev/null; do
    (( attempts++ ))
    if (( attempts >= 30 )); then
      _err "[shopping_cart] k3s node did not become Ready after 150s"
      return 1
    fi
    sleep 5
  done
  _info "[shopping_cart] Node Ready."

  local kubeconfig_content server_ip
  kubeconfig_content=$(ssm_exec "${server_id}" "cat /etc/rancher/k3s/k3s.yaml") || return 1
  server_ip=$(aws ec2 describe-instances \
    --instance-ids "${server_id}" \
    --query "Reservations[0].Instances[0].PublicIpAddress" \
    --output text) || return 1

  mkdir -p "$(dirname "${local_kubeconfig}")"
  printf '%s\n' "${kubeconfig_content}" \
    | sed -e 's|https://localhost:|https://127.0.0.1:|g' > "${local_kubeconfig}"
  chmod 600 "${local_kubeconfig}"
  KUBECONFIG="${local_kubeconfig}" kubectl config rename-context default \
    "${kube_context}" 2>/dev/null || true

  local k3s_token
  k3s_token=$(ssm_exec "${server_id}" \
    "cat /var/lib/rancher/k3s/server/node-token") || return 1

  if [[ -n "${UBUNTU_K3S_AGENT_HOSTS:-}" ]]; then
    _info "[shopping_cart] Joining agent nodes in parallel via SSM..."
    _ssm_join_agents_parallel "${UBUNTU_K3S_AGENT_HOSTS}" "${server_ip}" "${k3s_token}" \
      "${local_kubeconfig}" || return 1
  fi

  local tmp_kube tmp_merged
  tmp_kube="${HOME}/.kube/ubuntu-k3s.tmp"
  tmp_merged="${HOME}/.kube/config.tmp"
  mkdir -p "${HOME}/.kube"
  if kubectl config get-contexts "${kube_context}" >/dev/null 2>&1; then
    kubectl config delete-context "${kube_context}" >/dev/null 2>&1 || true
    _info "[shopping_cart] Removed stale ${kube_context} context"
  fi
  cp "${local_kubeconfig}" "${tmp_kube}"
  chmod 600 "${tmp_kube}"
  KUBECONFIG="${tmp_kube}:${HOME}/.kube/config" kubectl config view --flatten > "${tmp_merged}"
  mv "${tmp_merged}" "${HOME}/.kube/config"
  chmod 600 "${HOME}/.kube/config"
  rm -f "${tmp_kube}"
  _info "[shopping_cart] ${kube_context} context merged into ~/.kube/config"

  _info "[shopping_cart] k3s install complete (SSM mode)."
  _info "[shopping_cart] Note: Vault reverse bridge not available in SSM mode."
}

_SHOPPING_CART_CRED_STORES=(
  "postgres-orders|postgres|shopping-cart-data/postgres-orders-admin|postgresql-orders-0|shopping-cart-apps/order-service"
  "postgres-products|postgres|shopping-cart-data/postgres-products-admin|postgresql-products-0|shopping-cart-apps/product-catalog"
  "postgres-payment|postgres|shopping-cart-data/postgres-payment-admin|postgresql-payment-0|shopping-cart-payment/payment-service"
  "rabbitmq|rabbitmq|shopping-cart-data/rabbitmq-credentials|rabbitmq-0|shopping-cart-apps/order-service shopping-cart-apps/product-catalog shopping-cart-payment/payment-service"
  "redis-cart|redis|shopping-cart-data/redis-cart-secret|redis-cart-0|shopping-cart-apps/basket-service"
  "redis-orders-cache|redis|shopping-cart-data/redis-orders-cache-secret|redis-orders-cache-0|"
)

function _shopping_cart_cred_secret_b64() {
  local ctx="$1" sref="$2" key="$3"
  kubectl --context "$ctx" -n "${sref%%/*}" get secret "${sref#*/}" -o "jsonpath={.data.${key}}"
}

function _shopping_cart_cred_check() {
  local ctx="$1" kind="$2" sref="$3" pod="$4" user
  case "$kind" in
    postgres)
      # shellcheck disable=SC2016
      _shopping_cart_cred_secret_b64 "$ctx" "$sref" password \
        | kubectl --context "$ctx" -n shopping-cart-data exec -i "$pod" -- \
            sh -c 'p=$(base64 -d); PGPASSWORD="$p" psql -h "$(hostname -i)" -U postgres -tAc "select 1" >/dev/null 2>&1'
      ;;
    rabbitmq)
      user=$(_shopping_cart_cred_secret_b64 "$ctx" "$sref" username | base64 -d)
      # shellcheck disable=SC2016
      _shopping_cart_cred_secret_b64 "$ctx" "$sref" password \
        | kubectl --context "$ctx" -n shopping-cart-data exec -i "$pod" -c rabbitmq -- \
            sh -c 'p=$(base64 -d); rabbitmqctl -q authenticate_user "$1" "$p" >/dev/null 2>&1' sh "$user"
      ;;
    redis)
      # shellcheck disable=SC2016
      _shopping_cart_cred_secret_b64 "$ctx" "$sref" password \
        | kubectl --context "$ctx" -n shopping-cart-data exec -i "$pod" -- \
            sh -c 'REDISCLI_AUTH="$(base64 -d)" redis-cli --no-auth-warning ping 2>/dev/null | grep -x PONG >/dev/null'
      ;;
  esac
}

function _shopping_cart_cred_apply() {
  local ctx="$1" kind="$2" sref="$3" pod="$4" user
  case "$kind" in
    postgres)
      # shellcheck disable=SC2016
      _shopping_cart_cred_secret_b64 "$ctx" "$sref" password \
        | kubectl --context "$ctx" -n shopping-cart-data exec -i "$pod" -- \
            sh -c 'p=$(base64 -d); printf "%s\n" "ALTER USER postgres PASSWORD :'\''pw'\'';" | psql -U postgres -q -v ON_ERROR_STOP=1 -v pw="$p" >/dev/null'
      ;;
    rabbitmq)
      user=$(_shopping_cart_cred_secret_b64 "$ctx" "$sref" username | base64 -d)
      # shellcheck disable=SC2016
      _shopping_cart_cred_secret_b64 "$ctx" "$sref" password \
        | kubectl --context "$ctx" -n shopping-cart-data exec -i "$pod" -c rabbitmq -- \
            sh -c 'p=$(base64 -d); rabbitmqctl -q change_password "$1" "$p" >/dev/null' sh "$user"
      ;;
    redis)
      kubectl --context "$ctx" -n shopping-cart-data rollout restart "statefulset/${pod%-0}" >/dev/null \
        && kubectl --context "$ctx" -n shopping-cart-data rollout status "statefulset/${pod%-0}" --timeout=180s >/dev/null
      ;;
  esac
}

function shopping_cart_credential_drift() {
  local ctx="" apply=0 entry name kind sref pod consumers c drift=0 failed=0
  local -a restart=()
  while [[ $# -gt 0 ]]; do
    case "$1" in
      --context) ctx="${2:-}"; shift 2 ;;
      --apply) apply=1; shift ;;
      -h|--help)
        echo "Usage: shopping_cart_credential_drift --context <kube-context> [--apply]"
        echo "Checks each shopping-cart DB/broker/cache password against the Secret its apps read."
        echo "--apply resets drifted stores to the Secret value and restarts their consumers."
        return 0 ;;
      *) _err "[cred-drift] unknown argument: $1"; return 2 ;;
    esac
  done
  [[ -n "$ctx" ]] || { _err "[cred-drift] --context is required"; return 2; }

  for entry in "${_SHOPPING_CART_CRED_STORES[@]}"; do
    IFS='|' read -r name kind sref pod consumers <<<"$entry"
    if ! kubectl --context "$ctx" -n shopping-cart-data get pod "$pod" >/dev/null 2>&1; then
      _info "[cred-drift] ${name}: SKIP (pod ${pod} not found)"
      continue
    fi
    if _shopping_cart_cred_check "$ctx" "$kind" "$sref" "$pod"; then
      _info "[cred-drift] ${name}: MATCH"
      continue
    fi
    drift=1
    if [[ "$apply" -eq 0 ]]; then
      _info "[cred-drift] ${name}: DRIFT (consumers to restart on --apply: ${consumers:-none})"
      continue
    fi
    if _shopping_cart_cred_apply "$ctx" "$kind" "$sref" "$pod" \
        && _shopping_cart_cred_check "$ctx" "$kind" "$sref" "$pod"; then
      _info "[cred-drift] ${name}: FIXED"
      for c in $consumers; do
        [[ " ${restart[*]} " == *" ${c} "* ]] || restart+=("$c")
      done
    else
      _err "[cred-drift] ${name}: FAILED to reconcile"
      failed=1
    fi
  done

  for c in "${restart[@]}"; do
    _info "[cred-drift] restarting ${c}"
    # shellcheck disable=SC2015
    kubectl --context "$ctx" -n "${c%%/*}" rollout restart "deployment/${c#*/}" >/dev/null \
      && kubectl --context "$ctx" -n "${c%%/*}" rollout status "deployment/${c#*/}" --timeout=300s >/dev/null \
      || { _err "[cred-drift] ${c} did not become ready"; failed=1; }
  done

  [[ "$failed" -eq 0 ]] || return 1
  if [[ "$apply" -eq 0 && "$drift" -eq 1 ]]; then
    return 1
  fi
  return 0
}
