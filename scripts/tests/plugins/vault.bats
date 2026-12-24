#!/usr/bin/env bats

setup() {
  source "${BATS_TEST_DIRNAME}/../test_helpers.bash"
  SOURCE="${BATS_TEST_DIRNAME}/../../k3d-manager"
  SCRIPT_DIR="${BATS_TEST_DIRNAME}/../.."
  PLUGINS_DIR="${SCRIPT_DIR}/plugins"
  # shellcheck disable=SC1090
  source "${SCRIPT_DIR}/lib/core.sh"
  source "${BATS_TEST_DIRNAME}/../../plugins/vault.sh"

  KUBECTL_LOG="$BATS_TEST_TMPDIR/kubectl.log"
  HELM_LOG="$BATS_TEST_TMPDIR/helm.log"
  : >"$KUBECTL_LOG"
  : >"$HELM_LOG"
  KUBECTL_EXIT_CODES=()
  HELM_EXIT_CODES=()

  CALLS=()

  _kubectl() {
    while [[ $# -gt 0 ]]; do
      case "$1" in
        --no-exit|--quiet|--prefer-sudo|--require-sudo) shift ;;
        --) shift; break ;;
        *) break ;;
      esac
    done
    echo "$*" >>"$KUBECTL_LOG"
    if [[ "$*" == *"jsonpath={.spec.containers[0].name}"* ]]; then
      printf 'vault'
    fi
    local rc=0
    if ((${#KUBECTL_EXIT_CODES[@]})); then
      rc=${KUBECTL_EXIT_CODES[0]}
      KUBECTL_EXIT_CODES=("${KUBECTL_EXIT_CODES[@]:1}")
    fi
    return "$rc"
  }

  _helm() {
    while [[ $# -gt 0 ]]; do
      case "$1" in
        --no-exit|--quiet|--prefer-sudo|--require-sudo) shift ;;
        --) shift; break ;;
        *) break ;;
      esac
    done
    echo "$*" >>"$HELM_LOG"
    local rc=0
    if ((${#HELM_EXIT_CODES[@]})); then
      rc=${HELM_EXIT_CODES[0]}
      HELM_EXIT_CODES=("${HELM_EXIT_CODES[@]:1}")
    fi
    return "$rc"
  }

  deploy_eso() {
    CALLS+=("deploy_eso")
  }

  _err() { echo "$*" >&2; return 1; }
  _cleanup_on_success() { :; }

  export -f _kubectl
  export -f _helm
  export -f deploy_eso
  export -f _err
  export -f _cleanup_on_success
}

kubectl_run_output_fixture() {
  local status="$1" marker="${2:-VAULT_HTTP_STATUS}"
  cat <<EOF
If you don't see a command prompt, try pressing enter.

${marker}:${status}
pod "vault-health-123" deleted (age 42s)
command terminated with exit code 0
EOF
}

setup_vault_bootstrap_stubs() {
  TEST_NS="${1:-custom-ns}"
  TEST_RELEASE="${2:-custom-release}"
  TEST_POD="${TEST_RELEASE}-0"
  TEST_POD_RESOURCE="pod/${TEST_POD}"
  HEALTH_CODE="${3:-200}"
  : >"$KUBECTL_LOG"

  _is_vault_deployed() { return 0; }
  _run_command() { return 1; }
  _no_trace() { "$@"; }
  _warn() { :; }

  export -f _is_vault_deployed
  export -f _run_command
  export -f _no_trace
  export -f _warn

  _kubectl() {
    while [[ $# -gt 0 ]]; do
      case "$1" in
        --no-exit|--quiet|--prefer-sudo|--require-sudo) shift ;;
        --) shift; break ;;
        *) break ;;
      esac
    done
    local cmd="$*"
    echo "$cmd" >>"$KUBECTL_LOG"
    if [[ "$cmd" == "wait -n ${TEST_NS} --for=condition=PodScheduled ${TEST_POD_RESOURCE} --timeout=120s" ]]; then
      return 0
    elif [[ "$cmd" == "-n ${TEST_NS} get pod ${TEST_POD} -o jsonpath={.status.phase}" ]]; then
      echo "Running"
      return 0
    elif [[ "$cmd" == "-n ${TEST_NS} get pod ${TEST_POD} -o jsonpath={.spec.containers[0].name}" ]]; then
      printf 'vault'
      return 0
    elif [[ "$cmd" == *"vault status >/dev/null 2>&1"* ]]; then
      return 1
    elif [[ "$cmd" == *"-n ${TEST_NS} exec -i ${TEST_POD}"* && "$cmd" == *"vault status 2>&1 || true"* ]]; then
      printf 'Initialized false\n'
      return 0
    elif [[ "$cmd" == *"-n ${TEST_NS} exec -i ${TEST_POD}"* && "$cmd" == *"vault status -format json"* ]]; then
      echo '{"initialized": false}'
      return 0
    elif [[ "$cmd" == *"-n ${TEST_NS} exec -i ${TEST_POD}"* && "$cmd" == *"cat /tmp/k3dm-vault-init.rc"* ]]; then
      echo 0
      return 0
    elif [[ "$cmd" == *"-n ${TEST_NS} exec -i ${TEST_POD}"* && "$cmd" == *"cat /tmp/k3dm-vault-init.json"* ]]; then
      printf '{"root_token":"root","unseal_keys_b64":["key"]}\n'
      return 0
    elif [[ "$cmd" == *"-n ${TEST_NS} exec -i ${TEST_POD}"* && "$cmd" == *"vault operator init -key-shares=1 -key-threshold=1 -format=json"* ]]; then
      printf '{"root_token":"root","unseal_keys_b64":["key"]}\n'
      return 0
    elif [[ "$cmd" == "-n ${TEST_NS} create secret generic vault-root --from-literal=root_token=root" ]]; then
      return 0
    elif [[ "$cmd" == "-n ${TEST_NS} get pod -l app.kubernetes.io/name=vault,app.kubernetes.io/instance=${TEST_RELEASE} -o name" ]]; then
      echo "pod/${TEST_POD}"
      return 0
    elif [[ "$cmd" == "-n ${TEST_NS} get secret vault-unseal -o json" ]]; then
      cat <<'JSON'
{
  "data": {
    "shard-1": "a2V5",
    "key-shares": "1",
    "key-threshold": "1"
  }
}
JSON
      return 0
    elif [[ "$cmd" == *"-n ${TEST_NS} exec -i ${TEST_POD}"* && "$cmd" == *"vault operator unseal"* ]]; then
      return 0
    elif [[ "$cmd" == *"-n ${TEST_NS} exec -i ${TEST_POD}"* && "$cmd" == *" sh -" ]]; then
      return 0
    elif [[ "$cmd" == *"-n ${TEST_NS} exec -i ${TEST_POD}"* && "$cmd" == *"vault write auth/kubernetes/role/"* ]]; then
      return 0
    elif [[ "$cmd" == *"-n ${TEST_NS} run "* ]]; then
      if [[ "$cmd" == *"vault-health-"* ]]; then
        kubectl_run_output_fixture "$HEALTH_CODE"
      fi
      return 0
    fi
    return 0
  }
  export -f _kubectl

  export -f _kubectl
}

@test "deploy_vault -h shows usage" {
  run deploy_vault -h
  [ "$status" -eq 0 ]
  [[ "$output" == *"Usage: deploy_vault"* ]]
}

@test "_vault_build_policy_hcl: eso-apps prefixes are read-only and scoped" {
  _vault_build_policy_hcl secret github/pat minio payment postgres rabbitmq redis
  [[ "$_VAULT_POLICY_HCL" == *'secret/data/redis/*'* ]]
  [[ "$_VAULT_POLICY_HCL" == *'secret/data/github/pat'* ]]
  [[ "$_VAULT_POLICY_HCL" != *create* ]]
  [[ "$_VAULT_POLICY_HCL" != *update* ]]
  [[ "$_VAULT_POLICY_HCL" != *delete* ]]
  [[ "$_VAULT_POLICY_HCL" != *'secret/data/*'* ]]
}

@test "deploy_vault loads optional config when vars file exists" {
  local stub_root="${BATS_TEST_TMPDIR}/vault-config"
  local real_root="$(cd "${BATS_TEST_DIRNAME}/../.." && pwd)"
  mkdir -p "${stub_root}/etc/vault"
  mkdir -p "${stub_root}/lib"
  cp "${real_root}/lib/vault_pki.sh" "${stub_root}/lib/vault_pki.sh"
  cat <<'EOF' >"${stub_root}/etc/vault/vars.sh"
export TEST_VAULT_OPTIONAL="from-config"
printf "loaded" > "${BATS_TEST_TMPDIR}/vault-config-loaded"
EOF

  SCRIPT_DIR="$stub_root"
  export SCRIPT_DIR
  unset TEST_VAULT_OPTIONAL

  deploy_eso() { return 0; }
  _vault_ns_ensure() { return 0; }
  _vault_repo_setup() { return 0; }
  _deploy_vault_ha() { return 0; }
  _vault_bootstrap_ha() { return 0; }
  _enable_kv2_k8s_auth() { return 0; }
  _vault_seed_ldap_service_accounts() { return 0; }

  export -f deploy_eso
  export -f _vault_ns_ensure
  export -f _vault_repo_setup
  export -f _deploy_vault_ha
  export -f _vault_bootstrap_ha
  export -f _enable_kv2_k8s_auth
  export -f _vault_seed_ldap_service_accounts

  WARN_CALLED=0
  WARN_MESSAGE=""
  _warn() { WARN_CALLED=1; WARN_MESSAGE="$*"; }
  export -f _warn

  output=$(deploy_vault)
  rc=$?
  [ "$rc" -eq 0 ]
  [ -z "$output" ]
  [[ -f "${BATS_TEST_TMPDIR}/vault-config-loaded" ]]
  [ "$WARN_CALLED" -eq 0 ]
  [ -z "$WARN_MESSAGE" ]
}

@test "Namespace setup" {
  KUBECTL_EXIT_CODES=(1 0)
  run _vault_ns_ensure test-ns
  [ "$status" -eq 0 ]
  read_lines "$KUBECTL_LOG" kubectl_calls
  [ "${kubectl_calls[1]}" = "create ns test-ns" ]
}

@test "Helm repo setup" {
  run _vault_repo_setup
  [ "$status" -eq 0 ]
  read_lines "$HELM_LOG" helm_calls
  [[ "${helm_calls[0]}" == repo\ add\ hashicorp* ]]
  [[ "${helm_calls[1]}" == repo\ update* ]]
}

@test "_is_vault_health treats healthy HTTP statuses as success" {
  local statuses=(200 429 472 473)
  for code in "${statuses[@]}"; do
    _kubectl() {
      while [[ $# -gt 0 ]]; do
        case "$1" in
          --no-exit|--quiet|--prefer-sudo|--require-sudo) shift ;;
          --) shift; break ;;
          *) break ;;
        esac
      done
      echo "VAULT_HTTP_STATUS:${code}"
      return 0
    }
    export -f _kubectl

    run _is_vault_health test-ns test-release
    [ "$status" -eq 0 ]
  done
}

@test "_is_vault_health ignores prompts and deletion digits for healthy status" {
  local statuses=(200 429 472 473)
  for code in "${statuses[@]}"; do
    _kubectl() {
      while [[ $# -gt 0 ]]; do
        case "$1" in
          --no-exit|--quiet|--prefer-sudo|--require-sudo) shift ;;
          --) shift; break ;;
          *) break ;;
        esac
      done

      kubectl_run_output_fixture "$code"
      return 0
    }
    export -f _kubectl

    run _is_vault_health test-ns test-release
    [ "$status" -eq 0 ]
    [[ "$output" == *"return code: ${code}"* ]]
  done
}

@test "_is_vault_health fails for unhealthy HTTP statuses" {
  _kubectl() {
    while [[ $# -gt 0 ]]; do
      case "$1" in
        --no-exit|--quiet|--prefer-sudo|--require-sudo) shift ;;
        --) shift; break ;;
        *) break ;;
      esac
    done
    echo "VAULT_HTTP_STATUS:503"
    return 0
  }
  export -f _kubectl

  run _is_vault_health test-ns test-release
  [ "$status" -ne 0 ]
  [[ "$output" == *"return code: 503"* ]]
}

