#!/usr/bin/env bats
# shellcheck shell=bash

setup() {
  _info() { :; }
  export -f _info
  export HOME="${BATS_TEST_TMPDIR}"
  REPO_ROOT="$(pwd)"
  SCRIPT_DIR="${REPO_ROOT}/scripts"
  export REPO_ROOT SCRIPT_DIR
  source scripts/lib/system.sh
  source scripts/lib/core.sh
  source scripts/lib/provider.sh
  source "${OBSERVABILITY_SCRIPT:-scripts/plugins/observability.sh}"
}

@test "deploy_observability calls envsubst with \$ARGOCD_NAMESPACE and \$K3D_MANAGER_BRANCH" {
  local envsubst_log kubectl_log
  envsubst_log="${BATS_TEST_TMPDIR}/envsubst.log"
  kubectl_log="${BATS_TEST_TMPDIR}/kubectl.log"
  export ENVSTUB_LOG="${envsubst_log}" KUBE_STUB_LOG="${kubectl_log}"
  export HTPASSWD_STUB_LOG="${BATS_TEST_TMPDIR}/htpasswd.log"
  run bash -c '
    set -e
    REPO_ROOT="$(pwd)"
    SCRIPT_DIR="${REPO_ROOT}/scripts"
    source scripts/lib/system.sh
    source scripts/lib/core.sh
    source scripts/lib/provider.sh
    source scripts/plugins/observability.sh
    envsubst() {
      printf "%s\n" "$*" > "${ENVSTUB_LOG}"
      cat
    }
    _kubectl() {
      case "$*" in
        *"get secret vault-root -n secrets --context k3d-k3d-cluster"*)
          printf "%s" "dG9rZW4="
          ;;
        *"/v1/secret/data/k3d-manager/alertmanager-basic-auth"*)
          cat <<'EOF'
{"data":{"data":{"user":"admin","password":"authpass123"}}}
EOF
          ;;
        *)
          printf "%s\n" "$*" >> "${KUBE_STUB_LOG}"
          ;;
      esac
    }
    curl() {
      case "$*" in
        *"/v1/secret/data/k3d-manager/alertmanager-slack"*)
          printf '{"data":{"data":{"url":"https://hooks.%s"}}}' 'slack.com/services/TEST/HOOK'
          ;;
        *"/v1/secret/data/k3d-manager/alertmanager-basic-auth"*)
          cat <<'EOF'
{"data":{"data":{"user":"admin","password":"authpass123"}}}
EOF
          ;;
        *"/v1/secret/data/k3d-manager/alertmanager"*)
          cat <<'EOF'
{"data":{"data":{"gmail_from":"alerts@example.com","gmail_app_pw":"app-password","sms_gateway":"12345"}}}
EOF
          ;;
        *)
          return 0
          ;;
      esac
    }
    kubectl() {
      printf "%s\n" "$*" >> "${KUBE_STUB_LOG}"
    }
    launchctl() {
      printf "%s\n" "$*" >> "${KUBE_STUB_LOG}"
    }
    htpasswd() {
      cat >/dev/null
      printf "%s\n" "$*" >> "${HTPASSWD_STUB_LOG}"
      printf "admin:\$2y\$12\$abcdefghijklmnopqrstuu0123456789ABCDEFGHIJKLMNOPQRSTU\n"
    }
    _is_mac() { return 0; }
    _observability_seed_grafana_if_absent() { :; }
    _vault_login() { :; }
    _observability_ensure_argocd_servicemonitors() { :; }
    _observability_ensure_apiserver_scrape_timeout() { :; }
    export -f envsubst _kubectl curl kubectl launchctl htpasswd _is_mac _observability_seed_grafana_if_absent _vault_login \
      _observability_ensure_argocd_servicemonitors _observability_ensure_apiserver_scrape_timeout
    export K3D_MANAGER_BRANCH=feature-branch
    deploy_observability
  '
  [ "$status" -eq 0 ]
  [[ -s "${envsubst_log}" ]]
  run cat "${kubectl_log}"
  [ "$status" -eq 0 ]
  [[ "$output" == *"apply -f -"* ]]
  [[ "$output" == *"--context k3d-k3d-cluster -f ${REPO_ROOT}/scripts/etc/argocd/platform-ops/grafana-dashboard-argocd.yaml"* ]]
  [[ "$output" == *"--context k3d-k3d-cluster -f ${REPO_ROOT}/scripts/etc/observability/promtail.yaml"* ]]
  [[ "$output" == *"com.k3d-manager.alertmanager-port-forward"* ]]
  [[ "$output" == *"com.k3d-manager.alertmanager-auth-proxy"* ]]
  [[ -f "${HOME}/.local/share/k3d-manager/alertmanager-basic-auth.env" ]]
  run grep -F "ALERTMANAGER_BASIC_AUTH_USER=admin" "${HOME}/.local/share/k3d-manager/alertmanager-basic-auth.env"
  [ "$status" -eq 0 ]
  run grep -F "ALERTMANAGER_BASIC_AUTH_PASSWORD=authpass123" "${HOME}/.local/share/k3d-manager/alertmanager-basic-auth.env"
  [ "$status" -eq 0 ]
}

