#!/usr/bin/env bats

setup() {
  source "${BATS_TEST_DIRNAME}/../test_helpers.bash"
  init_test_env
  source "${BATS_TEST_DIRNAME}/../python_yaml.bash"
  source "${ARGOCD_PLUGIN_SOURCE:-${BATS_TEST_DIRNAME}/../../plugins/argocd.sh}"
}

@test "browser TLS defaults to the k3s-aws provider-scoped state dir" {
  export HOME="${BATS_TEST_TMPDIR}/home"
  unset ARGOCD_BROWSER_TLS_DIR ARGOCD_BROWSER_TLS_CERT_FILE ARGOCD_BROWSER_TLS_KEY_FILE ARGOCD_BROWSER_TLS_CA_FILE
  export CLUSTER_PROVIDER="k3s-aws"
  source "${BATS_TEST_DIRNAME}/../../plugins/argocd.sh"
  local expected_dir
  expected_dir="$(_acg_provider_state_dir "k3s-aws")/argocd-browser-https-tls"
  [ "$ARGOCD_BROWSER_TLS_DIR" = "$expected_dir" ]
}

@test "browser TLS dirs differ between k3s-aws and k3s-hostinger" {
  export HOME="${BATS_TEST_TMPDIR}/home"
  unset ARGOCD_BROWSER_TLS_DIR ARGOCD_BROWSER_TLS_CERT_FILE ARGOCD_BROWSER_TLS_KEY_FILE ARGOCD_BROWSER_TLS_CA_FILE
  export CLUSTER_PROVIDER="k3s-aws"
  source "${BATS_TEST_DIRNAME}/../../plugins/argocd.sh"
  local aws_dir="$ARGOCD_BROWSER_TLS_DIR"
  unset ARGOCD_BROWSER_TLS_DIR ARGOCD_BROWSER_TLS_CERT_FILE ARGOCD_BROWSER_TLS_KEY_FILE ARGOCD_BROWSER_TLS_CA_FILE
  export CLUSTER_PROVIDER="k3s-hostinger"
  source "${BATS_TEST_DIRNAME}/../../plugins/argocd.sh"
  [ "$ARGOCD_BROWSER_TLS_DIR" != "$aws_dir" ]
}

@test "explicit browser TLS dir overrides the provider-scoped default" {
  export HOME="${BATS_TEST_TMPDIR}/home"
  export CLUSTER_PROVIDER="k3s-aws"
  export ARGOCD_BROWSER_TLS_DIR="/tmp/custom"
  unset ARGOCD_BROWSER_TLS_CERT_FILE ARGOCD_BROWSER_TLS_KEY_FILE ARGOCD_BROWSER_TLS_CA_FILE
  source "${BATS_TEST_DIRNAME}/../../plugins/argocd.sh"
  [ "$ARGOCD_BROWSER_TLS_DIR" = "/tmp/custom" ]
}

@test "browser TLS files are inside the selected directory" {
  export HOME="${BATS_TEST_TMPDIR}/home"
  unset ARGOCD_BROWSER_TLS_DIR ARGOCD_BROWSER_TLS_CERT_FILE ARGOCD_BROWSER_TLS_KEY_FILE ARGOCD_BROWSER_TLS_CA_FILE
  export CLUSTER_PROVIDER="k3s-hostinger"
  source "${BATS_TEST_DIRNAME}/../../plugins/argocd.sh"
  [[ "$ARGOCD_BROWSER_TLS_CERT_FILE" == "$ARGOCD_BROWSER_TLS_DIR/"* ]]
  [[ "$ARGOCD_BROWSER_TLS_KEY_FILE" == "$ARGOCD_BROWSER_TLS_DIR/"* ]]
  [[ "$ARGOCD_BROWSER_TLS_CA_FILE" == "$ARGOCD_BROWSER_TLS_DIR/"* ]]
}

@test "deploy_argocd --help shows usage" {
  run deploy_argocd --help
  [ "$status" -eq 0 ]
  [[ "$output" == *"Usage: deploy_argocd"* ]]
}

@test "ArgoCD credential rotator is namespaced and least privilege" {
  local manifest="${BATS_TEST_DIRNAME}/../../etc/argocd/platform-ops/argocd-credential-rotator.yaml"
  run grep -F -- 'kind: CronJob' "${manifest}"
  [ "$status" -eq 0 ]
  run grep -F -- 'namespace: cicd' "${manifest}"
  [ "$status" -eq 0 ]
  run grep -F -- 'resourceNames: ["argocd-secret"]' "${manifest}"
  [ "$status" -eq 0 ]
  run grep -F -- 'resourceNames: ["argocd-admin-secret"]' "${manifest}"
  [ "$status" -eq 0 ]
  run grep -F -- 'image: docker.io/alpine/k8s:1.33.13@sha256:e521cee1f1cb8699bc6e906b4ce6fe50e84addae97f52d5dcf05d3974002ac26' "${manifest}"
  [ "$status" -eq 0 ]
  run grep -F -- 'schedule: "0 0 1 * *"' "${manifest}"
  [ "$status" -eq 0 ]
  run grep -F -- 'argocd account bcrypt' "${manifest}"
  [ "$status" -eq 0 ]
  run grep -F -- 'cluster-admin' "${manifest}"
  [ "$status" -ne 0 ]
}