@test "_is_vault_health fails for unhealthy status in kubectl run output" {
  local statuses=(500 503)
  for code in "${statuses[@]}"; do
    _kubectl() {
      while [[ $# -gt 0 ]]; do
        case "$1" in
          --no-exit|--quiet|--prefer-sudo|--require-sudo) shift ;;
          --) shift; break ;;
          *) break ;;
        esac
      done

      kubectl_run_output_fixture "$code"
      return 0
    }
    export -f _kubectl

    run _is_vault_health test-ns test-release
    [ "$status" -ne 0 ]
    [[ "$output" == *"return code: ${code}"* ]]
  done
}

@test "_is_vault_health retries unhealthy statuses before succeeding" {
  KUBECTL_RESPONSES=(500 503 200)
  KUBECTL_CALL_FILE="$BATS_TEST_TMPDIR/kubectl-call-count"
  printf '0\n' >"$KUBECTL_CALL_FILE"
  WARN_LOG="$BATS_TEST_TMPDIR/warn.log"
  : >"$WARN_LOG"

  _kubectl() {
    while [[ $# -gt 0 ]]; do
      case "$1" in
        --no-exit|--quiet|--prefer-sudo|--require-sudo) shift ;;
        --) shift; break ;;
        *) break ;;
      esac
    done

    local idx
    idx=$(cat "$KUBECTL_CALL_FILE")
    local response="${KUBECTL_RESPONSES[idx]}"
    printf '%s\n' "$((idx + 1))" >"$KUBECTL_CALL_FILE"
    kubectl_run_output_fixture "$response"
    return 0
  }

  _warn() {
    printf '%s\n' "$*" >>"$WARN_LOG"
  }

  export -f _kubectl
  export -f _warn

  run _is_vault_health test-ns test-release

  [ "$status" -eq 0 ]
  local calls
  calls=$(cat "$KUBECTL_CALL_FILE")
  [ "$calls" -eq 3 ]
  read_lines "$WARN_LOG" WARN_MESSAGES
  [ "${#WARN_MESSAGES[@]}" -eq 2 ]
  [[ "${WARN_MESSAGES[0]}" == *"attempt 1/3"* ]]
  [[ "${WARN_MESSAGES[1]}" == *"attempt 2/3"* ]]
}

