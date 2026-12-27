#!/usr/bin/env bash
set -euo pipefail

E2E_IMAGE="${E2E_IMAGE:-ghcr.io/wilddog64/shopping-cart-e2e-tests}"
E2E_IMAGE_TAG="${E2E_IMAGE_TAG:-latest}"
E2E_IMAGE_PULL_POLICY="${E2E_IMAGE_PULL_POLICY:-}"
E2E_NAMESPACE="${E2E_NAMESPACE:-shopping-cart-apps}"
E2E_JOB_TIMEOUT="${E2E_JOB_TIMEOUT:-1200}"
E2E_REPORT_DIR="${E2E_REPORT_DIR:-${HOME}/.k3dm/e2e}"
E2E_SERVICE_UNDER_TEST="${E2E_SERVICE_UNDER_TEST:-product-catalog}"
E2E_ROLLOUT_TIMEOUT="${E2E_ROLLOUT_TIMEOUT:-300}"
E2E_VCLUSTER_READY_TIMEOUT="${E2E_VCLUSTER_READY_TIMEOUT:-600}"
E2E_VCLUSTER_READY_INTERVAL="${E2E_VCLUSTER_READY_INTERVAL:-5}"
E2E_VCLUSTER_READY_REFRESH_INTERVAL="${E2E_VCLUSTER_READY_REFRESH_INTERVAL:-30}"
E2E_RESULT_EVENT_NAMESPACE="${E2E_RESULT_EVENT_NAMESPACE:-platform-ops}"
E2E_RESULT_EVENT_KEEP="${E2E_RESULT_EVENT_KEEP:-20}"
E2E_TIER="${E2E_TIER:-vcluster}"
E2E_PROJECT="${E2E_PROJECT:-api+flows}"
export E2E_IMAGE E2E_IMAGE_TAG E2E_IMAGE_PULL_POLICY E2E_NAMESPACE E2E_JOB_TIMEOUT E2E_REPORT_DIR
export E2E_SERVICE_UNDER_TEST E2E_ROLLOUT_TIMEOUT E2E_VCLUSTER_READY_TIMEOUT
export E2E_VCLUSTER_READY_INTERVAL E2E_VCLUSTER_READY_REFRESH_INTERVAL
export E2E_RESULT_EVENT_NAMESPACE E2E_RESULT_EVENT_KEEP E2E_TIER E2E_PROJECT

_e2e_host_name() {
  local helper
  helper="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../bin" && pwd)/k3dm-host-name"
  if [[ -x "$helper" ]]; then "$helper" 2>/dev/null && return 0; fi
  hostname -s
}

function _e2e_load_deps() {
  local plugin
  if ! declare -f vcluster_create >/dev/null 2>&1; then
    plugin="${SCRIPT_DIR}/plugins/vcluster.sh"
    [[ -r "$plugin" ]] || _err "e2e: required plugin not found: ${plugin}"
    # shellcheck source=/dev/null
    source "$plugin"
  fi
  if ! declare -f shopping_cart_resolve_ghcr_pat >/dev/null 2>&1; then
    plugin="${SCRIPT_DIR}/plugins/shopping_cart.sh"
    [[ -r "$plugin" ]] || _err "e2e: required plugin not found: ${plugin}"
    # shellcheck source=/dev/null
    source "$plugin"
  fi
}

function _e2e_image_pull_policy() {
  local policy="${E2E_IMAGE_PULL_POLICY:-}"

  if [[ -z "$policy" ]]; then
    if [[ "$E2E_IMAGE_TAG" == "latest" ]]; then
      printf '%s\n' 'Always'
    else
      printf '%s\n' 'IfNotPresent'
    fi
    return 0
  fi

  case "$policy" in
    Always|IfNotPresent|Never)
      printf '%s\n' "$policy"
      ;;
    *)
      _err "e2e: E2E_IMAGE_PULL_POLICY must be Always, IfNotPresent, or Never (got: ${policy})"
      ;;
  esac
}

function _e2e_kc() {
  local kubeconfig="$1"
  shift

  local stdin_cmd=0 arg
  for arg in "$@"; do
    if [[ "$arg" == "-" ]]; then
      stdin_cmd=1
      break
    fi
  done

  if (( stdin_cmd )); then
    KUBECONFIG="$kubeconfig" _run_command -- kubectl "$@"
    return
  fi

  local attempts="${E2E_KC_MAX_ATTEMPTS:-4}"
  local interval="${E2E_KC_RETRY_INTERVAL:-5}"
  local i=1
  while :; do
    if KUBECONFIG="$kubeconfig" _run_command --no-exit -- kubectl "$@"; then
      return 0
    fi
    if (( i < attempts )) \
      && ! KUBECONFIG="$kubeconfig" _run_command --no-exit --quiet -- \
        kubectl --request-timeout=5s get --raw=/readyz >/dev/null 2>&1; then
      _warn "[e2e] vCluster API unreachable (attempt ${i}/${attempts}); refreshing proxy and retrying"
      if [[ -n "${_E2E_ACTIVE_NAME:-}" ]] && declare -f _vcluster_refresh_connection >/dev/null 2>&1; then
        _vcluster_refresh_connection "${_E2E_ACTIVE_NAME}"
      fi
      i=$((i + 1))
      sleep "$interval"
      continue
    fi
    _err "e2e: kubectl $* failed"
  done
}

function e2e_verify_vcluster() {
  local candidate_digest="${1:-}"
  local run_id name kubeconfig rc

  _e2e_load_deps

  run_id="$(date +%s)-${RANDOM}"
  name="e2e-${run_id}"
  kubeconfig="$(_vcluster_kubeconfig_path "$name")"

  # Persist enough context to diagnose failures that occur before the vCluster
  # is ready. The old trap only tore down the vCluster, so set -e failures in
  # setup lost the phase, exit code, and result event.
  _E2E_RUN_ID="$run_id"
  _E2E_CANDIDATE_DIGEST="$candidate_digest"
  _E2E_REPORT_DIR="$E2E_REPORT_DIR"
  _E2E_ACTIVE_PHASE="creating-vcluster"
  _E2E_SUMMARY_WRITTEN=0
  mkdir -p "$E2E_REPORT_DIR"

  # Hoist the name to a global so the EXIT trap can reference it safely even
  # after this function's locals go out of scope (set -u would otherwise fault).
  _E2E_ACTIVE_NAME="$name"
  trap '_e2e_exit_trap' EXIT

  vcluster_create "$name"
  _E2E_ACTIVE_PHASE="waiting-vcluster"
  _e2e_wait_vcluster_ready "$kubeconfig" "$name"
  _E2E_ACTIVE_PHASE="deploying-substrate"
  _e2e_deploy_substrate "$kubeconfig" "$candidate_digest"
  _E2E_ACTIVE_PHASE="running-playwright"
  _e2e_run_job "$kubeconfig" "$run_id" "$candidate_digest"
  rc="${_E2E_EXIT:-1}"

  _E2E_ACTIVE_PHASE="recording-result"
  _e2e_write_summary "$run_id" "$candidate_digest" "$rc" "${_E2E_ACTIVE_PHASE}"
  _E2E_SUMMARY_WRITTEN=1
  _e2e_write_result_event "$run_id" || true
  return "$rc"
}

function _e2e_sandbox_kc() {
  _run_command -- kubectl --context ubuntu-k3s "$@"
}

function _e2e_hub_kc() {
  _run_command -- kubectl --context "${E2E_HUB_CONTEXT:-k3d-k3d-cluster}" "$@"
}

function _e2e_sandbox_preflight_cluster() {
  local ctx="ubuntu-k3s" timeout="${E2E_SANDBOX_PROBE_TIMEOUT:-15}"

  if ! kubectl config get-contexts -o name 2>/dev/null | grep -x -- "$ctx" >/dev/null; then
    _err "[e2e] sandbox preflight: kubecontext ${ctx} is absent, so every later phase would fail on 'context was not found'; the sandbox k3s cluster is not provisioned in this kubeconfig — bring it up with the k3s-aws provider (make up), or run make e2e-sandbox-provision to provision it as part of the run, and confirm with 'kubectl --context ${ctx} get nodes' before rerunning Tier 2"
    return 1
  fi
  if ! kubectl --context "$ctx" get --raw=/readyz --request-timeout="${timeout}s" >/dev/null 2>&1; then
    _err "[e2e] sandbox preflight: kubecontext ${ctx} exists but its API server did not answer /readyz within ${timeout}s; an ACG sandbox expires after 4h and takes its node addresses with it, so a context left over from an earlier sandbox points at a dead endpoint — reprovision with the k3s-aws provider (acg_restart first if the sandbox itself is gone), then rerun Tier 2"
    return 1
  fi
  _info "[e2e] sandbox preflight: context=${ctx} readyz=ok"
}

function _e2e_sandbox_cluster_ready() {
  local ctx="ubuntu-k3s" timeout="${E2E_SANDBOX_PROBE_TIMEOUT:-15}"
  kubectl config get-contexts -o name 2>/dev/null | grep -x -- "$ctx" >/dev/null || return 1
  kubectl --context "$ctx" get --raw=/readyz --request-timeout="${timeout}s" >/dev/null 2>&1
}

