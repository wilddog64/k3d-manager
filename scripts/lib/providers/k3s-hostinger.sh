#!/usr/bin/env bash
# scripts/lib/providers/k3s-hostinger.sh
# Single-node k3s app cluster on a pre-existing, permanent Hostinger VPS (SSH target).
# The VPS is provisioned out-of-band (Hostinger panel); this provider never creates or
# deletes the VM — it only installs/uninstalls k3s over SSH and registers the context.

# _acg_provider_state_dir resolves the provider-scoped TLS paths below; source it
# here rather than relying on the dispatcher having loaded it first.
# shellcheck source=/dev/null
source "${SCRIPT_DIR}/lib/provider.sh"
# shellcheck source=/dev/null
source "${SCRIPT_DIR}/plugins/shopping_cart.sh"
# shellcheck source=/dev/null
source "${SCRIPT_DIR}/etc/hostinger/vars.sh"
# shellcheck source=/dev/null
source "${SCRIPT_DIR}/lib/hub_host_ip.sh"

_ACG_STATE_DIR="${_ACG_STATE_DIR:-${HOME}/.local/share/k3d-manager}"
_HOSTINGER_SSH_USER="${HOSTINGER_SSH_USER:-ubuntu}"
_HOSTINGER_SSH_KEY="${HOSTINGER_SSH_KEY:-${HOME}/.ssh/hostinger}"
_HOSTINGER_KUBE_CONTEXT="ubuntu-hostinger"
_HOSTINGER_KUBECONFIG="${HOME}/.kube/hostinger.config"

function _hostinger_load_argocd_plugin() {
  if declare -f register_app_cluster >/dev/null 2>&1 && declare -f _argocd_hub_kubectl_cmd >/dev/null 2>&1; then
    return 0
  fi

  local argocd_plugin="${SCRIPT_DIR}/plugins/argocd.sh"
  if [[ ! -r "${argocd_plugin}" ]]; then
    printf 'ERROR: %s\n' "[k3s-hostinger] ArgoCD plugin not found: ${argocd_plugin}" >&2
    return 1
  fi

  # shellcheck source=/dev/null
  source "${argocd_plugin}"
}

function _hostinger_require_host() {
  local host="${HOSTINGER_HOST:-}"
  if [[ -z "${host}" ]]; then
    printf 'ERROR: %s\n' "[k3s-hostinger] HOSTINGER_HOST is not set — export HOSTINGER_HOST=<vps-host-or-ip>" >&2
    return 1
  fi
  printf '%s' "${host}"
}

function _hostinger_wait_for_ssh() {
  local host="$1" ssh_user="$2" ssh_key="$3"
  _info "[k3s-hostinger] Waiting for SSH on ${ssh_user}@${host}..."
  local attempts=0
  until ssh -i "${ssh_key}" -o BatchMode=yes -o ConnectTimeout=10 \
        -o StrictHostKeyChecking=accept-new \
        "${ssh_user}@${host}" 'true' >/dev/null 2>&1; do
    (( ++attempts ))
    if (( attempts >= 12 )); then
      printf 'ERROR: %s\n' "[k3s-hostinger] SSH not ready after 120s on ${host}" >&2
      return 1
    fi
    sleep 10
  done
}

