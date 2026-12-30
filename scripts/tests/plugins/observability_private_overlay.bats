#!/usr/bin/env bats

setup() {
  local _root="${BATS_TEST_DIRNAME}/../../.."
  SCRIPT_DIR="$(cd "${_root}/scripts" && pwd)"
  TEST_ROOT="${BATS_TEST_TMPDIR}/overlay"
  OVERLAY_DIR="${TEST_ROOT}/monitoring"
  mkdir -p "${OVERLAY_DIR}"
  PLUGINS_DIR="${TEST_ROOT}/plugins"
  mkdir -p "${PLUGINS_DIR}"
  source "${SCRIPT_DIR}/plugins/observability.sh"
  export K3DM_PRIVATE_OVERLAY_DIR="${TEST_ROOT}"
  CALLS_FILE="${TEST_ROOT}/calls"
  APPLY_COUNT="${TEST_ROOT}/apply-count"
  : > "${CALLS_FILE}"
  _kubectl() {
    local _count=0
    [[ -f "${APPLY_COUNT}" ]] && _count="$(cat "${APPLY_COUNT}")"
    if [[ -n "${MUTATE_SOURCE:-}" ]]; then
      printf 'apiVersion: v1\nkind: Secret\n' > "${MUTATE_SOURCE}"
    fi
    _input="$(cat)"
    _count=$((_count + 1))
    printf '%s' "${_count}" > "${APPLY_COUNT}"
    printf 'ARGS %s\n%s\n' "$*" "${_input}" >> "${CALLS_FILE}"
    if [[ "${KUBECTL_FAIL:-}" == "${_count}" ]]; then
      printf '%s' "${SECRET_WORD:-hidden}" >&2
      return 1
    fi
    return 0
  }
}

teardown() {
  unset K3DM_PRIVATE_OVERLAY_DIR
}

_good_probe() {
  cat > "$1" <<'YAML'
apiVersion: monitoring.coreos.com/v1
kind: Probe
metadata:
  name: sample-probe
  namespace: monitoring
  labels:
    release: kube-prometheus-stack
spec:
  jobName: private-sample
  description: ${SECRET_WORD:-ordinary}
YAML
}

# BSD and GNU sed do not agree on -i.
_edit() {
  sed "$1" "$2" > "$2.new"
  mv "$2.new" "$2"
}

@test "no folder and an empty folder are not an error" {
  rm -rf "${TEST_ROOT}"
  run observability_apply_private_overlay
  [ "${status}" -eq 0 ] || return 1
  [ "${output}" = "no private overlay" ] || return 1
  [ ! -s "${CALLS_FILE}" ] || return 1
  mkdir -p "${TEST_ROOT}"
  mkdir -p "${OVERLAY_DIR}"
  run observability_apply_private_overlay
  [ "${status}" -eq 0 ] || return 1
  [ "${output}" = "no private overlay" ] || return 1
  [ ! -s "${CALLS_FILE}" ]
}

@test "good files are applied in order, to the hub context" {
  _good_probe "${OVERLAY_DIR}/b.yaml"
  cat >> "${OVERLAY_DIR}/b.yaml" <<'YAML'
---
apiVersion: monitoring.coreos.com/v1
kind: Probe
metadata:
  name: second-probe
  namespace: monitoring
  labels:
    release: kube-prometheus-stack
spec:
  jobName: private-second
YAML
  _good_probe "${OVERLAY_DIR}/a.yaml"
  run observability_apply_private_overlay
  [ "${status}" -eq 0 ] || return 1
  [ "${output}" = $'a.yaml applied\nb.yaml applied' ] || return 1
  [ "$(grep -c '^ARGS --context k3d-k3d-cluster apply -f -$' "${CALLS_FILE}")" -eq 2 ] || return 1
  [ "$(grep -c '^ARGS ' "${CALLS_FILE}")" -eq 2 ] || return 1
  [ "$(grep -oE '"name":"[a-z-]+"' "${CALLS_FILE}" | tr -d '\n')" = '"name":"sample-probe""name":"sample-probe""name":"second-probe"' ]
}