function _e2e_sandbox_provision_cluster() {
  local provider="${CLUSTER_PROVIDER:-k3s-aws}"
  if [[ "$provider" != "k3s-aws" ]]; then
    _err "[e2e] sandbox provisioning: refusing CLUSTER_PROVIDER=${provider}; only k3s-aws provisions the disposable ACG sandbox"
  fi
  _info "[e2e] sandbox provisioning: ubuntu-k3s is absent or not answering /readyz; running make up CLUSTER_PROVIDER=k3s-aws"
  if ! _run_command --soft -- make -C "${SCRIPT_DIR}/.." --no-print-directory up CLUSTER_PROVIDER=k3s-aws; then
    _err "[e2e] sandbox provisioning: make up CLUSTER_PROVIDER=k3s-aws failed; see its output above"
  fi
  _info "[e2e] sandbox provisioning: make up finished; rechecking ubuntu-k3s"
}

function _e2e_sandbox_preflight_hub() {
  local ctx="${E2E_HUB_CONTEXT:-k3d-k3d-cluster}" timeout="${E2E_SANDBOX_PROBE_TIMEOUT:-15}"
  if ! kubectl --context "$ctx" get --raw=/readyz --request-timeout="${timeout}s" >/dev/null 2>&1; then
    _err "[e2e] hub preflight: kubecontext ${ctx} did not answer /readyz within ${timeout}s; Tier 2 switches the sandbox to Stripe through the hub's ubuntu-k3s registration, so the hub must be up — start it (make up) and rerun Tier 2"
    return 1
  fi
  _info "[e2e] hub preflight: context=${ctx} readyz=ok"
}

function _e2e_sandbox_hub_apps_ready() {
  local ns="${E2E_HUB_ARGOCD_NAMESPACE:-cicd}" listing bad
  local timeout="${E2E_HUB_APPS_TIMEOUT:-420}" interval="${E2E_HUB_APPS_INTERVAL:-10}" deadline frontend_recovery_attempted=0
  deadline=$(( SECONDS + timeout ))
  while :; do
    listing="$(_e2e_hub_kc -n "$ns" get applications.argoproj.io \
      -o 'jsonpath={range .items[?(@.spec.destination.name=="ubuntu-k3s")]}{.metadata.name}{" "}{.status.sync.status}{" "}{.status.health.status}{"\n"}{end}')"
    if [[ -z "$listing" ]]; then
      _err "[e2e] hub Applications: none target ubuntu-k3s in ${ns}; cluster-up registers the sandbox with the hub — rerun make up with the k3s-aws provider"
      return 1
    fi
    bad="$(awk '$2 != "Synced" || $3 != "Healthy"' <<< "$listing")"
    [[ -z "$bad" ]] && break
    if (( frontend_recovery_attempted == 0 )) \
      && awk '$1 == "ubuntu-k3s-shopping-cart-frontend" && $2 == "Synced" && $3 == "Degraded" {f=1} END {exit !f}' <<< "$listing" \
      && awk '$1 == "ubuntu-k3s-shopping-cart-product-catalog" && $2 == "Synced" && $3 == "Healthy" {f=1} END {exit !f}' <<< "$listing"; then
      frontend_recovery_attempted=1
      _warn "[e2e] frontend upstream recovery: product-catalog is healthy but frontend is degraded; restarting deployment/frontend once"
      _e2e_sandbox_kc -n shopping-cart-apps rollout restart deployment/frontend || \
        _warn "[e2e] frontend upstream recovery: rollout restart deployment/frontend failed; continuing to wait for hub Applications"
    fi
    if (( SECONDS >= deadline )); then
      _err "[e2e] hub Applications for ubuntu-k3s are not all Synced and Healthy after ${timeout}s: $(tr '\n' ';' <<< "$bad")"
      return 1
    fi
    _info "[e2e] hub Applications for ubuntu-k3s still converging: $(tr '\n' ';' <<< "$bad") — rechecking in ${interval}s"
    sleep "$interval"
  done
  _info "[e2e] hub Applications for ubuntu-k3s: $(wc -l <<< "$listing" | tr -d ' ') Synced and Healthy"
}

function _e2e_sandbox_set_profile() {
  local profile="${1:?profile required}" ns="${E2E_HUB_ARGOCD_NAMESPACE:-cicd}" app
  _e2e_hub_kc -n "$ns" label secret -l argocd.argoproj.io/cluster-name=ubuntu-k3s \
    "k3dm.k3d.io/e2e-profile=${profile}" --overwrite
  for app in ubuntu-k3s-shopping-cart-order ubuntu-k3s-shopping-cart-payment; do
    _run_command --soft -- kubectl --context "${E2E_HUB_CONTEXT:-k3d-k3d-cluster}" -n "$ns" \
      annotate "application.argoproj.io/${app}" argocd.argoproj.io/refresh=normal --overwrite || true
  done
}

function _e2e_sandbox_wait_gateway() {
  local want="${1:?gateway required}" timeout="${E2E_PROFILE_SYNC_TIMEOUT:-300}" deadline got
  deadline=$(( $(date +%s) + timeout ))
  while :; do
    got="$(_run_command --soft --quiet -- kubectl --context ubuntu-k3s -n shopping-cart-payment \
      get configmap payment-service-config -o 'jsonpath={.data.payment\.gateway\.default}' 2>/dev/null || true)"
    [[ "$got" == "$want" ]] && return 0
    (( $(date +%s) < deadline )) || {
      _warn "[e2e] payment.gateway.default is '${got}', not '${want}', after ${timeout}s"
      return 1
    }
    sleep 5
  done
}

function _e2e_sandbox_enable_stripe() {
  _E2E_PROFILE_SET=1
  _e2e_sandbox_set_profile stripe || return "$?"
  _e2e_sandbox_wait_gateway stripe || return "$?"
  _e2e_sandbox_kc -n shopping-cart-apps rollout restart deployment/order-service || return "$?"
  _e2e_sandbox_kc -n shopping-cart-payment rollout restart deployment/payment-service || return "$?"
  _e2e_sandbox_kc -n shopping-cart-apps rollout status deployment/order-service --timeout="${E2E_ROLLOUT_TIMEOUT}s" || return "$?"
  _e2e_sandbox_kc -n shopping-cart-payment rollout status deployment/payment-service --timeout="${E2E_ROLLOUT_TIMEOUT}s" || return "$?"
}

function _e2e_sandbox_clear_profile() {
  [[ "${_E2E_PROFILE_SET:-0}" == "1" ]] || return 0
  _E2E_PROFILE_SET=0
  _e2e_sandbox_set_profile none || _warn "[e2e] could not reset k3dm.k3d.io/e2e-profile to none on the hub"
  _e2e_sandbox_wait_gateway mock || true
  _run_command --soft -- kubectl --context ubuntu-k3s -n shopping-cart-apps rollout restart deployment/order-service || true
  _run_command --soft -- kubectl --context ubuntu-k3s -n shopping-cart-payment rollout restart deployment/payment-service || true
  _info "[e2e] sandbox profile reset to none"
}

function _e2e_sandbox_job_manifest() {
  local job_name="${1:-}" image="${2:-}" pull_policy
  if ! pull_policy="$(_e2e_image_pull_policy)"; then
    return 1
  fi
  cat <<EOF
apiVersion: batch/v1
kind: Job
metadata:
  name: ${job_name}
  namespace: ${E2E_NAMESPACE}
spec:
  backoffLimit: 0
  activeDeadlineSeconds: ${E2E_JOB_TIMEOUT}
  ttlSecondsAfterFinished: 600
  template:
    spec:
      restartPolicy: Never
      imagePullSecrets:
        - name: ghcr-pull-secret
      containers:
        - name: e2e
          image: ${image}
          imagePullPolicy: ${pull_policy}
          command:
            - sh
            - -c
            - 'npx playwright test --project=flows --no-deps tests/flows/stripe-checkout-orchestrator.spec.ts; rc=\$?; echo "__E2E_RESULTS_BEGIN__"; cat test-results/results.json 2>/dev/null || true; echo "__E2E_RESULTS_END__"; exit \$rc'
          env:
            - name: PRODUCT_CATALOG_URL
              value: http://product-catalog.shopping-cart-apps.svc:8082
            - name: BASKET_URL
              value: http://basket-service.shopping-cart-apps.svc:8083
            - name: ORDER_URL
              value: http://order-service.shopping-cart-apps.svc:8081
            - name: PAYMENT_URL
              value: http://payment-service.shopping-cart-payment.svc:8084
            - name: OAUTH2_ENABLED
              value: "true"
            - name: STRIPE_E2E
              value: "true"
            - name: KEYCLOAK_URL
              value: https://keycloak.3ai-talk.org
            - name: KEYCLOAK_REALM
              value: shopping-cart
            - name: KEYCLOAK_CLIENT_ID
              value: e2e-tests
            - name: TEST_USERNAME
              value: e2e-user
            - name: KEYCLOAK_CLIENT_SECRET
              valueFrom:
                secretKeyRef:
                  name: e2e-keycloak-credentials
                  key: client-secret
            - name: TEST_PASSWORD
              valueFrom:
                secretKeyRef:
                  name: e2e-keycloak-credentials
                  key: user-password
            - name: STRIPE_SECRET_KEY
              valueFrom:
                secretKeyRef:
                  name: stripe-e2e
                  key: sk_test
            - name: CI
              value: "true"
EOF
}