@test "_is_vault_health fails after three unhealthy statuses" {
  KUBECTL_RESPONSES=(500 503 501)
  KUBECTL_CALL_FILE="$BATS_TEST_TMPDIR/kubectl-call-count"
  printf '0\n' >"$KUBECTL_CALL_FILE"
  WARN_LOG="$BATS_TEST_TMPDIR/warn.log"
  : >"$WARN_LOG"

  _kubectl() {
    while [[ $# -gt 0 ]]; do
      case "$1" in
        --no-exit|--quiet|--prefer-sudo|--require-sudo) shift ;;
        --) shift; break ;;
        *) break ;;
      esac
    done

    local idx
    idx=$(cat "$KUBECTL_CALL_FILE")
    local response="${KUBECTL_RESPONSES[idx]}"
    printf '%s\n' "$((idx + 1))" >"$KUBECTL_CALL_FILE"
    kubectl_run_output_fixture "$response"
    return 0
  }

  _warn() {
    printf '%s\n' "$*" >>"$WARN_LOG"
  }

  export -f _kubectl
  export -f _warn

  run _is_vault_health test-ns test-release

  [ "$status" -ne 0 ]
  local calls
  calls=$(cat "$KUBECTL_CALL_FILE")
  [ "$calls" -eq 3 ]
  read_lines "$WARN_LOG" WARN_MESSAGES
  [ "${#WARN_MESSAGES[@]}" -eq 2 ]
  [[ "${WARN_MESSAGES[0]}" == *"attempt 1/3"* ]]
  [[ "${WARN_MESSAGES[1]}" == *"attempt 2/3"* ]]
}

