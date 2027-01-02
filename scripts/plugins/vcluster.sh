#!/usr/bin/env bash
set -euo pipefail

VCLUSTER_NAMESPACE="${VCLUSTER_NAMESPACE:-vclusters}"
VCLUSTER_VERSION="${VCLUSTER_VERSION:-0.32.1}"
VCLUSTER_KUBECONFIG_DIR="${VCLUSTER_KUBECONFIG_DIR:-${HOME}/.kube/vclusters}"
VCLUSTER_VALUES_FILE="${VCLUSTER_VALUES_FILE:-}"
VCLUSTER_LOCAL_PORT="${VCLUSTER_LOCAL_PORT:-11443}"
VCLUSTER_SKIP_VERSION_CHECK="${VCLUSTER_SKIP_VERSION_CHECK:-true}"
_VCLUSTER_BIN=""
_VCLUSTER_HOST_CONTEXT=""
export VCLUSTER_NAMESPACE
export VCLUSTER_VERSION
export VCLUSTER_KUBECONFIG_DIR
export VCLUSTER_VALUES_FILE
export VCLUSTER_LOCAL_PORT
export VCLUSTER_SKIP_VERSION_CHECK

function vcluster_up() {
  local host_kubeconfig="${VCLUSTER_KUBECONFIG_DIR}/throwaway-vc-host.yaml"
  local vcluster_kubeconfig="${VCLUSTER_KUBECONFIG_DIR}/throwaway-vc.yaml"
  local cluster_list="" nodes="" vclusters="" pods="" current_context="" vcluster_bin=""
  local cluster_exists=0 rc=0 had_errexit=0

  cluster_list="$(_run_command --no-exit --quiet -- k3d cluster list 2>/dev/null)" || {
    _err "Unable to check k3d clusters; cannot verify throwaway-vc health"
  }
  if printf '%s\n' "$cluster_list" | awk 'NR > 1 && $1 == "throwaway-vc" { found=1 } END { exit !found }'; then
    cluster_exists=1
  fi
  if (( cluster_exists )); then
    if [[ -f "$host_kubeconfig" && -f "$vcluster_kubeconfig" ]]; then
      vcluster_bin="$(foundation_ensure_vcluster_cli "$VCLUSTER_VERSION")" || _err "Unable to find the vCluster CLI; cannot verify throwaway-vc health"
      nodes="$(KUBECONFIG="$host_kubeconfig" _run_command --no-exit --quiet -- kubectl get nodes 2>/dev/null)" || nodes=""
      vclusters="$(KUBECONFIG="$host_kubeconfig" _run_command --no-exit --quiet -- "$vcluster_bin" list -n vclusters 2>/dev/null)" || vclusters=""
      pods="$(KUBECONFIG="$host_kubeconfig" _run_command --no-exit --quiet -- kubectl -n vclusters get pods -l app=vcluster,release=throwaway-vc --no-headers 2>/dev/null)" || pods=""
      current_context="$(KUBECONFIG="$host_kubeconfig" _run_command --no-exit --quiet -- kubectl config current-context 2>/dev/null)" || current_context=""
      if [[ "$current_context" == "k3d-throwaway-vc" ]] && printf '%s\n' "$nodes" | awk 'NR > 1 { count++; if ($2 != "Ready") bad=1 } END { exit !(count > 0 && !bad) }' && printf '%s\n' "$vclusters" | awk '$1 == "throwaway-vc" { found=1 } END { exit !found }' && printf '%s\n' "$pods" | awk '$2 == "1/1" && $3 == "Running" { found=1 } END { exit !found }'; then
        printf 'Host kubeconfig: %s\nVCluster kubeconfig: %s\n' "$host_kubeconfig" "$vcluster_kubeconfig"
        return 0
      fi
    fi
    _err "throwaway-vc exists but is not healthy; run make vcluster-down first"
  fi

  _ensure_port_available 11445 || _err "Port 11445 is in use; refusing to create throwaway-vc"
  _run_command -- k3d cluster create throwaway-vc --no-lb --wait \
    --kubeconfig-update-default=false --kubeconfig-switch-context=false
  _run_command -- mkdir -p "$VCLUSTER_KUBECONFIG_DIR"
  local host_config
  host_config="$(_run_command -- k3d kubeconfig get throwaway-vc)"
  _write_sensitive_file "$host_kubeconfig" "$host_config"

  current_context="$(KUBECONFIG="$host_kubeconfig" _run_command --no-exit --quiet -- kubectl config current-context 2>/dev/null || true)"
  if [[ "$current_context" != "k3d-throwaway-vc" ]]; then
    _err "Host kubeconfig context is not k3d-throwaway-vc; run make vcluster-down to clean up"
  fi

  [[ $- != *e* ]] || had_errexit=1
  set +e
  (
    set -e
    export KUBECONFIG="$host_kubeconfig"
    export VCLUSTER_HOST_CONTEXT=k3d-throwaway-vc
    export VCLUSTER_NAMESPACE=vclusters
    export VCLUSTER_VALUES_FILE="${SCRIPT_DIR}/etc/vcluster/values-throwaway.yaml"
    export VCLUSTER_LOCAL_PORT=11445
    vcluster_create throwaway-vc
  )
  rc=$?
  (( had_errexit == 0 )) || set -e
  if (( rc != 0 )); then
    _err "vcluster_create failed; run make vcluster-down to clean up"
  fi
  printf 'Host kubeconfig: %s\nVCluster kubeconfig: %s\n' "$host_kubeconfig" "$vcluster_kubeconfig"
  printf 'Use: kubectl --kubeconfig %s\n' "$vcluster_kubeconfig"
}

