#!/usr/bin/env bats
# shellcheck shell=bash

@test "deploy_app_cluster prints help with --help" {
  run bash -c 'SCRIPT_DIR="$(pwd)/scripts"; source scripts/lib/system.sh; source scripts/lib/core.sh; source scripts/plugins/shopping_cart.sh; deploy_app_cluster --help'
  [ "$status" -eq 0 ]
  [[ "$output" == *"k3sup"* ]]
}

@test "deploy_app_cluster requires --confirm" {
  run bash -c 'SCRIPT_DIR="$(pwd)/scripts"; source scripts/lib/system.sh; source scripts/lib/core.sh; source scripts/plugins/shopping_cart.sh; deploy_app_cluster'
  [ "$status" -ne 0 ]
  [[ "$output" == *"--confirm"* ]]
}

@test "deploy_app_cluster fails if k3sup not found" {
  run bash -c 'SCRIPT_DIR="$(pwd)/scripts"; PATH=/dev/null; source scripts/lib/system.sh; source scripts/lib/core.sh; source scripts/plugins/shopping_cart.sh; deploy_app_cluster --confirm'
  [ "$status" -ne 0 ]
  [[ "$output" == *"k3sup not found"* ]]
}

@test "local k3s kubeconfig keeps loopback endpoint for tunneled TLS" {
  run grep -nF "sed -e 's|https://localhost:|https://127.0.0.1:|g'" scripts/plugins/shopping_cart.sh
  [ "$status" -eq 0 ]
  run grep -nF 's|127.0.0.1|${external_ip}|g' scripts/plugins/shopping_cart.sh
  [ "$status" -ne 0 ]
}

@test "local k3s kubeconfig uses the sandbox tunnel port" {
  run grep -nF 's|https://127.0.0.1:6443|https://127.0.0.1:${_tunnel_port}|g' scripts/plugins/shopping_cart.sh
  [ "$status" -eq 0 ]
  run grep -nF 'TUNNEL_SANDBOX_LOCAL_PORT must be numeric' scripts/plugins/shopping_cart.sh
  [ "$status" -eq 0 ]
}

@test "keeps default when a context still references it" {
  run bash -c '
    SCRIPT_DIR="$(pwd)/scripts"
    source scripts/lib/system.sh
    source scripts/lib/core.sh
    source scripts/plugins/shopping_cart.sh
    calls="${BATS_TEST_TMPDIR}/prune-keep-calls"
    : > "$calls"
    kubectl() {
      if [[ "$1 $2 $3" == "config view -o" ]]; then
        printf "%s\\n" default
      else
        printf "%s\\n" "$*" >> "$calls"
      fi
    }
    _shopping_cart_prune_orphan_default_entries
    cat "$calls"
    rm -f "$calls"
  '
  [ "$status" -eq 0 ]
  [[ "$output" == *"Keeping kubeconfig cluster 'default'"* ]]
  [[ "$output" != *"delete-cluster default"* ]]
  [[ "$output" != *"delete-user default"* ]]
}

@test "prunes default when nothing references it" {
  run bash -c '
    SCRIPT_DIR="$(pwd)/scripts"
    source scripts/lib/system.sh
    source scripts/lib/core.sh
    source scripts/plugins/shopping_cart.sh
    calls="${BATS_TEST_TMPDIR}/prune-delete-calls"
    : > "$calls"
    kubectl() {
      if [[ "$1 $2 $3" == "config view -o" ]]; then
        printf "%s\\n" ubuntu-hostinger
      else
        printf "%s\\n" "$*" >> "$calls"
      fi
    }
    _shopping_cart_prune_orphan_default_entries
    cat "$calls"
    rm -f "$calls"
  '
  [ "$status" -eq 0 ]
  [[ "$output" == *"delete-cluster default"* ]]
  [[ "$output" == *"delete-user default"* ]]
}

@test "add_ubuntu_k3s_cluster does not unconditionally delete default kubeconfig entries" {
  run grep -nE '^  kubectl config delete-(cluster|user) default' scripts/plugins/shopping_cart.sh
  [ "$status" -ne 0 ]
  run grep -nF '_shopping_cart_prune_orphan_default_entries' scripts/plugins/shopping_cart.sh
  [ "$status" -eq 0 ]
}

@test "register_shopping_cart_apps fails if argocd dir missing" {
  local repo_root
  repo_root="$(cd "${BATS_TEST_DIRNAME}/../../.." >/dev/null 2>&1 && pwd)"
  if [[ -d "${repo_root}/../shopping-carts/shopping-cart-infra/argocd/applications" ]]; then
    skip "shopping-cart-infra repo detected alongside k3d-manager"
  fi
  run bash -c 'SCRIPT_DIR="$(pwd)/scripts"; source scripts/lib/system.sh; source scripts/lib/core.sh; source scripts/plugins/shopping_cart.sh; register_shopping_cart_apps'
  [ "$status" -ne 0 ]
}

