#!/usr/bin/env bats
# shellcheck disable=SC1091,SC2016,SC2089,SC2090,SC2317,SC2329

setup() {
  exec </dev/null
  ROOT="$(cd "${BATS_TEST_FILENAME%/scripts/tests/plugins/*}" && pwd)" || return 1
  REAL_BASH="$(command -v bash)" REAL_JQ="$(command -v jq)" REAL_BASE64="$(command -v base64)" || return 1
  REAL_PYTHON3="$(command -v python3)" REAL_OPENSSL="$(command -v openssl)" REAL_AWK="$(command -v awk)" || return 1
  REAL_HTPASSWD="$(command -v htpasswd || true)" REAL_XXD="$(command -v xxd || true)"
  STUB_DIR="$BATS_TEST_TMPDIR/scratch" STUB_BIN="$BATS_TEST_TMPDIR/scratch/bin"
  mkdir -p "$STUB_BIN" "$STUB_DIR/home" "$STUB_DIR/tmp" "$STUB_DIR/kube" || return 1
  export HOME="$STUB_DIR/home" TMPDIR="$STUB_DIR/tmp" KUBECONFIG="$STUB_DIR/kube/config"
  export STUB_DIR STUB_LOG="$STUB_DIR/argv" REAL_BASH REAL_JQ REAL_BASE64 REAL_PYTHON3 REAL_OPENSSL REAL_AWK REAL_HTPASSWD REAL_XXD
  : >"$STUB_LOG" || return 1
  printf '0' >"$STUB_DIR/curl-count" || return 1
  [[ "$HOME" == "$BATS_TEST_TMPDIR"/* ]] || return 1
  [[ "$TMPDIR" == "$BATS_TEST_TMPDIR"/* ]] || return 1
  [[ "$KUBECONFIG" == "$BATS_TEST_TMPDIR"/* ]] || return 1

  cat >"$STUB_BIN/curl" <<'STUB'
#!/bin/bash
printf '%s\0' "$0" "$@" >>"$STUB_LOG"
n=$(cat "$STUB_DIR/curl-count"); n=$((n+1)); printf '%s' "$n" >"$STUB_DIR/curl-count"
printf '%s\0' "$@" >"$STUB_DIR/curl-args.$n"
url="${!#}"; printf '%s' "$url" >"$STUB_DIR/curl-url.$n"
header=''; data=''; post=0
while (($#)); do
  case "$1" in
    --header|-H) [[ "$2" == @* ]] && header="${2#@}"; shift 2;;
    --request|-X) [[ "$2" == POST ]] && post=1; shift 2;;
    --data|--data-binary|-d) data="$2"; post=1; shift 2;;
    *) shift;;
  esac
done
[[ -z "$header" ]] || cat "$header" >"$STUB_DIR/curl-header.$n"
if [[ "$data" == @- ]]; then cat >"$STUB_DIR/curl-body.$n"; elif [[ -n "$data" ]]; then printf '%s' "$data" >"$STUB_DIR/curl-body.$n"; fi
if [[ "$post" == 1 ]]; then
  [[ "${CURL_FAIL_SITE:-}" != "${TEST_SITE:-}" ]] || exit 22
  printf '{}'; exit 0
fi
exit 0
STUB
  cat >"$STUB_BIN/kubectl" <<'STUB'
#!/bin/bash
printf '%s\0' "$0" "$@" >>"$STUB_LOG"
# Both sides of "kubectl create | kubectl apply" run at once: one file per process, not a shared counter.
n=$$
printf '%s\0' "$@" >"$STUB_DIR/kubectl-args.$n"
joined=" $* "
if [[ "$joined" == *' exec '* && "$joined" == *' -i '* || "$joined" == *' -f - '* ]]; then cat >"$STUB_DIR/kubectl-stdin.$n"; fi
case "$joined" in
  *'get secret vault-root'*) printf '%s' 'dmF1bHQtc2VudGluZWw=';;
  *'get namespace'*) exit 0;;
  *'config view'*) printf 'https://app.example:6443\n';;
  *'ca'*'crt'*) printf 'Y2Etc2VudGluZWw=';;
  *'.data.token'*) [[ "${TOKEN_EMPTY:-0}" == 1 ]] || printf 'c2Etc2VudGluZWw=';;
esac
exit 0
STUB
  cat >"$STUB_BIN/python3" <<'STUB'
#!/bin/bash
printf '%s\0' "$0" "$@" >>"$STUB_LOG"
if [[ -n "${PYTHON_FAIL_SITE:-}" && "${PYTHON_FAIL_SITE:-}" == "${TEST_SITE:-}" ]]; then
  if [[ "${TEST_SITE}" == 13 && "$*" == *'password=sys.stdin.read()'* ]]; then exit 1; fi
  if [[ "${TEST_SITE}" != 13 && "$*" == *'import json, os'* ]]; then exit 1; fi
fi
if [[ "$*" == *'import secrets'* ]]; then printf 'generated-sentinel-password\n'; exit 0; fi
exec "$REAL_PYTHON3" "$@"
STUB
  cat >"$STUB_BIN/jq" <<'STUB'
#!/bin/bash
printf '%s\0' "$0" "$@" >>"$STUB_LOG"
if [[ -n "${JQ_FAIL_SITE:-}" && "${JQ_FAIL_SITE:-}" == "${TEST_SITE:-}" ]]; then exit 1; fi
exec "$REAL_JQ" "$@"
STUB
  for tool in bash base64 security openssl htpasswd xxd awk; do
    case "$tool" in bash) real="$REAL_BASH";; base64) real="$REAL_BASE64";; security) real='';; openssl) real="$REAL_OPENSSL";; htpasswd) real="$REAL_HTPASSWD";; xxd) real="$REAL_XXD";; awk) real="$REAL_AWK";; esac
    printf '#!/bin/bash\nprintf "%%s\\0" "$0" "$@" >>"$STUB_LOG"\n' >"$STUB_BIN/$tool"
    if [[ "$tool" == security ]]; then printf 'exit 1\n' >>"$STUB_BIN/$tool"
    elif [[ "$tool" == openssl ]]; then printf 'printf openssl-sentinel-password\\n\n' >>"$STUB_BIN/$tool"
    elif [[ -n "$real" ]]; then printf 'exec "%s" "$@"\n' "$real" >>"$STUB_BIN/$tool"
    else printf 'exit 1\n' >>"$STUB_BIN/$tool"; fi
  done
  chmod +x "$STUB_BIN"/* || return 1
  export PATH="$STUB_BIN:$PATH"
  SCRIPT_DIR="$ROOT/scripts"; PLUGINS_DIR="$SCRIPT_DIR/plugins"; export SCRIPT_DIR PLUGINS_DIR
  source "$SCRIPT_DIR/lib/system.sh" || return 1
  source "$SCRIPT_DIR/lib/core.sh" || return 1
  source "$SCRIPT_DIR/plugins/observability.sh" || return 1
  source "$SCRIPT_DIR/plugins/hub_recovery.sh" || return 1
  source "$SCRIPT_DIR/plugins/e2e.sh" || return 1
  _info() { :; }; _warn() { printf '%s\n' "$*" >>"$STUB_DIR/messages"; }; sleep() { :; }
  _observability_alertmanager_auth_file() { printf '%s/am.env' "$STUB_DIR"; }
  _observability_prometheus_auth_file() { printf '%s/prom.env' "$STUB_DIR"; }
  _observability_acg_context() { printf app-context; }
  _observability_refresh_prometheus_auth_proxy() { :; }
  _observability_notify_rotation() { :; }
  _observability_generate_prometheus_basic_auth() { _PROM_BASIC_AUTH_PASSWORD="$PASSWORD"; _PROM_BASIC_AUTH_BCRYPT="$HASH"; }
  E2E_NAMESPACE=secret-argv-test; export E2E_NAMESPACE
}

assert_not_in_args() {
  local value="$1" b64 unpadded
  b64=$(printf '%s' "$value" | "$REAL_BASE64" | tr -d '\n') || return 1
  unpadded="${b64%%=*}"
  if tr '\0' '\n' <"$STUB_LOG" | grep -F -e "$value" -e "$b64" -e "$unpadded" >/dev/null; then return 1; fi
  return 0
}

clear_calls() {
  : >"$STUB_LOG" || return 1
  printf 0 >"$STUB_DIR/curl-count" || return 1
  rm -f "$STUB_DIR"/curl-*.[0-9]* "$STUB_DIR"/kubectl-*.[0-9]* "${TMPDIR:?}"/* || return 1
}

assert_post() {
  local n="$1" url="$2" body="$3" header="$4" got file args
  for file in "$STUB_DIR"/curl-url.*; do
    [[ -f "$file" ]] || continue
    [ "$(cat "$file")" = "$url" ] || continue
    n="${file##*.}"
    args=$(tr '\0' ' ' <"$STUB_DIR/curl-args.$n") || return 1
    [[ "$args" == *'--request POST'* ]] || continue
    break
  done
  [ "$(cat "$STUB_DIR/curl-url.$n")" = "$url" ] || { printf 'no matching POST url=%s count=%s\n' "$url" "$(cat "$STUB_DIR/curl-count")" >&2; return 1; }
  tr '\0' '\n' <"$STUB_DIR/curl-args.$n" | grep -Fx -- '--request' >/dev/null || { printf 'site %s args missing --request\n' "${TEST_SITE:-?}" >&2; tr '\0' ' ' <"$STUB_DIR/curl-args.$n" >&2; return 1; }
  tr '\0' '\n' <"$STUB_DIR/curl-args.$n" | grep -Fx -- 'POST' >/dev/null || return 1
  tr '\0' '\n' <"$STUB_DIR/curl-args.$n" | grep -Fx -- '--data-binary' >/dev/null || return 1
  tr '\0' '\n' <"$STUB_DIR/curl-args.$n" | grep -Fx -- '@-' >/dev/null || return 1
  [ "$(cat "$STUB_DIR/curl-header.$n")" = "$header" ] || return 1
  got=$(cat "$STUB_DIR/curl-body.$n") || return 1
  [ "$got" = "$body" ] || { printf 'body mismatch: expected=%q got=%q\n' "$body" "$got" >&2; return 1; }
}

@test "prometheus seed sends the password on stdin" {
  printf 'positive-control-sentinel\0' >>"$STUB_LOG"
  run assert_not_in_args positive-control-sentinel
  [ "$status" -ne 0 ] || return 1
  : >"$STUB_LOG"
  PASSWORD='@pw"\%d-sentinel'; HASH='hash-sentinel'; TEST_SITE=12; export PASSWORD HASH TEST_SITE
  _PROM_BASIC_AUTH_PASSWORD="$PASSWORD" _PROM_BASIC_AUTH_BCRYPT="$HASH"
  # Golden body below is json.dumps output from the pre-fix helper.
  run _observability_seed_prometheus_vault_entry
  [ "$status" -eq 0 ] || { printf 'alert status=%s output=%s\n' "$status" "$output" >&2; return 1; }
  local golden='{"data": {"user": "admin", "password": "@pw\"\\%d-sentinel", "password_bcrypt": "hash-sentinel"}}'
  assert_post 1 http://127.0.0.1:18200/v1/secret/data/k3d-manager/prometheus-basic-auth "$golden" 'X-Vault-Token: vault-sentinel'
  assert_not_in_args "$PASSWORD" || return 1
  assert_not_in_args "$HASH" || return 1
}

@test "alertmanager login sends the password on stdin" {
  PASSWORD='@pw"\%d-sentinel'; TEST_SITE=13; export PASSWORD TEST_SITE
  run _observability_ensure_alertmanager_login
  [ "$status" -eq 0 ] || { printf 'web config status=%s output=%s\n' "$status" "$output" >&2; return 1; }
  local golden='{"data": {"user": "admin", "password": "generated-sentinel-password"}}'
  assert_post 1 http://127.0.0.1:18200/v1/secret/data/k3d-manager/alertmanager-basic-auth "$golden" 'X-Vault-Token: vault-sentinel'
  assert_not_in_args generated-sentinel-password || return 1
  assert_not_in_args "$PASSWORD" || return 1
}

@test "prometheus rotation sends the password on stdin" {
  PASSWORD='@pw"\%d-sentinel'; HASH='hash-sentinel'; TEST_SITE=15; export PASSWORD HASH TEST_SITE
  run observability_rotate_prometheus_basic_auth
  [ "$status" -eq 0 ] || return 1
  local golden='{"data": {"user": "admin", "password": "@pw\"\\%d-sentinel", "password_bcrypt": "hash-sentinel"}}'
  assert_post 1 http://127.0.0.1:18200/v1/secret/data/k3d-manager/prometheus-basic-auth "$golden" 'X-Vault-Token: vault-sentinel'
  assert_not_in_args "$PASSWORD" || return 1
  assert_not_in_args "$HASH" || return 1
}

@test "prometheus rotation stops and removes the token file when Vault refuses" {
  PASSWORD=unused HASH='hash-sentinel' TEST_SITE=15 CURL_FAIL_SITE=15; export PASSWORD HASH TEST_SITE CURL_FAIL_SITE
  _prometheus_acg_web_config_secret() { : >"$STUB_DIR/went-on"; }
  run observability_rotate_prometheus_basic_auth
  [ "$status" -ne 0 ] || return 1
  [ -s "$STUB_DIR/curl-header.1" ] || return 1
  [ ! -e "$STUB_DIR/went-on" ] || return 1
  [ -z "$(grep -rl 'vault-sentinel' "$TMPDIR")" ] || return 1
}

@test "prometheus web config sends the password on stdin" {
  PASSWORD='@pw"\%d-sentinel'; HASH='hash-sentinel'; TEST_SITE=16; export PASSWORD HASH TEST_SITE
  # First GET is the old empty Vault response; the POST golden is today's helper output.
  CURL_FAIL_SITE=unused export CURL_FAIL_SITE
  run _prometheus_acg_web_config_secret
  [ "$status" -eq 0 ] || return 1
  local golden='{"data": {"user": "admin", "password": "@pw\"\\%d-sentinel", "password_bcrypt": "hash-sentinel"}}'
  assert_post 1 http://127.0.0.1:18200/v1/secret/data/k3d-manager/prometheus-basic-auth "$golden" 'X-Vault-Token: vault-sentinel'
  assert_not_in_args "$PASSWORD" || return 1
  assert_not_in_args "$HASH" || return 1
}

@test "alertmanager login falls back when the write fails" {
  TEST_SITE=13 CURL_FAIL_SITE=13; export TEST_SITE CURL_FAIL_SITE PASSWORD
  PASSWORD=unused
  run _observability_ensure_alertmanager_login
  [ "$status" -eq 0 ] || return 1
  grep -Fx '[observability] Failed to create Alertmanager login secret in Vault — using generated local credentials for this run' "$STUB_DIR/messages" >/dev/null || return 1
  grep -Fx 'ALERTMANAGER_BASIC_AUTH_PASSWORD=generated-sentinel-password' "$STUB_DIR/am.env" >/dev/null || return 1
}

@test "cve reader seed keeps the token out of argv" {
  run _hub_recovery_seed_app_cluster_reader hub app
  [ "$status" -eq 0 ] || return 1
  local exec_file='' f args expected
  expected="$(printf 'vault-sentinel\n{\n  "server": "https://app.example:6443",\n  "caData": "Y2Etc2VudGluZWw=",\n  "bearerToken": "sa-sentinel"\n}')"
  for f in "$STUB_DIR"/kubectl-stdin.*; do [[ -f "$f" ]] || continue; exec_file="$f"; done
  [ -n "$exec_file" ] || { printf 'no exec stdin; calls:\n' >&2; for f in "$STUB_DIR"/kubectl-args.*; do tr '\0' ' ' <"$f" >&2; printf '\n' >&2; done; return 1; }
  [ "$(cat "$exec_file")" = "$expected" ] || { printf 'stdin mismatch: %q\n' "$(cat "$exec_file")" >&2; return 1; }
  assert_not_in_args sa-sentinel || return 1
  assert_not_in_args 'c2Etc2VudGluZWw=' || return 1
  clear_calls || return 1
  TOKEN_EMPTY=1; export TOKEN_EMPTY
  run _hub_recovery_seed_app_cluster_reader hub app
  [ "$status" -eq 0 ] || { printf 'datastore status=%s output=%s\n' "$status" "$output" >&2; return 1; }
  [ "$(find "$STUB_DIR" -name 'kubectl-stdin.*' | wc -l | tr -d ' ')" -eq 0 ] || return 1
}

@test "e2e datastore secret goes through stdin" {
  export E2E_POSTGRES_PASSWORD='@pg"\\%d' E2E_REDIS_PASSWORD=redis-sentinel E2E_RABBITMQ_PASSWORD=rabbit-sentinel E2E_PAYMENT_ENCRYPTION_KEY=payment-sentinel
  run _e2e_provision_datastore_secret "$KUBECONFIG"
  [ "$status" -eq 0 ] || { printf 'datastore status=%s output=%s\n' "$status" "$output" >&2; tr '\0' ' ' <"$STUB_LOG" >&2; return 1; }
  local f manifest key expected
  f=$(find "$STUB_DIR" -name 'kubectl-stdin.*' -print -quit)
  [ -n "$f" ] || return 1
  manifest=$(cat "$f") || return 1
  [ "$(printf '%s' "$manifest" | "$REAL_JQ" -r '.apiVersion')" = v1 ] || return 1
  [ "$(printf '%s' "$manifest" | "$REAL_JQ" -r '.kind')" = Secret ] || return 1
  [ "$(printf '%s' "$manifest" | "$REAL_JQ" -r '.metadata.name')" = e2e-datastore-credentials ] || return 1
  [ "$(printf '%s' "$manifest" | "$REAL_JQ" -r '.metadata.namespace')" = "$E2E_NAMESPACE" ] || return 1
  [ "$(printf '%s' "$manifest" | "$REAL_JQ" -r '.data | keys | sort | join(",")')" = 'payment-encryption-key,postgres-password,rabbitmq-password,redis-password' ] || return 1
  for key in postgres-password redis-password rabbitmq-password payment-encryption-key; do
    case "$key" in postgres-password) expected="$E2E_POSTGRES_PASSWORD";; redis-password) expected="$E2E_REDIS_PASSWORD";; rabbitmq-password) expected="$E2E_RABBITMQ_PASSWORD";; payment-encryption-key) expected="$E2E_PAYMENT_ENCRYPTION_KEY";; esac
    [ "$(printf '%s' "$manifest" | "$REAL_JQ" -r --arg k "$key" '.data[$k]' | "$REAL_BASE64" -d)" = "$expected" ] || { printf 'value mismatch for %s\n' "$key" >&2; return 1; }
    assert_not_in_args "$expected" || return 1
  done
}

@test "e2e keycloak secret goes through stdin" {
  export E2E_KC_CLIENT_SECRET='@client"\\%d' E2E_KC_USER_PASSWORD=user-sentinel
  run _e2e_provision_keycloak_secret "$KUBECONFIG"
  [ "$status" -eq 0 ] || { printf 'keycloak status=%s output=%s\n' "$status" "$output" >&2; tr '\0' ' ' <"$STUB_LOG" >&2; return 1; }
  local f manifest key expected
  f=$(find "$STUB_DIR" -name 'kubectl-stdin.*' -print -quit)
  [ -n "$f" ] || return 1
  manifest=$(cat "$f") || return 1
  [ "$(printf '%s' "$manifest" | "$REAL_JQ" -r '.metadata.name')" = e2e-keycloak-credentials ] || return 1
  [ "$(printf '%s' "$manifest" | "$REAL_JQ" -r '.kind')" = Secret ] || return 1
  [ "$(printf '%s' "$manifest" | "$REAL_JQ" -r '.apiVersion')" = v1 ] || return 1
  [ "$(printf '%s' "$manifest" | "$REAL_JQ" -r '.metadata.namespace')" = "$E2E_NAMESPACE" ] || return 1
  [ "$(printf '%s' "$manifest" | "$REAL_JQ" -r '.data | keys | sort | join(",")')" = 'client-secret,user-password' ] || return 1
  for key in client-secret user-password; do
    case "$key" in client-secret) expected="$E2E_KC_CLIENT_SECRET";; user-password) expected="$E2E_KC_USER_PASSWORD";; esac
    [ "$(printf '%s' "$manifest" | "$REAL_JQ" -r --arg k "$key" '.data[$k]' | "$REAL_BASE64" -d)" = "$expected" ] || { printf 'value mismatch for %s\n' "$key" >&2; return 1; }
    assert_not_in_args "$expected" || return 1
  done
}

@test "a failed json step sends nothing" {
  local site
  for site in 12 13 15 16 17 18 19; do
    clear_calls || { printf 'site %s clear failed\n' "$site" >&2; return 1; }
    TEST_SITE="$site"; export TEST_SITE
    case "$site" in
      12) export PYTHON_FAIL_SITE=12; _PROM_BASIC_AUTH_PASSWORD=secret12 _PROM_BASIC_AUTH_BCRYPT=hash12; run _observability_seed_prometheus_vault_entry;;
      13) export PYTHON_FAIL_SITE=13; run _observability_ensure_alertmanager_login;;
      15) export PYTHON_FAIL_SITE=15; PASSWORD=secret15 HASH=hash15; export PASSWORD HASH; run observability_rotate_prometheus_basic_auth;;
      16) export PYTHON_FAIL_SITE=16; PASSWORD=secret16 HASH=hash16; export PASSWORD HASH; run _prometheus_acg_web_config_secret;;
      17) export JQ_FAIL_SITE=17; run _hub_recovery_seed_app_cluster_reader hub app;;
      18) export JQ_FAIL_SITE=18 E2E_POSTGRES_PASSWORD=p18 E2E_REDIS_PASSWORD=r18 E2E_RABBITMQ_PASSWORD=b18 E2E_PAYMENT_ENCRYPTION_KEY=k18; run _e2e_provision_datastore_secret "$KUBECONFIG";;
      19) export JQ_FAIL_SITE=19 E2E_KC_CLIENT_SECRET=c19 E2E_KC_USER_PASSWORD=u19; run _e2e_provision_keycloak_secret "$KUBECONFIG";;
    esac
    # The failing site may perform Vault GETs, but must never issue a POST, exec -i, or apply -f -.
    for f in "$STUB_DIR"/curl-args.*; do [[ -f "$f" ]] || continue; args=$(tr '\0' ' ' <"$f"); [[ "$args" == *'--request POST'* ]] && { printf 'site %s sent curl POST\n' "$site" >&2; return 1; }; done
    # Site 16 goes on as before the change: it warns and applies the web config with the generated login.
    for f in "$STUB_DIR"/kubectl-args.*; do [[ -f "$f" ]] || continue; args=$(tr '\0' ' ' <"$f"); [[ "$site" == 16 && "$args" == 'apply --context app-context -f - ' ]] && continue; [[ " $args " == *' exec '*' -i '* || " $args " == *' apply '*' -f - '* ]] && { printf 'site %s sent kubectl write: %s\n' "$site" "$args" >&2; return 1; }; done
    [ "$(find "$TMPDIR" -type f | wc -l | tr -d ' ')" -eq 0 ] || { printf 'site %s left a header file\n' "$site" >&2; return 1; }
    if [[ "$site" == 12 || "$site" == 15 ]]; then
      [ "$status" -ne 0 ] || { printf 'site %s returned success\n' "$site" >&2; return 1; }
      [[ "$output" == *'[observability] could not build the Prometheus login for Vault'* ]] || { printf 'site %s missing build warning\n' "$site" >&2; return 1; }
    fi
    if [[ "$site" == 16 ]]; then
      grep -Fx '[observability] Failed to create Prometheus basic auth secret in Vault — using generated web config for this run' "$STUB_DIR/messages" >/dev/null || { printf 'site 16 missing fallback warning\n' >&2; return 1; }
    fi
    if [[ "$site" == 18 || "$site" == 19 ]]; then
      [ "$status" -ne 0 ] || { printf 'site %s did not fail the Secret build\n' "$site" >&2; return 1; }
    fi
    unset JQ_FAIL_SITE PYTHON_FAIL_SITE
  done
}
