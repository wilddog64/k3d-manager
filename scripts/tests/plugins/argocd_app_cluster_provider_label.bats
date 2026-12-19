#!/usr/bin/env bats

setup() {
  source "${BATS_TEST_DIRNAME}/../test_helpers.bash"
  init_test_env
  REPO_ROOT="$(cd "${BATS_TEST_DIRNAME}/../../.." && pwd)"
  SCRIPT_DIR="${REPO_ROOT}/scripts"
  PLUGINS_DIR="${SCRIPT_DIR}/plugins"
  source "${REPO_ROOT}/scripts/plugins/argocd.sh"
  source "${REPO_ROOT}/scripts/lib/providers/k3s-hostinger.sh"
  _HOSTINGER_KUBE_CONTEXT="ubuntu-hostinger"
  ARGOCD_NAMESPACE="cicd"
  ARGOCD_CHART_VERSION="7.8.1"
  _argocd_hub_kubectl_cmd() { printf '%s\n' "kubectl --context k3d-k3d-cluster"; }
  _hostinger_ensure_argocd_manager_sa() { :; }
  _argocd_set_active_app_cluster() { :; }
  _info() { :; }
  _warn() { printf '%s\n' "$*" >&2; }
  _err() { printf '%s\n' "$*" >&2; return 1; }
  kubectl() {
    case "$*" in
      *'config view --raw -o jsonpath='*'server}'*) printf '%s' 'https://203.0.113.10:6443' ;;
      *'config view --raw -o jsonpath='*'certificate-authority-data}'*) printf '%s' "${STUB_CA_DATA-ca-data}" ;;
      *'create token argocd-manager'*) printf '%s' 'hostinger-token' ;;
      *'apply -f '* )
        local file="${*: -1}"
        cp "${file}" "${BATS_TEST_TMPDIR}/rendered-secret.yaml"
        ;;
      *) return 0 ;;
    esac
  }
  unset ARGOCD_APP_CLUSTER_PROVIDER
}

@test "Hostinger registration uses the DNS tunnel endpoint and verified CA" {
  export HOSTINGER_ARGOCD_APP_CLUSTER_INSECURE=true ARGOCD_APP_CLUSTER_INSECURE=true
  register_app_cluster() { printf '%s\n' "${ARGOCD_APP_CLUSTER_SERVER}|${ARGOCD_APP_CLUSTER_INSECURE}|${ARGOCD_APP_CLUSTER_CA_DATA}" > "${BATS_TEST_TMPDIR}/registration.env"; }
  run _hostinger_register_cluster
  [ "$status" -eq 0 ]
  run grep -F 'https://host.k3d.internal:6443|false|ca-data' "${BATS_TEST_TMPDIR}/registration.env"
  [ "$status" -eq 0 ]
}

@test "Hostinger registration refuses an empty CA despite insecure overrides" {
  export HOSTINGER_ARGOCD_APP_CLUSTER_INSECURE=true ARGOCD_APP_CLUSTER_INSECURE=true STUB_CA_DATA=""
  register_app_cluster() { touch "${BATS_TEST_TMPDIR}/register-called"; }
  run _hostinger_register_cluster
  [ "$status" -ne 0 ]
  [ ! -f "${BATS_TEST_TMPDIR}/register-called" ]
}

@test "Hostinger registration passes the correct Vault API host for each bridge mode" {
  local log="$BATS_TEST_TMPDIR/vault-hosts.log"
  configure_vault_app_auth_for_context() { printf '%s\n' "${APP_VAULT_KUBERNETES_HOST}" >> "$log"; }
  unset HUB_VAULT_USE_BRIDGE
  : > "$log"
  run _hostinger_register_cluster
  [ "$status" -eq 0 ]
  export HUB_VAULT_USE_BRIDGE=1
  run _hostinger_register_cluster
  [ "$status" -eq 0 ]
  export HUB_VAULT_USE_BRIDGE=0
  run _hostinger_register_cluster
  [ "$status" -eq 0 ]
  [ "$(sed -n '1p' "$log")" = "https://host.k3d.internal:6443" ]
  [ "$(sed -n '2p' "$log")" = "https://host.k3d.internal:6443" ]
  [ "$(sed -n '3p' "$log")" = "https://kubernetes.default.svc:443" ]
}