function _e2e_sandbox_wait_job() {
  local job_name="${1:-}" deadline now succeeded failed
  deadline=$(( $(date +%s) + E2E_JOB_TIMEOUT ))
  while :; do
    succeeded="$(_e2e_sandbox_kc -n "$E2E_NAMESPACE" get "job/${job_name}" -o jsonpath='{.status.succeeded}' 2>/dev/null || true)"
    failed="$(_e2e_sandbox_kc -n "$E2E_NAMESPACE" get "job/${job_name}" -o jsonpath='{.status.failed}' 2>/dev/null || true)"
    if [[ "${succeeded:-0}" -ge 1 ]] 2>/dev/null; then
      return 0
    fi
    if [[ "${failed:-0}" -ge 1 ]] 2>/dev/null; then
      return 1
    fi
    now=$(date +%s)
    (( now < deadline )) || return 1
    sleep 5
  done
}

function _e2e_sandbox_provision_secrets() {
  local _github_user="" _ghcr_pat="" stripe_secret_key=""
  local restore_xtrace=0
  case "$-" in *x*) restore_xtrace=1; set +x ;; esac
  shopping_cart_resolve_ghcr_pat
  stripe_secret_key="${E2E_STRIPE_SECRET_KEY:-}"
  if [[ -z "$stripe_secret_key" ]]; then
    stripe_secret_key="$(_no_trace security find-generic-password -s k3dm-stripe-sk-test -w 2>/dev/null || true)"
  fi
  if [[ -z "$stripe_secret_key" ]]; then
    _warn "[e2e] Keychain item k3dm-stripe-sk-test is missing"
    if (( restore_xtrace )); then set -x; fi
    return 1
  fi

  _e2e_sandbox_kc create namespace "$E2E_NAMESPACE" \
    --dry-run=client -o yaml | _e2e_sandbox_kc apply -f -
  local ghcr_auth ghcr_dockerconfig ghcr_dockerconfig_b64
  ghcr_auth="$(printf '%s:%s' "$_github_user" "$_ghcr_pat" | base64 | tr -d '\n')"
  ghcr_dockerconfig="{\"auths\":{\"ghcr.io\":{\"auth\":\"${ghcr_auth}\"}}}"
  ghcr_dockerconfig_b64="$(printf '%s' "$ghcr_dockerconfig" | base64 | tr -d '\n')"
  _e2e_sandbox_kc apply -f - <<EOF
apiVersion: v1
kind: Secret
metadata:
  name: ghcr-pull-secret
  namespace: ${E2E_NAMESPACE}
type: kubernetes.io/dockerconfigjson
data:
  .dockerconfigjson: ${ghcr_dockerconfig_b64}
EOF
  _e2e_sandbox_kc -n "$E2E_NAMESPACE" patch serviceaccount default \
    -p '{"imagePullSecrets": [{"name": "ghcr-pull-secret"}]}'
  printf '%s' "$stripe_secret_key" | _e2e_sandbox_kc create secret generic stripe-e2e \
    --from-file=sk_test=/dev/stdin \
    -n "$E2E_NAMESPACE" \
    --dry-run=client -o yaml | _e2e_sandbox_kc apply -f -
  if (( restore_xtrace )); then set -x; fi
}

function _e2e_sandbox_provision_keycloak_credentials() {
  cat <<'YAML' | _e2e_sandbox_kc apply -f -
apiVersion: external-secrets.io/v1
kind: ExternalSecret
metadata:
  name: e2e-keycloak-credentials
  namespace: shopping-cart-apps
  labels:
    app.kubernetes.io/part-of: k3dm-e2e
spec:
  refreshInterval: 0s
  secretStoreRef:
    name: vault-backend
    kind: ClusterSecretStore
  target:
    name: e2e-keycloak-credentials
    creationPolicy: Owner
  data:
    - secretKey: client-secret
      remoteRef:
        key: secret/data/keycloak/e2e
        property: client_secret
    - secretKey: user-password
      remoteRef:
        key: secret/data/keycloak/e2e
        property: user_password
YAML
  if ! _e2e_sandbox_kc -n "$E2E_NAMESPACE" wait --for=condition=Ready externalsecret/e2e-keycloak-credentials --timeout="${E2E_ESO_TIMEOUT:-90}s"; then
    _err "[e2e] ExternalSecret e2e-keycloak-credentials did not become Ready — check Vault secret/keycloak/e2e and the sandbox ESO log"
    return 1
  fi
}

function _e2e_sandbox_preflight_auth() {
  local service="k3dm-acg-pluralsight" credentials_loadable=1 profile_dir
  local account unreadable=""
  profile_dir="${PLAYWRIGHT_AUTH_DIR:-${HOME}/.local/share/k3d-manager/pw-profile}"

  if [[ -z "${_ACG_SANDBOX_URL:-}" ]]; then
    _err "[e2e] _ACG_SANDBOX_URL is empty; set the ACG sandbox URL before Tier 2"
    return 1
  fi
  if [[ "${K3DM_ACG_SKIP_SESSION_CHECK:-0}" == "1" ]]; then
    _err "[e2e] Tier 2 refuses to run with K3DM_ACG_SKIP_SESSION_CHECK=1; unset the local debugging aid"
    return 1
  fi
  for account in username password; do
    if ! _secret_load_data "$service" "$account" >/dev/null 2>&1; then
      credentials_loadable=0
      unreadable="${unreadable:+${unreadable},}${account}"
    fi
  done

  export K3DM_ACG_REQUIRE_CREDENTIALS=1

  if (( credentials_loadable )); then
    _info "[e2e] ACG preflight: service=${service} credentials_loadable=true K3DM_ACG_REQUIRE_CREDENTIALS=1"
    return 0
  fi
  _err "[e2e] ACG preflight: service=${service} credentials_loadable=false unreadable=${unreadable}; this is the same loader the session check uses, so a value it cannot read is a value unattended login will never see — the entry is absent, the login keychain is locked (security reports 'User interaction is not allowed' on reads), or the value was stored empty; add the personal no-MFA account under the accounts username and password via the ACG auto-login enablement guide (profile_dir=${profile_dir} exists but proves nothing about session validity); markers: ACG_SESSION_OK=authenticated, ACG_LOGIN_MFA_REQUIRED=MFA refused, ACG_SESSION_EXPIRED=not authenticated, ACG_CREDENTIALS_REQUIRED=fail-closed credential gate"
  return 1
}

function e2e_sandbox_preview() {
  local candidate_digest="${1:-}" output line

  _e2e_load_deps
  if ! declare -f acg_extend_playwright >/dev/null 2>&1 && [[ -r "${PLUGINS_DIR}/acg.sh" ]]; then
    # shellcheck source=/dev/null
    source "${PLUGINS_DIR}/acg.sh"
  fi
  if output="$(_e2e_sandbox_preflight_auth 2>&1)"; then
    printf '%s\n' '[e2e-preview] acg login: ok'
  else
    if [[ -n "$output" ]]; then
      while IFS= read -r line; do
        printf '[e2e-preview] %s\n' "$line"
      done <<< "$output"
    fi
    return 1
  fi

  if _e2e_sandbox_cluster_ready; then
    printf '%s\n' '[e2e-preview] ubuntu-k3s: ready — would reuse it'
  else
    printf '%s\n' '[e2e-preview] ubuntu-k3s: absent or not ready — would run make up CLUSTER_PROVIDER=k3s-aws'
  fi

  if output="$(_e2e_sandbox_preflight_hub 2>&1)"; then
    printf '%s\n' '[e2e-preview] hub: ok'
  else
    if [[ -n "$output" ]]; then
      while IFS= read -r line; do
        printf '[e2e-preview] %s\n' "$line"
      done <<< "$output"
    fi
    return 1
  fi

  if [[ -n "$candidate_digest" ]]; then
    printf '[e2e-preview] digest: %s\n' "$candidate_digest"
  else
    printf '%s\n' '[e2e-preview] digest: default (none given)'
  fi
  printf '%s\n' '[e2e-preview] no changes made; rerun with confirm to run Tier 2'
}

