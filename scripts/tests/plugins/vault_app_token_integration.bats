#!/usr/bin/env bats
# Bash 5 integration coverage for the real switch and seeder chain.

install_integration_stubs() {
  mkdir -p "$STUB_BIN"
  cat > "$STUB_BIN/kubectl" <<'SH'
#!/bin/bash
printf '<%s>' "$@" >> "$BATS_TEST_TMPDIR/kubectl.args"; printf '\n' >> "$BATS_TEST_TMPDIR/kubectl.args"
case "$*" in
  *'get crd clustersecretstores.external-secrets.io'*)
    case "${LOOKUP_CASE:-}" in crd-error) echo forbidden >&2; exit 1 ;; crd-absent) echo NotFound >&2; exit 1 ;; esac; echo crd; exit 0 ;;
  *'get deploy external-secrets'*)
    case "${LOOKUP_CASE:-}" in deploy-error) echo forbidden >&2; exit 1 ;; deploy-absent) echo NotFound >&2; exit 1 ;; esac; echo deployment; exit 0 ;;
  *'config get-contexts -o name'*) printf '%s\n' app-context ubuntu-hostinger; exit 0 ;;
  *'get secret vault-root'*) printf '%s' "$ROOT_ENCODED"; exit 0 ;;
  *'get endpoints external-secrets-webhook'*) echo 10.0.0.4; exit 0 ;;
  *'get externalsecrets.external-secrets.io'*) echo '{"items":[]}'; exit 0 ;;
  *'get secret vault-token'*)
    if [ "${LOOKUP_SECRET_CASE:-}" = error ]; then echo 'service unavailable' >&2; exit 1; fi
    if [ -s "$BATS_TEST_TMPDIR/stored-token" ]; then cat "$BATS_TEST_TMPDIR/stored-token"; exit 0; fi
    echo 'Error from server (NotFound): not found' >&2; exit 1 ;;
  *'create namespace secrets'*) printf 'kind: Namespace\nmetadata:\n  name: secrets\n'; exit 0 ;;
  *'apply'*'-f -'*)
    input=$(cat)
    case "$input" in *'kind: ClusterSecretStore'*)
      if [ "${CHECK_PROFILE_ORDER:-0}" = 1 ] && [ -f "${HUB_VAULT_PROFILE_STATE_FILE:-/nonexistent}" ] && [ "$(cat "$HUB_VAULT_PROFILE_STATE_FILE")" = laptop ]; then echo profile-saved-too-early >&2; exit 1; fi
      [ "${FAIL_CSS:-0}" = 1 ] && exit 1
      echo 'clustersecretstore.external-secrets.io/vault-backend configured' ;;
    *) echo 'namespace/secrets configured' ;; esac
    exit 0 ;;
  *'create -f -'*|*'replace -f -'*)
    input=$(cat); printf '%s\n' "$input" | sed -n 's/^  token: //p' > "$BATS_TEST_TMPDIR/stored-token"
    case "$*" in *replace*) echo 'secret/vault-token replaced' ;; *) echo 'secret/vault-token created' ;; esac
    exit 0 ;;
  *'annotate clustersecretstore'*) echo 'clustersecretstore.external-secrets.io/vault-backend annotated'; exit 0 ;;
  *'exec -i vault-0'*)
    while [ "$#" -gt 0 ] && [ "$1" != -- ]; do shift; done
    [ "$#" -gt 0 ] || exit 127
    shift
    "$@"
    exit $?

esac
exit 0
SH
  cat > "$STUB_BIN/vault" <<'SH'
#!/bin/bash
if [ "$1" = policy ] && [ "$2" = write ] && [ "$3" = app-cluster-reader ] && [ "$4" = - ]; then
  count=0; [ ! -f "$BATS_TEST_TMPDIR/policy.count" ] || count="$(cat "$BATS_TEST_TMPDIR/policy.count")"; count=$((count+1)); printf '%s' "$count" > "$BATS_TEST_TMPDIR/policy.count"
  if [ "$count" -eq 1 ]; then cat > "$BATS_TEST_TMPDIR/switch.policy"; else cat > "$BATS_TEST_TMPDIR/k8s.policy"; fi
  exit 0
