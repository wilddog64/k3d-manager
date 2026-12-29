#!/usr/bin/env bats

bats_require_minimum_version 1.5.0

setup() {
  SCRIPT_DIR="$(cd "$BATS_TEST_DIRNAME/../.." && pwd)"
  PLUGINS_DIR="$SCRIPT_DIR/plugins"
  source "$SCRIPT_DIR/lib/system.sh"
  source "$SCRIPT_DIR/plugins/vault.sh"
  source "$SCRIPT_DIR/lib/secret_backends/vault.sh"
  source "$SCRIPT_DIR/lib/dirservices/activedirectory.sh"
  source "$SCRIPT_DIR/lib/directory_service.sh"
  source "$SCRIPT_DIR/plugins/ldap.sh"
  eval "$(declare -f _kubectl | sed '1s/_kubectl/_vault_test_real_kubectl/')"
  _kubectl() { printf '%s\n' "$*" >>"$KUBECTL_LOG.wrapper"; _vault_test_real_kubectl "$@"; }

  TEST_BIN="$BATS_TEST_TMPDIR/bin"
  mkdir -p "$TEST_BIN"
  REAL_JQ="$(command -v jq)"
  REAL_MKTEMP="$(command -v mktemp)"
  REAL_PYTHON3="$(command -v python3)"
  export REAL_JQ REAL_MKTEMP REAL_PYTHON3 TEST_BIN KUBECTL_LOG="$BATS_TEST_TMPDIR/kubectl.log" \
    JQ_LOG="$BATS_TEST_TMPDIR/jq.log" JQ_RC=0 KUBECTL_RC=0
  cat >"$TEST_BIN/kubectl" <<'SH'
#!/bin/sh
printf '%s\n' "$*" >"$KUBECTL_LOG.args"
env >"$KUBECTL_LOG.env"
cat >"$KUBECTL_LOG.stdin"
exit "${KUBECTL_RC:-0}"
SH
  cat >"$TEST_BIN/mktemp" <<'SH'
#!/bin/sh
[ "${FAIL_MKTEMP:-0}" = 1 ] && exit 1
work=$($REAL_MKTEMP "$@") || exit $?
if [ "${FAIL_VALUE_FILE:-0}" = 1 ]; then chmod 500 "$work"; fi
printf '%s\n' "$work"
SH
  cat >"$TEST_BIN/jq" <<'SH'
#!/bin/sh
printf '%s\n' "$*" >>"$JQ_LOG.args"
env >>"$JQ_LOG.env"
if [ -n "${JQ_INSPECT:-}" ]; then
  for arg do
    case "$arg" in */payload.json) folder=${arg%/*};; esac
    case "$arg" in */v0) folder=${arg%/*};; esac
  done
  folder_mode=$(stat -c %a "$folder" 2>/dev/null || stat -f %Lp "$folder")
  file_mode=$(stat -c %a "${folder}/v0" 2>/dev/null || stat -f %Lp "${folder}/v0")
  printf '%s %s\n' "$folder_mode" "$file_mode" >"$JQ_INSPECT"
  printf '%s\n' "$folder" >>"$JQ_INSPECT"
fi
[ "${JQ_RC:-0}" -eq 0 ] || exit "$JQ_RC"
exec "$REAL_JQ" "$@"
SH
  cat >"$TEST_BIN/python3" <<'SH'
#!/bin/sh
printf '%s\n' "$*" >>"$JQ_LOG.python.args"
env >>"$JQ_LOG.python.env"
exec "$REAL_PYTHON3" "$@"
SH
  chmod +x "$TEST_BIN/kubectl" "$TEST_BIN/jq" "$TEST_BIN/mktemp" "$TEST_BIN/python3"
  PATH="$TEST_BIN:$PATH"
  export PATH
  _vault_container_name() { printf 'vault\n'; }
  VAULT_SECRET_BACKEND_NS=secrets
  VAULT_SECRET_BACKEND_RELEASE=vault
  VAULT_SECRET_BACKEND_MOUNT=secret
}

# A kubectl that answers like the cluster and keeps each call in its own files.
cluster_kubectl() {
  CALLS="$BATS_TEST_TMPDIR/calls"; mkdir -p "$CALLS"; export CALLS
  cat >"$TEST_BIN/kubectl" <<'SH'
#!/bin/bash
f=$(mktemp "$CALLS/call.XXXXXX")
input=$(cat)
case " $* " in
  *" vault kv put "*) kind=put ;;
  *ldapsearch*|*ldapadd*|*ldappasswd*) kind=ldap ;;
  *) kind=other ;;
esac
printf '%s\n' "$*" >"$f.$kind.args"; env >"$f.$kind.env"; printf '%s' "$input" >"$f.$kind.stdin"
case " $* " in
  *" vault kv put "*) [[ -n "${REFUSE:-}" && "$input" == *"$REFUSE"* ]] && exit 2; exit 0 ;;
  *"eso/jenkins-admin"*) printf '{"data":{"data":{"password":"madeUpJenkinsPw7"}}}' ;;
  *"vault kv get -format=json"*) [[ -s "$CALLS.existing" ]] || exit 2; cat "$CALLS.existing" ;;
  *"vault kv get -field=password"*) [[ -s "$CALLS.existing" ]] || exit 2; printf 'madeUpOldUserPw7' ;;
  *" get secret "*) printf 'madeUpDirPw7' | base64 ;;
  *" get pod "*) printf 'openldap-0' ;;
  *ldapsearch*) printf 'dn: a\ndn: b\n' ;;
esac
exit 0
SH
  cat >"$TEST_BIN/openssl" <<'SH'
#!/bin/sh
case "$*" in *hex*) printf 'madeUpNewAdminPw7\n' ;; *) printf 'madeUpNewUserPw7\n' ;; esac
SH
  chmod +x "$TEST_BIN/kubectl" "$TEST_BIN/openssl"
}

# deploy_ldap with its neighbours silent; the three wrapped steps and the Vault writes are real.
ldap_neighbours() {
  local name
  for name in _vault_login _ldap_ensure_vault_ready _vault_configure_secret_reader_role _vault_ensure_eso_apps_policy \
    _ldap_ensure_namespace _ldap_apply_eso_resources _eso_apply_vault_cluster_store _ldap_wait_for_secret \
    _ldap_deploy_chart _ldap_sync_admin_password; do
    eval "$name() { return 0; }"
  done
  SCRIPT_DIR="$BATS_TEST_TMPDIR/nothing"
  LDAP_ROTATOR_ENABLED=0 LDAP_LDIF_ENABLED=true LDAP_LDIF_VAULT_PATH=ldap/bootstrap CLUSTER_ROLE=infra ENABLE_JENKINS=1 LDAP_LDIF_FILE=""
}

SECRETS='madeUpJenkinsPw7|madeUpNewAdminPw7|madeUpNewUserPw7|madeUpOldAdminPw7|madeUpOldUserPw7|madeUpDirPw7'

no_secret_in_writes() {
  [ -n "$(find "$CALLS" -name '*.put.args')" ] || { echo "no write to Vault" >&2; return 1; }
  if grep -lE "$SECRETS" "$CALLS"/*.put.args "$CALLS"/*.put.env "$JQ_LOG".args "$JQ_LOG".env >&2; then return 1; fi
  if [ -e "$JQ_LOG.python.args" ] && grep -lE "$SECRETS" "$JQ_LOG.python.args" "$JQ_LOG.python.env" >&2; then return 1; fi
}

@test "T1 T10 deploy_ldap: no password in a Vault write, a helper program or the trace" {
  cluster_kubectl; ldap_neighbours
  local old='{"data":{"data":{"LDAP_ADMIN_USERNAME":"ldap-admin","LDAP_ADMIN_PASSWORD":"madeUpOldAdminPw7","LDAP_CONFIG_PASSWORD":"madeUpOldAdminPw7"}}}'
  local existing backend trace="$BATS_TEST_TMPDIR/deploy-trace"
  for backend in without with; do
    unset -f secret_backend_put
    if [ "$backend" = with ]; then source "$PLUGINS_DIR/../lib/secret_backend.sh"; _secret_backend_load_provider() { :; }; fi
    for existing in "" "$old"; do
      printf '%s' "$existing" >"$CALLS.existing"
      rm -rf "$CALLS"; mkdir -p "$CALLS"; rm -f "$JQ_LOG".*
      (
        trap - DEBUG
        set -x
        deploy_ldap directory openldap
        rc=$?
        case $- in *x*) echo "trace-on:$rc" ;; *) echo "trace-off:$rc" ;; esac
      ) >"$BATS_TEST_TMPDIR/deploy-out" 2>"$trace"
      grep -q 'trace-on:0' "$BATS_TEST_TMPDIR/deploy-out" || { tail -5 "$trace" >&2; return 1; }
      no_secret_in_writes
      grep -q '_no_trace _ldap_import_ldif' "$trace"
      if grep -nE "$SECRETS" "$trace" >&2; then return 1; fi
      if grep -E "$SECRETS" "$BATS_TEST_TMPDIR/deploy-out" >&2; then return 1; fi
      local want=madeUpNewAdminPw7; [ -z "$existing" ] || want=madeUpOldAdminPw7
      cat "$CALLS"/*.put.stdin | jq -se --arg p "$want" 'any(.[]; .LDAP_ADMIN_PASSWORD == $p and .LDAP_CONFIG_PASSWORD == $p and (keys | length) == 8)' >/dev/null
      cat "$CALLS"/*.put.stdin | jq -se 'any(.[]; (.content // "") | contains("userPassword: madeUpJenkinsPw7"))' >/dev/null
      if [ -z "$existing" ]; then
        [ "$(cat "$CALLS"/*.put.stdin | jq -s '[.[] | select(.password == "madeUpNewUserPw7" and .username and .dn)] | length')" = 3 ]
      fi
    done
  done
}

@test "T5 a refused user write warns and the next user is still handled" {
  cluster_kubectl; ldap_neighbours
  export REFUSE='"username":"jenkins-admin"'
  run _no_trace _ldap_import_ldif directory openldap
  [ "$status" -eq 0 ]
  [ "$(grep -c 'failed to store password in Vault for jenkins-admin' <<<"$output")" -eq 1 ]
  [[ "$output" != *'in Vault for chengkai.liang'* && "$output" != *'in Vault for test-user'* ]]
  [ "$(cat "$CALLS"/*.put.stdin | jq -r .username | sort | tr '\n' ' ')" = 'chengkai.liang jenkins-admin test-user ' ]
  grep -lq 'cn=test-user' "$CALLS"/*.ldap.args
}

@test "T5 the backend reports a refused write as a failure" {
  KUBECTL_RC=2
  run _secret_backend_vault_put test password=synthetic
  [ "$status" -ne 0 ]
  [[ "$output" == *'failed to write secret'* ]]
}

@test "T2 T10 AD init: the bind password reaches Vault, but no program's environment and no trace" {
  cluster_kubectl
  source "$SCRIPT_DIR/lib/secret_backend.sh"; _secret_backend_load_provider() { :; }
  _dirservice_activedirectory_validate_config() { return 0; }
  export AD_BIND_PASSWORD=madeUpDirPw7
  AD_BIND_DN=cn=a AD_DOMAIN=example.invalid AD_SERVERS=dc AD_VAULT_SECRET_PATH=ad/test AD_VAULT_KV_MOUNT=secret
  AD_USERNAME_KEY=username AD_PASSWORD_KEY=password AD_DOMAIN_KEY=domain AD_SERVERS_KEY=servers
  env | grep -q '^AD_BIND_PASSWORD=madeUpDirPw7$'
  (
    trap - DEBUG
    set -x
    _dirservice_activedirectory_init directory release vault vault
    rc=$?
    case $- in *x*) echo "trace-on:$rc" ;; esac
    env | grep '^AD_BIND_PASSWORD='
  ) >"$BATS_TEST_TMPDIR/out" 2>"$BATS_TEST_TMPDIR/ad-trace"
  grep -q 'trace-on:0' "$BATS_TEST_TMPDIR/out"
  grep -q '^AD_BIND_PASSWORD=madeUpDirPw7$' "$BATS_TEST_TMPDIR/out"
  no_secret_in_writes
  [ "$(cat "$CALLS"/*.put.stdin | jq -r .password)" = madeUpDirPw7 ]
  grep -q '_no_trace _dirservice_activedirectory_create_credentials' "$BATS_TEST_TMPDIR/ad-trace"
  if grep -n madeUpDirPw7 "$BATS_TEST_TMPDIR/ad-trace" >&2; then return 1; fi
}

@test "T3 the backend splits at the first equals sign" {
  _secret_backend_vault_put test 'password=made=up==' 'empty='
  jq -e '. == {password: "made=up==", empty: ""}' "$KUBECTL_LOG.stdin" >/dev/null
}

@test "T7 a value that was not written completely never reaches Vault" {
  printf() { builtin printf "$@"; [[ "${2:-}" != cut-value ]]; }
  run _vault_kv_put_stream secrets vault secret/test key cut-value
  [ "$status" -ne 0 ]
  [ ! -e "$KUBECTL_LOG.args" ]
  run _vault_kv_put_stream secrets vault secret/test key whole-value
  [ "$status" -eq 0 ]
  [ -e "$KUBECTL_LOG.args" ]
}

@test "T3 the helper keeps a newline at the end" {
  _vault_kv_put_stream secrets vault secret/test content $'made-up\n\n'
  jq -e '.content == "made-up\n\n"' "$KUBECTL_LOG.stdin" >/dev/null
}

@test "T1 backend sends write values only in stdin" {
  secret='made-up-password-91'
  run _secret_backend_vault_put test "password=$secret" "note=public"
  [ "$status" -eq 0 ]
  if grep -Fq "$secret" "$KUBECTL_LOG.args" "$KUBECTL_LOG.env" "$JQ_LOG.args" "$JQ_LOG.env"; then return 1; fi
  [ "$(cat "$KUBECTL_LOG.stdin" | jq -r '.password')" = "$secret" ]
}

@test "T1 LDAP admin fallback sends fields on stdin without invoking python3" {
  unset -f secret_backend_put
  _vault_exec() { return 0; }
  _ldap_generate_or_load_admin_creds() {
    _LDAP_ADMIN_CRED_USERNAME=made-up-user
    _LDAP_ADMIN_CRED_ADMIN_PASS=made-up-ldap-admin-password
    _LDAP_ADMIN_CRED_CONFIG_PASS=made-up-ldap-config-password
  }
  run _no_trace _ldap_seed_admin_secret
  [ "$status" -eq 0 ]
  [ "$(cat "$KUBECTL_LOG.stdin" | jq -r '.LDAP_ADMIN_PASSWORD')" = 'made-up-ldap-admin-password' ]
  if grep -Fq 'made-up-ldap-admin-password' "$KUBECTL_LOG.args" "$KUBECTL_LOG.env" "$JQ_LOG.args" "$JQ_LOG.env" "$JQ_LOG.python.args" "$JQ_LOG.python.env"; then return 1; fi
}

@test "T3 LDAP LDIF fallback preserves its heredoc newline and backend preserves the raw value" {
  unset -f secret_backend_put
  _vault_exec() { return 0; }
  _ldap_build_ldif_content() { _LDAP_LDIF_CONTENT=$'dn: dc=example\nvalue=made-up'; }
  LDAP_LDIF_ENABLED=true LDAP_LDIF_VAULT_PATH=ldap/test
  run _no_trace _ldap_seed_ldif_secret
  [ "$status" -eq 0 ]
  jq -e --arg expected $'dn: dc=example\nvalue=made-up' '.content == ($expected + "\n")' "$KUBECTL_LOG.stdin" >/dev/null
  run _secret_backend_vault_put ldap/test content=made-up
  [ "$status" -eq 0 ]
  jq -e '.content == "made-up"' "$KUBECTL_LOG.stdin" >/dev/null
}

@test "T2 AD credential export state is restored after backend failure" {
  AD_BIND_DN='cn=bind,dc=example'
  AD_BIND_PASSWORD='made-up-ad-password'
  AD_DOMAIN='example.invalid'
  AD_SERVERS='ldap://example.invalid'
  AD_USERNAME_KEY=username AD_PASSWORD_KEY=password AD_DOMAIN_KEY=domain AD_SERVERS_KEY=servers
  AD_VAULT_SECRET_PATH=ad/test AD_VAULT_KV_MOUNT=secret
  export AD_BIND_PASSWORD
  _err() { printf '%s\n' "$(export -p | grep AD_BIND_PASSWORD || true)" >"$BATS_TEST_TMPDIR/ad-export"; }
  secret_backend_put() {
    [ "$(export -p | grep -c ' AD_BIND_PASSWORD=')" -eq 0 ] || return 99
    return "${BACKEND_RC:-0}"
  }
  BACKEND_RC=2
  if _no_trace _dirservice_activedirectory_create_credentials vault ad/test secrets vault; then rc=0; else rc=$?; fi
  [ "$rc" -eq 1 ]
  [[ "$(export -p | grep AD_BIND_PASSWORD)" == *'made-up-ad-password'* ]]
  BACKEND_RC=0
  _no_trace _dirservice_activedirectory_create_credentials vault ad/test secrets vault
  [[ "$(export -p | grep AD_BIND_PASSWORD)" == *'made-up-ad-password'* ]]
}

@test "T3 rawfile preserves empty, multiline, quote, slash, unicode and equals bytes" {
  value=$'line one\nquote=" % = slash\\ café\nlast'
  run _vault_kv_put_stream secrets vault secret/test content "$value"
  [ "$status" -eq 0 ]
  [ "$(cat "$KUBECTL_LOG.stdin" | jq -r '.content')" = "$value" ]
  lines="$(wc -l < "$KUBECTL_LOG.stdin" | tr -d ' ')"
  [ "$lines" -le 1 ] || { cat "$KUBECTL_LOG.stdin" >&2; printf 'line count=%s\n' "$lines" >&2; return 1; }
  run _vault_kv_put_stream secrets vault secret/test empty ''
  [ "$status" -eq 0 ]
  [ "$(cat "$KUBECTL_LOG.stdin" | jq -r '.empty')" = '' ]
}

@test "T4 at-sign and dash values are literal JSON strings" {
  for value in '@made-up-file' '-'; do
    run _vault_kv_put_stream secrets vault secret/test value "$value"
    [ "$status" -eq 0 ]
    [ "$(cat "$KUBECTL_LOG.stdin" | jq -r '.value')" = "$value" ]
  done
}

@test "T5 refused writes return the kubectl status without an _err" {
  KUBECTL_RC=2
  run _vault_kv_put_stream secrets vault secret/test password synthetic
  [ "$status" -eq 2 ]
  [[ "$output" != *'ERROR: failed to execute'* ]]
  [[ "$(cat "$KUBECTL_LOG.wrapper")" == *'--no-exit'* ]]
}

@test "T6 absent container name uses no -c and pod failure is returned" {
  _vault_container_name() { printf '\n'; }
  KUBECTL_RC=1
  run _vault_kv_put_stream secrets vault secret/test key value
  [ "$status" -eq 1 ]
  [[ "$(cat "$KUBECTL_LOG.args")" != *' -c '* ]]
}

@test "T7 preparation failures never invoke kubectl and a good call is the control" {
  JQ_RC=9
  run _vault_kv_put_stream secrets vault secret/test key value
  [ "$status" -ne 0 ]
  [ ! -e "$KUBECTL_LOG.args" ]
  JQ_RC=0
  FAIL_MKTEMP=1; export FAIL_MKTEMP
  run _vault_kv_put_stream secrets vault secret/test key value
  [ "$status" -ne 0 ]
  [ ! -e "$KUBECTL_LOG.args" ]
  FAIL_MKTEMP=0
  FAIL_VALUE_FILE=1; export FAIL_VALUE_FILE
  run _vault_kv_put_stream secrets vault secret/test key value
  [ "$status" -ne 0 ]
  [ ! -e "$KUBECTL_LOG.args" ]
  FAIL_VALUE_FILE=0
  if ( trap '' XFSZ; ulimit -f 0; _vault_kv_put_stream secrets vault secret/test key value ); then
    printf 'value write unexpectedly succeeded with a zero file-size limit\n' >&2
    return 1
  fi
  [ ! -e "$KUBECTL_LOG.args" ]
  run _vault_kv_put_stream secrets vault secret/test key value orphan
  [ "$status" -ne 0 ]
  [ ! -e "$KUBECTL_LOG.args" ]
  run _vault_kv_put_stream secrets vault secret/test key value
  [ "$status" -eq 0 ]
  [ -e "$KUBECTL_LOG.args" ]
}

@test "T7 missing jq does not write to Vault" {
  no_jq="$BATS_TEST_TMPDIR/no-jq"
  mkdir -p "$no_jq"
  ln -s "$REAL_MKTEMP" "$no_jq/mktemp"
  PATH="$no_jq" run -127 _vault_kv_put_stream secrets vault secret/test key value
  [ "$status" -ne 0 ]
  [ ! -e "$KUBECTL_LOG.args" ]
}

@test "T8 staging files are private and removed after the call" {
  JQ_INSPECT="$BATS_TEST_TMPDIR/staging"; export JQ_INSPECT
  run _vault_kv_put_stream secrets vault secret/test key value
  [ "$status" -eq 0 ]
  [ "$(head -n 1 "$JQ_INSPECT")" = '700 600' ] || { cat "$JQ_INSPECT" >&2; return 1; }
  folder="$(tail -n 1 "$JQ_INSPECT")"
  [ ! -e "$folder" ]
  rm -f "$JQ_INSPECT"
  JQ_RC=9
  run _vault_kv_put_stream secrets vault secret/test key value
  [ "$status" -ne 0 ]
  folder="$(tail -n 1 "$JQ_INSPECT")"
  [ ! -e "$folder" ]
}

@test "T9 caller umask and EXIT trap survive the helper" {
  umask 027
  (
    trap 'printf preserved >"$BATS_TEST_TMPDIR/exit-trap"' EXIT
    _vault_kv_put_stream secrets vault secret/test key value || exit 1
    umask >"$BATS_TEST_TMPDIR/umask"
    trap -p EXIT >"$BATS_TEST_TMPDIR/trap"
    printf '%s' "${work:-unset}" >"$BATS_TEST_TMPDIR/work"
  )
  [ "$(cat "$BATS_TEST_TMPDIR/umask")" = 0027 ]
  grep -q 'exit-trap' "$BATS_TEST_TMPDIR/trap"
  [ "$(cat "$BATS_TEST_TMPDIR/exit-trap")" = preserved ]
  [ "$(cat "$BATS_TEST_TMPDIR/work")" = unset ]
}

@test "T10 directory credential trace stays private and xtrace returns after success and failure" {
  AD_BIND_DN='cn=trace,dc=example'
  AD_BIND_PASSWORD='made-up-caller-trace-password'
  AD_DOMAIN='example.invalid'
  AD_SERVERS='ldap://example.invalid'
  AD_USERNAME_KEY=username AD_PASSWORD_KEY=password AD_DOMAIN_KEY=domain AD_SERVERS_KEY=servers
  AD_VAULT_SECRET_PATH=ad/test AD_VAULT_KV_MOUNT=secret
  DIRECTORY_SERVICE_PROVIDER=activedirectory
  _directory_service_load_provider activedirectory
  secret_backend_put() { return "${BACKEND_RC:-0}"; }
  _err() { return 0; }
  trace="$BATS_TEST_TMPDIR/caller-trace"
  (
    trap - DEBUG
    set -x
    if dirservice_create_credentials vault ad/test secrets vault; then rc=0; else rc=$?; fi
    case $- in *x*) printf 'trace-restored:%s\n' "$rc";; *) exit 9;; esac
  ) >"$BATS_TEST_TMPDIR/caller-out" 2>"$trace"
  grep -q 'trace-restored:0' "$BATS_TEST_TMPDIR/caller-out"
  if grep -Fq 'made-up-caller-trace-password' "$trace"; then cat "$trace" >&2; return 1; fi
  BACKEND_RC=2; export BACKEND_RC
  (
    trap - DEBUG
    set -x
    if dirservice_create_credentials vault ad/test secrets vault; then rc=0; else rc=$?; fi
    case $- in *x*) printf 'trace-restored:%s\n' "$rc";; *) exit 9;; esac
  ) >"$BATS_TEST_TMPDIR/caller-out" 2>"$trace"
  grep -q 'trace-restored:1' "$BATS_TEST_TMPDIR/caller-out"
  if grep -Fq 'made-up-caller-trace-password' "$trace"; then cat "$trace" >&2; return 1; fi
}

@test "T11 helper disables internal xtrace and returns with tracing enabled" {
  trace="$BATS_TEST_TMPDIR/trace"
  ( trap - DEBUG; set -x; _vault_kv_put_stream secrets vault secret/test password made-up-trace-value ) 2>"$trace"
  grep -v '^+ _vault_kv_put_stream ' "$trace" >"$BATS_TEST_TMPDIR/trace-inner"
  if grep -Fq 'made-up-trace-value' "$BATS_TEST_TMPDIR/trace-inner"; then cat "$trace" >&2; return 1; fi
  set -x
  _vault_kv_put_stream secrets vault secret/test password made-up-trace-value >/dev/null 2>&1
  case $- in *x*) ;; *) return 1 ;; esac
  set +x
}

@test "T12 malformed backend input reports its position without content" {
  run _secret_backend_vault_put test 'made-up-invalid-secret'
  [ "$status" -ne 0 ]
  [[ "$output" == *'position 1'* ]]
  [[ "$output" != *'made-up-invalid-secret'* ]]
}
