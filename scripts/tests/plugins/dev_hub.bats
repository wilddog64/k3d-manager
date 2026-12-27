#!/usr/bin/env bats

# vCluster CLI field names/options and host inventory assumptions are from the read-only
# M5 capture and pinned v0.32.1 source inspection recorded in the plan, ssh m5-air.local,
# 2026-11-12 14:14Z. These fixtures only return the captured JSON shape; they never contact
# the cluster.
# ArgoCD/Grafana chart pins, hub Service name, and PriorityClass translation are from that
# same capture. Sync tests use a scratch clone and local bare origin; passwords are fixture values.
# No live credential, GitHub request, Keychain, or cluster state is read by this suite.

setup_file() {
  if [[ -z "${PROMTOOL:-}" && -x "$HOME/.local/bin/promtool" ]]; then PROMTOOL="$HOME/.local/bin/promtool"; fi
  export PROMTOOL="${PROMTOOL:-$(command -v promtool || true)}"
  source "${BATS_TEST_DIRNAME}/../python_yaml.bash"
  K3DM_TEST_PYTHON3="$(k3dm_python_yaml 2>/dev/null || true)"
  if [[ -n "$K3DM_TEST_PYTHON3" ]]; then
    PYTHONUSERBASE="${PYTHONUSERBASE:-$("$K3DM_TEST_PYTHON3" -c 'import site; print(site.getuserbase())')}"
    export K3DM_TEST_PYTHON3 PYTHONUSERBASE
  fi
}

setup() {
  TEST_ROOT="$(mktemp -d "${TMPDIR:-/tmp}/dev-hub-bats.XXXXXX")"
  export TEST_ROOT HOME="${TEST_ROOT}/home" SCRIPT_DIR="${BATS_TEST_DIRNAME}/../.."
  export PATH_STUB_DIR="${TEST_ROOT}/stub-bin"
  SOURCE_SCRIPTS_DIR="$(cd "${BATS_TEST_DIRNAME}/../.." && pwd)"
  export SOURCE_SCRIPTS_DIR
  mkdir -p "${HOME}/.kube/vclusters" "${TEST_ROOT}/repo" "${PATH_STUB_DIR}"
  export PATH="${PATH_STUB_DIR}:${PATH}"
  export CALL_LOG="${TEST_ROOT}/calls.log" REPO_ROOT="${TEST_ROOT}/repo"
  export APPLY_LOG="${TEST_ROOT}/applied-files.log" TEMP_PATH_LOG="${TEST_ROOT}/temp-paths.log"
  export WRAPPER_LOG="${TEST_ROOT}/wrapper-flags.log"
  export PATH_STUB_LOG="${TEST_ROOT}/unexpected-tool-calls.log"
  : >"${CALL_LOG}" "${APPLY_LOG}" "${TEMP_PATH_LOG}" "${WRAPPER_LOG}"
  : >"${PATH_STUB_LOG}"
  local tool
  for tool in helm kubectl vcluster docker security; do
    cat >"${PATH_STUB_DIR}/${tool}" <<'EOF'
#!/bin/sh
printf '%s\n' "$0 $*" >>"${PATH_STUB_LOG}"
exit 99
EOF
    chmod +x "${PATH_STUB_DIR}/${tool}"
  done
  [ -d "${HOME}" ] && [ -d "${REPO_ROOT}" ]

  _run_command() {
    local soft=0 quiet=0
    while [[ "${1:-}" == --* ]]; do
      case "$1" in
        --) shift; break ;;
        --soft|--no-exit) soft=1; shift ;;
        --quiet) quiet=1; shift ;;
        *) shift ;;
      esac
    done
    local command_name="$1"
    local wrapper_line="soft=${soft} $1"
    shift
    for arg in "$@"; do wrapper_line+=" ${arg}"; done
    printf '%s\n' "${wrapper_line}" >>"${WRAPPER_LOG}"
    set -- "${command_name}" "$@"
    local call_line="$1"
    shift
    for arg in "$@"; do call_line+=" ${arg}"; done
    printf '%s\n' "${call_line}" >>"${CALL_LOG}"
    if [[ "${command_name}" == rm ]]; then /bin/rm "$@"; return; fi
    local rc=0 output="" previous="" arg
    if [[ "${command_name}" == mktemp ]]; then
      if [[ "${FAIL_MKTEMP:-0}" == 1 ]]; then
        mkdir -p "${TEST_ROOT}/failed-temp"
        printf '%s' "${TEST_ROOT}/failed-temp"
        rc=51
      elif [[ "${EMPTY_MKTEMP:-0}" == 1 ]]; then :
      else output="$(command mktemp "$@")" || rc=$?
      fi
      if (( rc == 0 )); then printf '%s\n' "${output}" >>"${TEMP_PATH_LOG}"; printf '%s' "${output}"; fi
    elif [[ "${command_name}" == envsubst || "${command_name}" == jq || "${command_name}" == head || "${command_name}" == cat ]]; then
      command "${command_name}" "$@" || rc=$?
    elif [[ "${command_name}" == openssl ]]; then
      if [[ "${OPENSSL_FAIL:-0}" == 1 ]]; then printf 'partial-password'; rc=52
      elif [[ "${OPENSSL_EMPTY:-0}" != 1 ]]; then printf '%s' "${PASSWORD_FIXTURE:-fixture-generated-password}"
      fi
    elif [[ "${command_name}" == security && "${1:-}" == find-generic-password ]]; then
      if [[ "${SECURITY_MISSING:-0}" == 1 && ! -f "${TEST_ROOT}/security.stdin" ]]; then
        rc=44
      elif [[ "${SECURITY_MISMATCH:-0}" == 1 ]]; then
        printf 'different-read-back-password'
      elif [[ -f "${TEST_ROOT}/security.stdin" ]]; then
        printf 'fixture-generated-password'
      else
        printf '%s' "${PASSWORD_FIXTURE:-fixture-greppable-password}"
      fi
    elif [[ "${command_name}" == security && "${1:-}" == -i ]]; then
      cat >"${TEST_ROOT}/security.stdin" || rc=$?
    elif [[ "${command_name}" == git ]]; then
      if [[ "${GIT_HEAD_FAIL:-0}" == 1 && "$*" == "rev-parse --abbrev-ref HEAD" ]]; then
        rc=53
      elif [[ "${EMPTY_GIT_HEAD:-0}" == 1 && "$*" == "rev-parse --abbrev-ref HEAD" ]]; then
        :
      else
        command git "$@" || rc=$?
      fi
    elif [[ "${command_name}" == kubectl ]]; then
      previous=""
      for arg in "$@"; do
        if [[ "${previous}" == -f ]]; then
          if [[ "${arg}" == - ]]; then cat >>"${APPLY_LOG}" || rc=$?
          elif [[ -f "${arg}" ]]; then cat "${arg}" >>"${APPLY_LOG}" || rc=$?
          fi
        fi
        previous="${arg}"
      done
      if [[ "${FAIL_KUBECTL_APPLY:-0}" == 1 && " $* " == *" apply "* ]]; then rc=41; fi
      case "$(cat "${CALL_LOG}" | tail -1)" in
        "kubectl config current-context") printf '%s' "${CURRENT_CONTEXT:-k3d-k3d-cluster}" ;;
        *"list -n dev-hub --output json"*)
          if [[ "${EXIST_VCLUSTER:-0}" == 1 ]]; then printf '[{"Name":"dev-hub","Status":"Ready"}]'; else printf '[]'; fi
          ;;
        *"get namespace dev-hub"*) [[ "${EXIST_NAMESPACE:-0}" == 1 ]] || rc=$? ;;
        *"get priorityclass k3dm-dev-preemptible"*)
          if [[ -n "${LIVE_PREEMPTION_POLICY:-}" ]]; then
            printf '%s' "${LIVE_PREEMPTION_POLICY}"
          else
            rc=1
          fi
          ;;
        *"get --raw=/readyz"*)
          local ready_attempts
          ready_attempts="$(grep -c 'get --raw=/readyz' "${CALL_LOG}" || true)"
          if [[ "${READY_ALWAYS_FAIL:-0}" == 1 \
            || ( -f "${TEST_ROOT}/proxy-dead" && ! -f "${TEST_ROOT}/proxy-refreshed" ) \
            || "${ready_attempts}" -le "${READY_FAIL_COUNT:-0}" ]]; then
            printf 'The connection to the server localhost:11444 was refused'
            rc=1
          else
            printf 'ok'
          fi
          ;;
        *"get resourcequota -n dev-hub -o json"*) printf '{"items":[{"status":{"used":{"limits.memory":"512Mi","limits.cpu":"200m"},"hard":{"limits.memory":"3Gi","limits.cpu":"3"}}}]}' ;;
        *"get applicationset grafana-dashboards-hub"*)
          if [[ "${APPSET_MISSING:-0}" == 1 ]]; then rc=1; else printf '%s' "${APPSET_BRANCH:-release-branch}"; fi
          ;;
        *"get applicationset "*) rc=1 ;;
        *"--kubeconfig ${HOME}/.kube/vclusters/dev-hub.yaml"*"get service hub-prometheus"*)
          local service_attempts
          service_attempts="$(grep -c 'get service hub-prometheus' "${CALL_LOG}" || true)"
          if [[ "${SERVICE_WARNING:-0}" == 1 ]]; then
            printf 'warning: fixture warning on stderr\n' >&2
            printf 'service/hub-prometheus'
          elif [[ "${SERVICE_FAIL_TWICE:-0}" == 1 && "${service_attempts}" -le 2 ]]; then
            printf 'The connection to the server localhost:11444 was refused'
            rc=1
          elif [[ "${SERVICE_ERROR:-}" == unreachable ]]; then
            printf 'The connection to the server localhost:11444 was refused'
            rc=1
          elif [[ "${SERVICE_ERROR:-}" == notfound || "${EXIST_PROMETHEUS_SERVICE:-0}" != 1 ]]; then
            rc=0
          else
            printf 'service/hub-prometheus'
          fi
          ;;
        *"create namespace monitoring"*) printf 'apiVersion: v1\nkind: Namespace\nmetadata:\n  name: monitoring\n' ;;
        *) : ;;
      esac
    elif [[ "${command_name}" == helm && "$(cat "${CALL_LOG}" | tail -1)" == *" history "* ]]; then
      # Helm v4.3.1 pkg/cmd/history.go releaseHistory JSON fields: revision, updated,
      # status, chart, app_version, description.
      local helm_history_call helm_history_release helm_status_var helm_full_var helm_error_var
      helm_history_call="$(cat "${CALL_LOG}" | tail -1)"
      if [[ "${helm_history_call}" == *" history dev-hub-grafana "* ]]; then
        helm_history_release=dev-hub-grafana
        helm_status_var="${HELM_GRAFANA_STATUS:-${HELM_RELEASE_STATUS:-absent}}"
        helm_full_var="${HELM_GRAFANA_FULL_HISTORY_JSON:-${HELM_FULL_HISTORY_JSON:-}}"
        helm_error_var="${HELM_GRAFANA_HISTORY_ERROR:-${HELM_HISTORY_ERROR:-}}"
      else
        helm_history_release=argocd
        helm_status_var="${HELM_ARGOCD_STATUS:-${HELM_RELEASE_STATUS:-absent}}"
        helm_full_var="${HELM_ARGOCD_FULL_HISTORY_JSON:-${HELM_FULL_HISTORY_JSON:-}}"
        helm_error_var="${HELM_ARGOCD_HISTORY_ERROR:-${HELM_HISTORY_ERROR:-}}"
      fi
      if [[ "${helm_history_call}" == *" --max 1 "* && -n "${HELM_HISTORY_MAX_ERROR:-}" ]]; then
        helm_error_var="${HELM_HISTORY_MAX_ERROR}"
      elif [[ "${helm_history_call}" != *" --max 1 "* && -n "${HELM_HISTORY_FULL_ERROR:-}" ]]; then
        helm_error_var="${HELM_HISTORY_FULL_ERROR}"
      fi
      if [[ -n "${helm_error_var}" ]]; then
        printf '%s' "${helm_error_var}" >&2
        rc="${HELM_HISTORY_RC:-1}"
      elif [[ "${helm_status_var}" == absent ]]; then
        printf 'Error: release: not found' >&2
        rc=1
      elif [[ "${helm_status_var}" == empty ]]; then
        printf '[]'
      elif [[ "${HELM_HISTORY_WARNING:-0}" == 1 ]]; then
        printf 'WARNING: fixture history warning\n' >&2
        if [[ "${HELM_STATUS_MISSING:-0}" == 1 ]]; then
          printf '[{"revision":3,"updated":"2026-11-13T00:00:00Z","chart":"fixture-1.0.0","app_version":"1.0.0","description":"fixture"}]'
        elif [[ "${helm_history_call}" == *" --max 1 "* ]]; then
          printf '[{"revision":3,"updated":"2026-11-13T00:00:00Z","status":"%s","chart":"fixture-1.0.0","app_version":"1.0.0","description":"fixture"}]' \
            "${helm_status_var}"
        elif [[ -n "${helm_full_var}" ]]; then
          printf '%s' "${helm_full_var}"
        else
          printf '[{"revision":3,"updated":"2026-11-13T00:00:00Z","status":"%s","chart":"fixture-1.0.0","app_version":"1.0.0","description":"fixture"}]' \
            "${helm_status_var}"
        fi
      elif [[ "${HELM_STATUS_MISSING:-0}" == 1 ]]; then
        printf '[{"revision":3,"updated":"2026-11-13T00:00:00Z","chart":"fixture-1.0.0","app_version":"1.0.0","description":"fixture"}]'
      elif [[ "$(cat "${CALL_LOG}" | tail -1)" == *" --max 1 "* ]]; then
        printf '[{"revision":3,"updated":"2026-11-13T00:00:00Z","status":"%s","chart":"fixture-1.0.0","app_version":"1.0.0","description":"fixture"}]' \
          "${helm_status_var}"
      elif [[ -n "${helm_full_var}" ]]; then
        printf '%s' "${helm_full_var}"
      else
        printf '[{"revision":3,"updated":"2026-11-13T00:00:00Z","status":"%s","chart":"fixture-1.0.0","app_version":"1.0.0","description":"fixture"}]' \
          "${helm_status_var}"
      fi
    elif [[ "${command_name}" == helm && "${FAIL_HELM_RECOVERY:-}" == uninstall \
      && "$(cat "${CALL_LOG}" | tail -1)" == *" uninstall "* ]] \
      && { [[ -z "${FAIL_HELM_RECOVERY_RELEASE:-}" ]] \
        || [[ "$(cat "${CALL_LOG}" | tail -1)" == *" ${FAIL_HELM_RECOVERY_RELEASE} "* ]]; }; then
      rc=43
    elif [[ "${command_name}" == helm && "${FAIL_HELM_RECOVERY:-}" == rollback \
      && "$(cat "${CALL_LOG}" | tail -1)" == *" rollback "* ]] \
      && { [[ -z "${FAIL_HELM_RECOVERY_RELEASE:-}" ]] \
        || [[ "$(cat "${CALL_LOG}" | tail -1)" == *" ${FAIL_HELM_RECOVERY_RELEASE} "* ]]; }; then
      rc=43
    elif [[ "${command_name}" == helm && "${FAIL_HELM_RELEASE:-}" == argocd \
      && "$(cat "${CALL_LOG}" | tail -1)" == *"upgrade --install argocd"* ]]; then
      local argocd_installs
      argocd_installs="$(grep -c 'upgrade --install argocd' "${CALL_LOG}" || true)"
      if [[ "${argocd_installs}" -le "${FAIL_HELM_COUNT:-1}" ]]; then
        [[ "${FAIL_HELM_PROXY_DEATH:-0}" != 1 ]] || : >"${TEST_ROOT}/proxy-dead"
        rc=42
      fi
    elif [[ "${command_name}" == helm && "${FAIL_HELM_RELEASE:-}" == dev-hub-grafana \
      && "$(cat "${CALL_LOG}" | tail -1)" == *"upgrade --install dev-hub-grafana"* ]]; then
      local grafana_installs
      grafana_installs="$(grep -c 'upgrade --install dev-hub-grafana' "${CALL_LOG}" || true)"
      if [[ "${grafana_installs}" -le "${FAIL_HELM_COUNT:-1}" ]]; then
        [[ "${FAIL_HELM_PROXY_DEATH:-0}" != 1 ]] || : >"${TEST_ROOT}/proxy-dead"
        rc=42
      fi
    elif [[ "${command_name}" == helm && "${FAIL_HELM:-}" == grafana \
      && "$(cat "${CALL_LOG}" | tail -1)" == *"upgrade --install dev-hub-grafana"* ]]; then
      rc=42
    elif [[ "${command_name}" == sleep ]]; then
      :
    elif [[ "${command_name}" == vcluster ]]; then
      case "$(cat "${CALL_LOG}" | tail -1)" in
        *" connect dev-hub "*) [[ "${EMPTY_EXPORTED_KUBECONFIG:-0}" == 1 ]] || printf 'apiVersion: v1\nkind: Config\n' ;;
        *"list -n dev-hub --output json"*)
          if [[ "${EXIST_VCLUSTER:-0}" == 1 ]]; then printf '[{"Name":"dev-hub","Status":"Ready"}]'; else printf '[]'; fi
          ;;
        *) : ;;
      esac
    else
      :
    fi
    if (( rc == 0 )) && [[ "${command_name}" == helm \
      && "$(cat "${CALL_LOG}" | tail -1)" == *"upgrade --install argocd"* \
      && "${PROXY_DIES_AFTER_ARGOCD:-0}" == 1 ]]; then
      : >"${TEST_ROOT}/proxy-dead"
    fi
    if (( rc != 0 )); then
      if (( soft )); then return "${rc}"; fi
      _err "failed to execute ${command_name}: ${rc}"
    fi
    (( quiet )) || :
    return 0
  }
  _vcluster_check_prerequisites() { _VCLUSTER_BIN="${VCLUSTER_TEST_BIN:-vcluster}"; }
  _info() { :; }
  _err() { printf 'ERROR: %s\n' "$*" >&2; exit 1; }
  vcluster_create() {
    printf 'vcluster-create %s namespace=%s port=%s values=%s\n' "$1" "$VCLUSTER_NAMESPACE" "$VCLUSTER_LOCAL_PORT" "$VCLUSTER_VALUES_FILE" >>"${CALL_LOG}"
    mkdir -p "$(dirname "${DEV_HUB_KUBECONFIG}")"
    if [[ "${DRY_RUN:-0}" == 1 ]]; then
      return 0
    elif [[ "${EMPTY_CREATED_KUBECONFIG:-0}" != 1 ]]; then
      printf 'fixture kubeconfig\n' >"${DEV_HUB_KUBECONFIG}"
    else
      : >"${DEV_HUB_KUBECONFIG}"
    fi
    mkdir -p "$(dirname "${DEV_HUB_KUBECONFIG}")"
    if [[ "${EMPTY_CREATED_KUBECONFIG:-0}" != 1 ]]; then
      printf 'fixture kubeconfig\n' >"${DEV_HUB_KUBECONFIG}"
    else
      : >"${DEV_HUB_KUBECONFIG}"
    fi
  }
  _vcluster_remove_proxy() { printf 'remove-proxy %s\n' "$1" >>"${CALL_LOG}"; }
  _vcluster_refresh_connection() {
    printf 'refresh-connection %s\n' "$1" >>"${CALL_LOG}"
    [[ ! -f "${TEST_ROOT}/proxy-dead" ]] || : >"${TEST_ROOT}/proxy-refreshed"
  }
  if [[ -r "${SCRIPT_DIR}/plugins/dev_hub.sh" ]]; then
    # shellcheck source=../../plugins/dev_hub.sh
    source "${SCRIPT_DIR}/plugins/dev_hub.sh"
  fi
  # Use the production kubeconfig exporter, with a file writer isolated in the fixture.
  source "${SCRIPT_DIR}/plugins/vcluster.sh"
  _write_sensitive_file() {
    mkdir -p "${HOME}/.kube/vclusters"
    printf '%s' "$2" >"$1"
  }
  _vcluster_check_prerequisites() { _VCLUSTER_BIN="${VCLUSTER_TEST_BIN:-vcluster}"; }
  vcluster_create() {
    printf 'vcluster-create %s namespace=%s port=%s values=%s\n' "$1" "$VCLUSTER_NAMESPACE" "$VCLUSTER_LOCAL_PORT" "$VCLUSTER_VALUES_FILE" >>"${CALL_LOG}"
    mkdir -p "$(dirname "${DEV_HUB_KUBECONFIG}")"
    if [[ "${DRY_RUN:-0}" == 1 ]]; then
      return 0
    elif [[ "${EMPTY_CREATED_KUBECONFIG:-0}" != 1 ]]; then
      printf 'fixture kubeconfig\n' >"${DEV_HUB_KUBECONFIG}"
    else
      : >"${DEV_HUB_KUBECONFIG}"
    fi
  }
  _vcluster_remove_proxy() { printf 'remove-proxy %s\n' "$1" >>"${CALL_LOG}"; }
  _vcluster_refresh_connection() {
    printf 'refresh-connection %s\n' "$1" >>"${CALL_LOG}"
    if [[ -f "${TEST_ROOT}/proxy-dead" && "${REFRESH_UNHEALTHY:-0}" != 1 ]]; then
      : >"${TEST_ROOT}/proxy-refreshed"
    fi
  }
}