@test "_vault_enable_pki skips enabling when mount exists" {
  VAULT_LOGIN_CALLED=0
  VAULT_EXEC_LOG="$BATS_TEST_TMPDIR/vault_exec.log"
  JQ_ARGS_LOG="$BATS_TEST_TMPDIR/jq_args.log"
  : >"$VAULT_EXEC_LOG"
  : >"$JQ_ARGS_LOG"

  jq() {
    printf '%s\n' "$@" >"$JQ_ARGS_LOG"
    cat >/dev/null
    return 0
  }

  _vault_login() { VAULT_LOGIN_CALLED=1; }
  _vault_exec() {
    local ns="$1" cmd="$2" release="$3"
    printf '%s\n' "$cmd" >>"$VAULT_EXEC_LOG"
    if [[ "$cmd" == "vault secrets list -format=json" ]]; then
      printf '{"pki/":{"type":"pki"}}\n'
    fi
    return 0
  }

  export -f jq
  export -f _vault_login
  export -f _vault_exec

  _vault_enable_pki custom-ns custom-release custom-path
  status=$?

  [ "$status" -eq 0 ]
  [ "$VAULT_LOGIN_CALLED" -eq 0 ]
  read_lines "$VAULT_EXEC_LOG" exec_log
  local expected_enable="vault secrets enable -path=custom-path pki"
  local expected_tune="vault secrets tune -max-lease-ttl=${VAULT_PKI_MAX_TTL:-87600h} custom-path"
  [[ "${exec_log[*]}" != *"${expected_enable}"* ]]
  [[ "${exec_log[*]}" == *"${expected_tune}"* ]]
  read_lines "$JQ_ARGS_LOG" jq_args
  [[ "${jq_args[*]}" == "-e --arg PATH custom-path/ has(\$PATH) and .[\$PATH].type == \"pki\"" ]]
}

@test "_vault_pki_issue_tls_secret forwards overrides to secret issuance" {
  : >"$KUBECTL_LOG"

  _is_vault_pki_ready() { return 0; }
  _vault_issue_pki_tls_secret() {
    VAULT_ISSUE_ARGS=("$@")
    _kubectl --no-exit -n "$1" echo "vault_issue_called"
  }

  export -f _is_vault_pki_ready
  export -f _vault_issue_pki_tls_secret

  VAULT_PKI_ISSUE_SECRET=1
  export VAULT_PKI_ISSUE_SECRET

  _vault_pki_issue_tls_secret custom-ns custom-release custom-path custom-role \
    custom.host custom-secret-ns custom-secret-name
  status=$?

  [ "$status" -eq 0 ]
  [ "${VAULT_ISSUE_ARGS[0]}" = "custom-ns" ]
  [ "${VAULT_ISSUE_ARGS[1]}" = "custom-release" ]
  [ "${VAULT_ISSUE_ARGS[2]}" = "custom-path" ]
  [ "${VAULT_ISSUE_ARGS[3]}" = "custom-role" ]
  [ "${VAULT_ISSUE_ARGS[4]}" = "custom.host" ]
  [ "${VAULT_ISSUE_ARGS[5]}" = "custom-secret-ns" ]
  [ "${VAULT_ISSUE_ARGS[6]}" = "custom-secret-name" ]

  read_lines "$KUBECTL_LOG" kubectl_calls
  [ "${kubectl_calls[0]}" = "-n custom-ns echo vault_issue_called" ]
}

@test "_vault_issue_pki_tls_secret revokes existing certificate" {
  local cert_file="$BATS_TEST_TMPDIR/existing.crt"
  local key_file="$BATS_TEST_TMPDIR/existing.key"
  openssl req -x509 -nodes -newkey rsa:2048 \
    -keyout "$key_file" -out "$cert_file" -days 1 \
    -subj "/CN=jenkins.example" -set_serial 0xBCDA >/dev/null 2>&1
  local expected_serial
  expected_serial=$(_vault_pki_extract_certificate_serial "$cert_file")

  local cert_b64
  cert_b64=$(base64 <"$cert_file" | tr -d '\n')
  local secret_json="$BATS_TEST_TMPDIR/secret.json"
  cat <<JSON >"$secret_json"
{"data":{"tls.crt":"$cert_b64"}}
JSON

  local kube_log="$BATS_TEST_TMPDIR/kubectl-existing.log"
  local vault_log="$BATS_TEST_TMPDIR/vault-existing.log"
  : >"$kube_log"
  : >"$vault_log"

  _kubectl() {
    echo "$*" >>"$KUBE_LOG"
    if [[ "$1" == "-n" && "$3" == "get" && "$4" == "secret" ]]; then
      cat "$SECRET_JSON_PATH"
      return 0
    elif [[ "$1" == "apply" && "$2" == "-f" ]]; then
      return 0
    fi
    return 0
  }

  _vault_exec() {
    local cmd="$2"
    echo "$cmd" >>"$VAULT_LOG"
    if [[ "$cmd" == "vault write -format=json pki/issue/jenkins"* ]]; then
      printf '{"data":{"certificate":"NEW_CERT","private_key":"NEW_KEY","issuing_ca":"NEW_CA"}}\n'
    fi
    return 0
  }

  export -f _kubectl
  export -f _vault_exec

  KUBE_LOG="$kube_log"
  VAULT_LOG="$vault_log"
  SECRET_JSON_PATH="$secret_json"
  export KUBE_LOG VAULT_LOG SECRET_JSON_PATH

  _vault_issue_pki_tls_secret

  read_lines "$vault_log" vault_calls
  local revoke_cmd="vault write pki/revoke serial_number=${expected_serial}"
  [[ "${vault_calls[*]}" == *"${revoke_cmd}"* ]]
}

