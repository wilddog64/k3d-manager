#!/usr/bin/env bats
# shellcheck disable=SC1091,SC2016,SC2317,SC2329

setup() {
  exec </dev/null
  ROOT="$(cd "${BATS_TEST_FILENAME%/scripts/tests/plugins/*}" && pwd)"
  REAL_BASH="$(command -v bash)" REAL_JQ="$(command -v jq)" REAL_BASE64="$(command -v base64)"
  REAL_OPENSSL="$(command -v openssl)" REAL_PYTHON3="$(command -v python3)" REAL_AWK="$(command -v awk)"
  REAL_HTPASSWD="$(command -v htpasswd || true)" REAL_XXD="$(command -v xxd || true)"
  STUB_DIR="$BATS_TEST_TMPDIR/scratch" STUB_BIN="$BATS_TEST_TMPDIR/scratch/bin"
  mkdir -p "$STUB_BIN" "$STUB_DIR/home" "$STUB_DIR/tmp" "$STUB_DIR/kube"
  export HOME="$STUB_DIR/home" TMPDIR="$STUB_DIR/tmp" KUBECONFIG="$STUB_DIR/kube/config"
  export STUB_DIR STUB_LOG="$STUB_DIR/argv" REAL_BASH REAL_JQ REAL_BASE64 REAL_OPENSSL REAL_PYTHON3 REAL_AWK REAL_HTPASSWD REAL_XXD
  : >"$STUB_LOG"; printf 0 >"$STUB_DIR/curl-count"; printf 0 >"$STUB_DIR/kubectl-count"
  [[ "$HOME" == "$BATS_TEST_TMPDIR"/* && "$TMPDIR" == "$BATS_TEST_TMPDIR"/* && "$KUBECONFIG" == "$BATS_TEST_TMPDIR"/* ]]
  cat >"$STUB_BIN/curl" <<'STUB'
#!/bin/bash
printf '%s\0' "$0" "$@" >>"$STUB_LOG"
n=$(cat "$STUB_DIR/curl-count"); n=$((n+1)); printf '%s' "$n" >"$STUB_DIR/curl-count"
printf '%s\0' "$@" >"$STUB_DIR/curl-args.$n"
url="${!#}"; printf '%s' "$url" >"$STUB_DIR/curl-url.$n"
method=GET; null=0; fmt=0; data=''; hdr=''
while (($#)); do case "$1" in -X) method="$2"; shift 2;; -o) [[ "$2" == /dev/null ]] && null=1; shift 2;; -w) fmt=1; shift 2;; -H) [[ "$2" == @* ]] && hdr="${2#@}"; shift 2;; --config) shift 2;; --data-binary|-d|--data) data="$2"; shift 2;; *) shift;; esac; done
[[ -z "$hdr" ]] || cat "$hdr" >"$STUB_DIR/curl-header.$n"
if [[ "$method" == POST || -n "$data" ]]; then
  body_file=''
  case "$data" in @-) cat >"$STUB_DIR/curl-body.$n";; @*) cat "${data#@}" >"$STUB_DIR/curl-body.$n";; *) printf '%s' "$data" >"$STUB_DIR/curl-body.$n";; esac
  [[ "$data" != @* || "$data" == @- ]] || body_file="${data#@}"
  if [[ -n "$hdr" && -f "$hdr" && -n "$body_file" && -f "$body_file" ]]; then printf yes >"$STUB_DIR/temp-present.$n"; fi
  [[ "${CURL_FAIL:-}" != 403 ]] || { printf 'permission denied\n403'; exit 0; }
  [[ "${CURL_FAIL:-}" != 7 ]] || exit 7
  printf '{}\n%s' "${CURL_CODE:-200}"; exit "${CURL_RC:-0}"
fi
if [[ "$null" == 1 ]]; then printf '%s' "${CURL_TARGET_CODE:-404}"; exit 0; fi
if [[ "$fmt" == 1 ]]; then
  if [[ "${SOURCE_MODE:-empty}" == source ]]; then
    key="${url##*/v1/secret/data/}"
    case "$key" in redis/cart) val='{"password":"cart-source"}';; redis/orders-cache) val='{"password":"orders-source"}';; postgres/orders) val='{"username":"postgres","password":"orders-pg-source"}';; postgres/products) val='{"username":"postgres","password":"products-pg-source"}';; postgres/payment) val='{"username":"postgres","password":"payment-pg-source"}';; payment/encryption) val='{"key":"encryption-source"}';; payment/stripe) val='{"api_key":"stripe-source","webhook_secret":"webhook-source"}';; payment/paypal) val='{"client_id":"paypal-id-source","client_secret":"paypal-secret-source"}';; rabbitmq/default) val='{"username":"rabbitmq","password":"rabbit-source"}';; minio/credentials) val='{"root-user":"minio-source","root-password":"minio-pass-source"}';; ldap/admin) val='{"admin_password":"ldap-admin-source","readonly_password":"ldap-readonly-source"}';; keycloak/admin) val='{"admin_password":"kc-admin-source","db_password":"kc-db-source"}';; keycloak/clients) val='{"argocd_client_secret":"argo-source","order_service_client_secret":"order-source","product_catalog_client_secret":"product-source","grafana_client_secret":"grafana-source"}';; keycloak/e2e) val='{"client_secret":"e2e-client-source","user_password":"e2e-user-source"}';; *) val='{}';; esac
    printf '{"data":{"data":%s}}\n200' "$val"
  else printf '\n404'; fi
