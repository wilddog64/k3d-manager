#!/usr/bin/env bash
# scripts/plugins/observability.sh

# Source Vault plugin so _vault_exec/_vault_exec_stream/_vault_configure_secret_writer_role
# are available during deploy_observability (the dispatcher lazy-loads only this plugin).
VAULT_PLUGIN="$PLUGINS_DIR/vault.sh"
if [[ -r "$VAULT_PLUGIN" ]]; then
   # shellcheck disable=SC1090
   source "$VAULT_PLUGIN"
fi

_OBSERVABILITY_ETC_VARS="${SCRIPT_DIR}/etc/vars.sh"
if [[ -r "${_OBSERVABILITY_ETC_VARS}" ]]; then
   # shellcheck disable=SC1090
   source "${_OBSERVABILITY_ETC_VARS}"
fi

function deploy_observability() {
  _info "[observability] Deploying Hub observability stack..."
  local _appset="${SCRIPT_DIR}/etc/argocd/applicationsets/observability.yaml"
  local _hub_context="k3d-k3d-cluster"
  : "${ARGOCD_NAMESPACE:=cicd}"
  K3D_MANAGER_BRANCH="${K3D_MANAGER_BRANCH:-deploy/hub}"
  export K3D_MANAGER_BRANCH ARGOCD_NAMESPACE
  local _grafana_secret_manifest="${SCRIPT_DIR}/etc/argocd/platform-ops/grafana-admin-externalsecret.yaml"
  _kubectl create namespace monitoring --dry-run=client -o yaml | _kubectl apply -f - >/dev/null
  if [[ -f "${_grafana_secret_manifest}" ]]; then
    _kubectl apply -f "${_grafana_secret_manifest}" >/dev/null \
      && _info "[observability] Grafana admin credential ExternalSecret applied"
  fi
  _observability_apply_grafana_rotator
  _observability_install_prometheus_rotator
  # shellcheck disable=SC2016
  if envsubst '$ARGOCD_NAMESPACE $K3D_MANAGER_BRANCH' < "${_appset}" | _kubectl apply -f -; then
    _info "[observability] Hub ApplicationSet applied — ArgoCD will sync monitoring/trivy-system"
  else
    _err "[observability] Failed to apply Hub observability ApplicationSet"
    return 1
  fi

  local _dash_appset="${SCRIPT_DIR}/etc/argocd/applicationsets/grafana-dashboards-hub.yaml"
  # shellcheck disable=SC2016
  if envsubst '$ARGOCD_NAMESPACE $K3D_MANAGER_BRANCH' < "${_dash_appset}" | _kubectl apply -f -; then
    _info "[observability] Hub Grafana dashboard ApplicationSet applied"
  else
    _err "[observability] Failed to apply Hub Grafana dashboard ApplicationSet"
    return 1
  fi

  _observability_apply_argocd_dashboard "${_hub_context}"
  _deploy_promtail_acg "${_hub_context}"
  _observability_ensure_argocd_servicemonitors "${_hub_context}"
  _observability_ensure_apiserver_scrape_timeout "${_hub_context}"

  # Reading Alertmanager credentials is delegated to the shared helper.
  _observability_apply_alertmanager_config "${_hub_context}" || true

  local _rules_dir="${SCRIPT_DIR}/etc/prometheus/rules"
  if [[ -d "${_rules_dir}" ]]; then
    : "${CF_DOMAIN:=3ai-talk.org}"
    export CF_DOMAIN
    local _rule_file
    local _rules_applied=0
    for _rule_file in "${_rules_dir}"/*.yaml; do
      [[ -f "${_rule_file}" ]] || continue
      # shellcheck disable=SC2016
      if envsubst '$CF_DOMAIN' < "${_rule_file}" | _kubectl apply -f - >/dev/null; then
        _rules_applied=$((_rules_applied + 1))
      else
        _err "[observability] Failed to apply PrometheusRule ${_rule_file}"
        return 1
      fi
    done
    _info "[observability] ${_rules_applied} PrometheusRule file(s) applied from ${_rules_dir}/"
  fi

  if ! observability_apply_private_overlay; then
    _warn "[observability] Private monitoring overlay failed; bring-up continues"
  fi

  if ( _kubectl get application shopping-cart-rules -n cicd >/dev/null 2>&1 ); then
    _kubectl delete application shopping-cart-rules -n cicd >/dev/null \
      && _info "[observability] Removed stale shopping-cart-rules ArgoCD Application"
  fi

  local _istio_manifest="${SCRIPT_DIR}/etc/observability/istio.yaml"
  if [[ -f "${_istio_manifest}" ]]; then
    _kubectl apply -f "${_istio_manifest}" >/dev/null \
      && _info "[observability] Istio Gateway + VirtualServices applied (prometheus/grafana.shopping-cart.local)"
  fi

  _observability_ensure_alertmanager_login
  _observability_install_alertmanager_port_forward
  _observability_install_alertmanager_auth_proxy
  _observability_refresh_prometheus_auth_proxy
  _observability_assert_alertmanager_delivery "${_hub_context}"
}

function observability_apply_private_overlay() {
  local _wasx=0 _status=0
  case $- in *x*) _wasx=1; set +x ;; esac
  _observability_load_private_overlay || _status=$?
  (( _wasx )) && set -x
  return "${_status}"
}

function _observability_load_private_overlay() {
  local _overlay_dir="${K3DM_PRIVATE_OVERLAY_DIR:-${HOME}/.local/share/k3d-manager/overlay}/monitoring"
  local _file _checked _failed=0 _i
  local -a _files=() _documents=()

  for _file in "${_overlay_dir}"/*.yaml; do
    [[ -e "${_file}" || -L "${_file}" ]] || continue
    if ! _checked=$(_observability_check_overlay_file "${_file}"); then
      printf '%s: %s\n' "${_file##*/}" "${_checked}"
      return 1
    fi
    _files+=("${_file##*/}")
    _documents+=("${_checked}")
  done

  if (( ${#_files[@]} == 0 )); then
    printf '%s\n' 'no private overlay'
    return 0
  fi

  for (( _i = 0; _i < ${#_files[@]}; _i++ )); do
    if printf '%s\n' "${_documents[${_i}]}" | _kubectl --context k3d-k3d-cluster apply -f - >/dev/null 2>&1; then
      printf '%s applied\n' "${_files[${_i}]}"
    else
      printf '%s failed\n' "${_files[${_i}]}"
      _failed=1
    fi
  done
  return "${_failed}"
}

function _observability_check_overlay_file() {
  local _file="$1" _json _reason
  if [[ ! -f "${_file}" || -L "${_file}" ]]; then
    printf '%s' 'not a normal file'
    return 1
  fi
  if ! _json=$(yq eval-all -o=json -I=0 '[.]' "${_file}" 2>/dev/null); then
    printf '%s' 'not YAML'
    return 1
  fi
  _reason=$(printf '%s' "${_json}" | jq -er '
      if type != "array" or length == 0 or any(.[]; . == null) then "empty"
      elif any(.[]; (type != "object") or (.apiVersion != "monitoring.coreos.com/v1") or ((.kind != "Probe") and (.kind != "PrometheusRule"))) then "kind not allowed"
      elif any(.[]; .metadata.namespace != "monitoring") then "wrong namespace"
      elif any(.[]; .metadata.labels.release != "kube-prometheus-stack") then "label missing"
      elif any(.[]; ((.metadata.name | type) != "string") or (.metadata.name == "")) then "name missing"
      elif any(.[]; .kind == "Probe" and (((.spec.jobName | type) != "string") or (.spec.jobName == "") or (.spec.jobName | contains("blackbox")))) then "job name not allowed"
      else "ok" end' 2>/dev/null) || _reason='not YAML'
  if [[ "${_reason}" != 'ok' ]]; then
    printf '%s' "${_reason}"
    return 1
  fi
  printf '%s' "${_json}" | jq -r '.[] | tojson | "---\n" + .' 2>/dev/null
}

function _observability_apply_alertmanager_config() {
  local _wasx=0 _status=0
  case $- in *x*) _wasx=1; set +x ;; esac
  _observability_apply_alertmanager_config_impl "$@" || _status=$?
  (( _wasx )) && set -x
  return "${_status}"
}

function _observability_apply_alertmanager_config_impl() {
  local _context="$1" _label="${2:-}"
  _info "[observability] Reading Alertmanager credentials from Vault..."
  local _vault_addr="http://127.0.0.1:18200"
  local _vault_token
  _vault_token=$(_kubectl get secret vault-root -n secrets \
    --context k3d-k3d-cluster -o jsonpath='{.data.root_token}' | base64 --decode)

  local _am_creds _vault_hdr
  _vault_hdr=$(mktemp)
  printf 'X-Vault-Token: %s\n' "${_vault_token}" > "${_vault_hdr}"
  if ! _am_creds=$(curl -sf \
      --header "@${_vault_hdr}" \
      "${_vault_addr}/v1/secret/data/k3d-manager/alertmanager" 2>/dev/null \
      | python3 -c "import json,sys; d=json.load(sys.stdin)['data']['data']; \\
        v=[d['gmail_from'],d['gmail_app_pw'],d['sms_gateway']]; all(v) or sys.exit(1); print('|'.join(v))" 2>/dev/null); then
    _am_creds=""
  fi
  if [[ -z "${_am_creds}" ]]; then
    rm -f "${_vault_hdr}"
    _warn "[observability] Alertmanager Vault secret not found — skipping SMS config${_label}"
    _warn "[observability] Run: make alertmanager-secret to configure"
    return 1
  fi

  local _gmail_from _gmail_app_pw _sms_gateway _rest
  _gmail_from="${_am_creds%%|*}"
  _rest="${_am_creds#*|}"
  _gmail_app_pw="${_rest%%|*}"
  _sms_gateway="${_rest##*|}"

  local _am_tmpl="${SCRIPT_DIR}/etc/prometheus/alertmanager.yaml.tmpl"
  local _am_config _slack_url="" _slack_json
  # shellcheck disable=SC2016
  _am_config=$(ALERTMANAGER_GMAIL_FROM="${_gmail_from}" \
    ALERTMANAGER_GMAIL_APP_PW="${_gmail_app_pw}" \
    ALERTMANAGER_SMS_GATEWAY="${_sms_gateway}" \
    envsubst '${ALERTMANAGER_GMAIL_FROM} ${ALERTMANAGER_GMAIL_APP_PW} ${ALERTMANAGER_SMS_GATEWAY}' \
    < "${_am_tmpl}") || _am_config=""
  if [[ -z "${_am_config}" ]]; then
    rm -f "${_vault_hdr}"
    _warn "[observability] Alertmanager config could not be rendered${_label}; the old one stays"
    return 1
  fi
  if [[ "${_context}" == 'k3d-k3d-cluster' ]]; then
    local _slack_block_tmpl _slack_block _with_slack
    if _slack_json=$(curl -sf \
        --header "@${_vault_hdr}" \
        "${_vault_addr}/v1/secret/data/k3d-manager/alertmanager-slack" 2>/dev/null); then
      _slack_url=$(printf '%s' "${_slack_json}" | python3 -c 'import json,re,sys; d=json.load(sys.stdin).get("data",{}).get("data",{}); v=d.get("url", ""); sys.stdout.write(v) if isinstance(v,str) and re.fullmatch(r"https://hooks\.slack\.com/services/[A-Za-z0-9/_-]+", v, flags=re.ASCII) else sys.exit(1)' 2>/dev/null || true)
    fi
    if [[ -z "${_slack_url}" ]]; then
      _warn "[observability] Vault secret secret/k3d-manager/alertmanager-slack missing or invalid; critical and urgent alerts will use mail and text message only"
    else
      _slack_block_tmpl="${SCRIPT_DIR}/etc/prometheus/alertmanager-urgent-slack.yaml.tmpl"
      # shellcheck disable=SC2016
      _slack_block=$(ALERTMANAGER_SLACK_URL="${_slack_url}" envsubst '${ALERTMANAGER_SLACK_URL}' < "${_slack_block_tmpl}") || _slack_block=""
      _with_slack=$(ALERTMANAGER_SLACK_BLOCK="${_slack_block}" python3 -c 'import os,sys; config=sys.stdin.read(); marker="    # slack for urgent alerts"; block=os.environ["ALERTMANAGER_SLACK_BLOCK"]; count=config.count(marker); candidate=config.replace(marker, block) if count == 2 else ""; sys.stdout.write(candidate) if candidate.count("slack_configs:") == 2 and marker not in candidate else sys.exit(1)' <<< "${_am_config}") || _with_slack=""
      if [[ -n "${_with_slack}" ]]; then
        _am_config="${_with_slack}"
      else
        _warn "[observability] The Slack block could not be rendered; critical and urgent alerts will use mail and text message only"
      fi
    fi
  fi
  rm -f "${_vault_hdr}"
  local _am_tmpfile
  _am_tmpfile=$(mktemp)
  printf '%s' "${_am_config}" > "${_am_tmpfile}"
  if ! _kubectl create secret generic alertmanager-smtp-secret \
    --context "${_context}" \
    -n monitoring \
    --from-file=alertmanager.yaml="${_am_tmpfile}" \
    --dry-run=client -o yaml | _kubectl apply --context "${_context}" -f - >/dev/null; then
    rm -f "${_am_tmpfile}"
    _warn "[observability] Alertmanager config secret was NOT applied${_label} (${_context}); the old one stays"
    return 1
  fi
  rm -f "${_am_tmpfile}"
  _info "[observability] Alertmanager config secret applied${_label} (${_context})"
}

function observability_alertmanager_config() {
  if (( $# > 1 )); then
    _err "[observability] alertmanager config context must be k3d-k3d-cluster or ubuntu-hostinger"
    return 2
  fi
  local _requested_context="${1:-k3d-k3d-cluster}"
  case "${_requested_context}" in
    ''|k3d-k3d-cluster)
      _observability_apply_alertmanager_config "k3d-k3d-cluster"
      ;;
    ubuntu-hostinger)
      _observability_apply_alertmanager_config "ubuntu-hostinger" " on Hostinger"
      ;;
    *)
      _err "[observability] alertmanager config context must be k3d-k3d-cluster or ubuntu-hostinger"
      return 2
      ;;
  esac
}

function _observability_seed_grafana_if_absent() {
  local vault_ns="${1:-secrets}" vault_release="${2:-vault}"
  local mount="secret" path="observability/grafana"
  local check_cmd
  printf -v check_cmd 'vault kv get -mount=%q %q >/dev/null 2>&1' "${mount}" "${path}"
  if _vault_exec --no-exit "${vault_ns}" "${check_cmd}" "${vault_release}" >/dev/null 2>&1; then
    _info "[observability] Grafana admin credential already present in Vault; skipping seed"
    return 0
  fi
  local password
  local _wasx=0
  case $- in *x*) _wasx=1; set +x;; esac
  password="$(head -c 24 /dev/urandom | od -An -tx1 | tr -d ' \n')"
  if [[ -z "${password}" ]]; then
    (( _wasx )) && set -x
    _err "[observability] failed to generate Grafana admin password"
    return 1
  fi
  local put_cmd
  printf -v put_cmd 'vault kv put -mount=%q %q username=%q password=%q >/dev/null && echo SEEDED' \
    "${mount}" "${path}" "admin" "${password}"
  printf '%s\n' "${put_cmd}" \
    | _no_trace _vault_exec_stream --no-exit --stdin "${vault_ns}" "${vault_release}" -- sh -s >/dev/null
  local _seed_rc=$?
  (( _wasx )) && set -x
  if (( _seed_rc == 0 )); then
    _info "[observability] Seeded Grafana admin credential in Vault (fresh password)"
  else
    _err "[observability] failed to seed Grafana admin credential in Vault"
    return 1
  fi
}

function observability_seed_grafana() {
  local vault_ns="${1:-secrets}" vault_release="${2:-vault}"
  _vault_login "${vault_ns}" "${vault_release}"
  _observability_seed_grafana_if_absent "${vault_ns}" "${vault_release}"
}

function _observability_apply_grafana_rotator() {
  _vault_login "secrets" "vault"
  _observability_seed_grafana_if_absent "secrets" "vault" \
    || _err "[observability] Grafana credential seed skipped/failed"
  local manifest="${SCRIPT_DIR}/etc/argocd/platform-ops/grafana-credential-rotator.yaml"
  [[ -f "${manifest}" ]] || { _err "[observability] Grafana rotator manifest missing: ${manifest}"; return 1; }
  _kubectl apply -f "${manifest}" >/dev/null || return 1
  _info "[observability] Grafana monthly credential rotator applied"
  if declare -f _vault_configure_secret_writer_role >/dev/null 2>&1; then
    _vault_configure_secret_writer_role "secrets" "vault" \
      "grafana-credential-rotator" "monitoring" "secret" "observability/grafana" \
      "grafana-rotation" "grafana-rotation" \
      || { _err "[observability] failed to configure Grafana rotation Vault role"; return 1; }
  fi
}

function observability_install_prometheus_rotator() {
  _observability_install_prometheus_rotator "$@"
}

function _observability_python3_path() {
  if [[ -n "${K3DM_PYTHON3_PATH:-}" && -x "${K3DM_PYTHON3_PATH}" ]]; then
    printf '%s\n' "${K3DM_PYTHON3_PATH}"
    return 0
  fi
  local _candidate
  for _candidate in \
    /opt/homebrew/opt/python@3.14/bin/python3.14 \
    /opt/homebrew/bin/python3 \
    /usr/local/bin/python3 \
    /usr/bin/python3; do
    if [[ -x "${_candidate}" ]]; then
      printf '%s\n' "${_candidate}"
      return 0
    fi
  done
  command -v python3
}

function _observability_launchd_reload() {
  local _label="$1" _plist="$2"
  local _domain _tries _wait
  _domain="gui/$(id -u)"
  _tries="${K3DM_LAUNCHD_BOOTSTRAP_TRIES:-10}"
  _wait="${K3DM_LAUNCHD_BOOTSTRAP_WAIT:-0.5}"
  local _attempt _rc=0
  launchctl bootout "${_domain}/${_label}" 2>/dev/null || true
  for (( _attempt = 1; _attempt <= _tries; _attempt++ )); do
    if launchctl bootstrap "${_domain}" "${_plist}"; then
      return 0
    else
      _rc=$?
    fi
    if (( _attempt < _tries )); then
      sleep "${_wait}"
    fi
  done
  _err "[observability] Failed to bootstrap ${_label} after ${_tries} attempts (exit ${_rc})"
}

function _observability_install_prometheus_rotator() {
  if ! _is_mac; then
    return 0
  fi
  if ! command -v launchctl >/dev/null 2>&1 || ! command -v kubectl >/dev/null 2>&1; then
    _warn "[observability] launchctl or kubectl not available — skipping Prometheus rotator"
    return 0
  fi
  local _plist_template="${SCRIPT_DIR}/etc/launchd/com.k3d-manager.prometheus-credential-rotator.plist.tmpl"
  local _plist="${HOME}/Library/LaunchAgents/com.k3d-manager.prometheus-credential-rotator.plist"
  [[ -f "${_plist_template}" ]] || return 0
  mkdir -p "$(dirname "${_plist}")"
  sed \
    -e "s|{{K3D_MANAGER_PATH}}|${SCRIPT_DIR}/k3d-manager|g" \
    -e "s|{{HOME}}|${HOME}|g" \
    "${_plist_template}" > "${_plist}"
  if [[ "${K3DM_AGENT_LOAD:-1}" != 0 ]]; then
    _observability_launchd_reload "com.k3d-manager.prometheus-credential-rotator" "${_plist}"
  fi
  _info "[observability] Prometheus credential rotator installed"
}

function _observability_install_alertmanager_port_forward() {
  if ! _is_mac; then
    return 0
  fi

  if ! command -v launchctl >/dev/null 2>&1 || ! command -v kubectl >/dev/null 2>&1; then
    _warn "[observability] launchctl or kubectl not available — skipping Alertmanager port-forward"
    return 0
  fi

  local _plist_template="${SCRIPT_DIR}/etc/launchd/com.k3d-manager.alertmanager-port-forward.plist.tmpl"
  local _plist="${HOME}/Library/LaunchAgents/com.k3d-manager.alertmanager-port-forward.plist"
  if [[ ! -f "${_plist_template}" ]]; then
    _warn "[observability] Alertmanager port-forward template missing — skipping"
    return 0
  fi

  mkdir -p "$(dirname "${_plist}")"
  sed \
    -e "s|{{KUBECTL_PATH}}|$(command -v kubectl)|g" \
    -e "s|{{HOME}}|${HOME}|g" \
    "${_plist_template}" > "${_plist}"
  _observability_launchd_reload "com.k3d-manager.alertmanager-port-forward" "${_plist}"
  _info "[observability] Alertmanager port-forward agent installed — raw backend stays open on port 19093"
}

function _observability_alertmanager_port_forward_plist() {
  printf '%s/Library/LaunchAgents/com.k3d-manager.alertmanager-port-forward.plist\n' "${HOME}"
}

function _observability_alertmanager_auth_proxy_plist() {
  printf '%s/Library/LaunchAgents/com.k3d-manager.alertmanager-auth-proxy.plist\n' "${HOME}"
}

function _observability_port_listening() {
  local port="${1:-}"
  command -v lsof >/dev/null 2>&1 \
    && lsof -nP -iTCP:"${port}" -sTCP:LISTEN >/dev/null 2>&1
}

function _observability_normalize_layer() {
  case "${1:-2}" in
    1) printf '1\n' ;;
    2|"") printf '2\n' ;;
    *) printf '2\n' ;;
  esac
}

function _observability_workload_in_keep_list() {
  local _name="$1" _keep="$2"
  case " ${_keep} " in
    *" ${_name} "*) return 0 ;;
    *) return 1 ;;
  esac
}