@test "deploy_observability_acg retires legacy Applications before applying the cluster matrix" {
  local envsubst_log kubectl_log
  envsubst_log="${BATS_TEST_TMPDIR}/envsubst-acg.log"
  kubectl_log="${BATS_TEST_TMPDIR}/kubectl-acg.log"
  export ENVSTUB_LOG="${envsubst_log}" KUBE_STUB_LOG="${kubectl_log}"
  source scripts/plugins/argocd.sh
  _argocd_retire_legacy_observability_acg_apps() { printf 'retire\n' >> "${KUBE_STUB_LOG}"; }
  _acg_resolve_provider() {
    printf "%s\n" "k3s-hostinger"
  }
  _acg_provider_context() {
    case "$1" in
      k3s-hostinger) printf "%s\n" "ubuntu-hostinger" ;;
      *)             printf "%s\n" "ubuntu-k3s" ;;
    esac
  }
  envsubst() {
    printf "%s\n" "$*" >> "${ENVSTUB_LOG}"
    cat
  }
  _kubectl() {
    case "$*" in
      *"get secret vault-root -n secrets --context k3d-k3d-cluster"*)
        printf "%s" "dG9rZW4="
        ;;
      *"get crd prometheusrules.monitoring.coreos.com"*)
        printf 'True'
        ;;
      *"api-resources --api-group=monitoring.coreos.com"*)
        printf 'prometheuses.monitoring.coreos.com\n'
        ;;
      *)
        printf "%s\n" "$*" >> "${KUBE_STUB_LOG}"
        ;;
    esac
  }
  kubectl() {
    printf "%s\n" "$*" >> "${KUBE_STUB_LOG}"
    case "$*" in
      *"get crd prometheusrules.monitoring.coreos.com"*) printf 'True' ;;
      *"api-resources --api-group=monitoring.coreos.com"*) printf 'prometheuses.monitoring.coreos.com\n' ;;
    esac
  }
  helm() {
    printf "%s\n" "$*" >> "${KUBE_STUB_LOG}"
    return 0
  }
  curl() {
    case "$*" in
      *"/v1/secret/data/k3d-manager/alertmanager-slack"*)
        printf '{"data":{"data":{"url":"https://hooks.%s"}}}' 'slack.com/services/TEST/HOOK'
        ;;
      *"/v1/secret/data/k3d-manager/alertmanager-basic-auth"*)
        cat <<'EOF'
{"data":{"data":{"user":"admin","password":"authpass123"}}}
EOF
        ;;
      *"/v1/secret/data/k3d-manager/alertmanager"*)
        cat <<'EOF'
{"data":{"data":{"gmail_from":"alerts@example.com","gmail_app_pw":"app-password","sms_gateway":"12345"}}}
EOF
        ;;
      *"/v1/secret/data/k3d-manager/prometheus-basic-auth"*)
        cat <<'EOF'
{"data":{"data":{"user":"admin","password_bcrypt":"test_hash"}}}
EOF
        ;;
      *)
        return 0
        ;;
      esac
  }
  launchctl() {
    printf "%s\n" "$*" >> "${KUBE_STUB_LOG}"
  }
  _is_mac() { return 0; }
  export K3DM_ACG_RULES_CRD_ATTEMPTS=1 K3DM_ACG_PROM_DISCOVERY_ATTEMPTS=1
  run deploy_observability_acg
  [ "$status" -eq 0 ]
  [[ -f "${envsubst_log}" ]]
  [[ "$output" == *"Alertmanager config secret applied on ACG (ubuntu-hostinger)"* ]]
  [[ "$output" == *"Prometheus web config secret applied (monitoring/prometheus-web-config on ubuntu-hostinger)"* ]]
  [[ "$output" == *"Alertmanager login credentials ready"* ]]
  [[ "$output" == *"Alertmanager port-forward agent installed"* ]]
  [[ "$output" == *"Alertmanager auth proxy installed"* ]]
  run cat "${envsubst_log}"
  [ "$status" -eq 0 ]
  [[ "$output" == *"\$ARGOCD_NAMESPACE \$K3D_MANAGER_BRANCH"* ]]
  run cat "${kubectl_log}"
  [ "$status" -eq 0 ]
  [[ "$output" == *"--context ubuntu-hostinger -n monitoring get configmap grafana-dashboard-argocd"* ]]
  [[ "$output" == *"--context ubuntu-hostinger -n monitoring delete configmap grafana-dashboard-argocd"* ]]
  [[ "$output" == *"create namespace monitoring --context ubuntu-hostinger --dry-run=client -o yaml"* ]]
  [[ "$output" == *"apply -f -"* ]]
  retire_line="$(grep -n '^retire$' "${kubectl_log}" | cut -d: -f1)"
  apply_line="$(grep -n 'apply -f -' "${kubectl_log}" | head -1 | cut -d: -f1)"
  [ -n "${retire_line}" ] && [ "${retire_line}" -lt "${apply_line}" ]
}