function e2e_verify_sandbox() {
  local run_id candidate_digest="${1:-}" job_name image manifest_file rc=1 phase_rc via token lock_meta lock_owner lock_pid age now lock_state
  E2E_SANDBOX_LOCK="${E2E_SANDBOX_LOCK:-${E2E_REPORT_DIR}/sandbox.lock}"
  via="${K3DM_E2E_VIA:-tmux}"
  case "$via" in slack|bridge|tmux) ;; *) via=tmux ;; esac
  mkdir -p "$(dirname "$E2E_SANDBOX_LOCK")" || return 1
  token="$(od -An -N16 -tx1 /dev/urandom | tr -d ' \n')" || return 1
  if ! mkdir "$E2E_SANDBOX_LOCK" 2>/dev/null; then
    lock_meta="${E2E_SANDBOX_LOCK}/meta"
    lock_owner="" lock_pid="" age="unknown"
    if [[ -r "$lock_meta" ]] && grep -Eq '^owner=[^[:space:]]+ pid=[0-9]+ ts=[0-9]+ via=[^[:space:]]+ token=[^[:space:]]+$' "$lock_meta"; then
      lock_owner="$(sed -n 's/.*owner=\([^ ]*\).*/\1/p' "$lock_meta")"
      lock_pid="$(sed -n 's/.*pid=\([0-9]*\).*/\1/p' "$lock_meta")"
      now="$(date +%s)"
      age=$((now - $(sed -n 's/.*ts=\([0-9]*\).*/\1/p' "$lock_meta")))
      (( age < 0 )) && age=0
      if [[ "$lock_owner" == "$( _e2e_host_name )" ]]; then
        if kill -0 "$lock_pid" 2>/dev/null; then lock_state=alive; else lock_state='stale: pid not running'; fi
      else lock_state='holder unknown'; fi
      via="$(sed -n 's/.*via=\([^ ]*\).*/\1/p' "$lock_meta")"
    else
      lock_state='holder unknown'
    fi
    _err "[e2e] sandbox busy (lock: ${E2E_SANDBOX_LOCK}; via=${via} age=${age}s; ${lock_state}); not running"
    _err "[e2e] to clear a stale lock: rm -rf '${E2E_SANDBOX_LOCK}' (remote: docs/howto/tailscale-break-glass.md)"
    return 1
  fi
  printf 'owner=%s pid=%s ts=%s via=%s token=%s\n' "$( _e2e_host_name )" "$$" "$(date +%s)" "$via" "$token" > "${E2E_SANDBOX_LOCK}/meta" || { rmdir "$E2E_SANDBOX_LOCK"; return 1; }
  _E2E_SANDBOX_LOCK_TOKEN="$token"
  trap '_e2e_sandbox_exit_trap' EXIT
  trap 'exit 130' INT
  trap 'exit 143' TERM
  trap 'exit 129' HUP
  local old_tier="${E2E_TIER}" old_project="${E2E_PROJECT}"
  _e2e_load_deps
  phase_rc=$?; [[ "$phase_rc" -eq 0 ]] || exit "$phase_rc"
  if ! declare -f acg_extend_playwright >/dev/null 2>&1 && [[ -r "${PLUGINS_DIR}/acg.sh" ]]; then
    # shellcheck source=/dev/null
    source "${PLUGINS_DIR}/acg.sh"
    phase_rc=$?; [[ "$phase_rc" -eq 0 ]] || exit "$phase_rc"
  fi
  export E2E_TIER=sandbox E2E_PROJECT=stripe
  run_id="$(date +%s)-${RANDOM}"
  job_name="e2e-sandbox-run-${run_id}"
  image="${E2E_IMAGE}:${E2E_IMAGE_TAG}"
  _E2E_RUN_ID="$run_id"
  _E2E_CANDIDATE_DIGEST="$candidate_digest"
  _E2E_REPORT_DIR="$E2E_REPORT_DIR"
  _E2E_ACTIVE_PHASE="preflight"
  _E2E_SUMMARY_WRITTEN=0
  _E2E_PROFILE_SET=0
  mkdir -p "$E2E_REPORT_DIR"
  phase_rc=$?; [[ "$phase_rc" -eq 0 ]] || exit "$phase_rc"
  _e2e_sandbox_preflight_auth
  phase_rc=$?; [[ "$phase_rc" -eq 0 ]] || exit "$phase_rc"
  if [[ "${E2E_SANDBOX_PROVISION:-0}" == "1" ]] && ! _e2e_sandbox_cluster_ready; then
    _E2E_ACTIVE_PHASE="preflight-hub"
    _e2e_sandbox_preflight_hub
    phase_rc=$?; [[ "$phase_rc" -eq 0 ]] || exit "$phase_rc"
    _E2E_ACTIVE_PHASE="provisioning-sandbox"
    _e2e_sandbox_provision_cluster
    phase_rc=$?; [[ "$phase_rc" -eq 0 ]] || exit "$phase_rc"
  fi
  _E2E_ACTIVE_PHASE="preflight-cluster"
  _e2e_sandbox_preflight_cluster
  phase_rc=$?; [[ "$phase_rc" -eq 0 ]] || exit "$phase_rc"
  _E2E_ACTIVE_PHASE="preflight-hub"
  _e2e_sandbox_preflight_hub
  phase_rc=$?; [[ "$phase_rc" -eq 0 ]] || exit "$phase_rc"
  _E2E_ACTIVE_PHASE="extending-sandbox"
  if [[ "$via" == slack || "$via" == bridge ]]; then
    export K3DM_NONINTERACTIVE=1 K3DM_ACG_NO_GHOST_RECOVERY=1
    _E2E_ACTIVE_PHASE="acg-session"
    _cdp_ensure_acg_session || exit "$?"
  fi
  _E2E_ACTIVE_PHASE="extending-sandbox"
  acg_extend_playwright "${_ACG_SANDBOX_URL:-}"
  phase_rc=$?; [[ "$phase_rc" -eq 0 ]] || exit "$phase_rc"
  _E2E_ACTIVE_PHASE="checking-nodes"
  _e2e_sandbox_kc get nodes -o wide
  phase_rc=$?; [[ "$phase_rc" -eq 0 ]] || exit "$phase_rc"
  _E2E_ACTIVE_PHASE="checking-hub-apps"
  _e2e_sandbox_hub_apps_ready
  phase_rc=$?; [[ "$phase_rc" -eq 0 ]] || exit "$phase_rc"

  _E2E_ACTIVE_PHASE="provisioning-secrets"
  _e2e_sandbox_provision_secrets
  phase_rc=$?; [[ "$phase_rc" -eq 0 ]] || exit "$phase_rc"
  _E2E_ACTIVE_PHASE="provisioning-keycloak-credentials"
  _e2e_sandbox_provision_keycloak_credentials
  phase_rc=$?; [[ "$phase_rc" -eq 0 ]] || exit "$phase_rc"

  _E2E_ACTIVE_PHASE="enabling-stripe"
  _e2e_sandbox_enable_stripe
  phase_rc=$?; [[ "$phase_rc" -eq 0 ]] || exit "$phase_rc"

  _E2E_ACTIVE_PHASE="running-playwright"
  manifest_file="$(mktemp -t e2e-sandbox-job.XXXXXX)"
  phase_rc=$?; [[ "$phase_rc" -eq 0 ]] || exit "$phase_rc"
  _e2e_sandbox_job_manifest "$job_name" "$image" > "$manifest_file"
  phase_rc=$?; [[ "$phase_rc" -eq 0 ]] || exit "$phase_rc"
  _e2e_sandbox_kc apply -f "$manifest_file"
  phase_rc=$?; [[ "$phase_rc" -eq 0 ]] || exit "$phase_rc"
  _run_command -- rm -f "$manifest_file"
  rc=0
  _e2e_sandbox_wait_job "$job_name" || rc=$?
  _run_command -- mkdir -p "$E2E_REPORT_DIR"
  _e2e_sandbox_kc -n "$E2E_NAMESPACE" logs "job/${job_name}" > "${E2E_REPORT_DIR}/${run_id}.log" 2>/dev/null || true
  _E2E_ACTIVE_PHASE="recording-result"
  _e2e_write_summary "$run_id" "$candidate_digest" "$rc" "${_E2E_ACTIVE_PHASE}"
  _E2E_SUMMARY_WRITTEN=1
  _e2e_write_result_event "$run_id"
  _e2e_sandbox_cleanup
  E2E_TIER="$old_tier" E2E_PROJECT="$old_project" export E2E_TIER E2E_PROJECT
  trap - EXIT INT TERM HUP
  _e2e_sandbox_lock_release
  return "$rc"
}

function _e2e_sandbox_lock_release() {
  local lock_meta="${E2E_SANDBOX_LOCK:-${E2E_REPORT_DIR}/sandbox.lock}"
  [[ -n "${_E2E_SANDBOX_LOCK_TOKEN:-}" && -r "${lock_meta}/meta" ]] || return 0
  if grep -Eq "(^|[[:space:]])token=${_E2E_SANDBOX_LOCK_TOKEN}([[:space:]]|$)" "${lock_meta}/meta"; then
    rm -f "${lock_meta}/meta" && rmdir "$lock_meta" 2>/dev/null || true
  fi
  _E2E_SANDBOX_LOCK_TOKEN=""
}