function _observability_wait_for_port() {
  local port="${1:-}"
  local _attempt
  for _attempt in 1 2 3 4 5; do
    if _observability_port_listening "${port}"; then
      return 0
    fi
    sleep 1
  done
  return 1
}

function _observability_alertmanager_auth_file() {
  printf '%s/.local/share/k3d-manager/alertmanager-basic-auth.env\n' "${HOME}"
}

function _observability_prometheus_auth_file() {
  printf '%s/.local/share/k3d-manager/prometheus-basic-auth.env\n' "${HOME}"
}

function _observability_vault_reachable() {
  local _hdr="$1"
  curl -sf --max-time 5 --header "@${_hdr}" \
    "http://127.0.0.1:18200/v1/sys/health?standbyok=true&perfstandbyok=true" >/dev/null 2>&1
}

function _observability_seed_prometheus_vault_entry() {
  local _vault_addr="http://127.0.0.1:18200" _vault_token _vault_hdr _payload _rc=0
  _vault_token=$(_kubectl get secret vault-root -n secrets \
    --context k3d-k3d-cluster -o jsonpath='{.data.root_token}' | base64 --decode)
  _vault_hdr=$(mktemp) && chmod 0600 "${_vault_hdr}"
  printf 'X-Vault-Token: %s\n' "${_vault_token}" > "${_vault_hdr}"
  _payload=$(_observability_prometheus_vault_payload "${_PROM_BASIC_AUTH_PASSWORD}" "${_PROM_BASIC_AUTH_BCRYPT}") || _payload=""
  if [[ -z "${_payload}" ]]; then
    rm -f "${_vault_hdr}"
    _err "[observability] could not build the Prometheus login for Vault"
    return 1
  fi
  printf '%s' "${_payload}" | curl -sf --header "@${_vault_hdr}" --header 'Content-Type: application/json' \
    --request POST --data-binary @- \
    "${_vault_addr}/v1/secret/data/k3d-manager/prometheus-basic-auth" >/dev/null || _rc=1
  rm -f "${_vault_hdr}"
  return "${_rc}"
}