@test "deploy_observability_acg falls back to generated Prometheus config when Vault bootstrap write fails" {
  local kubectl_log
  kubectl_log="${BATS_TEST_TMPDIR}/kubectl-acg-prom-fallback.log"
  export KUBE_STUB_LOG="${kubectl_log}"
  _acg_resolve_provider() {
    printf "%s\n" "k3s-hostinger"
  }
  _acg_provider_context() {
    case "$1" in
      k3s-hostinger) printf "%s\n" "ubuntu-hostinger" ;;
      *)             printf "%s\n" "ubuntu-k3s" ;;
    esac
  }
  envsubst() {
    cat
  }
  _kubectl() {
    case "$*" in
      *"get secret vault-root -n secrets --context k3d-k3d-cluster"*)
        printf "%s" "dG9rZW4="
        ;;
      *"get crd prometheusrules.monitoring.coreos.com"*)
        printf 'True'
        ;;
      *"api-resources --api-group=monitoring.coreos.com"*)
        printf 'prometheuses.monitoring.coreos.com\n'
        ;;
      *)
        printf "%s\n" "$*" >> "${KUBE_STUB_LOG}"
        ;;
    esac
  }
  kubectl() {
    printf "%s\n" "$*" >> "${KUBE_STUB_LOG}"
    case "$*" in
      *"get crd prometheusrules.monitoring.coreos.com"*) printf 'True' ;;
      *"api-resources --api-group=monitoring.coreos.com"*) printf 'prometheuses.monitoring.coreos.com\n' ;;
    esac
  }
  launchctl() {
    printf "%s\n" "$*" >> "${KUBE_STUB_LOG}"
  }
  helm() {
    return 0
  }
  curl() {
    case "$*" in
      *"/v1/secret/data/k3d-manager/alertmanager-slack"*)
        return 22
        ;;
      *"/v1/secret/data/k3d-manager/alertmanager"*)
        return 22
        ;;
      *"--request POST"*"/v1/secret/data/k3d-manager/prometheus-basic-auth"*)
        return 22
        ;;
      *"/v1/secret/data/k3d-manager/prometheus-basic-auth"*)
        return 22
        ;;
      *)
        return 0
        ;;
    esac
  }
  _is_mac() { return 0; }
  _observability_generate_prometheus_basic_auth() {
    _PROM_BASIC_AUTH_PASSWORD="generated-test-password"
    _PROM_BASIC_AUTH_BCRYPT="\$2a\$12\$generated-test-bcrypt"
  }
  export K3DM_ACG_RULES_CRD_ATTEMPTS=1 K3DM_ACG_PROM_DISCOVERY_ATTEMPTS=1
  run deploy_observability_acg
  [ "$status" -eq 0 ]
  [[ "$output" == *"Failed to create Prometheus basic auth secret in Vault — using generated web config for this run"* ]]
  [[ "$output" == *"Prometheus web config secret applied (monitoring/prometheus-web-config on ubuntu-hostinger)"* ]]
  [[ "$output" == *"Alertmanager login credentials ready"* ]]
  [[ "$output" == *"Alertmanager port-forward agent installed"* ]]
  [[ "$output" == *"Alertmanager auth proxy installed"* ]]
  run cat "${kubectl_log}"
  [ "$status" -eq 0 ]
  [[ "$output" == *"create secret generic prometheus-web-config --context ubuntu-hostinger -n monitoring"* ]]
}

@test "legacy ACG retirement preserves the set before stripping each owned finalizer" {
  source scripts/plugins/argocd.sh
  local calls="${BATS_TEST_TMPDIR}/legacy-retirement.log"
  export LEGACY_CALLS="${calls}"
  _kubectl() {
    printf '%s\n' "$*" >> "${LEGACY_CALLS}"
    case "$*" in
      *'get application '*'-o json')
        printf '{"metadata":{"ownerReferences":[{"kind":"ApplicationSet","name":"observability-acg"}]}}\n'
        ;;
      *'get applicationset '*) printf 'applicationset/observability-acg\n' ;;
    esac
  }
  run _argocd_retire_legacy_observability_acg_apps
  [ "${status}" -eq 0 ]
  patch_line="$(grep -n 'patch applicationset observability-acg' "${calls}" | cut -d: -f1)"
  first_finalizer="$(grep -n 'patch application/acg-kube-prometheus-stack' "${calls}" | cut -d: -f1)"
  last_finalizer="$(grep -n 'patch application/acg-trivy-operator' "${calls}" | cut -d: -f1)"
  [ "${patch_line}" -lt "${first_finalizer}" ]
  [ "${first_finalizer}" -lt "${last_finalizer}" ]
}

@test "legacy ACG finalizer failure returns nonzero" {
  source scripts/plugins/argocd.sh
  _kubectl() {
    case "$*" in
      *'get application '*'-o json') printf '{"metadata":{"ownerReferences":[{"kind":"ApplicationSet","name":"observability-acg"}]}}\n' ;;
      *'get applicationset '*) return 0 ;;
      *'patch application/acg-kube-prometheus-stack'*) return 1 ;;
      *) return 0 ;;
    esac
  }
  run _argocd_retire_legacy_observability_acg_apps
  [ "${status}" -ne 0 ]
}

@test "legacy ACG retirement is a no-op when no owned Applications exist" {
  source scripts/plugins/argocd.sh
  export LEGACY_CALLS="${BATS_TEST_TMPDIR}/legacy-none.log"
  _kubectl() {
    printf '%s\n' "$*" >> "${LEGACY_CALLS}"
    printf '%s\n' 'Error from server (NotFound)' >&2
    return 1
  }
  run _argocd_retire_legacy_observability_acg_apps
  [ "${status}" -eq 0 ]
  run grep -E 'patch application(set)?' "${LEGACY_CALLS}"
  [ "${status}" -ne 0 ]
}

@test "deploy_observability_acg does not apply the set after retirement fails" {
  source scripts/plugins/argocd.sh
  export APPLY_MARKER="${BATS_TEST_TMPDIR}/acg-apply-marker"
  _observability_acg_context() { printf 'ubuntu-hostinger\n'; }
  _argocd_retire_legacy_observability_acg_apps() { return 1; }
  envsubst() { touch "${APPLY_MARKER}"; cat; }
  _kubectl() { touch "${APPLY_MARKER}"; return 0; }
  run deploy_observability_acg
  [ "${status}" -ne 0 ]
  [ ! -e "${APPLY_MARKER}" ]
}

@test "observability exposes alertmanager login proxy and make targets" {
  run grep -nF '19093:9093' scripts/etc/launchd/com.k3d-manager.alertmanager-port-forward.plist.tmpl
  [ "$status" -eq 0 ]

  run grep -nF 'com.k3d-manager.alertmanager-auth-proxy' scripts/etc/launchd/com.k3d-manager.alertmanager-auth-proxy.plist.tmpl
  [ "$status" -eq 0 ]

  run grep -nF 'ALERTMANAGER_BASIC_AUTH_PASSWORD' scripts/plugins/observability.sh
  [ "$status" -eq 0 ]

  run grep -nF 'install-alertmanager-auth-proxy' Makefile
  [ "$status" -eq 0 ]

  run grep -nF 'uninstall-alertmanager-auth-proxy' Makefile
  [ "$status" -eq 0 ]
}

