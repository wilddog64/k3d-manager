#!/usr/bin/env bats

setup() {
  source "${BATS_TEST_DIRNAME}/../test_helpers.bash"
  SCRIPT_DIR="${BATS_TEST_DIRNAME}/../.."
  PLUGINS_DIR="$BATS_TEST_TMPDIR/plugins"
  mkdir -p "$PLUGINS_DIR"
  
  # Mock primitives used by vault.sh during sourcing
  # We want the real _err behavior (exit 1) for the 'run' command to capture status
  _err() { 
     printf 'ERROR: %s\n' "$*" >&2
     exit 1
  }
  _warn() { printf 'WARN: %s\n' "$*" >&2; }
  _info() { printf 'INFO: %s\n' "$*" >&2; }
  export -f _err _warn _info

  # Create dummy dependency files so sourcing vault.sh doesn't fail
  touch "$PLUGINS_DIR/eso.sh"
  mkdir -p "$SCRIPT_DIR/lib"
  touch "$SCRIPT_DIR/lib/vault_pki.sh"
  
  # shellcheck disable=SC1090
  source "${SCRIPT_DIR}/lib/core.sh"
  # shellcheck disable=SC1090
  source "${SCRIPT_DIR}/plugins/vault.sh"

  KUBECTL_LOG="$BATS_TEST_TMPDIR/kubectl.log"
  VAULT_EXEC_LOG="$BATS_TEST_TMPDIR/vault_exec.log"
  VAULT_EXEC_STREAM_LOG="$BATS_TEST_TMPDIR/vault_exec_stream.log"
  : >"$KUBECTL_LOG"
  : >"$VAULT_EXEC_LOG"
  : >"$VAULT_EXEC_STREAM_LOG"

  _kubectl() {
    # Skip options
    local pre=()
    while [[ $# -gt 0 ]]; do
      case "$1" in
        --no-exit|--quiet|--prefer-sudo|--require-sudo) pre+=("$1"); shift ;;
        --) shift; break ;;
        *) break ;;
      esac
    done
    echo "kubectl $*" >>"$KUBECTL_LOG"
    return 0
  }

  # Override functions defined in vault.sh for testing
  _vault_exec() {
    echo "vault_exec $*" >>"$VAULT_EXEC_LOG"
    return 0
  }

  _vault_exec_stream() {
    local kflags=()
    local pod_override=""
    while [[ $# -gt 0 ]]; do
      case "$1" in
        --no-exit|--prefer-sudo|--require-sudo|--stdin) kflags+=("$1"); shift ;;
        --pod) pod_override="${2:-}"; shift 2 ;;
        --pod=*) pod_override="${1#*=}"; shift ;;
        *) break ;;
      esac
    done
    echo "vault_exec_stream ${kflags[*]} --pod $pod_override $*" >>"$VAULT_EXEC_STREAM_LOG"
    # Capture stdin if possible (bats 'run' can pipe to this mock)
    cat >> "$VAULT_EXEC_STREAM_LOG"
    return 0
  }

  _vault_login() {
    echo "vault_login $*" >>"$VAULT_EXEC_LOG"
    return 0
  }

  _vault_policy_exists_val=1
  _vault_policy_exists() {
    echo "vault_policy_exists $*" >>"$VAULT_EXEC_LOG"
    return $_vault_policy_exists_val
  }

  export -f _kubectl
  export -f _vault_exec
  export -f _vault_exec_stream
  export -f _vault_login
  export -f _vault_policy_exists

  # Test defaults
  export VAULT_NS_DEFAULT="secrets"
  export VAULT_RELEASE_DEFAULT="vault"

  KUBECTL_STUB_LOG="$BATS_TEST_TMPDIR/kubectl-stub.log"
  KUBECTL_STUB_SERVER=""
  KUBECTL_STUB_CA_DATA=""
  KUBECTL_STUB_CA_FILE=""
  : >"$KUBECTL_STUB_LOG"

  kubectl() {
    printf 'kubectl %s\n' "$*" >>"$KUBECTL_STUB_LOG"
    if [[ "${1:-}" == "--kubeconfig" ]]; then
      shift 2
    fi
    if [[ "${1:-}" == "config" && "${2:-}" == "view" && "${3:-}" == "--raw" && "${4:-}" == "-o" ]]; then
      case "${5:-}" in
        *".cluster.server}")
          printf '%s' "${KUBECTL_STUB_SERVER}"
          return 0
          ;;
        *".cluster.certificate-authority-data}")
          printf '%s' "${KUBECTL_STUB_CA_DATA}"
          return 0
          ;;
        *".cluster.certificate-authority}")
          printf '%s' "${KUBECTL_STUB_CA_FILE}"
          return 0
          ;;
      esac
    fi
    return 1
  }

  export -f kubectl
}