function _e2e_sandbox_cleanup() {
  _e2e_sandbox_clear_profile
  _run_command --soft -- kubectl --context ubuntu-k3s -n shopping-cart-apps delete externalsecret e2e-keycloak-credentials --ignore-not-found --wait=false --request-timeout=30s || true
}

function _e2e_sandbox_exit_trap() {
  local rc=$?
  set +e
  if [[ -n "${_E2E_RUN_ID:-}" ]]; then
    _e2e_sandbox_cleanup
    if [[ "${_E2E_SUMMARY_WRITTEN:-0}" -eq 0 ]]; then
      _e2e_write_summary "${_E2E_RUN_ID}" "${_E2E_CANDIDATE_DIGEST:-}" "$rc" "${_E2E_ACTIVE_PHASE:-unknown}" || true
      _e2e_write_result_event "${_E2E_RUN_ID}" || true
    fi
  fi
  trap - EXIT
  _e2e_sandbox_lock_release
  exit "$rc"
}

function _e2e_dump_substrate_diagnostics() {
  local name="${1:-}" run_id="${2:-unknown}"
  [[ -z "$name" ]] && return 0
  local kubeconfig out deploy
  kubeconfig="$(_vcluster_kubeconfig_path "$name")"
  out="${_E2E_REPORT_DIR:-$E2E_REPORT_DIR}/${run_id}.substrate.txt"
  (
    umask 077
    {
      echo "### pods"
      KUBECONFIG="$kubeconfig" _run_command --no-exit -- kubectl -n "$E2E_NAMESPACE" \
        --request-timeout=10s get pods -o wide
      echo "### warning events"
      KUBECONFIG="$kubeconfig" _run_command --no-exit -- kubectl -n "$E2E_NAMESPACE" \
        --request-timeout=10s get events --field-selector type=Warning --sort-by=.lastTimestamp
      for deploy in postgres redis rabbitmq product-catalog basket order keycloak payment; do
        echo "### logs deployment/${deploy}"
        KUBECONFIG="$kubeconfig" _run_command --no-exit -- kubectl -n "$E2E_NAMESPACE" \
          --request-timeout=10s logs "deployment/${deploy}" --all-containers --tail=40
      done
    } > "$out" 2>&1
  )
  _warn "[e2e] substrate deploy failed; pods, warning events and logs saved to ${out}"
  awk '/^### warning events/{p=1;next} /^### /{p=0} p' "$out" | tail -n 15 >&2 || true
}

function _e2e_exit_trap() {
  local rc=$?
  set +e
  local publish_run_id=""
  if [[ -n "${_E2E_RUN_ID:-}" ]] && [[ "${_E2E_SUMMARY_WRITTEN:-0}" -eq 0 ]]; then
    _e2e_write_summary "${_E2E_RUN_ID}" "${_E2E_CANDIDATE_DIGEST:-}" "$rc" "${_E2E_ACTIVE_PHASE:-unknown}" || true
    publish_run_id="${_E2E_RUN_ID}"
  fi

  # Teardown is deliberately ahead of the result event. It frees the vclusters namespace,
  # which is shared by every run on this runner, so a later step that exits the shell must
  # not be able to starve it. The summary is a local file write and safe to keep first; the
  # result event talks to the hub and stays last, where its failure costs only a dashboard
  # point. Teardown removes the per-run log and kubeconfig, never the summary JSON the
  # publish reads, so the order is safe.
  if (( rc != 0 )) && [[ "${_E2E_ACTIVE_PHASE:-}" == "deploying-substrate" ]]; then
    _e2e_dump_substrate_diagnostics "${_E2E_ACTIVE_NAME:-}" "${_E2E_RUN_ID:-unknown}" || true
  fi
  _e2e_teardown "${_E2E_ACTIVE_NAME:-}" || true
  [[ -n "$publish_run_id" ]] && { _e2e_write_result_event "$publish_run_id" || true; }
  trap - EXIT
  exit "$rc"
}

function _e2e_teardown() {
  local name="${1:-}"
  [[ -z "$name" ]] && return 0
  vcluster_destroy "$name" || _warn "e2e: teardown of ${name} failed (manual cleanup may be needed)"

  # Keep cleanup idempotent even when the vCluster API is already gone. In
  # that case vcluster_destroy can return before removing its proxy and
  # kubeconfig, leaving local processes and credentials behind after a failed
  # run. These best-effort removals are safe when destroy already completed.
  local kubeconfig=""
  if declare -f _vcluster_kubeconfig_path >/dev/null 2>&1; then
    kubeconfig="$(_vcluster_kubeconfig_path "$name" 2>/dev/null || true)"
  fi
  if [[ -n "$kubeconfig" && -f "$kubeconfig" ]]; then
    _run_command -- rm -f "$kubeconfig" || true
  fi
  if declare -f _vcluster_remove_proxy >/dev/null 2>&1; then
    _vcluster_remove_proxy "$name" || true
  fi

  # JSON summaries are the durable audit record; per-run logs are transient
  # and can otherwise accumulate indefinitely on the host.
  if [[ -n "${_E2E_RUN_ID:-}" && -n "${E2E_REPORT_DIR:-}" ]]; then
    _run_command -- rm -f "${E2E_REPORT_DIR}/${_E2E_RUN_ID}.log" || true
  fi
}

function _e2e_wait_vcluster_ready() {
  local kubeconfig="${1:-}"
  local name="${2:-}"
  [[ -z "$kubeconfig" ]] && _err "e2e: _e2e_wait_vcluster_ready requires a kubeconfig"

  local now deadline next_refresh
  now=$(date +%s)
  deadline=$(( now + E2E_VCLUSTER_READY_TIMEOUT ))
  next_refresh=$(( now + E2E_VCLUSTER_READY_REFRESH_INTERVAL ))
  _info "[e2e] Waiting for vCluster API to be ready (timeout ${E2E_VCLUSTER_READY_TIMEOUT}s)"
  # Do-while: the deadline bounds how long to keep retrying, never whether to
  # try at all. date +%s is integer-second, so a pre-test guard can see the
  # clock tick past a short deadline before the first probe and return
  # not-ready having asked nothing.
  while :; do
    # Soft probe: a failed /readyz must RETURN non-zero, never exit. A bare
    # _run_command calls _err -> exit on failure, which (bypassing this if)
    # would kill the whole harness on the first not-ready probe.
    if KUBECONFIG="$kubeconfig" _run_command --no-exit --quiet -- \
        kubectl get --raw='/readyz' >/dev/null 2>&1; then
      _info "[e2e] vCluster API is ready"
      return 0
    fi
    # vcluster 0.36.x's background-proxy port-forward dies on the syncer's
    # startup restart and never reconnects; recreate it so the pinned-port
    # kubeconfig can reach the current pod on the next probe. Refresh on its
    # own (slower) cadence so we do not hammer a still-starting syncer.
    if [[ -n "$name" ]] && (( now >= next_refresh )) \
        && declare -f _vcluster_refresh_connection >/dev/null 2>&1; then
      _vcluster_refresh_connection "$name"
      next_refresh=$(( now + E2E_VCLUSTER_READY_REFRESH_INTERVAL ))
    fi
    now=$(date +%s)
    (( now < deadline )) || break
    sleep "$E2E_VCLUSTER_READY_INTERVAL"
  done
  _err "e2e: vCluster API not ready within ${E2E_VCLUSTER_READY_TIMEOUT}s"
}

function _e2e_deploy_substrate() {
  local kubeconfig="${1:-}"
  local candidate_digest="${2:-}"
  [[ -z "$kubeconfig" ]] && _err "e2e: _e2e_deploy_substrate requires a kubeconfig"

  _e2e_provision_pull_secret "$kubeconfig"
  _e2e_provision_keycloak_secret "$kubeconfig"

  _info "[e2e] Applying substrate bundle (scripts/etc/e2e) into ${E2E_NAMESPACE}"
  _e2e_kc "$kubeconfig" apply -k "${SCRIPT_DIR}/etc/e2e"

  if [[ -n "$candidate_digest" ]]; then
    _info "[e2e] Overriding ${E2E_SERVICE_UNDER_TEST} image with candidate ${candidate_digest}"
    _e2e_kc "$kubeconfig" -n "$E2E_NAMESPACE" set image \
      "deployment/${E2E_SERVICE_UNDER_TEST}" "${E2E_SERVICE_UNDER_TEST}=${candidate_digest}"
  fi

  local rollout
  for rollout in postgres redis rabbitmq product-catalog basket order keycloak payment; do
    _info "[e2e] Waiting for rollout: ${rollout}"
    _e2e_kc "$kubeconfig" -n "$E2E_NAMESPACE" rollout status \
      "deployment/${rollout}" --timeout="${E2E_ROLLOUT_TIMEOUT}s"
  done

  _info "[e2e] Waiting for seed job to complete"
  _e2e_kc "$kubeconfig" -n "$E2E_NAMESPACE" wait \
    --for=condition=complete "job/product-catalog-seed" --timeout="${E2E_ROLLOUT_TIMEOUT}s"
}