@test "_ensure_k3sup returns 0 when k3sup is already installed" {
  run bash -c '
    SCRIPT_DIR="$(pwd)/scripts"
    source scripts/lib/system.sh
    source scripts/lib/core.sh
    source scripts/plugins/shopping_cart.sh
    k3sup() { return 0; }
    _command_exist() { [[ "$1" == "k3sup" ]]; }
    _ensure_k3sup
  '
  [ "$status" -eq 0 ]
}

@test "_ensure_k3sup errors when k3sup absent and no installer available" {
  run bash -c 'SCRIPT_DIR="$(pwd)/scripts"; PATH=/dev/null; source scripts/lib/system.sh; source scripts/lib/core.sh; source scripts/plugins/shopping_cart.sh; _ensure_k3sup'
  [ "$status" -ne 0 ]
  [[ "$output" == *"k3sup not found"* ]]
}

@test "shopping_cart bootstrap helpers exist" {
  run bash -c '
    SCRIPT_DIR="$(pwd)/scripts"
    source scripts/lib/system.sh
    source scripts/lib/core.sh
    source scripts/plugins/shopping_cart.sh
    declare -F shopping_cart_prepare_infra_bootstrap >/dev/null
    declare -F shopping_cart_prepare_cluster_secrets_and_seed >/dev/null
    declare -F shopping_cart_sync_vault_backed_secrets >/dev/null
    declare -F shopping_cart_reconcile_order_service >/dev/null
    declare -F shopping_cart_reconcile_product_catalog >/dev/null
  '
  [ "$status" -eq 0 ]
}

@test "_shopping_cart_resolve_app_context follows the active provider context" {
  run bash -c '
    SCRIPT_DIR="$(pwd)/scripts"
    source scripts/lib/system.sh
    source scripts/lib/core.sh
    source scripts/lib/provider.sh
    source scripts/plugins/shopping_cart.sh
    _acg_resolve_provider() { printf "%s\n" "k3s-hostinger"; }
    _shopping_cart_resolve_app_context
  '
  [ "$status" -eq 0 ]
  [ "$output" = "ubuntu-hostinger" ]
}

@test "_shopping_cart_vault_externalsecrets includes the GHCR pull secret" {
  run bash -c '
    SCRIPT_DIR="$(pwd)/scripts"
    source scripts/lib/system.sh
    source scripts/lib/core.sh
    source scripts/plugins/shopping_cart.sh
    _shopping_cart_vault_externalsecrets
  '
  [ "$status" -eq 0 ]
  [[ "$output" == *"shopping-cart-apps/ghcr-pull-secret"* ]]
}

@test "_ensure_k3sup returns 0 after successful brew install" {
  run bash -c '
    SCRIPT_DIR="$(pwd)/scripts"
    source scripts/lib/system.sh; source scripts/lib/core.sh; source scripts/plugins/shopping_cart.sh
    _state="${BATS_TEST_TMPDIR}/bootstrap-state"
    : > "$_state"
    _command_exist() {
      case "$1" in
        k3sup) [[ -s "$_state" ]] ;;
        brew)  return 0 ;;
        *)     return 1 ;;
      esac
    }
    _run_command() { [[ "$*" == *"brew"* ]] && echo 1 > "$_state"; return 0; }
    _ensure_k3sup; rc=$?; rm -f "$_state"; exit $rc
  '
  [ "$status" -eq 0 ]
}

@test "_ensure_k3sup returns 0 after successful curl install on debian" {
  run bash -c '
    SCRIPT_DIR="$(pwd)/scripts"
    source scripts/lib/system.sh; source scripts/lib/core.sh; source scripts/plugins/shopping_cart.sh
    _state="${BATS_TEST_TMPDIR}/ensure-state"
    : > "$_state"
    _command_exist() {
      case "$1" in
        k3sup) [[ -s "$_state" ]] ;;
        brew)  return 1 ;;
        curl)  return 0 ;;
        *)     return 1 ;;
      esac
    }
    _is_debian_family() { return 0; }
    curl() { return 0; }
    _run_command() { [[ "$*" == *"sh "* ]] && echo 1 > "$_state"; return 0; }
    _ensure_k3sup; rc=$?; rm -f "$_state"; exit $rc
  '
  [ "$status" -eq 0 ]
}

@test "SSH readiness fails after the configured budget with offline stubs" {
  run bash -c '
    stub_dir="${BATS_TEST_TMPDIR}/ssh-timeout-stubs"
    mkdir -p "$stub_dir"
    printf "#!/bin/sh\nn=0\n[ -f \"\${SSH_STUB_COUNT}\" ] && n=\$(cat \"\${SSH_STUB_COUNT}\")\nn=\$((n + 1))\necho \"\$n\" > \"\${SSH_STUB_COUNT}\"\nexit 1\n" > "$stub_dir/ssh"
    printf "#!/bin/sh\nexit 0\n" > "$stub_dir/sleep"
    chmod +x "$stub_dir/ssh" "$stub_dir/sleep"
    SSH_STUB_COUNT="${BATS_TEST_TMPDIR}/ssh-count" PATH="$stub_dir:/usr/bin:/bin" SCRIPT_DIR="$(pwd)/scripts" K3DM_SSH_READY_TIMEOUT=30 \
      bash -c '\''
        source scripts/lib/system.sh
        source scripts/lib/core.sh
        source scripts/plugins/shopping_cart.sh
        _err() { printf "%s\n" "$*"; return 1; }
        _fake_elapsed=0
        _ubuntu_k3s_elapsed_seconds() { printf "%s" "$_fake_elapsed"; }
        _ubuntu_k3s_wait_sleep() { _fake_elapsed=$((_fake_elapsed + $1)); }
        _ubuntu_k3s_wait_ssh_ready node ubuntu key
      '\''
  '
  [ "$status" -ne 0 ]
  [[ "$output" == *"SSH readiness failed"* && "$output" == *"other SSH failure"* ]]
  [ "$(cat "${BATS_TEST_TMPDIR}/ssh-count")" -eq 3 ]
}