@test "ArgoCD rotator bcrypt is runtime-correct and pod excludes istio sidecar" {
  local manifest="${BATS_TEST_DIRNAME}/../../etc/argocd/platform-ops/argocd-credential-rotator.yaml"
  # newline-fed stdin (no trailing newline → argocd account bcrypt fatal EOF)
  run grep -F -- "printf '%s\\n' \"\$new\"" "${manifest}"
  [ "$status" -eq 0 ]
  # strip the 'Password: ' prompt argocd prints to stdout (else the hash is malformed)
  run grep -F -- "sed 's/^Password: //'" "${manifest}"
  [ "$status" -eq 0 ]
  # never pass the password via argv (OWASP A02)
  run grep -F -- 'account bcrypt --password' "${manifest}"
  [ "$status" -ne 0 ]
  # CronJob in cicd (istio-injection=enabled) must opt the pod out of the sidecar mesh
  run grep -F -- 'sidecar.istio.io/inject: "false"' "${manifest}"
  [ "$status" -eq 0 ]
}

@test "deploy_argocd skips when CLUSTER_ROLE=app" {
  CLUSTER_ROLE=app run deploy_argocd
  [ "$status" -eq 0 ]
  [[ "$output" == *"CLUSTER_ROLE=app"* ]]
}

@test "deploy_argocd_bootstrap --help shows usage" {
  run deploy_argocd_bootstrap -h
  [ "$status" -eq 0 ]
  [[ "$output" == *"Usage: deploy_argocd_bootstrap"* ]]
}

@test "deploy_argocd_bootstrap no-ops when skipping all resources" {
  : > "$KUBECTL_LOG"
  run deploy_argocd_bootstrap --skip-applicationsets --skip-appproject
  [ "$status" -eq 0 ]
  read_lines "$KUBECTL_LOG" calls
  [ "${calls[0]}" = "get ns cicd" ]
  [ "${calls[1]}" = "-n cicd get deployment argocd-server" ]
}

@test "deploy_argocd_applicationsets --help shows usage" {
  run deploy_argocd_applicationsets --help
  [ "$status" -eq 0 ]
  [[ "$output" == *"Usage: deploy_argocd_applicationsets"* ]]
}

@test "deploy_argocd_applicationsets reapplies then verifies the values-branch pin" {
  _argocd_deploy_applicationsets() { echo "REAPPLY"; K3D_MANAGER_BRANCH="test-branch"; export K3D_MANAGER_BRANCH; }
  argocd_check_values_branch() { echo "VERIFY:$1"; }
  run deploy_argocd_applicationsets
  [ "$status" -eq 0 ]
  [[ "$output" == *"REAPPLY"* ]]
  [[ "$output" == *"VERIFY:test-branch"* ]]
}

@test "deploy_argocd_applicationsets --no-verify skips the values-branch check" {
  _argocd_deploy_applicationsets() { echo "REAPPLY"; }
  argocd_check_values_branch() { echo "VERIFY-SHOULD-NOT-RUN"; }
  run deploy_argocd_applicationsets --no-verify
  [ "$status" -eq 0 ]
  [[ "$output" == *"REAPPLY"* ]]
  [[ "$output" != *"VERIFY-SHOULD-NOT-RUN"* ]]
}

@test "deploy_argocd_applicationsets rejects unknown options" {
  run deploy_argocd_applicationsets --bogus
  [ "$status" -ne 0 ]
  [[ "$output" == *"Unknown option"* ]]
}

@test "_argocd_bootstrap_is_ready returns 0 when AppProject and required ApplicationSets exist" {
  : > "$KUBECTL_LOG"
  KUBECTL_EXIT_CODES=()
  run _argocd_bootstrap_is_ready
  [ "$status" -eq 0 ]
  read_lines "$KUBECTL_LOG" calls
  [ "${calls[0]}" = "-n cicd get appproject/platform" ]
  [ "${calls[1]}" = "-n cicd get applicationset/demo-rollout" ]
  [ "${calls[2]}" = "-n cicd get applicationset/services-git" ]
  [ "${#calls[@]}" -eq 3 ]
}

@test "_argocd_bootstrap_is_ready returns 1 when an ApplicationSet is missing" {
  : > "$KUBECTL_LOG"
  KUBECTL_EXIT_CODES=(0 0 1)
  run _argocd_bootstrap_is_ready
  [ "$status" -eq 1 ]
  read_lines "$KUBECTL_LOG" calls
  [ "${calls[0]}" = "-n cicd get appproject/platform" ]
  [ "${calls[1]}" = "-n cicd get applicationset/demo-rollout" ]
  [ "${calls[2]}" = "-n cicd get applicationset/services-git" ]
}

