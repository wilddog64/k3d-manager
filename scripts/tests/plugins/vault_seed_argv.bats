#!/usr/bin/env bats
# shellcheck disable=SC1091,SC2016,SC2317,SC2329

setup() {
  exec </dev/null
  ROOT="$(cd "${BATS_TEST_FILENAME%/scripts/tests/plugins/*}" && pwd)"
  REAL_JQ="$(command -v jq)"
  REAL_BASE64="$(command -v base64)"; REAL_BASH="$(command -v bash)"
  REAL_OPENSSL="$(command -v openssl || true)"; REAL_AWK="$(command -v awk)"
  TEST_TMPDIR="$BATS_TEST_TMPDIR/scratch"; STUB_BIN="$TEST_TMPDIR/bin"
  mkdir -p "$STUB_BIN" "$TEST_TMPDIR/home" "$TEST_TMPDIR/tmp" "$TEST_TMPDIR/kube"
  export HOME="$TEST_TMPDIR/home" TMPDIR="$TEST_TMPDIR/tmp" KUBECONFIG="$TEST_TMPDIR/kube/config"
  export STUB_DIR="$TEST_TMPDIR" STUB_LOG="$TEST_TMPDIR/argv" REAL_JQ REAL_BASE64 REAL_BASH REAL_OPENSSL REAL_AWK
  : >"$STUB_LOG"; printf 0 >"$STUB_DIR/count"
  [[ "$HOME" == "$BATS_TEST_TMPDIR"/* && "$TMPDIR" == "$BATS_TEST_TMPDIR"/* && "$KUBECONFIG" == "$BATS_TEST_TMPDIR"/* ]]

  cat >"$STUB_BIN/kubectl" <<'STUB'
#!/bin/bash
printf '%s\0' "$0" "$@" >>"$STUB_LOG"
n=$(cat "$STUB_DIR/count"); n=$((n+1)); printf '%s' "$n" >"$STUB_DIR/count"
printf '%s\0' "$@" >"$STUB_DIR/args.$n"
joined=" $* "
if [[ "$joined" == *' exec '* && "$joined" == *' -i '* || "$joined" == *' -f - '* ]]; then cat >"$STUB_DIR/stdin.$n"; fi
case "$joined" in
 *'config get-contexts -o name'*) printf 'app-context\n'; exit 0;;
 *'get secret vault-root'*'app-context'*) printf '%s' "$(printf '%s' app-root-sentinel | "$REAL_BASE64")"; exit 0;;
 *'get secret vault-root'*) printf '%s' "$(printf '%s' hub-root-sentinel | "$REAL_BASE64")"; exit 0;;
 *'get pod '*containers\[0\].name*) printf vault; exit 0;;
 *'port-forward'*) exit 0;;
 *'vault token lookup'*) exit 0;;
 *'vault kv get'*) exit 2;;
 *'vault kv put'*) exit "${VAULT_PUT_RC:-0}";;
esac
if [[ "${KUBECTL_APPLY_FAIL:-0}" == 1 && "$joined" == *' apply '* ]]; then
  "$REAL_JQ" -e '.metadata.name == "vault-seed-backup"' "$STUB_DIR/stdin.$n" >/dev/null 2>&1 && exit 1
fi
exit 0
STUB
  cat >"$STUB_BIN/curl" <<'STUB'
#!/bin/bash
printf '%s\0' "$0" "$@" >>"$STUB_LOG"
n=$(cat "$STUB_DIR/curl-count" 2>/dev/null || printf 0); n=$((n+1)); printf '%s' "$n" >"$STUB_DIR/curl-count"
printf '%s\0' "$@" >"$STUB_DIR/curl-args.$n"
url="${!#}"; body=0
while (($#)); do
 case "$1" in
  --config) cat "$2" >"$STUB_DIR/curl-config.$n" 2>/dev/null || :; shift 2;;
  -H) case "$2" in @*) cat "${2#@}" >"$STUB_DIR/curl-header.$n" 2>/dev/null || :;; esac; shift 2;;
  --data-binary|-d|--data) body=1; [[ "$2" == @- ]] && cat >"$STUB_DIR/curl-body.$n" || printf '%s' "$2" >"$STUB_DIR/curl-body.$n"; shift 2;;
  *) shift;;
 esac
done
if [[ "$url" == */v1/secret/data/github/pat && "${CURL_VAULT_URL_MODE:-source}" == fail7 ]]; then
 printf 'curl: (7) refused\n' >&2
 exit 7