@test "SSH readiness succeeds when the second probe answers" {
  run bash -c '
    stub_dir="${BATS_TEST_TMPDIR}/ssh-ready-stubs"
    mkdir -p "$stub_dir"
    printf "#!/bin/sh\ncount_file=\"\${SSH_STUB_COUNT}\"\nn=0\n[ -f \"\$count_file\" ] && n=\$(cat \"\$count_file\")\nn=\$((n + 1))\necho \"\$n\" > \"\$count_file\"\n[ \"\$n\" -ge 2 ]\n" > "$stub_dir/ssh"
    printf "#!/bin/sh\nexit 0\n" > "$stub_dir/sleep"
    chmod +x "$stub_dir/ssh" "$stub_dir/sleep"
    SSH_STUB_COUNT="${BATS_TEST_TMPDIR}/ssh-count" PATH="$stub_dir:/usr/bin:/bin" SCRIPT_DIR="$(pwd)/scripts" \
      bash -c '\''
        source scripts/lib/system.sh
        source scripts/lib/core.sh
        source scripts/plugins/shopping_cart.sh
        _ubuntu_k3s_wait_ssh_ready node ubuntu key
      '\''
  '
  [ "$status" -eq 0 ]
}

@test "SSH readiness classifies common failures and redacts diagnostics and key paths" {
  run bash -c '
    elapsed_file="${BATS_TEST_TMPDIR}/ssh-classification-elapsed"
    SSH_ELAPSED_FILE="${elapsed_file}" SCRIPT_DIR="$(pwd)/scripts" K3DM_SSH_READY_TIMEOUT=1 bash -c '\''
      source scripts/lib/system.sh
      source scripts/lib/core.sh
      source scripts/plugins/shopping_cart.sh
      _err() { printf "%s\\n" "$*"; return 1; }
      _ubuntu_k3s_elapsed_seconds() { cat "${SSH_ELAPSED_FILE}"; }
      ssh() { printf "%s\\n" "${SSH_FAILURE_TEXT} arbitrary diagnostic-token /private/keys/task.pem" >&2; printf 1 > "${SSH_ELAPSED_FILE}"; return 255; }
      assert_failure() {
        SSH_FAILURE_TEXT="$2"
        printf 0 > "${SSH_ELAPSED_FILE}"
        message=$( _ubuntu_k3s_wait_ssh_ready node ubuntu "/private/keys/task.pem" 2>&1 ) || true
        [[ "${message}" == *"$1"* ]] || { printf "missing classification: %s\\n" "${message}"; return 1; }
        [[ "${message}" != *"arbitrary diagnostic-token"* && "${message}" != *"/private/keys/task.pem"* ]]
      }
      assert_failure "connection refused" "ssh: connect to host node port 22: Connection refused" &&
      assert_failure "connection timed out" "banner exchange: Connection to node port 22: Connection timed out" &&
      assert_failure "authentication rejected" "Permission denied (publickey)" &&
      assert_failure "hostname resolution failed" "ssh: Could not resolve hostname node: Name or service not known"
    '\''
  '
  [ "$status" -eq 0 ]
}

@test "SSH readiness stops immediately when the target hostname cannot resolve" {
  probe_count="${BATS_TEST_TMPDIR}/ssh-probes"
  : > "$probe_count"
  run bash -c '
    SSH_PROBE_COUNT="'"$probe_count"'" SCRIPT_DIR="$(pwd)/scripts" K3DM_SSH_READY_TIMEOUT=180 bash -c '\''
      source scripts/lib/system.sh
      source scripts/lib/core.sh
      source scripts/plugins/shopping_cart.sh
      _err() { printf "%s\\n" "$*"; return 1; }
      ssh() { printf "probe\\n" >> "$SSH_PROBE_COUNT"; printf "ssh: Could not resolve hostname ubuntu: Name or service not known\\n" >&2; return 255; }
      _ubuntu_k3s_wait_ssh_ready ubuntu ubuntu key
    '\''
  '
  [ "$status" -ne 0 ]
  [ "$(wc -l < "$probe_count" | tr -d " ")" -eq 1 ]
  [[ "$output" =~ after\ [01]s\ \(budget\ 180s\):\ hostname\ resolution\ failed ]]
}