_assert_offline_target() {
  [ "${HOME}" = "${TEST_ROOT}/home" ]
  [ "${PATH%%:*}" = "${PATH_STUB_DIR}" ]
  [ -d "${PATH_STUB_DIR}" ]
  [ -x "${PATH_STUB_DIR}/helm" ]
  [ -x "${PATH_STUB_DIR}/kubectl" ]
  [ -x "${PATH_STUB_DIR}/vcluster" ]
  [ -x "${PATH_STUB_DIR}/docker" ]
  [ -x "${PATH_STUB_DIR}/security" ]
}

@test "argocd proxy loss refreshes, recovers and retries once before Grafana" {
  _assert_offline_target
  export FAIL_HELM_RELEASE=argocd FAIL_HELM_PROXY_DEATH=1
  run dev_hub_up
  [ ! -s "${PATH_STUB_LOG}" ]
  [ "${status}" -eq 0 ]
  local argocd_failed refresh recovery argocd_retry grafana_install
  argocd_failed="$(grep -n 'upgrade --install argocd' "${CALL_LOG}" | sed -n '1p' | cut -d: -f1)"
  [ "$(grep -c 'upgrade --install argocd' "${CALL_LOG}")" -eq 2 ]
  refresh="$(grep -n '^refresh-connection dev-hub$' "${CALL_LOG}" | tail -n1 | cut -d: -f1)"
  recovery="$(grep -n 'history argocd -n cicd --max 1' "${CALL_LOG}" | tail -n1 | cut -d: -f1)"
  argocd_retry="$(grep -n 'upgrade --install argocd' "${CALL_LOG}" | sed -n '2p' | cut -d: -f1)"
  grafana_install="$(grep -n 'upgrade --install dev-hub-grafana' "${CALL_LOG}" | tail -n1 | cut -d: -f1)"
  [ -n "${argocd_failed}" ]
  [ -n "${refresh}" ]
  [ -n "${recovery}" ]
  [ "${argocd_failed}" -lt "${refresh}" ]
  [ "${refresh}" -lt "${recovery}" ]
  [ "${recovery}" -lt "${argocd_retry}" ]
  [ "${argocd_retry}" -lt "${grafana_install}" ]
  [[ "${output}" == *"refreshing vCluster connection after Helm lost cluster for release argocd"* ]]
  [ "$(printf '%s\n' "${output}" | grep -c 'refreshing vCluster connection after Helm lost cluster for release argocd')" -eq 1 ]
}