function _observability_ensure_prometheus_login() {
  local _auth_file _vault_token _vault_hdr _prom_creds
  _auth_file="$(_observability_prometheus_auth_file)"
  _vault_token=$(_kubectl get secret vault-root -n secrets \
    --context k3d-k3d-cluster -o jsonpath='{.data.root_token}' | base64 --decode)
  _vault_hdr=$(mktemp) && chmod 0600 "${_vault_hdr}"
  printf 'X-Vault-Token: %s\n' "${_vault_token}" > "${_vault_hdr}"

  if ! _prom_creds=$(curl -sf \
      --header "@${_vault_hdr}" \
      "http://127.0.0.1:18200/v1/secret/data/k3d-manager/prometheus-basic-auth" 2>/dev/null \
      | python3 -c "import json,sys; d=json.load(sys.stdin)['data']['data']; \
        print(d['user']+'|'+d['password'])" 2>/dev/null); then
    _prom_creds=""
  fi

  if [[ -z "${_prom_creds}" ]]; then
    if ! _observability_vault_reachable "${_vault_hdr}"; then
      _warn "[observability] Prometheus Vault credentials unreadable — Vault is unreachable; not reseeding"
      rm -f "${_vault_hdr}"
      return 0
    fi
    _warn "[observability] Prometheus credentials absent from Vault — reseeding the canonical entry"
    local _recovered_user="" _recovered_password=""
    if [[ -r "${_auth_file}" ]]; then
      _recovered_user=$(sed -n 's/^PROMETHEUS_BASIC_AUTH_USER=//p' "${_auth_file}" | head -1)
      _recovered_password=$(sed -n 's/^PROMETHEUS_BASIC_AUTH_PASSWORD=//p' "${_auth_file}" | head -1)
    fi
    if [[ -n "${_recovered_password}" && "${_recovered_password}" != "password" ]]; then
      _PROM_BASIC_AUTH_PASSWORD="${_recovered_password}"
      _PROM_BASIC_AUTH_BCRYPT="$(printf '%s' "${_PROM_BASIC_AUTH_PASSWORD}" | htpasswd -niBC 12 admin | cut -d: -f2-)"
      if [[ -z "${_PROM_BASIC_AUTH_BCRYPT}" ]]; then
        _err "[observability] failed to rebcrypt the recovered Prometheus password"
        rm -f "${_vault_hdr}"
        return 1
      fi
      _info "[observability] recovered the Prometheus password from the local cache; not rotating"
    else
      if ! _observability_generate_prometheus_basic_auth; then
        rm -f "${_vault_hdr}"
        return 1
      fi
      _warn "[observability] no recoverable Prometheus password — generated a new one; saved logins will stop working"
    fi
    if ! _observability_seed_prometheus_vault_entry; then
      _err "[observability] could not reseed k3d-manager/prometheus-basic-auth in Vault"
      rm -f "${_vault_hdr}"
      return 1
    fi
    _prom_creds="${_recovered_user:-admin}|${_PROM_BASIC_AUTH_PASSWORD}"
  fi

  rm -f "${_vault_hdr}"

  local _prom_user _prom_password
  _prom_user="${_prom_creds%%|*}"
  _prom_password="${_prom_creds#*|}"
  mkdir -p "$(dirname "${_auth_file}")"
  cat > "${_auth_file}" <<EOF
PROMETHEUS_BASIC_AUTH_USER=${_prom_user}
PROMETHEUS_BASIC_AUTH_PASSWORD=${_prom_password}
PROMETHEUS_BACKEND_URL=http://127.0.0.1:19091
EOF
  chmod 600 "${_auth_file}"
  _info "[observability] Prometheus login credentials ready (${_auth_file})"
}

function _observability_ensure_alertmanager_login() {
  local _auth_file
  _auth_file="$(_observability_alertmanager_auth_file)"

  local _vault_addr="http://127.0.0.1:18200"
  local _vault_token
  _vault_token=$(_kubectl get secret vault-root -n secrets \
    --context k3d-k3d-cluster -o jsonpath='{.data.root_token}' | base64 --decode)

  local _vault_hdr
  _vault_hdr=$(mktemp)
  printf 'X-Vault-Token: %s\n' "${_vault_token}" > "${_vault_hdr}"

  local _am_creds
  if ! _am_creds=$(curl -sf \
      --header "@${_vault_hdr}" \
      "${_vault_addr}/v1/secret/data/k3d-manager/alertmanager-basic-auth" 2>/dev/null \
      | python3 -c "import json,sys; d=json.load(sys.stdin)['data']['data']; \
        print(d['user']+'|'+d['password'])" 2>/dev/null); then
    _am_creds=""
  fi

  if [[ -z "${_am_creds}" ]]; then
    local _am_user="admin"
    local _am_password
    _am_password=$(python3 -c 'import secrets; print(secrets.token_hex(16))')
    local _am_payload
    _info "[observability] Ensuring Alertmanager basic auth secret exists in Vault."
    _am_payload=$(printf '%s' "${_am_password}" | python3 -c 'import json,sys; user=sys.argv[1]; password=sys.stdin.read(); print(json.dumps({"data": {"user": user, "password": password}}))' "$_am_user") || _am_payload=""
    if [[ -n "${_am_payload}" ]] && printf '%s' "${_am_payload}" | curl -sf \
        --header "@${_vault_hdr}" \
        --header 'Content-Type: application/json' \
        --request POST \
        --data-binary @- \
        "${_vault_addr}/v1/secret/data/k3d-manager/alertmanager-basic-auth" >/dev/null; then
      for _attempt in 1 2 3; do
        if _am_creds=$(curl -sf \
            --header "@${_vault_hdr}" \
            "${_vault_addr}/v1/secret/data/k3d-manager/alertmanager-basic-auth" 2>/dev/null \
            | python3 -c "import json,sys; d=json.load(sys.stdin)['data']['data']; \
              print(d['user']+'|'+d['password'])" 2>/dev/null); then
          break
        fi
        sleep 1
      done
    else
      _warn "[observability] Failed to create Alertmanager login secret in Vault — using generated local credentials for this run"
      _am_creds="${_am_user}|${_am_password}"
    fi

    if [[ -z "${_am_creds}" ]]; then
      _warn "[observability] Failed to retrieve Alertmanager login secret after creation attempt — using generated local credentials for this run"
      _am_creds="${_am_user}|${_am_password}"
    fi
  fi
  rm -f "${_vault_hdr}"

  local _am_user _am_password _rest
  _am_user="${_am_creds%%|*}"
  _rest="${_am_creds#*|}"
  _am_password="${_rest}"

  mkdir -p "$(dirname "${_auth_file}")"
  cat > "${_auth_file}" <<EOF
ALERTMANAGER_BASIC_AUTH_USER=${_am_user}
ALERTMANAGER_BASIC_AUTH_PASSWORD=${_am_password}
ALERTMANAGER_BACKEND_URL=http://127.0.0.1:19093
EOF
  chmod 600 "${_auth_file}"
  _info "[observability] Alertmanager login credentials ready (${_auth_file})"
}