function vcluster_down() {
  local host_kubeconfig="${VCLUSTER_KUBECONFIG_DIR}/throwaway-vc-host.yaml"
  local vcluster_kubeconfig="${VCLUSTER_KUBECONFIG_DIR}/throwaway-vc.yaml"
  local cluster_list="" cluster_exists=0 delete_failed=0
  _vcluster_remove_proxy throwaway-vc || true
  cluster_list="$(_run_command --no-exit --quiet -- k3d cluster list 2>/dev/null)" || {
    _err "Unable to check k3d clusters during teardown"
  }
  if printf '%s\n' "$cluster_list" | awk 'NR > 1 && $1 == "throwaway-vc" { found=1 } END { exit !found }'; then
    _run_command --no-exit -- k3d cluster delete throwaway-vc || delete_failed=1
  fi
  _run_command -- rm -f -- "$host_kubeconfig" "$vcluster_kubeconfig" || _err "Unable to remove throwaway-vc kubeconfig files"
  cluster_list="$(_run_command --no-exit --quiet -- k3d cluster list 2>/dev/null)" || _err "Unable to verify k3d cluster cleanup"
  if printf '%s\n' "$cluster_list" | awk 'NR > 1 && $1 == "throwaway-vc" { found=1 } END { exit !found }'; then
    _err "throwaway-vc cluster remains after teardown"
  fi
  [[ ! -e "$host_kubeconfig" && ! -e "$vcluster_kubeconfig" ]] || _err "throwaway-vc kubeconfig files remain after teardown"
  (( delete_failed == 0 )) || _err "k3d cluster delete throwaway-vc failed"
}

function _vcluster_load_argocd_plugin() {
  if declare -f _argocd_hub_kubectl_cmd >/dev/null 2>&1; then
    return 0
  fi

  local argocd_plugin="${SCRIPT_DIR}/plugins/argocd.sh"
  if [[ ! -r "${argocd_plugin}" ]]; then
    _err "ArgoCD plugin not found: ${argocd_plugin}"
  fi

  # shellcheck source=/dev/null
  source "${argocd_plugin}"
}