@test "Grafana proxy loss refreshes, recovers and retries once" {
  _assert_offline_target
  export FAIL_HELM_RELEASE=dev-hub-grafana FAIL_HELM_PROXY_DEATH=1
  run dev_hub_up
  [ ! -s "${PATH_STUB_LOG}" ]
  [ "${status}" -eq 0 ]
  local grafana_calls refresh recovery
  grafana_calls="$(grep -n 'upgrade --install dev-hub-grafana' "${CALL_LOG}")"
  [ "$(grep -c 'upgrade --install dev-hub-grafana' "${CALL_LOG}")" -eq 2 ]
  [ "$(printf '%s\n' "${grafana_calls}" | wc -l | tr -d ' ')" -eq 2 ]
  refresh="$(grep -n '^refresh-connection dev-hub$' "${CALL_LOG}" | tail -n1 | cut -d: -f1)"
  recovery="$(grep -n 'history dev-hub-grafana -n monitoring --max 1' "${CALL_LOG}" | tail -n1 | cut -d: -f1)"
  [ -n "${refresh}" ]
  [ -n "${recovery}" ]
  [ "${refresh}" -lt "${recovery}" ]
  [[ "${output}" == *"refreshing vCluster connection after Helm lost cluster for release dev-hub-grafana"* ]]
  [ "$(printf '%s\n' "${output}" | grep -c 'refreshing vCluster connection after Helm lost cluster for release dev-hub-grafana')" -eq 1 ]
}

@test "Grafana proxy is probed and refreshed before its first Helm history call" {
  _assert_offline_target
  export PROXY_DIES_AFTER_ARGOCD=1
  run dev_hub_up
  [ ! -s "${PATH_STUB_LOG}" ]
  [ "${status}" -eq 0 ]
  local argocd_install ready_probe refresh grafana_history
  argocd_install="$(grep -n 'upgrade --install argocd' "${CALL_LOG}" | tail -n1 | cut -d: -f1)"
  ready_probe="$(awk -v start="${argocd_install}" 'NR > start && /get --raw=\/readyz/ { print NR; exit }' "${CALL_LOG}")"
  refresh="$(awk -v start="${argocd_install}" 'NR > start && /^refresh-connection dev-hub$/ { print NR; exit }' "${CALL_LOG}")"
  grafana_history="$(awk -v start="${argocd_install}" 'NR > start && /history dev-hub-grafana/ { print NR; exit }' "${CALL_LOG}")"
  [ -n "${ready_probe}" ]
  [ -n "${refresh}" ]
  [ -n "${grafana_history}" ]
  [ "${argocd_install}" -lt "${ready_probe}" ]
  [ "${ready_probe}" -lt "${refresh}" ]
  [ "${refresh}" -lt "${grafana_history}" ]
}

@test "healthy cluster chart failure is returned without refresh or retry" {
  _assert_offline_target
  export FAIL_HELM_RELEASE=argocd FAIL_HELM_COUNT=1
  run dev_hub_up
  [ ! -s "${PATH_STUB_LOG}" ]
  [ "${status}" -ne 0 ]
  [ "$(grep -c 'upgrade --install argocd' "${CALL_LOG}")" -eq 1 ]
  local failed_install post_failure_refresh post_failure_history
  failed_install="$(grep -n 'upgrade --install argocd' "${CALL_LOG}" | cut -d: -f1)"
  post_failure_refresh="$(awk -v start="${failed_install}" 'NR > start && /^refresh-connection dev-hub$/ { print NR; exit }' "${CALL_LOG}")"
  post_failure_history="$(awk -v start="${failed_install}" 'NR > start && /history argocd/ { print NR; exit }' "${CALL_LOG}")"
  [ -z "${post_failure_refresh}" ]
  [ -z "${post_failure_history}" ]
}

@test "failed retry stops after two helm calls for the release" {
  _assert_offline_target
  export FAIL_HELM_RELEASE=argocd FAIL_HELM_COUNT=2 FAIL_HELM_PROXY_DEATH=1
  run dev_hub_up
  [ ! -s "${PATH_STUB_LOG}" ]
  [ "${status}" -ne 0 ]
  [ "$(grep -c 'upgrade --install argocd' "${CALL_LOG}")" -eq 2 ]
}

@test "unreachable vCluster after refresh reports status and does not retry Helm" {
  _assert_offline_target
  export FAIL_HELM_RELEASE=argocd FAIL_HELM_PROXY_DEATH=1 REFRESH_UNHEALTHY=1
  run dev_hub_up
  [ ! -s "${PATH_STUB_LOG}" ]
  [ "${status}" -ne 0 ]
  [[ "${output}" == *"make dev-hub-status"* ]]
  [ "$(grep -c 'upgrade --install argocd' "${CALL_LOG}")" -eq 1 ]
}

@test "real command wrapper returns first Helm failure so argocd retry can complete" {
  _assert_offline_target
  export REAL_CALL_LOG="${TEST_ROOT}/real-wrapper-calls.log"
  export REAL_REFRESH_MARKER="${TEST_ROOT}/real-wrapper-refreshed"
  : >"${REAL_CALL_LOG}"
  cat >"${PATH_STUB_DIR}/helm" <<'EOF'
#!/bin/bash
printf 'helm %s\n' "$*" >>"${REAL_CALL_LOG}"
if [[ "$*" == *"upgrade --install argocd"* ]] \
  && [[ "$(grep -c 'upgrade --install argocd' "${REAL_CALL_LOG}")" -eq 1 ]]; then
  exit 1
fi
exit 0
EOF
  cat >"${PATH_STUB_DIR}/kubectl" <<'EOF'
#!/bin/bash
printf 'kubectl %s\n' "$*" >>"${REAL_CALL_LOG}"
if [[ "$*" == *"get --raw=/readyz"* && ! -f "${REAL_REFRESH_MARKER}" ]]; then
  exit 1
fi
exit 0
EOF
  chmod +x "${PATH_STUB_DIR}/helm" "${PATH_STUB_DIR}/kubectl"
  [ "${HOME}" = "${TEST_ROOT}/home" ]
  [ "${PATH%%:*}" = "${PATH_STUB_DIR}" ]
  source "${SOURCE_SCRIPTS_DIR}/lib/foundation/scripts/lib/system.sh"
  source "${SOURCE_SCRIPTS_DIR}/plugins/dev_hub.sh"
  DEV_HUB_KUBECONFIG="${HOME}/.kube/vclusters/dev-hub.yaml"
  _vcluster_refresh_connection() {
    printf 'refresh %s\n' "$1" >>"${REAL_CALL_LOG}"
    : >"${REAL_REFRESH_MARKER}"
  }
  _dev_hub_recover_release() {
    printf 'recover %s %s\n' "$1" "$2" >>"${REAL_CALL_LOG}"
  }
  run _dev_hub_helm_install argocd cicd "${TEST_ROOT}" argo/argo-cd -n cicd --wait
  [ "${status}" -eq 0 ]
  [ "$(grep -c 'upgrade --install argocd' "${REAL_CALL_LOG}")" -eq 2 ]
  local first_install refresh recovery second_install
  first_install="$(grep -n 'upgrade --install argocd' "${REAL_CALL_LOG}" | sed -n '1p' | cut -d: -f1)"
  refresh="$(grep -n '^refresh dev-hub$' "${REAL_CALL_LOG}" | cut -d: -f1)"
  recovery="$(grep -n '^recover argocd cicd$' "${REAL_CALL_LOG}" | cut -d: -f1)"
  second_install="$(grep -n 'upgrade --install argocd' "${REAL_CALL_LOG}" | sed -n '2p' | cut -d: -f1)"
  [ -n "${first_install}" ]
  [ -n "${refresh}" ]
  [ -n "${recovery}" ]
  [ -n "${second_install}" ]
  [ "${first_install}" -lt "${refresh}" ]
  [ "${refresh}" -lt "${recovery}" ]
  [ "${recovery}" -lt "${second_install}" ]
}

setup_sync_repo() {
  local sync_root="${TEST_ROOT}/sync"
  export SYNC_CLONE="${sync_root}/clone" REAL_GIT=1
  mkdir -p "${sync_root}"
  git init --bare "${sync_root}/origin.git" >/dev/null 2>&1
  git clone "${sync_root}/origin.git" "${SYNC_CLONE}" >/dev/null 2>&1
  git -C "${SYNC_CLONE}" config user.name 'Dev Hub Test'
  git -C "${SYNC_CLONE}" config user.email 'dev-hub-test@example.invalid'
  mkdir -p "${SYNC_CLONE}/scripts/etc/argocd"
  cp -R "${SOURCE_SCRIPTS_DIR}/etc/argocd/applicationsets" \
    "${SYNC_CLONE}/scripts/etc/argocd/"
  git -C "${SYNC_CLONE}" checkout -qb release-branch
  git -C "${SYNC_CLONE}" add scripts/etc/argocd/applicationsets
  git -C "${SYNC_CLONE}" commit -qm 'fixture ApplicationSet'
  git -C "${SYNC_CLONE}" push -qu origin release-branch
  git -C "${SYNC_CLONE}" branch other-branch release-branch
  git -C "${SYNC_CLONE}" push -qu origin other-branch
  git -C "${SYNC_CLONE}" branch main release-branch
  git -C "${SYNC_CLONE}" push -qu origin main
  git -C "${SYNC_CLONE}" branch deploy/hub release-branch
  git -C "${SYNC_CLONE}" push -qu origin deploy/hub
  cd "${SYNC_CLONE}"
}

teardown() {
  rm -rf -- "${TEST_ROOT}"
}