@test "_vault_issue_pki_tls_secret skips revoke when secret missing" {
  local kube_log="$BATS_TEST_TMPDIR/kubectl-missing.log"
  local vault_log="$BATS_TEST_TMPDIR/vault-missing.log"
  : >"$kube_log"
  : >"$vault_log"

  _kubectl() {
    echo "$*" >>"$KUBE_LOG"
    if [[ "$1" == "-n" && "$3" == "get" && "$4" == "secret" ]]; then
      return 1
    elif [[ "$1" == "apply" && "$2" == "-f" ]]; then
      return 0
    fi
    return 0
  }

  _vault_exec() {
    local cmd="$2"
    echo "$cmd" >>"$VAULT_LOG"
    if [[ "$cmd" == "vault write -format=json pki/issue/jenkins"* ]]; then
      printf '{"data":{"certificate":"NEW_CERT","private_key":"NEW_KEY","issuing_ca":"NEW_CA"}}\n'
    fi
    return 0
  }

  export -f _kubectl
  export -f _vault_exec

  KUBE_LOG="$kube_log"
  VAULT_LOG="$vault_log"
  export KUBE_LOG VAULT_LOG

  _vault_issue_pki_tls_secret

  read_lines "$vault_log" vault_calls
  local revoke_cmd="vault write pki/revoke serial_number="
  [[ "${vault_calls[*]}" != *"${revoke_cmd}"* ]]
}

@test "_vault_post_revoke_request skips revoke when cert is already gone" {
  local vault_log="$BATS_TEST_TMPDIR/vault-post-revoke.log"
  : >"$vault_log"

  _vault_exec() {
    local args=("$@")
    local cmd="${args[*]}"
    echo "$cmd" >>"$VAULT_LOG"
    if [[ "$cmd" == *"vault read -format=json pki/cert/"* ]]; then
      return 1
    fi
    return 0
  }

  export -f _vault_exec

  VAULT_LOG="$vault_log"
  export VAULT_LOG

  run _vault_post_revoke_request POST pki/revoke '{"serial_number":"AB:CD"}' secrets vault
  [ "$status" -eq 0 ]

  read_lines "$vault_log" vault_calls
  [[ "${vault_calls[*]}" == *"vault read -format=json pki/cert/ABCD"* ]]
  [[ "${vault_calls[*]}" != *"vault write pki/revoke serial_number=AB:CD"* ]]
}

@test "Full deployment" {
  _vault_ns_ensure() { CALLS+=("_vault_ns_ensure"); }
  _vault_repo_setup() { CALLS+=("_vault_repo_setup"); }
  _deploy_vault_ha() { CALLS+=("_deploy_vault_ha"); }
  _vault_bootstrap_ha() { CALLS+=("_vault_bootstrap_ha"); }
  _enable_kv2_k8s_auth() { CALLS+=("_enable_kv2_k8s_auth"); }
  _vault_seed_ldap_service_accounts() { CALLS+=("_vault_seed_ldap_service_accounts"); }
  _vault_setup_pki() { CALLS+=("_vault_setup_pki"); }

  export -f _vault_ns_ensure
  export -f _vault_repo_setup
  export -f _deploy_vault_ha
  export -f _vault_bootstrap_ha
  export -f _enable_kv2_k8s_auth
  export -f _vault_seed_ldap_service_accounts
  export -f _vault_setup_pki

  deploy_vault sample-ns
  [ "$?" -eq 0 ]
  expected=(deploy_eso _vault_ns_ensure _vault_repo_setup _deploy_vault_ha _vault_bootstrap_ha _enable_kv2_k8s_auth _vault_seed_ldap_service_accounts _vault_setup_pki)
  [ "${#CALLS[@]}" -eq "${#expected[@]}" ]
  for i in "${!expected[@]}"; do
    [ "${CALLS[$i]}" = "${expected[$i]}" ]
  done
}