@test "observability restores alertmanager access layer when local agents are missing" {
  local calls_log
  calls_log="${BATS_TEST_TMPDIR}/alertmanager-restore.log"
  export CALLS_LOG="${calls_log}"
  run bash -c '
    set -e
    REPO_ROOT="$(pwd)"
    SCRIPT_DIR="${REPO_ROOT}/scripts"
    source scripts/lib/system.sh
    source scripts/lib/core.sh
    source scripts/lib/provider.sh
    source scripts/plugins/observability.sh
    _is_mac() { return 0; }
    command() { builtin command "$@"; }
    launchctl() { return 0; }
    kubectl() { return 0; }
    _observability_port_listening() { return 1; }
    _observability_wait_for_port() {
      printf "wait:%s\n" "$1" >> "${CALLS_LOG}"
    }
    _observability_ensure_alertmanager_login() {
      printf "login\n" >> "${CALLS_LOG}"
    }
    _observability_install_alertmanager_port_forward() {
      printf "port-forward\n" >> "${CALLS_LOG}"
    }
    _observability_install_alertmanager_auth_proxy() {
      printf "auth-proxy\n" >> "${CALLS_LOG}"
    }
    export -f _is_mac launchctl kubectl _observability_port_listening \
      _observability_wait_for_port \
      _observability_ensure_alertmanager_login \
      _observability_install_alertmanager_port_forward \
      _observability_install_alertmanager_auth_proxy
    _observability_restore_alertmanager_access_layer
  '
  [ "$status" -eq 0 ]
  run cat "${calls_log}"
  [ "$status" -eq 0 ]
  [[ "$output" == *"login"* ]]
  [[ "$output" == *"port-forward"* ]]
  [[ "$output" == *"auth-proxy"* ]]
  [[ "$output" == *"wait:19093"* ]]
  [[ "$output" == *"wait:9093"* ]]
}

@test "prometheus auth proxy keeps the public and raw backend ports separate" {
  run sed -n '1,80p' scripts/etc/launchd/com.k3d-manager.prometheus-port-forward.plist.tmpl
  [ "$status" -eq 0 ]
  [[ "$output" == *"19091:9090"* ]]

  run sed -n '1,100p' scripts/etc/launchd/com.k3d-manager.prometheus-auth-proxy.plist.tmpl
  [ "$status" -eq 0 ]
  [[ "$output" == *"com.k3d-manager.prometheus-auth-proxy"* ]]
  [[ "$output" == *"127.0.0.1:19090"* ]]
}

@test "prometheus login writes protected credentials without printing the password" {
  local auth_file mode
  run bash -c '
    REPO_ROOT="$(pwd)"
    SCRIPT_DIR="${REPO_ROOT}/scripts"
    source scripts/lib/system.sh
    source scripts/lib/core.sh
    source scripts/lib/provider.sh
    source scripts/plugins/observability.sh
    _kubectl() { printf "%s" "dG9rZW4="; }
    curl() {
      printf "%s\\n" "{\"data\":{\"data\":{\"user\":\"admin\",\"password\":\"prometheus-sentinel\"}}}"
    }
    _observability_ensure_prometheus_login
  '
  [ "$status" -eq 0 ]
  [[ "$output" != *"prometheus-sentinel"* ]]
  auth_file="${HOME}/.local/share/k3d-manager/prometheus-basic-auth.env"
  [[ -f "${auth_file}" ]]
  local contents
  contents="$(<"${auth_file}")"
  [[ "$contents" == *"PROMETHEUS_BASIC_AUTH_USER=admin"* ]]
  [[ "$contents" == *"PROMETHEUS_BASIC_AUTH_PASSWORD=prometheus-sentinel"* ]]
  mode="$(python3 -c 'import os, stat, sys; print(format(stat.S_IMODE(os.stat(sys.argv[1]).st_mode), "o"))' "${auth_file}")"
  [ "$mode" -eq 600 ]
}

@test "prometheus auth proxy skips unreadable Vault credentials and missing auth files" {
  local calls_log auth_file
  calls_log="${BATS_TEST_TMPDIR}/prometheus-launchctl.log"
  auth_file="${HOME}/.local/share/k3d-manager/prometheus-basic-auth.env"
  export CALLS_LOG="${calls_log}"
  run bash -c '
    REPO_ROOT="$(pwd)"
    SCRIPT_DIR="${REPO_ROOT}/scripts"
    source scripts/lib/system.sh
    source scripts/lib/core.sh
    source scripts/lib/provider.sh
    source scripts/plugins/observability.sh
    _kubectl() { printf "%s" "dG9rZW4="; }
    curl() { return 22; }
    _is_mac() { return 0; }
    launchctl() { printf "%s\\n" "$*" >> "${CALLS_LOG}"; }
    _observability_ensure_prometheus_login
    _observability_install_prometheus_auth_proxy
  '
  [ "$status" -eq 0 ]
  [[ "$output" == *"Prometheus Vault credentials unreadable"* ]]
  [[ "$output" == *"Prometheus auth file missing"* ]]
  run test -f "${auth_file}"
  [ "$status" -ne 0 ]
  run test -e "${calls_log}"
  [ "$status" -ne 0 ]
}