@test "dev hub up applies host objects in namespace and creates the vCluster with its dedicated settings" {
  local argocd_version
  argocd_version="$(sed -n 's/^export ARGOCD_HELM_CHART_VERSION="\([^"]*\)".*/\1/p' \
    "${SOURCE_SCRIPTS_DIR}/etc/argocd/vars.sh")"
  dev_hub_up
  grep -F 'apply -f '"${SCRIPT_DIR}"'/etc/dev-hub/priorityclass.yaml' "${CALL_LOG}"
  grep -F 'apply -n dev-hub -f '"${SCRIPT_DIR}"'/etc/dev-hub/resourcequota.yaml' "${CALL_LOG}"
  grep -F 'vcluster-create dev-hub namespace=dev-hub port=11444' "${CALL_LOG}"
  [ "$(grep -c '^vcluster-create dev-hub' "${CALL_LOG}")" -eq 1 ]
  grep -F 'upgrade --install argocd argo/argo-cd' "${CALL_LOG}" | grep -F -- "--version ${argocd_version} " | grep -F -- '--wait'
  grep -E '^kubectl --kubeconfig .* apply -f .*/argocd-project.yaml$' "${CALL_LOG}"
  local grafana_call
  grafana_call="$(grep -F 'upgrade --install dev-hub-grafana ' "${CALL_LOG}")"
  [[ " ${grafana_call} " == *' --version 8.8.2 '* ]]
  [[ " ${grafana_call} " == *' --wait '* ]]
  [[ " ${grafana_call} " == *' --rollback-on-failure '* ]]
  [[ " ${grafana_call} " == *' --timeout 10m '* ]]
}

@test "M1/N1 dev-hub values disable controller-manager leader election" {
  source "${BATS_TEST_DIRNAME}/../python_yaml.bash"
  local python_yaml
  python_yaml="$(k3dm_python_yaml)"
  "${python_yaml}" - "${SCRIPT_DIR}/etc/vcluster/values-dev-hub.yaml" <<'PY'
import sys
import yaml

with open(sys.argv[1], encoding="utf-8") as handle:
    actual = yaml.safe_load(handle)
assert actual["controlPlane"]["distro"]["k8s"]["controllerManager"]["extraArgs"] == ["--leader-elect=false"]
del actual["controlPlane"]["distro"]
expected = yaml.safe_load("""
controlPlane:
  statefulSet:
    scheduling:
      priorityClassName: k3dm-dev-preemptible
    resources:
      requests: {cpu: 200m, memory: 256Mi}
      limits: {cpu: 500m, memory: 768Mi}
    persistence:
      volumeClaim: {enabled: true, size: 2Gi, storageClass: local-path}
  coredns:
    deployment:
      resources:
        requests: {cpu: 20m, memory: 32Mi}
        limits: {cpu: 100m, memory: 128Mi}
sync:
  toHost:
    priorityClasses: {enabled: false}
    configMaps: {all: false}
    pods: {priorityClassName: k3dm-dev-preemptible}
  fromHost:
    priorityClasses: {enabled: false}
networking:
  replicateServices:
    fromHost:
      - {from: monitoring/kube-prometheus-stack-prometheus, to: monitoring/hub-prometheus}
""")
assert actual == expected, "other values-dev-hub.yaml keys changed"
print("controller-manager leader election disabled; remaining values unchanged")
PY
}

@test "M2/N2 both chart installs have rollback-on-failure and explicit timeout" {
  dev_hub_up
  local call
  for release in argocd dev-hub-grafana; do
    call="$(grep -F "upgrade --install ${release} " "${CALL_LOG}")"
    [[ " ${call} " == *' --wait '* ]]
    [[ " ${call} " == *' --rollback-on-failure '* ]]
    [[ " ${call} " == *' --timeout 10m '* ]]
  done
}

@test "M3 pending-install releases are uninstalled before their chart install" {
  for status in pending-install uninstalling; do
    export HELM_RELEASE_STATUS="${status}"
    : >"${CALL_LOG}"
    dev_hub_up
    for spec in "argocd cicd" "dev-hub-grafana monitoring"; do
      read -r release namespace <<<"${spec}"
      recovery="$(grep -nF "uninstall ${release} -n ${namespace}" "${CALL_LOG}" | cut -d: -f1)"
      install="$(grep -nF "upgrade --install ${release} " "${CALL_LOG}" | cut -d: -f1)"
      [ -n "${recovery}" ] && [ -n "${install}" ] && [ "${recovery}" -lt "${install}" ]
    done
  done
}

@test "M4 pending releases roll back to newest deployed or superseded revision" {
  for recovery_case in \
    'pending-upgrade 1 [{"revision":1,"updated":"2026-11-10T00:00:00Z","status":"superseded","chart":"fixture-1.0.0","app_version":"1.0.0","description":"old"},{"revision":2,"updated":"2026-11-11T00:00:00Z","status":"failed","chart":"fixture-1.0.0","app_version":"1.0.0","description":"failed"},{"revision":3,"updated":"2026-11-12T00:00:00Z","status":"pending-upgrade","chart":"fixture-1.0.0","app_version":"1.0.0","description":"pending"}]' \
    'pending-upgrade 2 [{"revision":1,"updated":"2026-11-09T00:00:00Z","status":"superseded","chart":"fixture-1.0.0","app_version":"1.0.0","description":"older"},{"revision":2,"updated":"2026-11-10T00:00:00Z","status":"deployed","chart":"fixture-1.0.0","app_version":"1.0.0","description":"newest-good"},{"revision":3,"updated":"2026-11-11T00:00:00Z","status":"failed","chart":"fixture-1.0.0","app_version":"1.0.0","description":"failed"},{"revision":4,"updated":"2026-11-12T00:00:00Z","status":"pending-upgrade","chart":"fixture-1.0.0","app_version":"1.0.0","description":"pending"}]' \
    'pending-rollback 4 [{"revision":4,"updated":"2026-11-10T00:00:00Z","status":"deployed","chart":"fixture-1.0.0","app_version":"1.0.0","description":"old"},{"revision":5,"updated":"2026-11-11T00:00:00Z","status":"failed","chart":"fixture-1.0.0","app_version":"1.0.0","description":"failed"},{"revision":6,"updated":"2026-11-12T00:00:00Z","status":"pending-rollback","chart":"fixture-1.0.0","app_version":"1.0.0","description":"pending"}]'; do
    IFS=' ' read -r status target_revision history <<<"${recovery_case}"
    export HELM_RELEASE_STATUS="${status}" HELM_FULL_HISTORY_JSON="${history}"
    : >"${CALL_LOG}"
    dev_hub_up
    for spec in "argocd cicd" "dev-hub-grafana monitoring"; do
      read -r release namespace <<<"${spec}"
      recovery="$(grep -nF "rollback ${release} ${target_revision} -n ${namespace}" "${CALL_LOG}" | cut -d: -f1)"
      install="$(grep -nF "upgrade --install ${release} " "${CALL_LOG}" | cut -d: -f1)"
      [ -n "${recovery}" ] && [ -n "${install}" ] && [ "${recovery}" -lt "${install}" ]
    done
  done
  export HELM_RELEASE_STATUS=pending-upgrade
  export HELM_FULL_HISTORY_JSON='[{"revision":3,"updated":"2026-11-12T00:00:00Z","status":"pending-upgrade","chart":"fixture-1.0.0","app_version":"1.0.0","description":"pending"}]'
  : >"${CALL_LOG}"
  dev_hub_up
  for spec in "argocd cicd" "dev-hub-grafana monitoring"; do
    read -r release namespace <<<"${spec}"
    recovery="$(grep -nF "uninstall ${release} -n ${namespace}" "${CALL_LOG}" | cut -d: -f1)"
    install="$(grep -nF "upgrade --install ${release} " "${CALL_LOG}" | cut -d: -f1)"
    [ -n "${recovery}" ] && [ -n "${install}" ] && [ "${recovery}" -lt "${install}" ]
  done
  if grep -F 'rollback ' "${CALL_LOG}"; then return 1; fi
}

@test "M5 DEV_HUB_HELM_TIMEOUT overrides both chart timeouts" {
  export DEV_HUB_HELM_TIMEOUT=3m
  dev_hub_up
  for release in argocd dev-hub-grafana; do
    call="$(grep -F "upgrade --install ${release} " "${CALL_LOG}")"
    [[ " ${call} " == *' --timeout 3m '* ]]
  done
}

@test "history warnings on stderr do not corrupt status or full-history JSON" {
  export HELM_HISTORY_WARNING=1
  for status in deployed pending-install; do
    export HELM_RELEASE_STATUS="${status}"
    : >"${CALL_LOG}"
    dev_hub_up
    for spec in "argocd cicd" "dev-hub-grafana monitoring"; do
      read -r release namespace <<<"${spec}"
      install="$(grep -nF "upgrade --install ${release} " "${CALL_LOG}" | cut -d: -f1)"
      [ -n "${install}" ]
      if [[ "${status}" == pending-install ]]; then
        recovery="$(grep -nF "uninstall ${release} -n ${namespace}" "${CALL_LOG}" | cut -d: -f1)"
        [ -n "${recovery}" ] && [ "${recovery}" -lt "${install}" ]
      else
        if grep -F "uninstall ${release} -n ${namespace}" "${CALL_LOG}"; then return 1; fi
      fi
    done
  done

  export HELM_RELEASE_STATUS=pending-upgrade
  export HELM_FULL_HISTORY_JSON='[{"revision":7,"updated":"2026-11-10T00:00:00Z","status":"deployed","chart":"fixture-1.0.0","app_version":"1.0.0","description":"deployed"},{"revision":8,"updated":"2026-11-12T00:00:00Z","status":"pending-upgrade","chart":"fixture-1.0.0","app_version":"1.0.0","description":"pending"}]'
  : >"${CALL_LOG}"
  dev_hub_up
  for release in argocd dev-hub-grafana; do
    rollback="$(grep -nF "rollback ${release} 7 " "${CALL_LOG}" | cut -d: -f1)"
    install="$(grep -nF "upgrade --install ${release} " "${CALL_LOG}" | cut -d: -f1)"
    [ -n "${rollback}" ] && [ -n "${install}" ] && [ "${rollback}" -lt "${install}" ]
  done
}

@test "history with a missing status fails loudly before chart install" {
  export HELM_RELEASE_STATUS=deployed HELM_STATUS_MISSING=1
  run dev_hub_up
  [ "${status}" -ne 0 ]
  [[ "${output}" == *"argocd"* && "${output}" == *"missing status"* ]]
  if grep -F 'upgrade --install argocd ' "${CALL_LOG}"; then return 1; fi
}

@test "N3 absent deployed and failed releases are left untouched with installed controls" {
  for status in absent empty deployed failed; do
    export HELM_RELEASE_STATUS="${status}"
    : >"${CALL_LOG}"
    dev_hub_up
    if grep -E '^helm .* (uninstall|rollback) ' "${CALL_LOG}"; then return 1; fi
    grep -F 'upgrade --install argocd ' "${CALL_LOG}"
    grep -F 'upgrade --install dev-hub-grafana ' "${CALL_LOG}"
  done
}

@test "N4 failed pending-release recovery stops before upgrade-install" {
  export HELM_RELEASE_STATUS=pending-install FAIL_HELM_RECOVERY=uninstall
  run dev_hub_up
  [ "${status}" -ne 0 ]
  [[ "${output}" == *"argocd"* ]]
  if grep -F 'upgrade --install argocd ' "${CALL_LOG}"; then return 1; fi

  : >"${CALL_LOG}"
  export HELM_RELEASE_STATUS=pending-upgrade FAIL_HELM_RECOVERY=rollback
  export HELM_FULL_HISTORY_JSON='[{"revision":1,"updated":"2026-11-10T00:00:00Z","status":"deployed","chart":"fixture-1.0.0","app_version":"1.0.0","description":"old"},{"revision":2,"updated":"2026-11-12T00:00:00Z","status":"pending-upgrade","chart":"fixture-1.0.0","app_version":"1.0.0","description":"pending"}]'
  run dev_hub_up
  [ "${status}" -ne 0 ]
  [[ "${output}" == *"argocd"* ]]
  if grep -F 'upgrade --install argocd ' "${CALL_LOG}"; then return 1; fi

  : >"${CALL_LOG}"
  export HELM_ARGOCD_STATUS=deployed HELM_GRAFANA_STATUS=pending-install
  export FAIL_HELM_RECOVERY=uninstall FAIL_HELM_RECOVERY_RELEASE=dev-hub-grafana
  run dev_hub_up
  [ "${status}" -ne 0 ]
  [[ "${output}" == *"dev-hub-grafana"* ]]
  grep -F 'upgrade --install argocd ' "${CALL_LOG}"
  if grep -F 'upgrade --install dev-hub-grafana ' "${CALL_LOG}"; then return 1; fi
}

@test "N5 unexpected statuses and history errors stop both chart installs" {
  export HELM_RELEASE_STATUS=unrecognized-status
  run dev_hub_up
  [ "${status}" -ne 0 ]
  [[ "${output}" == *"argocd"* && "${output}" == *"unrecognized-status"* ]]
  if grep -F 'upgrade --install argocd ' "${CALL_LOG}"; then return 1; fi
  : >"${CALL_LOG}"
  export HELM_HISTORY_ERROR='Kubernetes API unavailable' HELM_HISTORY_RC=23
  run dev_hub_up
  [ "${status}" -ne 0 ]
  [[ "${output}" == *"argocd"* && "${output}" == *"exit 23"* \
    && "${output}" == *"Kubernetes API unavailable"* ]]
  if grep -F 'upgrade --install argocd ' "${CALL_LOG}"; then return 1; fi

  : >"${CALL_LOG}"
  export HELM_ARGOCD_STATUS=deployed HELM_GRAFANA_STATUS=unrecognized-status
  unset HELM_HISTORY_ERROR
  run dev_hub_up
  [ "${status}" -ne 0 ]
  [[ "${output}" == *"dev-hub-grafana"* && "${output}" == *"unrecognized-status"* ]]
  grep -F 'upgrade --install argocd ' "${CALL_LOG}"
  if grep -F 'upgrade --install dev-hub-grafana ' "${CALL_LOG}"; then return 1; fi

  : >"${CALL_LOG}"
  export HELM_ARGOCD_STATUS=deployed HELM_GRAFANA_HISTORY_ERROR='Error: Kubernetes API unavailable'
  run dev_hub_up
  [ "${status}" -ne 0 ]
  [[ "${output}" == *"dev-hub-grafana"* ]]
  grep -F 'upgrade --install argocd ' "${CALL_LOG}"
  if grep -F 'upgrade --install dev-hub-grafana ' "${CALL_LOG}"; then return 1; fi

  : >"${CALL_LOG}"
  unset HELM_ARGOCD_STATUS HELM_GRAFANA_STATUS HELM_GRAFANA_HISTORY_ERROR
  export HELM_RELEASE_STATUS=pending-upgrade HELM_HISTORY_FULL_ERROR='full history backend failed' HELM_HISTORY_RC=29
  export HELM_FULL_HISTORY_JSON='[{"revision":1,"updated":"2026-11-10T00:00:00Z","status":"deployed","chart":"fixture-1.0.0","app_version":"1.0.0","description":"old"}]'
  run dev_hub_up
  [ "${status}" -ne 0 ]
  [[ "${output}" == *"argocd"* && "${output}" == *"exit 29"* \
    && "${output}" == *"full history backend failed"* ]]
  if grep -F 'upgrade --install argocd ' "${CALL_LOG}"; then return 1; fi
}

@test "invalid rollback revision fails without cleanup or chart install" {
  export HELM_RELEASE_STATUS=pending-upgrade
  export HELM_FULL_HISTORY_JSON='[{"revision":"not-a-number","updated":"2026-11-10T00:00:00Z","status":"deployed","chart":"fixture-1.0.0","app_version":"1.0.0","description":"bad revision"},{"revision":2,"updated":"2026-11-12T00:00:00Z","status":"pending-upgrade","chart":"fixture-1.0.0","app_version":"1.0.0","description":"pending"}]'
  run dev_hub_up
  [ "${status}" -ne 0 ]
  [[ "${output}" == *"argocd"* && "${output}" == *"rollback revision"* ]]
  if grep -E '^helm .* (uninstall|rollback) ' "${CALL_LOG}"; then return 1; fi
  if grep -F 'upgrade --install argocd ' "${CALL_LOG}"; then return 1; fi
}

@test "priority class manifest omits preemptionPolicy and keeps its priority value" {
  local manifest="${SCRIPT_DIR}/etc/dev-hub/priorityclass.yaml"
  grep -Eq '^  name: k3dm-dev-preemptible$' "${manifest}"
  grep -Eq '^value: -100$' "${manifest}"
  grep -Eq '^globalDefault: false$' "${manifest}"
  if grep -Eq '^preemptionPolicy:' "${manifest}"; then return 1; fi
}

@test "dev hub up replaces an existing class with a non-default policy before applying it" {
  export LIVE_PREEMPTION_POLICY=Never
  dev_hub_up
  local delete_line apply_line
  delete_line="$(grep -nF -- 'delete priorityclass k3dm-dev-preemptible' "${CALL_LOG}" | cut -d: -f1)"
  apply_line="$(grep -nF -- "apply -f ${SCRIPT_DIR}/etc/dev-hub/priorityclass.yaml" "${CALL_LOG}" | cut -d: -f1)"
  [ -n "${delete_line}" ] && [ -n "${apply_line}" ]
  [ "${delete_line}" -lt "${apply_line}" ]
}

@test "dev hub up preserves an absent or default-policy priority class" {
  dev_hub_up
  if grep -F 'delete priorityclass k3dm-dev-preemptible' "${CALL_LOG}"; then return 1; fi
  grep -F -- "apply -f ${SCRIPT_DIR}/etc/dev-hub/priorityclass.yaml" "${CALL_LOG}"
  : >"${CALL_LOG}"
  export LIVE_PREEMPTION_POLICY=PreemptLowerPriority
  dev_hub_up
  if grep -F 'delete priorityclass k3dm-dev-preemptible' "${CALL_LOG}"; then return 1; fi
  grep -F -- "apply -f ${SCRIPT_DIR}/etc/dev-hub/priorityclass.yaml" "${CALL_LOG}"
}

@test "dev-hub dry run skips kubeconfig checks, password setup, and chart installs" {
  export DRY_RUN=1
  run dev_hub_up
  [ "${status}" -eq 0 ]
  [[ "${output}" == *"DRY_RUN: would install argo-cd ${DEV_HUB_ARGOCD_VERSION} and grafana ${DEV_HUB_GRAFANA_VERSION} into the dev-hub vCluster"* ]]
  if grep -E '^(security|helm) ' "${CALL_LOG}"; then return 1; fi
}

@test "dev hub dry run reports the shared Argo CD image tag" {
  export DRY_RUN=1
  run dev_hub_up
  [ "${status}" -eq 0 ]
  [[ "${output}" == *"(Argo CD image v3.5.13)"* ]]
}

@test "service check failure branch does not contain an impossible success condition" {
  awk '/if \(\( service_rc != 0 \)\); then/ { in_failure=1; found=1; next } \
    in_failure && /fi/ { in_failure=0 } \
    in_failure && /service_rc == 0/ { exit 1 } \
    END { if (!found) exit 1 }' "${SOURCE_SCRIPTS_DIR}/plugins/dev_hub.sh"
}

@test "dev hub up is idempotent for an existing namespace and vCluster" {
  export EXIST_NAMESPACE=1 EXIST_VCLUSTER=1 EXIST_PROMETHEUS_SERVICE=1
  printf 'fixture kubeconfig\n' >"${HOME}/.kube/vclusters/dev-hub.yaml"
  dev_hub_up
  if grep -q 'create namespace dev-hub' "${CALL_LOG}"; then return 1; fi
  if grep -q '^vcluster-create ' "${CALL_LOG}"; then return 1; fi
  grep -Fx 'refresh-connection dev-hub' "${CALL_LOG}"
  grep -F -- "--kubeconfig ${HOME}/.kube/vclusters/dev-hub.yaml --request-timeout=5s -n monitoring get service hub-prometheus" "${CALL_LOG}"
}

@test "existing dev hub fails with repair guidance when replicated Prometheus Service is missing" {
  export EXIST_NAMESPACE=1 EXIST_VCLUSTER=1
  run dev_hub_up
  [ "${status}" -ne 0 ]
  [[ "${output}" == *"make dev-hub-down then make dev-hub-up"* ]]
  grep -Fx 'refresh-connection dev-hub' "${CALL_LOG}"
  grep -F -- "--kubeconfig ${HOME}/.kube/vclusters/dev-hub.yaml --request-timeout=5s -n monitoring get service hub-prometheus" "${CALL_LOG}"
  [ "$(grep -c 'get service hub-prometheus' "${CALL_LOG}")" -eq 1 ]
  [ "$(grep -c '^sleep ' "${CALL_LOG}" || true)" -eq 0 ]
}

@test "dev hub up rejects and removes an empty kubeconfig from vCluster creation" {
  export EMPTY_CREATED_KUBECONFIG=1
  run dev_hub_up
  [ "${status}" -ne 0 ]
  [[ "${output}" == *"did not produce a non-empty kubeconfig"* ]]
  [ ! -e "${HOME}/.kube/vclusters/dev-hub.yaml" ]
  if grep -E 'helm .*upgrade --install' "${CALL_LOG}"; then return 1; fi
}

@test "dev hub up rejects and removes an empty kubeconfig from export" {
  export EXIST_NAMESPACE=1 EXIST_VCLUSTER=1 EMPTY_EXPORTED_KUBECONFIG=1
  : >"${HOME}/.kube/vclusters/dev-hub.yaml"
  run dev_hub_up
  [ "${status}" -ne 0 ]
  [[ "${output}" == *"export produced an empty file"* ]]
  [ ! -e "${HOME}/.kube/vclusters/dev-hub.yaml" ]
  grep -F 'vcluster connect dev-hub -n dev-hub --local-port 11444 --print' "${CALL_LOG}"
  if grep -E 'helm .*upgrade --install' "${CALL_LOG}"; then return 1; fi
}

@test "first-up vCluster absence is a soft query result, not a command error" {
  _dev_hub_load_vcluster
  _vcluster_check_prerequisites
  run _dev_hub_cluster_exists
  [ "${status}" -eq 1 ]
  [[ "${output}" != *"ERROR:"* ]]
  grep -E '^soft=1 jq -e --arg name dev-hub ' "${WRAPPER_LOG}"
}

@test "M4 missing ApplicationSet reports unknown and still prints Grafana access" {
  export APPSET_MISSING=1
  run dev_hub_status
  [ "${status}" -eq 0 ]
  [[ "${output}" == *"ApplicationSet targetRevision: unknown"* ]]
  [[ "${output}" == *"Grafana URL: http://127.0.0.1:13000"* ]]
  grep -E '^soft=1 kubectl --kubeconfig .* get applicationset grafana-dashboards-hub ' "${WRAPPER_LOG}"
}

@test "chart installation removes its password secret directory after helm failure" {
  export FAIL_HELM=grafana
  run _dev_hub_install_charts
  [ "${status}" -ne 0 ]
  [ -s "${TEMP_PATH_LOG}" ]
  while IFS= read -r temp_path; do
    [ ! -e "${temp_path}" ]
    [ ! -e "${temp_path}/grafana-secret.yaml" ]
  done <"${TEMP_PATH_LOG}"
}

@test "dev hub up stops when the written Grafana password does not verify" {
  export SECURITY_MISSING=1 SECURITY_MISMATCH=1
  run dev_hub_up
  [ "${status}" -ne 0 ]
  if grep -F 'admin-password:' "${APPLY_LOG}"; then return 1; fi
  if grep -F 'upgrade --install dev-hub-grafana' "${CALL_LOG}"; then return 1; fi
}

@test "dev hub up stops for failed or empty temporary directory creation" {
  export FAIL_MKTEMP=1
  run dev_hub_up
  [ "${status}" -ne 0 ]
  if grep -F 'admin-password:' "${APPLY_LOG}"; then return 1; fi
  if grep -F 'upgrade --install dev-hub-grafana' "${CALL_LOG}"; then return 1; fi
  : >"${CALL_LOG}" "${APPLY_LOG}" "${TEMP_PATH_LOG}" "${WRAPPER_LOG}"
  unset FAIL_MKTEMP
  export EMPTY_MKTEMP=1
  run dev_hub_up
  [ "${status}" -ne 0 ]
  if grep -F 'upgrade --install dev-hub-grafana' "${CALL_LOG}"; then return 1; fi
  if grep -F 'admin-password:' "${APPLY_LOG}"; then return 1; fi
}

@test "dev hub up stops for failed or empty OpenSSL output before Keychain write" {
  export SECURITY_MISSING=1 OPENSSL_EMPTY=1
  run dev_hub_up
  [ "${status}" -ne 0 ]
  if grep -Fx 'security -i' "${CALL_LOG}"; then return 1; fi
  if grep -F 'upgrade --install dev-hub-grafana' "${CALL_LOG}"; then return 1; fi
  : >"${CALL_LOG}" "${APPLY_LOG}" "${TEMP_PATH_LOG}" "${WRAPPER_LOG}"
  export OPENSSL_EMPTY=0 OPENSSL_FAIL=1
  run dev_hub_up
  [ "${status}" -ne 0 ]
  if grep -Fx 'security -i' "${CALL_LOG}"; then return 1; fi
  if grep -F 'upgrade --install dev-hub-grafana' "${CALL_LOG}"; then return 1; fi
}

@test "dev-hub sync removes its rendered ApplicationSet after apply failure" {
  setup_sync_repo
  SCRIPT_DIR="${SYNC_CLONE}/scripts"
  export FAIL_KUBECTL_APPLY=1
  run dev_hub_sync "release-branch"
  [ "${status}" -ne 0 ]
  [ -s "${TEMP_PATH_LOG}" ]
  while IFS= read -r temp_path; do [ ! -e "${temp_path}" ]; done <"${TEMP_PATH_LOG}"
}

@test "dispatcher reaches dev_hub_sync and preserves subshell state" {
  run env HOME="$HOME" PATH="$PATH" bash "$SCRIPT_DIR/k3d-manager" dev_hub_sync main
  [ "$status" -ne 0 ]
  [[ "$output" == *"refuses protected branch 'main'"* ]]
  [[ "$output" != *"not found in plugins"* ]]

  run bash -c 'SCRIPT_DIR="$1"; PLUGINS_DIR="$SCRIPT_DIR/plugins"; source "$SCRIPT_DIR/plugins/dev_hub.sh"; before=$PWD; SENTINEL=before; _dev_hub_load_vcluster() { cd /; SENTINEL=leaked; }; dev_hub_sync main >/dev/null 2>&1 || :; [[ $PWD == "$before" && $SENTINEL == before ]]' _ "$SOURCE_SCRIPTS_DIR"
  [ "$status" -eq 0 ]
}

@test "dev hub up refuses a non-hub current context before lifecycle calls" {
  export CURRENT_CONTEXT=ubuntu-k3s
  run dev_hub_up
  [ "${status}" -ne 0 ]
  [[ "${output}" == *"ubuntu-k3s"* && "${output}" == *"k3d-k3d-cluster"* ]]
  [ "$(wc -l <"${CALL_LOG}")" -eq 1 ]
  grep -Fx 'kubectl config current-context' "${CALL_LOG}"
  if grep -E 'vcluster-create|vcluster (create|delete|list)|(^| )apply( |$)|(^| )delete( |$)' "${CALL_LOG}"; then return 1; fi
}

@test "dev hub down refuses a non-hub current context before lifecycle calls" {
  export CURRENT_CONTEXT=ubuntu-k3s
  run dev_hub_down
  [ "${status}" -ne 0 ]
  [[ "${output}" == *"ubuntu-k3s"* && "${output}" == *"k3d-k3d-cluster"* ]]
  [ "$(wc -l <"${CALL_LOG}")" -eq 1 ]
  grep -Fx 'kubectl config current-context' "${CALL_LOG}"
  if grep -E 'vcluster-create|vcluster (create|delete|list)|(^| )apply( |$)|(^| )delete( |$)' "${CALL_LOG}"; then return 1; fi
}

@test "dev hub status refuses a non-hub current context before read calls" {
  export CURRENT_CONTEXT=ubuntu-k3s
  run dev_hub_status
  [ "${status}" -ne 0 ]
  [[ "${output}" == *"ubuntu-k3s"* && "${output}" == *"k3d-k3d-cluster"* ]]
  [ "$(wc -l <"${CALL_LOG}")" -eq 1 ]
  grep -Fx 'kubectl config current-context' "${CALL_LOG}"
  if grep -E 'vcluster-create|vcluster (create|delete|list)|(^| )apply( |$)|(^| )delete( |$)' "${CALL_LOG}"; then return 1; fi
}

@test "N1 positive control has a namespaced quota apply and the intended context" {
  dev_hub_up
  grep -F -- '--context k3d-k3d-cluster apply -n dev-hub -f ' "${CALL_LOG}"
  while IFS= read -r call; do
    [[ "${call}" == *'--context k3d-k3d-cluster'* ]] || continue
    [[ " ${call} " == *' -n dev-hub '* ]] && continue
    [[ "${call}" == 'kubectl --context k3d-k3d-cluster get priorityclass k3dm-dev-preemptible -o jsonpath={.preemptionPolicy}' \
      || "${call}" == 'kubectl --context k3d-k3d-cluster delete priorityclass k3dm-dev-preemptible' \
      || "${call}" == "kubectl --context k3d-k3d-cluster apply -f ${SCRIPT_DIR}/etc/dev-hub/priorityclass.yaml" ]] || return 1
  done <"${CALL_LOG}"
}

@test "N2 scanner catches a Vault address fixture and passes current Part A files" {
  local fixture="${TEST_ROOT}/fixture.yaml"
  printf 'endpoint: VAULT_ADDR\n' >"${fixture}"
  grep -Eq 'VAULT_ADDR|vault token|ExternalSecret|SecretStore|kubeconfig|pushgateway|remote_write' "${fixture}"
  [ -f "${SCRIPT_DIR}/etc/vcluster/values-dev-hub.yaml" ]
  if grep -REin 'VAULT_ADDR|vault token|ExternalSecret|SecretStore|kubeconfig|pushgateway|remote_write' \
    "${SCRIPT_DIR}/etc/dev-hub" "${SCRIPT_DIR}/etc/vcluster/values-dev-hub.yaml"; then return 1; fi
}

@test "N3 positive control creates dev-hub in dev-hub and never uses vclusters" {
  dev_hub_up
  grep -F 'vcluster-create dev-hub namespace=dev-hub' "${CALL_LOG}"
  if grep -E ' -n vclusters([[:space:]]|$)' "${CALL_LOG}"; then return 1; fi
}

@test "N5 down deletes the vCluster and only the dev-hub host namespace and local files" {
  printf 'fixture kubeconfig\n' >"${HOME}/.kube/vclusters/dev-hub.yaml"
  dev_hub_down
  grep -F 'vcluster delete dev-hub -n dev-hub --wait' "${CALL_LOG}"
  grep -F 'delete namespace dev-hub -n dev-hub --ignore-not-found' "${CALL_LOG}"
  grep -F 'remove-proxy dev-hub' "${CALL_LOG}"
  [ ! -e "${HOME}/.kube/vclusters/dev-hub.yaml" ]
  if grep -F 'cicd' "${CALL_LOG}"; then return 1; fi
}

@test "N6 scanner rejects configMaps all true and no dashboard ConfigMap volume is introduced" {
  local fixture="${TEST_ROOT}/values-dev-hub.yaml"
  printf 'sync:\n  toHost:\n    configMaps:\n      all: true\n' >"${fixture}"
  grep -Eq 'configMaps:[[:space:]]*$' "${fixture}"
  grep -Eq 'all:[[:space:]]*true' "${fixture}"
  [ -f "${SCRIPT_DIR}/etc/vcluster/values-dev-hub.yaml" ]
  if grep -REn 'all:[[:space:]]*true|mountPath:.*dashboard|configMap:.*dashboard' \
    "${SCRIPT_DIR}/etc/vcluster/values-dev-hub.yaml" "${SCRIPT_DIR}/etc/dev-hub"; then return 1; fi
}

@test "M1 CoreDNS deployment resources retain the vCluster limits" {
  source "${BATS_TEST_DIRNAME}/../python_yaml.bash"
  local python_yaml
  python_yaml="$(k3dm_python_yaml)"
  "${python_yaml}" - "${SCRIPT_DIR}/etc/vcluster/values-dev-hub.yaml" <<'PY'
import sys
import yaml

with open(sys.argv[1], encoding="utf-8") as handle:
    values = yaml.safe_load(handle)
resources = values["controlPlane"]["coredns"]["deployment"]["resources"]
assert resources == {
    "requests": {"cpu": "20m", "memory": "32Mi"},
    "limits": {"cpu": "100m", "memory": "128Mi"},
}, resources
print("CoreDNS requests 20m/32Mi; limits 100m/128Mi")
PY
}

@test "M2 every vCluster values file uses a v0.32.1 root key and N1 rejects top-level coredns" {
  source "${BATS_TEST_DIRNAME}/../python_yaml.bash"
  local python_yaml
  python_yaml="$(k3dm_python_yaml)"
  "${python_yaml}" - "${SCRIPT_DIR}/etc/vcluster" <<'PY'
from pathlib import Path
import sys
import yaml

# Source: chart/values.schema.json at v0.32.1, tag commit 9d2cec3;
# captured on m4-air 2026-11-13. Root properties from the captured schema.
allowed = {
    "controlPlane", "deletion", "deploy", "experimental", "exportKubeConfig",
    "global", "integrations", "logging", "networking", "platform", "plugin",
    "plugins", "policies", "privateNodes", "pro", "rbac", "serviceCIDR", "sleep",
    "snapshots", "sync", "telemetry",
}
directory = Path(sys.argv[1])
files = sorted(directory.glob("values*.yaml"))
assert [path.name for path in files] == [
    "values-dev-hub.yaml", "values-preflight.yaml", "values-throwaway.yaml", "values.yaml",
], f"unexpected vCluster values files in {directory}: {[path.name for path in files]}"
for path in files:
    values = yaml.safe_load(path.read_text(encoding="utf-8"))
    for key in values:
        assert key in allowed, f"{path.name}: unsupported vCluster root key {key!r}"
    if path.name == "values-dev-hub.yaml":
        assert "coredns" not in values, f"{path.name}: top-level coredns is unsupported"
print(f"validated v0.32.1 root keys in {len(files)} vCluster YAML files")
PY
}

@test "N2 values-dev-hub changes only by moving coredns under controlPlane" {
  source "${BATS_TEST_DIRNAME}/../python_yaml.bash"
  local python_yaml
  python_yaml="$(k3dm_python_yaml)"
  "${python_yaml}" - "${SCRIPT_DIR}/etc/vcluster/values-dev-hub.yaml" <<'PY'
import sys
import yaml

with open(sys.argv[1], encoding="utf-8") as handle:
    actual = yaml.safe_load(handle)
    actual["controlPlane"].pop("distro", None)
actual["coredns"] = actual["controlPlane"].pop("coredns")
expected = yaml.safe_load("""
controlPlane:
  statefulSet:
    scheduling:
      priorityClassName: k3dm-dev-preemptible
    resources:
      requests:
        cpu: 200m
        memory: 256Mi
      limits:
        cpu: 500m
        memory: 768Mi
    persistence:
      volumeClaim:
        enabled: true
        size: 2Gi
        storageClass: local-path
coredns:
  deployment:
    resources:
      requests:
        cpu: 20m
        memory: 32Mi
      limits:
        cpu: 100m
        memory: 128Mi
sync:
  toHost:
    priorityClasses:
      enabled: false
    configMaps:
      all: false
    pods:
      priorityClassName: k3dm-dev-preemptible
  fromHost:
    priorityClasses:
      enabled: false
networking:
  replicateServices:
    fromHost:
      - from: monitoring/kube-prometheus-stack-prometheus
        to: monitoring/hub-prometheus
""")
assert actual == expected, "values-dev-hub.yaml changed beyond the coredns move"
print("parsed values match the pre-fix configuration after restoring coredns")
PY
}

@test "M5 memory alerts are warnings outside the analyze alert-name matcher" {
  local rules="${SCRIPT_DIR}/etc/argocd/platform-ops/prometheusrule.yaml"
  local route="${SCRIPT_DIR}/etc/argocd/platform-ops/alertmanager-config.yaml"
  local dev_hub_rules
  dev_hub_rules="$(sed -n '/name: dev-hub.alerts/,/name: argocd.alerts/p' "${rules}")"
  grep -F 'alert: HubVmMemoryLow' <<<"${dev_hub_rules}"
  grep -F 'alert: DevHubNearQuota' <<<"${dev_hub_rules}"
  [ "$(grep -c 'severity: warning' <<<"${dev_hub_rules}")" -eq 2 ]
  if grep -En 'HubVmMemoryLow|DevHubNearQuota' "${route}"; then return 1; fi
  grep -F 'memory: 768Mi' "${SCRIPT_DIR}/etc/vcluster/values-dev-hub.yaml"
  grep -F 'memory: 128Mi' "${SCRIPT_DIR}/etc/vcluster/values-dev-hub.yaml"
  grep -A 4 '^redisSecretInit:' "${SCRIPT_DIR}/etc/dev-hub/argocd-values.yaml" | grep -F 'requests: {cpu: 20m, memory: 32Mi}'
  grep -A 4 '^redisSecretInit:' "${SCRIPT_DIR}/etc/dev-hub/argocd-values.yaml" | grep -F 'limits: {cpu: 100m, memory: 128Mi}'
  python3 - "${SCRIPT_DIR}/etc/vcluster/values-dev-hub.yaml" \
    "${SCRIPT_DIR}/etc/dev-hub/argocd-values.yaml" "${SCRIPT_DIR}/etc/dev-hub/grafana-values.yaml" \
    "${SCRIPT_DIR}/etc/dev-hub/resourcequota.yaml" <<'PY'
import re
import sys

files = [open(path, encoding="utf-8").read() for path in sys.argv[1:4]]
totals = {(kind, resource): 0 for kind in ("limits", "requests") for resource in ("cpu", "memory")}

def amount(value, resource):
    match = re.fullmatch(r"([0-9]+)(m|Ki|Mi|Gi)?", value)
    assert match, f"unsupported {resource} quantity: {value}"
    number, unit = int(match.group(1)), match.group(2) or ""
    if resource == "cpu":
        assert unit in ("", "m"), f"invalid CPU unit: {unit}"
        return number if unit == "m" else number * 1000
    factors = {"Ki": 1 / 1024, "Mi": 1, "Gi": 1024, "": 1}
    assert unit in factors, f"invalid memory unit: {unit}"
    return int(number * factors[unit])

for text in files:
    lines = text.splitlines()
    for index, line in enumerate(lines):
        match = re.match(r"^(\s*)(limits|requests):\s*(.*)$", line)
        if not match:
            continue
        kind, indent, initial = match.group(2), len(match.group(1)), match.group(3)
        block = initial
        for following in lines[index + 1:]:
            if following.strip() and len(following) - len(following.lstrip()) <= indent:
                break
            block += "\n" + following
        for resource, value in re.findall(r"\b(cpu|memory):\s*([0-9]+(?:m|Ki|Mi|Gi)?)", block):
            totals[(kind, resource)] += amount(value, resource)

quota_text = open(sys.argv[4], encoding="utf-8").read()
quota = {}
for line in quota_text.splitlines():
    match = re.match(r"^\s*(limits|requests)\.(cpu|memory):\s*\"?([0-9]+(?:m|Ki|Mi|Gi)?)\"?\s*$", line)
    if match:
        quota[(match.group(1), match.group(2))] = amount(match.group(3), match.group(2))
for key, total in totals.items():
    assert key in quota, f"ResourceQuota {key[0]}.{key[1]} is missing"
    assert total <= quota[key], f"container {key[0]} {key[1]} total {total} > quota {quota[key]}"
cpu_limit_total = totals[("limits", "cpu")]
assert cpu_limit_total <= 2700, f"container CPU limits total {cpu_limit_total}m > 2700m"
print("budget totals: " + "; ".join(f"{kind}.{resource}={total}" for (kind, resource), total in totals.items()))
PY
}

@test "HubVmMemoryLow selects only unlabeled hub nodes" {
  local rules rules_file test_file
  source "${BATS_TEST_DIRNAME}/../promtool.bash"
  rules="${BATS_TEST_DIRNAME}/../../etc/argocd/platform-ops/prometheusrule.yaml"
  rules_file="${BATS_TEST_TMPDIR}/hub-memory-alert.rules.yaml"
  test_file="${BATS_TEST_TMPDIR}/hub-memory-alert.test.yaml"
  python3 - "${rules}" "${rules_file}" <<'PY'
import sys, yaml
from pathlib import Path
manifest = yaml.safe_load(Path(sys.argv[1]).read_text())
Path(sys.argv[2]).write_text(yaml.safe_dump({"groups": manifest["spec"]["groups"]}))
PY
  cat >"${test_file}" <<EOF
rule_files:
  - ${rules_file}
evaluation_interval: 1m
tests:
  - interval: 1m
    input_series:
      - series: 'node_memory_MemAvailable_bytes{job="node-exporter",instance="hub-a",cluster=""}'
        values: '2684354560 2684354560 2684354560 2684354560 2684354560 2684354560 2684354560 2684354560 2684354560 2684354560 2684354560'
      - series: 'node_memory_MemAvailable_bytes{job="node-exporter",instance="sandbox",cluster="ubuntu-k3s"}'
        values: '107374182400 107374182400 107374182400 107374182400 107374182400 107374182400 107374182400 107374182400 107374182400 107374182400 107374182400'
    alert_rule_test:
      - eval_time: 10m
        alertname: HubVmMemoryLow
        exp_alerts:
          - exp_labels: {severity: warning, cluster: hub, group: dev-hub}
            exp_annotations:
              summary: "Hub VM available memory is below 3 GiB"
              description: "The hub VM has less than 3 GiB of available memory for 10 minutes."
EOF
  run k3dm_promtool test rules "${test_file}"
  [ "${status}" -eq 0 ]
  cat >"${test_file}" <<EOF
rule_files:
  - ${rules_file}
evaluation_interval: 1m
tests:
  - interval: 1m
    input_series:
      - series: 'node_memory_MemAvailable_bytes{job="node-exporter",instance="hub-a",cluster=""}'
        values: '4294967296 4294967296 4294967296 4294967296 4294967296 4294967296 4294967296 4294967296 4294967296 4294967296 4294967296'
      - series: 'node_memory_MemAvailable_bytes{job="node-exporter",instance="sandbox",cluster="ubuntu-k3s"}'
        values: '1073741824 1073741824 1073741824 1073741824 1073741824 1073741824 1073741824 1073741824 1073741824 1073741824 1073741824'
    alert_rule_test:
      - eval_time: 10m
        alertname: HubVmMemoryLow
        exp_alerts: []
EOF
  run k3dm_promtool test rules "${test_file}"
  [ "${status}" -eq 0 ]
}

@test "dev hub status reports phase and quota with read-only host calls" {
  export VCLUSTER_TEST_BIN="/resolved/vcluster"
  dev_hub_status >"${TEST_ROOT}/status.out"
  grep -F 'vCluster phase: NotFound' "${TEST_ROOT}/status.out"
  grep -F 'Quota limits.memory used/hard: 512Mi / 3Gi' "${TEST_ROOT}/status.out"
  grep -F 'get resourcequota -n dev-hub -o json' "${CALL_LOG}"
  grep -F '/resolved/vcluster list -n dev-hub --output json' "${CALL_LOG}"
  local host_calls="${TEST_ROOT}/host-calls.log"
  CALLS_ROOT="${TEST_ROOT}" python3 -c 'import os, sys; sys.stdout.write(sys.stdin.read().replace(os.environ["CALLS_ROOT"], ""))' <"${CALL_LOG}" >"${host_calls}"
  [ -s "${host_calls}" ]
  if grep -Eq 'apply|create|delete|patch|replace' "${host_calls}"; then return 1; fi
}

@test "N1 dev-hub sync applies dashboards only through the child kubeconfig" {
  setup_sync_repo
  export BRANCH_TEST=release-branch
  dev_hub_up
  SCRIPT_DIR="${SYNC_CLONE}/scripts"
  dev_hub_sync "${BRANCH_TEST}"
  grep -F -- '--kubeconfig '"${HOME}"'/.kube/vclusters/dev-hub.yaml apply -f ' "${CALL_LOG}"
  grep -F 'grafana-dashboards-hub' "${APPLY_LOG}"
  local call kubectl_count=0 helm_count=0
  while IFS= read -r call; do
    case "${call}" in
      'kubectl config current-context') continue ;;
      kubectl\ *|helm\ *)
        if [[ "${call}" != *"--kubeconfig ${DEV_HUB_KUBECONFIG}"* && \
          "${call}" != *"--context ${DEV_HUB_CONTEXT}"* ]]; then
          printf 'unscoped Kubernetes call: %s\n' "${call}" >&2
          return 1
        fi
        [[ "${call}" == kubectl\ * ]] && kubectl_count=$((kubectl_count + 1))
        [[ "${call}" == helm\ * ]] && helm_count=$((helm_count + 1))
        ;;
    esac
  done <"${CALL_LOG}"
  [ "${kubectl_count}" -gt 0 ]
  [ "${helm_count}" -gt 0 ]
  grep -F "targetRevision: '${BRANCH_TEST}'" "${APPLY_LOG}"
}