@test "_vault_seed_ldap_service_accounts seeds secret and policy when missing" {
  EXEC_LOG="$BATS_TEST_TMPDIR/seed-exec.log"
  STREAM_LOG="$BATS_TEST_TMPDIR/seed-stream.log"
  : >"$EXEC_LOG"
  : >"$STREAM_LOG"

  _vault_login() { printf '%s\n' "_vault_login" >>"$EXEC_LOG"; }
  _vault_exec() {
    local args=("$@")
    printf '%s\n' "${args[*]}" >>"$EXEC_LOG"
    local joined=" ${args[*]} "
    if [[ "$joined" == *" vault kv get "* ]]; then
      return 1
    fi
    return 0
  }
  _vault_exec_stream() {
    local input=""
    if [[ " $* " == *" --stdin "* ]]; then
      input=$(cat)
    fi
    printf '%s\n%s\n' "$*" "$input" >>"$STREAM_LOG"
    return 0
  }
  _info() { :; }
  _err() { echo "$*" >&2; return 1; }
  _no_trace() { "$@"; }

  export -f _vault_login
  export -f _vault_exec
  export -f _vault_exec_stream
  export -f _info
  export -f _err
  export -f _no_trace

  run _vault_seed_ldap_service_accounts vault sample
  [ "$status" -eq 0 ]
  exec_output=$(cat "$EXEC_LOG")
  stream_output=$(cat "$STREAM_LOG")
  [[ "$stream_output" == *vault\ kv\ put* ]]
  [[ "$stream_output" == *'"password"'* ]]
  [[ "$stream_output" == *vault\ policy\ write* ]]
}

@test "_vault_bootstrap_ha uses release selector and unseals listed pods" {
  TEST_NS="custom-ns"
  TEST_RELEASE="custom-release"
  TEST_POD="${TEST_RELEASE}-0"
  TEST_POD_RESOURCE="pod/${TEST_POD}"
  : >"$KUBECTL_LOG"

  _is_vault_deployed() { return 0; }
  _run_command() { return 1; }
  _no_trace() { "$@"; }
  _info() { :; }
  _warn() { :; }
  _is_vault_health() { return 0; }
  _vault_portforward_help() { :; }

  export -f _is_vault_deployed
  export -f _run_command
  export -f _no_trace
  export -f _info
  export -f _warn
  export -f _is_vault_health
  export -f _vault_portforward_help

  _kubectl() {
    while [[ $# -gt 0 ]]; do
      case "$1" in
        --no-exit|--quiet|--prefer-sudo|--require-sudo) shift ;;
        --) shift; break ;;
        *) break ;;
      esac
    done
    local cmd="$*"
    echo "$cmd" >>"$KUBECTL_LOG"
    case "$cmd" in
      "wait -n ${TEST_NS} --for=condition=Podscheduled ${TEST_POD_RESOURCE} --timeout=120s")
        return 0 ;;
      "-n ${TEST_NS} get pod ${TEST_POD} -o jsonpath={.status.phase}")
        echo "Running"
        return 0 ;;
      "-n ${TEST_NS} exec -i ${TEST_POD} -- vault status -format json")
        echo '{"initialized": false}'
        return 0 ;;
      "-n ${TEST_NS} exec -i ${TEST_POD} "*"-- sh -c cat /tmp/k3dm-vault-init.rc"*)
        echo 0
        return 0 ;;
      "-n ${TEST_NS} exec -i ${TEST_POD} "*"-- sh -c cat /tmp/k3dm-vault-init.json"*)
        printf '{"root_token":"root","unseal_keys_b64":["key"]}\n'
        return 0 ;;
      "-n ${TEST_NS} create -f -")
        return 0 ;;
      "-n ${TEST_NS} get pod -l app.kubernetes.io/name=vault,app.kubernetes.io/instance=${TEST_RELEASE} -o name")
        echo "pod/${TEST_POD}"
        return 0 ;;
      "-n ${TEST_NS} exec -i ${TEST_POD} "*"sh -lc read -r SHARD"*)
        return 0 ;;
      *)
        return 0 ;;
    esac
  }
  export -f _kubectl

  run _vault_bootstrap_ha "$TEST_NS" "$TEST_RELEASE"
  [ "$status" -eq 0 ]

  read_lines "$KUBECTL_LOG" kubectl_calls
  expected_patterns=(
    "-n ${TEST_NS} get pod ${TEST_POD}"
    "vault operator init"
    "-n ${TEST_NS} get pod -l app.kubernetes.io/name=vault,app.kubernetes.io/instance=${TEST_RELEASE}"
  )

  for expected in "${expected_patterns[@]}"; do
    call_found=0
    for call in "${kubectl_calls[@]}"; do
      local normalized="${call/-c vault /}"
      if [[ "$normalized" == "$expected" ]] || [[ "$normalized" == *"$expected"* ]]; then
        call_found=1
        break
      fi
    done
    if [[ "$call_found" -ne 1 ]]; then
      printf 'kubectl calls:\n' >&2
      printf '%s\n' "${kubectl_calls[@]}" >&2
    fi
    [ "$call_found" -eq 1 ]
  done
}

