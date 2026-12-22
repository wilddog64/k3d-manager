#!/usr/bin/env bats
# scripts/tests/lib/provider_contract.bats
# Contract tests: every cluster provider must implement the full interface.

# shellcheck disable=SC1091

# Setup providers directory path
setup() {
  REPO_ROOT="$(cd "$(dirname "$BATS_TEST_FILENAME")/../../.." && pwd)"
  PROVIDERS_DIR="$(cd "$(dirname "$BATS_TEST_FILENAME")/../../lib/providers" && pwd)"
  SCRIPT_DIR="$(cd "$(dirname "$BATS_TEST_FILENAME")/../../.." && pwd)/scripts"
  _info() { :; }
  _warn() { :; }
  source "${REPO_ROOT}/scripts/lib/provider.sh"
  export SCRIPT_DIR
}

# --- K3D Provider Contract ---

@test "_acg_normalize_provider normalizes short aliases" {
  [[ "$(_acg_normalize_provider aws)" == "k3s-aws" ]]
  [[ "$(_acg_normalize_provider az)" == "k3s-az" ]]
  [[ "$(_acg_normalize_provider azure)" == "k3s-az" ]]
  [[ "$(_acg_normalize_provider gcp)" == "k3s-gcp" ]]
  [[ "$(_acg_normalize_provider oci)" == "k3s-oci" ]]
  [[ "$(_acg_normalize_provider foo)" == "foo" ]]
}

@test "_acg_provider_context maps providers to app contexts" {
  [[ "$(_acg_provider_context k3s-aws)" == "ubuntu-k3s" ]]
  [[ "$(_acg_provider_context k3s-az)" == "ubuntu-azure" ]]
  [[ "$(_acg_provider_context k3s-gcp)" == "ubuntu-gcp" ]]
  [[ "$(_acg_provider_context k3s-hostinger)" == "ubuntu-hostinger" ]]
  [[ "$(_acg_provider_context k3s-oci)" == "k3s-oci" ]]
  [[ "$(_acg_provider_context oci)" == "k3s-oci" ]]
  [[ "$(_acg_provider_context foo)" == "ubuntu-k3s" ]]
}

@test "_acg_resolve_provider prefers Hostinger when both providers are reachable" {
  _ACG_ACTIVE_PROVIDER_FILE="${BATS_TEST_TMPDIR}/active-provider"
  rm -f "${_ACG_ACTIVE_PROVIDER_FILE}"

  kubectl() {
    case "$*" in
      --context\ ubuntu-hostinger\ --request-timeout=5s\ get\ --raw=/readyz*) return 0 ;;
      --context\ ubuntu-k3s\ --request-timeout=5s\ get\ --raw=/readyz*) return 0 ;;
      --context\ ubuntu-azure\ --request-timeout=5s\ get\ --raw=/readyz*) return 1 ;;
      --context\ ubuntu-gcp\ --request-timeout=5s\ get\ --raw=/readyz*) return 1 ;;
      *) return 1 ;;
    esac
  }

  [[ "$(_acg_resolve_provider)" == "k3s-hostinger" ]]
}

@test "_acg_resolve_provider ignores a stale active-provider file" {
  _ACG_ACTIVE_PROVIDER_FILE="${BATS_TEST_TMPDIR}/active-provider"
  printf '%s\n' "k3s-hostinger" > "${_ACG_ACTIVE_PROVIDER_FILE}"

  kubectl() {
    case "$*" in
      --context\ ubuntu-hostinger\ --request-timeout=5s\ get\ --raw=/readyz*) return 1 ;;
      --context\ ubuntu-k3s\ --request-timeout=5s\ get\ --raw=/readyz*) return 0 ;;
      --context\ ubuntu-azure\ --request-timeout=5s\ get\ --raw=/readyz*) return 1 ;;
      --context\ ubuntu-gcp\ --request-timeout=5s\ get\ --raw=/readyz*) return 1 ;;
      *) return 1 ;;
    esac
  }

  [[ "$(_acg_resolve_provider)" == "k3s-aws" ]]
}

@test "_acg_resolve_provider prefers live Hostinger over a stale ACG active-provider file" {
  _ACG_ACTIVE_PROVIDER_FILE="${BATS_TEST_TMPDIR}/active-provider"
  printf '%s\n' "k3s-aws" > "${_ACG_ACTIVE_PROVIDER_FILE}"

  kubectl() {
    case "$*" in
      --context\ ubuntu-hostinger\ --request-timeout=5s\ get\ --raw=/readyz*) return 0 ;;
      --context\ ubuntu-k3s\ --request-timeout=5s\ get\ --raw=/readyz*) return 0 ;;
      --context\ ubuntu-azure\ --request-timeout=5s\ get\ --raw=/readyz*) return 1 ;;
      --context\ ubuntu-gcp\ --request-timeout=5s\ get\ --raw=/readyz*) return 1 ;;
      *) return 1 ;;
    esac
  }

  [[ "$(_acg_resolve_provider)" == "k3s-hostinger" ]]
}

@test "_acg_resolve_provider honors a live Hostinger active-provider file" {
  _ACG_ACTIVE_PROVIDER_FILE="${BATS_TEST_TMPDIR}/active-provider"
  printf '%s\n' "k3s-hostinger" > "${_ACG_ACTIVE_PROVIDER_FILE}"

  kubectl() {
    case "$*" in
      --context\ ubuntu-hostinger\ --request-timeout=5s\ get\ --raw=/readyz*) return 0 ;;
      --context\ ubuntu-k3s\ --request-timeout=5s\ get\ --raw=/readyz*) return 0 ;;
      --context\ ubuntu-azure\ --request-timeout=5s\ get\ --raw=/readyz*) return 1 ;;
      --context\ ubuntu-gcp\ --request-timeout=5s\ get\ --raw=/readyz*) return 1 ;;
      *) return 1 ;;
    esac
  }

  [[ "$(_acg_resolve_provider)" == "k3s-hostinger" ]]
}

@test "_acg_context_reachable is true when the context answers /readyz" {
  kubectl() {
    case "$*" in
      --context\ ubuntu-hostinger\ --request-timeout=5s\ get\ --raw=/readyz*) return 0 ;;
      *) return 1 ;;
    esac
  }

  run _acg_context_reachable ubuntu-hostinger
  [ "$status" -eq 0 ]
}

@test "_acg_context_reachable is false for an unreachable context" {
  kubectl() {
    return 1
  }

  run _acg_context_reachable ubuntu-k3s
  [ "$status" -eq 1 ]
}

@test "_acg_context_reachable is false for an empty context" {
  run _acg_context_reachable ""
  [ "$status" -eq 1 ]
}

@test "_acg_resolve_provider falls back to k3s-hostinger when nothing is reachable and no file exists" {
  _ACG_ACTIVE_PROVIDER_FILE="${BATS_TEST_TMPDIR}/no-such-active-provider"
  rm -f "${_ACG_ACTIVE_PROVIDER_FILE}"

  kubectl() {
    return 1
  }

  [[ "$(_acg_resolve_provider)" == "k3s-hostinger" ]]
}

@test "_hostinger_set_active_app_cluster is additive by default" {
  REPO_ROOT="$(cd "${BATS_TEST_DIRNAME}/../../.." && pwd)"
  source "${REPO_ROOT}/scripts/lib/providers/k3s-hostinger.sh"

  _HOSTINGER_KUBE_CONTEXT="ubuntu-hostinger"
  ARGOCD_NAMESPACE="cicd"
  _argocd_hub_kubectl_cmd() {
    printf '%s\n' "kubectl --context k3d-k3d-cluster"
  }
  _hostinger_load_argocd_plugin() {
    :
  }

  kubectl() {
    case "$*" in
      --context\ k3d-k3d-cluster\ get\ secrets\ -n\ cicd\ -l\ argocd.argoproj.io/secret-type=cluster\ -o\ name)
        printf '%s\n' 'secret/cluster-ubuntu-hostinger'
        printf '%s\n' 'secret/cluster-ubuntu-k3s'
        ;;
      --context\ k3d-k3d-cluster\ get\ secret/cluster-ubuntu-hostinger\ -n\ cicd\ -o\ jsonpath=\{.metadata.labels.argocd\\.argoproj\\.io/cluster-name\})
        printf '%s' 'ubuntu-hostinger'
        ;;
      --context\ k3d-k3d-cluster\ get\ secret/cluster-ubuntu-k3s\ -n\ cicd\ -o\ jsonpath=\{.metadata.labels.argocd\\.argoproj\\.io/cluster-name\})
        printf '%s' 'ubuntu-k3s'
        ;;
      --context\ k3d-k3d-cluster\ label\ secret/cluster-ubuntu-hostinger\ -n\ cicd\ k3d-manager/role=app-cluster\ --overwrite)
        printf '%s\n' "$*" >> "${BATS_TEST_TMPDIR}/kubectl.log"
        return 0
        ;;
      *)
        return 1
        ;;
    esac
  }

  _info() {
    :
  }

  _hostinger_set_active_app_cluster

  run cat "${BATS_TEST_TMPDIR}/kubectl.log"
  [ "$status" -eq 0 ]
  [[ "${output}" == *"--context k3d-k3d-cluster label secret/cluster-ubuntu-hostinger -n cicd k3d-manager/role=app-cluster --overwrite"* ]]
  [[ "${output}" != *"secret/cluster-ubuntu-k3s -n cicd k3d-manager/role-"* ]]
}

@test "_hostinger_set_active_app_cluster strips other labels in exclusive mode" {
  REPO_ROOT="$(cd "${BATS_TEST_DIRNAME}/../../.." && pwd)"
  source "${REPO_ROOT}/scripts/lib/providers/k3s-hostinger.sh"

  _HOSTINGER_KUBE_CONTEXT="ubuntu-hostinger"
  ARGOCD_NAMESPACE="cicd"
  K3DM_EXCLUSIVE_APP_CLUSTER="true"
  _argocd_hub_kubectl_cmd() {
    printf '%s\n' "kubectl --context k3d-k3d-cluster"
  }
  _hostinger_load_argocd_plugin() {
    :
  }

  kubectl() {
    case "$*" in
      --context\ k3d-k3d-cluster\ get\ secrets\ -n\ cicd\ -l\ argocd.argoproj.io/secret-type=cluster\ -o\ name)
        printf '%s\n' 'secret/cluster-ubuntu-hostinger'
        printf '%s\n' 'secret/cluster-ubuntu-k3s'
        ;;
      --context\ k3d-k3d-cluster\ get\ secret/cluster-ubuntu-hostinger\ -n\ cicd\ -o\ jsonpath=\{.metadata.labels.argocd\\.argoproj\\.io/cluster-name\})
        printf '%s' 'ubuntu-hostinger'
        ;;
      --context\ k3d-k3d-cluster\ get\ secret/cluster-ubuntu-k3s\ -n\ cicd\ -o\ jsonpath=\{.metadata.labels.argocd\\.argoproj\\.io/cluster-name\})
        printf '%s' 'ubuntu-k3s'
        ;;
      --context\ k3d-k3d-cluster\ label\ secret/cluster-ubuntu-hostinger\ -n\ cicd\ k3d-manager/role=app-cluster\ --overwrite)
        printf '%s\n' "$*" >> "${BATS_TEST_TMPDIR}/kubectl.log"
        return 0
        ;;
      --context\ k3d-k3d-cluster\ label\ secret/cluster-ubuntu-k3s\ -n\ cicd\ k3d-manager/role-)
        printf '%s\n' "$*" >> "${BATS_TEST_TMPDIR}/kubectl.log"
        return 0
        ;;
      *)
        return 1
        ;;
    esac
  }

  _info() {
    :
  }

  _hostinger_set_active_app_cluster

  run cat "${BATS_TEST_TMPDIR}/kubectl.log"
  [ "$status" -eq 0 ]
  [[ "${output}" == *"--context k3d-k3d-cluster label secret/cluster-ubuntu-hostinger -n cicd k3d-manager/role=app-cluster --overwrite"* ]]
  [[ "${output}" == *"--context k3d-k3d-cluster label secret/cluster-ubuntu-k3s -n cicd k3d-manager/role-"* ]]
}