function vcluster_create() {
  local name="${1:-}"
  if [[ -z "$name" ]]; then
    _err "Usage: vcluster_create <name>"
  fi

  _vcluster_check_prerequisites
  local values_file
  values_file="$(_vcluster_values_file)"
  local target_kubeconfig
  target_kubeconfig="$(_vcluster_kubeconfig_path "$name")"

  if [[ "${DRY_RUN:-0}" == "1" ]]; then
    printf 'DRY_RUN: vcluster create %s in namespace %s on host context %s (chart %s)\n' "$name" "$VCLUSTER_NAMESPACE" "$(_vcluster_host_context)" "$VCLUSTER_VERSION"
    printf 'DRY_RUN: kubeconfig will be written to %s\n' "$target_kubeconfig"
    return 0
  fi

  _vcluster_reconcile_namespace "$name"
  _vcluster_cli create "$name" -n "$VCLUSTER_NAMESPACE" \
    --chart-version "$VCLUSTER_VERSION" --connect=false -f "$values_file"
  _vcluster_wait_ready "$name"
  _vcluster_export_kubeconfig "$name"
  _info "vCluster '$name' created; run ./scripts/k3d-manager vcluster_use $name to switch context"
}

# vcluster create refuses a second virtual cluster in a namespace that already holds one,
# and VCLUSTER_NAMESPACE is shared by every run on a runner. One orphan therefore wedges
# every later run permanently, and each blocked run fails too early to clean up after
# itself. Clearing it here recovers from leaks no EXIT trap can catch, such as a SIGKILLed
# run. The _warn is deliberate: an orphan is always a bug, so a silent sweep would mask a
# teardown regression instead of surfacing it.
function _vcluster_reconcile_namespace() {
  local keep="${1:-}"
  local host_context=""
  host_context="$(_vcluster_host_context)" || return 1
  local list_output="" cluster_name=""
  list_output="$(_vcluster_cli --no-exit --quiet list -n "$VCLUSTER_NAMESPACE" --output json 2>/dev/null || true)"

  while IFS= read -r cluster_name; do
    [[ -z "$cluster_name" || "$cluster_name" == "$keep" ]] && continue
    _warn "vCluster '${cluster_name}' is an orphan in namespace '${VCLUSTER_NAMESPACE}' (its run never tore down); deleting it before creating '${keep}'"
    if ! _vcluster_cli --no-exit delete "$cluster_name" -n "$VCLUSTER_NAMESPACE" --wait; then
      _warn "vcluster delete '${cluster_name}' failed; falling back to helm uninstall"
      _vcluster_host_helm --no-exit -n "$VCLUSTER_NAMESPACE" uninstall "$cluster_name" --wait || true
    fi
  done < <(jq -r '.[]?.Name // empty' 2>/dev/null <<< "$list_output" || true)

  return 0
}

function vcluster_destroy() {
  local name="${1:-}"
  if [[ -z "$name" ]]; then
    _err "Usage: vcluster_destroy <name>"
  fi

  _vcluster_check_prerequisites
  local kubeconfig_path
  kubeconfig_path="$(_vcluster_kubeconfig_path "$name")"

  if [[ "${DRY_RUN:-0}" == "1" ]]; then
    printf 'DRY_RUN: vcluster delete %s in namespace %s on host context %s\n' "$name" "$VCLUSTER_NAMESPACE" "$(_vcluster_host_context)"
    printf 'DRY_RUN: kubeconfig %s would be removed\n' "$kubeconfig_path"
    printf 'DRY_RUN: deregister %s from hub ArgoCD (cluster-%s + %s-preflight-* appsets/apps)\n' "$name" "$name" "$name"
    return 0
  fi

  # After the dry-run return: the existence check queries the host, and a dry run must
  # execute nothing and must not depend on the vCluster being there to print its plan.
  _vcluster_ensure_exists "$name" || return 1

  _vcluster_deregister_from_hub "$name"
  if ! _vcluster_cli --no-exit delete "$name" -n "$VCLUSTER_NAMESPACE" --wait; then
    _warn "vcluster delete '$name' failed (child API may be unreachable); falling back to helm uninstall"
    _vcluster_host_helm --no-exit -n "$VCLUSTER_NAMESPACE" uninstall "$name" --wait || true
  fi
  _vcluster_remove_proxy "$name"
  if [[ -f "$kubeconfig_path" ]]; then
    _run_command -- rm -f "$kubeconfig_path"
  fi
  _info "Deleted vCluster '$name'"
}