@test "SSH readiness deadline includes probe time and caps the final wait" {
  run bash -c '
    timeout_log="${BATS_TEST_TMPDIR}/ssh-connect-timeouts"
    timeout_clock="${BATS_TEST_TMPDIR}/ssh-timeout-clock"
    SSH_TIMEOUT_LOG="${timeout_log}" SSH_TIMEOUT_CLOCK="${timeout_clock}" SCRIPT_DIR="$(pwd)/scripts" K3DM_SSH_READY_TIMEOUT=45 bash -c '\''
      source scripts/lib/system.sh
      source scripts/lib/core.sh
      source scripts/plugins/shopping_cart.sh
      printf 0 > "${SSH_TIMEOUT_CLOCK}"
      _err() { printf "%s\\n" "$*"; return 1; }
      _ubuntu_k3s_elapsed_seconds() { cat "${SSH_TIMEOUT_CLOCK}"; }
      _ubuntu_k3s_wait_sleep() { current=$(cat "${SSH_TIMEOUT_CLOCK}"); printf "%s" "$((current + $1))" > "${SSH_TIMEOUT_CLOCK}"; }
      ssh() {
        for arg in "$@"; do
          case "${arg}" in ConnectTimeout=*) printf "%s\\n" "${arg#*=}" >> "${SSH_TIMEOUT_LOG}" ;; esac
        done
        current=$(cat "${SSH_TIMEOUT_CLOCK}")
        printf "%s" "$((current + 17))" > "${SSH_TIMEOUT_CLOCK}"
        printf "Connection timed out\\n" >&2
        return 255
      }
      _ubuntu_k3s_wait_ssh_ready node ubuntu "/private/keys/task.pem"
    '\''
  '
  [ "$status" -ne 0 ]
  [[ "$output" == *"after 45s (budget 45s): connection timed out"* ]]
  [ "$(sed -n '1p' "${BATS_TEST_TMPDIR}/ssh-connect-timeouts")" = 45 ]
  [ "$(sed -n '2p' "${BATS_TEST_TMPDIR}/ssh-connect-timeouts")" = 18 ]
  [[ "$output" != *"/private/keys/task.pem"* ]]
}