@test "_argocd_set_active_app_cluster is additive by default" {
  REPO_ROOT="$(cd "${BATS_TEST_DIRNAME}/../../.." && pwd)"
  export PLUGINS_DIR="${REPO_ROOT}/scripts/plugins"
  _warn() { :; }
  _err() { printf '%s\n' "$*" >&2; return 1; }
  _cleanup_trap_command() { printf 'rm -f %q' "$1"; }
  source "${REPO_ROOT}/scripts/plugins/argocd.sh"

  ARGOCD_NAMESPACE="cicd"
  _kubectl() {
    case "$*" in
      get\ secrets\ -n\ cicd\ -l\ argocd.argoproj.io/secret-type=cluster\ -o\ name)
        printf '%s\n' 'secret/cluster-ubuntu-hostinger'
        printf '%s\n' 'secret/cluster-ubuntu-k3s'
        ;;
      get\ secret/cluster-ubuntu-hostinger\ -n\ cicd\ -o\ jsonpath=\{.metadata.labels.argocd\\.argoproj\\.io/cluster-name\})
        printf '%s' 'ubuntu-hostinger'
        ;;
      get\ secret/cluster-ubuntu-k3s\ -n\ cicd\ -o\ jsonpath=\{.metadata.labels.argocd\\.argoproj\\.io/cluster-name\})
        printf '%s' 'ubuntu-k3s'
        ;;
      label\ secret/cluster-ubuntu-hostinger\ -n\ cicd\ k3d-manager/role=app-cluster\ --overwrite)
        printf '%s\n' "$*" >> "${BATS_TEST_TMPDIR}/kubectl.log"
        return 0
        ;;
      *)
        return 1
        ;;
    esac
  }

  _info() {
    :
  }

  _argocd_set_active_app_cluster "ubuntu-hostinger"

  run cat "${BATS_TEST_TMPDIR}/kubectl.log"
  [ "$status" -eq 0 ]
  [[ "${output}" == *"label secret/cluster-ubuntu-hostinger -n cicd k3d-manager/role=app-cluster --overwrite"* ]]
  [[ "${output}" != *"secret/cluster-ubuntu-k3s -n cicd k3d-manager/role-"* ]]
}

@test "_argocd_set_active_app_cluster strips other labels in exclusive mode" {
  REPO_ROOT="$(cd "${BATS_TEST_DIRNAME}/../../.." && pwd)"
  export PLUGINS_DIR="${REPO_ROOT}/scripts/plugins"
  _warn() { :; }
  _err() { printf '%s\n' "$*" >&2; return 1; }
  _cleanup_trap_command() { printf 'rm -f %q' "$1"; }
  source "${REPO_ROOT}/scripts/plugins/argocd.sh"

  ARGOCD_NAMESPACE="cicd"
  K3DM_EXCLUSIVE_APP_CLUSTER="true"
  _kubectl() {
    case "$*" in
      get\ secrets\ -n\ cicd\ -l\ argocd.argoproj.io/secret-type=cluster\ -o\ name)
        printf '%s\n' 'secret/cluster-ubuntu-hostinger'
        printf '%s\n' 'secret/cluster-ubuntu-k3s'
        ;;
      get\ secret/cluster-ubuntu-hostinger\ -n\ cicd\ -o\ jsonpath=\{.metadata.labels.argocd\\.argoproj\\.io/cluster-name\})
        printf '%s' 'ubuntu-hostinger'
        ;;
      get\ secret/cluster-ubuntu-k3s\ -n\ cicd\ -o\ jsonpath=\{.metadata.labels.argocd\\.argoproj\\.io/cluster-name\})
        printf '%s' 'ubuntu-k3s'
        ;;
      label\ secret/cluster-ubuntu-hostinger\ -n\ cicd\ k3d-manager/role=app-cluster\ --overwrite)
        printf '%s\n' "$*" >> "${BATS_TEST_TMPDIR}/kubectl.log"
        return 0
        ;;
      label\ secret/cluster-ubuntu-k3s\ -n\ cicd\ k3d-manager/role-)
        printf '%s\n' "$*" >> "${BATS_TEST_TMPDIR}/kubectl.log"
        return 0
        ;;
      *)
        return 1
        ;;
    esac
  }

  _info() {
    :
  }

  _argocd_set_active_app_cluster "ubuntu-hostinger"

  run cat "${BATS_TEST_TMPDIR}/kubectl.log"
  [ "$status" -eq 0 ]
  [[ "${output}" == *"label secret/cluster-ubuntu-hostinger -n cicd k3d-manager/role=app-cluster --overwrite"* ]]
  [[ "${output}" == *"label secret/cluster-ubuntu-k3s -n cicd k3d-manager/role-"* ]]
}

@test "_hostinger_register_cluster routes through register_app_cluster labels" {
  REPO_ROOT="$(cd "${BATS_TEST_DIRNAME}/../../.." && pwd)"
  export PLUGINS_DIR="${REPO_ROOT}/scripts/plugins"
  _warn() { :; }
  _err() { printf '%s\n' "$*" >&2; return 1; }
  _cleanup_trap_command() { printf 'rm -f %q' "$1"; }
  source "${REPO_ROOT}/scripts/plugins/argocd.sh"
  source "${REPO_ROOT}/scripts/lib/providers/k3s-hostinger.sh"

  _HOSTINGER_KUBE_CONTEXT="ubuntu-hostinger"
  ARGOCD_NAMESPACE="cicd"
  # shellcheck disable=SC2034
  ARGOCD_CHART_VERSION="7.8.1"
  _argocd_hub_kubectl_cmd() {
    printf '%s\n' "kubectl --context k3d-k3d-cluster"
  }
  _hostinger_ensure_argocd_manager_sa() {
    :
  }

  kubectl() {
    case "$*" in
      config\ view\ --raw\ -o\ jsonpath=\{.clusters\[\?\(@.name==\"ubuntu-hostinger\"\)\].cluster.server\})
        printf '%s' 'https://2.25.146.252:6443'
        ;;
      config\ view\ --raw\ -o\ jsonpath=\{.clusters\[\?\(@.name==\"ubuntu-hostinger\"\)\].cluster.certificate-authority-data\})
        printf '%s' 'ca-data'
        ;;
      --context\ ubuntu-hostinger\ create\ token\ argocd-manager\ -n\ kube-system\ --duration=8760h)
        printf '%s' 'hostinger-token'
        ;;
      --context\ k3d-k3d-cluster\ apply\ -f\ *)
        printf '%s\n' "$*" >> "${BATS_TEST_TMPDIR}/kubectl.log"
        local file="${*: -1}"
        cp "${file}" "${BATS_TEST_TMPDIR}/rendered-secret.yaml"
        return 0
        ;;
      --context\ k3d-k3d-cluster\ get\ secrets\ -n\ cicd\ -l\ argocd.argoproj.io/secret-type=cluster\ -o\ name)
        printf '%s\n' 'secret/cluster-ubuntu-hostinger'
        ;;
      --context\ k3d-k3d-cluster\ get\ secret/cluster-ubuntu-hostinger\ -n\ cicd\ -o\ jsonpath=\{.metadata.labels.argocd\\.argoproj\\.io/cluster-name\})
        printf '%s' 'ubuntu-hostinger'
        ;;
      --context\ k3d-k3d-cluster\ label\ secret/cluster-ubuntu-hostinger\ -n\ cicd\ k3d-manager/role=app-cluster\ --overwrite)
        printf '%s\n' "$*" >> "${BATS_TEST_TMPDIR}/kubectl.log"
        return 0
        ;;
      *)
        return 1
        ;;
    esac
  }

  _info() {
    :
  }

  run _hostinger_register_cluster
  [ "$status" -eq 0 ]

  run cat "${BATS_TEST_TMPDIR}/rendered-secret.yaml"
  [ "$status" -eq 0 ]
  [[ "${output}" == *'environment: "dev"'* ]]
  [[ "${output}" == *'argocd-chart-version: "7.8.1"'* ]]
  [[ "${output}" == *'argocd-replicas: "2"'* ]]
  [[ "${output}" == *'"caData": "ca-data"'* ]]
  [[ "${output}" == *'"insecure": false'* ]]
  [[ "${output}" != *'"insecure": true'* ]]
}

@test "_provider_k3s_hostinger_refresh_cluster reapplies observability and refreshes frontend DNS on the hostinger context" {
  REPO_ROOT="$(cd "${BATS_TEST_DIRNAME}/../../.." && pwd)"
  source "${REPO_ROOT}/scripts/lib/providers/k3s-hostinger.sh"

  _HOSTINGER_KUBECONFIG="${BATS_TEST_TMPDIR}/hostinger.config"
  : > "${_HOSTINGER_KUBECONFIG}"

  _hostinger_require_host() { printf '%s\n' "srv1754834.hstgr.cloud"; }
  _hostinger_merge_kubeconfig() { printf '%s\n' "merge" >> "${BATS_TEST_TMPDIR}/refresh.log"; }
  _hostinger_point_hub_at_tunnel() { printf '%s\n' "tunnel" >> "${BATS_TEST_TMPDIR}/refresh.log"; }
  _hostinger_seed_cve_reader() { printf '%s\n' "seed-cve" >> "${BATS_TEST_TMPDIR}/refresh.log"; }
  _hostinger_register_cluster() { printf '%s\n' "register" >> "${BATS_TEST_TMPDIR}/refresh.log"; }
  deploy_observability_acg() { printf 'observability %s\n' "$1" >> "${BATS_TEST_TMPDIR}/refresh.log"; }
  _hostinger_reapply_gitops_applicationsets() { printf '%s\n' "gitops-appsets" >> "${BATS_TEST_TMPDIR}/refresh.log"; }
  _hostinger_clear_stale_platform_tracking_ids() { printf '%s\n' "tracking-fix" >> "${BATS_TEST_TMPDIR}/refresh.log"; }
  _hostinger_reconcile_vault_cluster_store() { printf '%s\n' "vault" >> "${BATS_TEST_TMPDIR}/refresh.log"; }
  _hostinger_refresh_frontend_dns() { printf '%s\n' "frontend-dns" >> "${BATS_TEST_TMPDIR}/refresh.log"; }
  _hostinger_refresh_access_layer() { printf '%s\n' "access" >> "${BATS_TEST_TMPDIR}/refresh.log"; }
  _hostinger_ensure_cni_ipam_sweep() { printf '%s\n' "cni-ipam-sweep" >> "${BATS_TEST_TMPDIR}/refresh.log"; }
  _acg_record_provider() { printf 'provider %s\n' "$1" >> "${BATS_TEST_TMPDIR}/refresh.log"; }
  _info() { :; }

  kubectl() {
    case "$*" in
      --context\ ubuntu-hostinger\ get\ --raw=/healthz*)
        return 0
        ;;
      *)
        return 1
        ;;
    esac
  }

  run _provider_k3s_hostinger_refresh_cluster
  [ "$status" -eq 0 ]
  [[ "$output" == *"__WEBHOOK_SUCCESS__"* ]]

  run cat "${BATS_TEST_TMPDIR}/refresh.log"
  [ "$status" -eq 0 ]
  [[ "$output" == *"merge"* ]]
  [[ "$output" == *"tunnel"* ]]
  [[ "$output" == *"seed-cve"* ]]
  [[ "$output" == *"register"* ]]
  [[ "$output" == *"observability ubuntu-hostinger"* ]]
  [[ "$output" == *"gitops-appsets"* ]]
  [[ "$output" == *"tracking-fix"* ]]
  [[ "$output" == *"vault"* ]]
  [[ "$output" == *"frontend-dns"* ]]
  [[ "$output" == *"access"* ]]
  [[ "$output" == *"provider k3s-hostinger"* ]]
}