@test "N2 B values and helm argv contain no credentials" {
  local fixture="${TEST_ROOT}/fixture.yaml"
  printf 'endpoint: VAULT_ADDR\n' >"${fixture}"
  grep -Eq 'VAULT_ADDR' "${fixture}"
  [ -f "${SCRIPT_DIR}/etc/dev-hub/argocd-values.yaml" ]
  [ -f "${SCRIPT_DIR}/etc/dev-hub/grafana-values.yaml" ]
  dev_hub_up
  grep -F 'fixture-greppable-password' "${APPLY_LOG}" >/dev/null
  if grep -F 'fixture-greppable-password' "${CALL_LOG}"; then return 1; fi
  if grep -REin 'VAULT_ADDR|vault token|ExternalSecret|SecretStore|kubeconfig|pushgateway|remote_write' \
    "${SCRIPT_DIR}/etc/dev-hub" "${SCRIPT_DIR}/etc/vcluster/values-dev-hub.yaml"; then return 1; fi
  if grep -E -- '--set.*adminPassword|password=[^ ]+' "${CALL_LOG}"; then return 1; fi
}

@test "dev-hub generates a missing Grafana password through Keychain stdin" {
  export SECURITY_MISSING=1
  run _dev_hub_grafana_password
  [ "${status}" -eq 0 ]
  [ "${output}" = "fixture-generated-password" ]
  grep -F -- '-w fixture-generated-password' "${TEST_ROOT}/security.stdin" >/dev/null
  grep -Fx 'security -i' "${CALL_LOG}"
  if grep -F 'fixture-generated-password' "${CALL_LOG}"; then return 1; fi
}