@test "configure_vault_app_auth exits 1 when APP_CLUSTER_API_URL is unset" {
  unset APP_CLUSTER_API_URL
  export APP_CLUSTER_CA_CERT_PATH="/tmp/fake-ca.crt"
  touch "$APP_CLUSTER_CA_CERT_PATH"
  run configure_vault_app_auth
  [ "$status" -eq 1 ]
  [[ "$output" == *"APP_CLUSTER_API_URL is required"* ]]
}

@test "configure_vault_app_auth exits 1 when APP_CLUSTER_CA_CERT_PATH is unset" {
  export APP_CLUSTER_API_URL="https://1.2.3.4:6443"
  unset APP_CLUSTER_CA_CERT_PATH
  run configure_vault_app_auth
  [ "$status" -eq 1 ]
  [[ "$output" == *"APP_CLUSTER_CA_CERT_PATH is required"* ]]
}

@test "configure_vault_app_auth exits 1 when CA cert file missing" {
  export APP_CLUSTER_API_URL="https://1.2.3.4:6443"
  export APP_CLUSTER_CA_CERT_PATH="/tmp/non-existent-ca.crt"
  run configure_vault_app_auth
  [ "$status" -eq 1 ]
  [[ "$output" == *"app cluster CA cert file not found"* ]]
}

@test "configure_vault_app_auth calls vault commands with correct args" {
  export APP_CLUSTER_API_URL="https://10.211.55.14:6443"
  export APP_CLUSTER_CA_CERT_PATH="$BATS_TEST_TMPDIR/app-ca.crt"
  touch "$APP_CLUSTER_CA_CERT_PATH"
  
  export APP_K8S_AUTH_MOUNT="custom-mount"
  export APP_ESO_VAULT_ROLE="custom-role"
  export APP_ESO_SA_NAME="custom-sa"
  export APP_ESO_SA_NS="custom-ns"

  # Mock policy not existing
  _vault_policy_exists_val=1

  run configure_vault_app_auth
  [ "$status" -eq 0 ]

  # Verify kubectl cp
  grep -q "kubectl -n secrets cp $APP_CLUSTER_CA_CERT_PATH vault-0:/tmp/app-cluster-ca.crt" "$KUBECTL_LOG"

  # Verify vault auth list precheck + auth enable
  grep -q "vault_exec --no-exit secrets vault auth list -format=json vault" "$VAULT_EXEC_LOG"
  grep -q "vault_exec --no-exit secrets vault auth enable -path=custom-mount kubernetes vault" "$VAULT_EXEC_LOG"

  # Verify vault write config (local JWT validation — no disable_local_ca_jwt flag)
  grep -q "vault_exec secrets vault write auth/custom-mount/config" "$VAULT_EXEC_LOG"
  grep -q "kubernetes_host=https://10.211.55.14:6443" "$VAULT_EXEC_LOG"
  grep -q "kubernetes_ca_cert=@/tmp/app-cluster-ca.crt" "$VAULT_EXEC_LOG"

  # Verify eso-reader policy ensure
  grep -q "vault_policy_exists secrets vault eso-reader" "$VAULT_EXEC_LOG"
  grep -q "vault_exec_stream --no-exit --stdin --pod vault-0 secrets vault -- vault policy write eso-reader -" "$VAULT_EXEC_STREAM_LOG"
  grep -q "path \"secret/data/eso/\*\"      { capabilities = \[\"read\"\] }" "$VAULT_EXEC_STREAM_LOG"
  grep -q "vault_exec_stream --no-exit --stdin --pod vault-0 secrets vault -- vault policy write app-cluster-reader -" "$VAULT_EXEC_STREAM_LOG"

  # Verify vault write role
  grep -q "vault_exec secrets vault write auth/custom-mount/role/custom-role" "$VAULT_EXEC_LOG"
  grep -q "bound_service_account_names=custom-sa" "$VAULT_EXEC_LOG"
  grep -q "bound_service_account_namespaces=custom-ns" "$VAULT_EXEC_LOG"
  grep -q "policies=app-cluster-reader" "$VAULT_EXEC_LOG"
  grep -qF -- 'path "secret/data/github/pat"     { capabilities = ["read"] }' "$VAULT_EXEC_STREAM_LOG"
  grep -qF -- 'path "secret/data/cosign/public"     { capabilities = ["read"] }' "$VAULT_EXEC_STREAM_LOG"
  run grep -F 'path "secret/data/cosign/signing"' "$VAULT_EXEC_STREAM_LOG"
  [ "$status" -ne 0 ]
}

