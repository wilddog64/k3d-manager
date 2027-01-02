#!/usr/bin/env bats

setup() {
  source "${BATS_TEST_DIRNAME}/../test_helpers.bash"
  init_test_env
  export HOME="${BATS_TEST_TMPDIR}/home"
  mkdir -p "$HOME"
  export VCLUSTER_KUBECONFIG_DIR="${BATS_TEST_TMPDIR}/kubeconfigs"
  mkdir -p "$VCLUSTER_KUBECONFIG_DIR"
  export VCLUSTER_HOST_CONTEXT="ubuntu-hostinger"
  unset VCLUSTER_VALUES_FILE
  export PATH="${BATS_TEST_TMPDIR}/bin:$PATH"
  mkdir -p "${BATS_TEST_TMPDIR}/bin"
  VCLUSTER_STUB="${BATS_TEST_TMPDIR}/bin/vcluster"
  cat <<'STUB' > "$VCLUSTER_STUB"
#!/usr/bin/env bash
set -euo pipefail
cmd="${1:-}"
shift || true
case "$cmd" in
  list)
    if [[ -n "${VCLUSTER_LIST_OUTPUT:-}" ]]; then
      printf '%s\n' "$VCLUSTER_LIST_OUTPUT"
    else
      printf 'NAME   NAMESPACE   STATUS   AGE\n'
    fi
    ;;
  *)
    :
    ;;
esac
STUB
  chmod +x "$VCLUSTER_STUB"
  export VCLUSTER_LIST_OUTPUT=""
  unset KUBECONFIG
  source "${BATS_TEST_DIRNAME}/../../plugins/vcluster.sh"
  foundation_ensure_vcluster_cli() {
    printf '%s\n' "$VCLUSTER_STUB"
  }
  _VCLUSTER_BIN="$VCLUSTER_STUB"
  _vcluster_wait_ready() { :; }
}

# Read-only tool capture on m4-air.local, 2026-12-23:
# k3d version v5.8.3; kubectl client v1.37.4; vcluster 0.38.1; helm v4.3.3.
function _throwaway_stub_tools() {
  cat >"${BATS_TEST_TMPDIR}/bin/k3d" <<'STUB'
#!/usr/bin/env bash
printf 'k3d %s\n' "$*" >>"$THROWAWAY_LOG"
case "${1:-} ${2:-}" in
  'cluster list')
    if grep -q 'cluster delete throwaway-vc' "$THROWAWAY_LOG"; then
      printf '%s\n' 'NAME SERVERS AGENTS LOADBALANCER STATUS'
    else
      printf '%s\n' "${THROWAWAY_CLUSTERS:-NAME SERVERS AGENTS LOADBALANCER STATUS}"
    fi
    ;;
  'kubeconfig get') printf 'current-context: %s\n' "${THROWAWAY_CONTEXT:-k3d-throwaway-vc}" ;;
  *) : ;;
esac
[[ "${1:-} ${2:-}" != 'cluster delete' || "${THROWAWAY_DELETE_FAIL:-0}" != 1 ]]
STUB
  cat >"${BATS_TEST_TMPDIR}/bin/kubectl" <<'STUB'
#!/usr/bin/env bash
printf 'kubectl KUBECONFIG=%s %s\n' "${KUBECONFIG:-<unset>}" "$*" >>"$THROWAWAY_LOG"
case "$*" in
  'config current-context') printf '%s\n' "${THROWAWAY_CONTEXT:-k3d-throwaway-vc}" ;;
  'get nodes') printf 'NAME STATUS\n%s\n' "${THROWAWAY_NODE_LINE:-node Ready}" ;;
  *'get pod'*) printf '%s\n' "${THROWAWAY_PODS:-throwaway-vc-0 1/1 Running 0 1m}" ;;
  *) : ;;
esac
STUB
  cat >"${BATS_TEST_TMPDIR}/bin/vcluster" <<'STUB'
#!/usr/bin/env bash
printf 'vcluster KUBECONFIG=%s %s\n' "${KUBECONFIG:-<unset>}" "$*" >>"$THROWAWAY_LOG"
case "${1:-}" in
  list) printf 'NAME NAMESPACE STATUS AGE\n%s\n' "${THROWAWAY_VCLUSTER_LINE:-throwaway-vc vclusters Running 1m}" ;;
  connect) printf 'current-context: throwaway-vc\n' ;;
  create) [[ "${THROWAWAY_CREATE_FAIL:-0}" != 1 ]] ;;
  *) : ;;
esac
STUB
  cat >"${BATS_TEST_TMPDIR}/bin/helm" <<'STUB'