@test "N4 sync allowlist applies only the dashboards ApplicationSet" {
  setup_sync_repo
  SCRIPT_DIR="${SYNC_CLONE}/scripts"
  dev_hub_sync "release-branch"
  [ "$(grep -c '^kubectl .* apply -f ' "${CALL_LOG}")" -eq 1 ]
  grep -F 'grafana-dashboards-hub' "${APPLY_LOG}"
  if grep -En 'name: (observability|platform-ops|vectordb|demo-rollout)|app-cluster-stage|projects/platform\.yaml|applicationsets/?([[:space:]]|$)' "${APPLY_LOG}" "${CALL_LOG}"; then return 1; fi
}

@test "M2 sync refuses a local branch head that differs from origin without applying" {
  setup_sync_repo
  SCRIPT_DIR="${SYNC_CLONE}/scripts"
  git commit --allow-empty -qm 'local-only head'
  run dev_hub_sync "release-branch"
  [ "${status}" -ne 0 ]
  if grep -q 'kubectl .*apply' "${CALL_LOG}"; then return 1; fi
}

@test "N6 Grafana dashboard sidecar is enabled without host ConfigMap sync" {
  grep -F 'enabled: true' "${SCRIPT_DIR}/etc/dev-hub/grafana-values.yaml"
  awk '/^sidecar:/ { inside=1; next } inside && /^[^ ]/ { exit } inside && /^  resources:/ { found=1 } END { exit !found }' \
    "${SCRIPT_DIR}/etc/dev-hub/grafana-values.yaml"
  if grep -E '^    resources:' "${SCRIPT_DIR}/etc/dev-hub/grafana-values.yaml"; then return 1; fi
  [ -f "${SCRIPT_DIR}/etc/vcluster/values-dev-hub.yaml" ]
  if grep -REn 'all:[[:space:]]*true|mountPath:.*dashboard|configMap:.*dashboard' \
    "${SCRIPT_DIR}/etc/vcluster/values-dev-hub.yaml" "${SCRIPT_DIR}/etc/dev-hub"; then return 1; fi
}