@test "prometheus auth proxy bootout precedes bootstrap" {
  local auth_file calls_log
  auth_file="${HOME}/.local/share/k3d-manager/prometheus-basic-auth.env"
  calls_log="${BATS_TEST_TMPDIR}/prometheus-launchctl-order.log"
  mkdir -p "$(dirname "${auth_file}")"
  printf '%s\n' 'PROMETHEUS_BASIC_AUTH_USER=admin' > "${auth_file}"
  printf '%s\n' 'PROMETHEUS_BASIC_AUTH_PASSWORD=test-password' >> "${auth_file}"
  chmod 600 "${auth_file}"
  export CALLS_LOG="${calls_log}"
  run bash -c '
    REPO_ROOT="$(pwd)"
    SCRIPT_DIR="${REPO_ROOT}/scripts"
    source scripts/lib/system.sh
    source scripts/lib/core.sh
    source scripts/lib/provider.sh
    source scripts/plugins/observability.sh
    _is_mac() { return 0; }
    launchctl() { printf "%s\\n" "$*" >> "${CALLS_LOG}"; }
    _observability_install_prometheus_auth_proxy
  '
  [ "$status" -eq 0 ]
  run sed -n '1p' "${calls_log}"
  [ "$status" -eq 0 ]
  [[ "$output" == *"bootout"* ]]
  run sed -n '2p' "${calls_log}"
  [ "$status" -eq 0 ]
  [[ "$output" == *"bootstrap"* ]]
}

@test "trivy_scan_report calls kubectl get vulnerabilityreports -A for Hub context" {
  local kubectl_log
  kubectl_log="${BATS_TEST_TMPDIR}/kubectl-trivy-hub.log"
  export KUBE_STUB_LOG="${kubectl_log}"
  run bash -c '
    REPO_ROOT="$(pwd)"
    SCRIPT_DIR="${REPO_ROOT}/scripts"
    source scripts/lib/system.sh
    source scripts/lib/core.sh
    source scripts/lib/provider.sh
    source scripts/plugins/observability.sh
    _acg_resolve_provider() {
      printf "%s\n" "k3s-aws"
    }
    _acg_provider_context() {
      case "$1" in
        k3s-aws) printf "%s\n" "ubuntu-k3s" ;;
        *)       printf "%s\n" "ubuntu-k3s" ;;
      esac
    }
    _kubectl() {
      printf "%s\n" "$*" >> "${KUBE_STUB_LOG}"
    }
    kubectl() {
      printf "%s\n" "$*" >> "${KUBE_STUB_LOG}"
    }
    export -f _acg_resolve_provider _acg_provider_context _kubectl kubectl
    trivy_scan_report
  '
  [ "$status" -eq 0 ]
  run cat "${kubectl_log}"
  [ "$status" -eq 0 ]
  [[ "$output" == *"get vulnerabilityreports -A --no-headers"* ]]
}

@test "trivy_scan_report prints an explicit no-report note when empty" {
  local kubectl_log
  kubectl_log="${BATS_TEST_TMPDIR}/kubectl-trivy-empty.log"
  export KUBE_STUB_LOG="${kubectl_log}"
  run bash -c '
    REPO_ROOT="$(pwd)"
    SCRIPT_DIR="${REPO_ROOT}/scripts"
    source scripts/lib/system.sh
    source scripts/lib/core.sh
    source scripts/lib/provider.sh
    source scripts/plugins/observability.sh
    _acg_resolve_provider() {
      printf "%s\n" "k3s-aws"
    }
    _acg_provider_context() {
      case "$1" in
        k3s-aws) printf "%s\n" "ubuntu-k3s" ;;
        *)       printf "%s\n" "ubuntu-k3s" ;;
      esac
    }
    _kubectl() {
      if [[ "$*" == *"get vulnerabilityreports -A"* ]]; then
        return 0
      fi
      printf "%s\n" "$*" >> "${KUBE_STUB_LOG}"
    }
    kubectl() {
      if [[ "$*" == *"get vulnerabilityreports -A"* ]]; then
        return 0
      fi
      printf "%s\n" "$*" >> "${KUBE_STUB_LOG}"
    }
    export -f _acg_resolve_provider _acg_provider_context _kubectl kubectl
    trivy_scan_report
  '
  [ "$status" -eq 0 ]
  [[ "$output" == *"VulnerabilityReport summary — Hub:"* ]]
  [[ "$output" == *"(no VulnerabilityReports found)"* ]]
}

@test "trivy_scan_report calls kubectl get vulnerabilityreports -A --context ubuntu-k3s for ACG" {
  local kubectl_log
  kubectl_log="${BATS_TEST_TMPDIR}/kubectl-trivy-acg.log"
  export KUBE_STUB_LOG="${kubectl_log}"
  run bash -c '
    REPO_ROOT="$(pwd)"
    SCRIPT_DIR="${REPO_ROOT}/scripts"
    source scripts/lib/system.sh
    source scripts/lib/core.sh
    source scripts/lib/provider.sh
    source scripts/plugins/observability.sh
    _acg_resolve_provider() {
      printf "%s\n" "k3s-aws"
    }
    _acg_provider_context() {
      case "$1" in
        k3s-aws) printf "%s\n" "ubuntu-k3s" ;;
        *)       printf "%s\n" "ubuntu-k3s" ;;
      esac
    }
    _kubectl() {
      printf "%s\n" "$*" >> "${KUBE_STUB_LOG}"
    }
    kubectl() {
      printf "%s\n" "$*" >> "${KUBE_STUB_LOG}"
    }
    export -f _acg_resolve_provider _acg_provider_context _kubectl kubectl
    trivy_scan_report
  '
  [ "$status" -eq 0 ]
  run cat "${kubectl_log}"
  [ "$status" -eq 0 ]
  [[ "$output" == *"get vulnerabilityreports -A --context ubuntu-k3s --no-headers"* ]]
}