#!/usr/bin/env bash
printf 'helm KUBECONFIG=%s %s\n' "${KUBECONFIG:-<unset>}" "$*" >>"$THROWAWAY_LOG"
STUB
  chmod +x "${BATS_TEST_TMPDIR}/bin/k3d" "${BATS_TEST_TMPDIR}/bin/kubectl" "${BATS_TEST_TMPDIR}/bin/vcluster" "${BATS_TEST_TMPDIR}/bin/helm"
  export THROWAWAY_LOG="${BATS_TEST_TMPDIR}/throwaway.log"
  : >"$THROWAWAY_LOG"
  [ "$(type -P k3d)" = "${BATS_TEST_TMPDIR}/bin/k3d" ]
  [ "$(type -P kubectl)" = "${BATS_TEST_TMPDIR}/bin/kubectl" ]
  [ "$(type -P vcluster)" = "${BATS_TEST_TMPDIR}/bin/vcluster" ]
  [ "$(type -P helm)" = "${BATS_TEST_TMPDIR}/bin/helm" ]
  unset -f k3d kubectl vcluster helm 2>/dev/null || true
  _run_command() {
    while [[ $# -gt 0 && "$1" != -- ]]; do shift; done
    [[ $# -gt 0 ]] && shift
    "$@"
  }
  _ensure_port_available() { [[ "${THROWAWAY_PORT_BUSY:-0}" != 1 ]]; }
  _vcluster_remove_proxy() { printf 'proxy %s\n' "$1" >>"$THROWAWAY_LOG"; return "${THROWAWAY_PROXY_FAIL:-0}"; }
  _write_sensitive_file() { umask 077; printf '%s' "$2" >"$1"; chmod 600 "$1"; }
  vcluster_create() {
    printf 'vcluster_create KUBECONFIG=%s name=%s\n' "${KUBECONFIG:-<unset>}" "$1" >>"$THROWAWAY_LOG"
    [[ "${THROWAWAY_CREATE_FAIL:-0}" != 1 ]] || return 1
    printf 'current-context: throwaway-vc\n' >"${VCLUSTER_KUBECONFIG_DIR}/throwaway-vc.yaml"
  }
}

@test "vcluster_up pins the host kubeconfig and creates a fixed isolated cluster" {
  _throwaway_stub_tools
  export KUBECONFIG="${HOME}/.kube/config"
  mkdir -p "${HOME}/.kube"
  printf 'current-context: decoy-hub\n' >"$KUBECONFIG"
  local before
  before="$(cat "$KUBECONFIG")"
  run vcluster_up
  [ "$status" -eq 0 ]
  [[ "$output" == *"kubectl --kubeconfig ${VCLUSTER_KUBECONFIG_DIR}/throwaway-vc.yaml"* ]]
  [ "$(cat "$KUBECONFIG")" = "$before" ]
  run grep -F 'k3d cluster create throwaway-vc --no-lb --wait --kubeconfig-update-default=false --kubeconfig-switch-context=false' "$THROWAWAY_LOG"
  [ "$status" -eq 0 ]
  run grep -F "KUBECONFIG=${VCLUSTER_KUBECONFIG_DIR}/throwaway-vc-host.yaml" "$THROWAWAY_LOG"
  [ "$status" -eq 0 ]
}

@test "vcluster_up healthy state is idempotent and half-made state fails" {
  _throwaway_stub_tools
  mkdir -p "$VCLUSTER_KUBECONFIG_DIR"
  touch "$VCLUSTER_KUBECONFIG_DIR/throwaway-vc-host.yaml" "$VCLUSTER_KUBECONFIG_DIR/throwaway-vc.yaml"
  export THROWAWAY_CLUSTERS='NAME SERVERS AGENTS LOADBALANCER STATUS
throwaway-vc 1/1 1/1 false running'
  run vcluster_up
  [ "$status" -eq 0 ]
  run grep -E 'cluster create|vcluster create' "$THROWAWAY_LOG"
  [ "$status" -ne 0 ]
  export THROWAWAY_PODS='throwaway-vc-0 0/1 Pending 0 1m'
  run vcluster_up
  [ "$status" -ne 0 ]
  [[ "$output" == *"make vcluster-down"* ]]
}

# The CLI is in the managed folder and not on PATH, as on a real host.
function _throwaway_managed_cli() {
  mkdir -p "${BATS_TEST_TMPDIR}/managed"
  mv "${BATS_TEST_TMPDIR}/bin/vcluster" "${BATS_TEST_TMPDIR}/managed/vcluster"
  VCLUSTER_STUB="${BATS_TEST_TMPDIR}/managed/vcluster"
  _VCLUSTER_BIN=""
  PATH="${BATS_TEST_TMPDIR}/bin:/usr/bin:/bin:$(dirname "$(type -P jq)")"
  hash -r
  if [[ "$(type -P vcluster)" == "${BATS_TEST_TMPDIR}"/* ]]; then return 1; fi
}

@test "vcluster_up finds a healthy cluster with the CLI outside PATH" {
  _throwaway_stub_tools
  _throwaway_managed_cli
  touch "$VCLUSTER_KUBECONFIG_DIR/throwaway-vc-host.yaml" "$VCLUSTER_KUBECONFIG_DIR/throwaway-vc.yaml"
  export THROWAWAY_CLUSTERS='NAME SERVERS AGENTS LOADBALANCER STATUS
throwaway-vc 1/1 0/0 false running'
  run vcluster_up
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  grep -F "vcluster KUBECONFIG=${VCLUSTER_KUBECONFIG_DIR}/throwaway-vc-host.yaml list" "$THROWAWAY_LOG"
}

@test "vcluster_up is not healthy when one part is missing" {
  _throwaway_stub_tools
  local part
  for part in none node vcluster context host_file vcluster_file; do
    touch "$VCLUSTER_KUBECONFIG_DIR/throwaway-vc-host.yaml" "$VCLUSTER_KUBECONFIG_DIR/throwaway-vc.yaml"
    unset THROWAWAY_NODE_LINE THROWAWAY_VCLUSTER_LINE THROWAWAY_CONTEXT
    export THROWAWAY_CLUSTERS='NAME SERVERS AGENTS LOADBALANCER STATUS
throwaway-vc 1/1 0/0 false running'
    case "$part" in
      node) export THROWAWAY_NODE_LINE='node NotReady' ;;
      vcluster) export THROWAWAY_VCLUSTER_LINE='other vclusters Running 1m' ;;
      context) export THROWAWAY_CONTEXT='decoy-hub' ;;
      host_file) rm "$VCLUSTER_KUBECONFIG_DIR/throwaway-vc-host.yaml" ;;
      vcluster_file) rm "$VCLUSTER_KUBECONFIG_DIR/throwaway-vc.yaml" ;;
    esac
    run vcluster_up
    if [[ "$part" == none ]]; then
      [ "$status" -eq 0 ] || { echo "$part: $output"; false; }
    else
      [ "$status" -ne 0 ] || { echo "$part passed"; false; }
      [[ "$output" == *"make vcluster-down"* ]] || { echo "$part: $output"; false; }
    fi
  done
  run grep -F 'k3d cluster create' "$THROWAWAY_LOG"
  [ "$status" -ne 0 ]
}

@test "vcluster_up runs the real create only on its own host cluster" {
  _throwaway_stub_tools
  _throwaway_managed_cli
  source "${BATS_TEST_DIRNAME}/../../plugins/vcluster.sh"
  _vcluster_remove_proxy() { :; }
  _kubectl() {
    while [[ "$1" == --no-exit || "$1" == --quiet ]]; do shift; done
    if [[ "$1" == -- ]]; then shift; fi
    kubectl "$@"
  }
  mkdir -p "${HOME}/.kube"
  export KUBECONFIG="${HOME}/.kube/config"
  printf 'current-context: decoy-hub\n' >"$KUBECONFIG"
  export VCLUSTER_NAMESPACE=caller-namespace VCLUSTER_LOCAL_PORT=11443 VCLUSTER_HOST_CONTEXT=decoy-hub
  export VCLUSTER_VALUES_FILE="${BATS_TEST_TMPDIR}/caller-values.yaml"
  run vcluster_up
  [ "$status" -eq 0 ] || { echo "$output"; cat "$THROWAWAY_LOG"; false; }
  grep -E '^vcluster .* create throwaway-vc -n vclusters .*etc/vcluster/values-throwaway\.yaml' "$THROWAWAY_LOG"
  grep -E '^vcluster .* connect throwaway-vc -n vclusters --local-port 11445 --print' "$THROWAWAY_LOG"
  grep -E '^kubectl .*--context k3d-throwaway-vc get nodes' "$THROWAWAY_LOG"
  run grep -E '^(vcluster|kubectl|helm) ' "$THROWAWAY_LOG"
  [ "${#lines[@]}" -ge 5 ]
  run grep -vF "KUBECONFIG=${VCLUSTER_KUBECONFIG_DIR}/throwaway-vc-host.yaml " <(printf '%s\n' "${lines[@]}")
  [ "$status" -eq 1 ] || { echo "outside the host cluster: $output"; false; }
  [ "$(cat "${HOME}/.kube/config")" = 'current-context: decoy-hub' ]
  [ -s "$VCLUSTER_KUBECONFIG_DIR/throwaway-vc.yaml" ]
}

@test "throwaway values sync network policies and keep the shared settings" {
  source "${BATS_TEST_DIRNAME}/../python_yaml.bash"
  local python_yaml
  python_yaml="$(k3dm_python_yaml)"
  "${python_yaml}" - "${BATS_TEST_DIRNAME}/../../etc/vcluster/values.yaml" "${BATS_TEST_DIRNAME}/../../etc/vcluster/values-throwaway.yaml" <<'PY'
import sys
import yaml

with open(sys.argv[1], encoding="utf-8") as shared_file:
    shared = yaml.safe_load(shared_file)
with open(sys.argv[2], encoding="utf-8") as throwaway_file:
    throwaway = yaml.safe_load(throwaway_file)

assert "sync" not in shared
assert throwaway["sync"]["toHost"]["networkPolicies"]["enabled"] is True
throwaway_without_sync = dict(throwaway)
del throwaway_without_sync["sync"]
assert throwaway_without_sync == shared
PY
}

@test "shared vCluster values do not sync network policies" {
  source "${BATS_TEST_DIRNAME}/../python_yaml.bash"
  local python_yaml
  python_yaml="$(k3dm_python_yaml)"
  "${python_yaml}" - "${BATS_TEST_DIRNAME}/../../etc/vcluster/values.yaml" <<'PY'
import sys
import yaml

with open(sys.argv[1], encoding="utf-8") as values_file:
    values = yaml.safe_load(values_file)
assert "sync" not in values
PY
  run vcluster_create demo
  [ "$status" -eq 0 ]
  run grep -F -- "$VCLUSTER_STUB create demo -n vclusters --chart-version 0.32.1 --connect=false -f ${SCRIPT_DIR}/etc/vcluster/values.yaml --context ubuntu-hostinger" "$RUN_LOG"
  [ "$status" -eq 0 ]
}

@test "vcluster_up stops before the vCluster when the host context is wrong" {
  _throwaway_stub_tools
  export THROWAWAY_CONTEXT=decoy-hub
  run vcluster_up
  [ "$status" -ne 0 ]
  [[ "$output" == *"make vcluster-down"* ]]
  grep -F 'k3d cluster create throwaway-vc' "$THROWAWAY_LOG"
  run grep -E '^vcluster' "$THROWAWAY_LOG"
  [ "$status" -ne 0 ]
}

@test "vcluster_down leaves other clusters and ~/.kube/config alone and reports a failed delete" {
  _throwaway_stub_tools
  mkdir -p "${HOME}/.kube"
  export KUBECONFIG="${HOME}/.kube/config"
  printf 'current-context: decoy-hub\n' >"$KUBECONFIG"
  export THROWAWAY_CLUSTERS='NAME SERVERS AGENTS LOADBALANCER STATUS
k3d-cluster 1/1 0/0 true running
throwaway-vc-2 1/1 0/0 true running'
  run vcluster_down
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  run grep -F 'cluster delete' "$THROWAWAY_LOG"
  [ "$status" -ne 0 ]
  export THROWAWAY_CLUSTERS="${THROWAWAY_CLUSTERS}
throwaway-vc 1/1 0/0 false running" THROWAWAY_DELETE_FAIL=1
  run vcluster_down
  [ "$status" -ne 0 ]
  run grep -E '^(vcluster|kubectl|helm) ' "$THROWAWAY_LOG"
  [ "$status" -ne 0 ]
  [ "$(cat "${HOME}/.kube/config")" = 'current-context: decoy-hub' ]
}

@test "vcluster_up rejects a busy local port before creating a cluster" {
  _throwaway_stub_tools
  export THROWAWAY_PORT_BUSY=1
  run vcluster_up
  [ "$status" -ne 0 ]
  [[ "$output" == *"Port 11445 is in use"* ]]
  run grep -F 'cluster create' "$THROWAWAY_LOG"
  [ "$status" -ne 0 ]
}

@test "vcluster_up reports vcluster_create failure without later calls" {
  _throwaway_stub_tools
  export THROWAWAY_CREATE_FAIL=1
  run vcluster_up
  [ "$status" -ne 0 ]
  [[ "$output" == *"make vcluster-down"* ]]
  run grep -F 'vcluster connect' "$THROWAWAY_LOG"
  [ "$status" -ne 0 ]
}

@test "vcluster_up leaves the errexit setting of its caller alone" {
  _throwaway_stub_tools
  set +e
  vcluster_up >/dev/null 2>&1
  local rc=$? flags=$-
  set -e
  [ "$rc" -eq 0 ]
  [[ "$flags" != *e* ]] || return 1
}

@test "vcluster_down deletes only throwaway-vc and removes both files even if proxy removal fails" {
  _throwaway_stub_tools
  export KUBECONFIG="${HOME}/.kube/config"
  mkdir -p "${HOME}/.kube"
  printf 'current-context: decoy-hub\n' >"$KUBECONFIG"
  local before
  before="$(cat "$KUBECONFIG")"
  mkdir -p "$VCLUSTER_KUBECONFIG_DIR"
  touch "$VCLUSTER_KUBECONFIG_DIR/throwaway-vc-host.yaml" "$VCLUSTER_KUBECONFIG_DIR/throwaway-vc.yaml"
  export THROWAWAY_CLUSTERS='NAME SERVERS AGENTS LOADBALANCER STATUS
throwaway-vc 1/1 1/1 false running'
  export THROWAWAY_PROXY_FAIL=1
  run vcluster_down
  [ "$status" -eq 0 ]
  [ "$(cat "$KUBECONFIG")" = "$before" ]
  [ ! -e "$VCLUSTER_KUBECONFIG_DIR/throwaway-vc-host.yaml" ]
  [ ! -e "$VCLUSTER_KUBECONFIG_DIR/throwaway-vc.yaml" ]
  run grep -F 'k3d cluster delete throwaway-vc' "$THROWAWAY_LOG"
  [ "$status" -eq 0 ]
  run grep -E 'k3d cluster delete (k3d-cluster|e2e-runner|dr-drill)' "$THROWAWAY_LOG"
  [ "$status" -ne 0 ]
}

@test "vcluster_down with no cluster or kubeconfigs succeeds" {
  _throwaway_stub_tools
  run vcluster_down
  [ "$status" -eq 0 ]
}

@test "throwaway functions never call vcluster_use or hub deregistration" {
  run sed -n '/^function vcluster_up()/,/^function vcluster_down()/p; /^function vcluster_down()/,/^function _vcluster_load_argocd_plugin()/p' "${BATS_TEST_DIRNAME}/../../plugins/vcluster.sh"
  [ "$status" -eq 0 ]
  [[ "$output" != *vcluster_use* ]]
  [[ "$output" != *_vcluster_deregister_from_hub* ]]
  [[ "$output" != *argocd.sh* ]]
}

@test "vcluster_create: uses foundation-managed CLI path" {
  run vcluster_create demo
  [ "$status" -eq 0 ]
  run grep -F -- "$VCLUSTER_STUB create demo -n vclusters --chart-version 0.32.1 --connect=false -f ${SCRIPT_DIR}/etc/vcluster/values.yaml --context ubuntu-hostinger" "$RUN_LOG"
  [ "$status" -eq 0 ]
}

@test "_vcluster_check_prerequisites: stores the contract path" {
  local managed_path="${BATS_TEST_TMPDIR}/managed-vcluster"
  foundation_ensure_vcluster_cli() { printf '%s\n' "$managed_path"; }
  _vcluster_check_prerequisites
  [ "$_VCLUSTER_BIN" = "$managed_path" ]
  [ "$_VCLUSTER_HOST_CONTEXT" = "$VCLUSTER_HOST_CONTEXT" ]
}

@test "vcluster CLI keeps a checked host context as one argument" {
  local context_log="${BATS_TEST_TMPDIR}/context-args.log"
  VCLUSTER_HOST_CONTEXT='right cluster; safe'
  _run_command() { printf '<%s>\n' "$@" >"$context_log"; }
  _vcluster_cli list -n vclusters
  grep -Fxq '<--context>' "$context_log"
  grep -Fxq '<right cluster; safe>' "$context_log"
}

@test "without an override, commands keep the context captured at prerequisite check" {
  local current_context="captured-context" call_log="${BATS_TEST_TMPDIR}/captured-context.log"
  unset VCLUSTER_HOST_CONTEXT
  _kubectl() {
    while [[ $# -gt 0 ]]; do
      case "$1" in
        --no-exit|--quiet) shift ;;
        --) shift; break ;;
        *) break ;;
      esac
    done
    if [[ "$*" == 'config current-context' ]]; then
      printf '%s\n' "$current_context"
      return 0
    fi
    return 0
  }
  _run_command() {
    while [[ $# -gt 0 ]]; do
      case "$1" in
        --) shift; break ;;
        --*) shift ;;
        *) break ;;
      esac
    done
    printf '%s\n' "$*" >"$call_log"
  }
  _vcluster_check_prerequisites
  current_context="changed-context"
  _vcluster_cli list -n vclusters
  [[ "$(cat "$call_log")" == *'--context captured-context' ]]
}

@test "lifecycle, readiness, and connection calls pin the checked context" {
  local call_log="${BATS_TEST_TMPDIR}/host-context-calls.log"
  _run_command() {
    while [[ $# -gt 0 ]]; do
      case "$1" in
        --no-exit|--quiet) shift ;;
        --) shift; break ;;
        *) break ;;
      esac
    done
    printf 'run %s\n' "$*" >>"$call_log"
    case "${1:-}" in
      helm) return 0 ;;
      *) "$@" ;;
    esac
  }
  _kubectl() {
    while [[ $# -gt 0 ]]; do
      case "$1" in
        --no-exit|--quiet) shift ;;
        --) shift; break ;;
        *) break ;;
      esac
    done
    printf 'kubectl %s\n' "$*" >>"$call_log"
    case "$*" in
      *'get pod '*) printf 'demo-0 1/1 Running\n' ;;
    esac
    return 0
  }
  _write_sensitive_file() { :; }
  _vcluster_deregister_from_hub() { :; }
  unset -f _vcluster_wait_ready
  source "${BATS_TEST_DIRNAME}/../../plugins/vcluster.sh"
  _seed_orphan_listing orphan
  run vcluster_create demo
  [ "$status" -eq 0 ]
  grep -Fq 'list -n vclusters --output json --context ubuntu-hostinger' "$call_log"
  grep -Fq 'delete orphan -n vclusters --wait --context ubuntu-hostinger' "$call_log"
  grep -Fq 'create demo -n vclusters --chart-version 0.32.1 --connect=false' "$call_log"
  grep -Fq 'get pod -l app=vcluster,release=demo --no-headers' "$call_log"
  grep -Fq 'wait --for=condition=Ready --timeout=300s pod -l app=vcluster,release=demo' "$call_log"
  grep -Fq 'connect demo -n vclusters --local-port 11443 --print --context ubuntu-hostinger' "$call_log"
  local line
  while IFS= read -r line; do
    case "$line" in
      "run ${VCLUSTER_STUB} "*) [[ "$line" == *" --context ubuntu-hostinger" ]] ;;
      "kubectl "*) [[ "$line" == "kubectl --context ubuntu-hostinger "* ]] ;;
    esac
  done <"$call_log"
}

@test "destroy fallback helm uninstall uses the host context" {
  _stub_run_command_executing
  _vcluster_deregister_from_hub() { :; }
  export VCLUSTER_LIST_OUTPUT=$'NAME   NAMESPACE\ndemo   vclusters'
  export VCLUSTER_DELETE_FAILS=1
  run vcluster_destroy demo
  [ "$status" -eq 0 ]
  grep -Fq 'helm -n vclusters uninstall demo --wait --kube-context ubuntu-hostinger' "$RUN_LOG"
}

_check_then_record_context() (
  record_file="$1"
  trap 'printf "[%s]" "$_VCLUSTER_HOST_CONTEXT" >"$record_file"' EXIT
  _vcluster_check_prerequisites
)

@test "a failed context check clears the previously checked context" {
  _vcluster_check_prerequisites
  [ "$_VCLUSTER_HOST_CONTEXT" = "ubuntu-hostinger" ]
  unset VCLUSTER_HOST_CONTEXT
  _kubectl() { return 1; }
  local kept="${BATS_TEST_TMPDIR}/kept-context"
  run _check_then_record_context "$kept"
  [ "$status" -ne 0 ]
  [[ "$output" == *"Host cluster context not available"* ]]
  [ "$(cat "$kept")" = "[]" ]
}

@test "skip-check helpers fail before proxy removal or export side effects without a context" {
  unset VCLUSTER_HOST_CONTEXT
  _VCLUSTER_HOST_CONTEXT=""
  _kubectl() { return 1; }
  _vcluster_remove_proxy() { printf 'removed\n' >>"$RUN_LOG"; }
  _write_sensitive_file() { printf 'written\n' >>"$RUN_LOG"; }
  run _vcluster_refresh_connection demo
  [ "$status" -ne 0 ]
  [ ! -s "$RUN_LOG" ]
  run _vcluster_export_kubeconfig demo
  [ "$status" -ne 0 ]
  [ ! -s "$RUN_LOG" ]
  run _vcluster_reconcile_namespace demo
  [ "$status" -ne 0 ]
  [ ! -s "$RUN_LOG" ]
}

@test "destroy fails before lifecycle calls when no host context is available" {
  unset VCLUSTER_HOST_CONTEXT
  _kubectl() { return 1; }
  run vcluster_destroy demo
  [ "$status" -ne 0 ]
  [[ "$output" == *"Host cluster context not available"* ]]
  [ ! -s "$RUN_LOG" ]
}

@test "foundation contract failure stops before lifecycle work" {
  foundation_ensure_vcluster_cli() { return 1; }
  run vcluster_create demo
  [ "$status" -ne 0 ]
  [[ "$output" == *"Unable to resolve the vCluster CLI"* ]]
  run grep -qE 'create|connect|delete' "$RUN_LOG"
  [ "$status" -ne 0 ]
}

@test "empty foundation contract path stops before lifecycle work" {
  foundation_ensure_vcluster_cli() { printf '\n'; }
  run vcluster_create demo
  [ "$status" -ne 0 ]
  [[ "$output" == *"Unable to resolve the vCluster CLI"* ]]
  run grep -qE 'create|connect|delete' "$RUN_LOG"
  [ "$status" -ne 0 ]
}

@test "vcluster_create: honors VCLUSTER_VALUES_FILE override" {
  local override_values="${BATS_TEST_TMPDIR}/values-preflight.yaml"
  printf 'controlPlane:\n  service:\n    spec:\n      type: NodePort\n' > "$override_values"
  VCLUSTER_VALUES_FILE="$override_values" run vcluster_create demo
  [ "$status" -eq 0 ]
  run grep -F -- "$VCLUSTER_STUB create demo -n vclusters --chart-version 0.32.1 --connect=false -f ${override_values} --context ubuntu-hostinger" "$RUN_LOG"
  [ "$status" -eq 0 ]
}

@test "vcluster_create: fails without active host context" {
  unset VCLUSTER_HOST_CONTEXT
  # shellcheck disable=SC2034
  KUBECTL_EXIT_CODES=(1)
  run vcluster_create demo
  [ "$status" -ne 0 ]
  [[ "$output" == *"Host cluster context not available"* ]]
}

@test "vcluster_create: dry-run prints plan without executing" {
  DRY_RUN=1 run vcluster_create preview
  [ "$status" -eq 0 ]
  [[ "$output" == *"DRY_RUN: vcluster create preview in namespace vclusters on host context ubuntu-hostinger"* ]]
  [[ "$output" == *"kubeconfig will be written"* ]]
  [ ! -s "$RUN_LOG" ]
}

@test "vcluster_destroy: dry-run prints plan without executing" {
  local kubeconfig="${VCLUSTER_KUBECONFIG_DIR}/demo.yaml"
  mkdir -p "${VCLUSTER_KUBECONFIG_DIR}"
  printf 'current-context: vc-demo\n' > "$kubeconfig"
  DRY_RUN=1 run vcluster_destroy demo
  [ "$status" -eq 0 ]
  [[ "$output" == *"DRY_RUN: vcluster delete demo in namespace vclusters on host context ubuntu-hostinger"* ]]
  [[ "$output" == *"kubeconfig ${kubeconfig} would be removed"* ]]
  [[ "$output" == *"deregister demo from hub ArgoCD (cluster-demo + demo-preflight-* appsets/apps)"* ]]
  [ ! -s "$RUN_LOG" ]
}

@test "vcluster_destroy: fails on unknown cluster name" {
  export VCLUSTER_LIST_OUTPUT=$'NAME   NAMESPACE\nalpha   vclusters'
  run vcluster_destroy ghost
  [ "$status" -ne 0 ]
  [[ "$output" == *"vCluster 'ghost' not found"* ]]
  local -a run_calls
  run_calls=()
  read_lines "$RUN_LOG" run_calls
  [ "${run_calls[0]}" = "$VCLUSTER_STUB list -n vclusters --context ubuntu-hostinger" ]
}

# A stale kubeconfig is all that is left of a teardown that never ran, and six of them
# sit on the m2 runner. Accepting one as proof of existence made the predicate claim a
# vCluster that is gone, so vcluster list has to be the source of truth.
@test "vcluster_destroy: a stale kubeconfig is not proof the vCluster exists" {
  _stub_run_command_executing
  printf 'current-context: vc-ghost\n' > "${VCLUSTER_KUBECONFIG_DIR}/ghost.yaml"
  export VCLUSTER_LIST_OUTPUT=$'NAME   NAMESPACE\nalpha   vclusters'
  run vcluster_destroy ghost
  [ "$status" -ne 0 ]
  [[ "$output" == *"vCluster 'ghost' not found"* ]]
  run grep -F -- "$VCLUSTER_STUB delete ghost" "$RUN_LOG"
  [ "$status" -ne 0 ]
}

# Regression guard, same class as the leak fixed in 7338a238: _e2e_teardown guards this
# call with `|| _warn` and then does its own proxy, kubeconfig and log cleanup, none of
# which an exit can be caught by. The absence path must return, not exit. Asserting a
# non-zero status is not enough — an exit 1 satisfies that too — so the marker after the
# call is what actually separates the two.
@test "vcluster_destroy: a missing vCluster returns instead of exiting its caller" {
  _stub_run_command_executing
  export VCLUSTER_LIST_OUTPUT=$'NAME   NAMESPACE\nalpha   vclusters'
  _caller() {
    vcluster_destroy ghost || true
    printf 'caller-survived\n'
  }
  run _caller
  [[ "$output" == *"caller-survived"* ]]
}

@test "vcluster_list: uses the contract-returned CLI path" {
  run vcluster_list
  [ "$status" -eq 0 ]
  run grep -F -- "$VCLUSTER_STUB list -n vclusters --context ubuntu-hostinger" "$RUN_LOG"
  [ "$status" -eq 0 ]
}

@test "vcluster_destroy: uses the contract-returned CLI path" {
  local kubeconfig="${VCLUSTER_KUBECONFIG_DIR}/demo.yaml"
  printf 'current-context: vc-demo\n' > "$kubeconfig"
  _stub_run_command_executing
  export VCLUSTER_LIST_OUTPUT=$'NAME   NAMESPACE\ndemo   vclusters'
  _vcluster_deregister_from_hub() { :; }
  run vcluster_destroy demo
  [ "$status" -eq 0 ]
  run grep -F -- "$VCLUSTER_STUB delete demo -n vclusters --wait --context ubuntu-hostinger" "$RUN_LOG"
  [ "$status" -eq 0 ]
}

@test "vcluster_use: fails when kubeconfig file missing" {
  rm -f "${VCLUSTER_KUBECONFIG_DIR}/ghost.yaml"
  run vcluster_use ghost
  [ "$status" -ne 0 ]
  [[ "$output" == *"kubeconfig for vCluster 'ghost' not found"* ]]
}

@test "VCLUSTER_VERSION defaults to 0.32.1" {
  [ "$VCLUSTER_VERSION" = "0.32.1" ]
}

@test "VCLUSTER_NAMESPACE defaults to vclusters" {
  [ "$VCLUSTER_NAMESPACE" = "vclusters" ]
}

@test "VCLUSTER_LOCAL_PORT defaults to 11443" {
  [ "$VCLUSTER_LOCAL_PORT" = "11443" ]
}

@test "VCLUSTER_SKIP_VERSION_CHECK defaults to true and reaches the CLI environment" {
  [ "$VCLUSTER_SKIP_VERSION_CHECK" = "true" ]
  run bash -c 'printf "%s" "${VCLUSTER_SKIP_VERSION_CHECK:-unset}"'
  [ "$output" = "true" ]
}

@test "_vcluster_export_kubeconfig pins --local-port so the kubeconfig port survives proxy re-creation" {
  _write_sensitive_file() { :; }
  run _vcluster_export_kubeconfig demo
  [ "$status" -eq 0 ]
  run grep -F -- "$VCLUSTER_STUB connect demo -n vclusters --local-port 11443 --print --context ubuntu-hostinger" "$RUN_LOG"
  [ "$status" -eq 0 ]
}

@test "_vcluster_export_kubeconfig honours VCLUSTER_LOCAL_PORT override" {
  _write_sensitive_file() { :; }
  VCLUSTER_LOCAL_PORT=22443 run _vcluster_export_kubeconfig demo
  [ "$status" -eq 0 ]
  run grep -F -- "--local-port 22443 --print --context ubuntu-hostinger" "$RUN_LOG"
  [ "$status" -eq 0 ]
}

@test "_vcluster_refresh_connection requires a name" {
  run _vcluster_refresh_connection
  [ "$status" -ne 0 ]
}

@test "_vcluster_refresh_connection removes the stale proxy and reconnects on the pinned port" {
  _run_command() {
    while [[ $# -gt 0 ]]; do
      case "$1" in
        --probe) shift 2 ;;
        --) shift; break ;;
        --*) shift ;;
        *) break ;;
      esac
    done
    echo "$*" >> "$RUN_LOG"
    case "$*" in
      docker\ ps*) printf '%s\n' "vcluster_demo_vclusters_k3d-k3d-cluster_background_proxy" ;;
    esac
    return 0
  }
  run _vcluster_refresh_connection demo
  [ "$status" -eq 0 ]
  run grep -F -- "docker rm -f vcluster_demo_vclusters_k3d-k3d-cluster_background_proxy" "$RUN_LOG"
  [ "$status" -eq 0 ]
  run grep -F -- "$VCLUSTER_STUB connect demo -n vclusters --local-port 11443 --print --context ubuntu-hostinger" "$RUN_LOG"
  [ "$status" -eq 0 ]
}

@test "_vcluster_deregister_from_hub: deletes hub cluster secret and preflight resources" {
  _argocd_hub_kubectl_cmd() {
    printf '%s\n' "kubectl --context k3d-k3d-cluster"
  }
  _vcluster_load_argocd_plugin() {
    :
  }
  kubectl() {
    printf '%s\n' "$*" >> "${BATS_TEST_TMPDIR}/kubectl.log"
    case "$*" in
      --context\ k3d-k3d-cluster\ -n\ cicd\ get\ applicationset\ -o\ name)
        printf '%s\n' 'applicationset/green1-preflight-services-git'
        ;;
      --context\ k3d-k3d-cluster\ -n\ cicd\ get\ application\ -o\ name)
        printf '%s\n' 'application/green1-preflight-data-layer'
        ;;
      *)
        return 0
        ;;
    esac
  }
  _info() {
    :
  }

  run _vcluster_deregister_from_hub green1
  [ "$status" -eq 0 ]

  run cat "${BATS_TEST_TMPDIR}/kubectl.log"
  [ "$status" -eq 0 ]
  [[ "$output" == *"--context k3d-k3d-cluster -n cicd delete applicationset -l k3d-manager/preflight-cluster=green1 --ignore-not-found"* ]]
  [[ "$output" == *"--context k3d-k3d-cluster -n cicd delete applicationset/green1-preflight-services-git --ignore-not-found"* ]]
  [[ "$output" == *"--context k3d-k3d-cluster -n cicd patch application/green1-preflight-data-layer --type=merge -p {\"metadata\":{\"finalizers\":null}}"* ]]
  [[ "$output" == *"--context k3d-k3d-cluster -n cicd delete application/green1-preflight-data-layer --ignore-not-found"* ]]
  [[ "$output" == *"--context k3d-k3d-cluster -n cicd delete secret cluster-green1 --ignore-not-found"* ]]
}

# The shared _run_command stub logs its arguments without executing them, so a function that
# parses a command's stdout cannot be exercised through it. These orphan-reconcile tests
# install a stub that actually runs the vcluster stub binary, and intercepts helm (which is
# not installed in the harness) so the fallback path is still observable.
_stub_run_command_executing() {
  _run_command() {
    while [[ $# -gt 0 ]]; do
      case "$1" in
        --probe) shift 2 ;;
        --) shift; break ;;
        --*) shift ;;
        *) break ;;
      esac
    done
    echo "$*" >> "$RUN_LOG"
    case "$1" in
      helm|docker) return 0 ;;
    esac
    if [[ "${2:-}" == "delete" && -n "${VCLUSTER_DELETE_FAILS:-}" ]]; then
      return 1
    fi
    "$@"
  }
}

_seed_orphan_listing() {
  export VCLUSTER_LIST_OUTPUT="[{\"Name\":\"${1}\",\"Namespace\":\"vclusters\",\"Status\":\"Running\"}]"
}

@test "vcluster_create deletes an orphan occupying the shared namespace" {
  _stub_run_command_executing
  _seed_orphan_listing e2e-1790154235-20
  run vcluster_create e2e-new-run
  [ "$status" -eq 0 ]
  run grep -F -- "$VCLUSTER_STUB delete e2e-1790154235-20 -n vclusters --wait --context ubuntu-hostinger" "$RUN_LOG"
  [ "$status" -eq 0 ]
}

@test "vcluster_create deletes the orphan before creating the new vCluster" {
  _stub_run_command_executing
  _seed_orphan_listing e2e-1790154235-20
  run vcluster_create e2e-new-run
  [ "$status" -eq 0 ]
  local delete_line create_line
  delete_line="$(grep -nF -- "delete e2e-1790154235-20" "$RUN_LOG" | head -1 | cut -d: -f1)"
  create_line="$(grep -nF -- "create e2e-new-run" "$RUN_LOG" | head -1 | cut -d: -f1)"
  [ -n "$delete_line" ]
  [ -n "$create_line" ]
  [ "$delete_line" -lt "$create_line" ]
}

@test "vcluster_create warns when it clears an orphan so a teardown regression stays visible" {
  _stub_run_command_executing
  _seed_orphan_listing e2e-1790154235-20
  run vcluster_create e2e-new-run
  [ "$status" -eq 0 ]
  [[ "$output" == *"orphan"* ]]
  [[ "$output" == *"e2e-1790154235-20"* ]]
}

@test "vcluster_create does not delete a vCluster matching the name being created" {
  _stub_run_command_executing
  _seed_orphan_listing e2e-new-run
  run vcluster_create e2e-new-run
  [ "$status" -eq 0 ]
  run grep -F -- "delete e2e-new-run" "$RUN_LOG"
  [ "$status" -ne 0 ]
}

@test "vcluster_create issues no delete when the namespace holds no vCluster" {
  _stub_run_command_executing
  export VCLUSTER_LIST_OUTPUT=""
  run vcluster_create demo
  [ "$status" -eq 0 ]
  run grep -F -- "$VCLUSTER_STUB delete" "$RUN_LOG"
  [ "$status" -ne 0 ]
}

@test "vcluster_create dry-run clears no orphan" {
  _stub_run_command_executing
  _seed_orphan_listing e2e-1790154235-20
  DRY_RUN=1 run vcluster_create e2e-new-run
  [ "$status" -eq 0 ]
  run grep -F -- "delete e2e-1790154235-20" "$RUN_LOG"
  [ "$status" -ne 0 ]
}

@test "orphan cleanup falls back to helm uninstall when vcluster delete fails" {
  _stub_run_command_executing
  _seed_orphan_listing e2e-orphan
  export VCLUSTER_DELETE_FAILS=1
  run vcluster_create e2e-new-run
  [ "$status" -eq 0 ]
  run grep -F -- "helm -n vclusters uninstall e2e-orphan --wait --kube-context ubuntu-hostinger" "$RUN_LOG"
  [ "$status" -eq 0 ]
}