fi
if [[ "$url" == */v1/secret/data/github/pat && "${CURL_VAULT_URL_MODE:-source}" == control ]]; then
 printf '{"data":{"data":{"token":"pat-sentinel"}}}'
 exit 0
fi
if [[ "$url" == */v1/secret/data/* && "$body" == 0 ]]; then
 key="${url##*/v1/secret/data/}"; value="source-value-${key//\//-}"
 [[ "$key" == redis/cart ]] && value='@sentinel "quote" \\ percent %d'
 "$REAL_JQ" -cn --arg value "$value" '{data:{data:{value:$value}}}'
fi
if [[ "$url" == *github.com/user ]]; then printf 401; fi
[[ "$body" == 1 && "${CURL_WRITE_RC:-0}" != 0 ]] && exit "$CURL_WRITE_RC"
exit 0
STUB
  for tool in jq bash base64 openssl security xxd awk; do
    case "$tool" in jq) real="$REAL_JQ";; bash) real="$REAL_BASH";; base64) real="$REAL_BASE64";; openssl) real="$REAL_OPENSSL";; security) real="";; xxd) real="$(command -v xxd || true)";; awk) real="$REAL_AWK";; esac
    { printf '#!/bin/bash\nprintf "%%s\\0" "$0" "$@" >>"$STUB_LOG"\n'; } >"$STUB_BIN/$tool"
    if [[ "$tool" == jq ]]; then
      {
        printf '[[ "${JQ_FAIL_MANIFEST:-0}" == 1 && " $* " == *" -sc "* ]] && exit 1\n'
        printf '[[ "${JQ_FAIL_SECRET:-0}" == 1 && " $* " == *" --arg key "* ]] && exit 1\n'
        printf 'exec "%s" "$@"\n' "$real"
      } >>"$STUB_BIN/$tool"
    elif [[ "$tool" == security ]]; then printf 'exit 1\n' >>"$STUB_BIN/$tool"
    elif [[ "$tool" == openssl ]]; then printf 'printf openssl-sentinel-password\n' >>"$STUB_BIN/$tool"
    elif [[ -n "$real" ]]; then printf 'exec "%s" "$@"\n' "$real" >>"$STUB_BIN/$tool"
    else printf 'exit 1\n' >>"$STUB_BIN/$tool"; fi
  done
  cat >"$STUB_BIN/head" <<'STUB'