@test "one bad file stops all of them" {
  _good_probe "${OVERLAY_DIR}/a.yaml"
  local _reason
  for _reason in 'not YAML' empty 'kind not allowed' 'wrong namespace' 'label missing' 'name missing' 'job name not allowed' 'not a normal file'; do
    rm -f "${OVERLAY_DIR}/z.yaml" "${OVERLAY_DIR}/link.yaml"
    case "${_reason}" in
      'not YAML') printf 'not: [valid\n' > "${OVERLAY_DIR}/z.yaml" ;;
      empty) : > "${OVERLAY_DIR}/z.yaml" ;;
      'kind not allowed') printf 'apiVersion: v1\nkind: Secret\nmetadata:\n  name: x\n  namespace: monitoring\n  labels:\n    release: kube-prometheus-stack\n' > "${OVERLAY_DIR}/z.yaml" ;;
      'wrong namespace') _good_probe "${OVERLAY_DIR}/z.yaml"; _edit 's/namespace: monitoring/namespace: default/' "${OVERLAY_DIR}/z.yaml" ;;
      'label missing') _good_probe "${OVERLAY_DIR}/z.yaml"; _edit '/release:/d' "${OVERLAY_DIR}/z.yaml" ;;
      'name missing') _good_probe "${OVERLAY_DIR}/z.yaml"; _edit '/  name:/d' "${OVERLAY_DIR}/z.yaml" ;;
      'job name not allowed') _good_probe "${OVERLAY_DIR}/z.yaml"; _edit 's/private-sample/blackbox-private/' "${OVERLAY_DIR}/z.yaml" ;;
      'not a normal file') ln -s "${OVERLAY_DIR}/a.yaml" "${OVERLAY_DIR}/link.yaml" ;;
    esac
    : > "${CALLS_FILE}"; rm -f "${APPLY_COUNT}"
    run observability_apply_private_overlay
    [ "${status}" -eq 1 ] || return 1
    local _name=z.yaml
    [[ "${_reason}" == 'not a normal file' ]] && _name=link.yaml
    [ "${output}" = "${_name}: ${_reason}" ] || return 1
    [ ! -s "${CALLS_FILE}" ] || return 1
  done
}

@test "a bad second document and a probe without a job name are refused" {
  _good_probe "${OVERLAY_DIR}/a.yaml"
  printf -- '---\napiVersion: v1\nkind: ClusterRole\nmetadata:\n  name: x\n' >> "${OVERLAY_DIR}/a.yaml"
  run observability_apply_private_overlay
  [ "${status}" -eq 1 ] || return 1
  [ "${output}" = "a.yaml: kind not allowed" ] || return 1
  _good_probe "${OVERLAY_DIR}/a.yaml"
  _edit 's/kind: Probe/kind: ServiceMonitor/' "${OVERLAY_DIR}/a.yaml"
  run observability_apply_private_overlay
  [ "${status}" -eq 1 ] || return 1
  [ "${output}" = "a.yaml: kind not allowed" ] || return 1
  _good_probe "${OVERLAY_DIR}/a.yaml"
  _edit '/jobName:/d' "${OVERLAY_DIR}/a.yaml"
  run observability_apply_private_overlay
  [ "${status}" -eq 1 ] || return 1
  [ "${output}" = "a.yaml: job name not allowed" ] || return 1
  [ ! -s "${CALLS_FILE}" ]
}

