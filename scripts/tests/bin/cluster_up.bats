#!/usr/bin/env bats

@test "cluster-up creates no ArgoCD secret on the sandbox" {
  local script="${BATS_TEST_DIRNAME}/../../../bin/cluster-up"
  run ! grep -E 'argocd-redis|create namespace cicd --context ubuntu-k3s' "$script"
  [ "$status" -eq 1 ]
  run grep -F 'Step 10b/14' "$script"
  [ "$status" -eq 0 ]
}

function _run_vault_ca_trust_test() {
  local os_name="$1" verify_rc="$2" add_rc="${3:-0}" tty_mode="${4:-headless}" ssh_sim="${5:-}"
  local helper="${BATS_TEST_TMPDIR}/acg-trust-helper.sh"
  local runner="${BATS_TEST_TMPDIR}/acg-trust-runner.sh"
  local stub_log="${BATS_TEST_TMPDIR}/trust-stub.log"
  local output_log="${BATS_TEST_TMPDIR}/trust-output.log"
  sed -n '/^function _acg_trust_vault_ca()/,/^}/p' "${CLUSTER_UP_FILE:-bin/cluster-up}" > "${helper}"
  if [[ ! -s "${helper}" ]]; then
    printf 'function _acg_trust_vault_ca() {\n  local _argocd_browser_tls_dir="${1%%/ca.crt}"\n' > "${helper}"
    sed -n '/if \[\[ "\$(uname)" == "Darwin" \]\]; then/,/^    fi$/p' "${CLUSTER_UP_FILE:-bin/cluster-up}" >> "${helper}"
    printf '}\n' >> "${helper}"
  fi
  : > "${stub_log}"
  cat > "${runner}" <<'RUNNER'
uname() { printf '%s\n' "${TRUST_UNAME}" > "${TRUST_LOG}.target"; printf '%s\n' "${TRUST_UNAME}"; }
security() { printf 'security %s\n' "$*" >> "${TRUST_LOG}"; [[ "$1" == verify-cert ]] && return "${VERIFY_RC}"; return "${ADD_RC}"; }
_info() { printf 'INFO %s\n' "$*" >> "${OUTPUT_LOG}"; }
_warn() { printf 'WARN %s\n' "$*" >> "${OUTPUT_LOG}"; }
_run_command() { printf '_run_command %s\n' "$*" >> "${TRUST_LOG}"; return "${ADD_RC}"; }
source "${TRUST_HELPER}"
_acg_trust_vault_ca '/scratch/ca.crt'
RUNNER
  if [[ "${tty_mode}" == "tty" ]]; then
    run /usr/bin/env SSH_CONNECTION="${ssh_sim}" SSH_TTY= TRUST_UNAME="${os_name}" VERIFY_RC="${verify_rc}" ADD_RC="${add_rc}" TRUST_LOG="${stub_log}" TRUST_HELPER="${helper}" OUTPUT_LOG="${output_log}" /usr/bin/python3 -c 'import os, pty, subprocess, sys; master, slave = pty.openpty(); result = subprocess.run(["/bin/bash", sys.argv[1]], stdin=slave, stdout=slave, stderr=slave); os.close(master); os.close(slave); raise SystemExit(result.returncode)' "${runner}"
  else
    run /usr/bin/env SSH_CONNECTION="${ssh_sim}" SSH_TTY= TRUST_UNAME="${os_name}" VERIFY_RC="${verify_rc}" ADD_RC="${add_rc}" TRUST_LOG="${stub_log}" TRUST_HELPER="${helper}" OUTPUT_LOG="${output_log}" /bin/bash "${runner}"
  fi
  [ -f "${stub_log}.target" ]
  [[ "${stub_log}.target" == "${BATS_TEST_TMPDIR}"/* ]]
  [[ "${stub_log}" == "${BATS_TEST_TMPDIR}"/* ]]
  TRUST_STUB_LOG="${stub_log}"
  TRUST_OUTPUT_LOG="${output_log}"
}

function _run_hosts_entry_test() {
  local hosts_file="${BATS_TEST_TMPDIR}/hosts" helper_bin="${BATS_TEST_TMPDIR}/update-hosts" helper="${BATS_TEST_TMPDIR}/hosts-helper.sh"
  local calls="${BATS_TEST_TMPDIR}/hosts-calls" output_log="${BATS_TEST_TMPDIR}/hosts-output"
  sed -n '/^function _acg_update_hosts_entry()/,/^}/p' "${CLUSTER_UP_FILE:-bin/cluster-up}" > "${helper}"
  : > "${calls}"
  : > "${output_log}"
  printf '%s\n' "${1:-127.0.0.2 demo.shopping-cart.local}" > "${hosts_file}"
  [[ "${hosts_file}" == "${BATS_TEST_TMPDIR}"/* ]]
  [[ "${helper_bin}" == "${BATS_TEST_TMPDIR}"/* ]]
  cat > "${helper_bin}" <<'HELPER'
#!/usr/bin/env bash
printf 'helper %s %s\n' "$1" "$2" >> "${HOSTS_CALLS}"
exit "${HELPER_RC:-0}"
HELPER
  chmod +x "${helper_bin}"
  run env K3DM_HOSTS_FILE="${hosts_file}" K3DM_UPDATE_HOSTS_BIN="${helper_bin}" HOSTS_CALLS="${calls}" HOSTS_OUTPUT="${output_log}" HELPER_RC="${HELPER_RC:-0}" bash -c '
    _info() { printf "INFO %s\n" "$*" >> "${HOSTS_OUTPUT}"; }
    _warn() { printf "WARN %s\n" "$*" >> "${HOSTS_OUTPUT}"; }
    _run_command() { printf "run %s\n" "$*" >> "${HOSTS_CALLS}"; "${K3DM_UPDATE_HOSTS_BIN}" "${@: -2}"; }
    source "$1"
    _acg_update_hosts_entry demo.shopping-cart.local 127.0.0.2
  ' bash "${helper}"
  HOSTS_TEST_CALLS="${calls}"
  HOSTS_TEST_OUTPUT="${output_log}"
}

@test "acg-up Vault CA N3 skips trust over SSH even with a TTY" {
  _run_vault_ca_trust_test Darwin 1 0 tty "10.0.0.1 22"
  [ "${status}" -eq 0 ]
  run grep -F 'SecurityAgent requires interactive approval' "${TRUST_OUTPUT_LOG}"
  [ "${status}" -eq 0 ]
  run grep -F 'add-trusted-cert' "${TRUST_STUB_LOG}"
  [ "${status}" -ne 0 ]
  run grep -F '_run_command' "${TRUST_STUB_LOG}"
  [ "${status}" -ne 0 ]
}

@test "acg-up hosts M4 uses the scoped helper and reports success or failure" {
  HELPER_RC=0 _run_hosts_entry_test '127.0.0.1 demo.shopping-cart.local'
  [ "${status}" -eq 0 ]
  run grep -F 'run --interactive-sudo --soft --' "${HOSTS_TEST_CALLS}"
  [ "${status}" -eq 0 ]
  run grep -F 'helper demo.shopping-cart.local 127.0.0.2' "${HOSTS_TEST_CALLS}"
  [ "${status}" -eq 0 ]
  run grep -F '/etc/hosts: demo.shopping-cart.local → 127.0.0.2' "${HOSTS_TEST_OUTPUT}"
  [ "${status}" -eq 0 ]
  HELPER_RC=1 _run_hosts_entry_test '127.0.0.1 demo.shopping-cart.local'
  [ "${status}" -eq 0 ]
  run grep -F 'please add manually: 127.0.0.2 demo.shopping-cart.local' "${HOSTS_TEST_OUTPUT}"
  [ "${status}" -eq 0 ]
}

@test "acg-up hosts M5 leaves an existing desired entry alone" {
  _run_hosts_entry_test '127.0.0.2 demo.shopping-cart.local'
  [ "${status}" -eq 0 ]
  [ ! -s "${HOSTS_TEST_CALLS}" ]
}

@test "acg-up N4 never writes hosts through shell or preferred sudo" {
  run grep -nE -- '--prefer-sudo|sh -c' "${CLUSTER_UP_FILE:-bin/cluster-up}"
  [ "${status}" -ne 0 ] || [[ "${output}" != *'/etc/hosts'* ]]
  run grep -F '_acg_update_hosts_entry "${_h}" "${_desired_ip}"' "${CLUSTER_UP_FILE:-bin/cluster-up}"
  [ "${status}" -eq 0 ]
}

@test "acg-up Vault CA M1 keeps interactive trust and warns on add failure" {
  _run_vault_ca_trust_test Darwin 1 7 tty
  [ "${status}" -eq 0 ]
  run grep -Fc '_run_command --interactive-sudo --soft -- security add-trusted-cert -d -r trustRoot -k /Library/Keychains/System.keychain /scratch/ca.crt' "${TRUST_STUB_LOG}"
  [ "${status}" -eq 0 ]
  [ "${output}" -eq 1 ]
  run grep -F 'Could not add Vault CA to System Keychain' "${TRUST_OUTPUT_LOG}"
  [ "${status}" -eq 0 ]
}

@test "acg-up Vault CA M2 skips an already trusted certificate in headless and SSH sessions" {
  _run_vault_ca_trust_test Darwin 0
  [ "${status}" -eq 0 ]
  run grep -F 'already trusted in System Keychain' "${TRUST_OUTPUT_LOG}"
  [ "${status}" -eq 0 ]
  run grep -F 'add-trusted-cert' "${TRUST_STUB_LOG}"
  [ "${status}" -ne 0 ]
  _run_vault_ca_trust_test Darwin 0 0 tty "10.0.0.1 22"
  [ "${status}" -eq 0 ]
  run grep -F 'already trusted in System Keychain' "${TRUST_OUTPUT_LOG}"
  [ "${status}" -eq 0 ]
  run grep -F 'add-trusted-cert' "${TRUST_STUB_LOG}"
  [ "${status}" -ne 0 ]
}

@test "acg-up Vault CA M3 does not call security off macOS" {
  _run_vault_ca_trust_test Linux 1
  [ "${status}" -eq 0 ]
  [ ! -s "${TRUST_STUB_LOG}" ]
}

@test "acg-up Vault CA N1 skips trust in a headless Darwin session" {
  _run_vault_ca_trust_test Darwin 1
  [ "${status}" -eq 0 ]
  run grep -F 'SecurityAgent requires interactive approval' "${TRUST_OUTPUT_LOG}"
  [ "${status}" -eq 0 ]
  run grep -F 'sudo security add-trusted-cert -d -r trustRoot -k /Library/Keychains/System.keychain /scratch/ca.crt' "${TRUST_OUTPUT_LOG}"
  [ "${status}" -eq 0 ]
  run grep -F 'add-trusted-cert' "${TRUST_STUB_LOG}"
  [ "${status}" -ne 0 ]
  run grep -F '_run_command' "${TRUST_STUB_LOG}"
  [ "${status}" -ne 0 ]
}

@test "standalone Vault CA trust requires GUI approval when untrusted and headless" {
  local helper="${BATS_TEST_TMPDIR}/standalone-ca.sh"
  sed -n '/^function _acg_export_and_trust_vault_ca()/,/^}/p' "${CLUSTER_UP_FILE:-bin/cluster-up}" > "${helper}"
  [ -s "${helper}" ]
  [[ "${helper}" == "${BATS_TEST_TMPDIR}"/* ]]
  cat > "${BATS_TEST_TMPDIR}/runner.sh" <<'RUNNER'
uname() { printf 'Darwin\n'; }
security() { printf 'security %s\n' "$*" >> "${CALLS}"; [[ "$1" == verify-cert ]] && return "${VERIFY_RC:-1}"; }
kubectl() { printf 'kubectl %s\n' "$*" >> "${CALLS}"; printf 'test certificate\n'; }
_info() { :; }
_run_command() { printf '%s\n' "$*" >> "${CALLS}"; }
_err() { printf '%s\n' "$*" > "${MESSAGE}"; exit 81; }
source "${HELPER}"
_acg_export_and_trust_vault_ca "${CA_CERT}"
RUNNER
  local cert="${BATS_TEST_TMPDIR}/ca.crt" calls="${BATS_TEST_TMPDIR}/calls" message="${BATS_TEST_TMPDIR}/message"
  rm -f "${cert}"
  : > "${calls}"
  run env SSH_CONNECTION= SSH_TTY= HELPER="${helper}" CA_CERT="${cert}" CALLS="${calls}" MESSAGE="${message}" /bin/bash "${BATS_TEST_TMPDIR}/runner.sh"
  [ "${status}" -eq 81 ]
  run grep -F 'make trust-vault-ca' "${message}"
  [ "${status}" -eq 0 ]
  run grep -F 'kubectl exec -n secrets vault-0 --context k3d-k3d-cluster -- vault read -field=certificate pki/cert/ca' "${calls}"
  [ "${status}" -eq 0 ]
  run grep -F "security verify-cert -c ${cert}" "${calls}"
  [ "${status}" -eq 0 ]
  run grep -F 'security add-trusted-cert' "${calls}"
  [ "${status}" -ne 0 ]
  run env SSH_CONNECTION= SSH_TTY= HELPER="${helper}" CA_CERT="${cert}" CALLS="${calls}" MESSAGE="${message}" VERIFY_RC=1 K3DM_ALLOW_GUI_SECURITY_AGENT=1 /bin/bash "${BATS_TEST_TMPDIR}/runner.sh"
  [ "${status}" -eq 0 ]
  run grep -F -- '--interactive-sudo -- security add-trusted-cert -d -r trustRoot -k /Library/Keychains/System.keychain' "${calls}"
  [ "${status}" -eq 0 ]
  : > "${calls}"
  run env SSH_CONNECTION= SSH_TTY= HELPER="${helper}" CA_CERT="${cert}" CALLS="${calls}" MESSAGE="${message}" VERIFY_RC=1 \
    python3 -c 'import os, pty, subprocess, sys; master, slave = pty.openpty(); result = subprocess.run(["/bin/bash", sys.argv[1]], stdin=slave, stdout=slave, stderr=slave); os.close(master); os.close(slave); raise SystemExit(result.returncode)' \
    "${BATS_TEST_TMPDIR}/runner.sh"
  [ "${status}" -eq 0 ]
  run grep -F -- '--interactive-sudo -- security add-trusted-cert -d -r trustRoot -k /Library/Keychains/System.keychain' "${calls}"
  [ "${status}" -eq 0 ]
  : > "${calls}"
  run env SSH_CONNECTION='127.0.0.1 22' SSH_TTY= HELPER="${helper}" CA_CERT="${cert}" CALLS="${calls}" MESSAGE="${message}" VERIFY_RC=1 K3DM_ALLOW_GUI_SECURITY_AGENT=1 /bin/bash "${BATS_TEST_TMPDIR}/runner.sh"
  [ "${status}" -eq 81 ]
  run grep -F 'make trust-vault-ca' "${message}"
  [ "${status}" -eq 0 ]
  run grep -F 'security add-trusted-cert' "${calls}"
  [ "${status}" -ne 0 ]
}

function _run_sandbox_ttl_helper() {
  local first_ttl="$1" reread_ttl="$2" extend_rc="$3" restart_rc="$4" provision_floor="${5:-}"
  local helper="${BATS_TEST_TMPDIR}/ensure-sandbox-ttl.sh"
  local calls="${BATS_TEST_TMPDIR}/ensure-sandbox-ttl.calls"
  local ttl_index="${BATS_TEST_TMPDIR}/ensure-sandbox-ttl.index"
  sed -n '/^function _acg_ensure_sandbox_ttl()/,/^}$/p' "${CLUSTER_UP_FILE:-bin/cluster-up}" > "${helper}"
  : > "${calls}"
  printf '0\n' > "${ttl_index}"
  run env FIRST_TTL="${first_ttl}" REREAD_TTL="${reread_ttl}" EXTEND_RC="${extend_rc}" \
    RESTART_RC="${restart_rc}" CALLS="${calls}" TTL_INDEX="${ttl_index}" \
    ${provision_floor:+ACG_MIN_PROVISION_MINUTES="${provision_floor}"} bash -c '
      acg_check_ttl() {
        local index
        index=$(cat "${TTL_INDEX}")
        printf "%s\n" "$((index + 1))" > "${TTL_INDEX}"
        if [[ "${index}" -eq 0 ]]; then printf "%s\n" "${FIRST_TTL}"; else printf "%s\n" "${REREAD_TTL}"; fi
      }
      acg_extend_playwright() { printf "extend %s\n" "$1" >> "${CALLS}"; return "${EXTEND_RC}"; }
      acg_restart() { printf "restart %s %s\n" "$1" "$2" >> "${CALLS}"; return "${RESTART_RC}"; }
      _info() { printf "info %s\n" "$*" >> "${CALLS}"; }
      _warn() { printf "warn %s\n" "$*" >> "${CALLS}"; }
      _err() { printf "err %s\n" "$*" >> "${CALLS}"; }
      source "$1"
      _acg_ensure_sandbox_ttl "https://sandbox.example"
    ' bash "${helper}"
  SANDBOX_TTL_CALLS="${calls}"
}

@test "acg-up TTL M1 restarts an expiring sandbox with aws" {
  _run_sandbox_ttl_helper 30 20 1 0
  [ "${status}" -eq 0 ]
  run grep -c '^restart https://sandbox.example aws$' "${SANDBOX_TTL_CALLS}"
  [ "${status}" -eq 0 ]
  [ "${output}" -eq 1 ]
}

@test "acg-up TTL M2 fails when the sandbox restart fails" {
  _run_sandbox_ttl_helper 30 20 1 1
  [ "${status}" -ne 0 ]
  run grep -c '^restart https://sandbox.example aws$' "${SANDBOX_TTL_CALLS}"
  [ "${status}" -eq 0 ]
  [ "${output}" -eq 1 ]
}

@test "acg-up TTL M3 proceeds without restart for safe or unreadable TTL" {
  _run_sandbox_ttl_helper 30 60 1 1
  [ "${status}" -eq 0 ]
  _run_sandbox_ttl_helper 30 -1 1 1
  [ "${status}" -eq 0 ]
  _run_sandbox_ttl_helper 30 "" 1 1
  [ "${status}" -eq 0 ]
  run grep -c '^restart ' "${SANDBOX_TTL_CALLS}"
  [ "${status}" -ne 0 ]
}

@test "acg-up TTL M4 honors the provisioning floor override" {
  _run_sandbox_ttl_helper 30 50 1 0 51
  [ "${status}" -eq 0 ]
  run grep -c '^restart https://sandbox.example aws$' "${SANDBOX_TTL_CALLS}"
  [ "${status}" -eq 0 ]
  [ "${output}" -eq 1 ]
}

@test "acg-up TTL N2 does not restart after a successful or unnecessary extension" {
  _run_sandbox_ttl_helper 30 20 0 1
  [ "${status}" -eq 0 ]
  run grep -c '^restart ' "${SANDBOX_TTL_CALLS}"
  [ "${status}" -ne 0 ]
  _run_sandbox_ttl_helper 120 20 1 1
  [ "${status}" -eq 0 ]
  run grep -c '^extend ' "${SANDBOX_TTL_CALLS}"
  [ "${status}" -ne 0 ]
  run grep -c '^restart ' "${SANDBOX_TTL_CALLS}"
  [ "${status}" -ne 0 ]
}

@test "acg-up Step 1 delegates TTL safety and does not inline warn-and-continue" {
  run grep -nF '_acg_ensure_sandbox_ttl "${_acg_sandbox_ref}" || exit 1' bin/cluster-up
  [ "${status}" -eq 0 ]
  run bash -c 'block=$(sed -n "/Step 1\/12/,/k3s-gcp)/p" bin/cluster-up); grep -qF "Sandbox extension failed — proceeding anyway" <<<"${block}"'
  [ "${status}" -ne 0 ]
}

@test "ACG sandbox registration carries the provider label used by observability selection" {
  run grep -nF '_cluster_provider="${CLUSTER_PROVIDER:-k3s-aws}"' bin/cluster-up
  [ "$status" -eq 0 ]
  run grep -nF 'ARGOCD_APP_CLUSTER_PROVIDER="${ARGOCD_APP_CLUSTER_PROVIDER:-${_cluster_provider}}"' bin/cluster-up
  [ "$status" -eq 0 ]
}

@test "acg-up identity Application uses server-side apply with server-side diff" {
  local manifest="scripts/etc/argocd/identity/shopping-cart-identity-application.yaml"

  run yq -r '.spec.syncPolicy.syncOptions | join("|")' "${manifest}"
  [ "${status}" -eq 0 ]
  [ "${output}" = "CreateNamespace=true|ServerSideApply=true" ]

  run yq -r '.metadata.annotations."argocd.argoproj.io/compare-options"' "${manifest}"
  [ "${status}" -eq 0 ]
  [ "${output}" = "ServerSideDiff=true" ]

  run yq -r '.. | select(tag == "!!str") | select(test("Replace=true"))' "${manifest}"
  [ "${status}" -eq 0 ]
  [ -z "${output}" ]
}

@test "acg-up preseeds smoke-user Vault before the identity Application apply" {
  local preseed_line apply_line
  preseed_line=$(grep -nF 'keycloak_smoke_vault_preseed' bin/cluster-up | cut -d: -f1)
  apply_line=$(grep -nF 'kubectl apply --context k3d-k3d-cluster -f "${REPO_ROOT}/scripts/etc/argocd/identity/shopping-cart-identity-application.yaml"' bin/cluster-up | cut -d: -f1)
  [ "$preseed_line" -lt "$apply_line" ]
}

@test "acg-up applies the extracted identity Application file without an inline heredoc" {
  run grep -nF 'kubectl apply --context k3d-k3d-cluster -f "${REPO_ROOT}/scripts/etc/argocd/identity/shopping-cart-identity-application.yaml"' bin/cluster-up
  [ "${status}" -eq 0 ]
  run grep -nF "<<'IDEOF'" bin/cluster-up
  [ "${status}" -ne 0 ]
}

@test "acg-up leaves the hub Grafana port-forward wrapper path untouched" {
  run grep -c 'grafana-port-forward.sh" ]]; then' bin/cluster-up
  [ "$status" -eq 0 ]
  [ "$output" -eq 1 ]
}

@test "acg-up forwards Keycloak to the named http Service port" {
  local line
  line=$(grep -F '_argocd_write_port_forward_wrapper "${_kc_pf_wrapper}"' bin/cluster-up)
  [[ "$line" == *'"8880" "http"'* ]]
  [[ "$line" != *'"8880" "8080"'* ]]
}

@test "step 10d uses a private port outside browser agent and relay ports" {
  local port
  port=$(sed -n 's/^_kc_pf_port=//p' bin/cluster-up | head -n 1)
  [ -n "$port" ]
  [[ "$port" != 18080 && "$port" != 18082 && "$port" != 18083 && "$port" != 18443 ]]
  run grep -F -- '"${_kc_pf_port}:8080"' bin/cluster-up
  [ "$status" -eq 0 ]
  run grep -F -- 'localhost:${_kc_pf_port}/realms/master/protocol/openid-connect/token' bin/cluster-up
  [ "$status" -eq 0 ]
}

@test "acg-up sources overrides and exits at the dry-run Step 4 seam" {
  run grep -nF 'source "${REPO_ROOT}/scripts/lib/system_overrides.sh"' bin/cluster-up
  [ "$status" -eq 0 ]
  run grep -nF 'DRY_RUN: provisioning plan complete' bin/cluster-up
  [ "$status" -eq 0 ]
  run grep -nF 'DRY_RUN: no changes were made.' bin/cluster-up
  [ "$status" -eq 0 ]
}

@test "acg-up repairs the Hub host alias before ArgoCD registration" {
  run grep -nF '_acg_repair_hub_host_alias' bin/cluster-up
  [ "$status" -eq 0 ]
  [ "$(printf '%s\n' "$output" | wc -l | tr -d ' ')" -ge 2 ]
  run bash -c "awk '/_acg_repair_hub_host_alias/{print NR; found=1} found && /register_app_cluster/{print NR; exit}' bin/cluster-up"
  [ "$status" -eq 0 ]
  [ "$(printf '%s\n' "$output" | sed -n '1p')" -lt "$(printf '%s\n' "$output" | sed -n '2p')" ]
}

@test "acg-up uses the shared host resolver and fails when it cannot resolve the host" {
  run grep -nF 'source "${REPO_ROOT}/scripts/lib/hub_host_ip.sh"' bin/cluster-up
  [ "$status" -eq 0 ]
  run grep -nF 'source "${REPO_ROOT}/scripts/lib/hub_host_ip.sh"' bin/cluster-refresh
  [ "$status" -eq 0 ]
  run grep -nF 'getent hosts host.docker.internal' bin/cluster-up
  [ "$status" -ne 0 ]
  run grep -nF 'getent hosts host.docker.internal' bin/cluster-refresh
  [ "$status" -ne 0 ]
  run bash -c '
    set -e
    body=$(sed -n "/function _acg_repair_hub_host_alias/,/^}/p" bin/cluster-up)
    grep -q "_host_ip=\$(_hub_docker_host_ip)" <<<"$body"
    grep -q "_err" <<<"$body"
    grep -q "_err \"\[acg-up\] Could not resolve host.docker.internal" <<<"$body"
    if grep -q "_warn \"\[acg-up\] Could not detect host IP" <<<"$body"; then exit 1; fi
  '
  [ "$status" -eq 0 ]
}

function _run_acg_repair_hub_host_alias_test() {
  local node_hosts="$1"
  local helper="${BATS_TEST_TMPDIR}/repair-hub-host-alias.sh"
  local stub_log="${BATS_TEST_TMPDIR}/repair-hub-host-alias.log"

  sed -n '/^function _acg_repair_hub_host_alias()/,/^}$/p' bin/cluster-up > "${helper}"
  : > "${stub_log}"
  run env STUB_NODE_HOSTS="${node_hosts}" STUB_LOG="${stub_log}" bash -c '
    _hub_docker_host_ip() { printf "0.250.250.254\n"; }
    _info() { printf "%s\n" "$*"; }
    _warn() { printf "%s\n" "$*"; }
    _err() { printf "%s\n" "$*"; }
    kubectl() {
      printf "kubectl %s\n" "$*" >> "${STUB_LOG}"
      if [[ "$1" == "get" && "$2" == "configmap" ]]; then
        printf "%s" "${STUB_NODE_HOSTS}"
      fi
    }
    source "$1"
    _acg_repair_hub_host_alias
  ' bash "${helper}"
  REPAIR_HUB_HOST_ALIAS_LOG="${stub_log}"
}

@test "acg-up skips the CoreDNS patch when the Hub host alias is already present" {
  _run_acg_repair_hub_host_alias_test $'0.250.250.254 host.k3d.internal\n192.168.97.2 k3d-k3d-cluster-server-0'

  [ "$status" -eq 0 ]
  [[ "$output" == *"already present"* ]]
  run grep -q 'patch' "${REPAIR_HUB_HOST_ALIAS_LOG}"
  [ "$status" -ne 0 ]
  run grep -q 'rollout' "${REPAIR_HUB_HOST_ALIAS_LOG}"
  [ "$status" -ne 0 ]
}

@test "acg-up patches a wrong Hub host alias without restarting CoreDNS" {
  _run_acg_repair_hub_host_alias_test $'10.0.0.9 host.k3d.internal\n192.168.97.2 k3d-k3d-cluster-server-0'

  [ "$status" -eq 0 ]
  run grep -c 'patch configmap coredns' "${REPAIR_HUB_HOST_ALIAS_LOG}"
  [ "$status" -eq 0 ]
  [ "$output" -eq 1 ]
  run grep -q 'rollout' "${REPAIR_HUB_HOST_ALIAS_LOG}"
  [ "$status" -ne 0 ]
}

@test "acg-up patches a missing Hub host alias without restarting CoreDNS" {
  _run_acg_repair_hub_host_alias_test '192.168.97.2 k3d-k3d-cluster-server-0'

  [ "$status" -eq 0 ]
  run grep -c 'patch configmap coredns' "${REPAIR_HUB_HOST_ALIAS_LOG}"
  [ "$status" -eq 0 ]
  [ "$output" -eq 1 ]
  run grep -q 'rollout' "${REPAIR_HUB_HOST_ALIAS_LOG}"
  [ "$status" -ne 0 ]
}

@test "acg-up reconciles other app-cluster registrations after registering the hub" {
  run bash -c "awk '/register_app_cluster/{print NR; found=1} found && /argocd_reconcile_app_cluster_registrations/{print NR; exit}' bin/cluster-up"
  [ "$status" -eq 0 ]
  [ "$(printf '%s\n' "$output" | sed -n '1p')" -lt "$(printf '%s\n' "$output" | sed -n '2p')" ]
}

@test "acg-up verifies exact ACG registration before deploying observability" {
  local verify_line deploy_line
  verify_line="$(grep -nF 'argocd_require_app_cluster_registration' bin/cluster-up | cut -d: -f1)"
  deploy_line="$(grep -nF 'deploy_observability_acg "${_acg_observability_context}"' bin/cluster-up | cut -d: -f1)"
  [ -n "$verify_line" ]
  [ "$verify_line" -lt "$deploy_line" ]
  run grep -A4 -F 'argocd_require_app_cluster_registration' bin/cluster-up
  [ "$status" -eq 0 ]
  [[ "$output" == *'"${ARGOCD_APP_CLUSTER_NAME:-ubuntu-k3s}"'* ]]
  [[ "$output" == *'"${ARGOCD_APP_CLUSTER_PROVIDER:-${_cluster_provider}}"'* ]]
}

@test "acg-up does not capture the dry-run wrapper as its own base" {
  run grep -nF 'unset -f __k3dm_base_run_command' bin/cluster-up
  [ "$status" -ne 0 ]
  run grep -cF 'source "${REPO_ROOT}/scripts/lib/system_overrides.sh"' bin/cluster-up
  [ "$status" -eq 0 ]
  [ "$output" -eq 1 ]
}

@test "acg-up dry-run previews core and never crosses the Step 4 seam" {
  local stub_bin="${BATS_TEST_TMPDIR}/bin"
  local stub_log="${BATS_TEST_TMPDIR}/stub.log"
  export HOME="${BATS_TEST_TMPDIR}/home"
  mkdir -p "${stub_bin}" "${HOME}/.ssh"
  : > "${stub_log}"

  cat > "${stub_bin}/k3d" <<'STUB'
#!/usr/bin/env bash
printf 'k3d %s\n' "$*" >> "${STUB_LOG}"
if [[ "$*" == "cluster list" ]]; then
  exit 0
fi
printf 'MUTATION: k3d %s\n' "$*" >> "${STUB_LOG}"
exit 0
STUB
  cat > "${stub_bin}/kubectl" <<'STUB'
#!/usr/bin/env bash
printf 'kubectl %s\n' "$*" >> "${STUB_LOG}"
if [[ "$*" == *" apply "* || "$*" == apply\ * || "$*" == *"patch"* || "$*" == *"delete"* ]]; then
  printf 'MUTATION: kubectl %s\n' "$*" >> "${STUB_LOG}"
fi
exit 0
STUB
  cat > "${stub_bin}/launchctl" <<'STUB'
#!/usr/bin/env bash
printf 'MUTATION: launchctl %s\n' "$*" >> "${STUB_LOG}"
exit 0
STUB
  cat > "${stub_bin}/deploy_cluster" <<'STUB'
#!/usr/bin/env bash
printf 'MUTATION: deploy_cluster %s\n' "$*" >> "${STUB_LOG}"
exit 0
STUB
  cat > "${stub_bin}/deploy_vault" <<'STUB'
#!/usr/bin/env bash
printf 'MUTATION: deploy_vault %s\n' "$*" >> "${STUB_LOG}"
exit 0
STUB
  cat > "${stub_bin}/aws" <<'STUB'
#!/usr/bin/env bash
printf 'arn:aws:iam::000000000000:user/test\n'
STUB
  cat > "${stub_bin}/node" <<'STUB'
#!/usr/bin/env bash
exit 1
STUB
  chmod +x "${stub_bin}"/*

  mkdir -p "${HOME}/.config/k3d-manager"
  printf 'hub\n' > "${HOME}/.config/k3d-manager/machine-role"
  export XDG_CONFIG_HOME="${HOME}/.config"
  export HOME STUB_LOG="${stub_log}"
  export PATH="${stub_bin}:$PATH"
  run env DRY_RUN=1 CLUSTER_PROVIDER=k3s-aws bin/cluster-up

  [ "$status" -eq 0 ]
  [[ "$output" == *"DRY_RUN: would provision k3s-aws cluster"* ]]
  [[ "$output" == *"DRY_RUN: would start autossh tunnel"* ]]
  [[ "$output" == *"DRY_RUN: would create local Hub cluster"* ]]
  [[ "$output" == *"DRY_RUN: provisioning plan complete"* ]]
  [[ "$output" == *"DRY_RUN: no changes were made."* ]]
  run grep -q 'MUTATION:' "${stub_log}"
  [ "$status" -ne 0 ]
}

@test "acg-up sources the Argo CD plugin before readiness checks" {
  run grep -nF 'NODE_PATH="${_ACG_DIR}/node_modules" node -e "require('\''playwright'\'')"' bin/cluster-up
  [ "$status" -eq 0 ]
  [[ "$output" == *"require('playwright')"* ]]

  run grep -nF 'npm --prefix "${_ACG_DIR}" ci' bin/cluster-up
  [ "$status" -eq 0 ]
  [[ "$output" == *'npm --prefix "${_ACG_DIR}" ci'* ]]

  run grep -nF 'PLUGINS_DIR="${SCRIPT_DIR}/plugins"' bin/cluster-up
  [ "$status" -eq 0 ]
  [[ "$output" == *'PLUGINS_DIR="${SCRIPT_DIR}/plugins"'* ]]

  run grep -nF 'source "${REPO_ROOT}/scripts/plugins/argocd.sh"' bin/cluster-up
  [ "$status" -eq 0 ]
  [[ "$output" == *"scripts/plugins/argocd.sh"* ]]

  run grep -nF 'source "${REPO_ROOT}/scripts/plugins/keycloak.sh"' bin/cluster-up
  [ "$status" -eq 0 ]
  [[ "$output" == *"scripts/plugins/keycloak.sh"* ]]

  run grep -nF 'shopping_cart_prepare_infra_bootstrap' bin/cluster-up
  [ "$status" -eq 0 ]
  [[ "$output" == *"shopping_cart_prepare_infra_bootstrap"* ]]

  run grep -nF 'shopping_cart_prepare_cluster_secrets_and_seed' bin/cluster-up
  [ "$status" -eq 0 ]

  run grep -nF 'register_app_cluster' bin/cluster-up
  [ "$status" -eq 0 ]
  [[ "$output" == *"register_app_cluster"* ]]

  run grep -nF 'deploy_shopping_cart_data' bin/cluster-up
  [ "$status" -eq 0 ]
  [[ "$output" == *"deploy_shopping_cart_data"* ]]

  run grep -nF 'shopping_cart_reconcile_product_catalog' bin/cluster-up
  [ "$status" -eq 0 ]
  [[ "$output" == *"shopping_cart_reconcile_product_catalog"* ]]

  run grep -nF '_argocd_write_port_forward_wrapper "${_argocd_pf_wrapper}" "${_argocd_pf_log}"' bin/cluster-up
  [ "$status" -eq 0 ]
  [[ "$output" == *"_argocd_write_port_forward_wrapper"* ]]

  run grep -nF '_argocd_write_browser_https_wrapper "${_argocd_browser_wrapper}" "${_argocd_browser_log}"' bin/cluster-up
  [ "$status" -eq 0 ]
  [[ "$output" == *"_argocd_write_browser_https_wrapper"* ]]

  run grep -nF '_argocd_issue_browser_tls_material "${_argocd_browser_tls_dir}"' bin/cluster-up
  [ "$status" -eq 0 ]
  [[ "$output" == *"_argocd_issue_browser_tls_material"* ]]

  run grep -nF 'security add-trusted-cert -d -r trustRoot' bin/cluster-up
  [ "$status" -eq 0 ]
  [[ "$output" == *"security add-trusted-cert"* ]]

  run grep -nF '_argocd_browser_https_is_ready "https://${ARGOCD_BROWSER_HOST:-argocd.shopping-cart.local}:${ARGOCD_BROWSER_PORT:-443}/healthz"' bin/cluster-up
  [ "$status" -eq 0 ]
  [[ "$output" == *"_argocd_browser_https_is_ready"* ]]

  run grep -nF '_argocd_write_port_forward_wrapper "${_keycloak_browser_wrapper}" "${_keycloak_browser_log}"' bin/cluster-up
  [ "$status" -eq 0 ]
  [[ "$output" == *"_argocd_write_port_forward_wrapper"* ]]
  local wrapper_line="${output%%:*}"

  run grep -nF 'Step 10e/14 — Installing Istio ingress HTTP listener' bin/cluster-up
  [ "$status" -eq 0 ]
  [[ "$output" == *"Istio ingress HTTP listener"* ]]
  run grep -nF 'Istio ingress HTTP listener already healthy' bin/cluster-up
  [ "$status" -eq 0 ]
  local health_line="${output%%:*}"
  [ "$wrapper_line" -lt "$health_line" ]

  run grep -nF 'Step 10f/14 — Wiring ArgoCD SSO' bin/cluster-up
  [ "$status" -eq 0 ]
  [[ "$output" == *"Wiring ArgoCD SSO"* ]]



  run grep -nF 'realm import is required for SSO and cannot be skipped' bin/cluster-up
  [ "$status" -eq 0 ]
  [[ "$output" == *"realm import is required for SSO and cannot be skipped"* ]]

  run grep -nF 'kubectl --context k3d-k3d-cluster -n cicd get app shopping-cart-identity -o wide || true' bin/cluster-up
  [ "$status" -eq 0 ]
  [[ "$output" == *"shopping-cart-identity"* ]]

  run grep -nF '_import_status=$(_acg_keycloak_import_realm' bin/cluster-up
  [ "$status" -eq 0 ]
  [[ "$output" == *'_import_status=$(_acg_keycloak_import_realm'* ]]
}

@test "acg-up restores cosign signing only for a newly created Hub" {
  run grep -nF '_dry_guard "restore cosign signing"' bin/cluster-up
  [ "$status" -eq 0 ]
  local restore_line="${output%%:*}"
  run grep -nF 'elif ! _argocd_bootstrap_is_ready' bin/cluster-up
  [ "$status" -eq 0 ]
  local existing_line="${output%%:*}"
  [ "$restore_line" -lt "$existing_line" ]
  run grep -nF '_dry_guard "deploy ArgoCD"' bin/cluster-up
  [ "$status" -eq 0 ]
  local argocd_line="${output%%:*}"
  [ "$argocd_line" -lt "$restore_line" ]
}

@test "acg-up never references signing_init or signing_rotate_key" {
  run grep -nE 'signing_(init|rotate_key)' bin/cluster-up
  [ "$status" -ne 0 ]
}

@test "acg-up preserves existing Vault identity secrets on rebuild" {
  run grep -nF '_vault_kv_exists "keycloak/admin"' scripts/plugins/shopping_cart.sh
  [ "$status" -eq 0 ]
  [[ "$output" == *'_vault_kv_exists "keycloak/admin"'* ]]

  run grep -nF '_vault_kv_exists "keycloak/clients"' scripts/plugins/shopping_cart.sh
  [ "$status" -eq 0 ]
  [[ "$output" == *'_vault_kv_exists "keycloak/clients"'* ]]

  run grep -nF '_vault_kv_exists "ldap/admin"' scripts/plugins/shopping_cart.sh
  [ "$status" -eq 0 ]
  [[ "$output" == *'_vault_kv_exists "ldap/admin"'* ]]
}

@test "the LDAP user step stops on an unknown answer and does not change a password" {
  local helper="${BATS_TEST_TMPDIR}/ldap-vault-branch.sh" puts="${BATS_TEST_TMPDIR}/ldap-password-writes" continued="${BATS_TEST_TMPDIR}/ldap-continued"
  [[ "${BATS_TEST_TMPDIR}" == *"bats"* || -n "${BATS_TEST_TMPDIR}" ]]
  sed -n '/^      if _vault_kv_exists .*_ldap_user_vault_path/,/^      if printf/p' "${CLUSTER_UP_FILE:-bin/cluster-up}" | sed '$d' >"${helper}"
  [ -s "${helper}" ]
  [[ "${helper}" == "${BATS_TEST_TMPDIR}"/* ]]
  run env LDAP_PUT_LOG="${puts}" LDAP_CONTINUED="${continued}" bash -c '
    _ldap_user_vault_path=keycloak/users/admin
    _vault_kv_exists() { return 2; }
    _err() { printf "%s\\n" "$*" >&2; }
    _vault_kv_get_field() { printf old-password; }
    openssl() { printf new-password; }
    _vault_kv_put() { printf "%s\\n" "$*" >>"$LDAP_PUT_LOG"; }
    source "$1"
    printf continued >"$LDAP_CONTINUED"
  ' bash "${helper}"
  [ "$status" -eq 1 ]
  [[ "$output" == *"keycloak/users/admin"* ]]
  [ ! -e "${puts}" ]
  [ ! -e "${continued}" ]
}

@test "acg-up verifies every LDAP password before checkpointing the seed" {
  run grep -nF 'ldapwhoami -x -H ldap://localhost:1389' bin/cluster-up
  [ "$status" -eq 0 ]

  run grep -nF 'LDAP password seed failed verification; checkpoint not written' bin/cluster-up
  [ "$status" -eq 0 ]

  run bash -c '
    seed_block=$(sed -n "/Step 10d.5\/14/,/Step 10d.6\/14/p" bin/cluster-up)
    test "$(printf "%s" "$seed_block" | grep -c "_cp_write \\\"step-10d5-ldap-passwords\\\"")" -eq 1
    printf "%s" "$seed_block" | grep -q "LDAP password seed failed verification; checkpoint not written"
  '
  [ "$status" -eq 0 ]
}

@test "acg-up seeds LDAP users with the openldap-admin Secret, not the pod env" {
  run bash -c '
    seed_block=$(sed -n "/Step 10d.5\\/14/,/Step 10d.6\\/14/p" bin/cluster-up)
    printf "%s" "$seed_block" | grep -q "_acg_ldap_bind_pass"
  '
  [ "$status" -eq 0 ]

  run bash -c '
    seed_block=$(sed -n "/Step 10d.5\\/14/,/Step 10d.6\\/14/p" bin/cluster-up)
    printf "%s" "$seed_block" | grep -q -- "-y \\\"\${_ldap_admin_password_file}\\\""
  '
  [ "$status" -eq 0 ]

  run bash -c '
    seed_block=$(sed -n "/Step 10d.5\\/14/,/Step 10d.6\\/14/p" bin/cluster-up)
    printf "%s" "$seed_block" | grep -q "LDAP_ADMIN_PASSWORD"
  '
  [ "$status" -ne 0 ]
}

@test "acg-up keeps LDAP user passwords out of command arguments" {
  run grep -nF 'ldappasswd -x -H ldap://localhost:1389' bin/cluster-up
  [ "$status" -eq 0 ]

  run grep -nF -- "-S \"uid=\$1,ou=users,dc=home,dc=org\"" bin/cluster-up
  [ "$status" -eq 0 ]

  run grep -nF -- '-y "${_ldap_password_file}"' bin/cluster-up
  [ "$status" -eq 0 ]

  run grep -nF -- '-s "${_ldap_user_pass}"' bin/cluster-up
  [ "$status" -ne 0 ]

  run grep -nF -- '-w "${_ldap_user_pass}"' bin/cluster-up
  [ "$status" -ne 0 ]
}

@test "acg-up selects the LDAP provider by type and keeps its password off argv" {
  local helper="${BATS_TEST_TMPDIR}/ldap-provider-helper.sh"
  local argv_log="${BATS_TEST_TMPDIR}/kubectl-argv.log"
  local stdin_log="${BATS_TEST_TMPDIR}/kubectl-stdin.log"
  sed -n '/function _acg_keycloak_ldap_provider_id/,/^}/p' bin/cluster-up > "${helper}"
  export KUBECTL_ARGV_LOG="${argv_log}" KUBECTL_STDIN_LOG="${stdin_log}"

  run bash -c '
    source "$1"
    kubectl() {
      printf "%s\n" "$*" >> "$KUBECTL_ARGV_LOG"
      cat > "$KUBECTL_STDIN_LOG"
      printf "%s\n" "398e5ed4,full-name-ldap-mapper" "a5a37610,ldap"
    }
    _acg_keycloak_ldap_provider_id keycloak-0 secret-pass
  ' bash "${helper}"
  [ "${status}" -eq 0 ]
  [ "${output}" = "a5a37610" ]
  run grep -qF 'secret-pass' "${argv_log}"
  [ "$status" -ne 0 ]
  [ "$(cat "${stdin_log}")" = "secret-pass" ]
}

@test "acg-up reads the LDAP bind password from openldap-admin" {
  local helper="${BATS_TEST_TMPDIR}/ldap-bind-helper.sh"
  local argv_log="${BATS_TEST_TMPDIR}/kubectl-argv.log"
  sed -n '/function _acg_ldap_bind_pass/,/^}/p' bin/cluster-up > "${helper}"
  export KUBECTL_ARGV_LOG="${argv_log}"

  run bash -c '
    source "$1"
    kubectl() {
      printf "%s\n" "$*" >> "$KUBECTL_ARGV_LOG"
      printf "p/w&x+y" | base64
    }
    _acg_ldap_bind_pass
  ' bash "${helper}"
  [ "${status}" -eq 0 ]
  [ "${output}" = "p/w&x+y" ]
  grep -qF "openldap-admin" "${argv_log}"
  grep -qF "LDAP_ADMIN_PASSWORD" "${argv_log}"
}

@test "acg-up uses the LDAP provider helper and removes the substring lookup" {
  run grep -nF "grep -B1 'ldap'" bin/cluster-up
  [ "${status}" -ne 0 ]
  run grep -nF -- "--password '\${_kc_admin_pass}'" bin/cluster-up
  [ "${status}" -ne 0 ]
  run grep -nF 'bindCredential=[\"${_ldap_admin_pass}' bin/cluster-up
  [ "${status}" -ne 0 ]
  run bash -c '
    block=$(sed -n "/Step 10d.7\\/14/,/step-10d7-group-mapper/p" bin/cluster-up)
    grep -q '\''"\$parent" != "\$1"'\'' <<<"$block"
    grep -q "group-ldap-mapper" <<<"$block"
    grep -q '\''delete "components/\$id"'\'' <<<"$block"
  '
  [ "${status}" -eq 0 ]
  run bash -c '
    block=$(sed -n "/Step 10d\\/14/,/kill \"\${_kc_pf_pid}\"/p" bin/cluster-up)
    grep -q _keycloak_smoke_ensure_realm <<<"$block"
    if grep -q '\''{\\"frontendUrl\\"'\'' <<<"$block"; then exit 1; fi
  '
  [ "${status}" -eq 0 ]
}

@test "acg-up restarts the argocd browser listener when only the wrapper changed" {
  run grep -nF 'if [[ -f "${_argocd_browser_plist}" ]] && [[ "${_argocd_browser_wrapper_changed}" -eq 0 ]] && [[ "${_argocd_browser_tls_renewed}" -eq 0 ]] && diff -q' bin/cluster-up
  [ "$status" -eq 0 ]

  run grep -cF '_argocd_browser_wrapper_changed=1' bin/cluster-up
  [ "$status" -eq 0 ]
  [ "$output" -eq 1 ]

  run bash -c "awk '/_argocd_browser_wrapper_before=\"\"/{print NR} /_argocd_write_browser_https_wrapper \"/{print NR} /_argocd_browser_wrapper_changed=0/{print NR}' bin/cluster-up"
  [ "$status" -eq 0 ]
  [ "$(printf '%s\n' "$output" | sed -n '1p')" -lt "$(printf '%s\n' "$output" | sed -n '2p')" ]
  [ "$(printf '%s\n' "$output" | sed -n '2p')" -lt "$(printf '%s\n' "$output" | sed -n '3p')" ]
}

@test "acg-up registers the app cluster with a real provider and the shopping-cart label" {
  run grep -nF 'ARGOCD_APP_CLUSTER_PROVIDER="${ARGOCD_APP_CLUSTER_PROVIDER:-${_cluster_provider}}"' bin/cluster-up
  [ "$status" -eq 0 ]

  run grep -nF 'ARGOCD_APP_CLUSTER_SHOPPING_CART="${ARGOCD_APP_CLUSTER_SHOPPING_CART:-true}"' bin/cluster-up
  [ "$status" -eq 0 ]

  run bash -c "awk '/ARGOCD_APP_CLUSTER_SHOPPING_CART=/{print NR; found=1} found && /^  register_app_cluster\$/{print NR; exit}' bin/cluster-up"
  [ "$status" -eq 0 ]
  [ "$(printf '%s\n' "$output" | sed -n '1p')" -lt "$(printf '%s\n' "$output" | sed -n '2p')" ]
}

_load_image_pull_helpers() {
  sed -n '/^function _acg_image_pull_blocked()/,/^}$/p' bin/cluster-up > "${BATS_TEST_TMPDIR}/a.sh"
  sed -n '/^function _acg_data_layer_abort_on_image_pull()/,/^}$/p' bin/cluster-up > "${BATS_TEST_TMPDIR}/b.sh"
  source scripts/lib/system.sh
  source "${BATS_TEST_TMPDIR}/a.sh"
  source "${BATS_TEST_TMPDIR}/b.sh"
}

_load_data_layer_explain() {
  sed -n '/^function _acg_data_layer_explain()/,/^}$/p' bin/cluster-up > "${BATS_TEST_TMPDIR}/data-layer-explain.sh"
  source scripts/lib/system.sh
  source "${BATS_TEST_TMPDIR}/data-layer-explain.sh"
}

@test "acg-up data-layer explanation reports sync cause and NotReady node" {
  run bash -c '
    '"$(declare -f _load_data_layer_explain)"'
    _load_data_layer_explain
    kubectl() {
      case "$*" in
        *"get application"*) printf "%s\n" "failed calling webhook validate.externalsecret.external-secrets.io: no endpoints available" ;;
        *"get nodes"*) printf "%s\n" "ip-a Ready  control-plane 1h 1.32.0" "ip-b NotReady  <none> 1h 1.32.0" ;;
      esac
    }
    _acg_data_layer_explain data-layer
  '
  [ "$status" -eq 0 ]
  [[ "$output" == *"no endpoints available"* ]]
  [[ "$output" == *"app-cluster node not Ready: ip-b NotReady"* ]]
  [[ "$output" != *"ip-a"* ]]
  run grep -c '_acg_data_layer_explain "${_dl_app_name}"' bin/cluster-up
  [ "$status" -eq 0 ]
  [ "$output" -eq 2 ]
}

@test "acg-up data-layer explanation stays silent when healthy" {
  run bash -c '
    '"$(declare -f _load_data_layer_explain)"'
    _load_data_layer_explain
    kubectl() {
      case "$*" in
        *"get application"*) : ;;
        *"get nodes"*) printf "%s\n" "ip-a Ready  control-plane 1h 1.32.0" ;;
      esac
    }
    _acg_data_layer_explain data-layer
  '
  [ "$status" -eq 0 ]
  [[ "$output" != *"last sync operation"* ]]
  [[ "$output" != *"not Ready"* ]]
}

@test "acg-up data-layer explanation truncates long operation messages" {
  run bash -c '
    '"$(declare -f _load_data_layer_explain)"'
    _load_data_layer_explain
    message=$(printf "x%.0s" {1..1000})
    kubectl() {
      case "$*" in
        *"get application"*) printf "%s\n" "$message" ;;
        *"get nodes"*) : ;;
      esac
    }
    explain_out=$(_acg_data_layer_explain data-layer 2>&1)
    [[ "$explain_out" == *"last sync operation: "* ]]
    x_count=$(printf "%s\n" "$explain_out" | tr -cd x | wc -c)
    [ "$x_count" -eq 400 ]
  '
  [ "$status" -eq 0 ]
}

@test "acg-up data-layer explanation survives kubectl failure" {
  run bash -c '
    '"$(declare -f _load_data_layer_explain)"'
    _load_data_layer_explain
    kubectl() { return 1; }
    _acg_data_layer_explain data-layer
  '
  [ "$status" -eq 0 ]
}

@test "acg-up reconnect timeout does not claim the controller connected" {
  run bash -c '
    sed -n "/^_argocd_conn_deadline=/,/^[[:space:]]*_info.*ArgoCD controller connected.*proceeding/p" bin/cluster-up > "${BATS_TEST_TMPDIR}/reconnect.sh"
    printf "fi\n" >> "${BATS_TEST_TMPDIR}/reconnect.sh"
    source scripts/lib/system.sh
    _info() { printf "%s\n" "$*"; }
    _warn() { printf "%s\n" "$*"; }
    argocd() { printf "[]\n"; }
    python3() { printf "Unknown\n"; }
    sleep() { :; }
    date_state="${BATS_TEST_TMPDIR}/date.calls"
    date() {
      if [[ -e "${date_state}" ]]; then
        printf "999\n"
      else
        : > "${date_state}"
        printf "0\n"
      fi
    }
    source "${BATS_TEST_TMPDIR}/reconnect.sh"
  '
  [ "$status" -eq 0 ]
  [[ "$output" == *"did not reconnect"* ]]
  [[ "$output" != *"connected to ubuntu-k3s — proceeding"* ]]
}

_pods_json_imagepullbackoff() {
  cat <<'JSON'
{"items":[{"metadata":{"name":"minio-0"},"status":{"containerStatuses":[
 {"name":"minio","state":{"waiting":{"reason":"ImagePullBackOff","message":"Back-off pulling image \"quay.io/minio/minio:X\": 401 UNAUTHORIZED"}}}]}},
 {"metadata":{"name":"redis-cart-0"},"status":{"containerStatuses":[{"name":"redis","state":{"running":{}}}]}}]}
JSON
}

@test "acg-up image-pull probe reports a blocked container with pod, container and reason" {
  run bash -c '
    '"$(declare -f _load_image_pull_helpers _pods_json_imagepullbackoff)"'
    _load_image_pull_helpers
    kubectl() { _pods_json_imagepullbackoff; }
    _acg_image_pull_blocked shopping-cart-data ubuntu-k3s
  '
  [ "$status" -eq 0 ]
  [[ "$output" == *"pod/minio-0 minio ImagePullBackOff"* ]]
  [[ "$output" == *"401 UNAUTHORIZED"* ]]
  [[ "$output" != *"redis-cart-0"* ]]
}

@test "acg-up image-pull probe stays quiet when every container is running" {
  run bash -c '
    '"$(declare -f _load_image_pull_helpers)"'
    _load_image_pull_helpers
    kubectl() { echo "{\"items\":[{\"metadata\":{\"name\":\"redis-cart-0\"},\"status\":{\"containerStatuses\":[{\"name\":\"redis\",\"state\":{\"running\":{}}}]}}]}"; }
    _acg_image_pull_blocked shopping-cart-data ubuntu-k3s
  '
  [ "$status" -ne 0 ]
  [ -z "$output" ]
}

@test "acg-up image-pull probe ignores a non-fatal waiting reason" {
  run bash -c '
    '"$(declare -f _load_image_pull_helpers)"'
    _load_image_pull_helpers
    kubectl() { echo "{\"items\":[{\"metadata\":{\"name\":\"minio-0\"},\"status\":{\"containerStatuses\":[{\"name\":\"minio\",\"state\":{\"waiting\":{\"reason\":\"ContainerCreating\"}}}]}}]}"; }
    _acg_image_pull_blocked shopping-cart-data ubuntu-k3s
  '
  [ "$status" -ne 0 ]
}

@test "acg-up data-layer abort waits three polls before giving up" {
  run bash -c '
    '"$(declare -f _load_image_pull_helpers _pods_json_imagepullbackoff)"'
    _load_image_pull_helpers
    kubectl() { _pods_json_imagepullbackoff; }
    for i in 1 2 3; do
      if _acg_data_layer_abort_on_image_pull; then echo "ABORT_AT=$i"; break; fi
    done
  '
  [ "$status" -eq 0 ]
  [[ "$output" == *"not settled (1/3)"* ]]
  [[ "$output" == *"not settled (2/3)"* ]]
  [[ "$output" == *"blocked on an image pull, not on a slow sync"* ]]
  [[ "$output" == *"ABORT_AT=3"* ]]
}

@test "acg-up data-layer abort resets its strike count when the pull recovers" {
  run bash -c '
    '"$(declare -f _load_image_pull_helpers _pods_json_imagepullbackoff)"'
    _load_image_pull_helpers
    kubectl() { _pods_json_imagepullbackoff; }
    _acg_data_layer_abort_on_image_pull || true
    _acg_data_layer_abort_on_image_pull || true
    kubectl() { echo "{\"items\":[]}"; }
    _acg_data_layer_abort_on_image_pull || true
    echo "strikes=${_DL_IMAGE_STRIKES}"
  '
  [ "$status" -eq 0 ]
  [[ "$output" == *"strikes=0"* ]]
}

@test "acg-up checks for a blocked image pull inside both data-layer sync waits" {
  run grep -c '_acg_data_layer_abort_on_image_pull' bin/cluster-up
  [ "$status" -eq 0 ]
  [ "$output" -eq 3 ]
}

_load_acg_up_cleanup() {
  sed -n '/^function _acg_up_cleanup()/,/^}$/p' bin/cluster-up > "${BATS_TEST_TMPDIR}/c.sh"
  source scripts/lib/system.sh
  source "${BATS_TEST_TMPDIR}/c.sh"
}

@test "acg-up failure cleanup leaves a port-forward owned by another run" {
  run bash -c '
    '"$(declare -f _load_acg_up_cleanup)"'
    export _ACG_STATE_DIR="${BATS_TEST_TMPDIR}/state"
    mkdir -p "${_ACG_STATE_DIR}/run"
    printf "93911\n" > "${_ACG_STATE_DIR}/run/acg-prom-pf.pid"
    kill() { echo "KILL_CALLED $*"; }
    _ACG_UP_OWNED_PIDS=" 12345"
    _load_acg_up_cleanup
    ( exit 1 ); _acg_up_cleanup
    [[ -f "${_ACG_STATE_DIR}/run/acg-prom-pf.pid" ]]
  '
  [ "$status" -eq 0 ]
  [[ "$output" != *"KILL_CALLED"* ]]
}

@test "acg-up failure cleanup kills and removes a port-forward owned by this run" {
  run bash -c '
    '"$(declare -f _load_acg_up_cleanup)"'
    export _ACG_STATE_DIR="${BATS_TEST_TMPDIR}/state"
    mkdir -p "${_ACG_STATE_DIR}/run"
    printf "93911\n" > "${_ACG_STATE_DIR}/run/acg-prom-pf.pid"
    kill() { echo "KILL_CALLED $*"; }
    _ACG_UP_OWNED_PIDS=" 93911"
    _load_acg_up_cleanup
    ( exit 1 ); _acg_up_cleanup
    [[ ! -f "${_ACG_STATE_DIR}/run/acg-prom-pf.pid" ]]
  '
  [ "$status" -eq 0 ]
  [[ "$output" == *"KILL_CALLED 93911"* ]]
}

@test "acg-up records Vault port-forward ownership" {
  local vault_line
  vault_line="$(grep -n '_vault_pf_pid=\$!' bin/cluster-up | cut -d: -f1)"
  [ "$(sed -n "$((vault_line + 1))p" bin/cluster-up | grep -c '_ACG_UP_OWNED_PIDS+=')" -eq 1 ]
}

_load_acg_up_marker_clear() {
  sed -n '/^function _acg_up_clear_stack_marker()/,/^}$/p' bin/cluster-up > "${BATS_TEST_TMPDIR}/c.sh"
  source scripts/lib/system.sh
  source "${BATS_TEST_TMPDIR}/c.sh"
}

@test "acg-up failure cleanup warns for a stack created by this run" {
  run bash -c '
    '"$(declare -f _load_acg_up_cleanup)"'
    export _ACG_STATE_DIR="${BATS_TEST_TMPDIR}/state"
    mkdir -p "${_ACG_STATE_DIR}/run"
    printf "stack_name=k3d-manager-cluster\nregion=us-west-2\n" > "${_ACG_STATE_DIR}/run/cf-stack-created"
    aws() { printf "%s\n" "$*" >> "${BATS_TEST_TMPDIR}/aws.calls"; }
    _load_acg_up_cleanup
    ( exit 1 ); _acg_up_cleanup
  '
  [ "${status}" -eq 0 ]
  [[ "${output}" == *"CloudFormation stack 'k3d-manager-cluster' (us-west-2) was created by this run"* ]]
  [[ "${output}" == *"make down"* ]]
  [[ "${output}" != *"(not confirmed)"* ]]
  [ "$(cat "${BATS_TEST_TMPDIR}/aws.calls")" = "cloudformation describe-stacks --stack-name k3d-manager-cluster --region us-west-2" ]
}

@test "acg-up failure cleanup reports a missing marked stack" {
  run bash -c '
    '"$(declare -f _load_acg_up_cleanup)"'
    export _ACG_STATE_DIR="${BATS_TEST_TMPDIR}/state"
    mkdir -p "${_ACG_STATE_DIR}/run"
    printf "stack_name=k3d-manager-cluster\nregion=us-west-2\n" > "${_ACG_STATE_DIR}/run/cf-stack-created"
    aws() {
      printf "%s\n" "$*" >> "${BATS_TEST_TMPDIR}/aws.calls"
      echo "An error occurred (ValidationError) when calling the DescribeStacks operation: Stack with id k3d-manager-cluster does not exist" >&2
      return 255
    }
    _load_acg_up_cleanup
    ( exit 1 ); _acg_up_cleanup
  '
  [ "${status}" -eq 0 ]
  [[ "${output}" == *"no CloudFormation stack was created by this run"* ]]
  [[ "${output}" != *"still running — billable"* ]]
  [ "$(cat "${BATS_TEST_TMPDIR}/aws.calls")" = "cloudformation describe-stacks --stack-name k3d-manager-cluster --region us-west-2" ]
}

@test "acg-up failure cleanup keeps an unconfirmed warning on AWS failure" {
  run bash -c '
    '"$(declare -f _load_acg_up_cleanup)"'
    export _ACG_STATE_DIR="${BATS_TEST_TMPDIR}/state"
    mkdir -p "${_ACG_STATE_DIR}/run"
    printf "stack_name=k3d-manager-cluster\nregion=us-west-2\n" > "${_ACG_STATE_DIR}/run/cf-stack-created"
    aws() { printf "%s\n" "$*" >> "${BATS_TEST_TMPDIR}/aws.calls"; echo "Unable to locate credentials" >&2; return 255; }
    _load_acg_up_cleanup
    ( exit 1 ); _acg_up_cleanup
  '
  [ "${status}" -eq 0 ]
  [[ "${output}" == *"still running — billable (not confirmed)"* ]]
  [ "$(cat "${BATS_TEST_TMPDIR}/aws.calls")" = "cloudformation describe-stacks --stack-name k3d-manager-cluster --region us-west-2" ]
}

@test "acg-up failure cleanup does not warn for a reused stack" {
  run bash -c '
    '"$(declare -f _load_acg_up_cleanup)"'
    export _ACG_STATE_DIR="${BATS_TEST_TMPDIR}/state"
    mkdir -p "${_ACG_STATE_DIR}/run"
    _load_acg_up_cleanup
    ( exit 1 ); _acg_up_cleanup
  '
  [ "${status}" -eq 0 ]
  [[ "${output}" != *"CloudFormation stack"* ]]
}

@test "acg-up success clears the CloudFormation ownership marker" {
  run bash -c '
    '"$(declare -f _load_acg_up_marker_clear)"'
    export _ACG_STATE_DIR="${BATS_TEST_TMPDIR}/state"
    mkdir -p "${_ACG_STATE_DIR}/run"
    : > "${_ACG_STATE_DIR}/run/cf-stack-created"
    _load_acg_up_marker_clear
    _acg_up_clear_stack_marker
    if [[ -e "${_ACG_STATE_DIR}/run/cf-stack-created" ]]; then
      exit 1
    fi
  '
  [ "${status}" -eq 0 ]
}

@test "acg-up clears a stale ownership marker at start and after success" {
  local _trap _start _state _done
  _trap="$(grep -n '^trap _acg_up_cleanup EXIT$' bin/cluster-up | cut -d: -f1)"
  _start="$(grep -n '^_acg_up_clear_stack_marker$' bin/cluster-up | head -1 | cut -d: -f1)"
  _state="$(grep -n 'acg-state.json"$' bin/cluster-up | tail -1 | cut -d: -f1)"
  _done="$(grep -n '^_acg_up_clear_stack_marker$' bin/cluster-up | tail -1 | cut -d: -f1)"
  [ -n "${_trap}" ] && [ -n "${_start}" ] && [ -n "${_state}" ]
  [ "${_start}" -eq $((_trap + 1)) ]
  [ "${_done}" -gt "${_state}" ]
}

@test "acg-up failure cleanup tolerates a missing or unreadable marker" {
  run bash -c '
    '"$(declare -f _load_acg_up_cleanup)"'
    export _ACG_STATE_DIR="${BATS_TEST_TMPDIR}/state"
    mkdir -p "${_ACG_STATE_DIR}/run"
    : > "${_ACG_STATE_DIR}/run/cf-stack-created"
    chmod 000 "${_ACG_STATE_DIR}/run/cf-stack-created"
    _load_acg_up_cleanup
    ( exit 1 ); _acg_up_cleanup
  '
  [ "${status}" -eq 0 ]
}

@test "acg-up failure cleanup leaves a pre-existing cloudflare tunnel running" {
  run bash -c '
    '"$(declare -f _load_acg_up_cleanup)"'
    export _ACG_STATE_DIR="${BATS_TEST_TMPDIR}/state"
    mkdir -p "${_ACG_STATE_DIR}/run"
    _load_acg_up_cleanup
    launchctl() { echo "LAUNCHCTL_CALLED $*"; }
    ( exit 1 ); _acg_up_cleanup
  '
  [ "$status" -eq 0 ]
  [[ "$output" != *"LAUNCHCTL_CALLED"* ]]
  [[ "$output" == *"leaving the cloudflare tunnel up"* ]]
}

@test "acg-up failure cleanup removes only a tunnel it created itself" {
  run bash -c '
    '"$(declare -f _load_acg_up_cleanup)"'
    export _ACG_STATE_DIR="${BATS_TEST_TMPDIR}/state"
    mkdir -p "${_ACG_STATE_DIR}/run"
    _load_acg_up_cleanup
    launchctl() { echo "LAUNCHCTL_CALLED $1"; }
    _ACG_TUNNEL_PLIST_CREATED=1
    ( exit 1 ); _acg_up_cleanup
  '
  [ "$status" -eq 0 ]
  [[ "$output" == *"LAUNCHCTL_CALLED bootout"* ]]
  [[ "$output" == *"removing the cloudflare tunnel this run created"* ]]
}

@test "acg-up marks the tunnel plist as created only when none existed" {
  local lib=scripts/lib/cloudflare_tunnel.sh
  run grep -c '_ACG_TUNNEL_PLIST_CREATED=1' "$lib"
  [ "$status" -eq 0 ]
  [ "$output" -eq 1 ]
  run grep -c '\[\[ -f "${_named_tunnel_plist}" \]\] || _ACG_TUNNEL_PLIST_CREATED=1' "$lib"
  [ "$output" -eq 1 ]
  marker_line=$(awk '/_ACG_TUNNEL_PLIST_CREATED=1/{print NR; exit}' "$lib")
  install_line=$(awk '/install -m 644 "\$\{_named_tunnel_plist_tmp\}"/{print NR; exit}' "$lib")
  [ -n "$marker_line" ]
  [ -n "$install_line" ]
  [ "$marker_line" -lt "$install_line" ]
  run grep -c 'source "${REPO_ROOT}/scripts/lib/cloudflare_tunnel.sh"' bin/cluster-up
  [ "$output" -ge 1 ]
}

@test "acg-up failure cleanup never boots out the tunnel unconditionally" {
  run bash -c "sed -n '/^function _acg_up_cleanup()/,/^}\$/p' bin/cluster-up | grep -c 'launchctl bootout'"
  [ "$output" -eq 1 ]
  run bash -c "sed -n '/^function _acg_up_cleanup()/,/^}\$/p' bin/cluster-up | grep -n '_ACG_TUNNEL_PLIST_CREATED'"
  [ "$status" -eq 0 ]
}

@test "acg-up puts ~/.local/bin on PATH before anything reads it" {
  run bash -c "awk '/^set -euo pipefail/{print NR; found=1} found && /HOME\}\/\.local\/bin/{print NR; exit}' bin/cluster-up"
  [ "$status" -eq 0 ]
  [ "$(printf '%s\n' "$output" | wc -l | tr -d ' ')" -eq 2 ]
  run bash -c "awk '/HOME\}\/\.local\/bin:\\\$\{PATH\}/{print NR; found=1} found && /_command_exist k3d/{print NR; exit}' bin/cluster-up"
  [ "$status" -eq 0 ]
  [ "$(printf '%s\n' "$output" | sed -n '1p')" -lt "$(printf '%s\n' "$output" | sed -n '2p')" ]
}

@test "acg-up guards the PATH prepend so it cannot duplicate an existing entry" {
  local block="${BATS_TEST_TMPDIR}/path-block.sh"
  awk '/^# launchd starts this script/{found=1} found{print} found && /^fi$/{exit}' \
    bin/cluster-up > "${block}"
  run grep -c 'local/bin' "${block}"
  [ "$status" -eq 0 ]
  [ "$output" -ge 2 ]

  run bash -c "PATH=\"\${HOME}/.local/bin:/usr/bin:/bin\" bash -c 'source \"${block}\"; printf %s \"\${PATH}\"'"
  [ "$status" -eq 0 ]
  [ "$(printf '%s' "$output" | tr ':' '\n' | grep -c 'local/bin')" -eq 1 ]

  run bash -c "PATH=\"/usr/bin:/bin\" bash -c 'source \"${block}\"; printf %s \"\${PATH}\"'"
  [ "$status" -eq 0 ]
  [ "$(printf '%s' "$output" | tr ':' '\n' | grep -c 'local/bin')" -eq 1 ]
}

@test "acg-up Keycloak reverse tunnel helper accepts a non-zero HTTP status" {
  local stub_bin="${BATS_TEST_TMPDIR}/bin"
  mkdir -p "${stub_bin}"
  cat > "${stub_bin}/ssh" <<'STUB'
#!/usr/bin/env bash
printf '%s' "${STUB_CODE}"
exit "${STUB_RC:-0}"
STUB
  chmod +x "${stub_bin}/ssh"
  export PATH="${stub_bin}:${PATH}" STUB_CODE=404 STUB_RC=0

  run bash -c 'source <(sed -n "/function _acg_keycloak_reverse_tunnel_up/,/^}/p" bin/cluster-up); _acg_keycloak_reverse_tunnel_up'
  [ "${status}" -eq 0 ]
}

@test "acg-up Keycloak reverse tunnel helper rejects curl status 000" {
  local stub_bin="${BATS_TEST_TMPDIR}/bin"
  mkdir -p "${stub_bin}"
  cat > "${stub_bin}/ssh" <<'STUB'
#!/usr/bin/env bash
printf '%s' "${STUB_CODE}"
exit "${STUB_RC:-0}"
STUB
  chmod +x "${stub_bin}/ssh"
  export PATH="${stub_bin}:${PATH}" STUB_CODE=000 STUB_RC=7

  run bash -c 'source <(sed -n "/function _acg_keycloak_reverse_tunnel_up/,/^}/p" bin/cluster-up); _acg_keycloak_reverse_tunnel_up'
  [ "${status}" -ne 0 ]
}

@test "acg-up Keycloak reverse tunnel helper rejects an empty curl status" {
  local stub_bin="${BATS_TEST_TMPDIR}/bin"
  mkdir -p "${stub_bin}"
  cat > "${stub_bin}/ssh" <<'STUB'
#!/usr/bin/env bash
printf '%s' "${STUB_CODE}"
exit "${STUB_RC:-0}"
STUB
  chmod +x "${stub_bin}/ssh"
  export PATH="${stub_bin}:${PATH}" STUB_CODE= STUB_RC=255

  run bash -c 'source <(sed -n "/function _acg_keycloak_reverse_tunnel_up/,/^}/p" bin/cluster-up); _acg_keycloak_reverse_tunnel_up'
  [ "${status}" -ne 0 ]
}

@test "acg-up Step 10g.5 reuses or replaces the Keycloak reverse tunnel" {
  local block before_ssh
  block="$(sed -n "/Step 10g.5\\/14/,/Step 10e\\/14/p" bin/cluster-up)"
  [[ "${block}" == *"_acg_keycloak_reverse_tunnel_up"* ]]
  [[ "${block}" == *"already active on ubuntu:18080"* ]]
  [[ "${block}" == *"pkill -f"* ]]
  before_ssh="${block%%ssh -f -N*}"
  [[ "${before_ssh}" == *"_acg_keycloak_reverse_tunnel_up"* ]]
}

@test "acg-up root-owned state preflight is before launchd sudo" {
  local root_line sudo_line state_line
  root_line="$(grep -n -m1 -- '-user root' bin/cluster-up | cut -d: -f1)"
  sudo_line="$(grep -n -m1 -- '--interactive-sudo' bin/cluster-up | cut -d: -f1)"
  state_line="$(grep -n -m1 'create local state directories' bin/cluster-up | cut -d: -f1)"
  [ "${root_line}" -lt "${sudo_line}" ]
  [ "${root_line}" -gt "${state_line}" ]
}

@test "acg-up root-owned state preflight passes with no root-owned folders" {
  local block="${BATS_TEST_TMPDIR}/state-preflight.sh"
  sed -n '/^_acg_state_root=/,/^fi$/p' bin/cluster-up > "${block}"
  run env _ACG_STATE_BASE="${BATS_TEST_TMPDIR}/state" bash "${block}"
  [ "${status}" -eq 0 ]
  [ -z "${output}" ]
}

@test "acg-up root-owned state preflight stops with repair guidance" {
  local block="${BATS_TEST_TMPDIR}/state-preflight.sh"
  local stub_bin="${BATS_TEST_TMPDIR}/bin"
  mkdir -p "${stub_bin}"
  cat > "${stub_bin}/find" <<'STUB'
#!/usr/bin/env bash
printf '%s\n' "${BATS_TEST_TMPDIR}/state/logs"
STUB
  chmod +x "${stub_bin}/find"
  sed -n '/^_acg_state_root=/,/^fi$/p' bin/cluster-up > "${block}"
  run env _ACG_STATE_BASE="${BATS_TEST_TMPDIR}/state" PATH="${stub_bin}:${PATH}" bash "${block}"
  [ "${status}" -eq 2 ]
  [[ "${output}" == *"root-owned state folders found"* ]]
  [[ "${output}" == *"sudo chown -R"* ]]
}

_start_vault_port_fixture() {
  command -v lsof >/dev/null 2>&1 || skip "lsof not installed"
  local dir="${BATS_TEST_TMPDIR}"
  python3 -c 'import socket,time,sys
s=socket.socket(); s.setsockopt(socket.SOL_SOCKET,socket.SO_REUSEADDR,1); s.bind(("127.0.0.1",0)); s.listen(4)
open(sys.argv[1],"w").write(str(s.getsockname()[1]))
conns=[]
while True:
    c,_=s.accept(); conns.append(c)' "${dir}/port" &
  LISTENER_PID=$!
  local i
  for i in $(seq 1 50); do [[ -s "${dir}/port" ]] && break; sleep 0.1; done
  FIXTURE_PORT="$(cat "${dir}/port")"
  python3 -c 'import socket,time,sys
c=socket.create_connection(("127.0.0.1",int(sys.argv[1])))
open(sys.argv[2],"w").write("up")
time.sleep(120)' "${FIXTURE_PORT}" "${dir}/client" &
  CLIENT_PID=$!
  for i in $(seq 1 50); do [[ -s "${dir}/client" ]] && break; sleep 0.1; done
  [[ -s "${dir}/client" ]]
}

_stop_vault_port_fixture() {
  kill "${LISTENER_PID:-}" "${CLIENT_PID:-}" 2>/dev/null || true
}

@test "acg-up Vault port cleanup kills the listener but not a connected client such as an ssh -R tunnel" {
  _start_vault_port_fixture
  sed -n '/^function _acg_free_vault_local_port()/,/^}$/p' bin/cluster-up > "${BATS_TEST_TMPDIR}/free.sh"
  [ -s "${BATS_TEST_TMPDIR}/free.sh" ]
  run bash -c '_info() { printf "%s\n" "$*"; }; sleep() { :; }; source "$1"; _acg_free_vault_local_port "$2"' _ "${BATS_TEST_TMPDIR}/free.sh" "${FIXTURE_PORT}"
  local i listener_alive=1
  for i in $(seq 1 30); do kill -0 "${LISTENER_PID}" 2>/dev/null || { listener_alive=0; break; }; command sleep 0.1; done
  local client_alive=0
  kill -0 "${CLIENT_PID}" 2>/dev/null && client_alive=1
  _stop_vault_port_fixture
  [ "${status}" -eq 0 ]
  [[ "${output}" == *"in use"* ]]
  [ "${listener_alive}" -eq 0 ]
  [ "${client_alive}" -eq 1 ]
}

@test "acg-up Step 4 frees the Vault port through the listener-only cleanup" {
  run grep -c '^_acg_free_vault_local_port "${_vault_local_port}"$' bin/cluster-up
  [ "$status" -eq 0 ]
  [ "$output" -eq 1 ]
  run grep -cE 'lsof -ti:"\$\{_vault_local_port\}" 2>' bin/cluster-up
  [ "$output" -eq 0 ]
}

@test "cluster-up only trusts a healthy ArgoCD listener with a fresh certificate" {
  run grep -F 'if [[ "${_argocd_browser_tls_was_fresh}" -eq 1 ]] && _argocd_browser_https_is_ready' bin/cluster-up
  [ "$status" -eq 0 ]
  run grep -F '[[ "${_argocd_browser_tls_renewed}" -eq 0 ]]' bin/cluster-up
  [ "$status" -eq 0 ]
  run grep -F '_argocd_issue_browser_tls_material "${_argocd_browser_tls_dir}"' bin/cluster-up
  [ "$status" -eq 0 ]
}

@test "cluster-up renews a stale certificate even when the address answers and restarts the listener" {
  local repo_root block home_dir state_dir stub_bin cert
  repo_root="$(cd "${BATS_TEST_DIRNAME}/../../.." && pwd)"
  home_dir="${BATS_TEST_TMPDIR}/home"
  state_dir="${BATS_TEST_TMPDIR}/state"
  stub_bin="${BATS_TEST_TMPDIR}/bin"
  cert="${state_dir}/argocd-browser-https-tls/fullchain.crt"
  block="${BATS_TEST_TMPDIR}/browser-block.sh"
  mkdir -p "${state_dir}/run" "${state_dir}/bin" "${state_dir}/logs" "${state_dir}/argocd-browser-https-tls" "${home_dir}/Library/LaunchAgents" "${stub_bin}"
  openssl req -x509 -newkey rsa:2048 -nodes -keyout "${state_dir}/argocd-browser-https-tls/tls.key" \
    -out "${cert}" -days 5 -subj '/CN=fixture.invalid' >/dev/null 2>&1
  printf 'same wrapper\n' > "${state_dir}/bin/argocd-browser-https.sh"
  printf 'existing plist\n' > "${home_dir}/Library/LaunchAgents/com.k3d-manager.browser.argocd-https.plist"
  cat > "${stub_bin}/launchctl" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "${LAUNCHCTL_LOG}"
EOF
  chmod +x "${stub_bin}/launchctl"
  {
    printf '%s\n' 'if _is_mac; then'
    awk '
      /Step 4c\/12 — Installing ArgoCD browser HTTPS listener/ { capture=1 }
      capture && index($0, "_cluster_provider") && index($0, "k3s-gcp") { exit }
      capture { print }
    ' bin/cluster-up
  } > "${block}"
  [ -s "${block}" ]
  sed -n '/^function _argocd_browser_tls_is_fresh()/,/^}/p' scripts/plugins/argocd.sh > "${BATS_TEST_TMPDIR}/fresh.sh"
  run env HOME="${home_dir}" PATH="${stub_bin}:${PATH}" K3DM_LAUNCHD_DIR="${BATS_TEST_TMPDIR}/no-relay" \
    LAUNCHCTL_LOG="${BATS_TEST_TMPDIR}/launchctl.log" bash -c '
      set -euo pipefail
      [[ "$HOME" == "$1" ]]
      _ACG_STATE_DIR="$2"
      REPO_ROOT="$5"
      _run_command() { shift 3; "$@"; }
      ARGOCD_BROWSER_TLS_DIR="$2/argocd-browser-https-tls"
      ARGOCD_BROWSER_TLS_CERT_FILE="$ARGOCD_BROWSER_TLS_DIR/fullchain.crt"
      ARGOCD_BROWSER_TLS_KEY_FILE="$ARGOCD_BROWSER_TLS_DIR/tls.key"
      ARGOCD_BROWSER_LISTENER_WRAPPER="$2/bin/argocd-browser-https.sh"
      ARGOCD_BROWSER_LISTENER_PLIST="$HOME/Library/LaunchAgents/com.k3d-manager.browser.argocd-https.plist"
      ARGOCD_BROWSER_LISTENER_LOG="$2/logs/argocd-browser-https.log"
      ARGOCD_BROWSER_LISTENER_LAUNCHCTL_LOG="$2/logs/launchctl.log"
      _is_mac() { return 0; }
      _info() { :; }
      _argocd_browser_https_is_ready() { return 0; }
      _argocd_issue_browser_tls_material() {
        openssl req -x509 -newkey rsa:2048 -nodes -keyout "$1/tls.key" -out "$1/fullchain.crt" -days 20 -subj "/CN=fixture.invalid" >/dev/null 2>&1
      }
      _acg_trust_vault_ca() { :; }
      _argocd_write_browser_https_wrapper() { printf "same wrapper\\n" > "$1"; }
      source "$3"
      source "$4"
    ' bash "${home_dir}" "${state_dir}" "${BATS_TEST_TMPDIR}/fresh.sh" "${block}" "${repo_root}"
  [ "$status" -eq 0 ] || { printf '%s\n' "$output"; false; }
  openssl x509 -in "${cert}" -checkend 864000 >/dev/null 2>&1
  [ "$?" -eq 0 ]
  grep -Fq 'bootstrap gui/' "${BATS_TEST_TMPDIR}/launchctl.log"
}

@test "cluster-up leaves a fresh certificate alone when the address answers" {
  local repo_root block home_dir state_dir stub_bin cert
  repo_root="$(cd "${BATS_TEST_DIRNAME}/../../.." && pwd)"
  home_dir="${BATS_TEST_TMPDIR}/home"
  state_dir="${BATS_TEST_TMPDIR}/state"
  stub_bin="${BATS_TEST_TMPDIR}/bin"
  cert="${state_dir}/argocd-browser-https-tls/fullchain.crt"
  block="${BATS_TEST_TMPDIR}/browser-block.sh"
  mkdir -p "${state_dir}/run" "${state_dir}/bin" "${state_dir}/logs" "${state_dir}/argocd-browser-https-tls" "${home_dir}/Library/LaunchAgents" "${stub_bin}"
  openssl req -x509 -newkey rsa:2048 -nodes -keyout "${state_dir}/argocd-browser-https-tls/tls.key" \
    -out "${cert}" -days 20 -subj '/CN=fixture.invalid' >/dev/null 2>&1
  cp "${cert}" "${BATS_TEST_TMPDIR}/fresh-cert.before"
  cat > "${stub_bin}/launchctl" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "${LAUNCHCTL_LOG}"
EOF
  chmod +x "${stub_bin}/launchctl"
  {
    printf '%s\n' 'if _is_mac; then'
    awk '/Step 4c\/12 — Installing ArgoCD browser HTTPS listener/ { capture=1 } capture && index($0, "_cluster_provider") && index($0, "k3s-gcp") { exit } capture { print }' bin/cluster-up
  } > "${block}"
  sed -n '/^function _argocd_browser_tls_is_fresh()/,/^}/p' scripts/plugins/argocd.sh > "${BATS_TEST_TMPDIR}/fresh.sh"
  run env HOME="${home_dir}" PATH="${stub_bin}:${PATH}" K3DM_LAUNCHD_DIR="${BATS_TEST_TMPDIR}/no-relay" \
    LAUNCHCTL_LOG="${BATS_TEST_TMPDIR}/launchctl.log" ISSUER_LOG="${BATS_TEST_TMPDIR}/issuer.log" bash -c '
      set -euo pipefail
      [[ "$HOME" == "$1" ]]
      _ACG_STATE_DIR="$2"
      REPO_ROOT="$3"
      _run_command() { shift 3; "$@"; }
      ARGOCD_BROWSER_TLS_DIR="$2/argocd-browser-https-tls"
      ARGOCD_BROWSER_TLS_CERT_FILE="$ARGOCD_BROWSER_TLS_DIR/fullchain.crt"
      ARGOCD_BROWSER_TLS_KEY_FILE="$ARGOCD_BROWSER_TLS_DIR/tls.key"
      ARGOCD_BROWSER_LISTENER_WRAPPER="$2/bin/argocd-browser-https.sh"
      ARGOCD_BROWSER_LISTENER_PLIST="$HOME/Library/LaunchAgents/com.k3d-manager.browser.argocd-https.plist"
      ARGOCD_BROWSER_LISTENER_LOG="$2/logs/argocd-browser-https.log"
      _is_mac() { return 0; }
      _info() { :; }
      _argocd_browser_https_is_ready() { return 0; }
      _argocd_issue_browser_tls_material() { printf called >> "$ISSUER_LOG"; return 1; }
      _acg_trust_vault_ca() { :; }
      source "$4"
      source "$5"
    ' bash "${home_dir}" "${state_dir}" "${repo_root}" "${BATS_TEST_TMPDIR}/fresh.sh" "${block}"
  [ "$status" -eq 0 ]
  cmp -s "${BATS_TEST_TMPDIR}/fresh-cert.before" "${cert}"
  [ ! -e "${BATS_TEST_TMPDIR}/issuer.log" ]
  [ ! -e "${BATS_TEST_TMPDIR}/launchctl.log" ]
}
