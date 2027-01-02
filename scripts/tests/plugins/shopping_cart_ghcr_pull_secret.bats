#!/usr/bin/env bats
# shellcheck shell=bash

@test "shopping cart GHCR pull secret keeps the PAT off kubectl argv" {
  local old_script="${SHOPPING_CART_SCRIPT:-scripts/plugins/shopping_cart.sh}"
  local argv_log="${BATS_TEST_TMPDIR}/kubectl-argv.log"
  local stdin_log="${BATS_TEST_TMPDIR}/kubectl-stdin.log"
  : > "${argv_log}"
  : > "${stdin_log}"

  run env SCRIPT_DIR="$(pwd)/scripts" SHOPPING_CART_SCRIPT="${old_script}" \
    ARGV_LOG="${argv_log}" STDIN_LOG="${stdin_log}" bash -c '
set -euo pipefail
source scripts/lib/system.sh
source scripts/lib/core.sh
source "${SHOPPING_CART_SCRIPT}"
APP_CONTEXT=test-ctx
_github_user=octo
_ghcr_pat=PAT-SENTINEL-123
kubectl() {
  printf "%s\n" "$*" >> "${ARGV_LOG}"
  if [[ "$*" == *"apply"* ]]; then
    cat >> "${STDIN_LOG}"
  fi
}
shopping_cart_create_ghcr_pull_secret
'
  [ "$status" -eq 0 ]

  local pat_count docker_password_count
  pat_count="$(grep -cF 'PAT-SENTINEL-123' "${argv_log}" || true)"
  docker_password_count="$(grep -cF -- '--docker-password' "${argv_log}" || true)"
  [ "${pat_count}" -eq 0 ]
  [ "${docker_password_count}" -eq 0 ]

  local manifest_count
  manifest_count="$(grep -cF 'type: kubernetes.io/dockerconfigjson' "${stdin_log}" || true)"
  [ "${manifest_count}" -eq 3 ]
  [ "$(grep -cF 'namespace: shopping-cart-apps' "${stdin_log}" || true)" -eq 1 ]
  [ "$(grep -cF 'namespace: shopping-cart-payment' "${stdin_log}" || true)" -eq 1 ]
  [ "$(grep -cF 'namespace: shopping-cart-data' "${stdin_log}" || true)" -eq 1 ]

  local dockerconfig_b64 dockerconfig auth_b64 auth
  dockerconfig_b64="$(awk '/^  \.dockerconfigjson: / { print $2; exit }' "${stdin_log}")"
  dockerconfig="$(printf '%s' "${dockerconfig_b64}" | base64 -d)"
  auth_b64="$(printf '%s' 'octo:PAT-SENTINEL-123' | base64 | tr -d '\n')"
  [ "${dockerconfig}" = "{\"auths\":{\"ghcr.io\":{\"auth\":\"${auth_b64}\"}}}" ]
  auth="$(printf '%s' "${auth_b64}" | base64 -d)"
  [ "${auth}" = 'octo:PAT-SENTINEL-123' ]
}

@test "existing shop namespaces keep their metadata while secrets are applied" {
  local state_dir="${BATS_TEST_TMPDIR}/namespaces"
  mkdir -p "${state_dir}"
  printf '%s\n' 'istio.io/dataplane-mode=ambient' 'argocd.argoproj.io/tracking-id=shop' > "${state_dir}/shopping-cart-apps"
  : > "${state_dir}/shopping-cart-payment"
  : > "${state_dir}/shopping-cart-data"
  run env STATE_DIR="${state_dir}" bash -c '
    source scripts/lib/system.sh
    source scripts/lib/core.sh
    source scripts/plugins/shopping_cart.sh
    APP_CONTEXT=test-context
    _github_user=octo
    _ghcr_pat=PAT-SENTINEL
    kubectl() {
      local command="$1"
      printf "%s\n" "$*" >> "${STATE_DIR}/calls"
      shift
      case "$command" in
        get) local ns="$2"; [[ -f "${STATE_DIR}/${ns}" ]] && printf "namespace/%s\n" "$ns" ;;
        create)
          local ns="$2"
          if [[ "$*" == *"--dry-run=client"* ]]; then
            printf "apiVersion: v1\nkind: Namespace\nmetadata:\n  name: %s\n" "$ns"
          else
            printf "Error from server (AlreadyExists): namespaces %s already exists\n" "$ns" >&2
            return 1
          fi
          ;;
        label) local ns="$2"; shift 2; printf "%s\n" "$@" >> "${STATE_DIR}/${ns}" ;;
        apply)
          local manifest namespace
          manifest="${STATE_DIR}/manifest"
          cat > "${manifest}"
          if grep -q "^kind: Namespace\$" "${manifest}"; then
            while IFS= read -r line; do
              case "$line" in "  name: "*) namespace="${line#  name: }"; break ;; esac
            done < "${manifest}"
            : > "${STATE_DIR}/${namespace}"
          else
            printf "secret\n" >> "${STATE_DIR}/secrets"
          fi
          ;;
        patch) : ;;
      esac
    }
    shopping_cart_create_ghcr_pull_secret
  '
  [ "$status" -eq 0 ] || { printf '%s\n' "$output"; false; }
  grep -q '^istio.io/dataplane-mode=ambient$' "${state_dir}/shopping-cart-apps" || false
  grep -q '^argocd.argoproj.io/tracking-id=shop$' "${state_dir}/shopping-cart-apps" || false
  [ "$(wc -l < "${state_dir}/secrets" | tr -d ' ')" -eq 3 ]
  [ "$(grep -c '^create namespace ' "${state_dir}/calls" || true)" -eq 0 ]
}

@test "missing shop namespaces are created once in the requested context" {
  local state_dir="${BATS_TEST_TMPDIR}/empty-namespaces"
  mkdir -p "${state_dir}"
  run env STATE_DIR="${state_dir}" bash -c '
    source scripts/lib/system.sh
    source scripts/lib/core.sh
    source scripts/plugins/shopping_cart.sh
    APP_CONTEXT=chosen-context
    _github_user=octo
    _ghcr_pat=PAT-SENTINEL
    kubectl() {
      printf "%s\n" "$*" >> "${STATE_DIR}/calls"
      case "$1" in
        get) if [[ -f "${STATE_DIR}/$3" ]]; then printf "namespace/%s\n" "$3"; fi; return 0 ;;
        create) : > "${STATE_DIR}/$3" ;;
        label|apply|patch) : ;;
      esac
    }
    shopping_cart_create_ghcr_pull_secret
  '
  [ "$status" -eq 0 ]
  [ "$(grep -c '^create namespace shopping-cart-' "${state_dir}/calls")" -eq 3 ] || false
  [ "$(grep -cv -- '--context chosen-context' "${state_dir}/calls" || true)" -eq 0 ]
}

@test "a failed shop namespace lookup stops before any mutation" {
  local state_dir="${BATS_TEST_TMPDIR}/failed-lookup"
  mkdir -p "${state_dir}"
  run env STATE_DIR="${state_dir}" bash -c '
    source scripts/lib/system.sh
    source scripts/lib/core.sh
    source scripts/plugins/shopping_cart.sh
    APP_CONTEXT=chosen-context
    _github_user=octo
    _ghcr_pat=PAT-SENTINEL
    kubectl() {
      printf "%s\n" "$*" >> "${STATE_DIR}/calls"
      [[ "$1" != get ]] || return 1
    }
    shopping_cart_create_ghcr_pull_secret
  '
  [ "$status" -ne 0 ]
  [ "$(wc -l < "${state_dir}/calls" | tr -d ' ')" -eq 1 ] || false
}