@test "no content is ever printed" {
  SECRET_WORD="private-secret-marker"; export SECRET_WORD
  _good_probe "${OVERLAY_DIR}/good.yaml"
  _edit "s/ordinary/${SECRET_WORD}/" "${OVERLAY_DIR}/good.yaml"
  run observability_apply_private_overlay
  [ "${status}" -eq 0 ] || return 1
  [[ "$(cat "${CALLS_FILE}")" == *"${SECRET_WORD}"* ]] || return 1
  : > "${CALLS_FILE}"; rm -f "${APPLY_COUNT}"
  printf 'apiVersion: bad\nkind: Secret\nmetadata:\n  name: private-secret-marker\n' > "${OVERLAY_DIR}/refused.yaml"
  run observability_apply_private_overlay
  [ "${status}" -eq 1 ] || return 1
  [[ "${output}" != *"${SECRET_WORD}"* ]] || return 1
  rm "${OVERLAY_DIR}/refused.yaml"
  printf 'private-secret-marker: [\n' > "${OVERLAY_DIR}/broken.yaml"
  run observability_apply_private_overlay
  [ "${status}" -eq 1 ] || return 1
  [[ "${output}" != *"${SECRET_WORD}"* ]] || return 1
  rm "${OVERLAY_DIR}/broken.yaml"
  KUBECTL_FAIL='1'; export KUBECTL_FAIL
  : > "${CALLS_FILE}"; rm -f "${APPLY_COUNT}"
  set -x
  run observability_apply_private_overlay
  set +x
  [[ "${output}" != *"${SECRET_WORD}"* ]] || return 1
  [[ "$(cat "${CALLS_FILE}")" == *"${SECRET_WORD}"* ]]
}

@test "a failed apply is said and the others are tried" {
  _good_probe "${OVERLAY_DIR}/a.yaml"
  _good_probe "${OVERLAY_DIR}/b.yaml"
  KUBECTL_FAIL='1'; export KUBECTL_FAIL
  run observability_apply_private_overlay
  [ "${status}" -eq 1 ] || return 1
  [[ "${output}" == *"a.yaml failed"* ]] || return 1
  [[ "${output}" == *"b.yaml applied"* ]] || return 1
  [ "$(cat "${APPLY_COUNT}")" -eq 2 ]
}

@test "the bring-up goes on after a refused overlay" {
  printf 'apiVersion: v1\nkind: Secret\nmetadata:\n  name: refused\n  namespace: monitoring\n  labels:\n    release: kube-prometheus-stack\n' > "${OVERLAY_DIR}/refused.yaml"
  _observability_apply_grafana_rotator() { return 0; }
  _observability_install_prometheus_rotator() { return 0; }
  _observability_apply_argocd_dashboard() { return 0; }
  _deploy_promtail_acg() { return 0; }
  _observability_ensure_argocd_servicemonitors() { return 0; }
  _observability_ensure_apiserver_scrape_timeout() { return 0; }
  _observability_apply_alertmanager_config() { return 1; }
  _observability_ensure_alertmanager_login() { return 0; }
  _observability_install_alertmanager_port_forward() { return 0; }
  _observability_install_alertmanager_auth_proxy() { return 0; }
  _observability_refresh_prometheus_auth_proxy() { return 0; }
  BRINGUP_MARKER="${TEST_ROOT}/bringup-finished"; export BRINGUP_MARKER
  _observability_assert_alertmanager_delivery() { printf 'reached' > "${BRINGUP_MARKER}"; return 0; }
  _kubectl() { cat >/dev/null; return 0; }
  run deploy_observability
  [ "${status}" -eq 0 ] || return 1
  [ "$(cat "${BRINGUP_MARKER}")" = "reached" ]
}

@test "what was checked is what is applied" {
  _good_probe "${OVERLAY_DIR}/changing.yaml"
  MUTATE_SOURCE="${OVERLAY_DIR}/changing.yaml"; export MUTATE_SOURCE
  run observability_apply_private_overlay
  [ "${status}" -eq 0 ] || return 1
  [[ "$(cat "${CALLS_FILE}")" == *"private-sample"* ]] || return 1
  [[ "$(cat "${MUTATE_SOURCE}")" == *"kind: Secret"* ]]
}