@test "dev-hub sync refuses protected and unpublished branches before apply" {
  setup_sync_repo
  SCRIPT_DIR="${SYNC_CLONE}/scripts"
  git checkout -qb unpublished
  git commit --allow-empty -qm 'unpublished branch'
  for branch in main deploy/hub; do
    run dev_hub_sync "${branch}"
    [ "${status}" -ne 0 ]
    [[ "${output}" == *"refuses protected branch '${branch}'"* ]]
  done
  run dev_hub_sync unpublished
  [ "${status}" -ne 0 ]
  if grep -q 'kubectl .*apply' "${CALL_LOG}"; then return 1; fi
}

@test "dev-hub status reports branch and Grafana access" {
  dev_hub_status >"${TEST_ROOT}/status.out"
  grep -F 'ApplicationSet targetRevision: release-branch' "${TEST_ROOT}/status.out"
  grep -F 'kubectl --kubeconfig '"${HOME}"'/.kube/vclusters/dev-hub.yaml -n monitoring port-forward svc/dev-hub-grafana 13000:80' "${TEST_ROOT}/status.out"
  grep -F 'http://127.0.0.1:13000' "${TEST_ROOT}/status.out"
}

@test "dev-hub sync defaults to current branch and honors BRANCH environment" {
  setup_sync_repo
  SCRIPT_DIR="${SYNC_CLONE}/scripts"
  BRANCH=other-branch dev_hub_sync
  grep -F "targetRevision: 'other-branch'" "${APPLY_LOG}"
  : >"${APPLY_LOG}"
  unset BRANCH
  dev_hub_sync
  grep -F "targetRevision: 'release-branch'" "${APPLY_LOG}"
  [ "$(grep -c '^kubectl .* apply -f ' "${CALL_LOG}")" -eq 2 ]
}

@test "dev-hub sync stops on a failed mktemp without applying" {
  setup_sync_repo
  SCRIPT_DIR="${SYNC_CLONE}/scripts"
  export FAIL_MKTEMP=1
  run dev_hub_sync release-branch
  [ "${status}" -ne 0 ]
  [[ "${output}" == *"could not create the rendered ApplicationSet file"* ]]
  if grep -q 'kubectl .*apply' "${CALL_LOG}"; then return 1; fi
}