function _e2e_provision_pull_secret() {
  local kubeconfig="${1:-}"
  local _github_user="" _ghcr_pat=""
  local restore_xtrace=0
  case "$-" in *x*) restore_xtrace=1; set +x ;; esac
  shopping_cart_resolve_ghcr_pat

  _e2e_kc "$kubeconfig" create namespace "$E2E_NAMESPACE" \
    --dry-run=client -o yaml | _e2e_kc "$kubeconfig" apply -f -

  _e2e_provision_datastore_secret "$kubeconfig"

  local ghcr_auth ghcr_dockerconfig ghcr_dockerconfig_b64
  ghcr_auth="$(printf '%s:%s' "$_github_user" "$_ghcr_pat" | base64 | tr -d '\n')"
  ghcr_dockerconfig="{\"auths\":{\"ghcr.io\":{\"auth\":\"${ghcr_auth}\"}}}"
  ghcr_dockerconfig_b64="$(printf '%s' "$ghcr_dockerconfig" | base64 | tr -d '\n')"
  _e2e_kc "$kubeconfig" apply -f - <<EOF
apiVersion: v1
kind: Secret
metadata:
  name: ghcr-pull-secret
  namespace: ${E2E_NAMESPACE}
type: kubernetes.io/dockerconfigjson
data:
  .dockerconfigjson: ${ghcr_dockerconfig_b64}
EOF

  _e2e_kc "$kubeconfig" -n "$E2E_NAMESPACE" patch serviceaccount default \
    -p '{"imagePullSecrets": [{"name": "ghcr-pull-secret"}]}'
  if (( restore_xtrace )); then set -x; fi
}

function _e2e_provision_datastore_secret() {
  local kubeconfig="${1:-}" postgres_password redis_password rabbitmq_password payment_encryption_key
  postgres_password="${E2E_POSTGRES_PASSWORD:-$(od -An -N24 -tx1 /dev/urandom | tr -d ' \n')}"
  redis_password="${E2E_REDIS_PASSWORD:-$(od -An -N24 -tx1 /dev/urandom | tr -d ' \n')}"
  rabbitmq_password="${E2E_RABBITMQ_PASSWORD:-$(od -An -N24 -tx1 /dev/urandom | tr -d ' \n')}"
  payment_encryption_key="${E2E_PAYMENT_ENCRYPTION_KEY:-$(od -An -N32 -tx1 /dev/urandom | tr -d ' \n')}"
  local manifest postgres_entry redis_entry rabbitmq_entry payment_entry
  postgres_entry=$(printf '%s' "$postgres_password" | _k8s_secret_entry postgres-password) || return 1
  redis_entry=$(printf '%s' "$redis_password" | _k8s_secret_entry redis-password) || return 1
  rabbitmq_entry=$(printf '%s' "$rabbitmq_password" | _k8s_secret_entry rabbitmq-password) || return 1
  payment_entry=$(printf '%s' "$payment_encryption_key" | _k8s_secret_entry payment-encryption-key) || return 1
  manifest=$(printf '%s\n%s\n%s\n%s\n' "$postgres_entry" "$redis_entry" "$rabbitmq_entry" "$payment_entry" |
    _k8s_secret_manifest e2e-datastore-credentials "$E2E_NAMESPACE") || return 1
  printf '%s' "$manifest" | _e2e_kc "$kubeconfig" apply -f -
}

function _e2e_provision_keycloak_secret() {
  local kubeconfig="${1:-}" client_secret user_password
  client_secret="${E2E_KC_CLIENT_SECRET:-$(od -An -N24 -tx1 /dev/urandom | tr -d ' \n')}"
  user_password="${E2E_KC_USER_PASSWORD:-$(od -An -N24 -tx1 /dev/urandom | tr -d ' \n')}"
  local manifest client_entry user_entry
  client_entry=$(printf '%s' "$client_secret" | _k8s_secret_entry client-secret) || return 1
  user_entry=$(printf '%s' "$user_password" | _k8s_secret_entry user-password) || return 1
  manifest=$(printf '%s\n%s\n' "$client_entry" "$user_entry" |
    _k8s_secret_manifest e2e-keycloak-credentials "$E2E_NAMESPACE") || return 1
  printf '%s' "$manifest" | _e2e_kc "$kubeconfig" apply -f -
}

function _e2e_job_manifest() {
  local job_name="${1:-}"
  local image="${2:-}"
  local pull_policy
  if ! pull_policy="$(_e2e_image_pull_policy)"; then
    return 1
  fi
  cat <<EOF
apiVersion: batch/v1
kind: Job
metadata:
  name: ${job_name}
  namespace: ${E2E_NAMESPACE}
  labels:
    app.kubernetes.io/name: e2e-runner
    app.kubernetes.io/part-of: shopping-cart-e2e
spec:
  backoffLimit: 0
  activeDeadlineSeconds: ${E2E_JOB_TIMEOUT}
  ttlSecondsAfterFinished: 600
  template:
    metadata:
      labels:
        app.kubernetes.io/name: e2e-runner
        app.kubernetes.io/part-of: shopping-cart-e2e
    spec:
      restartPolicy: Never
      imagePullSecrets:
      - name: ghcr-pull-secret
      containers:
      - name: e2e
        image: ${image}
        imagePullPolicy: ${pull_policy}
        command:
        - sh
        - -c
        - 'npx playwright test --project=api --project=flows; rc=\$?; echo "__E2E_RESULTS_BEGIN__"; cat test-results/results.json 2>/dev/null || true; echo "__E2E_RESULTS_END__"; exit \$rc'
        env:
        - name: PRODUCT_CATALOG_URL
          value: http://product-catalog.${E2E_NAMESPACE}.svc:8000
        - name: BASKET_URL
          value: http://basket.${E2E_NAMESPACE}.svc:8083
        - name: ORDER_URL
          value: http://order.${E2E_NAMESPACE}.svc:8080
        - name: PAYMENT_URL
          value: http://payment.${E2E_NAMESPACE}.svc:8084
        - name: OAUTH2_ENABLED
          value: "false"
        - name: KEYCLOAK_URL
          value: http://keycloak:8080
        - name: KEYCLOAK_REALM
          value: shopping-cart
        - name: KEYCLOAK_CLIENT_ID
          value: e2e-tests
        - name: TEST_USERNAME
          value: e2e-user
        - name: KEYCLOAK_CLIENT_SECRET
          valueFrom:
            secretKeyRef:
              name: e2e-keycloak-credentials
              key: client-secret
        - name: TEST_PASSWORD
          valueFrom:
            secretKeyRef:
              name: e2e-keycloak-credentials
              key: user-password
        - name: CI
          value: "true"
EOF
}

function _e2e_run_job() {
  local kubeconfig="${1:-}"
  local run_id="${2:-}"
  local job_name="e2e-run-${run_id}"
  local image="${E2E_IMAGE}:${E2E_IMAGE_TAG}"
  _E2E_EXIT=1

  _info "[e2e] Launching Playwright Job ${job_name} (image ${image})"
  local manifest_file
  manifest_file="$(mktemp -t e2e-job.XXXXXX)"
  _e2e_job_manifest "$job_name" "$image" > "$manifest_file"
  _e2e_kc "$kubeconfig" apply -f "$manifest_file"
  _run_command -- rm -f "$manifest_file"

  local job_rc=0
  _e2e_wait_job "$kubeconfig" "$job_name" || job_rc="$?"

  _run_command -- mkdir -p "$E2E_REPORT_DIR"
  _e2e_kc "$kubeconfig" -n "$E2E_NAMESPACE" logs "job/${job_name}" \
    > "${E2E_REPORT_DIR}/${run_id}.log" 2>/dev/null || true

  _E2E_EXIT="$job_rc"
  return 0
}

function _e2e_wait_job() {
  local kubeconfig="${1:-}"
  local job_name="${2:-}"
  local deadline succeeded failed now
  deadline=$(( $(date +%s) + E2E_JOB_TIMEOUT ))

  while :; do
    succeeded="$(_e2e_kc "$kubeconfig" -n "$E2E_NAMESPACE" get "job/${job_name}" \
      -o jsonpath='{.status.succeeded}' 2>/dev/null || true)"
    failed="$(_e2e_kc "$kubeconfig" -n "$E2E_NAMESPACE" get "job/${job_name}" \
      -o jsonpath='{.status.failed}' 2>/dev/null || true)"
    if [[ "${succeeded:-0}" -ge 1 ]] 2>/dev/null; then
      return 0
    fi
    if [[ "${failed:-0}" -ge 1 ]] 2>/dev/null; then
      return 1
    fi
    now="$(date +%s)"
    if (( now >= deadline )); then
      _warn "[e2e] Job ${job_name} did not finish within ${E2E_JOB_TIMEOUT}s"
      return 1
    fi
    sleep 5
  done
}