function _observability_install_alertmanager_auth_proxy() {
  if ! _is_mac; then
    return 0
  fi

  if ! command -v launchctl >/dev/null 2>&1 || ! command -v python3 >/dev/null 2>&1; then
    _warn "[observability] launchctl or python3 not available — skipping Alertmanager auth proxy"
    return 0
  fi

  local _auth_file
  _auth_file="$(_observability_alertmanager_auth_file)"
  if [[ ! -f "${_auth_file}" ]]; then
    _warn "[observability] Alertmanager auth file missing — skipping auth proxy"
    return 0
  fi

  local _plist_template="${SCRIPT_DIR}/etc/launchd/com.k3d-manager.alertmanager-auth-proxy.plist.tmpl"
  local _plist="${HOME}/Library/LaunchAgents/com.k3d-manager.alertmanager-auth-proxy.plist"
  if [[ ! -f "${_plist_template}" ]]; then
    _warn "[observability] Alertmanager auth proxy template missing — skipping"
    return 0
  fi

  mkdir -p "$(dirname "${_plist}")"
  sed \
    -e "s|{{PYTHON3_PATH}}|$(_observability_python3_path)|g" \
    -e "s|{{ALERTMANAGER_PROXY_BIN}}|${SCRIPT_DIR}/../bin/alertmanager-auth-proxy|g" \
    -e "s|{{ALERTMANAGER_AUTH_FILE}}|${_auth_file}|g" \
    -e "s|{{HOME}}|${HOME}|g" \
    "${_plist_template}" > "${_plist}"
  _observability_launchd_reload "com.k3d-manager.alertmanager-auth-proxy" "${_plist}"
  _info "[observability] Alertmanager auth proxy installed — localhost:9093 now requires login"
}

function _observability_install_prometheus_auth_proxy() {
  local _strict="${1:-0}"
  if ! _is_mac; then
    [[ "${_strict}" != 1 ]] || { _warn "[observability] Prometheus auth proxy requires macOS"; return 1; }
    return 0
  fi
  if ! command -v python3 >/dev/null 2>&1; then
    [[ "${_strict}" != 1 ]] || { _warn "[observability] python3 not available — cannot install Prometheus auth proxy"; return 1; }
    _warn "[observability] launchctl or python3 not available — skipping Prometheus auth proxy"
    return 0
  fi
  if [[ "${K3DM_AGENT_LOAD:-}" != 0 ]] && ! command -v launchctl >/dev/null 2>&1; then
    [[ "${_strict}" != 1 ]] || { _warn "[observability] launchctl not available — cannot load Prometheus auth proxy"; return 1; }
    _warn "[observability] launchctl or python3 not available — skipping Prometheus auth proxy"
    return 0
  fi

  local _auth_file _plist_template _plist
  _auth_file="$(_observability_prometheus_auth_file)"
  if [[ ! -f "${_auth_file}" ]]; then
    [[ "${_strict}" != 1 ]] || { _warn "[observability] Prometheus auth file missing"; return 1; }
    _warn "[observability] Prometheus auth file missing — skipping auth proxy"
    return 0
  fi
  _plist_template="${SCRIPT_DIR}/etc/launchd/com.k3d-manager.prometheus-auth-proxy.plist.tmpl"
  _plist="${HOME}/Library/LaunchAgents/com.k3d-manager.prometheus-auth-proxy.plist"
  if [[ ! -f "${_plist_template}" ]]; then
    [[ "${_strict}" != 1 ]] || { _warn "[observability] Prometheus auth proxy template missing"; return 1; }
    _warn "[observability] Prometheus auth proxy template missing — skipping"
    return 0
  fi

  if ! mkdir -p "$(dirname "${_plist}")"; then
    _warn "[observability] Prometheus auth proxy LaunchAgents directory could not be created"
    return 1
  fi
  if ! sed \
    -e "s|{{PYTHON3_PATH}}|$(_observability_python3_path)|g" \
    -e "s|{{PROMETHEUS_PROXY_BIN}}|${SCRIPT_DIR}/../bin/prometheus-auth-proxy|g" \
    -e "s|{{PROMETHEUS_AUTH_FILE}}|${_auth_file}|g" \
    -e "s|{{HOME}}|${HOME}|g" \
    "${_plist_template}" > "${_plist}"; then
    _warn "[observability] Prometheus auth proxy plist could not be written"
    return 1
  fi
  if [[ "${K3DM_AGENT_LOAD:-}" != 0 ]]; then
    _observability_launchd_reload "com.k3d-manager.prometheus-auth-proxy" "${_plist}"
  fi
  _info "[observability] Prometheus auth proxy installed — localhost:19090 now requires login"
}

function observability_install_prometheus_auth_proxy() {
  _observability_install_prometheus_auth_proxy 1
}

function _observability_refresh_prometheus_auth_proxy() {
  if ! _observability_ensure_prometheus_login; then
    _warn "[observability] Prometheus login unavailable; auth proxy not refreshed"
    return 1
  fi
  _observability_install_prometheus_auth_proxy
}

function _observability_restore_alertmanager_access_layer() {
  if ! _is_mac; then
    return 0
  fi

  if ! command -v launchctl >/dev/null 2>&1 || ! command -v kubectl >/dev/null 2>&1; then
    return 0
  fi

  local _port_forward_plist _auth_proxy_plist _auth_file _needs_restore=0
  _port_forward_plist="$(_observability_alertmanager_port_forward_plist)"
  _auth_proxy_plist="$(_observability_alertmanager_auth_proxy_plist)"
  _auth_file="$(_observability_alertmanager_auth_file)"

  [[ -f "${_port_forward_plist}" ]] || _needs_restore=1
  [[ -f "${_auth_proxy_plist}" ]] || _needs_restore=1
  _observability_port_listening 19093 || _needs_restore=1
  _observability_port_listening 9093 || _needs_restore=1

  if [[ "${_needs_restore}" -eq 0 ]]; then
    return 0
  fi

  _info "[observability] Alertmanager access layer missing — reinstalling local port-forward and auth proxy"
  if [[ ! -f "${_auth_file}" ]]; then
    _observability_ensure_alertmanager_login || true
  fi
  _observability_install_alertmanager_port_forward || true
  _observability_install_alertmanager_auth_proxy || true
  _observability_wait_for_port 19093 || true
  _observability_wait_for_port 9093 || true
}

function _observability_acg_context() {
  local context="${1:-}"

  if [[ -n "${context}" ]]; then
    printf '%s\n' "${context}"
    return 0
  fi

  if declare -f _acg_provider_context >/dev/null 2>&1 && \
      declare -f _acg_resolve_provider >/dev/null 2>&1; then
    context="$(_acg_provider_context "$(_acg_resolve_provider)" 2>/dev/null || true)"
  fi

  printf '%s\n' "${context:-ubuntu-k3s}"
}

function _observability_ensure_namespace() {
  local context
  context="$(_observability_acg_context "${1:-}")"
  local namespace="${2:-monitoring}"

  _kubectl create namespace "${namespace}" \
    --context "${context}" \
    --dry-run=client -o yaml | _kubectl apply --context "${context}" -f - >/dev/null
}

function _observability_assert_alertmanager_delivery() {
  local _context="$1"
  local _cr _configured
  _cr="$(_kubectl --no-exit get alertmanager -n monitoring --context "${_context}" \
    -o jsonpath='{.items[0].metadata.name}' 2>/dev/null || true)"
  if [[ -z "${_cr}" ]]; then
    return 0
  fi
  _configured="$(_kubectl --no-exit get alertmanager "${_cr}" -n monitoring --context "${_context}" \
    -o jsonpath='{.spec.configSecret}' 2>/dev/null || true)"
  if [[ -z "${_configured}" ]]; then
    return 0
  fi
  if _kubectl --no-exit get secret "${_configured}" -n monitoring --context "${_context}" \
      >/dev/null 2>&1; then
    _info "[observability] Alertmanager ${_cr} config secret ${_configured} present on ${_context}"
    return 0
  fi
  _err "[observability] Alertmanager ${_cr} on ${_context} references configSecret ${_configured}, which does not exist"
  _err "[observability] The Prometheus Operator falls back to route.receiver=null and DISCARDS EVERY ALERT"
  _err "[observability] Seed the credentials first: make alertmanager-secret"
  return 1
}