@test "hostinger registration sets the k3s-hostinger provider label" {
  run _hostinger_register_cluster
  [ "$status" -eq 0 ]
  run grep -F 'k3d-manager/provider: "k3s-hostinger"' "${BATS_TEST_TMPDIR}/rendered-secret.yaml"
  [ "$status" -eq 0 ]
}

@test "an explicit provider override still wins" {
  export ARGOCD_APP_CLUSTER_PROVIDER="k3s-other"
  run _hostinger_register_cluster
  [ "$status" -eq 0 ]
  run grep -F 'k3d-manager/provider: "k3s-other"' "${BATS_TEST_TMPDIR}/rendered-secret.yaml"
  [ "$status" -eq 0 ]
}

@test "register_app_cluster warns when the provider is unset" {
  ARGOCD_APP_CLUSTER_SECRET_NAME="cluster-test"
  ARGOCD_APP_CLUSTER_NAME="test"
  ARGOCD_APP_CLUSTER_SERVER="https://test.example:6443"
  ARGOCD_APP_CLUSTER_TOKEN="token"
  ARGOCD_APP_CLUSTER_INSECURE="true"
  _kubectl() { :; }
  run register_app_cluster
  [ "$status" -eq 0 ]
  [[ "$output" == *"ARGOCD_APP_CLUSTER_PROVIDER unset"* ]]
  [[ "$output" == *"fall back to generic defaults"* ]]
}

@test "hostinger registration sets the shopping-cart label by default" {
  unset ARGOCD_APP_CLUSTER_SHOPPING_CART
  run _hostinger_register_cluster
  [ "$status" -eq 0 ]
  run grep -E 'k3d-manager/shopping-cart: "true"' "${BATS_TEST_TMPDIR}/rendered-secret.yaml"
  [ "$status" -eq 0 ]
}

@test "an explicit shopping-cart override still wins" {
  export ARGOCD_APP_CLUSTER_SHOPPING_CART="false"
  run _hostinger_register_cluster
  [ "$status" -eq 0 ]
  run grep -E 'k3d-manager/shopping-cart: "false"' "${BATS_TEST_TMPDIR}/rendered-secret.yaml"
  [ "$status" -eq 0 ]
}

@test "register_app_cluster keeps the false shopping-cart default" {
  unset ARGOCD_APP_CLUSTER_SHOPPING_CART
  ARGOCD_APP_CLUSTER_SECRET_NAME="cluster-test"
  ARGOCD_APP_CLUSTER_NAME="test"
  ARGOCD_APP_CLUSTER_SERVER="https://test.example:6443"
  ARGOCD_APP_CLUSTER_TOKEN="token"
  ARGOCD_APP_CLUSTER_INSECURE="true"
  _kubectl() { cp "$rendered" "${BATS_TEST_TMPDIR}/rendered-secret.yaml"; }
  run register_app_cluster
  [ "$status" -eq 0 ]
  run grep -E 'k3d-manager/shopping-cart: "false"' "${BATS_TEST_TMPDIR}/rendered-secret.yaml"
  [ "$status" -eq 0 ]
}

@test "registration defaults the e2e profile to none" {
  ARGOCD_APP_CLUSTER_SECRET_NAME="cluster-test"
  ARGOCD_APP_CLUSTER_NAME="test"
  ARGOCD_APP_CLUSTER_SERVER="https://test.example:6443"
  ARGOCD_APP_CLUSTER_TOKEN="token"
  ARGOCD_APP_CLUSTER_INSECURE="true"
  _kubectl() { cp "$rendered" "${BATS_TEST_TMPDIR}/rendered-secret.yaml"; }
  run register_app_cluster
  [ "$status" -eq 0 ]
  run grep -F 'k3dm.k3d.io/e2e-profile: "none"' "${BATS_TEST_TMPDIR}/rendered-secret.yaml"
  [ "$status" -eq 0 ]
}