function _e2e_write_summary() {
  local run_id="${1:-}"
  local candidate_digest="${2:-}"
  local rc="${3:-1}"
  local phase="${4:-unknown}"
  local log_file="${E2E_REPORT_DIR}/${run_id}.log"
  local summary_file="${E2E_REPORT_DIR}/${run_id}.json"
  local failures_file="${E2E_REPORT_DIR}/${run_id}.failures.json"

  _run_command -- mkdir -p "$E2E_REPORT_DIR"

  local commit
  commit="$(git -C "${SCRIPT_DIR}/.." rev-parse HEAD 2>/dev/null || echo unknown)"

  E2E_RUN_ID="$run_id" \
  E2E_SERVICE="$E2E_SERVICE_UNDER_TEST" \
  E2E_CANDIDATE="$candidate_digest" \
  E2E_RC="$rc" \
  E2E_PHASE="$phase" \
  E2E_COMMIT="$commit" \
  E2E_LIB_DIR="${SCRIPT_DIR}/lib" \
  E2E_LOG="$log_file" \
  E2E_RUNNER="${E2E_RUNNER:-local-m4}" \
  E2E_TIER="${E2E_TIER:-vcluster}" \
  E2E_PROJECT="${E2E_PROJECT:-api+flows}" \
  python3 - "$summary_file" "$failures_file" <<'PY'
import json, os, re, sys

sys.path.insert(0, os.environ["E2E_LIB_DIR"])
from hermes.e2e_triage import classify, redact, service_for

summary_path = sys.argv[1]
failures_path = sys.argv[2]
run_id = os.environ["E2E_RUN_ID"]
service = os.environ["E2E_SERVICE"]
candidate = os.environ.get("E2E_CANDIDATE") or None
rc = int(os.environ["E2E_RC"])
phase = os.environ.get("E2E_PHASE", "unknown")
commit = os.environ["E2E_COMMIT"]
log_path = os.environ["E2E_LOG"]
runner = os.environ.get("E2E_RUNNER") or "local-m4"
tier = os.environ.get("E2E_TIER") or "vcluster"
project = os.environ.get("E2E_PROJECT") or "api+flows"

passed = total = failed = duration = None
failures = []
failure_groups = []
try:
    with open(log_path, "r", encoding="utf-8", errors="replace") as fh:
        raw = fh.read()
    m = re.search(r"__E2E_RESULTS_BEGIN__(.*)__E2E_RESULTS_END__", raw, re.S)
    if m:
        data = json.loads(m.group(1).strip())
        stats = data.get("stats", {})
        expected = stats.get("expected", 0)
        unexpected = stats.get("unexpected", 0)
        flaky = stats.get("flaky", 0)
        skipped = stats.get("skipped", 0)
        passed = expected
        failed = unexpected
        total = expected + unexpected + flaky + skipped
        if "duration" in stats:
            duration = round(stats["duration"] / 1000.0, 3)
        def walk_suites(suites, inherited_file=""):
            for suite in suites if isinstance(suites, list) else []:
                if not isinstance(suite, dict):
                    continue
                suite_file = suite.get("file") or inherited_file
                for spec in suite.get("specs", []) if isinstance(suite.get("specs"), list) else []:
                    if not isinstance(spec, dict):
                        continue
                    spec_file = spec.get("file") or suite_file
                    for test in spec.get("tests", []) if isinstance(spec.get("tests"), list) else []:
                        if len(failures) >= 200 or not isinstance(test, dict):
                            continue
                        results = test.get("results")
                        last = results[-1] if isinstance(results, list) and results else {}
                        if not isinstance(last, dict) or last.get("status") not in ("failed", "timedOut"):
                            continue
                        error = last.get("error", "")
                        if isinstance(error, dict):
                            error = error.get("message", "")
                        error = re.sub(r"\x1b\[[0-?]*[ -/]*[@-~]", "", str(error))
                        lines = [line.strip() for line in error.splitlines() if line.strip()]
                        failures.append({
                            "file": spec_file or "",
                            "title": redact(spec.get("title") or ""),
                            "status": last["status"],
                            "error": redact(" / ".join(lines[:3]))[:300],
                        })
                walk_suites(suite.get("suites"), suite_file)
        walk_suites(data.get("suites"))
except Exception:
    pass

groups = {}
for failure in failures:
    kind, target = classify(failure)
    groups[(kind, target)] = groups.get((kind, target), 0) + 1
failure_groups = [
    {"kind": kind, "target": target, "count": count, "service": service_for(target)}
    for (kind, target), count in sorted(groups.items())
]
for failure in failures:
    failure["service"] = service_for(failure.get("file", ""))

summary = {
    "run_id": run_id,
    "tier": tier,
    "runner": runner,
    "service": service,
    "candidate_digest": candidate,
    "project": project,
    "passed": passed,
    "total": total,
    "failed": failed,
    "duration_seconds": duration,
    "timestamp": __import__("datetime").datetime.now(__import__("datetime").timezone.utc).isoformat(),
    "commit": commit,
    "exit_code": rc,
    "phase": phase,
    "result": "pass" if rc == 0 else "fail",
    "failure_groups": failure_groups,
    "failure_details": failures,
}
with open(summary_path, "w", encoding="utf-8") as fh:
    json.dump(summary, fh, indent=2, sort_keys=True)
    fh.write("\n")
try:
    with open(failures_path, "w", encoding="utf-8") as fh:
        json.dump(failures, fh, indent=2, sort_keys=True)
        fh.write("\n")
except Exception:
    pass
PY

  _info "[e2e] Summary written to ${summary_file} (exit_code=${rc})"
}

# Publish the run's result to the hub cluster's platform-ops namespace as a durable
# event ConfigMap. The long-lived vulnerability-inventory-exporter reads these
# (labelSelector k3dm.k3d.io/e2e-result=true) and emits e2e_* gauges for Grafana.
# Best-effort: a run must not fail because the hub is unreachable. Uses _kubectl
# (hub/ambient context), NOT _e2e_kc (the ephemeral vCluster is already gone by now).
function _e2e_write_result_event() {
  local run_id="${1:-}"
  local summary_file="${E2E_REPORT_DIR}/${run_id}.json"
  [[ -r "$summary_file" ]] || { _warn "[e2e] no summary to publish for ${run_id}"; return 0; }

  local manifest_file
  manifest_file="$(mktemp -t e2e-event.XXXXXX)"

  if ! E2E_SUMMARY_FILE="$summary_file" \
       E2E_EVENT_NS="$E2E_RESULT_EVENT_NAMESPACE" \
       python3 - "$manifest_file" <<'PY'
import datetime, json, os, sys

manifest_path = sys.argv[1]
ns = os.environ["E2E_EVENT_NS"]
with open(os.environ["E2E_SUMMARY_FILE"], encoding="utf-8") as fh:
    s = json.load(fh)

created_at = datetime.datetime.now(datetime.timezone.utc).isoformat()
service = s.get("service") or "unknown"
tier = s.get("tier") or "unknown"
runner = s.get("runner") or "local-m4"
event = {
    "run_id": str(s.get("run_id", "")),
    "tier": tier,
    "runner": runner,
    "service": service,
    "project": s.get("project") or "",
    "candidate_digest": s.get("candidate_digest") or "",
    "passed": "true" if s.get("result") == "pass" else "false",
    "total": str(s.get("total") if s.get("total") is not None else ""),
    "failed": str(s.get("failed") if s.get("failed") is not None else ""),
    "duration_seconds": str(s.get("duration_seconds") if s.get("duration_seconds") is not None else ""),
    "timestamp": s.get("timestamp") or created_at,
    "commit": s.get("commit") or "",
    "phase": s.get("phase") or "",
    "failure_groups": s.get("failure_groups") or [],
    "failure_details": s.get("failure_details") or [],
}

manifest = {
    "apiVersion": "v1",
    "kind": "ConfigMap",
    "metadata": {
        "generateName": "e2e-result-",
        "namespace": ns,
        "labels": {
            "k3dm.k3d.io/e2e-result": "true",
            "k3dm.k3d.io/e2e-service": service,
            "k3dm.k3d.io/e2e-tier": tier,
            "k3dm.k3d.io/e2e-runner": runner,
        },
    },
    "data": {
        "created_at": created_at,
        "event.json": json.dumps(event),
    },
}
with open(manifest_path, "w", encoding="utf-8") as fh:
    json.dump(manifest, fh)
PY
  then
    _warn "[e2e] could not build result event for ${run_id}"
    _run_command -- rm -f "$manifest_file"
    return 0
  fi

  # --no-exit is load-bearing: without it _run_command ends a failure with _err, which is
  # exit 1. This runs inside the EXIT trap, where an exit terminates the shell before
  # teardown and takes the vCluster with it, and 2>&1 hides the ERROR line that would say so.
  if _kubectl --no-exit create -f "$manifest_file" >/dev/null 2>&1; then
    _info "[e2e] Published result event to ${E2E_RESULT_EVENT_NAMESPACE} for run ${run_id}"
    _e2e_prune_result_events
  else
    _warn "[e2e] could not publish result event (hub ${E2E_RESULT_EVENT_NAMESPACE} unreachable?) — dashboards unaffected"
  fi
  _run_command -- rm -f "$manifest_file"
}