function deploy_observability_acg() {
  _info "[observability] Deploying ACG observability stack..."
  local _appset="${SCRIPT_DIR}/etc/argocd/applicationsets/observability-acg.yaml"
  : "${ARGOCD_NAMESPACE:=cicd}"
  K3D_MANAGER_BRANCH="${K3D_MANAGER_BRANCH:-deploy/hub}"
  local _app_context
  _app_context="$(_observability_acg_context "${1:-}")"
  export K3D_MANAGER_BRANCH ARGOCD_NAMESPACE
  if ! declare -f _argocd_retire_legacy_observability_acg_apps >/dev/null 2>&1; then
    # shellcheck source=/dev/null
    source "${SCRIPT_DIR}/plugins/argocd.sh" || return 1
  fi
  if ! declare -f _argocd_retire_legacy_observability_acg_apps >/dev/null 2>&1; then
    _err "[observability] Cannot load legacy observability Application retirement helper"
    return 1
  fi
  _argocd_retire_legacy_observability_acg_apps || return 1
  # shellcheck disable=SC2016
  if envsubst '$ARGOCD_NAMESPACE $K3D_MANAGER_BRANCH' < "${_appset}" | _kubectl apply -f -; then
    _info "[observability] ACG ApplicationSet applied — ArgoCD will sync monitoring/trivy-system on ${_app_context}"
  else
    _err "[observability] Failed to apply ACG observability ApplicationSet"
    return 1
  fi

  local _dash_appset="${SCRIPT_DIR}/etc/argocd/applicationsets/grafana-dashboards-acg.yaml"
  # shellcheck disable=SC2016
  if envsubst '$ARGOCD_NAMESPACE $K3D_MANAGER_BRANCH' < "${_dash_appset}" | _kubectl apply -f -; then
    _info "[observability] App-cluster Grafana dashboard ApplicationSet applied"
  else
    _err "[observability] Failed to apply app-cluster Grafana dashboard ApplicationSet"
    return 1
  fi

  _observability_ensure_namespace "${_app_context}" monitoring
  _info "[observability] Ensured monitoring namespace exists on ${_app_context}"
  _observability_remove_argocd_dashboard "${_app_context}"

  _observability_apply_alertmanager_config "${_app_context}" " on ACG" || true
  _prometheus_acg_web_config_secret "${_app_context}"
  _deploy_pushgateway_acg "${_app_context}"
  _deploy_promtail_acg "${_app_context}"
  _observability_ensure_alertmanager_login
  _observability_install_alertmanager_port_forward
  _observability_install_alertmanager_auth_proxy
  if ! (set +e; _observability_refresh_prometheus_auth_proxy); then
    _warn "[observability] Prometheus auth proxy refresh failed; continuing with the generated web config"
  fi
  _observability_assert_alertmanager_delivery "${_app_context}"
}

function _deploy_pushgateway_acg() {
  local _app_context
  _app_context="$(_observability_acg_context "${1:-}")"
  _info "[observability] Deploying Prometheus Pushgateway on ${_app_context}..."
  if ! command -v helm >/dev/null 2>&1; then
    _warn "[observability] helm not found — skipping Pushgateway install"
    return 0
  fi
  if ! helm repo add --force-update prometheus-community https://prometheus-community.github.io/helm-charts >/dev/null; then
    _warn "[observability] Pushgateway Helm repo add failed — deployment metrics disabled"
    return 0
  fi
  if helm upgrade --install prometheus-pushgateway prometheus-community/prometheus-pushgateway \
      --kube-context "${_app_context}" \
      --namespace monitoring \
      --create-namespace \
      --version "2.14.0" \
      --set service.type=ClusterIP \
      --set replicaCount=1 \
      --wait --timeout 120s >/dev/null; then
    _info "[observability] Pushgateway installed (monitoring/prometheus-pushgateway)"
  else
    _warn "[observability] Pushgateway install failed — deployment metrics disabled"
    return 0
  fi

  local _dashboard_cm="${SCRIPT_DIR}/etc/grafana/dashboards/k3dm-deployments-configmap.yaml"
  if [[ -f "${_dashboard_cm}" ]]; then
    _kubectl apply --context "${_app_context}" -f "${_dashboard_cm}" >/dev/null \
      && _info "[observability] k3dm deployment metrics dashboard applied"
  fi
  local _tests_dashboard_cm="${SCRIPT_DIR}/etc/grafana/dashboards/k3dm-tests-configmap.yaml"
  if [[ -f "${_tests_dashboard_cm}" ]]; then
    _kubectl apply --context "${_app_context}" -f "${_tests_dashboard_cm}" >/dev/null \
      && _info "[observability] k3dm tests dashboard applied"
  fi
  local _acg_rules_failed=0
  local _acg_rules_dir="${SCRIPT_DIR}/etc/prometheus/rules-acg"
  if [[ -d "${_acg_rules_dir}" ]]; then
    if ! _observability_wait_for_prometheusrule_crd "${_app_context}"; then
      _err "[observability] PrometheusRule CRD not established on ${_app_context} after waiting — kube-prometheus-stack (observability-acg) has not installed it"
      _acg_rules_failed=1
    elif _kubectl apply --context "${_app_context}" -f "${_acg_rules_dir}/" >/dev/null; then
      _info "[observability] app-cluster PrometheusRules applied from ${_acg_rules_dir}/"
      _observability_warn_if_prometheus_kind_unserved "${_app_context}" || true
    else
      _err "[observability] Failed to apply app-cluster PrometheusRules from ${_acg_rules_dir}/"
      _acg_rules_failed=1
    fi
  fi
  _observability_apply_trivy_dashboard "${_app_context}"
  return "${_acg_rules_failed}"
}

function _observability_wait_for_prometheusrule_crd() {
  local _context="$1"
  local _attempts="${K3DM_ACG_RULES_CRD_ATTEMPTS:-36}"
  local _interval="${K3DM_ACG_RULES_CRD_INTERVAL:-5}"
  local _attempt _established

  for ((_attempt=1; _attempt<=_attempts; _attempt++)); do
    _established="$(_kubectl --no-exit get crd prometheusrules.monitoring.coreos.com \
        --context "${_context}" \
        -o jsonpath='{.status.conditions[?(@.type=="Established")].status}' 2>/dev/null || true)"
    [[ "${_established}" == "True" ]] && return 0
    (( _attempt < _attempts )) && sleep "${_interval}"
  done
  return 1
}

function _observability_warn_if_prometheus_kind_unserved() {
  local _context="$1"
  local _attempts="${K3DM_ACG_PROM_DISCOVERY_ATTEMPTS:-12}"
  local _interval="${K3DM_ACG_PROM_DISCOVERY_INTERVAL:-5}"
  local _attempt _resources

  for ((_attempt=1; _attempt<=_attempts; _attempt++)); do
    _resources="$(_kubectl --no-exit api-resources --api-group=monitoring.coreos.com \
        -o name --context "${_context}" 2>/dev/null || true)"
    if grep -qx 'prometheuses.monitoring.coreos.com' <<<"${_resources}"; then
      return 0
    fi
    (( _attempt < _attempts )) && sleep "${_interval}"
  done
  _warn "[observability] ${_context} apiserver does not serve kind Prometheus although its CRD is installed — the apiserver CRD watch is stuck; sandbox Prometheus will not start (docs/bugs/2026-10-03-acg-sandbox-prometheus-crds-missing-from-api-discovery.md)"
  _warn "[observability] recover: restart k3s on the sandbox node, rollout-restart the prometheus operator, then make fix-sync APP=acg-kube-prometheus-stack (exact commands in the bug doc above)"
  return 1
}

function _deploy_promtail_acg() {
  local _app_context
  _app_context="$(_observability_acg_context "${1:-}")"
  local _promtail_manifest="${SCRIPT_DIR}/etc/observability/promtail.yaml"
  if [[ -f "${_promtail_manifest}" ]]; then
    _kubectl apply --context "${_app_context}" -f "${_promtail_manifest}" >/dev/null \
      && _info "[observability] Loki/Promtail log shipper applied on ${_app_context}"
  fi
}

function _observability_apply_argocd_dashboard() {
  local _app_context
  _app_context="$(_observability_acg_context "${1:-}")"
  local _dashboard_manifest="${SCRIPT_DIR}/etc/argocd/platform-ops/grafana-dashboard-argocd.yaml"
  if [[ -f "${_dashboard_manifest}" ]]; then
    _kubectl apply --context "${_app_context}" -f "${_dashboard_manifest}" >/dev/null \
      && _info "[observability] ArgoCD/Image Updater dashboard applied on ${_app_context}"
  fi
}

function _observability_ensure_argocd_servicemonitors() {
  local _ctx="${1:-k3d-k3d-cluster}"
  local _ns="${ARGOCD_NAMESPACE:-cicd}"
  local _release="${ARGOCD_HELM_RELEASE:-argocd}"
  local _chart_ref="${ARGOCD_HELM_CHART_REF:-argo/argo-cd}"
  local _waited=0 _timeout="${OBSERVABILITY_CRD_WAIT_SECONDS:-300}"
  while ! _kubectl --no-exit --context "${_ctx}" get crd servicemonitors.monitoring.coreos.com >/dev/null 2>&1; do
    if (( _waited >= _timeout )); then
      _warn "[observability] ServiceMonitor CRD not present after ${_timeout}s; ArgoCD ServiceMonitors NOT ensured"
      return 0
    fi
    sleep 10
    _waited=$((_waited + 10))
  done

  local _chart_version _values _rendered
  _chart_version="$(_helm --kube-context "${_ctx}" -n "${_ns}" list --filter "^${_release}\$" -o json 2>/dev/null \
    | jq -r '.[0].chart // "" | sub("^argo-cd-"; "")')"
  if [[ -z "${_chart_version}" ]]; then
    _warn "[observability] ArgoCD release ${_ns}/${_release} not found; skipping ServiceMonitor ensure"
    return 0
  fi
  _values="$(mktemp)"
  if ! _helm --kube-context "${_ctx}" -n "${_ns}" get values "${_release}" -o yaml > "${_values}" 2>/dev/null; then
    rm -f "${_values}"
    _warn "[observability] could not read ArgoCD release values; skipping ServiceMonitor ensure"
    return 0
  fi
  _rendered="$(_helm template "${_release}" "${_chart_ref}" -n "${_ns}" --version "${_chart_version}" \
    -f "${_values}" --api-versions monitoring.coreos.com/v1 \
    | yq eval-all 'select(.kind == "ServiceMonitor")' -)"
  rm -f "${_values}"
  if [[ -z "${_rendered}" ]]; then
    _info "[observability] No ArgoCD ServiceMonitors rendered; skipping apply"
    return 0
  fi
  printf '%s\n' "${_rendered}" | _kubectl --context "${_ctx}" apply -f - >/dev/null \
    && _info "[observability] ArgoCD ServiceMonitors ensured on ${_ctx}"
}