function _hostinger_resolve_ip() {
  local host="$1" ip=""
  if [[ "${host}" =~ ^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
    printf '%s' "${host}"
    return 0
  fi
  if command -v dig >/dev/null 2>&1; then
    ip="$(dig +short "${host}" 2>/dev/null | grep -Em1 '^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$')"
  fi
  if [[ -z "${ip}" ]] && command -v getent >/dev/null 2>&1; then
    ip="$(getent ahostsv4 "${host}" 2>/dev/null | awk '{print $1; exit}')"
  fi
  if [[ -z "${ip}" ]] && command -v python3 >/dev/null 2>&1; then
    ip="$(python3 -c 'import socket,sys; print(socket.gethostbyname(sys.argv[1]))' "${host}" 2>/dev/null)"
  fi
  if [[ -z "${ip}" ]]; then
    printf 'ERROR: %s\n' "[k3s-hostinger] could not resolve ${host} to an IPv4 address" >&2
    return 1
  fi
  printf '%s' "${ip}"
}

function _hostinger_k3sup_install() {
  local host="$1" ssh_user="$2" ssh_key="$3" ip
  ip="$(_hostinger_resolve_ip "${host}")" || return 1
  _ensure_k3sup
  mkdir -p "$(dirname "${_HOSTINGER_KUBECONFIG}")" "${HOME}/.kube"
  _info "[k3s-hostinger] Installing k3s on ${ssh_user}@${host} (${ip}) via k3sup..."
  _run_command -- k3sup install \
    --ip "${ip}" \
    --user "${ssh_user}" \
    --ssh-key "${ssh_key}" \
    --local-path "${_HOSTINGER_KUBECONFIG}" \
    --context "${_HOSTINGER_KUBE_CONTEXT}" \
    --tls-san host.k3d.internal \
    --k3s-version "${HOSTINGER_K3S_VERSION:-v1.36.5+k3s1}" \
    --k3s-extra-args '--disable traefik --disable servicelb'
}

function _hostinger_tunnel_port() {
  local port="${TUNNEL_LOCAL_PORT:-6443}"
  if [[ ! "${port}" =~ ^[0-9]+$ ]]; then
    printf 'ERROR: %s\n' "[k3s-hostinger] invalid tunnel port: ${port}" >&2
    return 1
  fi
  printf '%s' "${port}"
}

function _hostinger_wait_tunnel_port() {
  local port="" attempts=0 limit="${HOSTINGER_TUNNEL_WAIT_SECONDS:-15}"
  port="$(_hostinger_tunnel_port)" || return 1
  [[ "${limit}" =~ ^[0-9]+$ ]] || limit=15
  while (( attempts < limit )); do
    nc -z 127.0.0.1 "${port}" >/dev/null 2>&1 && return 0
    (( ++attempts ))
    (( attempts < limit )) && sleep 1
  done
  printf 'ERROR: %s\n' "[k3s-hostinger] tunnel port ${port} did not answer after ${limit} seconds" >&2
  return 1
}

function _hostinger_point_hub_at_tunnel() {
  local host ssh_target port="" hub_context="k3d-k3d-cluster"
  host="$(_hostinger_require_host)" || return 1
  ssh_target="${_HOSTINGER_SSH_USER}@${host}"
  port="$(_hostinger_tunnel_port)" || return 1
  if declare -f tunnel_start >/dev/null 2>&1; then
    local TUNNEL_SCOPE="" TUNNEL_FORCE_HOST=1 TUNNEL_SSH_HOST="${ssh_target}"
    _dry_guard "start Hostinger API tunnel" tunnel_start || return 1
  fi
  _dry_guard "wait for Hostinger tunnel port" _hostinger_wait_tunnel_port || return 1
  _dry_guard "point Hostinger hub kubeconfigs at tunnel" _hostinger_rewrite_hub_kubeconfigs "https://127.0.0.1:${port}" || return 1
  _dry_guard "ensure hub Hostinger API name" _hub_ensure_host_k3d_internal "${hub_context}"
}

function _hostinger_rewrite_hub_kubeconfigs() {
  local server="$1"
  kubectl config set-cluster "${_HOSTINGER_KUBE_CONTEXT}" --server="${server}" >/dev/null || return 1
  if [[ -f "${_HOSTINGER_KUBECONFIG}" ]]; then
    kubectl config set-cluster "${_HOSTINGER_KUBE_CONTEXT}" --server="${server}" --kubeconfig "${_HOSTINGER_KUBECONFIG}" >/dev/null || return 1
  fi
}

function _hostinger_merge_kubeconfig() {
  local tmp_kube tmp_merged prev_ctx
  tmp_kube="${HOME}/.kube/ubuntu-hostinger.tmp"
  tmp_merged="${HOME}/.kube/config.tmp"
  prev_ctx="$(kubectl config current-context 2>/dev/null || true)"
  if kubectl config get-contexts "${_HOSTINGER_KUBE_CONTEXT}" >/dev/null 2>&1; then
    kubectl config delete-context "${_HOSTINGER_KUBE_CONTEXT}" >/dev/null 2>&1 || true
    _info "[k3s-hostinger] Removed stale ${_HOSTINGER_KUBE_CONTEXT} context"
  fi
  cp "${_HOSTINGER_KUBECONFIG}" "${tmp_kube}" || return 1
  chmod 600 "${tmp_kube}"
  if ! KUBECONFIG="${tmp_kube}:${HOME}/.kube/config" kubectl config view --flatten > "${tmp_merged}"; then
    rm -f "${tmp_kube}" "${tmp_merged}"
    return 1
  fi
  mv "${tmp_merged}" "${HOME}/.kube/config" || { rm -f "${tmp_kube}" "${tmp_merged}"; return 1; }
  chmod 600 "${HOME}/.kube/config"
  rm -f "${tmp_kube}"
  if [[ -n "${prev_ctx}" ]] && kubectl config get-contexts "${prev_ctx}" >/dev/null 2>&1; then
    kubectl config use-context "${prev_ctx}" >/dev/null 2>&1 || true
  fi
  _info "[k3s-hostinger] ${_HOSTINGER_KUBE_CONTEXT} merged into ~/.kube/config (current-context preserved: ${prev_ctx:-none})"
}

function _hostinger_ensure_argocd_manager_sa() {
  local manifest="${SCRIPT_DIR}/etc/argocd-manager.yaml"
  if [[ ! -r "${manifest}" ]]; then
    printf 'ERROR: %s\n' "[k3s-hostinger] argocd-manager manifest not found: ${manifest}" >&2
    return 1
  fi
  if ! kubectl --context "${_HOSTINGER_KUBE_CONTEXT}" apply -f "${manifest}" >/dev/null 2>&1; then
    printf 'ERROR: %s\n' "[k3s-hostinger] failed to ensure argocd-manager SA/RBAC on ${_HOSTINGER_KUBE_CONTEXT}" >&2
    return 1
  fi
  _info "[k3s-hostinger] ensured argocd-manager SA/RBAC on ${_HOSTINGER_KUBE_CONTEXT}"
}

function _hostinger_register_cluster() {
  _hostinger_load_argocd_plugin || return 1
  local argocd_ns="${ARGOCD_NAMESPACE:-cicd}"
  local secret_name="cluster-${_HOSTINGER_KUBE_CONTEXT}"
  local insecure="false"
  local server ca_data token
  local port
  port="$(_hostinger_tunnel_port)" || return 1
  server="https://host.k3d.internal:${port}"
  ca_data="$(kubectl config view --raw -o jsonpath="{.clusters[?(@.name==\"${_HOSTINGER_KUBE_CONTEXT}\")].cluster.certificate-authority-data}" 2>/dev/null)"
  _hostinger_ensure_argocd_manager_sa || return 1
  token="$(kubectl --context "${_HOSTINGER_KUBE_CONTEXT}" create token argocd-manager -n kube-system --duration="${HOSTINGER_ARGOCD_MANAGER_TOKEN_DURATION:-8760h}" 2>/dev/null || true)"
  if [[ -z "${server}" || -z "${token}" ]]; then
    printf 'ERROR: %s\n' "[k3s-hostinger] could not read ${_HOSTINGER_KUBE_CONTEXT} server/token for ArgoCD registration" >&2
    return 1
  fi
  if [[ -z "${ca_data}" ]]; then
    printf 'ERROR: %s\n' "[k3s-hostinger] no certificate-authority-data for ${_HOSTINGER_KUBE_CONTEXT} in kubeconfig; refusing registration" >&2
    return 1
  fi

  _info "[k3s-hostinger] Registering '${_HOSTINGER_KUBE_CONTEXT}' (${server}) with hub ArgoCD ns ${argocd_ns}..."
  local -a hub_kubectl=()
  read -r -a hub_kubectl <<< "$(_argocd_hub_kubectl_cmd)"
  (
    _kubectl() {
      "${hub_kubectl[@]}" "$@"
    }
    ARGOCD_NAMESPACE="${argocd_ns}" \
    ARGOCD_APP_CLUSTER_SECRET_NAME="${secret_name}" \
    ARGOCD_APP_CLUSTER_NAME="${_HOSTINGER_KUBE_CONTEXT}" \
    ARGOCD_APP_CLUSTER_SERVER="${server}" \
    ARGOCD_APP_CLUSTER_ENVIRONMENT="${HOSTINGER_ARGOCD_APP_CLUSTER_ENVIRONMENT:-${ARGOCD_APP_CLUSTER_ENVIRONMENT:-dev}}" \
    ARGOCD_APP_CLUSTER_PROVIDER="${ARGOCD_APP_CLUSTER_PROVIDER:-k3s-hostinger}" \
    ARGOCD_APP_CLUSTER_SHOPPING_CART="${ARGOCD_APP_CLUSTER_SHOPPING_CART:-true}" \
    ARGOCD_APP_CLUSTER_INSECURE="${insecure}" \
    ARGOCD_APP_CLUSTER_CA_DATA="${ca_data}" \
    ARGOCD_APP_CLUSTER_TOKEN="${token}" \
    register_app_cluster
  ) || return 1
  _info "[k3s-hostinger] Registered — verify: kubectl get secret ${secret_name} -n ${argocd_ns}"
  if declare -f configure_vault_app_auth_for_context >/dev/null 2>&1; then
    local vault_host="https://host.k3d.internal:${port}"
    [[ "${HUB_VAULT_USE_BRIDGE:-1}" == "0" ]] && vault_host="https://kubernetes.default.svc:443"
    APP_VAULT_KUBERNETES_HOST="${vault_host}" configure_vault_app_auth_for_context "${_HOSTINGER_KUBE_CONTEXT}" || true
  fi
}

function _hostinger_set_active_app_cluster() {
  _hostinger_load_argocd_plugin || return 1
  local argocd_ns="${ARGOCD_NAMESPACE:-cicd}"
  local -a hub_kubectl=()
  read -r -a hub_kubectl <<< "$(_argocd_hub_kubectl_cmd)"
  local exclusive="${K3DM_EXCLUSIVE_APP_CLUSTER:-false}"
  local secret_name cluster_name
  while IFS= read -r secret_name; do
    [[ -z "${secret_name}" ]] && continue
    cluster_name="$("${hub_kubectl[@]}" get "${secret_name}" -n "${argocd_ns}" -o jsonpath='{.metadata.labels.argocd\.argoproj\.io/cluster-name}' 2>/dev/null)"
    if [[ "${cluster_name}" == "${_HOSTINGER_KUBE_CONTEXT}" ]]; then
      if ! "${hub_kubectl[@]}" label "${secret_name}" -n "${argocd_ns}" k3d-manager/role=app-cluster --overwrite >/dev/null 2>&1; then
        printf 'ERROR: %s\n' "[k3s-hostinger] failed to label ${secret_name} as the active app-cluster on the hub" >&2
        return 1
      fi
    elif [[ "${exclusive}" == "true" ]]; then
      "${hub_kubectl[@]}" label "${secret_name}" -n "${argocd_ns}" k3d-manager/role- >/dev/null 2>&1 || true
    fi
  done < <("${hub_kubectl[@]}" get secrets -n "${argocd_ns}" -l argocd.argoproj.io/secret-type=cluster -o name 2>/dev/null)
  if [[ "${exclusive}" == "true" ]]; then
    _info "[k3s-hostinger] app-cluster role label set on '${_HOSTINGER_KUBE_CONTEXT}' (exclusive: cleared from others)"
  else
    _info "[k3s-hostinger] app-cluster role label set on '${_HOSTINGER_KUBE_CONTEXT}' (additive: other app-clusters keep their role)"
  fi
}

function _hostinger_deregister_cluster() {
  local argocd_ns="${ARGOCD_NAMESPACE:-cicd}"
  local secret_name="cluster-${_HOSTINGER_KUBE_CONTEXT}"
  local server=""
  server="$(_kubectl -n "${argocd_ns}" get secret "${secret_name}" \
    -o jsonpath='{.data.server}' 2>/dev/null | base64 --decode 2>/dev/null || true)"
  [[ "${server}" == "https://kubernetes.default.svc" ]] && server=""
  _kubectl delete secret "${secret_name}" -n "${argocd_ns}" --ignore-not-found=true >/dev/null 2>&1 || true
  local app
  while IFS= read -r app; do
    [[ -z "${app}" ]] && continue
    _kubectl -n "${argocd_ns}" patch "${app}" --type=merge \
      -p '{"metadata":{"finalizers":null}}' >/dev/null 2>&1 || true
    _kubectl -n "${argocd_ns}" delete "${app}" --ignore-not-found >/dev/null 2>&1 || true
  done < <(
    _kubectl -n "${argocd_ns}" get applications -o json 2>/dev/null \
      | jq -r --arg ctx "${_HOSTINGER_KUBE_CONTEXT}" --arg server "${server}" \
        '.items[]? | select(.spec.destination.name == $ctx or ($server != "" and .spec.destination.server == $server)) | "application/" + .metadata.name' \
        2>/dev/null
  )
  _info "[k3s-hostinger] Deregistered ${secret_name} from hub ArgoCD"
}

function _hostinger_restart_launchd() {
  local label="$1" plist="$2" domain="${3:-user}"

  [[ -f "${plist}" ]] || return 0

  _hostinger_wait_for_port_free() {
    local port="$1" timeout="${2:-30}" attempt=0
    if ! command -v lsof >/dev/null 2>&1; then
      return 0
    fi
    while lsof -nP -iTCP:"${port}" -sTCP:LISTEN >/dev/null 2>&1; do
      (( ++attempt ))
      if (( attempt >= timeout )); then
        _warn "[k3s-hostinger] port ${port} still busy after ${timeout}s — continuing with launchd restart"
        return 0
      fi
      sleep 1
    done
  }

  if [[ "${domain}" == "system" ]]; then
    _run_command --interactive-sudo --quiet --soft -- launchctl bootout system "${plist}" >/dev/null 2>&1 || true
    if [[ "${label}" == "com.k3d-manager.argocd-port-forward" ]]; then
      _hostinger_wait_for_port_free 8080 30
    fi
    _run_command --interactive-sudo --quiet --soft -- launchctl enable "system/${label}" >/dev/null 2>&1 || true
    _run_command --interactive-sudo --quiet --soft -- launchctl bootstrap system "${plist}" >/dev/null 2>&1 \
      && _info "[k3s-hostinger] launchd ${label}: restarted" \
      || _warn "[k3s-hostinger] launchd ${label}: restart failed"
  else
    launchctl bootout "gui/$(id -u)" "${plist}" >/dev/null 2>&1 || true
    if [[ "${label}" == "com.k3d-manager.argocd-port-forward" ]]; then
      _hostinger_wait_for_port_free 8080 30
    fi
    launchctl enable "gui/$(id -u)/${label}" >/dev/null 2>&1 || true
    launchctl bootstrap "gui/$(id -u)" "${plist}" >/dev/null 2>&1 \
      && _info "[k3s-hostinger] launchd ${label}: restarted" \
      || _warn "[k3s-hostinger] launchd ${label}: restart failed"
  fi
}

function _hostinger_write_cloudflared_plist() {
  local plist="$1" log_file="$2" config_file="$3" cloudflared_bin="$4"

  mkdir -p "$(dirname "${plist}")"
  cat > "${plist}" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key>
  <string>com.k3d-manager.cloudflare-tunnel</string>
  <key>ProgramArguments</key>
  <array>
    <string>${cloudflared_bin}</string>
    <string>tunnel</string>
    <string>--config</string>
    <string>${config_file}</string>
    <string>run</string>
  </array>
  <key>RunAtLoad</key>
  <true/>
  <key>KeepAlive</key>
  <true/>
  <key>StandardOutPath</key>
  <string>${log_file}</string>
  <key>StandardErrorPath</key>
  <string>${log_file}</string>
</dict>
</plist>
PLIST
}

function _hostinger_restart_cloudflared() {
  local plist="${HOME}/Library/LaunchAgents/com.k3d-manager.cloudflare-tunnel.plist"
  local log_file="${_ACG_STATE_DIR}/logs/cloudflare-tunnel.log"
  local config_file="${HOME}/.cloudflared/config.yml"
  local cloudflared_bin

  if [[ ! -f "${config_file}" ]]; then
    _warn "[k3s-hostinger] ${config_file} missing — skipping cloudflared restart"
    return 0
  fi

  if command -v brew >/dev/null 2>&1; then
    if [[ "$(brew services list 2>/dev/null | awk '$1 == "cloudflared" { print $2; exit }')" != "" ]]; then
      _info "[k3s-hostinger] Homebrew cloudflared service detected — stopping before loading repo-managed tunnel..."
      brew services stop cloudflared >/dev/null 2>&1 || true
    fi
  fi

  cloudflared_bin="$(command -v cloudflared 2>/dev/null || printf '%s' cloudflared)"
  _hostinger_write_cloudflared_plist "${plist}" "${log_file}" "${config_file}" "${cloudflared_bin}"
  _hostinger_restart_launchd "com.k3d-manager.cloudflare-tunnel" "${plist}" user
}

function _hostinger_write_argocd_port_forward_wrapper() {
  local wrapper_path="$1" log_file="$2" template_path="${SCRIPT_DIR}/etc/argocd/port-forward-wrapper.sh.tmpl"
  local kubectl_bin curl_bin

  if [[ ! -r "${template_path}" ]]; then
    _warn "[k3s-hostinger] ArgoCD port-forward template missing — leaving wrapper untouched"
    return 0
  fi

  kubectl_bin="$(command -v kubectl 2>/dev/null || printf '%s' kubectl)"
  curl_bin="$(command -v curl 2>/dev/null || printf '%s' curl)"
  mkdir -p "$(dirname "${wrapper_path}")"
  KUBECTL_BIN="${kubectl_bin}" \
  CURL_BIN="${curl_bin}" \
  LOG_FILE="${log_file}" \
  KUBECONFIG_FILE="" \
  NAMESPACE="cicd" \
  CONTEXT="k3d-k3d-cluster" \
  SERVICE="svc/argocd-server" \
  LOCAL_PORT="8080" \
  REMOTE_PORT="80" \
  HEALTHZ_URL="http://127.0.0.1:8080/healthz" \
  STARTUP_TIMEOUT="30" \
    envsubst '$KUBECTL_BIN $CURL_BIN $LOG_FILE $KUBECONFIG_FILE $NAMESPACE $CONTEXT $SERVICE $LOCAL_PORT $REMOTE_PORT $HEALTHZ_URL $STARTUP_TIMEOUT' \
      < "${template_path}" > "${wrapper_path}"
  chmod 700 "${wrapper_path}"
}

function _hostinger_write_keycloak_port_forward_wrapper() {
  local wrapper_path="$1" log_file="$2" template_path="${SCRIPT_DIR}/etc/argocd/port-forward-wrapper.sh.tmpl"
  local kubectl_bin curl_bin

  if [[ ! -r "${template_path}" ]]; then
    _warn "[k3s-hostinger] Keycloak port-forward template missing — leaving wrapper untouched"
    return 0
  fi

  kubectl_bin="$(command -v kubectl 2>/dev/null || printf '%s' kubectl)"
  curl_bin="$(command -v curl 2>/dev/null || printf '%s' curl)"
  mkdir -p "$(dirname "${wrapper_path}")"
  KUBECTL_BIN="${kubectl_bin}" \
  CURL_BIN="${curl_bin}" \
  LOG_FILE="${log_file}" \
  KUBECONFIG_FILE="" \
  NAMESPACE="identity" \
  CONTEXT="k3d-k3d-cluster" \
  SERVICE="svc/keycloak" \
  LOCAL_PORT="8880" \
  REMOTE_PORT="http" \
  HEALTHZ_URL="http://127.0.0.1:8880/realms/master" \
  STARTUP_TIMEOUT="30" \
    envsubst '$KUBECTL_BIN $CURL_BIN $LOG_FILE $KUBECONFIG_FILE $NAMESPACE $CONTEXT $SERVICE $LOCAL_PORT $REMOTE_PORT $HEALTHZ_URL $STARTUP_TIMEOUT' \
      < "${template_path}" > "${wrapper_path}"
  chmod 700 "${wrapper_path}"
}

function _hostinger_write_frontend_browser_wrapper() {
  local wrapper_path="$1" log_file="$2"
  local kubectl_bin

  kubectl_bin="$(command -v kubectl 2>/dev/null || printf '%s' kubectl)"
  mkdir -p "$(dirname "${wrapper_path}")"
  cat > "${wrapper_path}" <<FRONTEND_WRAPPER
#!/usr/bin/env bash
set -euo pipefail
export KUBECONFIG="${HOME}/.kube/config"
_log="${log_file}"
while true; do
  printf '%s\n' "[\$(date)] starting frontend port-forward: svc/frontend → 127.0.0.2:18082" >> "\${_log}"
  ${kubectl_bin} --context "${_HOSTINGER_KUBE_CONTEXT}" port-forward --address=127.0.0.2 \
    svc/frontend 18082:80 -n shopping-cart-apps >> "\${_log}" 2>&1 || true
  sleep 2
done
FRONTEND_WRAPPER
  chmod 700 "${wrapper_path}"
}

function _hostinger_write_frontend_browser_plist() {
  local plist_tmp="$1" wrapper="$2" log_file="$3" label="${4:-com.k3d-manager.browser.hostinger-frontend-http}"
  mkdir -p "$(dirname "${plist_tmp}")"
  cat > "${plist_tmp}" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key>
  <string>${label}</string>
  <key>ProgramArguments</key>
  <array>
    <string>/bin/bash</string>
    <string>${wrapper}</string>
  </array>
  <key>RunAtLoad</key>
  <true/>
  <key>KeepAlive</key>
  <true/>
  <key>StandardOutPath</key>
  <string>${log_file}</string>
  <key>StandardErrorPath</key>
  <string>${log_file}</string>
</dict>
</plist>
PLIST
}

function _hostinger_write_monitoring_port_forward_wrapper() {
  local wrapper_path="$1" log_file="$2" service="$3" context_name="$4" local_port="$5" remote_port="$6"
  local kubectl_bin health_path="/metrics"
  kubectl_bin="$(command -v kubectl 2>/dev/null || printf '%s' kubectl)"
  [[ "${service}" == "svc/kube-prometheus-stack-grafana" ]] && health_path="/api/health"
  cat > "${wrapper_path}" <<WRAPPER
#!/usr/bin/env bash
set -u
_log="${log_file}"
_health_url="http://127.0.0.1:${local_port}${health_path}"
_health_timeout="\${K3DM_PF_HEALTH_TIMEOUT:-8}"
_health_threshold="\${K3DM_PF_HEALTH_THRESHOLD:-3}"
while true; do
  printf '%s\\n' "[\$(date)] starting ${service} port-forward" >> "\${_log}"
  "${kubectl_bin}" --context "${context_name}" port-forward "${service}" \\
    --namespace monitoring "${local_port}:${remote_port}" >> "\${_log}" 2>&1 &
  _pf_pid=\$!
  _elapsed=0
  _fails=0
  while kill -0 "\${_pf_pid}" 2>/dev/null; do
    sleep 5
    ((_elapsed += 5))
    if ((_elapsed >= 30)); then
      if curl -fsS --max-time "\${_health_timeout}" "\${_health_url}" >/dev/null 2>&1; then
        _fails=0
      else
        ((_fails += 1))
        if ((_fails >= _health_threshold)); then
          printf '%s\\n' "[\$(date)] health check failed \${_fails}x — restarting stale port-forward" >> "\${_log}"
          kill "\${_pf_pid}" 2>/dev/null || true
          break
        fi
      fi
    fi
  done
  wait "\${_pf_pid}" 2>/dev/null || true
  sleep 2
done
WRAPPER
  chmod 700 "${wrapper_path}"
}

function _hostinger_write_monitoring_port_forward_plist() {
  local plist="$1" log_file="$2" service="$3" context_name="$4" local_port="$5" remote_port="$6"
  local kubectl_bin kubeconfig_value wrapper_path

  kubectl_bin="$(command -v kubectl 2>/dev/null || printf '%s' kubectl)"
  kubeconfig_value="${HOME}/.kube/config:${_HOSTINGER_KUBECONFIG}"
  wrapper_path="${plist%.plist}.sh"
  mkdir -p "$(dirname "${plist}")" "$(dirname "${log_file}")"
  _hostinger_write_monitoring_port_forward_wrapper \
    "${wrapper_path}" "${log_file}" "${service}" "${context_name}" "${local_port}" "${remote_port}"
  cat > "${plist}" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key>
  <string>$(basename "${plist}" .plist)</string>
  <key>ProgramArguments</key>
  <array>
    <string>/bin/bash</string>
    <string>${wrapper_path}</string>
  </array>
  <key>EnvironmentVariables</key>
  <dict>
    <key>KUBECONFIG</key>
    <string>${kubeconfig_value}</string>
  </dict>
  <key>RunAtLoad</key>
  <true/>
  <key>KeepAlive</key>
  <true/>
  <key>StandardOutPath</key>
  <string>${log_file}</string>
  <key>StandardErrorPath</key>
  <string>${log_file}</string>
</dict>
</plist>
PLIST
}

function _hostinger_clear_port_listeners() {
  local port="$1" label="$2"
  local _listener_pids=()

  if command -v lsof >/dev/null 2>&1; then
    while IFS= read -r _pid; do
      [[ -n "${_pid}" ]] && _listener_pids+=("${_pid}")
    done < <(lsof -nP -iTCP:"${port}" -sTCP:LISTEN -t 2>/dev/null | sort -u)
  fi

  if ((${#_listener_pids[@]} == 0)); then
    return 0
  fi

  _info "[k3s-hostinger] Port ${port} is in use — killing stale ${label} listener(s)..."
  kill "${_listener_pids[@]}" 2>/dev/null || true
  for _i in $(seq 1 30); do
    if ! command -v lsof >/dev/null 2>&1 || ! lsof -nP -iTCP:"${port}" -sTCP:LISTEN >/dev/null 2>&1; then
      break
    fi
    sleep 1
  done
  if command -v lsof >/dev/null 2>&1 && lsof -nP -iTCP:"${port}" -sTCP:LISTEN >/dev/null 2>&1; then
    _listener_pids=()
    while IFS= read -r _pid; do
      [[ -n "${_pid}" ]] && _listener_pids+=("${_pid}")
    done < <(lsof -nP -iTCP:"${port}" -sTCP:LISTEN -t 2>/dev/null | sort -u)
    if ((${#_listener_pids[@]} > 0)); then
      _warn "[k3s-hostinger] Port ${port} still busy after graceful stop — force killing ${label} listener(s)..."
      kill -9 "${_listener_pids[@]}" 2>/dev/null || true
      for _i in $(seq 1 5); do
        if ! lsof -nP -iTCP:"${port}" -sTCP:LISTEN >/dev/null 2>&1; then
          break
        fi
        sleep 1
      done
    fi
  fi
}

function _hostinger_clear_matching_processes() {
  local pattern="$1" label="$2"
  local _matching_pids=()

  if command -v pgrep >/dev/null 2>&1; then
    while IFS= read -r _pid; do
      [[ -n "${_pid}" ]] && _matching_pids+=("${_pid}")
    done < <(pgrep -f "${pattern}" 2>/dev/null | sort -u)
  fi

  if ((${#_matching_pids[@]} == 0)); then
    return 0
  fi

  _info "[k3s-hostinger] Killing stale ${label} process(es)..."
  kill "${_matching_pids[@]}" 2>/dev/null || true
  sleep 2

  _matching_pids=()
  if command -v pgrep >/dev/null 2>&1; then
    while IFS= read -r _pid; do
      [[ -n "${_pid}" ]] && _matching_pids+=("${_pid}")
    done < <(pgrep -f "${pattern}" 2>/dev/null | sort -u)
  fi
  if ((${#_matching_pids[@]} > 0)); then
    _warn "[k3s-hostinger] ${label} process(es) ignored TERM — force killing..."
    kill -9 "${_matching_pids[@]}" 2>/dev/null || true
    sleep 1
  fi
}

# Prepare browser listener TLS, wrappers and plists while preserving later work on failure.
function _hostinger_refresh_browser_listener_files() {
  local _browser_error=0
  local _argocd_browser_wrapper="${ARGOCD_BROWSER_LISTENER_WRAPPER:-${_ACG_STATE_DIR}/bin/argocd-browser-https.sh}"
  local _argocd_browser_log="${ARGOCD_BROWSER_LISTENER_LOG:-${_ACG_STATE_DIR}/logs/argocd-browser-https.log}"
  local _argocd_browser_tls_dir="${ARGOCD_BROWSER_TLS_DIR:-$(_acg_provider_state_dir k3s-hostinger)/argocd-browser-https-tls}"
  local _argocd_browser_tls_cert="${ARGOCD_BROWSER_TLS_CERT_FILE:-${_argocd_browser_tls_dir}/fullchain.crt}"
  local _argocd_browser_tls_key="${ARGOCD_BROWSER_TLS_KEY_FILE:-${_argocd_browser_tls_dir}/tls.key}"
  local _argocd_browser_label="${ARGOCD_BROWSER_LISTENER_LABEL:-com.k3d-manager.browser.argocd-https}"
  local _argocd_browser_plist="${ARGOCD_BROWSER_LISTENER_PLIST:-${HOME}/Library/LaunchAgents/${_argocd_browser_label}.plist}"
  local _keycloak_browser_label="com.k3d-manager.browser.keycloak-http"
  local _keycloak_browser_plist="${HOME}/Library/LaunchAgents/${_keycloak_browser_label}.plist"
  local _keycloak_browser_wrapper="${_ACG_STATE_DIR}/bin/keycloak-browser-http.sh"
  local _keycloak_browser_log="${_ACG_STATE_DIR}/logs/keycloak-browser-http.log"
  local _frontend_browser_wrapper="${_ACG_STATE_DIR}/bin/frontend-browser-http.sh"
  local _frontend_browser_log="${_ACG_STATE_DIR}/logs/frontend-browser-http.log"
  if ! _hostinger_load_argocd_plugin; then
    _warn "[k3s-hostinger] ArgoCD browser HTTPS listener: unable to load ArgoCD plugin"
    _browser_error=1
  else
    if [[ ! -s "${_argocd_browser_tls_cert}" || ! -s "${_argocd_browser_tls_key}" ]]; then
      local _argocd_browser_context
      _argocd_browser_context="$(_run_command --quiet --soft -- kubectl config current-context 2>/dev/null)" || _argocd_browser_context=""
      if [[ "${_argocd_browser_context}" != "k3d-k3d-cluster" ]]; then
        _warn "[k3s-hostinger] ArgoCD browser HTTPS listener: skipping TLS issuance for current context ${_argocd_browser_context:-<unavailable>}"
      elif ! ( _argocd_issue_browser_tls_material "${_argocd_browser_tls_dir}" ); then
        _warn "[k3s-hostinger] ArgoCD browser HTTPS listener: failed to issue TLS material"
      fi
    fi
    if ! ( _argocd_write_browser_https_wrapper \
      "${_argocd_browser_wrapper}" "${_argocd_browser_log}" "$(command -v socat 2>/dev/null || true)" \
      "$(command -v curl 2>/dev/null || true)" "127.0.0.1" "18443" "127.0.0.1" "8080" \
      "${_argocd_browser_tls_cert}" "${_argocd_browser_tls_key}" "https://127.0.0.1:18443/healthz" ); then
      _warn "[k3s-hostinger] ArgoCD browser HTTPS listener: failed to write wrapper"
      _browser_error=1
    fi
    if ! _hostinger_write_frontend_browser_plist "${_argocd_browser_plist}" "${_argocd_browser_wrapper}" "${_argocd_browser_log}" "${_argocd_browser_label}"; then
      _warn "[k3s-hostinger] ${_argocd_browser_label}: failed to write plist"
      _browser_error=1
    fi
  fi
  mkdir -p "$(dirname "${_keycloak_browser_wrapper}")" "$(dirname "${_keycloak_browser_log}")"
  if ! _hostinger_load_argocd_plugin || ! ( _argocd_write_port_forward_wrapper \
    "${_keycloak_browser_wrapper}" "${_keycloak_browser_log}" "$(command -v kubectl 2>/dev/null || true)" \
    "$(command -v curl 2>/dev/null || true)" "istio-system" "k3d-k3d-cluster" \
    "svc/istio-ingressgateway" "18080" "80" "http://keycloak.shopping-cart.local/health/ready" \
    "${HOME}/.kube/config" "127.0.0.1" "keycloak-browser-http" ); then
    _warn "[k3s-hostinger] ${_keycloak_browser_label}: failed to write wrapper"
    _browser_error=1
  elif ! _hostinger_write_frontend_browser_plist "${_keycloak_browser_plist}" "${_keycloak_browser_wrapper}" "${_keycloak_browser_log}" "${_keycloak_browser_label}"; then
    _warn "[k3s-hostinger] ${_keycloak_browser_label}: failed to write plist"
    _browser_error=1
  fi
  if ! ( _hostinger_write_frontend_browser_wrapper \
    "${_frontend_browser_wrapper}" \
    "${_frontend_browser_log}" ); then
    _warn "[k3s-hostinger] com.k3d-manager.browser.hostinger-frontend-http: failed to write wrapper"
    _browser_error=1
  fi
  return "${_browser_error}"
}

# Restart a required browser agent in the user domain.
function _hostinger_restart_browser_agent() {
  local label="$1" plist="$2"
  if [[ -f "${plist}" ]]; then
    _hostinger_restart_launchd "${label}" "${plist}" user
  else
    printf 'ERROR: %s\n' "[k3s-hostinger] ${label} plist missing at restart" >&2
    return 1
  fi
}

function _hostinger_refresh_access_layer() {
  if [[ "$(uname)" != "Darwin" ]]; then
    return 0
  fi

  _info "[k3s-hostinger] Refreshing local access layer listeners..."
  local _browser_error=0
  local _argocd_pf_label="com.k3d-manager.argocd-port-forward"
  local _argocd_pf_plist="${HOME}/Library/LaunchAgents/${_argocd_pf_label}.plist"
  local _argocd_pf_log="${_ACG_STATE_DIR}/logs/argocd-pf.log"
  local _argocd_pf_wrapper="${_ACG_STATE_DIR}/bin/argocd-port-forward.sh"
  local _kc_pf_label="com.k3d-manager.keycloak-port-forward"
  local _kc_pf_plist="${HOME}/Library/LaunchAgents/${_kc_pf_label}.plist"
  local _kc_pf_log="${_ACG_STATE_DIR}/logs/keycloak-pf.log"
  local _kc_pf_wrapper="${_ACG_STATE_DIR}/bin/keycloak-port-forward.sh"
  local _argocd_browser_label="${ARGOCD_BROWSER_LISTENER_LABEL:-com.k3d-manager.browser.argocd-https}"
  local _argocd_browser_plist="${ARGOCD_BROWSER_LISTENER_PLIST:-${HOME}/Library/LaunchAgents/${_argocd_browser_label}.plist}"
  local _keycloak_browser_label="com.k3d-manager.browser.keycloak-http"
  local _keycloak_browser_plist="${HOME}/Library/LaunchAgents/${_keycloak_browser_label}.plist"
  local _frontend_browser_wrapper="${_ACG_STATE_DIR}/bin/frontend-browser-http.sh"
  local _frontend_browser_log="${_ACG_STATE_DIR}/logs/frontend-browser-http.log"
  local _grafana_pf_plist="${HOME}/Library/LaunchAgents/com.k3d-manager.grafana-port-forward.plist"
  local _vault_pf_label="com.k3d-manager.vault-port-forward"
  local _vault_pf_plist="${HOME}/Library/LaunchAgents/${_vault_pf_label}.plist"
  local _vault_pf_tmpl="${SCRIPT_DIR}/etc/launchd/${_vault_pf_label}.plist.tmpl"
  local _grafana_pf_log="${_ACG_STATE_DIR}/logs/grafana-pf.log"
  local _pushgateway_pf_plist="${HOME}/Library/LaunchAgents/com.k3d-manager.pushgateway-port-forward.plist"
  local _pushgateway_pf_log="${_ACG_STATE_DIR}/logs/pushgateway-pf.log"
  local _pushgateway_svc="prometheus-pushgateway"
  if [[ ! -f "${_argocd_pf_plist}" && -f "${_argocd_pf_wrapper}" ]]; then
    _info "[k3s-hostinger] ArgoCD port-forward plist missing — regenerating from wrapper..."
    mkdir -p "$(dirname "${_argocd_pf_log}")"
    cat > "${_argocd_pf_plist}" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key>
  <string>${_argocd_pf_label}</string>
  <key>ProgramArguments</key>
  <array>
    <string>/bin/bash</string>
    <string>${_argocd_pf_wrapper}</string>
  </array>
  <key>RunAtLoad</key>
  <true/>
  <key>KeepAlive</key>
  <true/>
  <key>StandardOutPath</key>
  <string>${_argocd_pf_log}</string>
  <key>StandardErrorPath</key>
  <string>${_argocd_pf_log}</string>
</dict>
</plist>
PLIST
  fi
  _hostinger_write_argocd_port_forward_wrapper "${_argocd_pf_wrapper}" "${_argocd_pf_log}"
  _hostinger_write_keycloak_port_forward_wrapper "${_kc_pf_wrapper}" "${_kc_pf_log}"
  if [[ ! -f "${_kc_pf_plist}" && -f "${_kc_pf_wrapper}" ]]; then
    _info "[k3s-hostinger] Keycloak port-forward plist missing — regenerating from wrapper..."
    mkdir -p "$(dirname "${_kc_pf_log}")"
    cat > "${_kc_pf_plist}" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key>
  <string>${_kc_pf_label}</string>
  <key>ProgramArguments</key>
  <array>
    <string>/bin/bash</string>
    <string>${_kc_pf_wrapper}</string>
  </array>
  <key>RunAtLoad</key>
  <true/>
  <key>KeepAlive</key>
  <true/>
  <key>StandardOutPath</key>
  <string>${_kc_pf_log}</string>
  <key>StandardErrorPath</key>
  <string>${_kc_pf_log}</string>
</dict>
</plist>
PLIST
  fi
  _hostinger_refresh_browser_listener_files || _browser_error=1
  _hostinger_write_monitoring_port_forward_plist \
    "${_grafana_pf_plist}" \
    "${_grafana_pf_log}" \
    "svc/kube-prometheus-stack-grafana" \
    "k3d-k3d-cluster" \
    "3001" \
    "80"
  if kubectl --context "${_HOSTINGER_KUBE_CONTEXT}" -n monitoring get svc "${_pushgateway_svc}" >/dev/null 2>&1; then
    _hostinger_write_monitoring_port_forward_plist \
      "${_pushgateway_pf_plist}" \
      "${_pushgateway_pf_log}" \
      "svc/${_pushgateway_svc}" \
      "${_HOSTINGER_KUBE_CONTEXT}" \
      "9091" \
      "9091"
  else
    rm -f "${_pushgateway_pf_plist}"
  fi
  _hostinger_clear_matching_processes "${_argocd_pf_wrapper}" "ArgoCD port-forward wrapper"
  _hostinger_clear_matching_processes "${_kc_pf_wrapper}" "Keycloak port-forward wrapper"
  _hostinger_clear_port_listeners 8080 "ArgoCD port-forward"
  _hostinger_clear_port_listeners 8880 "Keycloak port-forward"
  _hostinger_restart_launchd \
    "${_argocd_pf_label}" \
    "${_argocd_pf_plist}" \
    user
  _hostinger_restart_launchd \
    "${_kc_pf_label}" \
    "${_kc_pf_plist}" \
    user
  _hostinger_restart_browser_agent "${_argocd_browser_label}" "${_argocd_browser_plist}" || _browser_error=1
  _hostinger_restart_cloudflared
  _hostinger_restart_browser_agent "${_keycloak_browser_label}" "${_keycloak_browser_plist}" || _browser_error=1
  local _frontend_browser_plist="${HOME}/Library/LaunchAgents/com.k3d-manager.browser.hostinger-frontend-http.plist"
  local _frontend_browser_label="com.k3d-manager.browser.hostinger-frontend-http"
  _hostinger_write_frontend_browser_plist "${_frontend_browser_plist}" "${_frontend_browser_wrapper}" "${_frontend_browser_log}" "${_frontend_browser_label}" || _browser_error=1
  _hostinger_restart_browser_agent "${_frontend_browser_label}" "${_frontend_browser_plist}" || _browser_error=1
  if [[ ! -f "${_vault_pf_plist}" && -f "${_vault_pf_tmpl}" ]]; then
    _info "[k3s-hostinger] Vault port-forward plist missing — installing from template..."
    local _vault_pf_kubectl
    _vault_pf_kubectl="$(command -v kubectl)"
    mkdir -p "$(dirname "${_vault_pf_plist}")"
    sed \
      -e "s|{{KUBECTL_PATH}}|${_vault_pf_kubectl}|g" \
      -e "s|{{HOME}}|${HOME}|g" \
      "${_vault_pf_tmpl}" > "${_vault_pf_plist}"
  fi
  _hostinger_restart_launchd \
    "${_vault_pf_label}" \
    "${_vault_pf_plist}" \
    user
  _hostinger_restart_launchd \
    "com.k3d-manager.grafana-port-forward" \
    "${_grafana_pf_plist}" \
    user
  if [[ -f "${_pushgateway_pf_plist}" ]]; then
    _hostinger_restart_launchd \
      "com.k3d-manager.pushgateway-port-forward" \
      "${_pushgateway_pf_plist}" \
      user
  fi
  return "${_browser_error}"
}

function _hostinger_clear_stale_platform_tracking_ids() {
  _hostinger_load_argocd_plugin || return 1

  local stale_prefix="${_HOSTINGER_KUBE_CONTEXT}-platform:"
  local namespace="shopping-cart-apps"
  local resource tracking_id cleared_any=0
  local resource_kind resource_name
  local -a resources=()
  local resources_json
  resources_json="$(
    kubectl --context "${_HOSTINGER_KUBE_CONTEXT}" -n "${namespace}" get \
      deployment,service,serviceaccount,configmap,secret,externalsecret,statefulset \
      -l app.kubernetes.io/part-of=shopping-cart \
      -o json 2>/dev/null || true
  )"

  if [[ -n "${resources_json}" ]]; then
    while IFS=$'\t' read -r resource_kind resource_name tracking_id; do
      [[ -n "${resource_kind}" ]] || continue
      [[ "${tracking_id}" == "${stale_prefix}"* ]] || continue
      case "${resource_kind}" in
        Deployment)
          resource="deployment/${resource_name}"
          ;;
        Service)
          resource="service/${resource_name}"
          ;;
        ServiceAccount)
          resource="serviceaccount/${resource_name}"
          ;;
        ConfigMap)
          resource="configmap/${resource_name}"
          ;;
        Secret)
          resource="secret/${resource_name}"
          ;;
        StatefulSet)
          resource="statefulset/${resource_name}"
          ;;
        ExternalSecret)
          resource="externalsecret.external-secrets.io/${resource_name}"
          ;;
        *)
          continue
          ;;
      esac
      resources+=("${resource}")
    done < <(
      jq -r --arg prefix "${stale_prefix}" '
        .items[]
        | select((.metadata.annotations["argocd.argoproj.io/tracking-id"] // "") | startswith($prefix))
        | [.kind, .metadata.name, (.metadata.annotations["argocd.argoproj.io/tracking-id"] // "")]
        | @tsv
      ' <<<"${resources_json}"
    )
  fi

  for resource in "${resources[@]}"; do
    kubectl --context "${_HOSTINGER_KUBE_CONTEXT}" -n "${namespace}" annotate "${resource}" \
      argocd.argoproj.io/tracking-id- --overwrite >/dev/null
    cleared_any=1
    _info "[k3s-hostinger] cleared stale platform tracking-id from ${namespace}/${resource}"
  done

  if [[ "${cleared_any}" -eq 0 ]]; then
    return 0
  fi

  local -a hub_kubectl=()
  read -r -a hub_kubectl <<< "$(_argocd_hub_kubectl_cmd)"
  "${hub_kubectl[@]}" annotate application shopping-cart-basket -n "${ARGOCD_NAMESPACE:-cicd}" \
    argocd.argoproj.io/refresh=hard --overwrite >/dev/null || true
  "${hub_kubectl[@]}" annotate application shopping-cart-frontend -n "${ARGOCD_NAMESPACE:-cicd}" \
    argocd.argoproj.io/refresh=hard --overwrite >/dev/null || true
  "${hub_kubectl[@]}" annotate application shopping-cart-order -n "${ARGOCD_NAMESPACE:-cicd}" \
    argocd.argoproj.io/refresh=hard --overwrite >/dev/null || true
  "${hub_kubectl[@]}" annotate application shopping-cart-payment -n "${ARGOCD_NAMESPACE:-cicd}" \
    argocd.argoproj.io/refresh=hard --overwrite >/dev/null || true
  "${hub_kubectl[@]}" annotate application shopping-cart-product-catalog -n "${ARGOCD_NAMESPACE:-cicd}" \
    argocd.argoproj.io/refresh=hard --overwrite >/dev/null || true
  "${hub_kubectl[@]}" annotate application "${_HOSTINGER_KUBE_CONTEXT}-platform" -n "${ARGOCD_NAMESPACE:-cicd}" \
    argocd.argoproj.io/refresh=hard --overwrite >/dev/null || true
}

function _hostinger_refresh_frontend_dns() {
  local namespace="shopping-cart-apps"
  if kubectl --context "${_HOSTINGER_KUBE_CONTEXT}" -n "${namespace}" get deployment/frontend >/dev/null 2>&1; then
    _info "[k3s-hostinger] restarting frontend so nginx re-resolves product-catalog service DNS..."
    if kubectl --context "${_HOSTINGER_KUBE_CONTEXT}" -n "${namespace}" rollout restart deployment/frontend >/dev/null 2>&1; then
      if ! kubectl --context "${_HOSTINGER_KUBE_CONTEXT}" -n "${namespace}" rollout status deployment/frontend --timeout=120s >/dev/null 2>&1; then
        _warn "[k3s-hostinger] frontend rollout restart did not become ready within 120s after service DNS refresh"
      fi
    else
      _warn "[k3s-hostinger] failed to restart frontend after service DNS refresh"
    fi
  else
    _warn "[k3s-hostinger] frontend deployment missing — skipping DNS refresh restart"
  fi
}

function _hostinger_reapply_gitops_applicationsets() {
  _hostinger_load_argocd_plugin || return 1

  K3D_MANAGER_BRANCH="${K3D_MANAGER_BRANCH:-deploy/hub}"
  export K3D_MANAGER_BRANCH
  APP_CLUSTER_NAME="${APP_CLUSTER_NAME:-${_HOSTINGER_KUBE_CONTEXT}}"
  export APP_CLUSTER_NAME
  # Hostinger runs k3s/flannel.  The Istio CNI DaemonSet must mount the k3s
  # CNI directories rather than the generic Cilium defaults.
  AMBIENT_CNI_CONF_DIR="/var/lib/rancher/k3s/agent/etc/cni/net.d"
  AMBIENT_CNI_BIN_DIR="/var/lib/rancher/k3s/data/cni"
  export AMBIENT_CNI_CONF_DIR AMBIENT_CNI_BIN_DIR

  local -a hub_kubectl=()
  read -r -a hub_kubectl <<< "$(_argocd_hub_kubectl_cmd)"
  local appset
  local -a appsets=(
    "data-git.yaml"
    "services-git.yaml"
    "platform-helm.yaml"
    "istio-ambient.yaml"
    "hostinger-cve-inventory-reader.yaml"
  )

  local pin_guard_failed=0
  for appset in "${appsets[@]}"; do
    local appset_path="${SCRIPT_DIR}/etc/argocd/applicationsets/${appset}"
    if [[ ! -f "${appset_path}" ]]; then
      _err "[k3s-hostinger] ApplicationSet template not found: ${appset_path}"
      return 1
    fi

    if [[ "${appset}" == istio-ambient.yaml && "${ISTIO_AMBIENT_APPSET_ENABLE:-0}" != 1 ]]; then
      _info "[k3s-hostinger] skipping istio-ambient.yaml (ISTIO_AMBIENT_APPSET_ENABLE unset; Hostinger Istio adoption needs its own spec)"
      continue
    fi

    if [[ "$appset" == services-git.yaml ]]; then
      local pin_lookup_rc=0
      GIT_TERMINAL_PROMPT=0 _run_command --soft -- git ls-remote --exit-code https://github.com/wilddog64/k3d-manager refs/heads/cve-pins/hub >/dev/null || pin_lookup_rc=$?
      if (( pin_lookup_rc != 0 )); then
        if (( pin_lookup_rc == 2 )); then
          _warn "[k3s-hostinger] Refusing to apply services-git.yaml: pin branch cve-pins/hub not found (exit $pin_lookup_rc)"
        else
          _warn "[k3s-hostinger] Refusing to apply services-git.yaml: pin branch lookup failed (rc $pin_lookup_rc)"
        fi
        pin_guard_failed=1
        continue
      fi
    fi
    if ! envsubst '$ARGOCD_NAMESPACE $K3D_MANAGER_BRANCH $APP_CLUSTER_NAME $AMBIENT_ISTIO_VERSION $AMBIENT_CNI_CONF_DIR $AMBIENT_CNI_BIN_DIR' < "${appset_path}" | "${hub_kubectl[@]}" apply -f - >/dev/null 2>&1; then
      _err "[k3s-hostinger] failed to reapply ApplicationSet ${appset}"
      return 1
    fi
  done

  (( pin_guard_failed == 0 )) || return 1
  _info "[k3s-hostinger] reapplied data-git, services-git and platform-helm ApplicationSets for ${_HOSTINGER_KUBE_CONTEXT} (istio-ambient only with ISTIO_AMBIENT_APPSET_ENABLE=1)"
  return 0
}

function _hostinger_ensure_vault_unseal_watchdog() {
  local ns="${HOSTINGER_VAULT_NS:-secrets}"
  local release="${VAULT_RELEASE:-vault}"
  if ! kubectl --context "${_HOSTINGER_KUBE_CONTEXT}" -n "${ns}" get statefulset "${release}" >/dev/null 2>&1; then
    _info "[k3s-hostinger] No Vault StatefulSet ${ns}/${release} on ${_HOSTINGER_KUBE_CONTEXT} — skipping unseal watchdog"
    return 0
  fi
  if ! declare -f vault_install_unseal_watchdog >/dev/null 2>&1; then
    source "${SCRIPT_DIR}/plugins/vault.sh"
  fi
  _info "[k3s-hostinger] Ensuring Vault unseal watchdog on ${_HOSTINGER_KUBE_CONTEXT}..."
  if ! ( vault_install_unseal_watchdog "${ns}" "${_HOSTINGER_KUBE_CONTEXT}" ); then
    printf 'ERROR: %s\n' "[k3s-hostinger] Vault unseal watchdog install failed on ${_HOSTINGER_KUBE_CONTEXT} — a reboot will leave Vault sealed" >&2
    return 1
  fi
}

function _hostinger_reconcile_vault_cluster_store() {
  local _had_xtrace=0 _rc=0
  _HOSTINGER_STORE_SKIPPED=0
  [[ "$-" == *x* ]] && _had_xtrace=1
  set +x
  _hostinger_reconcile_vault_cluster_store_impl || _rc=$?
  [[ "$_had_xtrace" == 1 ]] && set -x
  return "$_rc"
}

function _hostinger_reconcile_vault_cluster_store_impl() {
  local host ssh_target
  host="$(_hostinger_require_host)" || return 1
  ssh_target="${_HOSTINGER_SSH_USER}@${host}"

  local _lookup=""
  if ! _lookup=$(kubectl --context "${_HOSTINGER_KUBE_CONTEXT}" get crd clustersecretstores.external-secrets.io 2>&1); then
    [[ "${_lookup}" == *NotFound* ]] && { _HOSTINGER_STORE_SKIPPED=1; return 0; }
    printf '[k3s-hostinger] failed to look up ClusterSecretStore CRD: %s\n' "${_lookup}" >&2
    return 1
  fi

  if ! _lookup=$(kubectl --context "${_HOSTINGER_KUBE_CONTEXT}" -n secrets get deploy external-secrets 2>&1); then
    [[ "${_lookup}" == *NotFound* ]] && { _HOSTINGER_STORE_SKIPPED=1; return 0; }
    printf '[k3s-hostinger] failed to look up External Secrets deployment: %s\n' "${_lookup}" >&2
    return 1
  fi

  if [[ "${HUB_VAULT_USE_BRIDGE:-1}" == "1" ]]; then
    if declare -f tunnel_start >/dev/null 2>&1; then
      local _prev_tunnel_host="${TUNNEL_SSH_HOST:-}"
      # shellcheck disable=SC2034
      local TUNNEL_SCOPE=""
      # shellcheck disable=SC2034
      local TUNNEL_FORCE_HOST=1
      TUNNEL_SSH_HOST="${ssh_target}"
      _info "[k3s-hostinger] Ensuring reverse Vault tunnel to ${ssh_target}..."
      if declare -f tunnel_stop >/dev/null 2>&1; then
        tunnel_stop >/dev/null 2>&1 || true
      fi
      if ! _dry_guard "start Hostinger reverse Vault tunnel" tunnel_start; then
        TUNNEL_SSH_HOST="${_prev_tunnel_host}"
        return 1
      fi
      TUNNEL_SSH_HOST="${_prev_tunnel_host}"
      _dry_guard "wait for Hostinger tunnel port" _hostinger_wait_tunnel_port || return 1
    fi

    _info "[k3s-hostinger] Ensuring vault-bridge on ${ssh_target}..."
    _setup_vault_bridge "${ssh_target}" "${_HOSTINGER_SSH_KEY}" || return 1
    _info "[k3s-hostinger] Ensuring vault-bridge Service/Endpoints on ${_HOSTINGER_KUBE_CONTEXT}..."
    shopping_cart_create_vault_bridge || return 1
  else
    _info "[k3s-hostinger] HUB_VAULT_PROFILE=${HUB_VAULT_PROFILE:-hostinger}: using in-cluster Vault, skipping reverse tunnel + socat bridge"
  fi
  _info "[k3s-hostinger] Ensuring vault-token + ClusterSecretStore on ${_HOSTINGER_KUBE_CONTEXT}..."
  shopping_cart_apply_vault_token_and_cluster_secret_store || return 1
  if declare -f vault_seed_hub_into_context >/dev/null 2>&1; then
    _info "[k3s-hostinger] Seeding hub Vault data into ${_HOSTINGER_KUBE_CONTEXT}..."
    vault_seed_hub_into_context "${_HOSTINGER_KUBE_CONTEXT}" || return 1
  else
    _warn "[k3s-hostinger] vault_seed_hub_into_context not available — github/pat may not seed into the app Vault"
  fi
  _info "[k3s-hostinger] Forcing ExternalSecret reconcile on ${_HOSTINGER_KUBE_CONTEXT}..."
  shopping_cart_force_vault_secret_reconcile "${_HOSTINGER_KUBE_CONTEXT}" >/dev/null || return 1
  _info "[k3s-hostinger] Ensuring ghcr-pull-secret on ${_HOSTINGER_KUBE_CONTEXT}..."
  if ! APP_CONTEXT="${_HOSTINGER_KUBE_CONTEXT}" shopping_cart_provision_ghcr_pull_secret; then
    _warn "[k3s-hostinger] ghcr-pull-secret not provisioned on ${_HOSTINGER_KUBE_CONTEXT} (no valid GHCR PAT?) — shopping-cart pods may stay in ImagePullBackOff; set GHCR_PAT or store a PAT in Vault and re-run"
  fi
}

function _hostinger_seed_cve_reader() {
  (
    local recovery="${SCRIPT_DIR}/plugins/hub_recovery.sh"
    [[ -r "${recovery}" ]] || return 1
    # shellcheck source=/dev/null
    source "${recovery}"
    _hub_recovery_seed_app_cluster_reader k3d-k3d-cluster ubuntu-hostinger
  )
}

function _hostinger_ensure_cni_ipam_sweep() {
  local host ssh_user ssh_key src_dir remote_dir
  host="$(_hostinger_require_host)" || return 1
  ssh_user="${_HOSTINGER_SSH_USER}"
  ssh_key="${_HOSTINGER_SSH_KEY}"
  src_dir="${SCRIPT_DIR}/etc/hostinger"
  local -a ssh_opts=(-i "${ssh_key}" -o BatchMode=yes -o ConnectTimeout=10 -o StrictHostKeyChecking=accept-new)
  if _dry_run_active; then
    _info "DRY_RUN: would install the k3dm-cni-ipam-sweep timer on ${ssh_user}@${host}"
    return 0
  fi
  _info "[k3s-hostinger] Ensuring CNI IP reservation sweep timer on ${host}..."
  remote_dir="$(_run_command -- ssh "${ssh_opts[@]}" "${ssh_user}@${host}" 'mktemp -d /tmp/k3dm-cni-ipam.XXXXXX')" || return 1
  if [[ ! "${remote_dir}" =~ ^/tmp/k3dm-cni-ipam\.[A-Za-z0-9]+$ ]]; then
    printf 'ERROR: %s\n' "[k3s-hostinger] unexpected staging directory from ${host}: ${remote_dir}" >&2
    return 1
  fi
  _run_command -- scp "${ssh_opts[@]}" \
    "${src_dir}/k3dm-cni-ipam-sweep.sh" \
    "${src_dir}/k3dm-cni-ipam-sweep.service" \
    "${src_dir}/k3dm-cni-ipam-sweep.timer" \
    "${ssh_user}@${host}:${remote_dir}/" || return 1
  if ! _run_command -- ssh "${ssh_opts[@]}" "${ssh_user}@${host}" \
      "sudo -n install -m 0755 ${remote_dir}/k3dm-cni-ipam-sweep.sh /usr/local/sbin/k3dm-cni-ipam-sweep && sudo -n install -m 0644 ${remote_dir}/k3dm-cni-ipam-sweep.service ${remote_dir}/k3dm-cni-ipam-sweep.timer /etc/systemd/system/ && rm -rf -- ${remote_dir} && sudo -n systemctl daemon-reload && sudo -n systemctl enable --now k3dm-cni-ipam-sweep.timer"; then # agent-audit: remote-sudo
    printf 'ERROR: %s\n' "[k3s-hostinger] CNI IP reservation sweep install failed on ${host} — leaked reservations will refill the pod IP pool" >&2
    return 1
  fi
  _info "[k3s-hostinger] CNI IP reservation sweep timer enabled on ${host}"
}

function _provider_k3s_hostinger_deploy_cluster() {
  if [[ "${1:-}" == "-h" || "${1:-}" == "--help" ]]; then
    cat <<'HELP'
Usage: CLUSTER_PROVIDER=k3s-hostinger ./scripts/k3d-manager deploy_cluster

Install a single-node k3s app cluster on a pre-existing Hostinger VPS:
  1. SSH ready wait     — up to 120s
  2. k3sup install      — install k3s; merge kubeconfig as ubuntu-hostinger
  3. kubectl wait       — node Ready

The VPS is provisioned out-of-band (Hostinger panel) and is permanent; this
provider never creates or deletes the VM.

Config (env overrides; defaults in scripts/etc/hostinger/vars.sh):
  HOSTINGER_HOST       VPS host (default: srv1754834.hstgr.cloud)
  HOSTINGER_SSH_USER   SSH user (default: ubuntu)
  HOSTINGER_SSH_KEY    SSH private key path (default: ~/.ssh/hostinger)
HELP
    return 0
  fi

  local host ssh_user ssh_key
  host="$(_hostinger_require_host)" || return 1
  ssh_user="${_HOSTINGER_SSH_USER}"
  ssh_key="${_HOSTINGER_SSH_KEY}"

  if [[ ! -f "${ssh_key}" ]]; then
    printf 'ERROR: %s\n' "[k3s-hostinger] SSH key not found: ${ssh_key}" >&2
    return 1
  fi

  _hostinger_wait_for_ssh "${host}" "${ssh_user}" "${ssh_key}" || return 1
  _dry_guard "install k3s on Hostinger" _hostinger_k3sup_install "${host}" "${ssh_user}" "${ssh_key}" || return 1
  _dry_guard "merge Hostinger kubeconfig" _hostinger_merge_kubeconfig || return 1
  _dry_guard "point hub at Hostinger tunnel" _hostinger_point_hub_at_tunnel || return 1

  _info "[k3s-hostinger] Waiting for node to be Ready..."
  local attempts=0
  until kubectl --context "${_HOSTINGER_KUBE_CONTEXT}" get nodes 2>/dev/null | grep " Ready" >/dev/null; do
    (( ++attempts ))
    if (( attempts >= 60 )); then
      printf 'ERROR: %s\n' "[k3s-hostinger] Node did not become Ready after 300s" >&2
      return 1
    fi
    sleep 5
  done

  _info "[k3s-hostinger] Labeling node..."
  local node_name
  node_name=$(kubectl --context "${_HOSTINGER_KUBE_CONTEXT}" get nodes \
    --no-headers -o custom-columns=NAME:.metadata.name 2>/dev/null | head -n1)
  [[ -n "${node_name}" ]] && \
    kubectl --context "${_HOSTINGER_KUBE_CONTEXT}" label node "${node_name}" \
      k3d-manager/node-type=server --overwrite >/dev/null 2>&1 || true

  _info "[k3s-hostinger] Registering cluster with hub ArgoCD..."
  _dry_guard "register Hostinger cluster with hub" _hostinger_register_cluster || return 1
  _dry_guard "record Hostinger active provider" _acg_record_provider "k3s-hostinger"
  _hostinger_ensure_cni_ipam_sweep || return 1

  _info "[k3s-hostinger] Cluster ready."
  _info "[k3s-hostinger] Verify: kubectl --context ${_HOSTINGER_KUBE_CONTEXT} get nodes"
  _info "[k3s-hostinger] ArgoCD:  kubectl get secret cluster-${_HOSTINGER_KUBE_CONTEXT} -n ${ARGOCD_NAMESPACE:-cicd}"
}

function _provider_k3s_hostinger_destroy_cluster() {
  if [[ "${1:-}" == "-h" || "${1:-}" == "--help" ]]; then
    cat <<'HELP'
Usage: CLUSTER_PROVIDER=k3s-hostinger ./scripts/k3d-manager destroy_cluster --confirm

Uninstall k3s from the Hostinger VPS (the VM is permanent and is NOT deleted):
  1. Run k3s-uninstall.sh on the box via SSH
  2. Remove ubuntu-hostinger kubeconfig context
HELP
    return 0
  fi

  if [[ "${1:-}" != "--confirm" ]]; then
    printf 'ERROR: %s\n' "[k3s-hostinger] destroy_cluster requires --confirm" >&2
    return 1
  fi

  local host ssh_user ssh_key
  host="$(_hostinger_require_host)" || return 1
  ssh_user="${_HOSTINGER_SSH_USER}"
  ssh_key="${_HOSTINGER_SSH_KEY}"

  _info "[k3s-hostinger] Uninstalling k3s on ${ssh_user}@${host}..."
  local _uninstall_rc=0
  if _dry_run_active; then
    _info "DRY_RUN: would uninstall k3s on ${ssh_user}@${host}"
  else
    _run_command -- ssh -i "${ssh_key}" -o BatchMode=yes -o ConnectTimeout=10 -o StrictHostKeyChecking=accept-new "${ssh_user}@${host}" 'sudo sh -c "test -x /usr/local/bin/k3s-uninstall.sh && /usr/local/bin/k3s-uninstall.sh"' || _uninstall_rc=$?
  fi
  if [[ "${_uninstall_rc}" -eq 255 ]]; then
    printf 'ERROR: %s\n' "[k3s-hostinger] SSH to ${ssh_user}@${host} failed — cannot uninstall k3s" >&2
    return 1
  elif [[ "${_uninstall_rc}" -ne 0 ]]; then
    _info "[k3s-hostinger] k3s-uninstall.sh not present or returned ${_uninstall_rc} — skipping"
  fi

  _dry_guard "deregister Hostinger cluster from hub" _hostinger_deregister_cluster || true

  if kubectl config get-contexts "${_HOSTINGER_KUBE_CONTEXT}" >/dev/null 2>&1; then
    if _dry_run_active; then
      _info "DRY_RUN: would remove kubeconfig context ${_HOSTINGER_KUBE_CONTEXT}"
    else
      kubectl config delete-context "${_HOSTINGER_KUBE_CONTEXT}" >/dev/null 2>&1 || true
    fi
    _info "[k3s-hostinger] Removed kubeconfig context ${_HOSTINGER_KUBE_CONTEXT}"
  fi

  _dry_guard "remove Hostinger kubeconfig" rm -f "${_HOSTINGER_KUBECONFIG}"
  _dry_guard "remove Hostinger active-provider marker" _acg_unrecord_provider "k3s-hostinger"
  _info "[k3s-hostinger] k3s uninstalled; VPS preserved."
}

function _provider_k3s_hostinger_refresh_access_layer() {
  _hostinger_require_host >/dev/null || return 1
  _info "[k3s-hostinger] Refreshing edge only (cloudflared + port-forwards) — no GitOps reapply"
  _hostinger_refresh_access_layer || return 1
  _info "[k3s-hostinger] Edge refresh complete"
  printf '%s\n' "__WEBHOOK_SUCCESS__"
}

function _provider_k3s_hostinger_refresh_registration() {
  _hostinger_require_host >/dev/null || return 1
  if [[ "${K3DM_EXCLUSIVE_APP_CLUSTER:-false}" == "true" ]]; then
    printf 'ERROR: %s\n' "[k3s-hostinger] refresh_registration is additive-only; K3DM_EXCLUSIVE_APP_CLUSTER=true would strip the app-cluster role from the hub registration" >&2
    return 1
  fi
  if ! kubectl config get-contexts "${_HOSTINGER_KUBE_CONTEXT}" >/dev/null 2>&1; then
    if [[ ! -f "${_HOSTINGER_KUBECONFIG}" ]]; then
      printf 'ERROR: %s\n' "[k3s-hostinger] no ${_HOSTINGER_KUBE_CONTEXT} context and ${_HOSTINGER_KUBECONFIG} missing — copy it from the old hub first" >&2
      return 1
    fi
    _hostinger_merge_kubeconfig || return 1
  fi
  _hostinger_point_hub_at_tunnel || return 1
  _info "[k3s-hostinger] Refreshing ArgoCD registration only (additive) — no GitOps reapply, no edge changes"
  K3DM_EXCLUSIVE_APP_CLUSTER=false _hostinger_register_cluster || return 1
  _info "[k3s-hostinger] Registration refresh complete"
  printf '%s\n' "__WEBHOOK_SUCCESS__"
}

function _provider_k3s_hostinger_refresh_cluster() {
  _hostinger_require_host >/dev/null || return 1
  if [[ ! -f "${_HOSTINGER_KUBECONFIG}" ]]; then
    printf 'ERROR: %s\n' "[k3s-hostinger] saved kubeconfig ${_HOSTINGER_KUBECONFIG} missing — run deploy_cluster (/cluster-up) first" >&2
    return 1
  fi
  _info "[k3s-hostinger] Refreshing ${_HOSTINGER_KUBE_CONTEXT} kubeconfig + ArgoCD registration…"
  _hostinger_merge_kubeconfig || return 1
  _hostinger_point_hub_at_tunnel || return 1
  _hostinger_register_cluster || return 1
  _hostinger_seed_cve_reader || return 1
  if declare -f deploy_observability_acg >/dev/null 2>&1; then
    deploy_observability_acg "${_HOSTINGER_KUBE_CONTEXT}" || return 1
  fi
  APP_CLUSTER_NAME="${APP_CLUSTER_NAME:-${_HOSTINGER_KUBE_CONTEXT}}"
  export APP_CLUSTER_NAME
  _hostinger_reapply_gitops_applicationsets || return 1
  _hostinger_clear_stale_platform_tracking_ids || return 1
  _hostinger_reconcile_vault_cluster_store || return 1
  _hostinger_refresh_frontend_dns || return 1
  _hostinger_refresh_access_layer || return 1
  _hostinger_ensure_vault_unseal_watchdog || return 1
  _hostinger_ensure_cni_ipam_sweep || return 1
  if kubectl --context "${_HOSTINGER_KUBE_CONTEXT}" get --raw='/healthz' >/dev/null 2>&1; then
    _acg_record_provider "k3s-hostinger"
    _info "[k3s-hostinger] Refresh complete — ${_HOSTINGER_KUBE_CONTEXT} reachable"
    printf '%s\n' "__WEBHOOK_SUCCESS__"
  else
    printf 'ERROR: %s\n' "[k3s-hostinger] ${_HOSTINGER_KUBE_CONTEXT} still unreachable after refresh" >&2
    return 1
  fi
}
