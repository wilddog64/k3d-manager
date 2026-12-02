#!/usr/bin/env bats
# shellcheck shell=bash

REPO_ROOT="$(cd "${BATS_TEST_DIRNAME}/../../.." && pwd)"

@test "GHCR pull secrets use stdin at both e2e sites and the ArgoCD site" {
  local argv_log="${BATS_TEST_TMPDIR}/argv.log" stdin_log="${BATS_TEST_TMPDIR}/stdin.log"
  local trace_log="${BATS_TEST_TMPDIR}/trace.log"
  : > "$argv_log"
  : > "$stdin_log"
  : > "$trace_log"

  run env SCRIPT_DIR="$REPO_ROOT/scripts" PLUGINS_DIR="$REPO_ROOT/scripts/plugins" \
    ARGV_LOG="$argv_log" STDIN_LOG="$stdin_log" TRACE_LOG="$trace_log" bash -c '
set -euo pipefail
source "$SCRIPT_DIR/lib/system.sh"
source "$SCRIPT_DIR/plugins/e2e.sh"
source "$SCRIPT_DIR/plugins/argocd.sh"
E2E_NAMESPACE=shopping-cart-apps E2E_STRIPE_SECRET_KEY=stripe-test
ARGOCD_NAMESPACE=argocd GHCR_PAT=PAT-SENTINEL-987654321 GITHUB_USERNAME=octo
_is_mac() { return 1; }
_e2e_sandbox_kc() {
  printf "sandbox %s\n" "$*" >> "$ARGV_LOG"
  if [[ "$*" == *"apply -f -"* ]]; then cat >> "$STDIN_LOG"; fi
  return 0
}
_e2e_kc() {
  printf "e2e %s\n" "$*" >> "$ARGV_LOG"
  if [[ "$*" == *"apply -f -"* ]]; then cat >> "$STDIN_LOG"; fi
  return 0
}
_e2e_provision_datastore_secret() { :; }
shopping_cart_resolve_ghcr_pat() { _github_user=octo; _ghcr_pat=PAT-SENTINEL-987654321; }
_run_command() {
  while [[ "$1" == -- ]]; do shift; break; done
  printf "argocd %s\n" "$*" >> "$ARGV_LOG"
  if [[ "$*" == *"apply -n argocd -f -"* ]]; then cat >> "$STDIN_LOG"; fi
  return 0
}
curl() { printf 200; }
exec 9>"$TRACE_LOG"
BASH_XTRACEFD=9
set -x
_e2e_sandbox_provision_secrets
_e2e_provision_pull_secret test-kubeconfig
_argocd_ensure_ghcr_pull_secret
set +x
'
  [ "$status" -eq 0 ] || { printf '%s\n' "$output"; return 1; }
  [ "$(grep -cF 'PAT-SENTINEL-987654321' "$argv_log" || true)" -eq 0 ]
  [ "$(grep -cF 'PAT-SENTINEL-987654321' "$trace_log" || true)" -eq 0 ]
  local flag='--docker''-password'
  [ "$(grep -cF -- "$flag" "$argv_log" || true)" -eq 0 ]
  [ "$(grep -cF 'type: kubernetes.io/dockerconfigjson' "$stdin_log" || true)" -eq 3 ]
  [ "$(grep -cF 'namespace: shopping-cart-apps' "$stdin_log" || true)" -eq 2 ]
  [ "$(grep -cF 'namespace: argocd' "$stdin_log" || true)" -eq 1 ]
  local encoded config auth
  encoded="$(awk '/^  \.dockerconfigjson: / { print $2; n++; if (n == 1) exit }' "$stdin_log")"
  config="$(printf '%s' "$encoded" | base64 -d)"
  [[ "$config" == *'"ghcr.io"'* ]]
  auth="$(printf '%s' "$config" | sed -E 's/.*"auth":"([^"]+)".*/\1/' | base64 -d)"
  [ "$auth" = 'octo:PAT-SENTINEL-987654321' ]
}

@test "GHCR pull secret guard rejects kubectl docker password flags under scripts" {
  local flag='--docker''-password'
  run grep -R -n -- "$flag" "$REPO_ROOT/scripts/plugins"
  [ "$status" -eq 1 ]
}
