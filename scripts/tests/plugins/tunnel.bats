#!/usr/bin/env bats

bats_require_minimum_version 1.5.0

# Host m4, 2026-12-11: read-only pgrep -f launchd returned PIDs 373 and 396; captured process argv follows.
_tunnel_test_pgrep() {
  local pattern="" arg
  for arg in "$@"; do
    pattern="${arg}"
  done
  if grep -E -- "${pattern}" "${BATS_TEST_TMPDIR}/pgrep.processes" >/dev/null 2>&1; then
    printf '%s\n' 373
    return 0
  fi
  return 1
}

_tunnel_test_record_process() {
  printf '%s\n' "$1" >> "${BATS_TEST_TMPDIR}/pgrep.processes"
}

_tunnel_test_stub_autossh() {
  _tunnel_autossh_path() { printf '%s\n' /usr/local/bin/autossh; }
}

setup() {
  source "${BATS_TEST_DIRNAME}/../test_helpers.bash"
  export SCRIPT_DIR="${BATS_TEST_DIRNAME}/../.."
  export PLUGINS_DIR="${SCRIPT_DIR}/plugins"
  export TUNNEL_SSH_HOST="ubuntu"
  export TUNNEL_LOCAL_PORT="6443"
  export TUNNEL_REMOTE_PORT="6443"
  export TUNNEL_BIND_ADDR="0.0.0.0"
  export TUNNEL_LAUNCHD_LABEL="com.k3d-manager.ssh-tunnel"
  export TUNNEL_PLIST_PATH="${BATS_TEST_TMPDIR}/com.k3d-manager.ssh-tunnel.plist"
  export TUNNEL_VAULT_PLIST_PATH="${BATS_TEST_TMPDIR}/com.k3d-manager.ssh-tunnel-vault.plist"
  export TUNNEL_VAULT_WRAPPER_PATH="${BATS_TEST_TMPDIR}/com.k3d-manager.ssh-tunnel-vault.sh"
  export TUNNEL_FORWARD_WRAPPER_PATH="${BATS_TEST_TMPDIR}/com.k3d-manager.ssh-tunnel.sh"
  launchctl() { printf 'launchctl %s\n' "$*" >> "${BATS_TEST_TMPDIR}/launchctl.log"; }
  pgrep() { _tunnel_test_pgrep "$@"; }
  pkill() { printf 'pkill %s\n' "$*" >> "${BATS_TEST_TMPDIR}/pkill.log"; }
  : > "${BATS_TEST_TMPDIR}/pgrep.processes"
  export -f launchctl pgrep pkill _tunnel_test_pgrep _tunnel_test_record_process
  [[ "${TUNNEL_PLIST_PATH}" == "${BATS_TEST_TMPDIR}"/* ]]
  [[ "${TUNNEL_FORWARD_WRAPPER_PATH}" == "${BATS_TEST_TMPDIR}"/* ]]
  declare -f launchctl >/dev/null
  declare -f pgrep >/dev/null
  declare -f pkill >/dev/null
  source "${PLUGINS_DIR}/tunnel.sh"
  _tunnel_test_stub_autossh
}

@test "default bind is loopback via vars.sh" {
  unset TUNNEL_BIND_ADDR
  source "${PLUGINS_DIR}/tunnel.sh"
  _tunnel_test_stub_autossh
  _tunnel_write_plist
  grep -q -- '-L 127.0.0.1:6443:localhost:6443' "${TUNNEL_FORWARD_WRAPPER_PATH}"
  grep -q -- '/usr/local/bin/autossh' "${TUNNEL_FORWARD_WRAPPER_PATH}"
  run grep -q -- '-L 0.0.0.0:' "${TUNNEL_FORWARD_WRAPPER_PATH}"
  [ "$status" -ne 0 ]
}

@test "default bind is loopback without vars.sh" {
  export SCRIPT_DIR="${BATS_TEST_TMPDIR}/no-vars"
  mkdir -p "${SCRIPT_DIR}"
  unset TUNNEL_BIND_ADDR
  source "${PLUGINS_DIR}/tunnel.sh"
  _tunnel_test_stub_autossh
  _tunnel_write_plist
  grep -q -- '-L 127.0.0.1:6443:localhost:6443' "${TUNNEL_FORWARD_WRAPPER_PATH}"
  grep -q -- '/usr/local/bin/autossh' "${TUNNEL_FORWARD_WRAPPER_PATH}"
  run grep -q -- '-L 0.0.0.0:' "${TUNNEL_FORWARD_WRAPPER_PATH}"
  [ "$status" -ne 0 ]
}

@test "explicit TUNNEL_BIND_ADDR still wins" {
  export TUNNEL_BIND_ADDR="192.168.1.5"
  _tunnel_write_plist
  grep -q -- '-L 192.168.1.5:6443:localhost:6443' "${TUNNEL_FORWARD_WRAPPER_PATH}"
  grep -q -- '/usr/local/bin/autossh' "${TUNNEL_FORWARD_WRAPPER_PATH}"
}

@test "invalid TUNNEL_BIND_ADDR is refused" {
  for invalid_bind in '0.0.0.0;touch x' 'a b' '*'; do
    export TUNNEL_BIND_ADDR="${invalid_bind}"
    run tunnel_start
    [ "$status" -ne 0 ]
    [ ! -e "${TUNNEL_FORWARD_WRAPPER_PATH}" ]
    [ ! -e "${TUNNEL_PLIST_PATH}" ]
    run _tunnel_write_plist
    [ "$status" -ne 0 ]
    [ ! -e "${TUNNEL_FORWARD_WRAPPER_PATH}" ]
    [ ! -e "${TUNNEL_PLIST_PATH}" ]
  done
}

@test "empty TUNNEL_BIND_ADDR falls back to loopback" {
  export TUNNEL_BIND_ADDR=""
  _tunnel_write_plist
  grep -q -- '-L 127.0.0.1:6443:localhost:6443' "${TUNNEL_FORWARD_WRAPPER_PATH}"
  grep -q -- '/usr/local/bin/autossh' "${TUNNEL_FORWARD_WRAPPER_PATH}"
}

@test "tunnel_start moves a running tunnel bound to 0.0.0.0" {
  export TUNNEL_BIND_ADDR=127.0.0.1
  [[ "${TUNNEL_PLIST_PATH}" == "${BATS_TEST_TMPDIR}"/* ]]
  [[ "${TUNNEL_FORWARD_WRAPPER_PATH}" == "${BATS_TEST_TMPDIR}"/* ]]
  _tunnel_test_record_process '/opt/homebrew/bin/autossh -M 0 -o ExitOnForwardFailure=yes -L 0.0.0.0:6443:localhost:6443 -N ubuntu'
  printf '#!/bin/bash\nexec /opt/homebrew/bin/autossh -M 0 -o ExitOnForwardFailure=yes -L 127.0.0.1:6443:localhost:6443 -N "ubuntu"\n' > "${TUNNEL_FORWARD_WRAPPER_PATH}"
  _tunnel_autossh_path() { printf '%s\n' /usr/local/bin/autossh; }
  uname() { printf '%s\n' Darwin; }
  export -f _tunnel_autossh_path uname
  run tunnel_start
  [ "$status" -eq 0 ]
  [[ "$output" != *"already running"* ]]
  grep -q -- '-L 127.0.0.1:6443:localhost:6443' "${TUNNEL_FORWARD_WRAPPER_PATH}"
  grep -q 'launchctl unload' "${BATS_TEST_TMPDIR}/launchctl.log"
  grep -q 'launchctl load' "${BATS_TEST_TMPDIR}/launchctl.log"
  grep -q 'pkill' "${BATS_TEST_TMPDIR}/pkill.log"
}

@test "tunnel_start moves a running tunnel whose wrapper is missing" {
  export TUNNEL_BIND_ADDR=127.0.0.1
  [[ "${TUNNEL_PLIST_PATH}" == "${BATS_TEST_TMPDIR}"/* ]]
  [[ "${TUNNEL_FORWARD_WRAPPER_PATH}" == "${BATS_TEST_TMPDIR}"/* ]]
  _tunnel_test_record_process '/opt/homebrew/bin/autossh -M 0 -o ExitOnForwardFailure=yes -L 0.0.0.0:6443:localhost:6443 -N ubuntu'
  _tunnel_autossh_path() { printf '%s\n' /usr/local/bin/autossh; }
  uname() { printf '%s\n' Darwin; }
  export -f _tunnel_autossh_path uname
  run tunnel_start
  [ "$status" -eq 0 ]
  grep -q -- '-L 127.0.0.1:6443:localhost:6443' "${TUNNEL_FORWARD_WRAPPER_PATH}"
  grep -q 'pkill' "${BATS_TEST_TMPDIR}/pkill.log"
}

@test "tunnel_start stays idempotent on loopback" {
  export TUNNEL_BIND_ADDR=127.0.0.1
  _tunnel_test_record_process '/opt/homebrew/bin/autossh -M 0 -o ExitOnForwardFailure=yes -L 127.0.0.1:6443:localhost:6443 -N ubuntu'
  _tunnel_autossh_path() { printf '%s\n' /usr/local/bin/autossh; }
  _tunnel_vault_launchd_loaded() { return 0; }
  export -f _tunnel_autossh_path _tunnel_vault_launchd_loaded
  run tunnel_start
  [ "$status" -eq 0 ]
  [[ "$output" == *"already running"* ]]
  run grep -q 'load' "${BATS_TEST_TMPDIR}/launchctl.log"
  [ "$status" -ne 0 ]
  run grep -q 'pkill' "${BATS_TEST_TMPDIR}/pkill.log"
  [ "$status" -ne 0 ]
}

@test "sandbox tunnel_start moves a running all-interface tunnel" {
  unset TUNNEL_LOCAL_PORT TUNNEL_LAUNCHD_LABEL TUNNEL_PLIST_PATH
  unset TUNNEL_VAULT_LAUNCHD_LABEL TUNNEL_VAULT_PLIST_PATH TUNNEL_VAULT_WRAPPER_PATH TUNNEL_FORWARD_WRAPPER_PATH
  export HOME="${BATS_TEST_TMPDIR}/sandbox-home" TUNNEL_SCOPE=sandbox
  export TUNNEL_BIND_ADDR=127.0.0.1
  _tunnel_resolve_scope
  [[ "${_TUNNEL_PLIST_PATH}" == "${BATS_TEST_TMPDIR}"/* ]]
  [[ "${_TUNNEL_FORWARD_WRAPPER_PATH}" == "${BATS_TEST_TMPDIR}"/* ]]
  _tunnel_test_record_process '/opt/homebrew/bin/autossh -M 0 -o ExitOnForwardFailure=yes -L 0.0.0.0:16443:localhost:6443 -N ubuntu'
  _tunnel_autossh_path() { printf '%s\n' /usr/local/bin/autossh; }
  uname() { printf '%s\n' Darwin; }
  export -f _tunnel_autossh_path uname
  run tunnel_start
  [ "$status" -eq 0 ]
  grep -q -- '-L 127.0.0.1:16443:localhost:6443' "${_TUNNEL_FORWARD_WRAPPER_PATH}"
  grep -q 'launchctl load' "${BATS_TEST_TMPDIR}/launchctl.log"
  grep -q 'pkill' "${BATS_TEST_TMPDIR}/pkill.log"
}

@test "tunnel_status reports not running when process absent" {
  launchctl() { return 1; }
  export -f launchctl
  run tunnel_status
  [ "$status" -eq 1 ]
  [[ "$output" == *"process: not running"* ]]
}

@test "tunnel_status reports running when process present" {
  _tunnel_test_record_process '/opt/homebrew/bin/autossh -M 0 -o ExitOnForwardFailure=yes -L 0.0.0.0:6443:localhost:6443 -N ubuntu'
  launchctl() { return 0; }
  export -f launchctl
  run tunnel_status
  [ "$status" -eq 0 ]
  [[ "$output" == *"process: running"* ]]
}

@test "tunnel_start fails when autossh not installed" {
  _tunnel_autossh_path() { echo ""; }
  export -f _tunnel_autossh_path
  run tunnel_start
  [ "$status" -eq 1 ]
  [[ "$output" == *"autossh not found"* ]]
}

@test "bare tunnel_start refuses unscoped default host without writing agents" {
  unset TUNNEL_SSH_HOST
  TUNNEL_SSH_HOST=ubuntu
  _TUNNEL_SSH_HOST_EXPLICIT=""
  _tunnel_autossh_path() { echo "/usr/local/bin/autossh"; }
  export -f _tunnel_autossh_path
  run tunnel_start
  [ "$status" -eq 1 ]
  [[ "$output" == *"make refresh CLUSTER_PROVIDER=k3s-hostinger"* ]]
  [ ! -e "${TUNNEL_PLIST_PATH}" ]
  [ ! -e "${TUNNEL_VAULT_PLIST_PATH}" ]
}

@test "unscoped tunnel_start refuses changing existing host unless forced" {
  _tunnel_autossh_path() { echo "/usr/local/bin/autossh"; }
  _tunnel_is_running() { return 1; }
  launchctl() { :; }
  printf '#!/bin/bash\nexec /usr/bin/autossh -N "ubuntu@hostinger.example"\n' > "${TUNNEL_FORWARD_WRAPPER_PATH}"
  export -f _tunnel_autossh_path _tunnel_is_running launchctl
  run tunnel_start
  [ "$status" -eq 1 ]
  [[ "$output" == *"ubuntu@hostinger.example"* && "$output" == *"ubuntu"* ]]
  export TUNNEL_FORCE_HOST=1
  run tunnel_start
  [ "$status" -eq 0 ]
  grep -q -- '-N "ubuntu"' "${TUNNEL_FORWARD_WRAPPER_PATH}"
}

@test "sandbox tunnel_start keeps ubuntu as its default host" {
  unset TUNNEL_SSH_HOST
  TUNNEL_SSH_HOST=ubuntu
  _TUNNEL_SSH_HOST_EXPLICIT=""
  export TUNNEL_SCOPE=sandbox
  _tunnel_autossh_path() { echo "/usr/local/bin/autossh"; }
  _tunnel_is_running() { return 1; }
  launchctl() { :; }
  export -f _tunnel_autossh_path _tunnel_is_running launchctl
  run tunnel_start
  [ "$status" -eq 0 ]
  grep -q -- '-N "ubuntu"' "${TUNNEL_FORWARD_WRAPPER_PATH}"
}

@test "unscoped tunnel_start with an explicit matching host succeeds" {
  export TUNNEL_SSH_HOST="ubuntu@hostinger.example"
  printf '#!/bin/bash\nexec /usr/bin/autossh -N "ubuntu@hostinger.example"\n' > "${TUNNEL_FORWARD_WRAPPER_PATH}"
  printf '#!/bin/bash\nexec /usr/bin/ssh -N -R 8200:127.0.0.1:18200 "ubuntu@hostinger.example"\n' > "${TUNNEL_VAULT_WRAPPER_PATH}"
  _tunnel_autossh_path() { echo "/usr/local/bin/autossh"; }
  _tunnel_is_running() { return 1; }
  _tunnel_vault_launchd_loaded() { return 1; }
  launchctl() { :; }
  export -f _tunnel_autossh_path _tunnel_is_running _tunnel_vault_launchd_loaded launchctl
  run tunnel_start
  [ "$status" -eq 0 ]
  grep -q -- '-N "ubuntu@hostinger.example"' "${TUNNEL_FORWARD_WRAPPER_PATH}"
}

@test "Hostinger reconcile forces existing unscoped ubuntu wrappers to Hostinger" {
  export HOME="${BATS_TEST_TMPDIR}/hostinger-home"
  export TUNNEL_PLIST_PATH="${HOME}/Library/LaunchAgents/com.k3d-manager.ssh-tunnel.plist"
  export TUNNEL_VAULT_PLIST_PATH="${HOME}/Library/LaunchAgents/com.k3d-manager.ssh-tunnel-vault.plist"
  export TUNNEL_FORWARD_WRAPPER_PATH="${HOME}/Library/LaunchAgents/com.k3d-manager.ssh-tunnel.sh"
  export TUNNEL_VAULT_WRAPPER_PATH="${HOME}/Library/LaunchAgents/com.k3d-manager.ssh-tunnel-vault.sh"
  mkdir -p "${HOME}/Library/LaunchAgents"
  printf '#!/bin/bash\nexec /usr/bin/autossh -N "ubuntu"\n' > "${TUNNEL_FORWARD_WRAPPER_PATH}"
  printf '#!/bin/bash\nexec /usr/bin/ssh -N -R 8200:127.0.0.1:18200 "ubuntu"\n' > "${TUNNEL_VAULT_WRAPPER_PATH}"
  export REPO_ROOT="$(cd "${BATS_TEST_DIRNAME}/../../.." && pwd)"
  source "${REPO_ROOT}/scripts/lib/provider.sh"
  source "${REPO_ROOT}/scripts/lib/providers/k3s-hostinger.sh"
  export HOSTINGER_HOST="hostinger.example"
  export HUB_VAULT_USE_BRIDGE=1
  TUNNEL_SSH_HOST=""
  _hostinger_require_host() { printf '%s\n' "${HOSTINGER_HOST}"; }
  kubectl() { return 0; }
  nc() { return 0; }
  launchctl() { printf 'launchctl %s\n' "$*" >> "${BATS_TEST_TMPDIR}/launchctl.log"; }
  ssh() { printf 'ssh %s\n' "$*" >> "${BATS_TEST_TMPDIR}/ssh.log"; }
  uname() { printf 'Darwin\n'; }
  _tunnel_autossh_path() { printf '%s\n' "/usr/bin/autossh"; }
  _tunnel_is_running() { return 1; }
  _tunnel_launchd_loaded() { return 0; }
  _tunnel_vault_launchd_loaded() { return 0; }
  _tunnel_vault_is_running() { return 1; }
  _dry_guard() { shift; "$@"; }
  _info() { :; }
  _setup_vault_bridge() { :; }
  shopping_cart_create_vault_bridge() { :; }
  shopping_cart_apply_vault_token_and_cluster_secret_store() { :; }
  vault_seed_hub_into_context() { :; }
  shopping_cart_force_vault_secret_reconcile() { :; }
  shopping_cart_provision_ghcr_pull_secret() { :; }
  export -f _hostinger_require_host kubectl launchctl ssh uname _tunnel_autossh_path _tunnel_is_running
  run _hostinger_reconcile_vault_cluster_store
  [ "$status" -eq 0 ]
  grep -q -- '-N "ubuntu@hostinger.example"' "${TUNNEL_FORWARD_WRAPPER_PATH}"
  grep -q -- '"ubuntu@hostinger.example"' "${TUNNEL_VAULT_WRAPPER_PATH}"
  [ ! -s "${BATS_TEST_TMPDIR}/ssh.log" ]
}

@test "Hostinger Vault reconcile waits for API tunnel before bridge setup" {
  REPO_ROOT="$(cd "${BATS_TEST_DIRNAME}/../../.." && pwd)"
  source "${REPO_ROOT}/scripts/lib/provider.sh"
  source "${REPO_ROOT}/scripts/lib/providers/k3s-hostinger.sh"
  export HOSTINGER_HOST=srv.example HUB_VAULT_USE_BRIDGE=1 HOSTINGER_TUNNEL_WAIT_SECONDS=2
  _hostinger_require_host() { printf '%s\n' srv.example; }
  kubectl() { return 0; }
  tunnel_start() { :; }
  nc() { return 1; }
  _dry_guard() { shift; "$@"; }
  _info() { :; }
  _setup_vault_bridge() { printf 'ssh-bridge\n' >> "$BATS_TEST_TMPDIR/bridge.log"; }
  shopping_cart_create_vault_bridge() { :; }
  shopping_cart_apply_vault_token_and_cluster_secret_store() { :; }
  vault_seed_hub_into_context() { :; }
  shopping_cart_force_vault_secret_reconcile() { :; }
  shopping_cart_provision_ghcr_pull_secret() { :; }
  run _hostinger_reconcile_vault_cluster_store
  [ "$status" -ne 0 ]
  [[ "$output" == *6443* ]] || false
  [ ! -s "$BATS_TEST_TMPDIR/bridge.log" ]
}

@test "tunnel_start is idempotent when already running" {
  export TUNNEL_BIND_ADDR=127.0.0.1
  _tunnel_test_record_process '/opt/homebrew/bin/autossh -M 0 -o ExitOnForwardFailure=yes -L 127.0.0.1:6443:localhost:6443 -N ubuntu'
  _tunnel_autossh_path() { echo "/usr/local/bin/autossh"; }
  _tunnel_vault_launchd_loaded() { return 0; }
  export -f _tunnel_autossh_path _tunnel_vault_launchd_loaded
  run tunnel_start
  [ "$status" -eq 0 ]
  [[ "$output" == *"already running"* ]]
}

@test "tunnel_stop is idempotent when not running" {
  _tunnel_launchd_loaded() { return 1; }
  _tunnel_is_running() { return 1; }
  _tunnel_vault_launchd_loaded() { return 1; }
  _tunnel_vault_is_running() { return 1; }
  export -f _tunnel_launchd_loaded _tunnel_is_running _tunnel_vault_launchd_loaded _tunnel_vault_is_running
  run tunnel_stop
  [ "$status" -eq 0 ]
  [[ "$output" == *"stopped"* ]]
}

@test "tunnel_start writes plist and calls launchctl load" {
  _tunnel_autossh_path() { echo "/usr/local/bin/autossh"; }
  _tunnel_is_running() { return 1; }
  uname() { echo "Darwin"; }
  launchctl() { echo "launchctl $*" >> "${BATS_TEST_TMPDIR}/launchctl.log"; }
  export -f _tunnel_autossh_path _tunnel_is_running uname launchctl
  run tunnel_start
  [ "$status" -eq 0 ]
  [[ -f "${TUNNEL_PLIST_PATH}" ]]
  grep -q "0.0.0.0:6443:localhost:6443" "${TUNNEL_FORWARD_WRAPPER_PATH}"
  grep -q "load" "${BATS_TEST_TMPDIR}/launchctl.log"
}

@test "main tunnel plist contains only the API forward" {
  _tunnel_autossh_path() { echo "/usr/local/bin/autossh"; }
  export -f _tunnel_autossh_path
  _tunnel_write_plist
  grep -q -- '-L 0.0.0.0:6443:localhost:6443' "${TUNNEL_FORWARD_WRAPPER_PATH}"
  run grep -q '-R' "${TUNNEL_FORWARD_WRAPPER_PATH}"
  [ "$status" -ne 0 ]
}

@test "vault agent clears stale 8200 and owns the reverse forward" {
  _tunnel_write_vault_agent
  grep -q 'fuser -k -n tcp 8200' "${TUNNEL_VAULT_WRAPPER_PATH}"
  grep -q 'sudo fuser -k -n tcp 8200' "${TUNNEL_VAULT_WRAPPER_PATH}"
  run bash -n "${TUNNEL_VAULT_WRAPPER_PATH}"
  [ "$status" -eq 0 ]
  grep -q 'ExitOnForwardFailure=yes' "${TUNNEL_VAULT_WRAPPER_PATH}"
  grep -q -- '-R 8200:127.0.0.1:18200' "${TUNNEL_VAULT_WRAPPER_PATH}"
  grep -q 'KeepAlive' "${TUNNEL_VAULT_PLIST_PATH}"
  grep -q "${TUNNEL_VAULT_WRAPPER_PATH}" "${TUNNEL_VAULT_PLIST_PATH}"
}

@test "tunnel_start migrates a running main plist that still has the reverse forward" {
  _tunnel_autossh_path() { echo "/usr/local/bin/autossh"; }
  _tunnel_is_running() { return 0; }
  _tunnel_vault_launchd_loaded() { return 0; }
  uname() { echo "Darwin"; }
  launchctl() { echo "launchctl $*" >> "${BATS_TEST_TMPDIR}/launchctl.log"; }
  printf '<string>-R</string>\n' > "${TUNNEL_PLIST_PATH}"
  export -f _tunnel_autossh_path _tunnel_is_running _tunnel_vault_launchd_loaded uname launchctl
  run tunnel_start
  [ "$status" -eq 0 ]
  [[ "$output" != *"already running"* ]]
  grep -q "load -w ${TUNNEL_PLIST_PATH}" "${BATS_TEST_TMPDIR}/launchctl.log"
  grep -q "load -w ${TUNNEL_VAULT_PLIST_PATH}" "${BATS_TEST_TMPDIR}/launchctl.log"
}

@test "tunnel_stop unloads the vault agent when loaded" {
  _tunnel_launchd_loaded() { return 1; }
  _tunnel_is_running() { return 1; }
  _tunnel_vault_launchd_loaded() { return 0; }
  _tunnel_vault_is_running() { return 1; }
  launchctl() { echo "launchctl $*" >> "${BATS_TEST_TMPDIR}/launchctl.log"; }
  export -f _tunnel_launchd_loaded _tunnel_is_running _tunnel_vault_launchd_loaded _tunnel_vault_is_running launchctl
  run tunnel_stop
  [ "$status" -eq 0 ]
  grep -q "unload -w ${TUNNEL_VAULT_PLIST_PATH}" "${BATS_TEST_TMPDIR}/launchctl.log"
}

@test "tunnel.sh does not disguise sudo" {
  run grep -F 'su""do' "${PLUGINS_DIR}/tunnel.sh"
  [ "$status" -ne 0 ]
}

@test "exact destination matching excludes Hostinger and accepts sandbox" {
  _tunnel_test_record_process '/opt/homebrew/bin/autossh -M 0 -o ExitOnForwardFailure=yes -L 0.0.0.0:6443:localhost:6443 -N ubuntu@srv1754834.hstgr.cloud'
  run _tunnel_is_running
  [ "$status" -ne 0 ]

  : > "${BATS_TEST_TMPDIR}/pgrep.processes"
  _tunnel_test_record_process '/opt/homebrew/bin/autossh -M 0 -o ExitOnForwardFailure=yes -L 0.0.0.0:16443:localhost:6443 -N ubuntu'
  run _tunnel_is_running
  [ "$status" -eq 0 ]
}

@test "sandbox tunnel_start uses sandbox agents and does not accept Hostinger autossh" {
  unset TUNNEL_LOCAL_PORT TUNNEL_LAUNCHD_LABEL TUNNEL_PLIST_PATH
  unset TUNNEL_VAULT_LAUNCHD_LABEL TUNNEL_VAULT_PLIST_PATH TUNNEL_VAULT_WRAPPER_PATH TUNNEL_FORWARD_WRAPPER_PATH
  export HOME="${BATS_TEST_TMPDIR}/sandbox-home"
  _tunnel_test_record_process '/opt/homebrew/bin/autossh -M 0 -o ExitOnForwardFailure=yes -L 0.0.0.0:6443:localhost:6443 -N ubuntu@srv1754834.hstgr.cloud'
  launchctl() { return 0; }
  _tunnel_autossh_path() { echo "/usr/local/bin/autossh"; }
  uname() { echo Darwin; }
  export -f launchctl _tunnel_autossh_path uname
  export TUNNEL_SCOPE=sandbox
  run tunnel_start
  [ "$status" -eq 0 ]
  [[ "$output" != *"already running"* ]]
  grep -q '0.0.0.0:16443:localhost:6443' "${HOME}/Library/LaunchAgents/com.k3d-manager.sandbox.ssh-tunnel.sh"
  grep -q -- '-R 8200:127.0.0.1:18200' "${HOME}/Library/LaunchAgents/com.k3d-manager.sandbox.ssh-tunnel-vault.sh"
  [ ! -e "${HOME}/Library/LaunchAgents/com.k3d-manager.ssh-tunnel.plist" ]
  [ ! -e "${HOME}/Library/LaunchAgents/com.k3d-manager.ssh-tunnel-vault.plist" ]
}

@test "tunnel scope resolves fresh values on every call" {
  TUNNEL_SCOPE=sandbox _tunnel_resolve_scope
  TUNNEL_SCOPE= _tunnel_resolve_scope
  [ "${_TUNNEL_LAUNCHD_LABEL}" = "com.k3d-manager.ssh-tunnel" ]
  [ "${_TUNNEL_LOCAL_PORT}" = "6443" ]
}

@test "sandbox tunnel_stop uses destination-bounded kill patterns" {
  _tunnel_launchd_loaded() { return 1; }
  _tunnel_is_running() { return 0; }
  _tunnel_vault_launchd_loaded() { return 1; }
  _tunnel_vault_is_running() { return 0; }
  pkill() { printf '%s\n' "$*" >> "${BATS_TEST_TMPDIR}/pkill-patterns.log"; }
  export -f _tunnel_launchd_loaded _tunnel_is_running _tunnel_vault_launchd_loaded _tunnel_vault_is_running pkill
  export TUNNEL_SCOPE=sandbox
  run tunnel_stop
  [ "$status" -eq 0 ]
  grep -Fq -- 'autossh .* -N ubuntu$' "${BATS_TEST_TMPDIR}/pkill-patterns.log"
  grep -Fq -- 'ssh -N .*-R 8200:127\.0\.0\.1:18200 ubuntu$' "${BATS_TEST_TMPDIR}/pkill-patterns.log"
}


@test "generated tunnel wrappers timestamp stderr and bound SSH connection time" {
  _tunnel_autossh_path() { echo "/usr/local/bin/autossh"; }
  export -f _tunnel_autossh_path
  _tunnel_write_plist
  _tunnel_write_vault_agent
  grep -Eq "date -u.*%Y-%m-%dT%H:%M:%SZ" "${TUNNEL_FORWARD_WRAPPER_PATH}"
  grep -q 'ConnectTimeout=10' "${TUNNEL_FORWARD_WRAPPER_PATH}"
  grep -q 'ServerAliveInterval=30' "${TUNNEL_FORWARD_WRAPPER_PATH}"
  grep -q 'ServerAliveCountMax=3' "${TUNNEL_FORWARD_WRAPPER_PATH}"
  grep -q 'ExitOnForwardFailure=yes' "${TUNNEL_FORWARD_WRAPPER_PATH}"
  grep -q 'ConnectTimeout=10' "${TUNNEL_VAULT_WRAPPER_PATH}"
  grep -q 'ServerAliveInterval=30' "${TUNNEL_VAULT_WRAPPER_PATH}"
  grep -q 'ServerAliveCountMax=3' "${TUNNEL_VAULT_WRAPPER_PATH}"
  grep -q 'ExitOnForwardFailure=yes' "${TUNNEL_VAULT_WRAPPER_PATH}"
  grep -Eq "date -u.*%Y-%m-%dT%H:%M:%SZ" "${TUNNEL_VAULT_WRAPPER_PATH}"
  grep -q "${TUNNEL_FORWARD_WRAPPER_PATH}" "${TUNNEL_PLIST_PATH}"
}

@test "tunnel log rotation replaces old backup only above five megabytes" {
  _tunnel_resolve_scope() { :; }
  _TUNNEL_LOG_BASE="${BATS_TEST_TMPDIR}/test-tunnel"
  printf small > "${_TUNNEL_LOG_BASE}.err"
  _tunnel_rotate_logs
  [ -f "${_TUNNEL_LOG_BASE}.err" ]
  [ ! -e "${_TUNNEL_LOG_BASE}.err.1" ]
  dd if=/dev/zero of="${_TUNNEL_LOG_BASE}.err" bs=1048576 count=6 2>/dev/null
  printf old > "${_TUNNEL_LOG_BASE}.err.1"
  _tunnel_rotate_logs
  [ ! -e "${_TUNNEL_LOG_BASE}.err" ]
  [ "$(wc -c < "${_TUNNEL_LOG_BASE}.err.1" | tr -d ' ')" -eq 6291456 ]
}

@test "cluster-down preserves Hostinger tunnel logs" {
  run grep -F '/tmp/k3d-manager-tunnel.' "${BATS_TEST_DIRNAME}/../../../bin/cluster-down"
  [ "$status" -ne 0 ]
}