@test "_provider_k3s_hostinger_refresh_registration registers only and never touches gitops, edge, or vault" {
  REPO_ROOT="$(cd "${BATS_TEST_DIRNAME}/../../.." && pwd)"
  source "${REPO_ROOT}/scripts/lib/providers/k3s-hostinger.sh"

  _hostinger_require_host() { printf '%s\n' "srv1754834.hstgr.cloud"; }
  _hostinger_register_cluster() { printf 'register exclusive=%s\n' "${K3DM_EXCLUSIVE_APP_CLUSTER:-unset}" >> "${BATS_TEST_TMPDIR}/refresh.log"; }
  _hostinger_merge_kubeconfig() { printf '%s\n' "merge" >> "${BATS_TEST_TMPDIR}/refresh.log"; }
  _hostinger_point_hub_at_tunnel() { printf '%s\n' "tunnel" >> "${BATS_TEST_TMPDIR}/refresh.log"; }
  deploy_observability_acg() { printf '%s\n' "observability" >> "${BATS_TEST_TMPDIR}/refresh.log"; }
  _hostinger_reapply_gitops_applicationsets() { printf '%s\n' "gitops-appsets" >> "${BATS_TEST_TMPDIR}/refresh.log"; }
  _hostinger_clear_stale_platform_tracking_ids() { printf '%s\n' "tracking-fix" >> "${BATS_TEST_TMPDIR}/refresh.log"; }
  _hostinger_reconcile_vault_cluster_store() { printf '%s\n' "vault" >> "${BATS_TEST_TMPDIR}/refresh.log"; }
  _hostinger_refresh_frontend_dns() { printf '%s\n' "frontend-dns" >> "${BATS_TEST_TMPDIR}/refresh.log"; }
  _hostinger_refresh_access_layer() { printf '%s\n' "access" >> "${BATS_TEST_TMPDIR}/refresh.log"; }
  _info() { :; }
  kubectl() { [[ "$*" == "config get-contexts "* ]] && return 0; printf "unexpected kubectl %s\n" "$*" >> "${BATS_TEST_TMPDIR}/refresh.log"; return 1; }
  unset K3DM_EXCLUSIVE_APP_CLUSTER

  run _provider_k3s_hostinger_refresh_registration
  [ "$status" -eq 0 ]
  [[ "$output" == *"__WEBHOOK_SUCCESS__"* ]]

  run cat "${BATS_TEST_TMPDIR}/refresh.log"
  [ "$status" -eq 0 ]
  [[ "$output" == *"register exclusive=false"* ]]
  [[ "$output" == *"tunnel"* ]]
  [[ "$output" != *"merge"* ]]
  [[ "$output" != *"gitops-appsets"* ]]
  [[ "$output" != *"access"* ]]
  [[ "$output" != *"vault"* ]]
  [[ "$output" != *"frontend-dns"* ]]
  [[ "$output" != *"tracking-fix"* ]]
  [[ "$output" != *"observability"* ]]
}

@test "_provider_k3s_hostinger_refresh_registration refuses exclusive mode" {
  REPO_ROOT="$(cd "${BATS_TEST_DIRNAME}/../../.." && pwd)"
  source "${REPO_ROOT}/scripts/lib/providers/k3s-hostinger.sh"

  _hostinger_require_host() { printf '%s\n' "srv1754834.hstgr.cloud"; }
  _hostinger_register_cluster() { printf '%s\n' "register" >> "${BATS_TEST_TMPDIR}/refresh.log"; }
  _info() { :; }
  K3DM_EXCLUSIVE_APP_CLUSTER=true

  run _provider_k3s_hostinger_refresh_registration
  [ "$status" -ne 0 ]
  [[ "$output" == *"additive-only"* ]]
  [[ ! -e "${BATS_TEST_TMPDIR}/refresh.log" ]] || ! grep -q "register" "${BATS_TEST_TMPDIR}/refresh.log"
}

@test "_provider_k3s_hostinger_refresh_registration propagates register failure" {
  REPO_ROOT="$(cd "${BATS_TEST_DIRNAME}/../../.." && pwd)"
  source "${REPO_ROOT}/scripts/lib/providers/k3s-hostinger.sh"

  _hostinger_require_host() { printf '%s\n' "srv1754834.hstgr.cloud"; }
  _hostinger_register_cluster() { return 1; }
  _info() { :; }

  run _provider_k3s_hostinger_refresh_registration
  [ "$status" -ne 0 ]
  [[ "$output" != *"__WEBHOOK_SUCCESS__"* ]]
}

@test "a Hostinger refresh does not apply platform-helm and reapplies the data, services, istio-ambient and CVE reader appsets" {
  REPO_ROOT="$(cd "${BATS_TEST_DIRNAME}/../../.." && pwd)"
  source "${REPO_ROOT}/scripts/lib/providers/k3s-hostinger.sh"

  SCRIPT_DIR="${REPO_ROOT}/scripts"
  _HOSTINGER_KUBE_CONTEXT="ubuntu-hostinger"
  ARGOCD_NAMESPACE="cicd"
  K3D_MANAGER_BRANCH="k3d-manager-v1.12.0"
  APP_CLUSTER_NAME="ubuntu-hostinger"
  ISTIO_AMBIENT_APPSET_ENABLE=1
  _hostinger_load_argocd_plugin() { :; }
  _argocd_hub_kubectl_cmd() {
    printf '%s\n' "kubectl --context k3d-k3d-cluster"
  }
  _info() { :; }
  _err() { printf '%s\n' "$*" >&2; return 1; }
  kubectl() {
    case "$*" in
      --context\ k3d-k3d-cluster\ apply\ -f\ -)
        printf '%s\n' "$*" >> "${BATS_TEST_TMPDIR}/appsets.log"
        printf '\n---\n' >> "${BATS_TEST_TMPDIR}/rendered-appsets.yaml"
        cat >> "${BATS_TEST_TMPDIR}/rendered-appsets.yaml"
        return 0
        ;;
      *)
        return 1
        ;;
    esac
  }

  local lookup_rc=0
  _warn() { echo "$*"; }
  _run_command() { [[ "$*" == "--soft -- git ls-remote --exit-code https://github.com/wilddog64/k3d-manager refs/heads/cve-pins/hub" ]] || return 99; [ "${GIT_TERMINAL_PROMPT:-}" = 0 ] || return 98; return "$lookup_rc"; }
  run _hostinger_reapply_gitops_applicationsets
  [ "$status" -eq 0 ]

  run cat "${BATS_TEST_TMPDIR}/appsets.log"
  [ "$status" -eq 0 ]
  [[ "$(printf '%s\n' "$output" | wc -l | tr -d ' ')" -eq 4 ]]
  [[ "$output" == *"--context k3d-k3d-cluster apply -f -"* ]]

  run cat "${BATS_TEST_TMPDIR}/rendered-appsets.yaml"
  [ "$status" -eq 0 ]
  [[ "$output" == *"name: '{{.name}}-data-layer'"* ]]
  [[ "$output" != *"name: data-layer"* ]]
  [[ "$output" == *"k3d-manager/role: app-cluster"* ]]
  [[ "$output" == *".spec.persistentVolumeClaimRetentionPolicy"* ]]
  [[ "$output" == *"name: services-git"* ]]
  [[ "$output" == *"revision: cve-pins/hub"* ]]
  [[ "$output" == *"templatePatch:"* ]]
  [[ "$output" != *"name: platform-helm"* ]]
  [[ "$output" == *"name: services-git"* ]]
  [[ "$output" == *"name: istio-ambient"* ]]
  [[ "$output" == *"name: ztunnel"* ]]
  [[ "$output" == *"name: hostinger-cve-inventory-reader"* ]]
  for lookup_rc in 2 128; do
    : > "${BATS_TEST_TMPDIR}/rendered-appsets.yaml"
    run _hostinger_reapply_gitops_applicationsets
    [ "$status" = 1 ]
    if (( lookup_rc == 2 )); then
      [[ "$output" == *"pin branch cve-pins/hub not found (exit 2)"* ]]
    else
      [[ "$output" == *"[k3s-hostinger] Refusing to apply services-git.yaml: pin branch lookup failed (rc $lookup_rc)"* ]]
    fi
    for other in data-git istio-ambient hostinger-cve-inventory-reader; do
      grep -q "name: $other" "${BATS_TEST_TMPDIR}/rendered-appsets.yaml"
    done
    run grep -q 'name: services-git' "${BATS_TEST_TMPDIR}/rendered-appsets.yaml"
    [ "$status" = 1 ]
  done
}

@test "_hostinger_reapply_gitops_applicationsets skips ambient by default" {
  REPO_ROOT="$(cd "${BATS_TEST_DIRNAME}/../../.." && pwd)"
  source "${REPO_ROOT}/scripts/lib/providers/k3s-hostinger.sh"
  SCRIPT_DIR="${REPO_ROOT}/scripts"
  _HOSTINGER_KUBE_CONTEXT="ubuntu-hostinger"
  ARGOCD_NAMESPACE="cicd"
  K3D_MANAGER_BRANCH="test-branch"
  APP_CLUSTER_NAME="ubuntu-hostinger"
  unset ISTIO_AMBIENT_APPSET_ENABLE
  _hostinger_load_argocd_plugin() { :; }
  _argocd_hub_kubectl_cmd() { printf '%s\n' "kubectl --context k3d-k3d-cluster"; }
  _info() { printf '%s\n' "$*"; }
  _err() { printf '%s\n' "$*" >&2; return 1; }
  _run_command() { return 0; }
  kubectl() {
    if [[ "$*" == "--context k3d-k3d-cluster apply -f -" ]]; then
      cat >> "${BATS_TEST_TMPDIR}/ambient-default.yaml"
      printf '\n---\n' >> "${BATS_TEST_TMPDIR}/ambient-default.yaml"
      return 0
    fi
    return 1
  }
  run _hostinger_reapply_gitops_applicationsets
  [ "$status" -eq 0 ]
  [[ "$output" == *"skipping istio-ambient.yaml"* ]]
  [ "$(grep -c '^---$' "${BATS_TEST_TMPDIR}/ambient-default.yaml")" -eq 3 ]
  run grep -q 'name: istio-ambient' "${BATS_TEST_TMPDIR}/ambient-default.yaml"
  [ "$status" -ne 0 ]
}