function _observability_ensure_apiserver_scrape_timeout() {
  local _ctx="${1:-k3d-k3d-cluster}"
  local _timeout_value="${OBSERVABILITY_APISERVER_SCRAPE_TIMEOUT:-45s}"
  local _waited=0 _timeout="${OBSERVABILITY_CRD_WAIT_SECONDS:-300}"
  while ! _kubectl --no-exit --context "${_ctx}" get crd servicemonitors.monitoring.coreos.com >/dev/null 2>&1; do
    if (( _waited >= _timeout )); then
      _warn "[observability] ServiceMonitor CRD not present after ${_timeout}s; apiserver scrape timeout NOT ensured"
      return 0
    fi
    sleep 10
    _waited=$((_waited + 10))
  done

  local _current_timeout
  if ! _current_timeout=$(_kubectl --no-exit --context "${_ctx}" -n monitoring \
      get servicemonitor kube-prometheus-stack-apiserver -o jsonpath='{.spec.endpoints[0].scrapeTimeout}' 2>/dev/null); then
    _warn "[observability] ServiceMonitor monitoring/kube-prometheus-stack-apiserver not found; apiserver scrape timeout NOT ensured"
    return 0
  fi
  if [[ "${_current_timeout}" == "${_timeout_value}" ]]; then
    _info "[observability] Apiserver ServiceMonitor scrape timeout already ${_timeout_value}"
    return 0
  fi

  local _patch
  _patch="[{\"op\":\"add\",\"path\":\"/spec/endpoints/0/scrapeTimeout\",\"value\":\"${_timeout_value}\"}]"
  if ! _kubectl --context "${_ctx}" -n monitoring patch servicemonitor kube-prometheus-stack-apiserver \
      --type=json -p "${_patch}" >/dev/null; then
    _warn "[observability] failed to patch apiserver ServiceMonitor scrape timeout; continuing"
    return 0
  fi

  local _observed=""
  _observed=$(_kubectl --no-exit --context "${_ctx}" -n monitoring \
    get servicemonitor kube-prometheus-stack-apiserver \
    -o jsonpath='{.spec.endpoints[0].scrapeTimeout}' 2>/dev/null || true)
  if [[ "${_observed}" == "${_timeout_value}" ]]; then
    _info "[observability] Apiserver ServiceMonitor scrape timeout set to ${_timeout_value}"
  else
    _warn "[observability] apiserver scrape timeout patch did not persist (observed '${_observed}')"
    _warn "[observability] ArgoCD owns this ServiceMonitor; confirm RespectIgnoreDifferences is set on the observability ApplicationSet"
  fi
  return 0
}

function _observability_apply_trivy_dashboard() {
  local _app_context
  _app_context="$(_observability_acg_context "${1:-}")"
  local _dashboard_cm="${SCRIPT_DIR}/etc/grafana/dashboards/trivy-security-configmap.yaml"
  if [[ -f "${_dashboard_cm}" ]]; then
    _kubectl apply --context "${_app_context}" -f "${_dashboard_cm}" >/dev/null \
      && _info "[observability] Trivy security dashboard applied on ${_app_context}"
  fi
}

function _observability_remove_argocd_dashboard() {
  local _app_context
  _app_context="$(_observability_acg_context "${1:-}")"
  if _kubectl --no-exit --context "${_app_context}" -n monitoring get configmap grafana-dashboard-argocd >/dev/null 2>&1; then
    _kubectl --no-exit --context "${_app_context}" -n monitoring delete configmap grafana-dashboard-argocd >/dev/null \
      && _info "[observability] Removed stale ArgoCD/Image Updater dashboard from ${_app_context}"
  fi
}

function _observability_prometheus_vault_payload() {
  local _prom_password="${1}"
  local _prom_hash="${2}"
  PROM_ADMIN_PASSWORD="${_prom_password}" \
  PROM_PASSWORD_BCRYPT="${_prom_hash}" \
    python3 -c 'import json, os; print(json.dumps({"data": {
      "user": "admin",
      "password": os.environ["PROM_ADMIN_PASSWORD"],
      "password_bcrypt": os.environ["PROM_PASSWORD_BCRYPT"],
    }}))'
}

# Known-weak legacy value: bcrypt('password'). Detected + replaced on sight.
# shellcheck disable=SC2016
_PROM_WEAK_BCRYPT='$2a$12$NqL.y.Z1.h.1.E.1.p.9.Q.2.a.7.I.3.Z.7.d.3.Q.2.v.0.K.2.x.6'

function _observability_generate_prometheus_basic_auth() {
  # Sets _PROM_BASIC_AUTH_PASSWORD + _PROM_BASIC_AUTH_BCRYPT to a fresh strong credential.
  # bcrypt via htpasswd stdin (-i) so the plaintext never lands in argv or logs.
  if ! command -v htpasswd >/dev/null 2>&1; then
    _err "[observability] htpasswd required to generate Prometheus basic-auth (install httpd-tools/apache2-utils)"
    return 1
  fi
  _PROM_BASIC_AUTH_PASSWORD="${PROM_ADMIN_PASSWORD:-$(LC_ALL=C tr -dc 'A-Za-z0-9' </dev/urandom | head -c 32)}"
  if [[ "${_PROM_BASIC_AUTH_PASSWORD}" == "password" ]]; then
    _err "[observability] refusing to seed Prometheus basic-auth with the weak literal 'password'"
    return 1
  fi
  _PROM_BASIC_AUTH_BCRYPT="$(printf '%s' "${_PROM_BASIC_AUTH_PASSWORD}" | htpasswd -niBC 12 admin | cut -d: -f2-)"
  [[ -n "${_PROM_BASIC_AUTH_BCRYPT}" ]] || { _err "[observability] failed to generate Prometheus bcrypt"; return 1; }
}

function observability_rotate_prometheus_basic_auth() {
  local _vault_addr="http://127.0.0.1:18200"
  local _vault_token _vault_hdr _prom_payload
  _vault_token=$(_kubectl get secret vault-root -n secrets \
    --context k3d-k3d-cluster -o jsonpath='{.data.root_token}' | base64 --decode)
  _vault_hdr=$(mktemp) && chmod 0600 "${_vault_hdr}"
  printf 'X-Vault-Token: %s\n' "${_vault_token}" > "${_vault_hdr}"
  _observability_generate_prometheus_basic_auth || { rm -f "${_vault_hdr}"; return 1; }
  _prom_payload=$(_observability_prometheus_vault_payload "${_PROM_BASIC_AUTH_PASSWORD}" "${_PROM_BASIC_AUTH_BCRYPT}") || _prom_payload=""
  if [[ -z "${_prom_payload}" ]]; then
    rm -f "${_vault_hdr}"
    _err "[observability] could not build the Prometheus login for Vault"
    return 1
  fi
  printf '%s' "${_prom_payload}" | curl -sf --header "@${_vault_hdr}" --header 'Content-Type: application/json' \
    --request POST --data-binary @- \
    "${_vault_addr}/v1/secret/data/k3d-manager/prometheus-basic-auth" >/dev/null || {
    rm -f "${_vault_hdr}"
    _err "[observability] Vault did not take the new Prometheus login; nothing was changed"
    return 1
  }
  rm -f "${_vault_hdr}"
  _prometheus_acg_web_config_secret "${1:-}" || return 1
  _observability_refresh_prometheus_auth_proxy
  _observability_notify_rotation
  _info "[observability] Prometheus basic-auth rotated and ACG web config reapplied"
}

function _observability_notify_rotation() {
  local _wasx=0 _webhook_url
  case $- in *x*) _wasx=1; set +x ;; esac
  _webhook_url="${SLACK_WEBHOOK_URL:-}"

  if [[ -z "${_webhook_url}" ]]; then
    _webhook_url=$(_kubectl get secret platform-ops-notifications -n platform-ops \
      --context k3d-k3d-cluster -o jsonpath='{.data.slack-incoming-webhook-url}' 2>/dev/null \
      | base64 --decode 2>/dev/null) || _webhook_url=""
  fi
  if [[ -z "${_webhook_url}" ]]; then
    _warn "[observability] no Slack incoming webhook — rotation notice not sent"
    (( _wasx )) && set -x
    return 0
  fi

  curl -sf --max-time 10 --config - \
    <<<"url = \"${_webhook_url}\"" \
    -X POST -H 'Content-Type: application/json' \
    -d '{"text":"🔐 Monthly service password rotation completed: Prometheus. Password values are not included."}' >/dev/null || true
  (( _wasx )) && set -x
  return 0
}