@test "app clusters get no ArgoCD of their own" {
  local appsets="${BATS_TEST_DIRNAME}/../../etc/argocd/applicationsets"
  run ! grep -l 'chart: argo-cd' "${appsets}"/*.yaml
  [ "$status" -eq 1 ]
  run grep -l 'kind: ApplicationSet' "${appsets}"/*.yaml
  [ "$status" -eq 0 ]
  [[ "$output" == *"services-git.yaml"* ]]
}

@test "_argocd_ensure_logged_in uses plaintext non-interactive login" {
  : > "$KUBECTL_LOG"
  : > "$ARGOCD_LOG"
  : > "$BATS_TEST_TMPDIR/argocd.stdin"
  curl() { return 1; }
  sleep() { :; }
  argocd() {
    printf '%s\0' "$@" >>"$ARGOCD_LOG"
    if [[ "${1:-}" == account ]]; then return 1; fi
    [[ "${1:-}" == login ]] || return 2
    local arg
    for arg in "$@"; do
      case "$arg" in
        localhost:8080|--username|admin|--plaintext|--skip-test-tls|--insecure|--grpc-web) ;;
        -*) return 2 ;;
      esac
    done
    local pass
    IFS= read -r pass || return 3
    printf '%s\n' "$pass" >"$BATS_TEST_TMPDIR/argocd.stdin"
    [ "$pass" = fake-pass ]
  }
  export -f curl sleep argocd
  run _argocd_ensure_logged_in
  [ "$status" -eq 0 ] || return 1
  grep -Fx "get secret argocd-initial-admin-secret -n cicd -o jsonpath={.data.password}" "$KUBECTL_LOG" >/dev/null || return 1
  grep -Fx "port-forward svc/argocd-server -n cicd 8080:443" "$KUBECTL_LOG" >/dev/null || return 1
  [ "$(cat "$BATS_TEST_TMPDIR/argocd.stdin")" = fake-pass ] || return 1
  [ "$(wc -c <"$BATS_TEST_TMPDIR/argocd.stdin" | tr -d ' ')" -eq 10 ] || return 1
  if tr '\0' ' ' <"$ARGOCD_LOG" | grep -F fake-pass >/dev/null; then return 1; fi
  tr '\0' ' ' <"$ARGOCD_LOG" >"$BATS_TEST_TMPDIR/argocd.args"
  grep -F "login localhost:8080 --username admin --plaintext --skip-test-tls --insecure --grpc-web" "$BATS_TEST_TMPDIR/argocd.args" >/dev/null || return 1
}

@test "_argocd_wait_for_local_port_forward returns 0 when healthz is reachable" {
  local port_forward_log="${BATS_TEST_TMPDIR}/argocd-pf.log"
  : > "$port_forward_log"
  curl() { return 0; }
  sleep() { return 0; }
  export -f curl sleep
  run _argocd_wait_for_local_port_forward "$port_forward_log" 1
  [ "$status" -eq 0 ]
}

@test "_argocd_wait_for_local_port_forward returns 1 when healthz never becomes reachable" {
  local port_forward_log="${BATS_TEST_TMPDIR}/argocd-pf.log"
  printf 'port-forward boom\n' > "$port_forward_log"
  curl() { return 1; }
  sleep() { return 0; }
  export -f curl sleep
  run _argocd_wait_for_local_port_forward "$port_forward_log" 1
  [ "$status" -eq 1 ]
  [[ "$output" == *"Argo CD did not become reachable on localhost:8080"* ]]
  [[ "$output" == *"port-forward boom"* ]]
}

@test "_argocd_write_port_forward_wrapper includes a self-healing loop" {
  run declare -F _argocd_write_port_forward_wrapper
  [ "$status" -eq 0 ]
  run grep -Eq 'template_path=.*port-forward-wrapper\.sh\.tmpl' "$BATS_TEST_DIRNAME/../../lib/port_forward_wrapper.sh"
  [ "$status" -eq 0 ]
  run grep -F 'healthz did not become reachable — restarting' "$BATS_TEST_DIRNAME/../../etc/argocd/port-forward-wrapper.sh.tmpl"
  [ "$status" -eq 0 ]
  run grep -F 'healthz lost — restarting' "$BATS_TEST_DIRNAME/../../etc/argocd/port-forward-wrapper.sh.tmpl"
  [ "$status" -eq 0 ]
  run grep -Fq -- 'still in use — clearing stale listener' "$BATS_TEST_DIRNAME/../../etc/argocd/port-forward-wrapper.sh.tmpl"
  [ "$status" -eq 0 ]
  run grep -F 'STARTUP_TIMEOUT=${STARTUP_TIMEOUT}' "$BATS_TEST_DIRNAME/../../etc/argocd/port-forward-wrapper.sh.tmpl"
  [ "$status" -eq 0 ]
  run grep -F 'HEALTH_FAILURE_THRESHOLD=6' "$BATS_TEST_DIRNAME/../../etc/argocd/port-forward-wrapper.sh.tmpl"
  [ "$status" -eq 0 ]
  run grep -F 'RESTART_DELAY=2' "$BATS_TEST_DIRNAME/../../etc/argocd/port-forward-wrapper.sh.tmpl"
  [ "$status" -eq 0 ]
  run grep -F 'ADDRESS=${ADDRESS}' "$BATS_TEST_DIRNAME/../../etc/argocd/port-forward-wrapper.sh.tmpl"
  [ "$status" -eq 0 ]
  run grep -F 'LOG_TAG=${LOG_TAG}' "$BATS_TEST_DIRNAME/../../etc/argocd/port-forward-wrapper.sh.tmpl"
  [ "$status" -eq 0 ]
  run grep -Fq -- 'healthz check failed' "$BATS_TEST_DIRNAME/../../etc/argocd/port-forward-wrapper.sh.tmpl"
  [ "$status" -eq 0 ]
  run grep -F 'KUBECONFIG_FILE=${KUBECONFIG_FILE}' "$BATS_TEST_DIRNAME/../../etc/argocd/port-forward-wrapper.sh.tmpl"
  [ "$status" -eq 0 ]
  run grep -Eq -- '-n "\$\{KUBECONFIG_FILE\}"' "$BATS_TEST_DIRNAME/../../etc/argocd/port-forward-wrapper.sh.tmpl"
  [ "$status" -eq 0 ]
}

@test "Keycloak browser wrapper health probe reaches ingress with routed hostname" {
  local wrapper="${BATS_TEST_TMPDIR}/keycloak-wrapper.sh"
  local log="${BATS_TEST_TMPDIR}/keycloak-wrapper.log"
  local scratch_home="${BATS_TEST_TMPDIR}/home"
  mkdir -p "${scratch_home}/bin"
  [ "${wrapper}" = "${BATS_TEST_TMPDIR}/keycloak-wrapper.sh" ]
  run grep -F '"http://keycloak.shopping-cart.local/health/ready"' bin/cluster-up
  [ "$status" -eq 0 ]
  run grep -F '"http://keycloak.shopping-cart.local/health/ready"' bin/cluster-refresh
  [ "$status" -eq 0 ]
  run grep -F '"http://keycloak.shopping-cart.local/health/ready"' scripts/lib/providers/k3s-hostinger.sh
  [ "$status" -eq 0 ]
  cat > "${scratch_home}/bin/kubectl" <<'EOF'
#!/usr/bin/env bash
if [[ "$*" == *"port-forward"* ]]; then exec sleep 1; fi
exit 0
EOF
  cat > "${scratch_home}/bin/curl" <<EOF
#!/usr/bin/env bash
if [[ "\$*" == *"http://keycloak.shopping-cart.local/health/ready"* ]]; then
  touch "${BATS_TEST_TMPDIR}/host-seen"
  exit 0
fi
exit 1
EOF
  chmod +x "${scratch_home}/bin/kubectl" "${scratch_home}/bin/curl"
  _argocd_write_port_forward_wrapper "${wrapper}" "${log}" "${scratch_home}/bin/kubectl" "${scratch_home}/bin/curl" \
    "istio-system" "k3d-k3d-cluster" "svc/istio-ingressgateway" "18080" "80" \
    "http://keycloak.shopping-cart.local/health/ready" "" "127.0.0.1" "keycloak-browser-http"
  "${wrapper}" &
  local wrapper_pid=$!
  for _ in {1..30}; do
    [[ -f "${BATS_TEST_TMPDIR}/host-seen" ]] && break
    sleep 0.1
  done
  kill -9 "${wrapper_pid}" 2>/dev/null || true
  wait "${wrapper_pid}" 2>/dev/null || true
  [ -f "${BATS_TEST_TMPDIR}/host-seen" ]
  run grep -F 'healthz reachable — monitoring backend availability' "${log}"
  [ "$status" -eq 0 ]
  run grep -F 'healthz did not become reachable — restarting' "${log}"
  [ "$status" -ne 0 ]
}

@test "_argocd_write_port_forward_wrapper falls back when the requested context is missing" {
  run grep -Eq 'config get-contexts .*\$\{CONTEXT\}' "$BATS_TEST_DIRNAME/../../etc/argocd/port-forward-wrapper.sh.tmpl"
  [ "$status" -eq 0 ]
  run grep -Eq '_current_context=.*config current-context' "$BATS_TEST_DIRNAME/../../etc/argocd/port-forward-wrapper.sh.tmpl"
  [ "$status" -eq 0 ]
  run grep -F 'falling back to kubeconfig default' "$BATS_TEST_DIRNAME/../../etc/argocd/port-forward-wrapper.sh.tmpl"
  [ "$status" -eq 0 ]
  run grep -F '_kubectl_context_arg=""' "$BATS_TEST_DIRNAME/../../etc/argocd/port-forward-wrapper.sh.tmpl"
  [ "$status" -eq 0 ]
  run grep -Eq 'port-forward --address="\$\{ADDRESS\}" .*\$\{LOCAL_PORT\}:\$\{REMOTE_PORT\}' "$BATS_TEST_DIRNAME/../../etc/argocd/port-forward-wrapper.sh.tmpl"
  [ "$status" -eq 0 ]
}

@test "port-forward wrapper scopes listener sweeps and refreshes context" {
  local template="$BATS_TEST_DIRNAME/../../etc/argocd/port-forward-wrapper.sh.tmpl"
  run grep -F -c -- '-iTCP@"${ADDRESS}":"${LOCAL_PORT}"' "$template"
  [ "$status" -eq 0 ]
  [ "$output" -eq 2 ]
  run bash -c 'grep -c -- '\''-iTCP:"${LOCAL_PORT}"'\'' "$1" || true' _ "$template"
  [ "$status" -eq 0 ]
  [ "$output" -eq 0 ]
  run bash -c 'grep -cF '\''[argocd-pf]'\'' "$1" || true' _ "$template"
  [ "$status" -eq 0 ]
  [ "$output" -eq 0 ]
  run grep -F '_resolve_kubectl_context()' "$template"
  [ "$status" -eq 0 ]
  run grep -nF 'while true; do' "$template"
  [ "$status" -eq 0 ]
  local loop_line="${output%%:*}"
  run grep -nF '   _resolve_kubectl_context' "$template"
  [ "$status" -eq 0 ]
  local call_line="${output%%:*}"
  [ "$call_line" -gt "$loop_line" ]
  run grep -F 'using current-context' "$template"
  [ "$status" -eq 0 ]
  run grep -Eq 'local address=.*127\.0\.0\.1|local address=' scripts/lib/port_forward_wrapper.sh
  [ "$status" -eq 0 ]
  run grep -F 'q_address' scripts/lib/port_forward_wrapper.sh
  [ "$status" -eq 0 ]
  run grep -F 'q_log_tag' scripts/lib/port_forward_wrapper.sh
  [ "$status" -eq 0 ]
  run grep -F 'ADDRESS="$q_address"' scripts/lib/port_forward_wrapper.sh
  [ "$status" -eq 0 ]
  run grep -F 'LOG_TAG="$q_log_tag"' scripts/lib/port_forward_wrapper.sh
  [ "$status" -eq 0 ]
}

@test "_argocd_write_browser_https_wrapper includes a canonical HTTPS listener" {
  run declare -F _argocd_write_browser_https_wrapper
  [ "$status" -eq 0 ]
  run declare -F _argocd_issue_browser_tls_material
  [ "$status" -eq 0 ]
  run grep -Eq 'template_path=.*browser-https-wrapper\.sh\.tmpl' "$BATS_TEST_DIRNAME/../../plugins/argocd.sh"
  [ "$status" -eq 0 ]
  run grep -Eq 'OPENSSL-LISTEN:.*cert=\$\{CERT_FILE\},key=\$\{KEY_FILE\},verify=0 TCP:' "$BATS_TEST_DIRNAME/../../etc/argocd/browser-https-wrapper.sh.tmpl"
  [ "$status" -eq 0 ]
  run grep -F 'healthz lost — restarting' "$BATS_TEST_DIRNAME/../../etc/argocd/browser-https-wrapper.sh.tmpl"
  [ "$status" -eq 0 ]
}

@test "_argocd_issue_browser_tls_material writes Vault-issued TLS files" {
  local tls_dir="${BATS_TEST_TMPDIR}/browser-tls"
  mkdir -p "$tls_dir"

  _vault_upsert_pki_role() {
    echo "role $*" >> "${BATS_TEST_TMPDIR}/vault.log"
    return 0
  }

  _vault_login() {
    echo "login $*" >> "${BATS_TEST_TMPDIR}/vault.log"
    return 0
  }

  _vault_exec() {
    cat <<'JSON'
{"data":{"certificate":"-----BEGIN CERTIFICATE-----\nMIIB\n-----END CERTIFICATE-----","private_key":"-----BEGIN PRIVATE KEY-----\nMIIE\n-----END PRIVATE KEY-----","issuing_ca":"-----BEGIN CERTIFICATE-----\nCA==\n-----END CERTIFICATE-----"}}
JSON
  }

  export -f _vault_login _vault_upsert_pki_role _vault_exec

  run _argocd_issue_browser_tls_material "$tls_dir" "vault" "argocd" "pki" "argocd-browser-tls" "argocd.shopping-cart.local" "24h"
  [ "$status" -eq 0 ]
  [ -s "${tls_dir}/fullchain.crt" ]
  [ -s "${tls_dir}/tls.crt" ]
  [ -s "${tls_dir}/tls.key" ]
  [ -s "${tls_dir}/ca.crt" ]
  run grep -F 'login vault argocd' "${BATS_TEST_TMPDIR}/vault.log"
  [ "$status" -eq 0 ]
  run grep -F 'role vault argocd pki argocd-browser-tls 24h shopping-cart.local true' "${BATS_TEST_TMPDIR}/vault.log"
  [ "$status" -eq 0 ]
}

@test "_argocd_browser_tls_is_fresh uses a ten-day OpenSSL check and requires readable files" {
  local tls_dir="${BATS_TEST_TMPDIR}/freshness"
  _run_command() { while [[ "$1" == --* ]]; do [[ "$1" == -- ]] && { shift; break; }; shift; done; "$@"; }
  mkdir -p "${tls_dir}"
  [[ "${tls_dir}" == "${BATS_TEST_TMPDIR}/freshness" ]]
  openssl req -x509 -newkey rsa:2048 -nodes -keyout "${tls_dir}/tls.key" \
    -out "${tls_dir}/fullchain.crt" -days 20 -subj '/CN=fixture.invalid' >/dev/null 2>&1
  run _argocd_browser_tls_is_fresh "${tls_dir}"
  [ "$status" -eq 0 ]
  openssl x509 -in "${tls_dir}/fullchain.crt" -checkend 864000 >/dev/null 2>&1
  [ "$?" -eq 0 ]
  openssl req -x509 -newkey rsa:2048 -nodes -keyout "${tls_dir}/tls.key" \
    -out "${tls_dir}/fullchain.crt" -days 5 -subj '/CN=fixture.invalid' >/dev/null 2>&1
  run _argocd_browser_tls_is_fresh "${tls_dir}"
  [ "$status" -ne 0 ]
  run openssl x509 -in "${tls_dir}/fullchain.crt" -checkend 864000
  [ "$status" -ne 0 ]
  rm -f "${tls_dir}/fullchain.crt"
  run _argocd_browser_tls_is_fresh "${tls_dir}"
  [ "$status" -ne 0 ]
}

@test "_argocd_deploy_appproject fails when template missing" {
  local original_config="$ARGOCD_CONFIG_DIR"
  ARGOCD_CONFIG_DIR="$BATS_TEST_TMPDIR/argocd-empty"
  mkdir -p "$ARGOCD_CONFIG_DIR/projects"
  trap 'ARGOCD_CONFIG_DIR="$original_config"' RETURN
  run _argocd_deploy_appproject
  [ "$status" -ne 0 ]
  [[ "$output" == *"AppProject file not found"* ]]
}

@test "ARGOCD_NAMESPACE defaults to cicd" {
  [ "$ARGOCD_NAMESPACE" = "cicd" ]
}

@test "register_app_cluster: permits token-less in-cluster registration" {
  RENDERED_FILE="${BATS_TEST_TMPDIR}/in-cluster-secret.yaml"
  _kubectl() {
    if [[ "$1" == "apply" && "$2" == "-f" ]]; then
      cp "$3" "$RENDERED_FILE"
    fi
  }
  _argocd_set_active_app_cluster() { :; }
  export RENDERED_FILE
  export -f _kubectl _argocd_set_active_app_cluster
  unset ARGOCD_APP_CLUSTER_TOKEN
  ARGOCD_APP_CLUSTER_SERVER=https://kubernetes.default.svc \
    ARGOCD_APP_CLUSTER_NAME=ubuntu-k3s \
    ARGOCD_APP_CLUSTER_SECRET_NAME=ubuntu-k3s-app-cluster \
    ARGOCD_NAMESPACE=cicd run register_app_cluster
  [ "$status" -eq 0 ]
  run grep -A1 '^  config: |' "$RENDERED_FILE"
  [ "$status" -eq 0 ]
  [[ "$output" == *"    {}"* ]]
  run grep -F bearerToken "$RENDERED_FILE"
  [ "$status" -ne 0 ]
}

@test "register_app_cluster: in-cluster secret does not match platform-helm" {
  RENDERED_FILE="${BATS_TEST_TMPDIR}/in-cluster-platform-secret.yaml"
  _kubectl() {
    if [[ "$1" == "apply" && "$2" == "-f" ]]; then
      cp "$3" "$RENDERED_FILE"
    fi
  }
  _argocd_set_active_app_cluster() { :; }
  export RENDERED_FILE
  export -f _kubectl _argocd_set_active_app_cluster
  unset ARGOCD_APP_CLUSTER_TOKEN
  export ARGOCD_APP_CLUSTER_ENVIRONMENT=infra
  ARGOCD_APP_CLUSTER_SERVER=https://kubernetes.default.svc run register_app_cluster
  [ "$status" -eq 0 ]
  run grep -c '^    environment:' "$RENDERED_FILE"
  [ "$output" = "0" ]
  run grep -c 'argocd-chart-version' "$RENDERED_FILE"
  [ "$output" = "0" ]
  run grep -c 'argocd-replicas' "$RENDERED_FILE"
  [ "$output" = "0" ]
  run grep -c '^    k3d-manager/managed:' "$RENDERED_FILE"
  [ "$output" = "1" ]
  run grep -c 'argocd.argoproj.io/secret-type: cluster' "$RENDERED_FILE"
  [ "$output" = "1" ]
  run "$(k3dm_python_yaml)" -c 'import sys,yaml; yaml.safe_load(open(sys.argv[1]))' "$RENDERED_FILE"
  [ "$status" -eq 0 ]
}

@test "registration keeps the environment label until step 2" {
  RENDERED_FILE="${BATS_TEST_TMPDIR}/remote-platform-secret.yaml"
  _kubectl() {
    if [[ "$1" == "apply" && "$2" == "-f" ]]; then
      cp "$3" "$RENDERED_FILE"
    fi
  }
  _argocd_set_active_app_cluster() { :; }
  export RENDERED_FILE
  export -f _kubectl _argocd_set_active_app_cluster
  unset ARGOCD_APP_CLUSTER_ENVIRONMENT
  ARGOCD_APP_CLUSTER_SERVER=https://remote.example.invalid \
    ARGOCD_APP_CLUSTER_TOKEN=dummy-token \
    ARGOCD_CHART_VERSION=9.9.9 run register_app_cluster
  [ "$status" -eq 0 ]
  run grep -c '^    environment: "dev"' "$RENDERED_FILE"
  [ "$output" = "1" ]
  run grep -c '^    argocd-chart-version: "9.9.9"' "$RENDERED_FILE"
  [ "$output" = "1" ]
  run grep -c '^    argocd-replicas: "2"' "$RENDERED_FILE"
  [ "$output" = "1" ]
  run grep -c '^    k3d-manager/managed:' "$RENDERED_FILE"
  [ "$output" = "1" ]
}

@test "register_app_cluster: requires a token for remote registrations" {
  unset ARGOCD_APP_CLUSTER_TOKEN
  ARGOCD_APP_CLUSTER_SERVER=https://remote.example.invalid run register_app_cluster
  [ "$status" -eq 1 ]
}

@test "app-cluster registration verification accepts exact identity, provider, and server" {
  _kubectl() {
    printf '{"metadata":{"labels":{"argocd.argoproj.io/cluster-name":"ubuntu-k3s","k3d-manager/provider":"k3s-aws"}},"data":{"name":"dWJ1bnR1LWszcw==","server":"aHR0cHM6Ly9ob3N0LmszZC5pbnRlcm5hbDoxNjQ0Mw=="}}'
  }
  export -f _kubectl
  run argocd_require_app_cluster_registration cluster-ubuntu-k3s ubuntu-k3s k3s-aws https://host.k3d.internal:16443
  [ "$status" -eq 0 ]
}

@test "app-cluster registration verification fails closed on mismatched secret" {
  _kubectl() {
    printf '{"metadata":{"labels":{"argocd.argoproj.io/cluster-name":"k3d-cluster","k3d-manager/provider":"k3d"}},"data":{"name":"azNkLWNsdXN0ZXI=","server":"aHR0cHM6Ly9rdWJlcm5ldGVzLmRlZmF1bHQuc3Zj"}}'
  }
  export -f _kubectl
  run argocd_require_app_cluster_registration cluster-ubuntu-k3s ubuntu-k3s k3s-aws https://host.k3d.internal:16443
  [ "$status" -ne 0 ]
}

@test "ArgoCD Helm values substitute Keycloak OIDC settings" {
  local render_vars='$ARGOCD_PUBLIC_URL $ARGOCD_VIRTUALSERVICE_HOST $ARGOCD_SERVER_INSECURE $ARGOCD_LDAP_HOST $ARGOCD_LDAP_PORT $ARGOCD_LDAP_BIND_DN $ARGOCD_LDAP_USER_SEARCH_BASE $ARGOCD_LDAP_BASE_DN $ARGOCD_LDAP_GROUP_SEARCH_BASE $ARGOCD_RBAC_DEFAULT_POLICY $ARGOCD_RBAC_ADMIN_GROUP $ARGOCD_KEYCLOAK_REALM_URL $ARGOCD_KEYCLOAK_CLIENT_ID $ARGOCD_SERVER_REPLICAS $ARGOCD_REPO_SERVER_REPLICAS $ARGOCD_APPLICATIONSET_REPLICAS'
  local rendered

  run grep -F -- "envsubst '${render_vars}'" "${BATS_TEST_DIRNAME}/../../plugins/argocd.sh"
  [ "$status" -eq 0 ]

  rendered="$(envsubst "$render_vars" < "${ARGOCD_CONFIG_DIR}/values.yaml.tmpl")"
  [[ "$rendered" == *"url: ${ARGOCD_PUBLIC_URL}"* ]]
  [[ "$rendered" == *"domain: ${ARGOCD_VIRTUALSERVICE_HOST}"* ]]
  [[ "$rendered" == *"issuer: ${ARGOCD_KEYCLOAK_REALM_URL}"* ]]
  [[ "$rendered" == *"clientID: ${ARGOCD_KEYCLOAK_CLIENT_ID}"* ]]
  [[ "$rendered" != *'${ARGOCD_KEYCLOAK_REALM_URL}'* ]]
  [[ "$rendered" != *'${ARGOCD_KEYCLOAK_CLIENT_ID}'* ]]
}

@test "ArgoCD public URL override is passed to Helm independently of routing host" {
  export ARGOCD_PUBLIC_URL=https://argo.example.invalid
  export ARGOCD_VIRTUALSERVICE_HOST=argo.internal.invalid
  _helm() { printf '%s\n' "$@"; }
  _argocd_ensure_servicemonitors() { :; }
  run _argocd_helm_deploy_release 0 1
  [ "$status" -eq 0 ]
  [[ "$output" == *"configs.cm.url=https://argo.example.invalid"* ]]
  [[ "$output" != *"configs.cm.url=https://argo.internal.invalid"* ]]
}

@test "deploy release adds the argo chart repo before installing on a Mac that never added it" {
  export ARGOCD_HELM_REPO_NAME=argo ARGOCD_HELM_REPO_URL=https://argoproj.github.io/argo-helm ARGOCD_HELM_CHART_REF=argo/argo-cd
  HELM_LOG="${BATS_TEST_TMPDIR}/helm.log"
  _helm() { printf '%s\n' "$*" >> "$HELM_LOG"; }
  _argocd_ensure_servicemonitors() { :; }
  run _argocd_helm_deploy_release 0 0
  [ "$status" -eq 0 ]
  [ "$(sed -n 1p "$HELM_LOG")" = "repo add --force-update argo https://argoproj.github.io/argo-helm" ]
  [[ "$(sed -n 2p "$HELM_LOG")" == "upgrade --install "*" argo/argo-cd "* ]]
}

@test "deploy release does not add a repo for a chart ref outside it" {
  export ARGOCD_HELM_REPO_NAME=argo ARGOCD_HELM_CHART_REF=oci://registry.example.invalid/argo-cd
  HELM_LOG="${BATS_TEST_TMPDIR}/helm.log"
  _helm() { printf '%s\n' "$*" >> "$HELM_LOG"; }
  _argocd_ensure_servicemonitors() { :; }
  run _argocd_helm_deploy_release 0 0
  [ "$status" -eq 0 ]
  run grep -c '^repo add' "$HELM_LOG"
  [ "$output" = 0 ]
  grep -q '^upgrade --install .*oci://registry.example.invalid/argo-cd' "$HELM_LOG"
}

@test "deploy release stops when the repo cannot be added" {
  export ARGOCD_HELM_REPO_NAME=argo ARGOCD_HELM_REPO_URL=https://argoproj.github.io/argo-helm ARGOCD_HELM_CHART_REF=argo/argo-cd
  HELM_LOG="${BATS_TEST_TMPDIR}/helm.log"
  _helm() { printf '%s\n' "$*" >> "$HELM_LOG"; [[ "$1" != repo ]]; }
  _argocd_ensure_servicemonitors() { :; }
  run _argocd_helm_deploy_release 0 0
  [ "$status" -ne 0 ]
  run grep -c '^upgrade' "$HELM_LOG"
  [ "$output" = 0 ]
}

@test "register_app_cluster: shopping-cart label defaults to false" {
  RENDERED_FILE="${BATS_TEST_TMPDIR}/shopping-cart-default.yaml"
  _kubectl() {
    if [[ "$1" == "apply" && "$2" == "-f" ]]; then
      cp "$3" "$RENDERED_FILE"
    fi
  }
  _argocd_set_active_app_cluster() { :; }
  export RENDERED_FILE
  export -f _kubectl _argocd_set_active_app_cluster
  unset ARGOCD_APP_CLUSTER_TOKEN ARGOCD_APP_CLUSTER_SHOPPING_CART
  ARGOCD_APP_CLUSTER_SERVER=https://kubernetes.default.svc run register_app_cluster
  [ "$status" -eq 0 ]
  run grep -c -- 'k3d-manager/shopping-cart: "false"' "$RENDERED_FILE"
  [ "$output" = "1" ]
}

@test "register_app_cluster: shopping-cart label opts in when explicitly true" {
  RENDERED_FILE="${BATS_TEST_TMPDIR}/shopping-cart-optin.yaml"
  _kubectl() {
    if [[ "$1" == "apply" && "$2" == "-f" ]]; then
      cp "$3" "$RENDERED_FILE"
    fi
  }
  _argocd_set_active_app_cluster() { :; }
  export RENDERED_FILE
  export -f _kubectl _argocd_set_active_app_cluster
  unset ARGOCD_APP_CLUSTER_TOKEN
  ARGOCD_APP_CLUSTER_SERVER=https://kubernetes.default.svc \
    ARGOCD_APP_CLUSTER_SHOPPING_CART=true run register_app_cluster
  [ "$status" -eq 0 ]
  run grep -c -- 'k3d-manager/shopping-cart: "true"' "$RENDERED_FILE"
  [ "$output" = "1" ]
}

@test "register_app_cluster: rejects a non-boolean shopping-cart value" {
  _argocd_set_active_app_cluster() { :; }
  export -f _argocd_set_active_app_cluster
  unset ARGOCD_APP_CLUSTER_TOKEN
  ARGOCD_APP_CLUSTER_SERVER=https://kubernetes.default.svc \
    ARGOCD_APP_CLUSTER_SHOPPING_CART=yes run register_app_cluster
  [ "$status" -eq 1 ]
}

@test "_argocd_deploy_applicationsets surfaces the kubectl error when an apply fails" {
  ARGOCD_CONFIG_DIR="${BATS_TEST_TMPDIR}/argocd-fail"
  mkdir -p "${ARGOCD_CONFIG_DIR}/applicationsets"
  printf 'kind: ApplicationSet\nmetadata:\n  name: probe\n  labels:\n    k3dm.k3d.io/rollout-stage: hub\n' \
    > "${ARGOCD_CONFIG_DIR}/applicationsets/probe.yaml"
  _argocd_set_active_app_cluster() { :; }
  _argocd_appset_live_overrides() { :; }
  _kubectl() {
    printf 'error validating data: unknown field "spec.bogus"\n' >&2
    return 1
  }
  export -f _argocd_set_active_app_cluster _argocd_appset_live_overrides _kubectl
  ARGOCD_CONFIG_DIR="$ARGOCD_CONFIG_DIR" run _argocd_deploy_applicationsets
  [ "$status" -ne 0 ]
  [[ "$output" == *"Failed to deploy ApplicationSet: probe.yaml"* ]]
  [[ "$output" == *"unknown field"* ]]
  [[ "$output" == *"did not apply"* ]]
}

@test "_argocd_deploy_applicationsets returns success when every apply lands" {
  ARGOCD_CONFIG_DIR="${BATS_TEST_TMPDIR}/argocd-ok"
  mkdir -p "${ARGOCD_CONFIG_DIR}/applicationsets"
  printf 'kind: ApplicationSet\nmetadata:\n  name: probe\n  labels:\n    k3dm.k3d.io/rollout-stage: hub\n' \
    > "${ARGOCD_CONFIG_DIR}/applicationsets/probe.yaml"
  _argocd_set_active_app_cluster() { :; }
  _argocd_appset_live_overrides() { :; }
  _kubectl() { return 0; }
  export -f _argocd_set_active_app_cluster _argocd_appset_live_overrides _kubectl
  ARGOCD_CONFIG_DIR="$ARGOCD_CONFIG_DIR" run _argocd_deploy_applicationsets
  [ "$status" -eq 0 ]
  [[ "$output" == *"Successfully deployed 1/1"* ]]
}

@test "ACG deregistration leaves observability-acg in place and is repeatable" {
  local calls="${BATS_TEST_TMPDIR}/hub-kubectl.log"
  mkdir -p "${BATS_TEST_TMPDIR}/bin"
  cat > "${BATS_TEST_TMPDIR}/bin/kubectl" <<'STUB'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "${HUB_CALLS}"
case "$*" in
  *" get applications -o json") printf '{"items":[]}\n' ;;
esac
STUB
  chmod +x "${BATS_TEST_TMPDIR}/bin/kubectl"
  export PATH="${BATS_TEST_TMPDIR}/bin:${PATH}" HUB_CALLS="${calls}"
  export SCRIPT_DIR="${BATS_TEST_DIRNAME}/../.."
  _argocd_hub_kubectl_cmd() { printf '%s\n' "${BATS_TEST_TMPDIR}/bin/kubectl"; }
  export -f _argocd_hub_kubectl_cmd
  source "${SCRIPT_DIR}/lib/providers/k3s-aws.sh"

  _k3s_aws_deregister_cluster
  _k3s_aws_deregister_cluster

  [ "$(grep -c 'delete secret cluster-ubuntu-k3s' "${calls}")" -eq 2 ]
  [ "$(grep -c 'delete applicationset ' "${calls}")" -eq 0 ]
}

_app_rebuild_real_kubectl() {
  fakebin="${BATS_TEST_TMPDIR}/fakebin"
  mkdir -p "$fakebin"
  # A missing object: "kubectl get secret|cronjob" exits 1 with NotFound on stderr.
  cat > "${fakebin}/kubectl" <<'SH'
#!/usr/bin/env bash
echo "kubectl $*" >> "${KUBECTL_CALLS}"
echo "Error from server (NotFound): not found" >&2
exit 1
SH
  chmod +x "${fakebin}/kubectl"
  export KUBECTL_CALLS="${BATS_TEST_TMPDIR}/kubectl.calls"
  export PATH="${fakebin}:${PATH}"
  unset -f _kubectl _run_command kubectl
  [ "$(command -v kubectl)" = "${fakebin}/kubectl" ]
  source "${BATS_TEST_DIRNAME}/../../lib/foundation/scripts/lib/system.sh"
  _argocd_keychain_value() { :; }
  _argocd_keychain_unreadable() { return 1; }
}

@test "app-rebuild sync with no Keychain item and no Secret returns 0 instead of exiting" {
  _app_rebuild_real_kubectl
  run argocd_sync_app_rebuild_secret platform-ops
  [ "$status" -eq 0 ]
  [[ "$output" == *"optional app-rebuild gh-token; skipping"* ]]
  grep -q 'get secret platform-ops-app-rebuild' "$KUBECTL_CALLS"
  grep -q 'get cronjob app-cve-scan' "$KUBECTL_CALLS"
}

@test "app-rebuild sync with no Keychain item leaves an existing Secret as-is" {
  _app_rebuild_real_kubectl
  printf '#!/usr/bin/env bash\necho "kubectl $*" >> "${KUBECTL_CALLS}"\n' > "${fakebin}/kubectl"
  run argocd_sync_app_rebuild_secret platform-ops
  [ "$status" -eq 0 ]
  [[ "$output" == *"Secret already present in platform-ops; leaving as-is"* ]]
  run grep -c 'get cronjob' "$KUBECTL_CALLS"
  [ "$output" = 0 ]
}