@test "_hostinger_clear_stale_platform_tracking_ids strips stale basket/product-catalog ownership and refreshes apps" {
  REPO_ROOT="$(cd "${BATS_TEST_DIRNAME}/../../.." && pwd)"
  source "${REPO_ROOT}/scripts/lib/providers/k3s-hostinger.sh"

  _HOSTINGER_KUBE_CONTEXT="ubuntu-hostinger"
  ARGOCD_NAMESPACE="cicd"
  _hostinger_load_argocd_plugin() { :; }
  _argocd_hub_kubectl_cmd() {
    printf '%s\n' "kubectl --context k3d-k3d-cluster"
  }
  _info() { :; }
  _warn() { :; }

  kubectl() {
    case "$*" in
      --context\ ubuntu-hostinger\ -n\ shopping-cart-apps\ get\ deployment,service,serviceaccount,configmap,secret,externalsecret,statefulset\ -l\ app.kubernetes.io/part-of=shopping-cart\ -o\ json)
        cat <<'JSON'
{"items":[
  {"kind":"Deployment","metadata":{"name":"basket-service","annotations":{"argocd.argoproj.io/tracking-id":"ubuntu-hostinger-platform:apps/Deployment:shopping-cart-apps/basket-service"}}},
  {"kind":"Service","metadata":{"name":"basket-service","annotations":{"argocd.argoproj.io/tracking-id":"ubuntu-hostinger-platform:/Service:shopping-cart-apps/basket-service"}}},
  {"kind":"ServiceAccount","metadata":{"name":"basket-service","annotations":{"argocd.argoproj.io/tracking-id":"ubuntu-hostinger-platform:/ServiceAccount:shopping-cart-apps/basket-service"}}},
  {"kind":"ConfigMap","metadata":{"name":"basket-service-config","annotations":{"argocd.argoproj.io/tracking-id":"ubuntu-hostinger-platform:/ConfigMap:shopping-cart-apps/basket-service-config"}}},
  {"kind":"Deployment","metadata":{"name":"order-service","annotations":{"argocd.argoproj.io/tracking-id":"ubuntu-hostinger-platform:apps/Deployment:shopping-cart-apps/order-service"}}},
  {"kind":"Service","metadata":{"name":"order-service","annotations":{"argocd.argoproj.io/tracking-id":"ubuntu-hostinger-platform:/Service:shopping-cart-apps/order-service"}}},
  {"kind":"Service","metadata":{"name":"order-service-nodeport","annotations":{"argocd.argoproj.io/tracking-id":"ubuntu-hostinger-platform:/Service:shopping-cart-apps/order-service-nodeport"}}},
  {"kind":"ServiceAccount","metadata":{"name":"order-service","annotations":{"argocd.argoproj.io/tracking-id":"ubuntu-hostinger-platform:/ServiceAccount:shopping-cart-apps/order-service"}}},
  {"kind":"ConfigMap","metadata":{"name":"order-service-config","annotations":{"argocd.argoproj.io/tracking-id":"ubuntu-hostinger-platform:/ConfigMap:shopping-cart-apps/order-service-config"}}},
  {"kind":"Deployment","metadata":{"name":"product-catalog","annotations":{"argocd.argoproj.io/tracking-id":"ubuntu-hostinger-platform:apps/Deployment:shopping-cart-apps/product-catalog"}}},
  {"kind":"Service","metadata":{"name":"product-catalog","annotations":{"argocd.argoproj.io/tracking-id":"ubuntu-hostinger-platform:/Service:shopping-cart-apps/product-catalog"}}},
  {"kind":"Service","metadata":{"name":"product-catalog-nodeport","annotations":{"argocd.argoproj.io/tracking-id":"ubuntu-hostinger-platform:/Service:shopping-cart-apps/product-catalog-nodeport"}}},
  {"kind":"ServiceAccount","metadata":{"name":"product-catalog","annotations":{"argocd.argoproj.io/tracking-id":"ubuntu-hostinger-platform:/ServiceAccount:shopping-cart-apps/product-catalog"}}},
  {"kind":"ConfigMap","metadata":{"name":"product-catalog-seed-script","annotations":{"argocd.argoproj.io/tracking-id":"ubuntu-hostinger-platform:/ConfigMap:shopping-cart-apps/product-catalog-seed-script"}}},
  {"kind":"ExternalSecret","metadata":{"name":"product-catalog-secrets","annotations":{"argocd.argoproj.io/tracking-id":"ubuntu-hostinger-platform:external-secrets.io/ExternalSecret:shopping-cart-apps/product-catalog-secrets"}}},
  {"kind":"ConfigMap","metadata":{"name":"product-catalog-config-8h4dfgdf4k","annotations":{"argocd.argoproj.io/tracking-id":"someone-else:ConfigMap:shopping-cart-apps/product-catalog-config-8h4dfgdf4k"}}}
]}
JSON
        ;;
      --context\ ubuntu-hostinger\ -n\ shopping-cart-apps\ annotate*)
        printf '%s\n' "$*" >> "${BATS_TEST_TMPDIR}/tracking.log"
        ;;
      --context\ k3d-k3d-cluster\ annotate\ application*)
        printf '%s\n' "$*" >> "${BATS_TEST_TMPDIR}/tracking.log"
        ;;
      *)
        return 1
        ;;
    esac
  }

  run _hostinger_clear_stale_platform_tracking_ids
  [ "$status" -eq 0 ]

  run cat "${BATS_TEST_TMPDIR}/tracking.log"
  [ "$status" -eq 0 ]
  [[ "$output" == *"--context ubuntu-hostinger -n shopping-cart-apps annotate deployment/basket-service argocd.argoproj.io/tracking-id- --overwrite"* ]]
  [[ "$output" == *"--context ubuntu-hostinger -n shopping-cart-apps annotate service/basket-service argocd.argoproj.io/tracking-id- --overwrite"* ]]
  [[ "$output" == *"--context ubuntu-hostinger -n shopping-cart-apps annotate serviceaccount/basket-service argocd.argoproj.io/tracking-id- --overwrite"* ]]
  [[ "$output" == *"--context ubuntu-hostinger -n shopping-cart-apps annotate configmap/basket-service-config argocd.argoproj.io/tracking-id- --overwrite"* ]]
  [[ "$output" == *"--context ubuntu-hostinger -n shopping-cart-apps annotate deployment/order-service argocd.argoproj.io/tracking-id- --overwrite"* ]]
  [[ "$output" == *"--context ubuntu-hostinger -n shopping-cart-apps annotate service/order-service argocd.argoproj.io/tracking-id- --overwrite"* ]]
  [[ "$output" == *"--context ubuntu-hostinger -n shopping-cart-apps annotate service/order-service-nodeport argocd.argoproj.io/tracking-id- --overwrite"* ]]
  [[ "$output" == *"--context ubuntu-hostinger -n shopping-cart-apps annotate serviceaccount/order-service argocd.argoproj.io/tracking-id- --overwrite"* ]]
  [[ "$output" == *"--context ubuntu-hostinger -n shopping-cart-apps annotate configmap/order-service-config argocd.argoproj.io/tracking-id- --overwrite"* ]]
  [[ "$output" == *"--context ubuntu-hostinger -n shopping-cart-apps annotate deployment/product-catalog argocd.argoproj.io/tracking-id- --overwrite"* ]]
  [[ "$output" == *"--context ubuntu-hostinger -n shopping-cart-apps annotate service/product-catalog argocd.argoproj.io/tracking-id- --overwrite"* ]]
  [[ "$output" == *"--context ubuntu-hostinger -n shopping-cart-apps annotate service/product-catalog-nodeport argocd.argoproj.io/tracking-id- --overwrite"* ]]
  [[ "$output" == *"--context ubuntu-hostinger -n shopping-cart-apps annotate serviceaccount/product-catalog argocd.argoproj.io/tracking-id- --overwrite"* ]]
  [[ "$output" == *"--context ubuntu-hostinger -n shopping-cart-apps annotate configmap/product-catalog-seed-script argocd.argoproj.io/tracking-id- --overwrite"* ]]
  [[ "$output" == *"--context ubuntu-hostinger -n shopping-cart-apps annotate externalsecret.external-secrets.io/product-catalog-secrets argocd.argoproj.io/tracking-id- --overwrite"* ]]
  [[ "$output" == *"--context k3d-k3d-cluster annotate application shopping-cart-basket -n cicd argocd.argoproj.io/refresh=hard --overwrite"* ]]
  [[ "$output" == *"--context k3d-k3d-cluster annotate application shopping-cart-frontend -n cicd argocd.argoproj.io/refresh=hard --overwrite"* ]]
  [[ "$output" == *"--context k3d-k3d-cluster annotate application shopping-cart-order -n cicd argocd.argoproj.io/refresh=hard --overwrite"* ]]
  [[ "$output" == *"--context k3d-k3d-cluster annotate application shopping-cart-payment -n cicd argocd.argoproj.io/refresh=hard --overwrite"* ]]
  [[ "$output" == *"--context k3d-k3d-cluster annotate application shopping-cart-product-catalog -n cicd argocd.argoproj.io/refresh=hard --overwrite"* ]]
  run ! grep -F "annotate application ubuntu-hostinger-platform" "${BATS_TEST_TMPDIR}/tracking.log"
  [ "$status" -eq 1 ]
}

@test "_hostinger_reconcile_vault_cluster_store seeds hub Vault data before ExternalSecret reconcile" {
  REPO_ROOT="$(cd "${BATS_TEST_DIRNAME}/../../.." && pwd)"
  source "${REPO_ROOT}/scripts/lib/providers/k3s-hostinger.sh"

  _HOSTINGER_KUBE_CONTEXT="ubuntu-hostinger"
  _HOSTINGER_SSH_USER="ubuntu"
  _HOSTINGER_SSH_KEY="${BATS_TEST_TMPDIR}/hostinger.key"
  HUB_VAULT_USE_BRIDGE=0
  touch "${_HOSTINGER_SSH_KEY}"

  _hostinger_require_host() { printf '%s\n' "srv1754834.hstgr.cloud"; }
  shopping_cart_apply_vault_token_and_cluster_secret_store() { printf '%s\n' "css" >> "${BATS_TEST_TMPDIR}/reconcile.log"; }
  vault_seed_hub_into_context() { printf 'seed %s\n' "$1" >> "${BATS_TEST_TMPDIR}/reconcile.log"; }
  shopping_cart_force_vault_secret_reconcile() { printf '%s\n' "force" >> "${BATS_TEST_TMPDIR}/reconcile.log"; printf '%s\n' "shopping-cart-apps/ghcr-pull-secret"; }
  shopping_cart_provision_ghcr_pull_secret() { printf '%s\n' "provision" >> "${BATS_TEST_TMPDIR}/reconcile.log"; }
  _setup_vault_bridge() { printf '%s\n' "bridge" >> "${BATS_TEST_TMPDIR}/reconcile.log"; }
  shopping_cart_create_vault_bridge() { printf '%s\n' "create-bridge" >> "${BATS_TEST_TMPDIR}/reconcile.log"; }
  _info() { :; }
  _warn() { :; }

  kubectl() {
    case "$*" in
      --context\ ubuntu-hostinger\ get\ crd\ clustersecretstores.external-secrets.io)
        return 0
        ;;
      --context\ ubuntu-hostinger\ -n\ secrets\ get\ deploy\ external-secrets)
        return 0
        ;;
      *)
        return 0
        ;;
    esac
  }

  run _hostinger_reconcile_vault_cluster_store
  [ "$status" -eq 0 ]

  run cat "${BATS_TEST_TMPDIR}/reconcile.log"
  [ "$status" -eq 0 ]
  [[ "$output" == *"css"* ]]
  [[ "$output" == *"seed ubuntu-hostinger"* ]]
  [[ "$output" == *"force"* ]]
  [[ "$output" == *"provision"* ]]
}

@test "register_app_cluster falls back to insecure tlsClientConfig when CA data is unset" {
  REPO_ROOT="$(cd "${BATS_TEST_DIRNAME}/../../.." && pwd)"
  export PLUGINS_DIR="${REPO_ROOT}/scripts/plugins"
  _warn() { :; }
  _err() { printf '%s\n' "$*" >&2; return 1; }
  _cleanup_trap_command() { printf 'rm -f %q' "$1"; }
  source "${REPO_ROOT}/scripts/plugins/argocd.sh"

  ARGOCD_NAMESPACE="cicd"
  # shellcheck disable=SC2034
  ARGOCD_APP_CLUSTER_SECRET_NAME="cluster-ubuntu-k3s"
  # shellcheck disable=SC2034
  ARGOCD_APP_CLUSTER_NAME="ubuntu-k3s"
  # shellcheck disable=SC2034
  ARGOCD_APP_CLUSTER_SERVER="https://host.k3d.internal:6443"
  ARGOCD_APP_CLUSTER_INSECURE="true"
  # shellcheck disable=SC2034
  ARGOCD_APP_CLUSTER_CA_DATA=""
  # shellcheck disable=SC2034
  ARGOCD_APP_CLUSTER_TOKEN="app-token"

  _kubectl() {
    case "$*" in
      apply\ -f\ *)
        local file="${*: -1}"
        cp "${file}" "${BATS_TEST_TMPDIR}/fallback-secret.yaml"
        return 0
        ;;
      get\ secret\ cluster-ubuntu-k3s\ -n\ cicd\ -o\ jsonpath=\{.metadata.labels.k3d-manager/role\})
        return 0
        ;;
      *)
        return 1
        ;;
    esac
  }

  _argocd_set_active_app_cluster() {
    :
  }

  _info() {
    :
  }

  run register_app_cluster
  [ "$status" -eq 0 ]

  run cat "${BATS_TEST_TMPDIR}/fallback-secret.yaml"
  [ "$status" -eq 0 ]
  [[ "${output}" == *'"tlsClientConfig": { "insecure": true }'* ]]
  [[ "${output}" != *'"caData":'* ]]
}