# Writer-side bound: keep only the most recent E2E_RESULT_EVENT_KEEP event
# ConfigMaps per (service,tier,runner) so etcd does not accumulate and runners do
# not evict each other's events. The exporter read is separately capped, so this
# is defence in depth. Best-effort.
function _e2e_prune_result_events() {
  local svc="$E2E_SERVICE_UNDER_TEST"
  local runner="${E2E_RUNNER:-local-m4}"
  local selector="k3dm.k3d.io/e2e-result=true,k3dm.k3d.io/e2e-service=${svc},k3dm.k3d.io/e2e-tier=${E2E_TIER},k3dm.k3d.io/e2e-runner=${runner}"
  local names
  names="$(_kubectl --no-exit -n "$E2E_RESULT_EVENT_NAMESPACE" get configmaps \
    -l "$selector" --sort-by=.metadata.creationTimestamp \
    -o jsonpath='{range .items[*]}{.metadata.name}{"\n"}{end}' 2>/dev/null || true)"
  [[ -z "$names" ]] && return 0

  local total keep_from stale name
  total="$(printf '%s\n' "$names" | grep -c . || true)"
  (( total <= E2E_RESULT_EVENT_KEEP )) && return 0
  keep_from=$(( total - E2E_RESULT_EVENT_KEEP ))
  stale="$(printf '%s\n' "$names" | head -n "$keep_from")"
  while IFS= read -r name; do
    [[ -z "$name" ]] && continue
    _kubectl --no-exit -n "$E2E_RESULT_EVENT_NAMESPACE" delete configmap "$name" >/dev/null 2>&1 || true
  done <<< "$stale"
}

# Extract the concrete "newName:newTag" image references pinned in a kustomize
# overlay. Only images with BOTH a newName and a newTag are emitted — those are
# the real registry refs the substrate pulls. Pure text parsing (no docker), so
# it is unit-testable.
function _e2e_kustomization_images() {
  local file="$1"
  [[ -r "$file" ]] || return 0
  awk '
    /^[[:space:]]*newName:[[:space:]]/ { name = $2; next }
    /^[[:space:]]*newTag:[[:space:]]/  {
      if (name != "") { print name ":" $2; name = "" }
    }
  ' "$file"
}

# Every concrete image the E2E substrate pulls: the kustomize newName:newTag
# overrides (the app images) unioned with the already-tagged images referenced
# literally in the manifests (postgres, redis, alpine, python, ...). Bare
# kustomize placeholder names (no ':') are skipped — they are remapped by the
# override block above. Pure text parsing, unit-testable.
function _e2e_substrate_images() {
  local dir="$1"
  [[ -d "$dir" ]] || return 0
  _e2e_kustomization_images "${dir}/kustomization.yaml"
  awk '$1 == "image:" && $2 ~ /:/ { print $2 }' "${dir}"/*.yaml 2>/dev/null
}

# Convert a `docker images` .CreatedAt string ("2026-08-17 10:23:45 -0700 PDT")
# to a Unix epoch. Tries BSD date (macOS) first, then GNU date (Linux/CI).
# Prints nothing and returns 1 when the timestamp cannot be parsed. Pure logic.
function _e2e_image_epoch() {
  local ts="$1"
  local dt="${ts%% [-+]*}"
  date -j -f "%Y-%m-%d %H:%M:%S" "$dt" +%s 2>/dev/null && return 0
  date -d "$dt" +%s 2>/dev/null && return 0
  return 1
}

# Return 0 if ref matches any of the remaining glob patterns. With no patterns
# it returns 1 (matches nothing). Pattern side is intentionally unquoted so
# globs like "*/vcluster-pro" work. Pure logic, unit-testable.
function _e2e_ref_matches_globs() {
  local ref="$1"
  shift
  local glob
  for glob in "$@"; do
    # shellcheck disable=SC2053
    [[ "$ref" == $glob ]] && return 0
  done
  return 1
}

function _e2e_prune_images_usage() {
  cat >&2 <<'USAGE'
Usage: e2e_prune_images [--days N] [--apply]

Prune local Docker images older than N days that are NOT part of the E2E
working set. Dry-run by default — prints what WOULD be removed and changes
nothing until you pass --apply.

Protected (never removed), regardless of age:
  - every image the E2E substrate (scripts/etc/e2e) pulls: the kustomize
    newName:newTag app images plus the tagged infra images referenced in the
    manifests (postgres, redis, alpine, python, ...)
  - the E2E test-runner image (E2E_IMAGE:E2E_IMAGE_TAG)
  - any image currently backing a container (running or stopped)
  - any repo:tag matching a pattern in E2E_IMAGE_PRUNE_KEEP (space-separated globs)

Options:
  --days N     age threshold in days (default: E2E_IMAGE_PRUNE_DAYS or 30)
  --apply      actually remove candidates (omit for a dry run)
  --dry-run    force dry run (default)
  -h, --help   show this help

Removal uses `docker image rm` (not -f): an image still referenced elsewhere is
skipped, not force-deleted. Dangling (<none>:<none>) images are left for
`docker image prune`.
USAGE
}

function e2e_prune_images() {
  local days="${E2E_IMAGE_PRUNE_DAYS:-30}"
  local apply=0

  while [[ $# -gt 0 ]]; do
    case "$1" in
      --days) days="${2:-}"; shift 2 ;;
      --days=*) days="${1#*=}"; shift ;;
      --apply|--force) apply=1; shift ;;
      --dry-run) apply=0; shift ;;
      -h|--help) _e2e_prune_images_usage; return 0 ;;
      *) _e2e_prune_images_usage; _err "e2e_prune_images: unknown argument: $1" ;;
    esac
  done

  [[ "$days" =~ ^[0-9]+$ ]] || _err "e2e_prune_images: --days must be a non-negative integer (got: ${days})"
  command -v docker >/dev/null 2>&1 || _err "e2e_prune_images: docker not found on PATH"

  local substrate_dir="${SCRIPT_DIR}/etc/e2e"

  local -a protect_refs=("${E2E_IMAGE}:${E2E_IMAGE_TAG}")
  local ref
  while IFS= read -r ref; do
    [[ -n "$ref" ]] && protect_refs+=("$ref")
  done < <(_e2e_substrate_images "$substrate_dir")

  local -A protect_ids=()
  local id
  for ref in "${protect_refs[@]}"; do
    id="$(_run_command --quiet -- docker image inspect -f '{{.Id}}' "$ref" 2>/dev/null || true)"
    [[ -n "$id" ]] && protect_ids["$id"]=1
  done

  local cid
  while IFS= read -r cid; do
    [[ -z "$cid" ]] && continue
    id="$(_run_command --quiet -- docker inspect -f '{{.Image}}' "$cid" 2>/dev/null || true)"
    [[ -n "$id" ]] && protect_ids["$id"]=1
  done < <(_run_command --quiet -- docker ps -aq 2>/dev/null || true)

  local -a keep_globs=()
  if [[ -n "${E2E_IMAGE_PRUNE_KEEP:-}" ]]; then
    read -r -a keep_globs <<< "${E2E_IMAGE_PRUNE_KEEP}"
  fi

  local now cutoff
  now="$(date +%s)"
  cutoff=$(( now - days * 86400 ))

  local removed=0 kept=0 img_id repo_tag created_at created_epoch
  _info "[e2e-prune] mode=$([[ $apply -eq 1 ]] && echo APPLY || echo DRY-RUN) threshold=${days}d protected-refs=${#protect_refs[@]}"

  while IFS='|' read -r img_id repo_tag created_at; do
    [[ -z "$img_id" ]] && continue
    [[ "$repo_tag" == "<none>:<none>" ]] && continue

    if [[ -n "${protect_ids[$img_id]:-}" ]]; then
      kept=$((kept + 1)); continue
    fi

    if _e2e_ref_matches_globs "$repo_tag" "${keep_globs[@]}"; then
      kept=$((kept + 1)); continue
    fi

    if ! created_epoch="$(_e2e_image_epoch "$created_at")"; then
      kept=$((kept + 1)); continue
    fi
    if (( created_epoch >= cutoff )); then
      kept=$((kept + 1)); continue
    fi

    if (( apply )); then
      if _run_command --quiet -- docker image rm "$img_id" >/dev/null 2>&1; then
        _info "[e2e-prune] removed ${repo_tag} (${created_at})"
        removed=$((removed + 1))
      else
        _warn "[e2e-prune] still referenced, skipped: ${repo_tag}"
        kept=$((kept + 1))
      fi
    else
      printf 'WOULD REMOVE  %-64s %s\n' "$repo_tag" "$created_at" >&2
      removed=$((removed + 1))
    fi
  done < <(_run_command --quiet -- docker images --no-trunc --format '{{.ID}}|{{.Repository}}:{{.Tag}}|{{.CreatedAt}}' 2>/dev/null || true)

  if (( apply )); then
    _info "[e2e-prune] done: removed ${removed}, kept ${kept}"
  else
    _info "[e2e-prune] dry run: ${removed} would be removed, ${kept} kept. Re-run with --apply to delete."
  fi
}