@test "dev-hub sync stops when default git head lookup fails or is empty" {
  setup_sync_repo
  SCRIPT_DIR="${SYNC_CLONE}/scripts"
  export GIT_HEAD_FAIL=1
  run dev_hub_sync
  [ "${status}" -ne 0 ]
  [[ "${output}" == *"could not determine the current branch"* ]]
  if grep -q 'kubectl .*apply' "${CALL_LOG}"; then return 1; fi
  unset GIT_HEAD_FAIL
  export EMPTY_GIT_HEAD=1
  run dev_hub_sync
  [ "${status}" -ne 0 ]
  [[ "${output}" == *"current branch lookup returned an empty name"* ]]
  if grep -q 'kubectl .*apply' "${CALL_LOG}"; then return 1; fi
}

@test "dev_hub.sh has no unreachable returns after _err" {
  awk '/_err / { after_err=1; next } after_err && /^[[:space:]]*return [12]([[:space:]]|$)/ { exit 1 } \
    { after_err=0 }' "${SOURCE_SCRIPTS_DIR}/plugins/dev_hub.sh"
}

@test "chart setup xtrace never contains the Grafana password" {
  export SECURITY_MISSING=1
  local trace_file="${TEST_ROOT}/install.trace"
  if ( set -x; _dev_hub_install_charts ) 2>"${trace_file}"; then :; else return 1; fi
  grep -F '+ _dev_hub_install_charts' "${trace_file}"
  if grep -F 'fixture-generated-password' "${trace_file}"; then return 1; fi
  if ( set -x; _dev_hub_grafana_password >/dev/null ) 2>"${TEST_ROOT}/password.trace"; then :; else return 1; fi
  grep -F '+ _dev_hub_grafana_password' "${TEST_ROOT}/password.trace"
  if grep -E 'fixture-(generated|greppable)-password' "${TEST_ROOT}/password.trace"; then return 1; fi
}

@test "existing dev hub reports unreachable service without teardown guidance" {
  export EXIST_NAMESPACE=1 EXIST_VCLUSTER=1 SERVICE_ERROR=unreachable
  printf 'fixture kubeconfig\n' >"${HOME}/.kube/vclusters/dev-hub.yaml"
  run dev_hub_up
  [ "${status}" -ne 0 ]
  [[ "${output}" == *"dev-hub is unreachable while checking Service hub-prometheus"* ]]
  [[ "${output}" != *"make dev-hub-down"* ]]
  [ "$(grep -c 'get service hub-prometheus' "${CALL_LOG}")" -eq 5 ]
  [ "$(grep -c 'get --raw=/readyz' "${CALL_LOG}")" -eq 1 ]
  [ "$(grep -c '^sleep 2$' "${CALL_LOG}")" -eq 4 ]
}

@test "existing dev hub readiness failure gives kubeconfig recovery guidance" {
  export EXIST_NAMESPACE=1 EXIST_VCLUSTER=1 EXIST_PROMETHEUS_SERVICE=1 READY_ALWAYS_FAIL=1
  printf 'fixture kubeconfig\n' >"${HOME}/.kube/vclusters/dev-hub.yaml"
  run dev_hub_up
  [ "${status}" -ne 0 ]
  [[ "${output}" == *"dev-hub is unreachable; if the vCluster was recreated, remove ${DEV_HUB_KUBECONFIG} and rerun make dev-hub-up"* ]]
  [ "$(grep -c 'get --raw=/readyz' "${CALL_LOG}")" -eq 5 ]
  [ "$(grep -c 'get service hub-prometheus' "${CALL_LOG}" || true)" -eq 0 ]
}

@test "new dev hub fails closed when the readiness probe never succeeds" {
  export READY_ALWAYS_FAIL=1
  run dev_hub_up
  [ "${status}" -ne 0 ]
  [[ "${output}" == *"dev-hub is unreachable; if the vCluster was recreated, remove ${DEV_HUB_KUBECONFIG} and rerun make dev-hub-up"* ]]
  [ "$(grep -c 'get --raw=/readyz' "${CALL_LOG}")" -eq 5 ]
  [ "$(grep -c '^sleep 2$' "${CALL_LOG}")" -eq 4 ]
  if grep -E '^(helm) ' "${CALL_LOG}"; then return 1; fi
}

@test "new dev hub installs charts after readiness succeeds on the third probe" {
  export READY_FAIL_COUNT=2
  dev_hub_up
  [ "$(grep -c 'get --raw=/readyz' "${CALL_LOG}")" -eq 5 ]
  [ "$(grep -c '^sleep 2$' "${CALL_LOG}")" -eq 2 ]
  grep -F 'upgrade --install argocd argo/argo-cd' "${CALL_LOG}"
}

@test "existing dev hub exports a missing kubeconfig before checking the service" {
  export EXIST_NAMESPACE=1 EXIST_VCLUSTER=1 EXIST_PROMETHEUS_SERVICE=1
  dev_hub_up
  [ -s "${HOME}/.kube/vclusters/dev-hub.yaml" ]
  grep -F 'vcluster connect dev-hub -n dev-hub --local-port 11444 --print' "${CALL_LOG}"
  grep -F -- "--kubeconfig ${HOME}/.kube/vclusters/dev-hub.yaml --request-timeout=5s -n monitoring get service hub-prometheus" "${CALL_LOG}"
}

@test "existing dev hub retries an unreachable Service check before succeeding" {
  export EXIST_NAMESPACE=1 EXIST_VCLUSTER=1 EXIST_PROMETHEUS_SERVICE=1 SERVICE_FAIL_TWICE=1
  printf 'fixture kubeconfig\n' >"${HOME}/.kube/vclusters/dev-hub.yaml"
  dev_hub_up
  [ "$(grep -c 'get service hub-prometheus' "${CALL_LOG}")" -eq 3 ]
  [ "$(grep -c '^sleep 2$' "${CALL_LOG}")" -eq 2 ]
}

@test "existing dev hub succeeds when Service lookup warns on stderr" {
  export EXIST_NAMESPACE=1 EXIST_VCLUSTER=1 EXIST_PROMETHEUS_SERVICE=1 SERVICE_WARNING=1
  printf 'fixture kubeconfig\n' >"${HOME}/.kube/vclusters/dev-hub.yaml"
  dev_hub_up
  [ "$(grep -c 'get service hub-prometheus' "${CALL_LOG}")" -eq 1 ]
  [ "$(grep -c '^sleep ' "${CALL_LOG}" || true)" -eq 0 ]
  grep -F -- '--request-timeout=5s' "${CALL_LOG}"
}

@test "refresh connection failure names the failed step" {
  export EXIST_NAMESPACE=1 EXIST_VCLUSTER=1
  printf 'fixture kubeconfig\n' >"${HOME}/.kube/vclusters/dev-hub.yaml"
  _vcluster_refresh_connection() { exit 1; }
  run dev_hub_up
  [ "${status}" -ne 0 ]
  [[ "${output}" == *"connection refresh failed"* ]]
}

@test "dev-hub chart installs retain pins, wait flags, and AppProject apply" {
  local argocd_version
  argocd_version="$(sed -n 's/^export ARGOCD_HELM_CHART_VERSION="\([^"]*\)".*/\1/p' \
    "${SOURCE_SCRIPTS_DIR}/etc/argocd/vars.sh")"
  dev_hub_up
  grep -F 'upgrade --install argocd argo/argo-cd' "${CALL_LOG}" | grep -F -- "--version ${argocd_version} " | grep -F -- '--wait'
  grep -F 'global.image.tag=v3.5.13' "${CALL_LOG}"
  grep -E '^kubectl --kubeconfig .* apply -f .*/argocd-project\.yaml$' "${CALL_LOG}"
  local grafana_call
  grafana_call="$(grep -F 'upgrade --install dev-hub-grafana ' "${CALL_LOG}")"
  [[ " ${grafana_call} " == *' --version 8.8.2 '* ]]
  [[ " ${grafana_call} " == *' --wait '* ]]
  [[ " ${grafana_call} " == *' --rollback-on-failure '* ]]
  [[ " ${grafana_call} " == *' --timeout 10m '* ]]
}

@test "dev-hub Argo CD default chart version comes from vars.sh" {
  local fixture_dir="${TEST_ROOT}/version-fixture" actual
  mkdir -p "${fixture_dir}/plugins" "${fixture_dir}/etc/argocd"
  cp "${SOURCE_SCRIPTS_DIR}/plugins/dev_hub.sh" "${fixture_dir}/plugins/dev_hub.sh"
  printf 'export ARGOCD_HELM_CHART_VERSION="10.10.6-fixture"\n' >"${fixture_dir}/etc/argocd/vars.sh"
  actual="$(bash -c 'SCRIPT_DIR="$1"; HOME="$2"; unset ARGOCD_HELM_CHART_VERSION; source "$SCRIPT_DIR/plugins/dev_hub.sh"; printf "%s" "$DEV_HUB_ARGOCD_VERSION"' \
    _ "${fixture_dir}" "${HOME}")"
  [ "${actual}" = "10.10.6-fixture" ]
}

@test "an empty Argo CD image tag gives no flag in the dev hub" {
  export DEV_HUB_ARGOCD_IMAGE_TAG=
  dev_hub_up
  local argocd_install
  argocd_install="$(grep -F 'upgrade --install argocd argo/argo-cd' "${CALL_LOG}")"
  [ -n "${argocd_install}" ]
  [[ " ${argocd_install} " != *' global.image.tag='* ]]
}

@test "Keychain password read-back mismatch stops Grafana password setup" {
  export SECURITY_MISSING=1 SECURITY_MISMATCH=1
  run _dev_hub_grafana_password
  [ "${status}" -ne 0 ]
  [[ "${output}" == *"read-back did not match"* ]]
  grep -E '^soft=1 security find-generic-password -w -s k3dm-dev-hub-grafana-admin -a k3dm$' "${WRAPPER_LOG}"
}

@test "Grafana secret quotes YAML-significant password characters" {
  export PASSWORD_FIXTURE='grafana: # operator value'
  dev_hub_up
  grep -F "admin-password: 'grafana: # operator value'" "${APPLY_LOG}"
}

@test "resource Deployment values use Recreate to avoid quota surges" {
  local values="${SCRIPT_DIR}/etc/dev-hub/argocd-values.yaml"
  # These chart templates render deploymentStrategy: templates/argocd-applicationset/deployment.yaml,
  # templates/argocd-repo-server/deployment.yaml, and templates/argocd-server/deployment.yaml.
  for component in applicationSet repoServer server; do
    awk -v key="${component}:" '$0 ~ "^" key { found=1; next } found && /^[^[:space:]]/ { exit } found && /deploymentStrategy: \{type: Recreate\}/ { ok=1; exit } END { exit !ok }' "${values}"
  done
  for component in controller redis; do
    if awk -v key="${component}:" '$0 ~ "^" key { found=1; next } found && /^[^[:space:]]/ { exit } found && /deploymentStrategy:/ { bad=1; exit } END { exit !bad }' "${values}"; then return 1; fi
  done
  grep -F 'deploymentStrategy: {type: Recreate}' "${SCRIPT_DIR}/etc/dev-hub/grafana-values.yaml"
}

@test "M3 Grafana has one hub Prometheus datasource and vCluster replicates its Service" {
  [ "$(grep -c 'uid: prometheus' "${SCRIPT_DIR}/etc/dev-hub/grafana-values.yaml")" -eq 1 ]
  grep -F 'url: http://hub-prometheus.monitoring.svc:9090' "${SCRIPT_DIR}/etc/dev-hub/grafana-values.yaml"
  grep -F 'from: monitoring/kube-prometheus-stack-prometheus' "${SCRIPT_DIR}/etc/vcluster/values-dev-hub.yaml"
  grep -F 'to: monitoring/hub-prometheus' "${SCRIPT_DIR}/etc/vcluster/values-dev-hub.yaml"
  grep -F 'policy.default: role:readonly' "${SCRIPT_DIR}/etc/dev-hub/argocd-values.yaml"
  grep -Fx '    - https://github.com/wilddog64/k3d-manager' "${SCRIPT_DIR}/etc/dev-hub/argocd-project.yaml"
  grep -Fx '    - https://github.com/wilddog64/k3d-manager.git' "${SCRIPT_DIR}/etc/dev-hub/argocd-project.yaml"
  [ "$(grep -c '^      namespace:' "${SCRIPT_DIR}/etc/dev-hub/argocd-project.yaml")" -eq 1 ]
  grep -F 'namespace: monitoring' "${SCRIPT_DIR}/etc/dev-hub/argocd-project.yaml"
}