@test "configure_vault_app_auth skips policy creation if it exists" {
  export APP_CLUSTER_API_URL="https://10.211.55.14:6443"
  export APP_CLUSTER_CA_CERT_PATH="$BATS_TEST_TMPDIR/app-ca.crt"
  touch "$APP_CLUSTER_CA_CERT_PATH"

  # Mock policy existing
  _vault_policy_exists_val=0

  run configure_vault_app_auth
  [ "$status" -eq 0 ]

  grep -q "vault_policy_exists secrets vault eso-reader" "$VAULT_EXEC_LOG"
  run grep -q "vault policy write eso-reader" "$VAULT_EXEC_STREAM_LOG"
  [ "$status" -ne 0 ]
}

@test "configure_vault_app_auth is idempotent" {
  export APP_CLUSTER_API_URL="https://10.211.55.14:6443"
  export APP_CLUSTER_CA_CERT_PATH="$BATS_TEST_TMPDIR/app-ca.crt"
  touch "$APP_CLUSTER_CA_CERT_PATH"

  # First run
  run configure_vault_app_auth
  [ "$status" -eq 0 ]

  # Second run
  run configure_vault_app_auth
  [ "$status" -eq 0 ]
}

@test "_vault_app_auth_mount derives mount from context" {
  run _vault_app_auth_mount "ubuntu-hostinger"
  [ "$status" -eq 0 ]
  [ "$output" = "kubernetes-ubuntu-hostinger" ]

  run _vault_app_auth_mount "k3s-oci"
  [ "$status" -eq 0 ]
  [ "$output" = "kubernetes-k3s-oci" ]
}

@test "_vault_app_auth_mount sanitizes uppercase and invalid chars" {
  run _vault_app_auth_mount "Foo/Bar_1"
  [ "$status" -eq 0 ]
  [ "$output" = "kubernetes-foo-bar-1" ]
}

@test "_vault_app_auth_mount falls back to kubernetes-app for empty context" {
  run _vault_app_auth_mount ""
  [ "$status" -eq 0 ]
  [ "$output" = "kubernetes-app" ]
}

@test "_vault_app_auth_mount honors APP_K8S_AUTH_MOUNT override" {
  export APP_K8S_AUTH_MOUNT="custom-mount"
  run _vault_app_auth_mount "ubuntu-hostinger"
  [ "$status" -eq 0 ]
  [ "$output" = "custom-mount" ]
}

@test "configure_vault_app_auth_for_context exits 1 when context arg is missing" {
  run configure_vault_app_auth_for_context
  [ "$status" -eq 1 ]
  [[ "$output" == *"requires an app cluster kube-context"* ]]
}

@test "Vault API URL resolver refuses loopback spellings for hub Vault" {
  export HUB_VAULT_USE_BRIDGE=1 APP_VAULT_AUTH_REQUIRED=true
  for server in https://127.0.0.1:6443 https://127.1.2.3:6443 https://localhost:6443 'https://[::1]:6443'; do
    run _vault_resolve_app_api_url "$server"
    [ "$status" -eq 1 ]
    export APP_VAULT_AUTH_REQUIRED=false
    run _vault_resolve_app_api_url "$server"
    [ "$status" -eq 2 ]
    export APP_VAULT_AUTH_REQUIRED=true
  done
  run _vault_resolve_app_api_url https://203.0.113.10:6443
  [ "$status" -eq 0 ]
  [ "$output" = "https://203.0.113.10:6443" ]
}

@test "configure_vault_app_auth_for_context skips when context has no server" {
  KUBECTL_STUB_SERVER=""

  run configure_vault_app_auth_for_context "ubuntu-hostinger"
  [ "$status" -eq 0 ]
  [[ "$output" == *"no API server for context 'ubuntu-hostinger'"* ]]
}

@test "configure_vault_app_auth_for_context returns non-zero when required and server missing" {
  export APP_VAULT_AUTH_REQUIRED="true"
  KUBECTL_STUB_SERVER=""

  run configure_vault_app_auth_for_context "ubuntu-hostinger"
  [ "$status" -ne 0 ]
  [[ "$output" == *"no API server for context 'ubuntu-hostinger'"* ]]
}

@test "configure_vault_app_auth_for_context returns non-zero when required and CA missing" {
  export APP_VAULT_AUTH_REQUIRED="true"
  KUBECTL_STUB_SERVER="https://10.0.0.5:6443"
  KUBECTL_STUB_CA_DATA=""
  KUBECTL_STUB_CA_FILE=""

  run configure_vault_app_auth_for_context "ubuntu-hostinger"
  [ "$status" -ne 0 ]
  [[ "$output" == *"no CA for context 'ubuntu-hostinger'"* ]]
}