@test "register_app_cluster fails closed when managed metadata is incomplete" {
  REPO_ROOT="$(cd "${BATS_TEST_DIRNAME}/../../.." && pwd)"
  export PLUGINS_DIR="${REPO_ROOT}/scripts/plugins"
  _warn() { :; }
  _err() { printf '%s\n' "$*" >&2; return 1; }
  _cleanup_trap_command() { printf 'rm -f %q' "$1"; }
  source "${REPO_ROOT}/scripts/plugins/argocd.sh"

  ARGOCD_NAMESPACE="cicd"
  # shellcheck disable=SC2034
  ARGOCD_APP_CLUSTER_SECRET_NAME="cluster-ubuntu-k3s"
  # shellcheck disable=SC2034
  ARGOCD_APP_CLUSTER_NAME="ubuntu-k3s"
  # shellcheck disable=SC2034
  ARGOCD_APP_CLUSTER_SERVER="https://host.k3d.internal:6443"
  # shellcheck disable=SC2034
  ARGOCD_APP_CLUSTER_TOKEN="app-token"
  # managed registration but provider/sandbox-id/expires-at/release all missing
  # shellcheck disable=SC2034
  ARGOCD_APP_CLUSTER_MANAGED="true"
  unset ARGOCD_APP_CLUSTER_PROVIDER ARGOCD_APP_CLUSTER_SANDBOX_ID \
    ARGOCD_APP_CLUSTER_EXPIRES_AT ARGOCD_APP_CLUSTER_RELEASE K3D_MANAGER_BRANCH

  _kubectl() {
    case "$*" in
      apply\ -f\ *)
        : > "${BATS_TEST_TMPDIR}/managed-apply-called"
        return 0
        ;;
      *) return 1 ;;
    esac
  }
  _argocd_set_active_app_cluster() { : > "${BATS_TEST_TMPDIR}/managed-active-set"; }
  _info() { :; }

  run register_app_cluster
  [ "$status" -ne 0 ]
  [[ "${output}" == *"managed registrations require provider, sandbox-id, expires-at, and release"* ]]
  # fail-closed: no secret applied and no active-cluster mutation happened
  [ ! -e "${BATS_TEST_TMPDIR}/managed-apply-called" ]
  [ ! -e "${BATS_TEST_TMPDIR}/managed-active-set" ]
}

@test "register_app_cluster emits managed labels and annotations when metadata is complete" {
  REPO_ROOT="$(cd "${BATS_TEST_DIRNAME}/../../.." && pwd)"
  export PLUGINS_DIR="${REPO_ROOT}/scripts/plugins"
  _warn() { :; }
  _err() { printf '%s\n' "$*" >&2; return 1; }
  _cleanup_trap_command() { printf 'rm -f %q' "$1"; }
  source "${REPO_ROOT}/scripts/plugins/argocd.sh"

  ARGOCD_NAMESPACE="cicd"
  # shellcheck disable=SC2034
  ARGOCD_APP_CLUSTER_SECRET_NAME="cluster-ubuntu-k3s"
  # shellcheck disable=SC2034
  ARGOCD_APP_CLUSTER_NAME="ubuntu-k3s"
  # shellcheck disable=SC2034
  ARGOCD_APP_CLUSTER_SERVER="https://host.k3d.internal:6443"
  # shellcheck disable=SC2034
  ARGOCD_APP_CLUSTER_INSECURE="true"
  # shellcheck disable=SC2034
  ARGOCD_APP_CLUSTER_TOKEN="app-token"
  # shellcheck disable=SC2034
  ARGOCD_APP_CLUSTER_MANAGED="true"
  # shellcheck disable=SC2034
  ARGOCD_APP_CLUSTER_PROVIDER="k3s-aws"
  # shellcheck disable=SC2034
  ARGOCD_APP_CLUSTER_SANDBOX_ID="acg-604492140645"
  # shellcheck disable=SC2034
  ARGOCD_APP_CLUSTER_EXPIRES_AT="2026-08-21T23:00:00Z"
  # shellcheck disable=SC2034
  ARGOCD_APP_CLUSTER_RELEASE="k3d-manager-v1.26.0"

  _kubectl() {
    case "$*" in
      apply\ -f\ *)
        local file="${*: -1}"
        cp "${file}" "${BATS_TEST_TMPDIR}/managed-secret.yaml"
        return 0
        ;;
      *) return 1 ;;
    esac
  }
  _argocd_set_active_app_cluster() { :; }
  _info() { :; }

  run register_app_cluster
  [ "$status" -eq 0 ]

  run cat "${BATS_TEST_TMPDIR}/managed-secret.yaml"
  [ "$status" -eq 0 ]
  [[ "${output}" == *'k3d-manager/managed: "true"'* ]]
  [[ "${output}" == *'k3d-manager/provider: "k3s-aws"'* ]]
  [[ "${output}" == *'k3d-manager/release: "k3d-manager-v1.26.0"'* ]]
  [[ "${output}" == *'k3d-manager/sandbox-id: "acg-604492140645"'* ]]
  [[ "${output}" == *'k3d-manager/expires-at: "2026-08-21T23:00:00Z"'* ]]
}