@test "trivy_infra_security_report queries Prometheus for compliance and RBAC findings" {
  local kubectl_log
  kubectl_log="${BATS_TEST_TMPDIR}/kubectl-trivy-infra.log"
  export KUBE_STUB_LOG="${kubectl_log}"
  run bash -c '
    REPO_ROOT="$(pwd)"
    SCRIPT_DIR="${REPO_ROOT}/scripts"
    source scripts/lib/system.sh
    source scripts/lib/core.sh
    source scripts/lib/provider.sh
    source scripts/plugins/observability.sh
    _acg_resolve_provider() {
      printf "%s\n" "k3s-aws"
    }
    _acg_provider_context() {
      case "$1" in
        k3s-aws) printf "%s\n" "ubuntu-k3s" ;;
        *)       printf "%s\n" "ubuntu-k3s" ;;
      esac
    }
    _trivy_prom_query() {
      printf "%s\n" "$2" >> "${KUBE_STUB_LOG}"
      case "$2" in
        *trivy_cluster_compliance*)
          cat <<'EOF'
{"data":{"result":[{"metric":{"title":"CIS Kubernetes Benchmarks v1.23","status":"Pass"},"value":[0,"111"]},{"metric":{"title":"CIS Kubernetes Benchmarks v1.23","status":"Fail"},"value":[0,"5"]}]}}
EOF
          ;;
        *trivy_role_rbacassessments*)
          cat <<'EOF'
{"data":{"result":[{"metric":{"namespace":"identity","resource_name":"ldap-password-rotator","resource_kind":"Role","severity":"High"},"value":[0,"1"]}]}}
EOF
          ;;
        *trivy_clusterrole_clusterrbacassessments*)
          cat <<'EOF'
{"data":{"result":[{"metric":{"name":"clusterrole-argocd-server","resource_kind":"ClusterRole","severity":"Critical"},"value":[0,"1"]}]}}
EOF
          ;;
        *)
          cat <<'EOF'
{"data":{"result":[]}}
EOF
          ;;
      esac
    }
    export -f _acg_resolve_provider _acg_provider_context _trivy_prom_query
    trivy_infra_security_report
  '
  [ "$status" -eq 0 ]
  [[ "$output" == *"Trivy infra security summary — Hub (k3d-k3d-cluster):"* ]]
  [[ "$output" == *"Trivy infra security summary — ACG (ubuntu-k3s):"* ]]
  [[ "$output" == *"CIS Kubernetes Benchmarks v1.23: pass=111 fail=5"* ]]
  run grep -F -- 'sum by (title,status) (trivy_cluster_compliance)' "${kubectl_log}"
  [ "$status" -eq 0 ]
  run grep -F -- 'sum by (namespace,resource_name,resource_kind,severity) (trivy_role_rbacassessments{severity=~"High|Critical"}) > 0' "${kubectl_log}"
  [ "$status" -eq 0 ]
  run grep -F -- 'sum by (name,resource_kind,severity) (trivy_clusterrole_clusterrbacassessments{severity=~"High|Critical"}) > 0' "${kubectl_log}"
  [ "$status" -eq 0 ]
}

@test "trivy_infra_security_report tolerates unreachable Prometheus backends" {
  run bash -c '
    REPO_ROOT="$(pwd)"
    SCRIPT_DIR="${REPO_ROOT}/scripts"
    source scripts/lib/system.sh
    source scripts/lib/core.sh
    source scripts/lib/provider.sh
    source scripts/plugins/observability.sh
    _acg_resolve_provider() {
      printf "%s\n" "k3s-aws"
    }
    _acg_provider_context() {
      case "$1" in
        k3s-aws) printf "%s\n" "ubuntu-k3s" ;;
        *)       printf "%s\n" "ubuntu-k3s" ;;
      esac
    }
    _kubectl() {
      return 1
    }
    export -f _acg_resolve_provider _acg_provider_context _kubectl
    trivy_infra_security_report
  '
  [ "$status" -eq 0 ]
  [[ "$output" == *"Trivy infra security summary — Hub (k3d-k3d-cluster):"* ]]
  [[ "$output" == *"(no cluster compliance metrics found)"* ]]
}

@test "observability_status iterates over monitoring trivy-system for both contexts" {
  local kubectl_log
  kubectl_log="${BATS_TEST_TMPDIR}/kubectl-status.log"
  export KUBE_STUB_LOG="${kubectl_log}"
  run bash -c '
    REPO_ROOT="$(pwd)"
    SCRIPT_DIR="${REPO_ROOT}/scripts"
    source scripts/lib/system.sh
    source scripts/lib/core.sh
    source scripts/lib/provider.sh
    source scripts/plugins/observability.sh
    _acg_resolve_provider() {
      printf "%s\n" "k3s-aws"
    }
    _acg_provider_context() {
      case "$1" in
        k3s-aws) printf "%s\n" "ubuntu-k3s" ;;
        *)       printf "%s\n" "ubuntu-k3s" ;;
      esac
    }
    _kubectl() {
      printf "%s\n" "$*" >> "${KUBE_STUB_LOG}"
    }
    kubectl() {
      printf "%s\n" "$*" >> "${KUBE_STUB_LOG}"
    }
    export -f _acg_resolve_provider _acg_provider_context _kubectl kubectl
    observability_status
  '
  [ "$status" -eq 0 ]
  run cat "${kubectl_log}"
  [ "$status" -eq 0 ]
  [[ "$output" == *"_kubectl get pods -n monitoring --no-headers"* || "$output" == *"get pods -n monitoring --no-headers"* ]]
  [[ "$output" == *"_kubectl get pods -n trivy-system --no-headers"* || "$output" == *"get pods -n trivy-system --no-headers"* ]]
  [[ "$output" == *"kubectl get pods -n monitoring --context ubuntu-k3s --no-headers"* || "$output" == *"get pods -n monitoring --context ubuntu-k3s --no-headers"* ]]
  [[ "$output" == *"kubectl get pods -n trivy-system --context ubuntu-k3s --no-headers"* || "$output" == *"get pods -n trivy-system --context ubuntu-k3s --no-headers"* ]]
}