@test "_vault_bootstrap_ha errors when vault health check fails" {
  setup_vault_bootstrap_stubs

  ERR_LOG="$BATS_TEST_TMPDIR/err.log"
  INFO_LOG="$BATS_TEST_TMPDIR/info.log"
  PORT_LOG="$BATS_TEST_TMPDIR/port.log"
  : >"$ERR_LOG"
  : >"$INFO_LOG"
  : >"$PORT_LOG"

  _err() { printf '%s\n' "$*" >>"$ERR_LOG"; exit 1; }
  _info() { printf '%s\n' "$*" >>"$INFO_LOG"; }
  _is_vault_health() { _info "return code: 503"; return 1; }
  _vault_portforward_help() { echo called >>"$PORT_LOG"; }

  export -f _err
  export -f _info
  export -f _is_vault_health
  export -f _vault_portforward_help

  run _vault_bootstrap_ha "$TEST_NS" "$TEST_RELEASE"
  if [ "$status" -eq 0 ]; then
    echo "expected failure but got success" >&2
  fi
  [ "$status" -ne 0 ]

  read_lines "$ERR_LOG" err_messages
  read_lines "$INFO_LOG" info_messages
  read_lines "$PORT_LOG" port_calls

  [ "${#port_calls[@]}" -eq 0 ]
  [ "${#err_messages[@]}" -eq 1 ]
  [[ "${err_messages[0]}" == *"vault not healthy after init/unseal"* ]]
  for msg in "${info_messages[@]}"; do
    [[ "$msg" != "[vault] vault is ready to serve" ]]
  done
}

@test "_vault_bootstrap_ha reports ready when health check succeeds" {
  setup_vault_bootstrap_stubs

  INFO_LOG="$BATS_TEST_TMPDIR/info.log"
  PORT_LOG="$BATS_TEST_TMPDIR/port.log"
  ERR_LOG="$BATS_TEST_TMPDIR/err.log"
  : >"$INFO_LOG"
  : >"$PORT_LOG"
  : >"$ERR_LOG"

  _info() { printf '%s\n' "$*" >>"$INFO_LOG"; }
  _is_vault_health() { _info "return code: 200"; return 0; }
  _err() { printf '%s\n' "$*" >>"$ERR_LOG"; exit 1; }
  _vault_portforward_help() { echo called >>"$PORT_LOG"; }
  _vault_login() { _info "_vault_login called"; }

  export -f _info
  export -f _is_vault_health
  export -f _err
  export -f _vault_portforward_help
  export -f _vault_login

  run _vault_bootstrap_ha "$TEST_NS" "$TEST_RELEASE"
  if [ "$status" -ne 0 ]; then
    echo "expected success but got failure" >&2
  fi
  [ "$status" -eq 0 ]

  read_lines "$ERR_LOG" err_messages
  read_lines "$PORT_LOG" port_calls
  read_lines "$INFO_LOG" info_messages

  [ "${#err_messages[@]}" -eq 0 ]
  [ "${#port_calls[@]}" -eq 1 ]

  ready_found=0
  for msg in "${info_messages[@]}"; do
    if [[ "$msg" == "[vault] vault is ready to serve" ]]; then
      ready_found=1
    fi
  done
  [ "$ready_found" -eq 1 ]
}

@test "_vault_is_sealed returns 0 when Vault is sealed" {
  TEST_NS="vault-test"
  TEST_RELEASE="vault"

  _vault_exec() {
    # Skip flags and return sealed status
    while [[ "$1" == --* ]]; do shift; done
    echo '{"sealed": true}'
  }
  _vault_parse_sealed_from_status() {
    echo "true"
  }
  export -f _vault_exec
  export -f _vault_parse_sealed_from_status

  if _vault_is_sealed "$TEST_NS" "$TEST_RELEASE"; then
    # Function returned 0 (true/sealed)
    :
  else
    fail "Expected _vault_is_sealed to return 0 (sealed) but it didn't"
  fi
}

@test "_vault_is_sealed returns 1 when Vault is unsealed" {
  TEST_NS="vault-test"
  TEST_RELEASE="vault"

  _vault_exec() {
    # Skip flags and return unsealed status
    while [[ "$1" == --* ]]; do shift; done
    echo '{"sealed": false}'
  }
  _vault_parse_sealed_from_status() {
    echo "false"
  }
  export -f _vault_exec
  export -f _vault_parse_sealed_from_status

  run _vault_is_sealed "$TEST_NS" "$TEST_RELEASE"
  [ "$status" -eq 1 ]  # Should return 1 for unsealed
}

@test "_vault_is_sealed returns 2 when status cannot be determined" {
  TEST_NS="vault-test"
  TEST_RELEASE="vault"

  _vault_exec() {
    # Skip flags and return empty (simulating connection failure)
    while [[ "$1" == --* ]]; do shift; done
    echo ""
  }
  export -f _vault_exec

  run _vault_is_sealed "$TEST_NS" "$TEST_RELEASE"
  [ "$status" -eq 2 ]  # Returns 2 when unknown
}

@test "_vault_plan_report surfaces missing components" {
  KUBECTL_EXIT_CODES=(1 1)
  HELM_EXIT_CODES=(1)
  run _vault_plan_report plan-ns plan-release 0.30.1
  [ "$status" -eq 0 ]
  [[ "$output" == *"[TODO] External Secrets Operator missing"* ]]
  [[ "$output" == *"[TODO] Namespace plan-ns missing"* ]]
  [[ "$output" == *"[TODO] Helm release plan-release not found"* ]]
  [[ "$output" == *"[WARN] Skipping downstream checks"* ]]
}