@test "_hostinger_refresh_access_layer restarts argocd port-forward before cloudflared" {
  local _real_home="${HOME}"
  HOME="${BATS_TEST_TMPDIR}"
  [ "${HOME}" != "${_real_home}" ]
  _ACG_STATE_DIR="${BATS_TEST_TMPDIR}/state"
  ARGOCD_BROWSER_TLS_DIR="${_ACG_STATE_DIR}/k3s-hostinger/argocd-browser-https-tls"
  SCRIPT_DIR="${BATS_TEST_TMPDIR}/scripts"
  mkdir -p "${_ACG_STATE_DIR}/bin" "${HOME}/Library/LaunchAgents" "${HOME}/.cloudflared"
  mkdir -p "${SCRIPT_DIR}/etc/launchd" "${SCRIPT_DIR}/etc/hostinger" "${SCRIPT_DIR}/etc/argocd" "${SCRIPT_DIR}/plugins" "${SCRIPT_DIR}/lib"
  : > "${HOME}/.cloudflared/config.yml"
  : > "${SCRIPT_DIR}/plugins/shopping_cart.sh"
  : > "${SCRIPT_DIR}/etc/hostinger/vars.sh"
  cp "${REPO_ROOT}/scripts/lib/provider.sh" "${SCRIPT_DIR}/lib/provider.sh"
  cp "${REPO_ROOT}/scripts/lib/hub_host_ip.sh" "${SCRIPT_DIR}/lib/hub_host_ip.sh"
  cp "${REPO_ROOT}/scripts/lib/port_forward_wrapper.sh" "${SCRIPT_DIR}/lib/port_forward_wrapper.sh"
  cp "${REPO_ROOT}/scripts/etc/argocd/port-forward-wrapper.sh.tmpl" "${SCRIPT_DIR}/etc/argocd/port-forward-wrapper.sh.tmpl"
  cp "${REPO_ROOT}/scripts/etc/argocd/browser-https-wrapper.sh.tmpl" "${SCRIPT_DIR}/etc/argocd/browser-https-wrapper.sh.tmpl"
  printf '#!/usr/bin/env bash\nexit 0\n' > "${_ACG_STATE_DIR}/bin/argocd-port-forward.sh"
  printf '#!/usr/bin/env bash\nexit 0\n' > "${_ACG_STATE_DIR}/bin/keycloak-port-forward.sh"
  chmod +x "${_ACG_STATE_DIR}/bin/argocd-port-forward.sh"
  chmod +x "${_ACG_STATE_DIR}/bin/keycloak-port-forward.sh"
  : > "${HOME}/Library/LaunchAgents/com.k3d-manager.cloudflare-tunnel.plist"
  cat > "${SCRIPT_DIR}/etc/launchd/com.k3d-manager.vault-port-forward.plist.tmpl" <<'EOF'
{{KUBECTL_PATH}}
{{HOME}}
EOF

  lsof() {
    case "$*" in
      *"-iTCP:8080"*)
        if [[ ! -f "${BATS_TEST_TMPDIR}/lsof-8080-cleared" ]]; then
          : > "${BATS_TEST_TMPDIR}/lsof-8080-cleared"
          printf '%s\n' "41517"
          return 0
        fi
        return 1
        ;;
      *"-iTCP:8880"*)
        if [[ ! -f "${BATS_TEST_TMPDIR}/lsof-8880-cleared" ]]; then
          : > "${BATS_TEST_TMPDIR}/lsof-8880-cleared"
          printf '%s\n' "51518"
          return 0
        fi
        return 1
        ;;
      *) return 1 ;;
    esac
  }

  kill() {
    printf '%s\n' "kill $*" >> "${BATS_TEST_TMPDIR}/restart.log"
  }

  brew() {
    case "$*" in
      services\ list)
        printf '%s\n' "cloudflared error 1 cliang ~/Library/LaunchAgents/homebrew.mxcl.cloudflared.plist"
        ;;
      services\ stop\ cloudflared)
        printf '%s\n' "brew $*" >> "${BATS_TEST_TMPDIR}/restart.log"
        ;;
      *)
        return 1
        ;;
    esac
  }

  pgrep() {
    case "$*" in
      *"${_ACG_STATE_DIR}/bin/argocd-port-forward.sh"*)
        printf '%s\n' "69478"
        ;;
      *"${_ACG_STATE_DIR}/bin/keycloak-port-forward.sh"*)
        printf '%s\n' "79479"
        ;;
      *)
        return 1
        ;;
    esac
  }

  uname() {
    printf '%s\n' Darwin
  }

  socat() {
    :
  }

  curl() {
    :
  }

  kubectl() {
    case "$*" in
      config\ current-context)
        printf '%s\n' 'k3d-k3d-cluster'
        ;;
      --context\ ubuntu-hostinger\ -n\ monitoring\ get\ svc\ prometheus-pushgateway)
        return 0
        ;;
      *)
        return 1
        ;;
    esac
  }

  _info() {
    :
  }

  _warn() {
    printf '%s\n' "$*" >> "${BATS_TEST_TMPDIR}/warnings.log"
  }

  source "${REPO_ROOT}/scripts/lib/providers/k3s-hostinger.sh"
  source "${SCRIPT_DIR}/lib/port_forward_wrapper.sh"
  _hostinger_load_argocd_plugin() { :; }
  _argocd_issue_browser_tls_material() {
    mkdir -p "$1"
    printf 'issued cert\n' > "${1}/fullchain.crt"
    printf 'issued key\n' > "${1}/tls.key"
  }
  _argocd_write_browser_https_wrapper() {
    mkdir -p "$(dirname "$1")"
    printf '#!/usr/bin/env bash\n# bind %s:%s cert %s key %s\n' "$5" "$6" "$9" "${10}" > "$1"
    chmod 700 "$1"
  }
  _run_command() {
    if [[ "$*" == '--quiet --soft -- kubectl config current-context' ]]; then
      kubectl config current-context
    fi
  }
  _hostinger_restart_launchd() {
    printf '%s %s %s\n' "$1" "$2" "$3" >> "${BATS_TEST_TMPDIR}/restart.log"
  }
  _hostinger_refresh_access_layer

  run grep -Fq -- 'still in use — clearing stale listener' "${_ACG_STATE_DIR}/bin/argocd-port-forward.sh"
  [ "$status" -eq 0 ]
  run test -x "${_ACG_STATE_DIR}/bin/argocd-browser-https.sh"
  [ "$status" -eq 0 ]
  run test -x "${_ACG_STATE_DIR}/bin/frontend-browser-http.sh"
  [ "$status" -eq 0 ]
  [ -s "${_ACG_STATE_DIR}/k3s-hostinger/argocd-browser-https-tls/fullchain.crt" ]
  [ -s "${_ACG_STATE_DIR}/k3s-hostinger/argocd-browser-https-tls/tls.key" ]
  run grep -F 'bind 127.0.0.1:18443' "${_ACG_STATE_DIR}/bin/argocd-browser-https.sh"
  [ "$status" -eq 0 ]
  run grep -F "${_ACG_STATE_DIR}/k3s-hostinger/argocd-browser-https-tls/fullchain.crt" "${_ACG_STATE_DIR}/bin/argocd-browser-https.sh"
  [ "$status" -eq 0 ]
  run grep -F "${_ACG_STATE_DIR}/k3s-hostinger/argocd-browser-https-tls/tls.key" "${_ACG_STATE_DIR}/bin/argocd-browser-https.sh"
  [ "$status" -eq 0 ]
  run grep -F -- 'svc/istio-ingressgateway' "${_ACG_STATE_DIR}/bin/keycloak-browser-http.sh"
  [ "$status" -eq 0 ]
  run grep -F -- 'NAMESPACE=istio-system' "${_ACG_STATE_DIR}/bin/keycloak-browser-http.sh"
  [ "$status" -eq 0 ]
  run grep -F -- 'CONTEXT=k3d-k3d-cluster' "${_ACG_STATE_DIR}/bin/keycloak-browser-http.sh"
  [ "$status" -eq 0 ]
  run grep -F -- 'LOCAL_PORT=18080' "${_ACG_STATE_DIR}/bin/keycloak-browser-http.sh"
  [ "$status" -eq 0 ]
  run grep -F -- 'REMOTE_PORT=80' "${_ACG_STATE_DIR}/bin/keycloak-browser-http.sh"
  [ "$status" -eq 0 ]
  run grep -F -- 'ADDRESS=127.0.0.1' "${_ACG_STATE_DIR}/bin/keycloak-browser-http.sh"
  [ "$status" -eq 0 ]
  run grep -F -- 'http://keycloak.shopping-cart.local/health/ready' "${_ACG_STATE_DIR}/bin/keycloak-browser-http.sh"
  [ "$status" -eq 0 ]
  run python3 -c 'import plistlib,sys; d=plistlib.load(open(sys.argv[1], "rb")); assert d["Label"] == sys.argv[2]; assert d["ProgramArguments"][-1] and __import__("os").path.isfile(d["ProgramArguments"][-1])' "${HOME}/Library/LaunchAgents/com.k3d-manager.browser.argocd-https.plist" com.k3d-manager.browser.argocd-https
  [ "$status" -eq 0 ]
  run python3 -c 'import plistlib,sys; d=plistlib.load(open(sys.argv[1], "rb")); assert d["Label"] == sys.argv[2]; assert __import__("os").path.isfile(d["ProgramArguments"][-1])' "${HOME}/Library/LaunchAgents/com.k3d-manager.browser.keycloak-http.plist" com.k3d-manager.browser.keycloak-http
  [ "$status" -eq 0 ]
  run python3 -c 'import plistlib,sys; d=plistlib.load(open(sys.argv[1], "rb")); assert "UserName" not in d' "${HOME}/Library/LaunchAgents/com.k3d-manager.browser.argocd-https.plist"
  [ "$status" -eq 0 ]
  run python3 -c 'import plistlib,sys; d=plistlib.load(open(sys.argv[1], "rb")); assert "UserName" not in d' "${HOME}/Library/LaunchAgents/com.k3d-manager.browser.keycloak-http.plist"
  [ "$status" -eq 0 ]
  run python3 -c 'import plistlib,sys; d=plistlib.load(open(sys.argv[1], "rb")); assert d["Label"] == sys.argv[2]; assert __import__("os").path.isfile(d["ProgramArguments"][-1]); assert "UserName" not in d' "${HOME}/Library/LaunchAgents/com.k3d-manager.browser.hostinger-frontend-http.plist" com.k3d-manager.browser.hostinger-frontend-http
  [ "$status" -eq 0 ]
  run grep -Eq '_attempt\s*<=\s*30' "${_ACG_STATE_DIR}/bin/argocd-port-forward.sh"
  [ "$status" -eq 0 ]
  run grep -F 'RESTART_DELAY=2' "${_ACG_STATE_DIR}/bin/argocd-port-forward.sh"
  [ "$status" -eq 0 ]
  run grep -F 'LOCK_DIR=' "${_ACG_STATE_DIR}/bin/argocd-port-forward.sh"
  [ "$status" -eq 0 ]
  run grep -F '_acquire_lock' "${_ACG_STATE_DIR}/bin/argocd-port-forward.sh"
  [ "$status" -eq 0 ]
  run grep -F '_pf_alive()' "${_ACG_STATE_DIR}/bin/argocd-port-forward.sh"
  [ "$status" -eq 0 ]
  run grep -Eq '! _pf_alive' "${_ACG_STATE_DIR}/bin/argocd-port-forward.sh"
  [ "$status" -eq 0 ]
  run grep -Eq '_pf_alive &&' "${_ACG_STATE_DIR}/bin/argocd-port-forward.sh"
  [ "$status" -eq 0 ]
  run grep -F -- 'svc/keycloak' "${_ACG_STATE_DIR}/bin/keycloak-port-forward.sh"
  [ "$status" -eq 0 ]
  run grep -F -- '8880:http' "${_ACG_STATE_DIR}/bin/keycloak-port-forward.sh"
  [ "$status" -eq 0 ]
  run grep -F -- '8880:8080' "${_ACG_STATE_DIR}/bin/keycloak-port-forward.sh"
  [ "$status" -ne 0 ]
  run grep -F -- '127.0.0.1:8880/realms/master' "${_ACG_STATE_DIR}/bin/keycloak-port-forward.sh"
  [ "$status" -eq 0 ]
  run grep -F 'tunnel' "${HOME}/Library/LaunchAgents/com.k3d-manager.cloudflare-tunnel.plist"
  [ "$status" -eq 0 ]
  run grep -F 'services stop cloudflared' "${BATS_TEST_TMPDIR}/restart.log"
  [ "$status" -eq 0 ]
  run grep -Fx -- 'ADDRESS=127.0.0.2' "${_ACG_STATE_DIR}/bin/frontend-browser-http.sh"
  [ "$status" -eq 0 ]
  run grep -Fx -- 'CONTEXT=ubuntu-hostinger' "${_ACG_STATE_DIR}/bin/frontend-browser-http.sh"
  [ "$status" -eq 0 ]
  run grep -Fx -- 'HEALTHZ_URL=http://127.0.0.2:18082/healthz' "${_ACG_STATE_DIR}/bin/frontend-browser-http.sh"
  [ "$status" -eq 0 ]
  run grep -F -- 'com.k3d-manager.grafana-port-forward.sh' "${HOME}/Library/LaunchAgents/com.k3d-manager.grafana-port-forward.plist"
  [ "$status" -eq 0 ]
  run grep -F -- 'svc/kube-prometheus-stack-grafana' "${HOME}/Library/LaunchAgents/com.k3d-manager.grafana-port-forward.sh"
  [ "$status" -eq 0 ]
  run grep -F -- '/api/health' "${HOME}/Library/LaunchAgents/com.k3d-manager.grafana-port-forward.sh"
  [ "$status" -eq 0 ]
  run grep -F -- 'K3DM_PF_HEALTH_TIMEOUT:-8' "${HOME}/Library/LaunchAgents/com.k3d-manager.grafana-port-forward.sh"
  [ "$status" -eq 0 ]
  run grep -F -- 'K3DM_PF_HEALTH_THRESHOLD:-3' "${HOME}/Library/LaunchAgents/com.k3d-manager.grafana-port-forward.sh"
  [ "$status" -eq 0 ]
  run grep -Eq -- '--max-time "\$\{_health_timeout\}"' "${HOME}/Library/LaunchAgents/com.k3d-manager.grafana-port-forward.sh"
  [ "$status" -eq 0 ]
  run grep -Eq -- '_fails >= _health_threshold' "${HOME}/Library/LaunchAgents/com.k3d-manager.grafana-port-forward.sh"
  [ "$status" -eq 0 ]
  run grep -c -- '--max-time 3' "${HOME}/Library/LaunchAgents/com.k3d-manager.grafana-port-forward.sh"
  [ "$output" = "0" ]
  run grep -F -- 'com.k3d-manager.pushgateway-port-forward.sh' "${HOME}/Library/LaunchAgents/com.k3d-manager.pushgateway-port-forward.plist"
  [ "$status" -eq 0 ]
  run grep -F -- 'svc/prometheus-pushgateway' "${HOME}/Library/LaunchAgents/com.k3d-manager.pushgateway-port-forward.sh"
  [ "$status" -eq 0 ]
  run grep -F -- "$(command -v kubectl)" "${HOME}/Library/LaunchAgents/com.k3d-manager.vault-port-forward.plist"
  [ "$status" -eq 0 ]
  run grep -F -- "${HOME}" "${HOME}/Library/LaunchAgents/com.k3d-manager.vault-port-forward.plist"
  [ "$status" -eq 0 ]

  run cat "${BATS_TEST_TMPDIR}/restart.log"
  [ "$status" -eq 0 ]
  [[ "${output}" == *"kill 69478"* ]]
  [[ "${output}" == *"kill -9 69478"* ]]
  [[ "${output}" == *"kill 79479"* ]]
  [[ "${output}" == *"kill -9 79479"* ]]
  [[ "${output}" == *"kill 41517"* ]]
  [[ "${output}" == *"kill 51518"* ]]
  [[ "${output}" == *"com.k3d-manager.argocd-port-forward"* ]]
  [[ "${output}" == *"com.k3d-manager.keycloak-port-forward"* ]]
  [[ "${output}" == *"com.k3d-manager.cloudflare-tunnel"* ]]
  [[ "${output}" == *"com.k3d-manager.browser.argocd-https ${HOME}/Library/LaunchAgents/com.k3d-manager.browser.argocd-https.plist user"* ]]
  [[ "${output}" == *"com.k3d-manager.browser.keycloak-http ${HOME}/Library/LaunchAgents/com.k3d-manager.browser.keycloak-http.plist user"* ]]
  [[ "${output}" == *"com.k3d-manager.browser.hostinger-frontend-http ${HOME}/Library/LaunchAgents/com.k3d-manager.browser.hostinger-frontend-http.plist user"* ]]
  local browser_line cloudflare_line
  browser_line="$(grep -nF "com.k3d-manager.browser.argocd-https " "${BATS_TEST_TMPDIR}/restart.log" | cut -d: -f1)"
  cloudflare_line="$(grep -nF "com.k3d-manager.cloudflare-tunnel " "${BATS_TEST_TMPDIR}/restart.log" | cut -d: -f1)"
  [ "${browser_line}" -lt "${cloudflare_line}" ]
  [[ "${output}" == *"com.k3d-manager.vault-port-forward"* ]]

  cp "${_ACG_STATE_DIR}/k3s-hostinger/argocd-browser-https-tls/fullchain.crt" "${BATS_TEST_TMPDIR}/cert.before"
  cp "${_ACG_STATE_DIR}/k3s-hostinger/argocd-browser-https-tls/tls.key" "${BATS_TEST_TMPDIR}/key.before"
  _argocd_issue_browser_tls_material() { printf '%s\n' called >> "${BATS_TEST_TMPDIR}/issuer.log"; exit 1; }
  run _hostinger_refresh_access_layer
  [ "$status" -eq 0 ]
  [ ! -e "${BATS_TEST_TMPDIR}/issuer.log" ]
  cmp -s "${BATS_TEST_TMPDIR}/cert.before" "${_ACG_STATE_DIR}/k3s-hostinger/argocd-browser-https-tls/fullchain.crt"
  cmp -s "${BATS_TEST_TMPDIR}/key.before" "${_ACG_STATE_DIR}/k3s-hostinger/argocd-browser-https-tls/tls.key"

  rm -f "${_ACG_STATE_DIR}/k3s-hostinger/argocd-browser-https-tls/fullchain.crt" "${_ACG_STATE_DIR}/k3s-hostinger/argocd-browser-https-tls/tls.key"
  run _hostinger_refresh_access_layer
  [ "$status" -eq 0 ]
  grep -Fq 'ArgoCD browser HTTPS listener: failed to issue TLS material' "${BATS_TEST_TMPDIR}/warnings.log"
  grep -Fq 'com.k3d-manager.cloudflare-tunnel' "${BATS_TEST_TMPDIR}/restart.log"

  _hostinger_write_frontend_browser_plist() {
    [[ "$4" != "com.k3d-manager.browser.keycloak-http" ]] || return 1
    local plist_tmp="$1" wrapper="$2" log_file="$3" label="$4"
    mkdir -p "$(dirname "$plist_tmp")"
    printf '<plist><dict><key>Label</key><string>%s</string><key>ProgramArguments</key><array><string>/bin/bash</string><string>%s</string></array></dict></plist>\n' "$label" "$wrapper" > "$plist_tmp"
  }
  rm -f "${HOME}/Library/LaunchAgents/com.k3d-manager.browser.keycloak-http.plist"
  run _hostinger_refresh_access_layer
  [ "$status" -ne 0 ]
  [[ "$output" == *"com.k3d-manager.browser.keycloak-http"* ]]
  run grep -F 'cloudflared' "${BATS_TEST_TMPDIR}/restart.log"
  [ "$status" -eq 0 ]
}