@test "observability exposes alertmanager via cloudflared and make targets" {
  run grep -F -- 'alertmanager.3ai-talk.org' scripts/etc/cloudflared/config.yml
  [ "$status" -eq 0 ]

  run grep -F -- 'service: http://127.0.0.1:8880' scripts/etc/cloudflared/config.yml
  [ "$status" -eq 0 ]

  run grep -F -- 'service: http://127.0.0.1:8080' scripts/etc/cloudflared/config.yml
  [ "$status" -eq 0 ]

  run grep -F -- 'install-alertmanager-port-forward' Makefile
  [ "$status" -eq 0 ]

  run grep -F -- 'uninstall-alertmanager-port-forward' Makefile
  [ "$status" -eq 0 ]
}

@test "prometheus basic-auth never seeds the weak 'password' default" {
    run grep -F -- "bcrypt hash for 'password'" "${BATS_TEST_DIRNAME}/../../plugins/observability.sh"
    [ "${status}" -ne 0 ]
    run grep -F -- "PROM_ADMIN_PASSWORD:-password" "${BATS_TEST_DIRNAME}/../../plugins/observability.sh"
    [ "${status}" -ne 0 ]
    run grep -F -- "htpasswd -niBC 12 admin" "${BATS_TEST_DIRNAME}/../../plugins/observability.sh"
    [ "${status}" -eq 0 ]
}

@test "Prometheus rotation entrypoint and launchd template are value-free" {
  run grep -Eq '^(function )?observability_rotate_prometheus_basic_auth\(\)' "${BATS_TEST_DIRNAME}/../../plugins/observability.sh"
  [ "$status" -eq 0 ]
  run grep -F -- 'observability_rotate_prometheus_basic_auth' "${BATS_TEST_DIRNAME}/../../etc/launchd/com.k3d-manager.prometheus-credential-rotator.plist.tmpl"
  [ "$status" -eq 0 ]
  run grep -F -- 'password' "${BATS_TEST_DIRNAME}/../../etc/launchd/com.k3d-manager.prometheus-credential-rotator.plist.tmpl"
  [ "$status" -ne 0 ]
}

@test "Prometheus rotation notice reads the hub Secret without exposing its URL" {
  local secret_url='https://hooks.slack.test/T000/B000/secret-sentinel'
  local calls="${BATS_TEST_TMPDIR}/rotation-notice.log"
  export ROTATION_CALLS="${calls}"
  unset SLACK_WEBHOOK_URL
  _kubectl() {
    printf '%s\n' "$*" >> "${ROTATION_CALLS}"
    printf '%s' 'aHR0cHM6Ly9ob29rcy5zbGFjay50ZXN0L1QwMDAvQjAwMC9zZWNyZXQtc2VudGluZWw='
  }
  curl() {
    printf 'args:%s\n' "$*" >> "${ROTATION_CALLS}"
    printf 'stdin:%s\n' "$(cat)" >> "${ROTATION_CALLS}"
  }
  run _observability_notify_rotation
  [ "$status" -eq 0 ]
  [[ "$output" != *"${secret_url}"* ]]
  run cat "${calls}"
  [ "$status" -eq 0 ]
  [[ "$output" == *"get secret platform-ops-notifications -n platform-ops --context k3d-k3d-cluster"* ]]
  [[ "$output" == *"stdin:url = \"${secret_url}\""* ]]
  [[ "$output" != *"args:${secret_url}"* ]]
}

@test "Prometheus rotation notice prefers SLACK_WEBHOOK_URL without reading the Secret" {
  local secret_url='https://hooks.slack.test/T000/B000/env-sentinel'
  local calls="${BATS_TEST_TMPDIR}/rotation-notice-env.log"
  export ROTATION_CALLS="${calls}" SLACK_WEBHOOK_URL="${secret_url}"
  _kubectl() { printf 'kubectl:%s\n' "$*" >> "${ROTATION_CALLS}"; return 1; }
  curl() {
    printf 'args:%s\n' "$*" >> "${ROTATION_CALLS}"
    printf 'stdin:%s\n' "$(cat)" >> "${ROTATION_CALLS}"
  }
  run _observability_notify_rotation
  [ "$status" -eq 0 ]
  [[ "$output" != *"${secret_url}"* ]]
  run cat "${calls}"
  [ "$status" -eq 0 ]
  [[ "$output" != *"platform-ops-notifications"* ]]
  [[ "$output" == *"stdin:url = \"${secret_url}\""* ]]
  [[ "$output" != *"args:${secret_url}"* ]]
}

@test "Prometheus rotation notice warns and succeeds when the hub Secret is unreadable" {
  local secret_url='https://hooks.slack.test/T000/B000/failure-sentinel'
  export SLACK_WEBHOOK_URL=
  _kubectl() { return 1; }
  curl() { fail "curl must not be called when the Secret read fails"; }
  run _observability_notify_rotation
  [ "$status" -eq 0 ]
  [[ "$output" == *"no Slack incoming webhook — rotation notice not sent"* ]]
  [[ "$output" != *"${secret_url}"* ]]
}