@test "APP_VAULT_KUBERNETES_HOST reaches the real context configure path" {
  KUBECTL_STUB_SERVER=https://203.0.113.10:6443
  KUBECTL_STUB_CA_DATA=Q0FfQ09OVEVOVA==
  export APP_VAULT_KUBERNETES_HOST=https://host.k3d.internal:6443 HUB_VAULT_USE_BRIDGE=1
  : > "$VAULT_EXEC_LOG"
  run configure_vault_app_auth_for_context ubuntu-hostinger
  [ "$status" -eq 0 ]
  grep -F 'kubernetes_host=https://host.k3d.internal:6443' "$VAULT_EXEC_LOG"
}

@test "configure context refuses loopback for hub Vault and accepts in-cluster service URL" {
  KUBECTL_STUB_SERVER=https://127.0.0.1:6443
  KUBECTL_STUB_CA_DATA=Q0FfQ09OVEVOVA==
  export HUB_VAULT_USE_BRIDGE=1 APP_VAULT_AUTH_REQUIRED=true
  : > "$VAULT_EXEC_LOG"
  run configure_vault_app_auth_for_context ubuntu-hostinger
  [ "$status" -ne 0 ]
  [ -f "$VAULT_EXEC_LOG" ]
  run grep -E 'vault write' "$VAULT_EXEC_LOG"
  [ "$status" -eq 1 ]
  export HUB_VAULT_USE_BRIDGE=0 APP_VAULT_KUBERNETES_HOST=https://kubernetes.default.svc:443
  run configure_vault_app_auth_for_context ubuntu-hostinger
  [ "$status" -eq 0 ]
  grep -F 'kubernetes_host=https://kubernetes.default.svc:443' "$VAULT_EXEC_LOG"
}

@test "configure context skips unsafe API URL override and honors required mode" {
  KUBECTL_STUB_SERVER=https://203.0.113.10:6443
  KUBECTL_STUB_CA_DATA=Q0FfQ09OVEVOVA==
  export HUB_VAULT_USE_BRIDGE=1 APP_VAULT_KUBERNETES_HOST='https://x;id:6443' APP_VAULT_AUTH_REQUIRED=false
  : > "$VAULT_EXEC_LOG"
  run configure_vault_app_auth_for_context ubuntu-hostinger
  [ "$status" -eq 0 ]
  [ -f "$VAULT_EXEC_LOG" ]
  run grep -E 'vault write' "$VAULT_EXEC_LOG"
  [ "$status" -eq 1 ]
  export APP_VAULT_AUTH_REQUIRED=true
  run configure_vault_app_auth_for_context ubuntu-hostinger
  [ "$status" -ne 0 ]
  [ -f "$VAULT_EXEC_LOG" ]
  run grep -E 'vault write' "$VAULT_EXEC_LOG"
  [ "$status" -eq 1 ]
}

@test "configure_vault_app_auth_for_context derives server and temp CA then cleans it up" {
  KUBECTL_STUB_SERVER="https://10.0.0.5:6443"
  KUBECTL_STUB_CA_DATA="Q0FfQ09OVEVOVA=="
  HELPER_ENV_LOG="$BATS_TEST_TMPDIR/helper-env.log"
  : >"$HELPER_ENV_LOG"

  configure_vault_app_auth() {
    printf 'api=%s\n' "${APP_CLUSTER_API_URL}" >>"$HELPER_ENV_LOG"
    printf 'ca=%s\n' "${APP_CLUSTER_CA_CERT_PATH}" >>"$HELPER_ENV_LOG"
    printf 'mount=%s\n' "${APP_K8S_AUTH_MOUNT}" >>"$HELPER_ENV_LOG"
    if [[ ! -f "${APP_CLUSTER_CA_CERT_PATH}" ]]; then
      return 1
    fi
    printf 'ca_contents=%s\n' "$(cat "${APP_CLUSTER_CA_CERT_PATH}")" >>"$HELPER_ENV_LOG"
    return 0
  }
  export -f configure_vault_app_auth

  run configure_vault_app_auth_for_context "ubuntu-hostinger"
  [ "$status" -eq 0 ]

  run cat "$HELPER_ENV_LOG"
  [ "$status" -eq 0 ]
  [[ "$output" == *"api=https://10.0.0.5:6443"* ]]
  [[ "$output" == *"ca_contents=CA_CONTENT"* ]]
  [[ "$output" == *"mount=kubernetes-ubuntu-hostinger"* ]]

  local ca_path
  ca_path="$(grep '^ca=' "$HELPER_ENV_LOG" | cut -d= -f2-)"
  [ -n "$ca_path" ]
  [ ! -f "$ca_path" ]
}