setup_hostinger_browser_correction() {
  local real_home="${HOME}"
  HOME="${BATS_TEST_TMPDIR}/home"
  [ "${HOME}" != "${real_home}" ]
  [[ "${HOME}" == "${BATS_TEST_TMPDIR}/"* ]]
  _ACG_STATE_DIR="${BATS_TEST_TMPDIR}/state"
  SCRIPT_DIR="${BATS_TEST_TMPDIR}/scripts"
  ARGOCD_BROWSER_TLS_DIR="${_ACG_STATE_DIR}/tls"
  ARGOCD_BROWSER_TLS_CERT_FILE="${ARGOCD_BROWSER_TLS_DIR}/fullchain.crt"
  ARGOCD_BROWSER_TLS_KEY_FILE="${ARGOCD_BROWSER_TLS_DIR}/tls.key"
  mkdir -p "${HOME}/Library/LaunchAgents" "${_ACG_STATE_DIR}/bin" "${_ACG_STATE_DIR}/logs" "${SCRIPT_DIR}/lib" "${SCRIPT_DIR}/plugins" "${SCRIPT_DIR}/etc/hostinger"
  cp "${REPO_ROOT}/scripts/lib/provider.sh" "${SCRIPT_DIR}/lib/provider.sh"
  cp "${REPO_ROOT}/scripts/lib/hub_host_ip.sh" "${SCRIPT_DIR}/lib/hub_host_ip.sh"
  : > "${SCRIPT_DIR}/plugins/shopping_cart.sh"
  : > "${SCRIPT_DIR}/etc/hostinger/vars.sh"
  source "${REPO_ROOT}/scripts/lib/providers/k3s-hostinger.sh"
  uname() { printf '%s\n' Darwin; }
  # Hub current-context captured on m5-air.local, 2026-11-05; alternate contexts are synthetic.
  kubectl() {
    if [[ "$*" == 'config current-context' ]]; then
      printf '%s\n' "${fixture_context}"
      return 0
    fi
    return 1
  }
  _info() { :; }
  _warn() { printf '%s\n' "$*" >> "${BATS_TEST_TMPDIR}/warnings.log"; }
  _run_command() {
    [[ "$*" == '--quiet --soft -- kubectl config current-context' ]] || return 1
    kubectl config current-context
  }
  _hostinger_load_argocd_plugin() { :; }
  _hostinger_write_argocd_port_forward_wrapper() { :; }
  _hostinger_write_keycloak_port_forward_wrapper() { :; }
  _hostinger_write_frontend_browser_wrapper() { : > "$1"; }
  _hostinger_write_monitoring_port_forward_plist() { :; }
  _hostinger_clear_matching_processes() { :; }
  _hostinger_clear_port_listeners() { :; }
  _hostinger_restart_launchd() { :; }
  _hostinger_restart_cloudflared() { printf '%s\n' restarted >> "${BATS_TEST_TMPDIR}/cloudflared.log"; }
  _argocd_issue_browser_tls_material() { printf '%s\n' "$1" >> "${BATS_TEST_TMPDIR}/issuer.log"; }
  _argocd_write_browser_https_wrapper() { : > "$1"; }
  _argocd_write_port_forward_wrapper() { : > "$1"; }
  fixture_context=k3d-k3d-cluster
}

@test "correction: TLS issuance requires the hub context" {
  setup_hostinger_browser_correction
  fixture_context=ubuntu-hostinger
  run _hostinger_refresh_access_layer
  [ "$status" -eq 0 ]
  [ ! -e "${BATS_TEST_TMPDIR}/issuer.log" ]
  grep -Fq 'ArgoCD browser HTTPS listener' "${BATS_TEST_TMPDIR}/warnings.log"
  grep -Fq 'ubuntu-hostinger' "${BATS_TEST_TMPDIR}/warnings.log"
  fixture_context=k3d-k3d-cluster
  run _hostinger_refresh_access_layer
  [ "$status" -eq 0 ]
  [ "$(cat "${BATS_TEST_TMPDIR}/issuer.log")" = "${ARGOCD_BROWSER_TLS_DIR}" ]
}

@test "correction: exiting TLS issuer still permits cloudflared restart" {
  setup_hostinger_browser_correction
  _argocd_issue_browser_tls_material() { exit 1; }
  run _hostinger_refresh_access_layer
  [ "$status" -eq 0 ]
  grep -Fq 'ArgoCD browser HTTPS listener' "${BATS_TEST_TMPDIR}/warnings.log"
  [ -s "${BATS_TEST_TMPDIR}/cloudflared.log" ]
}

@test "correction: exiting ArgoCD browser wrapper writer still permits cloudflared restart" {
  setup_hostinger_browser_correction
  _argocd_write_browser_https_wrapper() { exit 1; }
  run _hostinger_refresh_access_layer
  [ "$status" -ne 0 ]
  grep -Fq 'ArgoCD browser HTTPS listener' "${BATS_TEST_TMPDIR}/warnings.log"
  [ -s "${BATS_TEST_TMPDIR}/cloudflared.log" ]
}

@test "correction: exiting Keycloak browser wrapper writer still permits cloudflared restart" {
  setup_hostinger_browser_correction
  _argocd_write_port_forward_wrapper() { exit 1; }
  run _hostinger_refresh_access_layer
  [ "$status" -ne 0 ]
  grep -Fq 'com.k3d-manager.browser.keycloak-http' "${BATS_TEST_TMPDIR}/warnings.log"
  [ -s "${BATS_TEST_TMPDIR}/cloudflared.log" ]
}

@test "_hostinger_restart_launchd keeps silently skipping optional missing agents" {
  source "${REPO_ROOT}/scripts/lib/providers/k3s-hostinger.sh"
  run _hostinger_restart_launchd "com.k3d-manager.optional-agent" "${BATS_TEST_TMPDIR}/missing.plist" user
  [ "$status" -eq 0 ]
}

@test "_hostinger_reconcile_vault_cluster_store bootstraps vault-backend when ESO is present" {
  source "${REPO_ROOT}/scripts/lib/providers/k3s-hostinger.sh"

  kubectl() {
    case "$*" in
      --context\ ubuntu-hostinger\ get\ crd\ clustersecretstores.external-secrets.io)
        return 0
        ;;
      --context\ ubuntu-hostinger\ -n\ secrets\ get\ deploy\ external-secrets)
        return 0
        ;;
      *)
        return 1
        ;;
    esac
  }

  _hostinger_require_host() {
    printf '%s\n' "2.25.146.252"
  }

  _setup_vault_bridge() {
    printf '%s\n' "setup-bridge" >> "${BATS_TEST_TMPDIR}/hostinger-css.log"
  }

  shopping_cart_create_vault_bridge() {
    printf '%s\n' "create-bridge-svc" >> "${BATS_TEST_TMPDIR}/hostinger-css.log"
  }

  shopping_cart_apply_vault_token_and_cluster_secret_store() {
    printf '%s\n' "bootstrap-css" >> "${BATS_TEST_TMPDIR}/hostinger-css.log"
  }

  _info() {
    :
  }

  _hostinger_reconcile_vault_cluster_store

  run cat "${BATS_TEST_TMPDIR}/hostinger-css.log"
  [ "$status" -eq 0 ]
  [[ "${output}" == *"setup-bridge"* ]]
  [[ "${output}" == *"create-bridge-svc"* ]]
  [[ "${output}" == *"bootstrap-css"* ]]
}

@test "_provider_k3d_exec is defined" {
  source "${PROVIDERS_DIR}/k3d.sh"
  declare -f "_provider_k3d_exec" >/dev/null
}

@test "_provider_k3d_cluster_exists is defined" {
  source "${PROVIDERS_DIR}/k3d.sh"
  declare -f "_provider_k3d_cluster_exists" >/dev/null
}

@test "_provider_k3d_list_clusters is defined" {
  source "${PROVIDERS_DIR}/k3d.sh"
  declare -f "_provider_k3d_list_clusters" >/dev/null
}

@test "_provider_k3d_apply_cluster_config is defined" {
  source "${PROVIDERS_DIR}/k3d.sh"
  declare -f "_provider_k3d_apply_cluster_config" >/dev/null
}

@test "_provider_k3d_install is defined" {
  source "${PROVIDERS_DIR}/k3d.sh"
  declare -f "_provider_k3d_install" >/dev/null
}

@test "_provider_k3d_create_cluster is defined" {
  source "${PROVIDERS_DIR}/k3d.sh"
  declare -f "_provider_k3d_create_cluster" >/dev/null
}

@test "_provider_k3d_destroy_cluster is defined" {
  source "${PROVIDERS_DIR}/k3d.sh"
  declare -f "_provider_k3d_destroy_cluster" >/dev/null
}

@test "_provider_k3d_deploy_cluster is defined" {
  source "${PROVIDERS_DIR}/k3d.sh"
  declare -f "_provider_k3d_deploy_cluster" >/dev/null
}

@test "_provider_k3d_configure_istio is defined" {
  source "${PROVIDERS_DIR}/k3d.sh"
  declare -f "_provider_k3d_configure_istio" >/dev/null
}

@test "_provider_k3d_expose_ingress is defined" {
  source "${PROVIDERS_DIR}/k3d.sh"
  declare -f "_provider_k3d_expose_ingress" >/dev/null
}

# --- K3S Provider Contract ---

@test "_provider_k3s_exec is defined" {
  source "${PROVIDERS_DIR}/k3s.sh"
  declare -f "_provider_k3s_exec" >/dev/null
}

@test "_provider_k3s_cluster_exists is defined" {
  source "${PROVIDERS_DIR}/k3s.sh"
  declare -f "_provider_k3s_cluster_exists" >/dev/null
}

@test "_provider_k3s_list_clusters is defined" {
  source "${PROVIDERS_DIR}/k3s.sh"
  declare -f "_provider_k3s_list_clusters" >/dev/null
}

@test "_provider_k3s_apply_cluster_config is defined" {
  source "${PROVIDERS_DIR}/k3s.sh"
  declare -f "_provider_k3s_apply_cluster_config" >/dev/null
}

@test "_provider_k3s_install is defined" {
  source "${PROVIDERS_DIR}/k3s.sh"
  declare -f "_provider_k3s_install" >/dev/null
}

@test "_provider_k3s_create_cluster is defined" {
  source "${PROVIDERS_DIR}/k3s.sh"
  declare -f "_provider_k3s_create_cluster" >/dev/null
}

@test "_provider_k3s_destroy_cluster is defined" {
  source "${PROVIDERS_DIR}/k3s.sh"
  declare -f "_provider_k3s_destroy_cluster" >/dev/null
}

@test "_provider_k3s_deploy_cluster is defined" {
  source "${PROVIDERS_DIR}/k3s.sh"
  declare -f "_provider_k3s_deploy_cluster" >/dev/null
}

@test "_provider_k3s_configure_istio is defined" {
  source "${PROVIDERS_DIR}/k3s.sh"
  declare -f "_provider_k3s_configure_istio" >/dev/null
}

@test "_provider_k3s_expose_ingress is defined" {
  source "${PROVIDERS_DIR}/k3s.sh"
  declare -f "_provider_k3s_expose_ingress" >/dev/null
}

# --- OrbStack Provider Contract ---

@test "_provider_orbstack_exec is defined" {
  source "${PROVIDERS_DIR}/orbstack.sh"
  declare -f "_provider_orbstack_exec" >/dev/null
}

@test "_provider_orbstack_cluster_exists is defined" {
  source "${PROVIDERS_DIR}/orbstack.sh"
  declare -f "_provider_orbstack_cluster_exists" >/dev/null
}

@test "_provider_orbstack_list_clusters is defined" {
  source "${PROVIDERS_DIR}/orbstack.sh"
  declare -f "_provider_orbstack_list_clusters" >/dev/null
}

@test "_provider_orbstack_apply_cluster_config is defined" {
  source "${PROVIDERS_DIR}/orbstack.sh"
  declare -f "_provider_orbstack_apply_cluster_config" >/dev/null
}

@test "_provider_orbstack_install is defined" {
  source "${PROVIDERS_DIR}/orbstack.sh"
  declare -f "_provider_orbstack_install" >/dev/null
}

@test "_provider_orbstack_create_cluster is defined" {
  source "${PROVIDERS_DIR}/orbstack.sh"
  declare -f "_provider_orbstack_create_cluster" >/dev/null
}

@test "_provider_orbstack_destroy_cluster is defined" {
  source "${PROVIDERS_DIR}/orbstack.sh"
  declare -f "_provider_orbstack_destroy_cluster" >/dev/null
}