@test "observability LaunchAgent reload retries teardown races for all four installers" {
  local auth_file prom_auth_file
  auth_file="${HOME}/.local/share/k3d-manager/alertmanager-basic-auth.env"
  prom_auth_file="${HOME}/.local/share/k3d-manager/prometheus-basic-auth.env"
  mkdir -p "$(dirname "${auth_file}")"
  printf '%s\n' 'ALERTMANAGER_BASIC_AUTH_USER=admin' 'ALERTMANAGER_BASIC_AUTH_PASSWORD=test' > "${auth_file}"
  printf '%s\n' 'PROMETHEUS_BASIC_AUTH_USER=admin' 'PROMETHEUS_BASIC_AUTH_PASSWORD=test' > "${prom_auth_file}"
  run bash -c '
    REPO_ROOT="$(pwd)"; SCRIPT_DIR="${REPO_ROOT}/scripts"
    source scripts/lib/system.sh; source scripts/lib/core.sh; source scripts/lib/provider.sh
    source scripts/plugins/observability.sh
    export K3DM_LAUNCHD_BOOTSTRAP_WAIT=0 K3DM_LAUNCHD_BOOTSTRAP_TRIES=3
    _is_mac() { return 0; }
    kubectl() { :; }
    _observability_ensure_alertmanager_login() { :; }
    launchctl() {
      printf "%s\n" "$*" >> "${BATS_TEST_TMPDIR}/reload.log"
      if [[ "$1" == bootstrap ]]; then
        local n
        # Captured incident behavior: m5-air.local, 2026-11-03; first bootstrap exits 5 during teardown, next succeeds.
        n=$(grep -c "^bootstrap" "${BATS_TEST_TMPDIR}/reload.log" || true)
        if (( n % 2 == 1 )); then return 5; fi
      fi
      return 0
    }
    export -f _is_mac kubectl launchctl
    _observability_install_prometheus_rotator
    _observability_install_alertmanager_port_forward
    _observability_install_alertmanager_auth_proxy
    _observability_install_prometheus_auth_proxy
  '
  [ "$status" -eq 0 ]
  run grep -c '^bootstrap' "${BATS_TEST_TMPDIR}/reload.log"
  [ "$status" -eq 0 ]
  [ "$output" -eq 8 ]
}

@test "observability port-forward install fails after exhausted launchd retries" {
  run bash -c '
    REPO_ROOT="$(pwd)"; SCRIPT_DIR="${REPO_ROOT}/scripts"
    source scripts/lib/system.sh; source scripts/lib/core.sh; source scripts/lib/provider.sh
    source scripts/plugins/observability.sh
    _is_mac() { return 0; }; kubectl() { :; }; launchctl() { [[ "$1" == bootout ]] && return 0; return 5; }
    export -f _is_mac kubectl launchctl
    export K3DM_LAUNCHD_BOOTSTRAP_TRIES=2 K3DM_LAUNCHD_BOOTSTRAP_WAIT=0
    _observability_install_alertmanager_port_forward
  '
  [ "$status" -ne 0 ]
  [[ "$output" == *"Failed to bootstrap com.k3d-manager.alertmanager-port-forward after 2 attempts (exit 5)"* ]]
  [[ "$output" != *"Alertmanager port-forward agent installed"* ]]
}

@test "auth proxy installers ignore direnv python and use configured stable python" {
  local direnv_bin python_path auth_file prom_auth_file
  direnv_bin="${BATS_TEST_TMPDIR}/.cache/direnv/layouts/test/bin"
  python_path="${BATS_TEST_TMPDIR}/stable-python"
  mkdir -p "${direnv_bin}" "${HOME}/.local/share/k3d-manager"
  printf '#!/bin/sh\nexit 0\n' > "${direnv_bin}/python3"
  chmod +x "${direnv_bin}/python3"
  printf '#!/bin/sh\nexit 0\n' > "${python_path}"
  chmod +x "${python_path}"
  auth_file="${HOME}/.local/share/k3d-manager/alertmanager-basic-auth.env"
  prom_auth_file="${HOME}/.local/share/k3d-manager/prometheus-basic-auth.env"
  printf '%s\n' 'ALERTMANAGER_BASIC_AUTH_USER=admin' 'ALERTMANAGER_BASIC_AUTH_PASSWORD=test' > "${auth_file}"
  printf '%s\n' 'PROMETHEUS_BASIC_AUTH_USER=admin' 'PROMETHEUS_BASIC_AUTH_PASSWORD=test' > "${prom_auth_file}"
  run env PATH="${direnv_bin}:${PATH}" K3DM_PYTHON3_PATH="${python_path}" bash -c '
    REPO_ROOT="$(pwd)"; SCRIPT_DIR="${REPO_ROOT}/scripts"
    source scripts/lib/system.sh; source scripts/lib/core.sh; source scripts/lib/provider.sh
    source scripts/plugins/observability.sh
    _is_mac() { return 0; }; launchctl() { :; }
    export -f _is_mac launchctl
    _observability_install_alertmanager_auth_proxy
    _observability_install_prometheus_auth_proxy
    cat "${HOME}/Library/LaunchAgents/com.k3d-manager.alertmanager-auth-proxy.plist"
    cat "${HOME}/Library/LaunchAgents/com.k3d-manager.prometheus-auth-proxy.plist"
  '
  [ "$status" -eq 0 ]
  [[ "$output" != *'.cache/direnv/'* ]]
  [[ "$output" == *"${python_path}"* ]]
}

@test "make auth proxy target uses configured stable python and launchd-reload" {
  run make -n install-alertmanager-auth-proxy K3DM_PYTHON3_PATH=/stable/python3
  [ "$status" -eq 0 ]
  [[ "$output" == *'s|{{PYTHON3_PATH}}|/stable/python3|g'* ]]
  [[ "$output" == *'bin/launchd-reload com.k3d-manager.alertmanager-auth-proxy'* ]]
}