@test "_vault_plan_report reports success when Vault ready" {
  KUBECTL_EXIT_CODES=()
  HELM_EXIT_CODES=()
  _vault_exec() {
    local ns cmd release
    while [[ "$1" == --* ]]; do
      shift
    done
    ns="$1"
    cmd="$2"
    release="$3"
    case "$cmd" in
      "vault status -format=json"*)
        printf '{"initialized":true,"sealed":false}'
        return 0
        ;;
      vault\ kv\ get*)
        return 0
        ;;
      *)
        return 0
        ;;
    esac
  }
  _vault_policy_exists() { return 0; }
  _is_vault_pki_mounted() { return 0; }
  export -f _vault_exec
  export -f _vault_policy_exists
  export -f _is_vault_pki_mounted
  run _vault_plan_report secrets vault 0.30.1
  [ "$status" -eq 0 ]
  [[ "$output" == *"[OK] External Secrets Operator present"* ]]
  [[ "$output" == *"[OK] Namespace secrets exists"* ]]
  [[ "$output" == *"[OK] Helm release vault installed"* ]]
  [[ "$output" == *"[OK] Vault initialized and unsealed"* ]]
  [[ "$output" == *"[OK] ESO Kubernetes auth policies present"* ]]
  [[ "$output" == *"[OK] LDAP service account secret"* ]]
  [[ "$output" == *"[OK] PKI mount"* ]]
}

setup_app_auth_kubectl_stub() {
  export HOME="$BATS_TEST_TMPDIR/home"
  mkdir -p "$HOME" "$BATS_TEST_TMPDIR/bin"
  export APP_AUTH_LOG="$BATS_TEST_TMPDIR/app-auth-kubectl.log"
  export APP_AUTH_CA="$BATS_TEST_TMPDIR/ca.crt"
  printf 'test CA\n' > "$APP_AUTH_CA"
  export PATH="$BATS_TEST_TMPDIR/bin:$PATH"
  cat > "$BATS_TEST_TMPDIR/bin/kubectl" <<'STUB'
#!/usr/bin/env bash
printf 'KUBECONFIG=%s argv=' "${KUBECONFIG:-}" >> "$APP_AUTH_LOG"
printf '<%s>' "$@" >> "$APP_AUTH_LOG"
printf '\n' >> "$APP_AUTH_LOG"
if [[ "${1:-}" == --kubeconfig ]]; then
  [[ "$2" != *:* ]] || exit 1
  shift 2
fi
case "$*" in
  *current-context*) printf 'previous' ;;
  *use-context*) ;;
  *context.cluster*) [[ "${APP_AUTH_MISSING:-false}" == true ]] || printf 'app-cluster' ;;
  *cluster.server*) [[ "${APP_AUTH_MISSING:-false}" == true ]] || printf 'https://app.example' ;;
  *certificate-authority-data*) ;;
  *certificate-authority*) printf '%s' "$APP_AUTH_CA" ;;
esac
exit 0
STUB
  chmod +x "$BATS_TEST_TMPDIR/bin/kubectl"
  configure_vault_app_auth() {
    printf '%s %s\n' "$APP_CLUSTER_API_URL" "$APP_CLUSTER_CA_CERT_PATH" > "$BATS_TEST_TMPDIR/configured"
  }
}

@test "vault: kubeconfig list resolves app auth and never uses the single-file flag" {
  setup_app_auth_kubectl_stub
  export KUBECONFIG="$HOME/a:$HOME/b:$HOME/c"
  export HUB_VAULT_USE_BRIDGE=0
  run configure_vault_app_auth_for_context app
  [ "$status" -eq 0 ]
  [ -f "$BATS_TEST_TMPDIR/configured" ]
  grep -F "https://app.example $APP_AUTH_CA" "$BATS_TEST_TMPDIR/configured"
  [ "$(wc -l < "$APP_AUTH_LOG" | tr -d ' ')" -eq 7 ]
  run grep -F -- '<--kubeconfig>' "$APP_AUTH_LOG"
  [ "$status" -eq 1 ]
  [ "$(grep -Fc "KUBECONFIG=$KUBECONFIG argv=" "$APP_AUTH_LOG")" -eq 7 ]
}

@test "vault: single kubeconfig retains the kubectl flag" {
  setup_app_auth_kubectl_stub
  run configure_vault_app_auth_for_context app "$HOME/config"
  [ "$status" -eq 0 ]
  [ -f "$BATS_TEST_TMPDIR/configured" ]
  [ "$(grep -Fc "<--kubeconfig><$HOME/config>" "$APP_AUTH_LOG")" -eq 4 ]
}

@test "vault: missing app context warns and honors required auth" {
  setup_app_auth_kubectl_stub
  export KUBECONFIG="$HOME/a:$HOME/b:$HOME/c" APP_AUTH_MISSING=true
  run configure_vault_app_auth_for_context missing
  [ "$status" -eq 0 ]
  [[ "$output" == *"no API server for context 'missing' — skipping app-cluster Vault auth"* ]]
  [ ! -f "$BATS_TEST_TMPDIR/configured" ]
  export APP_VAULT_AUTH_REQUIRED=true
  run configure_vault_app_auth_for_context missing
  [ "$status" -eq 1 ]
  [[ "$output" == *"no API server for context 'missing' — skipping app-cluster Vault auth"* ]]
}