@test "_provider_orbstack_deploy_cluster is defined" {
  source "${PROVIDERS_DIR}/orbstack.sh"
  declare -f "_provider_orbstack_deploy_cluster" >/dev/null
}

@test "_provider_orbstack_configure_istio is defined" {
  source "${PROVIDERS_DIR}/orbstack.sh"
  declare -f "_provider_orbstack_configure_istio" >/dev/null
}

@test "_provider_orbstack_expose_ingress is defined" {
  source "${PROVIDERS_DIR}/orbstack.sh"
  declare -f "_provider_orbstack_expose_ingress" >/dev/null
}

@test "provider contract: real app-cluster Vault switch stores the limited token" {
  REPO_ROOT="$(cd "${BATS_TEST_DIRNAME}/../../.." && pwd)"
  SCRIPT_DIR="$REPO_ROOT/scripts"; export SCRIPT_DIR
  source "$SCRIPT_DIR/lib/foundation/scripts/lib/system.sh"
  source "$SCRIPT_DIR/lib/core.sh"
  source "$SCRIPT_DIR/plugins/shopping_cart.sh"
  ROOT_TOKEN='contract-root-token'
  NEW_TOKEN='contract-limited-token'
  STUB_BIN="$BATS_TEST_TMPDIR/vault-bin"; mkdir -p "$STUB_BIN"; export STUB_BIN
  cat > "$STUB_BIN/vault" <<'SH'
#!/bin/bash
if [ "$1" = policy ] && [ "$2" = write ] && [ "$3" = app-cluster-reader ] && [ "$4" = - ]; then cat >/dev/null; exit 0; fi
if [ "$1" = token ] && [ "$2" = create ] && [ "$3" = -format=json ] && [ "$4" = -orphan ] && [ "$5" = -policy=app-cluster-reader ] && [ "$6" = -period=768h ]; then printf '{"auth":{"client_token":"%s","accessor":"contract-accessor"}}' "$NEW_TOKEN"; exit 0; fi
if [ "$1" = token ] && [ "$2" = capabilities ] && [ "$#" -eq 3 ]; then case "$3" in secret/data/argocd/admin|secret/data/cosign/signing) echo deny ;; *) echo read ;; esac; exit 0; fi
if [ "$1" = token ] && [ "$2" = lookup ] && [ "$3" = -format=json ] && [ "$#" -eq 3 ]; then printf '{"data":{"id":"%s","policies":["default","app-cluster-reader"],"accessor":"contract-accessor"}}' "$VAULT_TOKEN"; exit 0; fi
if [ "$1" = token ] && [ "$2" = revoke ] && [ "$3" = -self ] && [ "$#" -eq 3 ]; then exit 0; fi
echo usage >&2; exit 127
SH
  chmod +x "$STUB_BIN/vault"
  PATH="$STUB_BIN:$PATH"; export PATH
  ROOT_ENCODED="$(printf '%s' "$ROOT_TOKEN" | base64 | tr -d '\n')"
  kubectl() {
    case "$*" in
      *'get endpoints external-secrets-webhook'*) printf 10.0.0.4 ;;
      *'get externalsecrets.external-secrets.io'*) printf '{"items":[]}' ;;
      *'get secret vault-root'*) printf '%s' "$ROOT_ENCODED" ;;
      *'get secret vault-token'*) printf 'NotFound' >&2; return 1 ;;
      *'create namespace secrets'*) printf 'kind: Namespace\nmetadata:\n  name: secrets\n' ;;
      *'apply'*'-f -'*) cat >/dev/null; printf 'clustersecretstore.external-secrets.io/vault-backend configured\n' ;;
      *'create -f -'*|*'replace -f -'*) cat > "$BATS_TEST_TMPDIR/contract-secret.yaml"; printf 'secret/vault-token created\n' ;;
      *'annotate clustersecretstore'*) printf 'clustersecretstore.external-secrets.io/vault-backend annotated\n' ;;
      *'exec -i vault-0'*)
        while [ "$#" -gt 0 ] && [ "$1" != -- ]; do shift; done
        [ "$#" -gt 0 ] || return 127
        shift
        "$@" ;;
      *) return 0 ;;
    esac
  }
  _info() { :; }; _warn() { :; }
  export ROOT_TOKEN NEW_TOKEN ROOT_ENCODED
  run shopping_cart_apply_vault_token_and_cluster_secret_store
  [ "$status" -eq 0 ] || return 1
  encoded="$(sed -n 's/^  token: //p' "$BATS_TEST_TMPDIR/contract-secret.yaml")"
  [ "$(printf '%s' "$encoded" | base64 -d)" = "$NEW_TOKEN" ] || return 1
  if grep -qF "$ROOT_TOKEN" "$BATS_TEST_TMPDIR/contract-secret.yaml"; then return 1; fi
}

_hostinger_pf_fixture() {
  local fixture="$BATS_TEST_TMPDIR/pf-fixture"
  mkdir -p "${fixture}/bin" "${fixture}/logs" "${fixture}/home/.kube"
  export HOME="${fixture}/home" PATH="${fixture}/bin:${PATH}"
  export PF_FIXTURE="${fixture}"
  cat > "${fixture}/bin/kubectl" <<'STUB'
#!/usr/bin/env bash
case "$*" in
  'config get-contexts ubuntu-hostinger') [[ "$KUBECONFIG" == "${HOME}/.kube/hostinger.config" ]] ;;
  'config get-contexts k3d-k3d-cluster') exit 0 ;;
  'config get-contexts ubuntu-k3s') [[ "$KUBECONFIG" == "${HOME}/.kube/config" ]] ;;
  'config current-context')
    if [[ "$KUBECONFIG" == "${HOME}/.kube/config" ]]; then printf '%s\n' ubuntu-k3s; else printf '\n'; fi
    ;;
  *port-forward*)
    printf '%s|%s\n' "$KUBECONFIG" "$*" >> "${PF_FIXTURE}/kubectl.log"
    printf '%s\n' "$$" >> "${PF_FIXTURE}/pids"
    exec /bin/sleep 60
    ;;
esac
STUB
  cat > "${fixture}/bin/curl" <<'STUB'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "${PF_FIXTURE}/curl.log"
case "${PF_CURL_MODE:-ok}" in
  fail_after_one) [[ "$(wc -l < "${PF_FIXTURE}/curl.log")" -le 1 ]] ;;
  *) exit 0 ;;
esac
STUB
  cat > "${fixture}/bin/lsof" <<'STUB'
#!/usr/bin/env bash
exit 1
STUB
  cat > "${fixture}/bin/sleep" <<'STUB'
#!/usr/bin/env bash
exec /bin/sleep 0.01
STUB
  chmod +x "${fixture}/bin/"*
  SCRIPT_DIR="${REPO_ROOT}/scripts"
  source "${REPO_ROOT}/scripts/lib/providers/k3s-hostinger.sh"
  source "${REPO_ROOT}/scripts/lib/port_forward_wrapper.sh"
  _hostinger_load_argocd_plugin() { :; }
}

_hostinger_pf_start() {
  local script="$1" log="$2" writer="$3"
  "$writer" "$script" "$log" || return 1
  [ "$HOME" = "${PF_FIXTURE}/home" ] || return 1
  [ "$(command -v lsof)" = "${PF_FIXTURE}/bin/lsof" ] || return 1
  grep -Fxq "KUBECTL_BIN=${PF_FIXTURE}/bin/kubectl" "$script" || return 1
  grep -Fxq "CURL_BIN=${PF_FIXTURE}/bin/curl" "$script" || return 1
  env -i HOME="$HOME" PATH="$PATH" PF_FIXTURE="$PF_FIXTURE" PF_CURL_MODE="${PF_CURL_MODE:-ok}" \
    bash "$script" >/dev/null 2>&1 3>&- &
  printf '%s\n' "$!" >> "${PF_FIXTURE}/pids.scripts"
}

_hostinger_pf_stop() {
  local file pid
  for file in "${PF_FIXTURE}/pids.scripts" "${PF_FIXTURE}/pids"; do
    [ -f "$file" ] || continue
    while IFS= read -r pid; do
      kill -9 "$pid" 2>/dev/null || true
    done < "$file"
  done
  wait 2>/dev/null || true
}

teardown() {
  if [ -n "${PF_FIXTURE:-}" ]; then _hostinger_pf_stop; fi
}

_hostinger_pf_wait_lines() {
  local file="$1" want="$2" pattern="${3:-}" try
  for ((try = 0; try < 300; try++)); do
    if [ -f "$file" ] && [ "$(grep -c -- "$pattern" "$file")" -ge "$want" ]; then return 0; fi
    /bin/sleep 0.05
  done
  return 1
}

@test "hostinger frontend wrapper restarts a forward that listens but does not answer" {
  _hostinger_pf_fixture
  export PF_CURL_MODE=fail_after_one
  _hostinger_pf_start "${PF_FIXTURE}/frontend.sh" "${PF_FIXTURE}/logs/frontend.log" _hostinger_write_frontend_browser_wrapper
  _hostinger_pf_wait_lines "${PF_FIXTURE}/kubectl.log" 2
  run kill -0 "$(head -n 1 "${PF_FIXTURE}/pids")"
  [ "$status" -ne 0 ]
}

@test "hostinger frontend wrapper leaves a healthy forward alone" {
  _hostinger_pf_fixture
  _hostinger_pf_start "${PF_FIXTURE}/frontend.sh" "${PF_FIXTURE}/logs/frontend.log" _hostinger_write_frontend_browser_wrapper
  _hostinger_pf_wait_lines "${PF_FIXTURE}/curl.log" 20
  [ "$(wc -l < "${PF_FIXTURE}/kubectl.log")" -eq 1 ]
}

@test "hostinger frontend wrapper keeps its address, service and context" {
  _hostinger_pf_fixture
  _hostinger_pf_start "${PF_FIXTURE}/frontend.sh" "${PF_FIXTURE}/logs/frontend.log" _hostinger_write_frontend_browser_wrapper
  _hostinger_pf_wait_lines "${PF_FIXTURE}/curl.log" 1
  grep -F -- '--context ubuntu-hostinger' "${PF_FIXTURE}/kubectl.log"
  grep -F -- '--address=127.0.0.2' "${PF_FIXTURE}/kubectl.log"
  grep -F -- 'svc/frontend' "${PF_FIXTURE}/kubectl.log"
  grep -F -- '-n shopping-cart-apps' "${PF_FIXTURE}/kubectl.log"
  grep -F -- '18082:80' "${PF_FIXTURE}/kubectl.log"
  grep -F -- 'http://127.0.0.2:18082/healthz' "${PF_FIXTURE}/curl.log"
}

@test "hostinger argocd and keycloak wrappers start and reach the health check" {
  _hostinger_pf_fixture
  _hostinger_pf_start "${PF_FIXTURE}/argocd.sh" "${PF_FIXTURE}/logs/argocd.log" _hostinger_write_argocd_port_forward_wrapper
  _hostinger_pf_start "${PF_FIXTURE}/keycloak.sh" "${PF_FIXTURE}/logs/keycloak.log" _hostinger_write_keycloak_port_forward_wrapper
  _hostinger_pf_wait_lines "${PF_FIXTURE}/logs/argocd.log" 1 'healthz reachable'
  _hostinger_pf_wait_lines "${PF_FIXTURE}/logs/keycloak.log" 1 'healthz reachable'
  grep -E -- 'svc/argocd-server -n cicd 8080:80$' "${PF_FIXTURE}/kubectl.log"
  grep -E -- 'svc/keycloak -n identity 8880:http$' "${PF_FIXTURE}/kubectl.log"
}

@test "hostinger frontend wrapper never uses another cluster" {
  _hostinger_pf_fixture
  _hostinger_pf_start "${PF_FIXTURE}/frontend.sh" "${PF_FIXTURE}/logs/frontend.log" _hostinger_write_frontend_browser_wrapper
  _hostinger_pf_wait_lines "${PF_FIXTURE}/kubectl.log" 1
  run grep -Fvc "${HOME}/.kube/hostinger.config|" "${PF_FIXTURE}/kubectl.log"
  [ "$output" = 0 ]
  run grep -F 'ubuntu-k3s' "${PF_FIXTURE}/kubectl.log"
  [ "$status" -ne 0 ]
}