fi
STUB
  cat >"$STUB_BIN/kubectl" <<'STUB'
#!/bin/bash
printf '%s\0' "$0" "$@" >>"$STUB_LOG"
n=$(cat "$STUB_DIR/kubectl-count"); n=$((n+1)); printf '%s' "$n" >"$STUB_DIR/kubectl-count"
printf '%s\0' "$@" >"$STUB_DIR/kubectl-args.$n"
joined=" $* "
if [[ "$joined" == *'exec -i'* ]]; then cat >"$STUB_DIR/kubectl-stdin.$n"; exit "${KUBECTL_RC:-0}"; fi
case "$joined" in *'get deployment product-catalog'*) exit 1;; *'get deployment order-service'*) exit 1;; *'psql -U postgres -d products -tAc'*) printf 1;; esac
exit 0
STUB
  for tool in jq bash base64 python3 security openssl htpasswd xxd awk; do
    case "$tool" in jq) real="$REAL_JQ";; bash) real="$REAL_BASH";; base64) real="$REAL_BASE64";; python3) real="$REAL_PYTHON3";; security) real='';; openssl) real="$REAL_OPENSSL";; htpasswd) real="$REAL_HTPASSWD";; xxd) real="$REAL_XXD";; awk) real="$REAL_AWK";; esac
    printf '#!/bin/bash\nprintf "%%s\\0" "$0" "$@" >>"$STUB_LOG"\n' >"$STUB_BIN/$tool"
    if [[ "$tool" == jq ]]; then printf '[[ "${JQ_FAIL:-0}" == 1 ]] && exit 1\nexec "%s" "$@"\n' "$real" >>"$STUB_BIN/$tool"
    elif [[ "$tool" == security ]]; then printf 'printf "%%s" "${SECURITY_VALUE:-@stripe-sentinel}"\n' >>"$STUB_BIN/$tool"
    elif [[ "$tool" == openssl ]]; then cat >>"$STUB_BIN/$tool" <<'STUB'