@test "server install does not invoke k3sup when SSH preflight fails" {
  run bash -c '
    stub_dir="${BATS_TEST_TMPDIR}/server-install-stubs"
    mkdir -p "$stub_dir"
    printf "#!/bin/sh\necho \"\$*\" >> \"\${K3SUP_CALLS}\"\nexit 0\n" > "$stub_dir/k3sup"
    printf "#!/bin/sh\nprintf \"ssh-key-Ed25519 AAAA stub\\n\"\nexit 0\n" > "$stub_dir/ssh-keyscan"
    printf "#!/bin/sh\nexit 0\n" > "$stub_dir/ssh-keygen"
    printf "#!/bin/sh\nexit 1\n" > "$stub_dir/ssh"
    printf "#!/bin/sh\nexit 0\n" > "$stub_dir/sleep"
    printf "#!/bin/sh\nexit 1\n" > "$stub_dir/kubectl"
    chmod +x "$stub_dir"/*
    : > "${BATS_TEST_TMPDIR}/k3sup-calls"
    touch "${BATS_TEST_TMPDIR}/key.pem"
    mkdir -p "${BATS_TEST_TMPDIR}/home"
    K3SUP_CALLS="${BATS_TEST_TMPDIR}/k3sup-calls" PATH="$stub_dir:/usr/bin:/bin" SCRIPT_DIR="$(pwd)/scripts" \
      HOME="${BATS_TEST_TMPDIR}/home" K3DM_SSH_READY_TIMEOUT=0 UBUNTU_K3S_SSH_KEY="${BATS_TEST_TMPDIR}/key.pem" \
      UBUNTU_K3S_EXTERNAL_IP=node \
      bash -c '\''
        source scripts/lib/system.sh
        source scripts/lib/core.sh
        source scripts/plugins/shopping_cart.sh
        _err() { printf "%s\n" "$*"; return 1; }
        _run_command() { shift; "$@"; }
        deploy_app_cluster --confirm
      '\''
  '
  [ "$status" -ne 0 ]
  [ ! -s "${BATS_TEST_TMPDIR}/k3sup-calls" ]
}

@test "agent joins fan out in parallel and wait for every worker" {
  run bash -c '
    SCRIPT_DIR="$(pwd)/scripts"
    source scripts/lib/system.sh
    source scripts/lib/core.sh
    source scripts/plugins/shopping_cart.sh
    log="${BATS_TEST_TMPDIR}/parallel-join-log"
    : > "$log"
    _k3s_agent_is_ready() { return 1; }
    _k3s_agent_address() { printf "%s\n" "$1"; }
    _k3s_agent_private_ip() { printf "10.0.1.%s\n" "${1##*-}"; }
    _k3sup_join_agent() { printf "join %s\n" "$1" >> "$log"; }
    _k3s_wait_agent_ready() { printf "ready %s\n" "$2" >> "$log"; }
    _k3sup_join_agents_parallel ubuntu-1,ubuntu-2,ubuntu-3,ubuntu-4 server "${BATS_TEST_TMPDIR}/parallel-kubeconfig"
    cat "$log"
  '
  [ "$status" -eq 0 ]
  [ "$(printf "%s\n" "$output" | grep -c '^join ')" -eq 4 ]
  [ "$(printf "%s\n" "$output" | grep -c '^ready ')" -eq 4 ]
}

@test "agent join failures are collected without aborting other workers" {
  run bash -c '
    SCRIPT_DIR="$(pwd)/scripts"
    source scripts/lib/system.sh
    source scripts/lib/core.sh
    source scripts/plugins/shopping_cart.sh
    _k3s_agent_is_ready() { return 1; }
    _k3s_agent_address() { printf "%s\n" "$1"; }
    _k3s_agent_private_ip() { printf "10.0.1.%s\n" "${1##*-}"; }
    _k3sup_join_agent() { [[ "$1" != ubuntu-2 ]]; }
    _k3s_wait_agent_ready() { return 0; }
    _k3sup_join_agents_parallel ubuntu-1,ubuntu-2,ubuntu-3 server "${BATS_TEST_TMPDIR}/failure-kubeconfig"
  '
  [ "$status" -ne 0 ]
  [[ "$output" == *"ubuntu-2"* ]]
}

@test "already-ready agents are skipped on an idempotent rerun" {
  run bash -c '
    SCRIPT_DIR="$(pwd)/scripts"
    source scripts/lib/system.sh
    source scripts/lib/core.sh
    source scripts/plugins/shopping_cart.sh
    log="${BATS_TEST_TMPDIR}/idempotent-join-log"
    : > "$log"
    _k3s_agent_is_ready() { return 0; }
    _k3s_agent_address() { printf "%s\n" "$1"; }
    _k3s_agent_private_ip() { printf "10.0.1.%s\n" "${1##*-}"; }
    _k3sup_join_agent() { printf "unexpected join\n" >> "$log"; return 1; }
    _k3sup_join_agents_parallel ubuntu-1,ubuntu-2 server "${BATS_TEST_TMPDIR}/idempotent-kubeconfig"
    [ ! -s "$log" ]
  '
  [ "$status" -eq 0 ]
}

@test "_k3sup_join_agent reserves kubelet memory by default" {
  run bash -c '
    SCRIPT_DIR="$(pwd)/scripts"
    export HOME="${BATS_TEST_TMPDIR}"
    mkdir -p "${HOME}/.ssh"
    : > "${HOME}/.ssh/config"
    source scripts/lib/system.sh
    source scripts/lib/core.sh
    source scripts/plugins/shopping_cart.sh
    _ubuntu_k3s_trust_host() { :; }
    _info() { :; }
    _run_command() {
      if [[ "${1:-}" == -- ]]; then shift; fi
      if [[ "${1:-}" == python3 ]]; then "$@"; else printf "%s\n" "$@"; fi
    }
    _k3sup_join_agent ubuntu-1 10.0.1.130
  '
  [ "$status" -eq 0 ]
  [[ "$output" == *"--k3s-extra-args"* ]]
  [[ "$output" == *"--kubelet-arg=system-reserved=memory=256Mi --kubelet-arg=kube-reserved=memory=256Mi"* ]]
}

@test "_k3sup_join_agent honours K3S_KUBELET_RESERVED_ARGS" {
  run bash -c '
    SCRIPT_DIR="$(pwd)/scripts"
    export HOME="${BATS_TEST_TMPDIR}"
    export K3S_KUBELET_RESERVED_ARGS="--kubelet-arg=system-reserved=memory=128Mi"
    mkdir -p "${HOME}/.ssh"
    : > "${HOME}/.ssh/config"
    source scripts/lib/system.sh
    source scripts/lib/core.sh
    source scripts/plugins/shopping_cart.sh
    _ubuntu_k3s_trust_host() { :; }
    _info() { :; }
    _run_command() {
      if [[ "${1:-}" == -- ]]; then shift; fi
      if [[ "${1:-}" == python3 ]]; then "$@"; else printf "%s\n" "$@"; fi
    }
    _k3sup_join_agent ubuntu-1 10.0.1.130
  '
  [ "$status" -eq 0 ]
  [[ "$output" == *"--kubelet-arg=system-reserved=memory=128Mi"* ]]
  [[ "$output" != *"kube-reserved=memory=256Mi"* ]]
}

@test "deploy_app_cluster passes kubelet reservations to k3sup install" {
  run bash -c '
    export HOME="${BATS_TEST_TMPDIR}"
    export UBUNTU_K3S_SSH_KEY="${HOME}/k3d-manager-key.pem"
    export UBUNTU_K3S_LOCAL_KUBECONFIG="${HOME}/k3s.yaml"
    mkdir -p "${HOME}/.kube" "${HOME}/.ssh"
    : > "${HOME}/.ssh/config"
    : > "${UBUNTU_K3S_SSH_KEY}"
    source scripts/lib/system.sh
    source scripts/lib/core.sh
    source scripts/plugins/shopping_cart.sh
    _ensure_k3sup() { :; }
    _ubuntu_k3s_trust_host() { :; }
    _ubuntu_k3s_wait_ssh_ready() { :; }
    _setup_vault_bridge() { :; }
    _run_command() {
      if [[ "${1:-}" == -- ]]; then shift; fi
      if [[ "${1:-}" == python3 ]]; then
        "$@"
        return $?
      fi
      printf "%s\n" "$@"
      [[ "$*" == *"k3sup install"* ]] && : > "${UBUNTU_K3S_LOCAL_KUBECONFIG}"
      return 0
      return 0
    }
    nodes_calls=0
    kubectl() {
      case "$*" in
        *"get nodes"*)
          [[ "$*" == *"--no-headers"* ]] && return 1
          printf "node Ready\n"
          ;;
        *"config get-contexts"*) return 1 ;;
        *"config view --flatten"*) printf "config\n" ;;
      esac
    }
    deploy_app_cluster --confirm
  '
  [ "$status" -eq 0 ]
  [[ "$output" == *"--k3s-extra-args"* ]]
  [[ "$output" == *"--disable traefik --disable servicelb --kubelet-arg=system-reserved=memory=256Mi --kubelet-arg=kube-reserved=memory=256Mi"* ]]
}

@test "shopping cart resolves agent aliases from sandbox fragment" {
  run bash -c '
    export SCRIPT_DIR="$(pwd)/scripts" HOME="${BATS_TEST_TMPDIR}"
    mkdir -p "${HOME}/.ssh"
    : > "${HOME}/.ssh/config"
    printf "Host ubuntu-1\n  HostName 10.0.1.41\n" > "${HOME}/.ssh/k3dm-sandbox.conf"
    source scripts/lib/system.sh
    source scripts/lib/foundation/scripts/lib/ssh_fragment.sh
    source scripts/plugins/shopping_cart.sh
    printf "ADDRESS=%s\n" "$(_k3s_agent_address ubuntu-1)"
    _ubuntu_k3s_trust_host() { :; }
    _info() { :; }
    _run_command() { printf "%s\n" "$@"; }
    _k3sup_join_agent ubuntu-1 10.0.1.10
  '
  [ "$status" -eq 0 ]
  [[ "$output" == *"ADDRESS=10.0.1.41"* ]]
  [[ "$output" == *"10.0.1.41"* ]]
}

@test "deploy_app_cluster resolves source-time alias default to current SSH HostName for readiness and k3sup" {
  run bash -c '
    export HOME="${BATS_TEST_TMPDIR}"
    export UBUNTU_K3S_SSH_HOST=ubuntu UBUNTU_K3S_SSH_USER=ubuntu
    unset UBUNTU_K3S_EXTERNAL_IP
    export UBUNTU_K3S_SSH_KEY="${HOME}/key.pem" UBUNTU_K3S_LOCAL_KUBECONFIG="${HOME}/k3s.yaml"
    mkdir -p "${HOME}/.kube" "${HOME}/.ssh"
    : > "${HOME}/.ssh/config"
    printf "Host ubuntu\n  HostName 44.247.81.210\n" > "${HOME}/.ssh/config"
    : > "${UBUNTU_K3S_SSH_KEY}"
    SCRIPT_DIR="$(pwd)/scripts"
    source scripts/lib/system.sh
    source scripts/lib/core.sh
    source scripts/etc/k3s/vars.sh
    source scripts/plugins/shopping_cart.sh
    _ensure_k3sup() { :; }
    _ubuntu_k3s_trust_host() { :; }
    _ubuntu_k3s_wait_ssh_ready() { printf "READY_TARGET=%s\n" "$1"; }
    _setup_vault_bridge() { :; }
    _run_command() {
      if [[ "${1:-}" == -- ]]; then shift; fi
      if [[ "${1:-}" == python3 ]]; then "$@"; return $?; fi
      printf "%s\n" "$@"
      [[ "$*" == *"k3sup install"* ]] && : > "${UBUNTU_K3S_LOCAL_KUBECONFIG}"
      return 0
    }
    kubectl() {
      case "$*" in
        *"get nodes"*) [[ "$*" == *"--no-headers"* ]] && return 1; printf "node Ready\n" ;;
        *"config get-contexts"*) return 1 ;;
        *"config view --flatten"*) printf "config\n" ;;
      esac
    }
    deploy_app_cluster --confirm
  '
  [ "$status" -eq 0 ]
  [[ "$output" == *"READY_TARGET=44.247.81.210"* ]]
  [[ "$output" == *"--ip"*"44.247.81.210"* ]]
}

@test "deploy_app_cluster preserves explicit external IP override" {
  run bash -c '
    export HOME="${BATS_TEST_TMPDIR}"
    export UBUNTU_K3S_SSH_HOST=ubuntu UBUNTU_K3S_SSH_USER=ubuntu UBUNTU_K3S_EXTERNAL_IP=198.51.100.7
    export UBUNTU_K3S_SSH_KEY="${HOME}/key.pem" UBUNTU_K3S_LOCAL_KUBECONFIG="${HOME}/k3s.yaml"
    mkdir -p "${HOME}/.kube" "${HOME}/.ssh"
    printf "Host ubuntu\n  HostName 44.247.81.210\n" > "${HOME}/.ssh/config"
    : > "${UBUNTU_K3S_SSH_KEY}"
    SCRIPT_DIR="$(pwd)/scripts"
    source scripts/lib/system.sh
    source scripts/lib/core.sh
    source scripts/etc/k3s/vars.sh
    source scripts/plugins/shopping_cart.sh
    _ensure_k3sup() { :; }
    _ubuntu_k3s_trust_host() { :; }
    _ubuntu_k3s_wait_ssh_ready() { printf "READY_TARGET=%s\n" "$1"; }
    _setup_vault_bridge() { :; }
    _run_command() { printf "%s\n" "$@"; [[ "$*" == *"k3sup install"* ]] && : > "${UBUNTU_K3S_LOCAL_KUBECONFIG}"; return 0; }
    kubectl() {
      case "$*" in
        *"get nodes"*) [[ "$*" == *"--no-headers"* ]] && return 1; printf "node Ready\n" ;;
        *"config get-contexts"*) return 1 ;;
        *"config view --flatten"*) printf "config\n" ;;
      esac
    }
    deploy_app_cluster --confirm
  '
  [ "$status" -eq 0 ]
  [[ "$output" == *"READY_TARGET=198.51.100.7"* ]]
  [[ "$output" == *"--ip"*"198.51.100.7"* ]]
}

@test "_k3s_agent_is_ready matches node InternalIP, not ssh alias or public IP" {
  run bash -c '
    SCRIPT_DIR="$(pwd)/scripts"
    source scripts/lib/system.sh
    source scripts/lib/core.sh
    source scripts/plugins/shopping_cart.sh
    kubectl() {
      cat <<EOF
ip-10-0-1-168 Ready control-plane,master 10m v1.32.0+k3s1 10.0.1.168 1.2.3.4 Ubuntu 6.8 containerd
ip-10-0-1-17 Ready <none> 9m v1.32.0+k3s1 10.0.1.17 5.6.7.8 Ubuntu 6.8 containerd
ip-10-0-1-104 Ready <none> 9m v1.32.0+k3s1 10.0.1.104 9.9.9.9 Ubuntu 6.8 containerd
EOF
    }
    export -f kubectl
    _k3s_agent_is_ready /dev/null 10.0.1.104 && echo PRIV_MATCH
    _k3s_agent_is_ready /dev/null 10.0.1.1 || echo NO_SUBSTR_ALIAS
    _k3s_agent_is_ready /dev/null 1.2.3.4 || echo NO_PUBLIC
    _k3s_agent_is_ready /dev/null ubuntu-1 || echo NO_ALIAS
    _k3s_agent_is_ready /dev/null "" || echo NO_EMPTY
  '
  [ "$status" -eq 0 ]
  [[ "$output" == *"PRIV_MATCH"* ]]
  [[ "$output" == *"NO_SUBSTR_ALIAS"* ]]
  [[ "$output" == *"NO_PUBLIC"* ]]
  [[ "$output" == *"NO_ALIAS"* ]]
  [[ "$output" == *"NO_EMPTY"* ]]
}

@test "_k3s_agent_is_ready is false when the matched node is NotReady" {
  run bash -c '
    SCRIPT_DIR="$(pwd)/scripts"
    source scripts/lib/system.sh
    source scripts/lib/core.sh
    source scripts/plugins/shopping_cart.sh
    kubectl() {
      printf "%s\n" "ip-10-0-1-104 NotReady <none> 9m v1.32.0+k3s1 10.0.1.104 9.9.9.9 Ubuntu 6.8 containerd"
    }
    export -f kubectl
    _k3s_agent_is_ready /dev/null 10.0.1.104 || echo NOT_READY
  '
  [ "$status" -eq 0 ]
  [[ "$output" == *"NOT_READY"* ]]
}

@test "GHCR pull probe succeeds after token exchange and tags list" {
  run bash -c '
    SCRIPT_DIR="$(pwd)/scripts"
    source scripts/lib/system.sh
    source scripts/lib/core.sh
    source scripts/plugins/shopping_cart.sh
    curl() {
      if [[ "$*" == *"ghcr.io/token?"* ]]; then
        printf "%s\n" "token-exchange"
      else
        printf "%s" "200"
      fi
    }
    jq() { printf "%s\n" "bearer-token"; }
    _shopping_cart_ghcr_pat_can_pull wilddog64 pat-value
  '
  [ "$status" -eq 0 ]
}

@test "GHCR pull probe rejects a 403 tags list" {
  run bash -c '
    SCRIPT_DIR="$(pwd)/scripts"
    source scripts/lib/system.sh
    source scripts/lib/core.sh
    source scripts/plugins/shopping_cart.sh
    curl() {
      if [[ "$*" == *"ghcr.io/token?"* ]]; then
        printf "%s\n" "token-exchange"
      else
        printf "%s" "403"
      fi
    }
    jq() { printf "%s\n" "bearer-token"; }
    _shopping_cart_ghcr_pat_can_pull wilddog64 pat-value
  '
  [ "$status" -ne 0 ]
}

@test "GHCR pull probe rejects an empty token exchange" {
  run bash -c '
    SCRIPT_DIR="$(pwd)/scripts"
    source scripts/lib/system.sh
    source scripts/lib/core.sh
    source scripts/plugins/shopping_cart.sh
    curl() { printf "%s\n" "empty-exchange"; }
    jq() { :; }
    _shopping_cart_ghcr_pat_can_pull wilddog64 pat-value
  '
  [ "$status" -ne 0 ]
}

@test "gh CLI PAT is not stored when the pull probe fails" {
  run bash -c '
    SCRIPT_DIR="$(pwd)/scripts"
    source scripts/lib/system.sh
    source scripts/lib/core.sh
    source scripts/plugins/shopping_cart.sh
    vault_writes="${BATS_TEST_TMPDIR}/vault-writes"
    : > "$vault_writes"
    gh() {
      case "$1" in
        auth) printf "%s\n" "gh-token" ;;
        api) return 0 ;;
      esac
    }
    _shopping_cart_ghcr_pat_can_pull() {
      return 1
    }
    _shopping_cart_store_ghcr_pat_in_vault() {
      printf "%s\n" "write" >> "$vault_writes"
    }
    _github_user="wilddog64"
    shopping_cart_load_ghcr_pat_from_gh || true
    [[ ! -s "$vault_writes" ]]
    rm -f "$vault_writes"
  '
  [ "$status" -eq 0 ]
  [[ "$output" == *"read:packages"* ]]
}

@test "gh CLI pull failure names gh auth refresh" {
  run bash -c '
    SCRIPT_DIR="$(pwd)/scripts"
    source scripts/lib/system.sh
    source scripts/lib/core.sh
    source scripts/plugins/shopping_cart.sh
    gh() {
      case "$1" in
        auth) printf "%s\n" "gh-token" ;;
        api) return 0 ;;
      esac
    }
    _shopping_cart_ghcr_pat_can_pull() { return 1; }
    _github_user="wilddog64"
    shopping_cart_load_ghcr_pat_from_gh || true
  '
  [ "$status" -eq 0 ]
  [[ "$output" == *"gh auth refresh -h github.com -s read:packages"* ]]
  [[ "$output" != *"fixed"* ]]
}

@test "prompt reports HTTP 401 for a dead pasted token" {
  run bash -c '
    SCRIPT_DIR="$(pwd)/scripts"
    source scripts/lib/system.sh
    source scripts/lib/core.sh
    source scripts/plugins/shopping_cart.sh
    eval "$(declare -f shopping_cart_prompt_ghcr_pat | sed '\''s/\[\[ ! -t 0 || ! -t 1 \]\]/false/'\'')"
    marker="${BATS_TEST_TMPDIR}/vault-writes"
    : > "$marker"
    read() { _ghcr_pat="dead"; }
    _shopping_cart_ghcr_pat_can_pull() { return 1; }
    curl() { printf "%s" "401"; }
    _shopping_cart_store_ghcr_pat_in_vault() { printf "%s\n" write >> "$marker"; }
    _github_user="wilddog64"
    shopping_cart_prompt_ghcr_pat
  '
  [ "$status" -ne 0 ]
  [[ "$output" == *"HTTP 401"* ]]
  [[ "$output" != *"missing the read:packages"* ]]
  [ ! -s "${BATS_TEST_TMPDIR}/vault-writes" ]
}

@test "prompt reports missing scope for a valid pasted token" {
  run bash -c '
    SCRIPT_DIR="$(pwd)/scripts"
    source scripts/lib/system.sh
    source scripts/lib/core.sh
    source scripts/plugins/shopping_cart.sh
    eval "$(declare -f shopping_cart_prompt_ghcr_pat | sed '\''s/\[\[ ! -t 0 || ! -t 1 \]\]/false/'\'')"
    read() { _ghcr_pat="valid"; }
    _shopping_cart_ghcr_pat_can_pull() { return 1; }
    curl() { printf "%s" "200"; }
    _shopping_cart_store_ghcr_pat_in_vault() { return 1; }
    _github_user="wilddog64"
    shopping_cart_prompt_ghcr_pat
  '
  [ "$status" -ne 0 ]
  [[ "$output" == *"missing the read:packages scope"* ]]
  [[ "$output" != *"HTTP"* ]]
}

@test "resolve error names gh auth refresh" {
  run bash -c '
    SCRIPT_DIR="$(pwd)/scripts"
    source scripts/lib/system.sh
    source scripts/lib/core.sh
    source scripts/plugins/shopping_cart.sh
    shopping_cart_load_ghcr_pat_from_env() { return 1; }
    shopping_cart_load_ghcr_pat_from_vault() { return 1; }
    shopping_cart_load_ghcr_pat_from_gh() { return 1; }
    shopping_cart_prompt_ghcr_pat() { return 1; }
    _err() { printf "%s\n" "$1"; }
    shopping_cart_resolve_ghcr_pat
  '
  [ "$status" -eq 0 ]
  [[ "$output" == *"gh auth refresh -h github.com -s read:packages"* ]]
}

@test "GHCR path does not pass Vault token or PAT in curl argv" {
  run grep -nF ' -H "X-Vault-Token: ' scripts/plugins/shopping_cart.sh
  [ "$status" -ne 0 ]
  run grep -nF -- '{\"token\": \"${_ghcr_pat}' scripts/plugins/shopping_cart.sh
  [ "$status" -ne 0 ]
}