#!/bin/bash
printf '%s\0' "$0" "$@" >>"$STUB_LOG"
printf '@password-sentinel-with-enough-length'
STUB
  chmod +x "$STUB_BIN"/*
  export PATH="$STUB_BIN:$PATH"
  SCRIPT_DIR="$ROOT/scripts"; PLUGINS_DIR="$SCRIPT_DIR/plugins"; export SCRIPT_DIR PLUGINS_DIR
  source "$SCRIPT_DIR/lib/system.sh"; source "$SCRIPT_DIR/lib/core.sh"
  source "$SCRIPT_DIR/plugins/vault.sh"; source "$SCRIPT_DIR/plugins/keycloak.sh"; source "$SCRIPT_DIR/plugins/argocd.sh"
  _info() { :; }; _warn() { :; }; sleep() { :; }
  _err() { printf '%s\n' "$*" >&2; exit 1; }
  _secret_store_data() { printf '%s\0' "$@" >>"$STUB_DIR/secret-store-call"; }
}
teardown() { [[ "${KEEP_STUBS:-0}" == 1 ]] || rm -rf "$TEST_TMPDIR"; }
assert_not_in_args() {
 local v="$1" b
 b=$(printf '%s' "$v" | "$REAL_BASE64" | tr -d '\n')
 local unpadded="${b%%=*}"
 if tr '\0' '\n' <"$STUB_LOG" | grep -F -e "$v" -e "$b" -e "$unpadded" >/dev/null; then return 1; fi
}
hub_seed() { vault_seed_hub_into_context app-context; }
clear_hub_case() {
 rm -f "$STUB_DIR/curl-count" "$STUB_DIR"/args.* "$STUB_DIR"/stdin.* "$STUB_DIR"/curl-body.* "$STUB_DIR"/curl-config.*
 printf 0 >"$STUB_DIR/count"
 : >"$STUB_LOG"
}
backup_apply_count() {
 local f n args count=0
 for f in "$STUB_DIR"/args.*; do
  [[ -f "$f" ]] || continue
  n="${f##*.}"
  [[ -f "$STUB_DIR/stdin.$n" ]] || continue
  if "$REAL_JQ" -e '.kind=="Secret" and .metadata.name=="vault-seed-backup"' "$STUB_DIR/stdin.$n" >/dev/null 2>&1; then count=$((count+1)); fi
 done
 printf '%s' "$count"
}
capture_last_put() {
 local f n args max=0
 PUT_STDIN="" PUT_ARGS=""
 for f in "$STUB_DIR"/args.*; do
  [[ -f "$f" ]] || continue
  args=$(tr '\0' ' ' <"$f")
  n="${f##*.}"
  if (( n > max )) && [[ "$args" == *'vault kv put'* ]]; then max="$n"; PUT_STDIN="$STUB_DIR/stdin.$n"; PUT_ARGS="$args"; fi
 done
 [[ -n "$PUT_STDIN" && -f "$PUT_STDIN" ]]
}
assert_no_vault_put() {
 local f args
 for f in "$STUB_DIR"/args.*; do
  [[ -f "$f" ]] || continue
  args=$(tr '\0' ' ' <"$f")
  [[ "$args" != *'vault kv put'* ]] || return 1
 done
}

@test "secret builders match kubectl create secret generic --dry-run=client" {
 local entries got expected
 : >"$STUB_LOG"
 entries="$(printf alpha | _k8s_secret_entry first)
$(printf beta | _k8s_secret_entry second)"
 got=$(printf '%s\n' "$entries" | _k8s_secret_manifest sample apps)
 assert_not_in_args alpha
 assert_not_in_args beta
 # Captured from kubectl v1.37.4 on the m4, 2026-12-23: create secret generic sample -n apps --from-literal=first=alpha --from-literal=second=beta --dry-run=client -o json
 expected='{"apiVersion":"v1","data":{"first":"YWxwaGE=","second":"YmV0YQ=="},"kind":"Secret","metadata":{"name":"sample","namespace":"apps"}}'
 [ "$(printf '%s' "$got" | "$REAL_JQ" -Sc '.')" = "$(printf '%s' "$expected" | "$REAL_JQ" -Sc '.')" ]
 run _k8s_secret_manifest sample apps </dev/null
 [ "$status" -ne 0 ]
 [ -z "$output" ]
 printf 'sentinel-positive-control\0' >>"$STUB_LOG"
 run assert_not_in_args sentinel-positive-control; [ "$status" -ne 0 ]
}

@test "hub seed copies every key without a secret argument" {
 run hub_seed; [ "$status" -eq 0 ]
 [ "$(cat "$STUB_DIR/curl-count")" -eq 28 ]
 local i key value body expected
 i=0
 for key in redis/cart redis/orders-cache postgres/orders postgres/products postgres/payment payment/encryption payment/stripe payment/paypal rabbitmq/default minio/credentials ldap/admin keycloak/admin keycloak/clients github/pat; do
  i=$((i+1)); value="source-value-${key//\//-}"; [[ "$key" == redis/cart ]] && value='@sentinel "quote" \\ percent %d'
  body=$(cat "$STUB_DIR/curl-body.$((i*2))")
  expected=$("$REAL_JQ" -cn --arg value "$value" '{data:{value:$value}}')
  [[ "$body" == "$expected" ]] || { printf 'key=%s body=%s expected=%s\n' "$key" "$body" "$expected" >&2; return 1; }
  assert_not_in_args "$value"
  tr '\0' '\n' <"$STUB_DIR/curl-args.$((i*2))" | grep -Fx "http://localhost:18251/v1/secret/data/$key" >/dev/null
 done
}

@test "hub seed backup secret holds the same data" {
 : >"$STUB_LOG"
 run hub_seed; [ "$status" -eq 0 ]
 local file key val got found=0 checked=0
 for file in "$STUB_DIR"/stdin.*; do
  [[ -f "$file" ]] || continue
  if "$REAL_JQ" -e '.kind=="Secret" and .metadata.name=="vault-seed-backup"' "$file" >/dev/null 2>&1; then found=1; break; fi
 done
 [ "$found" -eq 1 ]; [ "$("$REAL_JQ" '.data|length' "$file")" -eq 14 ]
 for key in redis__cart redis__orders-cache postgres__orders postgres__products postgres__payment payment__encryption payment__stripe payment__paypal rabbitmq__default minio__credentials ldap__admin keycloak__admin keycloak__clients github__pat; do
  val="source-value-${key//__/-}"; [[ "$key" == redis__cart ]] && val='@sentinel "quote" \\ percent %d'
  got=$("$REAL_JQ" -r --arg k "$key" '.data[$k]' "$file" | "$REAL_BASE64" -d | "$REAL_JQ" -r .value)
  [[ "$got" == "$val" ]] || { printf 'key=%s got=%q val=%q\n' "$key" "$got" "$val" >&2; return 1; }
  val=$("$REAL_JQ" -r --arg k "$key" '.data[$k]' "$file" | "$REAL_BASE64" -d)
  assert_not_in_args "$val"
  checked=$((checked + 1))
 done
 [ "$checked" -eq 14 ]
}

@test "hub seed stops when a write or the backup fails" {
 clear_hub_case; export CURL_WRITE_RC=22; run hub_seed
 [ "$status" -ne 0 ]; [[ "$output" == *"redis/cart"* ]]; [ "$(backup_apply_count)" -eq 0 ]; unset CURL_WRITE_RC
 clear_hub_case; export JQ_FAIL_MANIFEST=1; run hub_seed
 [ "$status" -ne 0 ]; [ "$(backup_apply_count)" -eq 0 ]; unset JQ_FAIL_MANIFEST
 clear_hub_case; export KUBECTL_APPLY_FAIL=1; run hub_seed
 [ "$status" -ne 0 ]; [[ "$(backup_apply_count)" -eq 1 ]] || { printf 'apply count=%s output=%s\n' "$(backup_apply_count)" "$output" >&2; ls "$STUB_DIR"/args.* "$STUB_DIR"/stdin.* >&2; return 1; }; unset KUBECTL_APPLY_FAIL
}

@test "vault login decodes the root token without an argument" {
 run _vault_login secrets vault; [ "$status" -eq 0 ]
 assert_not_in_args hub-root-sentinel
 local f n args first found=0
 for f in "$STUB_DIR"/args.*; do
  [[ -f "$f" ]] || continue
  args=$(tr '\0' ' ' <"$f"); [[ "$args" == *'vault token lookup'* ]] || continue
  n="${f##*.}"; [[ -f "$STUB_DIR/stdin.$n" ]] || { printf 'lookup args=%s lacks stdin.%s\n' "$args" "$n" >&2; false; }
  IFS= read -r first <"$STUB_DIR/stdin.$n" || [[ -n "$first" ]]
  [ "$first" = hub-root-sentinel ]; found=1; break
 done
 [ "$found" -eq 1 ]
}

@test "ldap service account seed sends json on stdin" {
 LDAP_JENKINS_SERVICE_ACCOUNT_DESCRIPTION='Jenkins LDAP service account'; export LDAP_JENKINS_SERVICE_ACCOUNT_DESCRIPTION
 _vault_seed_ldap_service_accounts secrets vault
 capture_last_put
 local data
 data=$(tail -n +2 "$PUT_STDIN")
 IFS= read -r first <"$PUT_STDIN"
 [[ "$first" == hub-root-sentinel ]] || { printf 'first=%q stdin=' "$first" >&2; cat "$PUT_STDIN" >&2; return 1; }
 [[ "$PUT_ARGS" == *'vault kv put secret/ldap/service-accounts/jenkins-admin - '* ]]
 [ "$("$REAL_JQ" -r .password <<<"$data")" = openssl-sentinel-password ]
 assert_not_in_args openssl-sentinel-password
 [ "$("$REAL_JQ" -r .description <<<"$data")" = 'Jenkins LDAP service account' ]
 LDAP_JENKINS_SERVICE_ACCOUNT_DESCRIPTION=; export LDAP_JENKINS_SERVICE_ACCOUNT_DESCRIPTION
 _vault_seed_ldap_service_accounts secrets vault
 capture_last_put; data=$(tail -n +2 "$PUT_STDIN")
 [ "$("$REAL_JQ" -r .group_cn <<<"$data")" = 'it develop' ]
 [ "$("$REAL_JQ" -r .description <<<"$data")" = 'Jenkins LDAP service account' ]
 assert_not_in_args openssl-sentinel-password
}

@test "keycloak admin seed sends json on stdin" {
 export VAULT_PUT_RC=2; run _keycloak_seed_vault_admin_secret; [ "$status" -ne 0 ]; [[ "$output" == *'(exit code 2)'* ]]
 capture_last_put
 local json; json=$(tail -n +2 "$PUT_STDIN")
 [ "$("$REAL_JQ" -r --arg k "$KEYCLOAK_ADMIN_PASSWORD_KEY" '.[$k]' <<<"$json")" = '@password-sentinel-with-enough-length' ]
 [[ "$PUT_ARGS" == *'vault kv put secret/keycloak/admin - '* ]]
 assert_not_in_args '@password-sentinel-with-enough-length'
 assert_not_in_args @password-sentinel-with-enough-length
 rm -f "$STUB_DIR"/args.* "$STUB_DIR"/stdin.*; printf 0 >"$STUB_DIR/count"
 export VAULT_PUT_RC=0 JQ_FAIL_SECRET=1; : >"$STUB_LOG"
 run _keycloak_seed_vault_admin_secret; [ "$status" -eq 1 ]
 assert_no_vault_put
}

@test "argocd admin seed sends json on stdin" {
 export VAULT_PUT_RC=2; run _argocd_seed_vault_admin_secret; [ "$status" -ne 0 ]; [[ "$output" == *'(exit code 2)'* ]]
 capture_last_put
 local json; json=$(tail -n +2 "$PUT_STDIN")
 [ "$("$REAL_JQ" -r --arg k "$ARGOCD_ADMIN_PASSWORD_KEY" '.[$k]' <<<"$json")" = '@password-sentinel-with-enough-length' ]
 [[ "$PUT_ARGS" == *'vault kv put secret/argocd/admin - '* ]]
 assert_not_in_args '@password-sentinel-with-enough-length'
 assert_not_in_args @password-sentinel-with-enough-length
 rm -f "$STUB_DIR"/args.* "$STUB_DIR"/stdin.*; printf 0 >"$STUB_DIR/count"
 export VAULT_PUT_RC=0 JQ_FAIL_SECRET=1; : >"$STUB_LOG"
 run _argocd_seed_vault_admin_secret; [ "$status" -eq 1 ]
 assert_no_vault_put
}

@test "argocd reads the github token without a vault token argument" {
 _vault_local_port=18250; export CURL_VAULT_URL_MODE=control
 run _argocd_ensure_ghcr_pull_secret
 [ "$status" -eq 0 ]
 assert_not_in_args hub-root-sentinel
 grep -aq 'X-Vault-Token: hub-root-sentinel' "$STUB_DIR"/curl-header.*
 tr '\0' '\n' <"$STUB_LOG" | grep -A1 -F -- '--max-time' | grep -Fx '0' >/dev/null
 tr '\0' '\n' <"$STUB_LOG" | grep -F 'http://localhost:18250/v1/secret/data/github/pat' >/dev/null
 export CURL_VAULT_URL_MODE=fail7
 run _argocd_ensure_ghcr_pull_secret
 [ "$status" -eq 0 ]
 [[ "$output" != *refused* ]]
}