function _prometheus_acg_web_config_secret() {
  local _app_context
  _app_context="$(_observability_acg_context "${1:-}")"
  local _vault_addr="http://127.0.0.1:18200"
  local _vault_token
  _vault_token=$(_kubectl get secret vault-root -n secrets \
    --context k3d-k3d-cluster -o jsonpath='{.data.root_token}' | base64 --decode)

  local _vault_hdr
  _vault_hdr=$(mktemp)
  printf 'X-Vault-Token: %s\n' "${_vault_token}" > "${_vault_hdr}"

  local _prom_creds
  if ! _prom_creds=$(curl -sf \
      --header "@${_vault_hdr}" \
      "${_vault_addr}/v1/secret/data/k3d-manager/prometheus-basic-auth" 2>/dev/null \
      | python3 -c "import json,sys; d=json.load(sys.stdin)['data']['data']; \
        print(d['user']+'|'+d['password_bcrypt'])" 2>/dev/null); then
    _prom_creds=""
  fi
  if [[ "${_prom_creds#*|}" == "${_PROM_WEAK_BCRYPT}" ]]; then
    _warn "[observability] Prometheus basic-auth is the weak 'password' default — regenerating"
    _prom_creds=""
  fi
  if [[ -z "${_prom_creds}" ]]; then
    _observability_generate_prometheus_basic_auth || return 1
    local _prom_payload
    _info "[observability] Ensuring Prometheus basic auth secret exists in Vault."
    _prom_payload=$(_observability_prometheus_vault_payload "${_PROM_BASIC_AUTH_PASSWORD}" "${_PROM_BASIC_AUTH_BCRYPT}") || _prom_payload=""
    if [[ -n "${_prom_payload}" ]] && printf '%s' "${_prom_payload}" | curl -sf \
        --header "@${_vault_hdr}" \
        --header 'Content-Type: application/json' \
        --request POST \
        --data-binary @- \
        "${_vault_addr}/v1/secret/data/k3d-manager/prometheus-basic-auth" >/dev/null; then
      for _attempt in 1 2 3; do
        if _prom_creds=$(curl -sf \
            --header "@${_vault_hdr}" \
            "${_vault_addr}/v1/secret/data/k3d-manager/prometheus-basic-auth" 2>/dev/null \
            | python3 -c "import json,sys; d=json.load(sys.stdin)['data']['data']; \
              print(d['user']+'|'+d['password_bcrypt'])" 2>/dev/null); then
          break
        fi
        sleep 1
      done
    else
      _warn "[observability] Failed to create Prometheus basic auth secret in Vault — using generated web config for this run"
      _prom_creds="admin|${_PROM_BASIC_AUTH_BCRYPT}"
    fi

    if [[ -z "${_prom_creds}" ]]; then
      _warn "[observability] Failed to retrieve Prometheus basic auth secret after creation attempt — using generated web config for this run"
      _prom_creds="admin|${_PROM_BASIC_AUTH_BCRYPT}"
    fi
  fi
  rm -f "${_vault_hdr}"

  local _web_config _tmpfile
  _tmpfile=$(mktemp)

  local _prom_user _prom_hash
  _prom_user="${_prom_creds%%|*}"
  _prom_hash="${_prom_creds#*|}"
  _web_config=$(printf 'basic_auth_users:\n  %s: %s\n' "${_prom_user}" "${_prom_hash}")
  printf '%s' "${_web_config}" > "${_tmpfile}"

  _observability_ensure_namespace "${_app_context}" monitoring
  _kubectl create secret generic prometheus-web-config \
    --context "${_app_context}" \
    -n monitoring \
    --from-file=web.yml="${_tmpfile}" \
    --dry-run=client -o yaml | _kubectl apply --context "${_app_context}" -f -
  rm -f "${_tmpfile}"
  _info "[observability] Prometheus web config secret applied (monitoring/prometheus-web-config on ${_app_context})"
}

function observability_status() {
  local _app_context
  _app_context="$(_observability_acg_context "${1:-}")"
  _info "[observability] === Hub (k3d-cluster) ==="
  for _ns in monitoring trivy-system; do
    _info "[observability] --- ${_ns} ---"
    _kubectl get pods -n "${_ns}" --no-headers 2>/dev/null || true
  done
  _info "[observability] === ACG (${_app_context}) ==="
  for _ns in monitoring trivy-system; do
    _info "[observability] --- ${_ns} ---"
    _kubectl get pods -n "${_ns}" --context "${_app_context}" --no-headers 2>/dev/null || true
  done
}

function observability_pause() {
  local _ctx="${OBSERVABILITY_HUB_CONTEXT:-k3d-k3d-cluster}"
  local _argons="${ARGOCD_NAMESPACE:-cicd}"
  local _apps="${OBSERVABILITY_APPS:-kube-prometheus-stack hub-loki trivy-operator}"
  local _nss="${OBSERVABILITY_WORKLOAD_NS:-monitoring trivy-system}"
  local _keep="${OBSERVABILITY_PAUSE_KEEP:-kube-prometheus-stack-grafana}"
  _info "[observability] Pausing hub observability stack to reclaim CPU..."

  local _app _paused=0
  for _app in ${_apps}; do
    if ! _kubectl get application "${_app}" -n "${_argons}" --context "${_ctx}" >/dev/null 2>&1; then
      _warn "[observability] Application ${_app} not found — skipping"
      continue
    fi
    _kubectl patch application "${_app}" -n "${_argons}" --context "${_ctx}" \
      --type merge -p '{"spec":{"syncPolicy":{"automated":null}}}' >/dev/null 2>&1 || true
    _info "[observability]   ${_app}: auto-sync suspended"
    _paused=1
  done
  if [[ "${_paused}" -eq 0 ]]; then
    _warn "[observability] No observability Applications found — nothing to pause"
    return 0
  fi

  local _cr
  while read -r _cr; do
    [[ -z "${_cr}" ]] && continue
    _kubectl patch "${_cr}" -n monitoring --context "${_ctx}" \
      --type merge -p '{"spec":{"replicas":0}}' >/dev/null 2>&1 || true
  done < <(_kubectl get prometheus,alertmanager -n monitoring --context "${_ctx}" \
    -o name 2>/dev/null)

  local _ns _type _name
  for _ns in ${_nss}; do
    _kubectl get namespace "${_ns}" --context "${_ctx}" >/dev/null 2>&1 || continue
    for _type in deployment statefulset; do
      while read -r _name; do
        [[ -z "${_name}" ]] && continue
        if _observability_workload_in_keep_list "${_name}" "${_keep}"; then
          _info "[observability]   ${_ns}/${_name}: kept up (keep-list)"
          continue
        fi
        _kubectl scale "${_type}/${_name}" -n "${_ns}" --context "${_ctx}" \
          --replicas=0 >/dev/null 2>&1 || true
      done < <(_kubectl get "${_type}" -n "${_ns}" --context "${_ctx}" \
        -o name 2>/dev/null | sed 's#.*/##')
    done
    _info "[observability]   ${_ns}: workloads scaled to 0"
  done
  _info "[observability] Paused. Run 'observability_resume' (make monitoring-resume) to restore."
}

function _observability_resume_layer1() {
  local _ctx="$1" _argons="$2" _apps="$3" _nss="$4" _l1_up="$5"
  _info "[observability] Resuming to Layer 1 (lite: Grafana + Prometheus)..."
  local _app
  for _app in ${_apps}; do
    _kubectl get application "${_app}" -n "${_argons}" --context "${_ctx}" >/dev/null 2>&1 || continue
    _kubectl patch application "${_app}" -n "${_argons}" --context "${_ctx}" \
      --type merge -p '{"spec":{"syncPolicy":{"automated":null}}}' >/dev/null 2>&1 || true
  done
  local _ns _type _name _repl
  for _ns in ${_nss}; do
    _kubectl get namespace "${_ns}" --context "${_ctx}" >/dev/null 2>&1 || continue
    for _type in deployment statefulset; do
      while read -r _name; do
        [[ -z "${_name}" ]] && continue
        if _observability_workload_in_keep_list "${_name}" "${_l1_up}"; then
          _repl=1
        else
          _repl=0
        fi
        _kubectl scale "${_type}/${_name}" -n "${_ns}" --context "${_ctx}" \
          --replicas="${_repl}" >/dev/null 2>&1 || true
      done < <(_kubectl get "${_type}" -n "${_ns}" --context "${_ctx}" \
        -o name 2>/dev/null | sed 's#.*/##')
    done
  done
  _kubectl patch prometheus kube-prometheus-stack-prometheus -n monitoring --context "${_ctx}" \
    --type merge -p '{"spec":{"replicas":1}}' >/dev/null 2>&1 || true
  _kubectl patch alertmanager kube-prometheus-stack-alertmanager -n monitoring --context "${_ctx}" \
    --type merge -p '{"spec":{"replicas":0}}' >/dev/null 2>&1 || true
  _info "[observability] Layer 1 up: grafana + prometheus (live dashboards). Alertmanager/Loki/Trivy remain at 0."
}

function observability_resume() {
  local _ctx="${OBSERVABILITY_HUB_CONTEXT:-k3d-k3d-cluster}"
  local _argons="${ARGOCD_NAMESPACE:-cicd}"
  local _apps="${OBSERVABILITY_APPS:-kube-prometheus-stack hub-loki trivy-operator}"
  local _nss="${OBSERVABILITY_WORKLOAD_NS:-monitoring trivy-system}"
  local _layer; _layer="$(_observability_normalize_layer "${1:-}")"
  local _l1_up="${OBSERVABILITY_LAYER1_UP:-kube-prometheus-stack-grafana prometheus-kube-prometheus-stack-prometheus}"
  if [[ "${_layer}" == "1" ]]; then
    _observability_resume_layer1 "${_ctx}" "${_argons}" "${_apps}" "${_nss}" "${_l1_up}"
    return
  fi
  _info "[observability] Resuming hub observability stack..."

  local _app _resumed=0
  for _app in ${_apps}; do
    if ! _kubectl get application "${_app}" -n "${_argons}" --context "${_ctx}" >/dev/null 2>&1; then
      _warn "[observability] Application ${_app} not found — skipping"
      continue
    fi
    _kubectl patch application "${_app}" -n "${_argons}" --context "${_ctx}" \
      --type merge -p '{"spec":{"syncPolicy":{"automated":{"prune":true,"selfHeal":true}}}}' >/dev/null 2>&1 || true
    _info "[observability]   ${_app}: auto-sync restored"
    _resumed=1
  done
  if [[ "${_resumed}" -eq 0 ]]; then
    _warn "[observability] No observability Applications found — nothing to resume"
    return 0
  fi

  # Scale back explicitly rather than waiting on an ArgoCD sync, which is slow or
  # reports Unknown exactly when the node is CPU-starved. The single-node hub
  # runs one replica of each; the re-enabled selfHeal above corrects any true
  # desired count on the next reconcile. Operator first so it can reconcile the
  # prometheus/alertmanager CRs.
  _kubectl scale deployment kube-prometheus-stack-operator \
    -n monitoring --context "${_ctx}" --replicas=1 >/dev/null 2>&1 || true
  local _cr
  while read -r _cr; do
    [[ -z "${_cr}" ]] && continue
    _kubectl patch "${_cr}" -n monitoring --context "${_ctx}" \
      --type merge -p '{"spec":{"replicas":1}}' >/dev/null 2>&1 || true
  done < <(_kubectl get prometheus,alertmanager -n monitoring --context "${_ctx}" \
    -o name 2>/dev/null)

  local _ns _type _name
  for _ns in ${_nss}; do
    _kubectl get namespace "${_ns}" --context "${_ctx}" >/dev/null 2>&1 || continue
    for _type in deployment statefulset; do
      while read -r _name; do
        [[ -z "${_name}" ]] && continue
        _kubectl scale "${_type}/${_name}" -n "${_ns}" --context "${_ctx}" \
          --replicas=1 >/dev/null 2>&1 || true
      done < <(_kubectl get "${_type}" -n "${_ns}" --context "${_ctx}" \
        -o name 2>/dev/null | sed 's#.*/##')
    done
    _info "[observability]   ${_ns}: workloads scaled back up"
  done

  for _app in ${_apps}; do
    _kubectl annotate application "${_app}" -n "${_argons}" --context "${_ctx}" \
      argocd.argoproj.io/refresh=hard --overwrite >/dev/null 2>&1 || true
  done
  _info "[observability] Resumed. Pods returning; ArgoCD reconciles to Synced."
}