case "${*: -1}" in 24) printf 'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA=\n';; 32) printf 'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA=\n';; 36) printf 'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA=\n';; *) exit 1;; esac
STUB
    elif [[ -n "$real" ]]; then printf 'exec "%s" "$@"\n' "$real" >>"$STUB_BIN/$tool"
    else printf 'exit 1\n' >>"$STUB_BIN/$tool"; fi
  done
  chmod +x "$STUB_BIN"/*
  export PATH="$STUB_BIN:$PATH"
  SCRIPT_DIR="$ROOT/scripts"; export SCRIPT_DIR
  source "$SCRIPT_DIR/lib/system.sh"; source "$SCRIPT_DIR/lib/core.sh"; source "$SCRIPT_DIR/plugins/shopping_cart.sh"
  _info() { printf '%s\n' "$*" >>"$STUB_DIR/messages"; }
  _warn() { printf '%s\n' "$*" >>"$STUB_DIR/messages"; }
  _shopping_cart_seed_token_ensure() { return 0; }
  local fn
  for fn in _shopping_cart_store_ghcr_pat_in_vault _vault_kv_put_impl _shopping_cart_seed_group_stripe shopping_cart_reconcile_product_catalog shopping_cart_reconcile_order_service; do
    if sed -n "/^function ${fn}()/,/^}/p" "$SCRIPT_DIR/plugins/shopping_cart.sh" | grep -E '(^|[[:space:]])/(usr/bin|usr/local/bin|opt/homebrew/bin|bin/|sbin/)' >/dev/null; then
      printf 'absolute program path in %s\n' "$fn" >&2
      return 1
    fi
  done
}

assert_absent() {
  local value="$1" encoded unpadded
  encoded=$(printf '%s' "$value" | "$REAL_BASE64" | tr -d '\n'); unpadded="${encoded%%=*}"
  if tr '\0' '\n' <"$STUB_LOG" | grep -F -e "$value" -e "$encoded" -e "$unpadded" >/dev/null; then return 1; fi
}

golden_body() {
  local a=AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA b=AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA= c=AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
  case "$1" in
    redis/cart) printf '{"data":{"password":"%s"}}' "$a";; redis/orders-cache) printf '{"data":{"password":"%s"}}' "$a";;
    postgres/orders) printf '{"data":{"username":"postgres","password":"%s"}}' "$a";; postgres/products) printf '{"data":{"username":"postgres","password":"%s"}}' "$a";; postgres/payment) printf '{"data":{"username":"postgres","password":"%s"}}' "$a";;
    payment/encryption) printf '{"data":{"key":"%s"}}' "$b";; payment/stripe) printf '{"data":{"api_key":"@stripe-sentinel","webhook_secret":"whsec_placeholder"}}';;
    payment/paypal) printf '{"data":{"client_id":"paypal_sandbox_client_id","client_secret":"paypal_sandbox_client_secret"}}';;
    rabbitmq/default) printf '{"data":{"username":"rabbitmq","password":"%s"}}' "$a";; minio/credentials) printf '{"data":{"root-user":"minioadmin","root-password":"%s"}}' "$a";;
    ldap/admin) printf '{"data":{"admin_password":"%s","readonly_password":"%s"}}' "$a" "$a";; keycloak/admin) printf '{"data":{"admin_password":"%s","db_password":"%s"}}' "$a" "$a";;
    keycloak/clients) printf '{"data":{"argocd_client_secret":"%s","order_service_client_secret":"%s","product_catalog_client_secret":"%s","grafana_client_secret":"%s"}}' "$a" "$a" "$a" "$a";;
    keycloak/e2e) printf '{"data":{"client_secret":"%s","user_password":"%s"}}' "$c" "$c";;
  esac
}

source_body() {
  case "$1" in
    redis/cart) printf '{"data":{"password":"cart-source"}}';; redis/orders-cache) printf '{"data":{"password":"orders-source"}}';;
    postgres/orders) printf '{"data":{"username":"postgres","password":"orders-pg-source"}}';; postgres/products) printf '{"data":{"username":"postgres","password":"products-pg-source"}}';; postgres/payment) printf '{"data":{"username":"postgres","password":"payment-pg-source"}}';;
    payment/encryption) printf '{"data":{"key":"encryption-source"}}';; payment/stripe) printf '{"data":{"api_key":"stripe-source","webhook_secret":"webhook-source"}}';; payment/paypal) printf '{"data":{"client_id":"paypal-id-source","client_secret":"paypal-secret-source"}}';;
    rabbitmq/default) printf '{"data":{"username":"rabbitmq","password":"rabbit-source"}}';; minio/credentials) printf '{"data":{"root-user":"minio-source","root-password":"minio-pass-source"}}';;
    ldap/admin) printf '{"data":{"admin_password":"ldap-admin-source","readonly_password":"ldap-readonly-source"}}';; keycloak/admin) printf '{"data":{"admin_password":"kc-admin-source","db_password":"kc-db-source"}}';;
    keycloak/clients) printf '{"data":{"argocd_client_secret":"argo-source","order_service_client_secret":"order-source","product_catalog_client_secret":"product-source","grafana_client_secret":"grafana-source"}}';; keycloak/e2e) printf '{"data":{"client_secret":"e2e-client-source","user_password":"e2e-user-source"}}';;
  esac
}

assert_seed() {
  local mode="$1" key n=0 i url body expected value checked=0
  for key in redis/cart redis/orders-cache postgres/orders postgres/products postgres/payment payment/encryption payment/stripe payment/paypal rabbitmq/default minio/credentials ldap/admin keycloak/admin keycloak/clients keycloak/e2e; do
    n=$((n+1)); i=0
    for urlfile in "$STUB_DIR"/curl-url.*; do
      [[ -f "$urlfile" ]] || continue
      url=$(cat "$urlfile")
      if [[ "$url" == *"/v1/secret/data/$key" && -f "${urlfile/curl-url/curl-body}" ]]; then i="${urlfile##*.}"; fi
    done
    [[ "$i" != 0 ]] || { printf 'missing body for %s\n' "$key" >&2; return 1; }
    url=$(cat "$STUB_DIR/curl-url.$i"); [[ "$url" == "http://localhost:8200/v1/secret/data/$key" ]] || return 1
    body=$(cat "$STUB_DIR/curl-body.$i"); [[ "$mode" == source ]] && expected=$(source_body "$key") || expected=$(golden_body "$key")
    [[ "$body" == "$expected" ]] || { printf 'wrong body for %s\n' "$key" >&2; return 1; }
    while IFS= read -r value; do
      assert_absent "$value" || { printf 'secret of %s in an argument\n' "$key" >&2; return 1; }
      checked=$((checked+1))
    done < <(printf '%s' "$body" | "$REAL_JQ" -r '.data | to_entries[] | select(.key | test("^(username|root-user|client_id)$") | not) | .value' | grep -vxE 'whsec_placeholder|paypal_sandbox_client_secret')
  done
  [[ "$n" -eq 14 && "$checked" -ge 18 ]] || return 1
  [[ "$(find "$STUB_DIR" -name 'curl-body.*' | wc -l | tr -d ' ')" -eq 14 ]]
}

@test "sandbox seed writes every key without a secret argument" {
  printf 'helper-sentinel\0' >>"$STUB_LOG"
  if assert_absent helper-sentinel; then return 1; fi
  : >"$STUB_LOG"
  export _vault_local_port=8200 _vault_root_token=root-token SOURCE_MODE=empty
  run shopping_cart_seed_sandbox_vault_kv
  [ "$status" -eq 0 ]
  assert_seed empty
}

@test "sandbox seed copies source secrets without a secret argument" {
  export _vault_local_port=8200 _vault_root_token=root-token SOURCE_MODE=source
  run shopping_cart_seed_sandbox_vault_kv
  [ "$status" -eq 0 ]
  assert_seed source
}

@test "kv put reports status and connection errors as before" {
  export _vault_local_port=8200 _vault_root_token=root-token CURL_FAIL=403
  run _vault_kv_put_impl '{"password":"fake"}' redis/cart
  [ "$status" -eq 1 ]
  [ "$output" = '[acg-up] Vault KV write to redis/cart failed: HTTP 403 (addr http://localhost:8200) — permission denied' ]
  export CURL_FAIL=7
  run _vault_kv_put_impl '{"password":"fake"}' redis/cart
  [ "$status" -eq 1 ]
  [ "$output" = '[acg-up] Vault KV write to redis/cart failed: HTTP 000 (addr http://localhost:8200) — <empty response>' ]
}

@test "github token and stripe key json are built from stdin" {
  export _vault_local_port=8200 _vault_root_token=root-token
  local pat='@s3cr3t-sentinel-pat"\%d' expected n actual
  expected=$(printf '{\n  "data": {\n    "token": "@s3cr3t-sentinel-pat\\"\\\\%%d"\n  }\n}')
  run _shopping_cart_store_ghcr_pat_in_vault "$pat"
  [ "$status" -eq 0 ]
  actual=$(cat "$STUB_DIR/curl-body.1")
  [[ "$actual" == "$expected" ]] || { printf 'body expected=%q actual=%q\n' "$expected" "$actual" >&2; return 1; }
  [ "$(cat "$STUB_DIR/temp-present.1")" = yes ]
  assert_absent "$pat"
  [ "$(find "$TMPDIR" -type f | wc -l | tr -d ' ')" -eq 0 ]
  export SECURITY_VALUE='@stripe-sentinel"\%d'
  _vault_kv_exists() { return 1; }
  _shopping_cart_seed_source_data() { return 0; }
  _vault_kv_put() { printf '%s' "$1" >"$STUB_DIR/stripe.json"; }
  run _shopping_cart_seed_group_stripe
  [ "$status" -eq 0 ]
  [ "$(cat "$STUB_DIR/stripe.json")" = '{"api_key":"@stripe-sentinel\"\\%d","webhook_secret":"whsec_placeholder"}' ]
  assert_absent "$SECURITY_VALUE"
  n=$(cat "$STUB_DIR/curl-count"); export JQ_FAIL=1
  run _shopping_cart_store_ghcr_pat_in_vault "$pat"
  [ "$status" -eq 1 ]
  [ "$(cat "$STUB_DIR/curl-count")" = "$n" ]
  [ "$(find "$TMPDIR" -type f | wc -l | tr -d ' ')" -eq 0 ]
  rm "$STUB_DIR/stripe.json"
  run _shopping_cart_seed_group_stripe
  [ "$status" -eq 1 ]
  [ ! -e "$STUB_DIR/stripe.json" ]
  [ "$(cat "$STUB_DIR/curl-count")" = "$n" ]
}

@test "cluster-up calls the shell function for ldap user passwords" {
  [ "$(grep -c '_vault_kv_put' bin/cluster-up)" -gt 0 ]
  run grep -E '_vault_kv_put.*(_run_command|env |command |bash -c)' bin/cluster-up
  [ "$status" -ne 0 ]
}

@test "database password change goes through stdin" {
  local kind fn value rc argsfile idx next_step message expected
  for kind in products orders; do
    case "$kind" in products) fn=shopping_cart_reconcile_product_catalog; value=products-sentinel; next_step='[acg-up] ESO force-sync triggered for product-catalog-secrets'; message='[acg-up] WARN: could not reconcile PostgreSQL products password';;
      orders) fn=shopping_cart_reconcile_order_service; value=orders-sentinel; next_step='[acg-up] ESO force-sync triggered for order-service-secrets'; message='[acg-up] WARN: could not reconcile PostgreSQL orders password';; esac
    for rc in 1 0; do
      printf 0 >"$STUB_DIR/kubectl-count"; : >"$STUB_DIR/messages"
      for file in "$STUB_DIR"/kubectl-args.* "$STUB_DIR"/kubectl-stdin.*; do [[ -e "$file" ]] && rm "$file"; done
      if [[ "$kind" == products ]]; then _pg_pass_products="$value"; else _pg_pass_orders="$value"; fi
      export KUBECTL_RC="$rc"
      "$fn"
      argsfile=''; for file in "$STUB_DIR"/kubectl-args.*; do [[ -f "$file" ]] || continue; if tr '\0' ' ' <"$file" | grep -q 'exec -i'; then argsfile="$file"; break; fi; done
      [ -n "$argsfile" ]
      idx="${argsfile##*.}"; args=$(tr '\0' ' ' <"$argsfile")
      [[ "$args" == *'exec -i'* && "$args" == *'-v ON_ERROR_STOP=1'* ]]
      printf "ALTER USER postgres PASSWORD '%s';\n" "$value" >"$STUB_DIR/expected"
      cmp -s "$STUB_DIR/expected" "$STUB_DIR/kubectl-stdin.$idx"
      assert_absent "$value"
      if [[ "$rc" == 1 ]]; then grep -Fx "$message" "$STUB_DIR/messages" >/dev/null; grep -Fx "$next_step" "$STUB_DIR/messages" >/dev/null
      elif [[ "$kind" == products ]]; then grep -Fx '[acg-up] PostgreSQL products password reconciled with Vault' "$STUB_DIR/messages" >/dev/null
      else grep -Fx '[acg-up] PostgreSQL orders password reconciled with Vault' "$STUB_DIR/messages" >/dev/null; fi
    done
  done
}