fi
if [ "$1" = token ] && [ "$2" = create ] && [ "$3" = -format=json ] && [ "$4" = -orphan ] && [ "$5" = -policy=app-cluster-reader ] && [ "$6" = -period=768h ]; then printf '{"auth":{"client_token":"limited-issued","accessor":"accessor-new"}}'; exit 0; fi
if [ "$1" = token ] && [ "$2" = capabilities ] && [ "$#" -eq 3 ]; then case "$3" in secret/data/argocd/admin|secret/data/cosign/signing) echo deny ;; *) echo read ;; esac; exit 0; fi
if [ "$1" = token ] && [ "$2" = lookup ] && [ "$3" = -format=json ] && [ "$#" -eq 3 ]; then printf '{"data":{"id":"%s","policies":["default","app-cluster-reader"],"accessor":"accessor-new"}}' "$VAULT_TOKEN"; exit 0; fi
if [ "$1" = token ] && [ "$2" = revoke ] && [ "$3" = -self ] && [ "$#" -eq 3 ]; then echo "$VAULT_TOKEN" >> "$BATS_TEST_TMPDIR/revoked"; exit 0; fi
echo usage >&2
exit 127
SH
  cat > "$STUB_BIN/curl" <<'SH'
#!/bin/bash
printf '<%s>' "$@" >> "$BATS_TEST_TMPDIR/curl.args"; printf '\n' >> "$BATS_TEST_TMPDIR/curl.args"
url="${*: -1}"; path="${url#*/v1/secret/data/}"
case "$url" in *api.github.com/user*) printf 200; exit 0 ;; *ghcr.io/token*) echo '{"token":"ghcr-test-token"}'; exit 0 ;; *ghcr.io/v2/*) printf 200; exit 0 ;; esac
body=""; post=0; status_mode=0; source_mode=0; failed=0; output_null=0
while [ "$#" -gt 0 ]; do
  case "$1" in -sf|-fs) failed=1; shift ;; -f) failed=1; shift ;; -s|-S) shift ;; -w) status_mode=1; case "$2" in $'\n'* ) source_mode=1 ;; esac; shift 2 ;; -o) [ "$2" = /dev/null ] && { source_mode=0; output_null=1; }; shift 2 ;; -X) [ "$2" = POST ] && post=1; shift 2 ;; -d|--data) body="$2"; shift 2 ;; *) shift ;; esac
done
prefix=vault; case "$url" in http://source.test/*) prefix=source ;; esac
file="$BATS_TEST_TMPDIR/${prefix}-${path//\//_}.json"
if [ "$post" = 1 ]; then
  printf '%s\n' "$path" >> "$BATS_TEST_TMPDIR/vault.puts"
  [ "${FAIL_PUT_PATH:-}" != "$path" ] || { printf '\n500'; exit 0; }
  printf '%s\n' "$body" | jq -c '.data' > "$file"
  printf '\n200'; exit 0
fi
if [ "$post" = 0 ]; then
  count_file="$BATS_TEST_TMPDIR/get-${path//\//_}.count"; count=0; [ ! -f "$count_file" ] || count="$(cat "$count_file")"; count=$((count+1)); printf '%s' "$count" > "$count_file"
fi
if [ "${FAIL_GET_PATH:-}" = "$path" ] || { [ "${FAIL_GET_AFTER_FIRST:-}" = "$path" ] && [ "$count" -gt 1 ]; }; then
  if [ "$status_mode" = 1 ]; then [ "$source_mode" = 1 ] && printf '\n'; printf 000; fi
  exit 7
fi
if [ "${STUB_HTTP_PATH:-}" = "$path" ] && [ -n "${STUB_HTTP_CODE:-}" ]; then code="$STUB_HTTP_CODE"
elif [ -f "$file" ]; then code=200
else code=404
fi
if [ "$code" = 000 ]; then
  if [ "$status_mode" = 1 ]; then [ "$source_mode" = 1 ] && printf '\n'; printf 000; fi
  exit 7
fi
if [ "$code" -ge 400 ]; then
  if [ "$status_mode" = 1 ]; then [ "$source_mode" = 1 ] && printf '\n'; printf '%s' "$code"; fi
  [ "$failed" = 1 ] && exit 22
  exit 0
fi
jq -c --arg path "$path" '{data:{data:.}}' "$file"
if [ "$status_mode" = 1 ]; then [ "$source_mode" = 1 ] && printf '\n'; printf '%s' "$code"; fi
SH
  cat > "$STUB_BIN/ssh" <<'SH'
#!/bin/bash
exit 0
SH
  cat > "$STUB_BIN/security" <<'SH'
#!/bin/bash
exit 1
SH
  cat > "$STUB_BIN/openssl" <<'SH'
#!/bin/bash
[ "${OPENSSL_MODE:-ok}" = fail ] && exit 1
[ "${OPENSSL_MODE:-ok}" = empty ] && exit 0
printf 'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA=\n'
SH
  cat > "$STUB_BIN/sleep" <<'SH'
#!/bin/bash
exit 0
SH
  chmod +x "$STUB_BIN"/*
  PATH="$STUB_BIN:$PATH"; export PATH
}

setup() {
  REPO_ROOT="$(cd "${BATS_TEST_DIRNAME}/../../.." && pwd)"
  HOME="$BATS_TEST_TMPDIR/home"; mkdir -p "$HOME"; export HOME
  SCRIPT_DIR="$REPO_ROOT/scripts"; PLUGINS_DIR="$SCRIPT_DIR/plugins"
  export REPO_ROOT SCRIPT_DIR PLUGINS_DIR
  STUB_BIN="$BATS_TEST_TMPDIR/bin"; export STUB_BIN
  install_integration_stubs
  ROOT_TOKEN='root-'; ROOT_TOKEN="${ROOT_TOKEN}master"
  ROOT_ENCODED="$(printf '%s' "$ROOT_TOKEN" | base64 | tr -d '\n')"
  export ROOT_TOKEN ROOT_ENCODED HUB_VAULT_CSS_AUTH=token HUB_VAULT_CONTEXT=k3d-k3d-cluster GHCR_PAT=ghcr-test HOSTINGER_HOST=host.example HUB_VAULT_USE_BRIDGE=0
  export SEED_VAULT_ADDR=http://vault.test SEED_VAULT_SOURCE_ADDR=http://source.test
  export HOSTINGER_HOST=host.example HUB_VAULT_USE_BRIDGE=0
  source "$SCRIPT_DIR/lib/foundation/scripts/lib/system.sh"
  source "$SCRIPT_DIR/lib/core.sh"
  source "$SCRIPT_DIR/plugins/shopping_cart.sh"
  source "$SCRIPT_DIR/plugins/vault.sh"
  source "$SCRIPT_DIR/lib/providers/k3s-hostinger.sh"
  _vault_local_port=8200
}

scan_integration_token_leaks() {
  directory="$1"
  for secret_value in "$ROOT_TOKEN" cm9vdC1tYXN0ZXI= limited-issued bGltaXRlZC1pc3N1ZWQ= previous-limited cHJldmlvdXMtbGltaXRlZA==; do
    if grep -rF "$secret_value" "$directory" >/dev/null 2>&1; then return 1; fi
  done
  return 0
}

@test "a sandbox start with GHCR_PAT set stores a limited token and the seeder still works" {
  GHCR_PAT=ghcr-test; export GHCR_PAT
  shopping_cart_apply_vault_token_and_cluster_secret_store || return 1
  [ "$(printf '%s' "$(base64 -d < "$BATS_TEST_TMPDIR/stored-token")")" = limited-issued ] || return 1
  shopping_cart_seed_sandbox_vault_kv || return 1
  [ -s "$BATS_TEST_TMPDIR/vault.puts" ] || return 1
}

@test "a first sandbox start with empty Vault entries passes the key check and then seeds them" {
  shopping_cart_apply_vault_token_and_cluster_secret_store || return 1
  shopping_cart_seed_sandbox_vault_kv || return 1
  grep -qF redis/cart "$BATS_TEST_TMPDIR/vault.puts" || return 1
  grep -qF postgres/orders "$BATS_TEST_TMPDIR/vault.puts" || return 1
}

@test "the sandbox wrapper called with || stops at a failed switch and does not seed" {
  FAIL_CSS=1; export FAIL_CSS
  _call_sandbox_wrapper_with_or() { shopping_cart_prepare_cluster_secrets_and_seed || return 1; }
  run _call_sandbox_wrapper_with_or
  [ "$status" -eq 1 ] || return 1
  [ ! -f "$BATS_TEST_TMPDIR/vault.puts" ] || return 1
  _shopping_cart_resolve_app_context() { return 1; }
  run _call_sandbox_wrapper_with_or
  [ "$status" -eq 1 ] || return 1
  [ ! -f "$BATS_TEST_TMPDIR/vault.puts" ] || return 1
}

@test "a failed read or password generation stops the seeder and stores nothing empty" {
  mkdir -p "$BATS_TEST_TMPDIR/source"
  printf '{"password":"copied"}\n' > "$BATS_TEST_TMPDIR/source-redis_cart.json"
  # Copied-secret write failure.
  FAIL_PUT_PATH=redis/cart; export FAIL_PUT_PATH
  run shopping_cart_seed_sandbox_vault_kv
  [ "$status" -eq 1 ] || return 1
  [ ! -f "$BATS_TEST_TMPDIR/vault-redis_cart.json" ] || return 1
  unset FAIL_PUT_PATH
  rm -f "$BATS_TEST_TMPDIR/source-redis_cart.json"
  # OpenSSL failure and empty output both stop before writing an empty password.
  OPENSSL_MODE=fail; export OPENSSL_MODE; run shopping_cart_seed_sandbox_vault_kv; [ "$status" -eq 1 ] || return 1
  OPENSSL_MODE=empty; export OPENSSL_MODE; run shopping_cart_seed_sandbox_vault_kv; [ "$status" -eq 1 ] || return 1
  if [ -f "$BATS_TEST_TMPDIR/vault-redis_cart.json" ]; then [ "$(jq -r '.password // empty' "$BATS_TEST_TMPDIR/vault-redis_cart.json")" != "" ] || return 1; fi
  # Existing-key read errors stop rather than storing an empty field.
  unset OPENSSL_MODE FAIL_GET_PATH
  printf '{"password":"existing"}\n' > "$BATS_TEST_TMPDIR/vault-redis_cart.json"
  rm -f "$BATS_TEST_TMPDIR/get-redis_cart.count"
  FAIL_GET_AFTER_FIRST=redis/cart; export FAIL_GET_AFTER_FIRST
  rm -f "$BATS_TEST_TMPDIR/vault.puts"
  set -o pipefail
  run shopping_cart_seed_sandbox_vault_kv
  [ "$status" -eq 1 ] || return 1
  [ "$(jq -r '.password' "$BATS_TEST_TMPDIR/vault-redis_cart.json")" = existing ] || return 1
  [ ! -f "$BATS_TEST_TMPDIR/vault.puts" ] || return 1
}

@test "an automatic failback from hostinger to laptop stores a limited token" {
  _vault_probe_hub_endpoint() { return 1; }
  state_file="$BATS_TEST_TMPDIR/hub-profile"
  export HUB_VAULT_PROFILE=hostinger HUB_VAULT_PROFILE_STATE_FILE="$state_file" HUB_VAULT_FAILOVER_THRESHOLD=1 HUB_VAULT_FAILOVER_INTERVAL=0 HUB_VAULT_USE_BRIDGE=0 HUB_VAULT_USE_BRIDGE__app_context=0 HUB_VAULT_CSS_AUTH__app_context=token HOSTINGER_HOST=host.example GHCR_PAT=ghcr-test CHECK_PROFILE_ORDER=1
  run vault_failover_hub_into_context app-context
  [ "$status" -eq 0 ] || return 1
  [ "$(cat "$state_file")" = laptop ] || return 1
  [ "$(base64 -d < "$BATS_TEST_TMPDIR/stored-token")" = limited-issued ] || return 1
  if grep -qF "$ROOT_TOKEN" "$BATS_TEST_TMPDIR/stored-token"; then return 1; fi
}

@test "both policy writers send the expected text, with cosign/public and without cosign/signing" {
  shopping_cart_apply_vault_token_and_cluster_secret_store || return 1
  cert="$BATS_TEST_TMPDIR/app-ca.crt"; printf 'test-ca' > "$cert"
  APP_CLUSTER_API_URL=https://app.example:6443 APP_CLUSTER_CA_CERT_PATH="$cert" configure_vault_app_auth || return 1
  awk '1' "$BATS_TEST_TMPDIR/switch.policy" > "$BATS_TEST_TMPDIR/switch.normalized"
  awk '1' "$BATS_TEST_TMPDIR/k8s.policy" > "$BATS_TEST_TMPDIR/k8s.normalized"
  cmp -s "$BATS_TEST_TMPDIR/switch.normalized" "$BATS_TEST_TMPDIR/k8s.normalized" || return 1
  grep -qF 'path "secret/data/cosign/public"' "$BATS_TEST_TMPDIR/switch.policy" || return 1
  grep -qF 'path "secret/metadata/cosign/public"' "$BATS_TEST_TMPDIR/switch.policy" || return 1
  if grep -qF 'cosign/signing' "$BATS_TEST_TMPDIR/switch.policy"; then return 1; fi
}

@test "no token appears in the trace of a whole Hostinger reconcile or sandbox preparation with set -x on" {
  GIT_WORK_TREE="$BATS_TEST_TMPDIR/repo"; export GIT_WORK_TREE
  mkdir -p "$BATS_TEST_TMPDIR/repo" "$BATS_TEST_TMPDIR/shopping-carts/shopping-cart-infra/data-layer/secrets"
  ( set -x; _hostinger_reconcile_vault_cluster_store || :; case "$-" in *x*) echo reconcile-xtrace-restored ;; esac ) > "$BATS_TEST_TMPDIR/reconcile.out" 2> "$BATS_TEST_TMPDIR/reconcile.trace" || true
  ( set -x; shopping_cart_prepare_cluster_secrets_and_seed || :; case "$-" in *x*) echo preparation-xtrace-restored ;; esac ) > "$BATS_TEST_TMPDIR/preparation.out" 2> "$BATS_TEST_TMPDIR/preparation.trace" || true
  grep -qF reconcile-xtrace-restored "$BATS_TEST_TMPDIR/reconcile.out" || { cat "$BATS_TEST_TMPDIR/reconcile.out" "$BATS_TEST_TMPDIR/reconcile.trace" >&2; return 1; }
  grep -qF preparation-xtrace-restored "$BATS_TEST_TMPDIR/preparation.out" || { cat "$BATS_TEST_TMPDIR/preparation.out" "$BATS_TEST_TMPDIR/preparation.trace" >&2; return 1; }
  mkdir -p "$BATS_TEST_TMPDIR/recorded"
  cp "$BATS_TEST_TMPDIR/kubectl.args" "$BATS_TEST_TMPDIR/curl.args" "$BATS_TEST_TMPDIR/recorded/"
  scan_integration_token_leaks "$BATS_TEST_TMPDIR/reconcile.trace" || return 1
  scan_integration_token_leaks "$BATS_TEST_TMPDIR/reconcile.out" || return 1
  scan_integration_token_leaks "$BATS_TEST_TMPDIR/preparation.trace" || return 1
  scan_integration_token_leaks "$BATS_TEST_TMPDIR/preparation.out" || return 1
  scan_integration_token_leaks "$BATS_TEST_TMPDIR/recorded" || return 1
  printf '%s\n' cm9vdC1tYXN0ZXI= > "$BATS_TEST_TMPDIR/planted"
  if scan_integration_token_leaks "$BATS_TEST_TMPDIR/planted"; then return 1; fi
  ( set -x; : trace-restored-control; [[ "$-" == *x* ]] ) 2> "$BATS_TEST_TMPDIR/xtrace-control" || return 1
}

@test "the seed credential loader shows no token when called by itself under set -x" {
  already_set='seed-already-set-credential'
  _vault_root_token="$already_set"
  SEED_VAULT_TOKEN=""
  exec 9>"$BATS_TEST_TMPDIR/seed-loader.trace"
  BASH_XTRACEFD=9; export BASH_XTRACEFD
  set -x
  _shopping_cart_seed_token_ensure
  [[ "$-" == *x* ]] || return 1
  set +x
  exec 9>&-
  if grep -qF -- "$already_set" "$BATS_TEST_TMPDIR/seed-loader.trace"; then return 1; fi

  _vault_root_token=""
  exec 9>>"$BATS_TEST_TMPDIR/seed-loader.trace"
  BASH_XTRACEFD=9; export BASH_XTRACEFD
  set -x
  _shopping_cart_seed_token_ensure
  [[ "$-" == *x* ]] || return 1
  set +x
  exec 9>&-
  [ "$_vault_root_token" = "$ROOT_TOKEN" ] || return 1
  if grep -qF -- "$ROOT_TOKEN" "$BATS_TEST_TMPDIR/seed-loader.trace"; then return 1; fi

  printf '%s\n' "$ROOT_TOKEN" > "$BATS_TEST_TMPDIR/planted-token"
  grep -qF -- "$ROOT_TOKEN" "$BATS_TEST_TMPDIR/planted-token" || return 1
}

@test "a refresh without External Secrets still returns 0 and marks that nothing was switched" {
  export LOOKUP_CASE=crd-absent
  if _hostinger_reconcile_vault_cluster_store; then rc=0; else rc=$?; fi
  [ "$rc" -eq 0 ] || return 1
  [ "${_HOSTINGER_STORE_SKIPPED:-0}" -eq 1 ] || return 1

  export LOOKUP_CASE=deploy-absent
  if _hostinger_reconcile_vault_cluster_store; then rc=0; else rc=$?; fi
  [ "$rc" -eq 0 ] || return 1
  [ "${_HOSTINGER_STORE_SKIPPED:-0}" -eq 1 ] || return 1

  unset LOOKUP_CASE
  shopping_cart_apply_vault_token_and_cluster_secret_store() { return 0; }
  vault_seed_hub_into_context() { return 0; }
  shopping_cart_force_vault_secret_reconcile() { return 0; }
  shopping_cart_provision_ghcr_pull_secret() { return 0; }
  if _hostinger_reconcile_vault_cluster_store; then rc=0; else rc=$?; fi
  [ "$rc" -eq 0 ] || return 1
  [ "${_HOSTINGER_STORE_SKIPPED:-0}" -eq 0 ] || return 1
}

@test "a switch in kubernetes mode warns about a left-over vault-token and does not read or delete it" {
  _shopping_cart_resolve_app_context() { printf '%s\n' app-context; }
  printf 'must-not-be-read-token' > "$BATS_TEST_TMPDIR/stored-token"
  HUB_VAULT_CSS_AUTH=kubernetes run shopping_cart_apply_vault_token_and_cluster_secret_store
  [ "$status" -eq 0 ] || return 1
  [[ "$output" == *"WARNING: Secret secrets/vault-token is still on app-context"* ]] || return 1
  if grep -qF '<delete>' "$BATS_TEST_TMPDIR/kubectl.args" || grep -qF 'jsonpath={.data.token}' "$BATS_TEST_TMPDIR/kubectl.args" || grep -qE '<get><secret><vault-token>.*<-o><json>' "$BATS_TEST_TMPDIR/kubectl.args"; then return 1; fi
  if grep -qF 'must-not-be-read-token' <<< "$output"; then return 1; fi

  rm -f "$BATS_TEST_TMPDIR/stored-token" "$BATS_TEST_TMPDIR/kubectl.args"
  HUB_VAULT_CSS_AUTH=kubernetes run shopping_cart_apply_vault_token_and_cluster_secret_store
  [ "$status" -eq 0 ] || return 1
  [[ "$output" != *"WARNING: Secret secrets/vault-token is still"* ]] || return 1

  LOOKUP_SECRET_CASE=error HUB_VAULT_CSS_AUTH=kubernetes run shopping_cart_apply_vault_token_and_cluster_secret_store
  [ "$status" -eq 0 ] || return 1
  [[ "$output" == *"WARNING: could not check whether Secret secrets/vault-token remains on app-context"* ]] || return 1
}

@test "a failed CRD or deployment lookup fails the reconcile, and an absent one does not" {
  export HOSTINGER_HOST=host.example HUB_VAULT_USE_BRIDGE=0
  for mode in crd-error deploy-error; do
    LOOKUP_CASE="$mode"; export LOOKUP_CASE; rm -f "$BATS_TEST_TMPDIR/stored-token"
    run _hostinger_reconcile_vault_cluster_store
    [ "$status" -eq 1 ] || return 1
    [ ! -f "$BATS_TEST_TMPDIR/stored-token" ] || return 1
  done
  for mode in crd-absent deploy-absent; do
    LOOKUP_CASE="$mode"; export LOOKUP_CASE; rm -f "$BATS_TEST_TMPDIR/stored-token"
    run _hostinger_reconcile_vault_cluster_store
    [ "$status" -eq 0 ] || return 1
    [ ! -f "$BATS_TEST_TMPDIR/stored-token" ] || return 1
  done
}