function _vcluster_deregister_from_hub() {
  local name="${1:-}"
  [[ -z "${name}" ]] && return 0

  _vcluster_load_argocd_plugin || return 1

  local ns="${ARGOCD_NAMESPACE:-cicd}"
  local -a hub_kubectl=()
  read -r -a hub_kubectl <<< "$(_argocd_hub_kubectl_cmd)"

  "${hub_kubectl[@]}" -n "${ns}" delete applicationset \
    -l "k3d-manager/preflight-cluster=${name}" --ignore-not-found >/dev/null 2>&1 || true

  local resource=""
  while IFS= read -r resource; do
    [[ -z "${resource}" ]] && continue
    "${hub_kubectl[@]}" -n "${ns}" delete "${resource}" --ignore-not-found >/dev/null 2>&1 || true
  done < <("${hub_kubectl[@]}" -n "${ns}" get applicationset -o name 2>/dev/null | grep "/${name}-preflight-" || true)

  while IFS= read -r resource; do
    [[ -z "${resource}" ]] && continue
    "${hub_kubectl[@]}" -n "${ns}" patch "${resource}" --type=merge \
      -p '{"metadata":{"finalizers":null}}' >/dev/null 2>&1 || true
    "${hub_kubectl[@]}" -n "${ns}" delete "${resource}" --ignore-not-found >/dev/null 2>&1 || true
  done < <("${hub_kubectl[@]}" -n "${ns}" get application -o name 2>/dev/null | grep "/${name}-preflight-" || true)

  "${hub_kubectl[@]}" -n "${ns}" delete secret "cluster-${name}" --ignore-not-found >/dev/null 2>&1 || true
  _info "Deregistered '${name}' from hub ArgoCD (${ns})"
}