function trivy_scan_report() {
  local _app_context
  _app_context="$(_observability_acg_context "${1:-}")"
  local _hub_rows _app_rows
  _info "[observability] VulnerabilityReport summary — Hub:"
  _hub_rows="$(_kubectl get vulnerabilityreports -A --no-headers 2>/dev/null \
    | awk '{print $1, $2, $6, $7, $8}' | column -t | sort -k4 -rn || true)"
  if [[ -n "${_hub_rows}" ]]; then
    printf '%s\n' "${_hub_rows}"
  else
    _info "[observability]   (no VulnerabilityReports found)"
  fi
  _info "[observability] VulnerabilityReport summary — ACG (${_app_context}):"
  _app_rows="$(_kubectl get vulnerabilityreports -A --context "${_app_context}" --no-headers 2>/dev/null \
    | awk '{print $1, $2, $6, $7, $8}' | column -t | sort -k4 -rn || true)"
  if [[ -n "${_app_rows}" ]]; then
    printf '%s\n' "${_app_rows}"
  else
    _info "[observability]   (no VulnerabilityReports found)"
  fi
}

function app_cve_scan_trigger() {
  local _namespace="${K3DM_PLATFORM_OPS_NAMESPACE:-platform-ops}"
  local _cronjob="${1:-app-cve-scan}"
  local _wait="${K3DM_CVE_SCAN_WAIT:-600}"
  local _job

  case "${_cronjob}" in
    app-cve-scan|argocd-cve-scan) ;;
    *) _err "[observability] unsupported CVE scan cronjob: ${_cronjob}"; return 1 ;;
  esac

  if ! _kubectl -n "${_namespace}" get "cronjob/${_cronjob}" >/dev/null 2>&1; then
    _err "[observability] cronjob/${_cronjob} not found in ${_namespace} on the hub"
    return 1
  fi

  _job="${_cronjob}-manual-$(date -u +%s)"
  _info "[observability] triggering ${_cronjob} as job/${_job}"
  if ! _kubectl -n "${_namespace}" create job "${_job}" --from="cronjob/${_cronjob}"; then
    _err "[observability] could not create job/${_job}"
    return 1
  fi

  _info "[observability] waiting up to ${_wait}s for job/${_job}"
  if _kubectl -n "${_namespace}" wait "job/${_job}" \
       --for=condition=complete --timeout="${_wait}s" >/dev/null 2>&1; then
    _info "[observability] job/${_job} completed"
    _app_cve_scan_report "${_namespace}" "${_job}"
    return 0
  fi

  _err "[observability] job/${_job} did not complete within ${_wait}s"
  _app_cve_scan_report "${_namespace}" "${_job}"
  return 1
}

function _app_cve_scan_report() {
  local _namespace="${1:-platform-ops}"
  local _job="${2:-}"
  local _events

  _kubectl -n "${_namespace}" get "job/${_job}" \
    -o 'custom-columns=JOB:.metadata.name,SUCCEEDED:.status.succeeded,FAILED:.status.failed' \
    --no-headers 2>/dev/null || true

  _events="$(_kubectl -n "${_namespace}" get configmap \
    -l 'k3dm.k3d.io/cve-remediation-event=true' \
    --sort-by=.metadata.creationTimestamp \
    -o 'custom-columns=EVENT:.metadata.name,AT:.metadata.creationTimestamp' \
    --no-headers 2>/dev/null | tail -n 10 || true)"

  if [[ -n "${_events}" ]]; then
    _info "[observability] most recent promotion requests:"
    printf '%s\n' "${_events}"
  else
    _info "[observability]   (no promotion_requested events found)"
  fi
}

function _trivy_prom_query() {
  local _context="${1:-k3d-k3d-cluster}"
  local _query="${2:-}"
  local _encoded
  local _prom_sts
  local _prom_exec_rc=0
  local _had_errexit=0

  case $- in
    *e*) _had_errexit=1 ;;
  esac
  set +e

  for _prom_sts in prometheus-kube-prometheus-stack-prometheus prometheus-acg-kube-prometheus-stack-prometheus; do
    if _kubectl --context "${_context}" -n monitoring get statefulset "${_prom_sts}" >/dev/null 2>&1; then
      break
    fi
  done
  if ! _kubectl --context "${_context}" -n monitoring get statefulset "${_prom_sts}" >/dev/null 2>&1; then
    printf '\n'
    if [[ "${_had_errexit}" -eq 1 ]]; then
      set -e
    fi
    return 0
  fi
  _encoded="$(python3 -c 'import urllib.parse, sys; print(urllib.parse.quote(sys.argv[1], safe=""))' "${_query}")"
  _kubectl --context "${_context}" -n monitoring exec "statefulset/${_prom_sts}" -- \
    sh -lc "wget -qO- 'http://localhost:9090/api/v1/query?query=${_encoded}'" \
    || _prom_exec_rc=$?
  if [[ "${_prom_exec_rc}" -ne 0 ]]; then
    printf '\n'
    if [[ "${_had_errexit}" -eq 1 ]]; then
      set -e
    fi
    return 0
  fi
  if [[ "${_had_errexit}" -eq 1 ]]; then
    set -e
  fi
}

function _trivy_infra_security_report_for_context() {
  local _label="${1:-Hub}"
  local _context="${2:-k3d-k3d-cluster}"
  local _compliance_json _role_json _clusterrole_json
  local _had_errexit=0

  case $- in
    *e*) _had_errexit=1 ;;
  esac
  set +e

  _info "[observability] Trivy infra security summary — ${_label} (${_context}):"

  _compliance_json="$(_trivy_prom_query "${_context}" 'sum by (title,status) (trivy_cluster_compliance)' 2>/dev/null || true)"
  if [[ -n "${_compliance_json}" ]]; then
    python3 - "${_compliance_json}" <<'PY'
import collections
import json
import sys

payload = json.loads(sys.argv[1])
rows = payload.get("data", {}).get("result", [])
summary = collections.defaultdict(lambda: {"Pass": 0, "Fail": 0})
for row in rows:
    metric = row.get("metric", {})
    title = metric.get("title", "unknown")
    status = metric.get("status", "unknown")
    value = int(float(row.get("value", [0, 0])[1]))
    summary[title][status] = value

if not summary:
    print("  (no cluster compliance metrics found)")
else:
    for title in sorted(summary):
        print(f"  {title}: pass={summary[title].get('Pass', 0)} fail={summary[title].get('Fail', 0)}")
PY
  else
    _info "[observability]   (no cluster compliance metrics found)"
  fi

  _role_json="$(_trivy_prom_query "${_context}" 'sum by (namespace,resource_name,resource_kind,severity) (trivy_role_rbacassessments{severity=~"High|Critical"}) > 0' 2>/dev/null || true)"
  _clusterrole_json="$(_trivy_prom_query "${_context}" 'sum by (name,resource_kind,severity) (trivy_clusterrole_clusterrbacassessments{severity=~"High|Critical"}) > 0' 2>/dev/null || true)"
  if [[ -n "${_role_json}" || -n "${_clusterrole_json}" ]]; then
    python3 - "${_role_json:-{}}" "${_clusterrole_json:-{}}" <<'PY'
import json
import sys

def load(payload):
    try:
        return json.loads(payload).get("data", {}).get("result", [])
    except Exception:
        return []

entries = []
for result in (load(sys.argv[1]), load(sys.argv[2])):
    for row in result:
        metric = row.get("metric", {})
        value = int(float(row.get("value", [0, 0])[1]))
        if value <= 0:
            continue
        if "namespace" in metric:
            name = f"{metric.get('namespace', 'unknown')}/{metric.get('resource_name', 'unknown')}"
        else:
            name = f"cluster/{metric.get('name', 'unknown')}"
        entries.append((value, name, metric.get("resource_kind", "unknown"), metric.get("severity", "unknown")))

if not entries:
    print("  (no High/Critical infra RBAC findings found)")
else:
    print("  High/Critical infra RBAC findings:")
    for value, name, kind, severity in sorted(entries, key=lambda item: (-item[0], item[1], item[3]))[:12]:
        print(f"    {name} ({kind}, {severity}): {value}")
PY
  else
    _info "[observability]   (no High/Critical infra RBAC findings found)"
  fi

  if [[ "${_had_errexit}" -eq 1 ]]; then
    set -e
  fi
}

function trivy_infra_security_report() {
  local _app_context
  _app_context="$(_observability_acg_context "${1:-}")"
  _trivy_infra_security_report_for_context "Hub" "k3d-k3d-cluster"
  _trivy_infra_security_report_for_context "ACG" "${_app_context}"
}