function vcluster_use() {
  local name="${1:-}"
  if [[ -z "$name" ]]; then
    _err "Usage: vcluster_use <name>"
  fi

  _vcluster_check_prerequisites

  local kubeconfig
  kubeconfig="$(_vcluster_kubeconfig_path "$name")"
  if [[ ! -f "$kubeconfig" ]]; then
    _err "kubeconfig for vCluster '$name' not found at $kubeconfig"
  fi

  local base_config
  if [[ -n "${KUBECONFIG:-}" ]]; then
    IFS=':' read -r base_config _ <<< "${KUBECONFIG}"
  else
    base_config="${HOME}/.kube/config"
  fi
  if [[ -z "$base_config" ]]; then
    base_config="${HOME}/.kube/config"
  fi

  local base_dir=""
  if [[ "$base_config" == */* ]]; then
    base_dir="${base_config%/*}"
  else
    base_dir="."
  fi
  if [[ -z "$base_dir" ]]; then
    base_dir="/"
  fi
  _run_command -- mkdir -p "$base_dir"

  local merge_chain="${KUBECONFIG:-$base_config}"
  local merged=""
  merged="$(
    _run_command -- env KUBECONFIG="${kubeconfig}:${merge_chain}" kubectl config view --flatten
  )"
  _write_sensitive_file "$base_config" "$merged"
  export KUBECONFIG="$base_config"

  local context
  context="$(_vcluster_context_from_file "$kubeconfig")"
  if [[ -n "$context" ]]; then
    _run_command -- kubectl config use-context "$context"
    _info "Active context: $context"
  else
    _warn "Unable to detect vCluster context from $kubeconfig"
  fi
}

function vcluster_list() {
  _vcluster_check_prerequisites
  _vcluster_cli list -n "$VCLUSTER_NAMESPACE"
}

function _vcluster_check_prerequisites() {
  _VCLUSTER_HOST_CONTEXT=""
  if ! _VCLUSTER_BIN="$(foundation_ensure_vcluster_cli "$VCLUSTER_VERSION")" || [[ -z "${_VCLUSTER_BIN}" ]]; then
    _err "Unable to resolve the vCluster CLI through foundation_ensure_vcluster_cli for version ${VCLUSTER_VERSION}"
  fi
  local host_context="${VCLUSTER_HOST_CONTEXT:-$(_kubectl config current-context 2>/dev/null || true)}"
  if [[ -z "${host_context}" ]]; then
    _err "Host cluster context not available; set VCLUSTER_HOST_CONTEXT or configure a current kubectl context"
  fi
  if ! _kubectl --no-exit --quiet -- --context "${host_context}" get nodes >/dev/null 2>&1; then
    _err "Host cluster context not available: ${host_context}"
  fi
  _VCLUSTER_HOST_CONTEXT="$host_context"
}

function _vcluster_host_context() {
  local host_context="${VCLUSTER_HOST_CONTEXT:-${_VCLUSTER_HOST_CONTEXT:-}}"
  if [[ -z "$host_context" ]]; then
    host_context="$(_kubectl config current-context 2>/dev/null || true)"
  fi
  if [[ -z "$host_context" ]]; then
    _err "Host cluster context not available; set VCLUSTER_HOST_CONTEXT or configure a current kubectl context"
  fi
  printf '%s\n' "$host_context"
}

function _vcluster_cli() {
  local -a pre=()
  while [[ $# -gt 0 ]]; do
    case "$1" in
      --quiet|--prefer-sudo|--require-sudo|--no-exit) pre+=("$1"); shift ;;
      --) shift; break ;;
      *) break ;;
    esac
  done
  local host_context=""
  host_context="$(_vcluster_host_context)" || return 1
  _run_command ${pre[@]+"${pre[@]}"} -- "$_VCLUSTER_BIN" "$@" --context "$host_context"
}

function _vcluster_host_kubectl() {
  local -a pre=()
  while [[ $# -gt 0 ]]; do
    case "$1" in
      --quiet|--prefer-sudo|--require-sudo|--no-exit) pre+=("$1"); shift ;;
      --) shift; break ;;
      *) break ;;
    esac
  done
  local host_context=""
  host_context="$(_vcluster_host_context)" || return 1
  _kubectl ${pre[@]+"${pre[@]}"} -- --context "$host_context" "$@"
}

function _vcluster_host_helm() {
  local -a pre=()
  while [[ $# -gt 0 ]]; do
    case "$1" in
      --quiet|--prefer-sudo|--require-sudo|--no-exit) pre+=("$1"); shift ;;
      --) shift; break ;;
      *) break ;;
    esac
  done
  local host_context=""
  host_context="$(_vcluster_host_context)" || return 1
  _run_command ${pre[@]+"${pre[@]}"} -- helm "$@" --kube-context "$host_context"
}

function _vcluster_wait_ready() {
  local name="${1:-}"
  if [[ -z "$name" ]]; then
    _err "vCluster name required"
  fi
  local selector="app=vcluster,release=${name}"
  local timeout=60
  local interval=2
  local elapsed=0
  until _vcluster_host_kubectl --no-exit --quiet -- -n "$VCLUSTER_NAMESPACE" \
    get pod -l "$selector" --no-headers 2>/dev/null | grep . >/dev/null; do
    sleep "$interval"
    elapsed=$((elapsed + interval))
    if (( elapsed >= timeout )); then
      _err "vCluster pod for '${name}' never appeared (selector: ${selector})"
    fi
  done
  _vcluster_host_kubectl -n "$VCLUSTER_NAMESPACE" wait --for=condition=Ready --timeout=300s pod -l "$selector"
}

function _vcluster_export_kubeconfig() {
  local name="${1:-}"
  if [[ -z "$name" ]]; then
    _err "vCluster name required"
  fi
  local host_context=""
  host_context="$(_vcluster_host_context)" || return 1
  _run_command -- mkdir -p "$VCLUSTER_KUBECONFIG_DIR"
  local kubeconfig
  kubeconfig="$(_vcluster_kubeconfig_path "$name")"
  local config
  config="$(_vcluster_cli connect "$name" -n "$VCLUSTER_NAMESPACE" \
    --local-port "$VCLUSTER_LOCAL_PORT" --print)"
  _write_sensitive_file "$kubeconfig" "$config"
  _info "Kubeconfig written to $kubeconfig"
}

function _vcluster_remove_proxy() {
  local name="${1:-}"
  if [[ -z "$name" ]]; then
    _err "vCluster name required"
  fi
  local proxy
  proxy="$(_run_command --quiet -- docker ps -a \
    --filter "name=vcluster_${name}_" --filter "name=background_proxy" \
    --format '{{.Names}}' | head -1)"
  if [[ -n "$proxy" ]]; then
    _run_command --quiet -- docker rm -f "$proxy" >/dev/null 2>&1 || true
  fi
}

function _vcluster_refresh_connection() {
  local name="${1:-}"
  if [[ -z "$name" ]]; then
    _err "vCluster name required"
  fi
  local host_context=""
  host_context="$(_vcluster_host_context)" || return 1
  _vcluster_remove_proxy "$name"
  _vcluster_cli --quiet connect "$name" -n "$VCLUSTER_NAMESPACE" \
    --local-port "$VCLUSTER_LOCAL_PORT" --print >/dev/null 2>&1 || true
}

function _vcluster_values_file() {
  local file="${VCLUSTER_VALUES_FILE:-${SCRIPT_DIR}/etc/vcluster/values.yaml}"
  if [[ ! -f "$file" ]]; then
    _err "vCluster values file not found at $file"
  fi
  printf '%s\n' "$file"
}

function _vcluster_kubeconfig_path() {
  local name="${1:-}"
  if [[ -z "$name" ]]; then
    _err "vCluster name required"
  fi
  if [[ ! "$name" =~ ^[a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?$ ]]; then
    _err "vCluster name must be a valid DNS label (lowercase alphanumeric and hyphens, no leading/trailing hyphen): $name"
  fi
  printf '%s/%s.yaml\n' "$VCLUSTER_KUBECONFIG_DIR" "$name"
}

function _vcluster_ensure_exists() {
  local name="${1:-}"
  if [[ -z "$name" ]]; then
    _err "vCluster name required"
  fi
  # A kubeconfig file is not a virtual cluster. Teardowns that never ran leave stale
  # kubeconfigs behind, so accepting one as proof made this predicate report a vCluster
  # that no longer exists. vcluster list is the only source of truth.
  #
  # Absence returns non-zero instead of _err, because _err is exit 1 and the caller
  # chain cannot catch that: _e2e_teardown guards vcluster_destroy with `|| _warn`, and
  # the exit skipped the proxy, kubeconfig and log cleanup that follows it.
  local list_output=""
  if ! list_output="$(_vcluster_cli --no-exit --quiet list -n "$VCLUSTER_NAMESPACE")"; then
    _warn "vCluster '$name' not found in namespace '$VCLUSTER_NAMESPACE'"
    return 1
  fi
  local found=0 line cluster_name
  while IFS= read -r line; do
    [[ "$line" == NAME* ]] && continue
    read -r cluster_name _ <<< "$line"
    if [[ "$cluster_name" == "$name" ]]; then
      found=1
      break
    fi
  done <<< "$list_output"
  if [[ $found -eq 0 ]]; then
    _warn "vCluster '$name' not found in namespace '$VCLUSTER_NAMESPACE'"
    return 1
  fi
}

function _vcluster_context_from_file() {
  local file="${1:-}"
  if [[ -z "$file" || ! -f "$file" ]]; then
    return 1
  fi
  local line context=""
  while IFS= read -r line; do
    case "$line" in
      current-context:*)
        context="${line#current-context:}"
        while [[ "${context:0:1}" == ' ' || "${context:0:1}" == $'\t' ]]; do
          context="${context:1}"
        done
        break
        ;;
    esac
  done < "$file"
  printf '%s' "$context"
}
