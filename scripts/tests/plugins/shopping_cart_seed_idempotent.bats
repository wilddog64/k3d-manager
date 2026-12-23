#!/usr/bin/env bats

setup() {
  unset TEST_HTTP_PATH TEST_HTTP_CODE TEST_SOURCE_HTTP_PATH TEST_SOURCE_HTTP_CODE TEST_NO_CONNECTION_PATH TEST_TOKEN_EXPECT
  unset TEST_REDIS_CART_EXISTS TEST_REDIS_ORDERS_EXISTS TEST_RABBITMQ_EXISTS TEST_MINIO_EXISTS
  unset TEST_PAYMENT_ENCRYPTION_EXISTS TEST_PAYMENT_STRIPE_EXISTS TEST_PAYMENT_PAYPAL_EXISTS
  unset TEST_SRC_REDIS_CART_EXISTS TEST_SRC_MINIO_EXISTS TEST_SRC_PAYMENT_ENCRYPTION_EXISTS
  unset TEST_SRC_PAYMENT_STRIPE_EXISTS TEST_SRC_PAYMENT_PAYPAL_EXISTS TEST_PUT_HTTP_CODE TEST_SOURCE_ADDR
  unset SEED_VAULT_ADDR SEED_VAULT_SOURCE_ADDR SEED_VAULT_TOKEN _vault_root_token
  CURL_LOG="$BATS_TEST_TMPDIR/curl.log"
  CURL_BODY_LOG="$BATS_TEST_TMPDIR/curl-body.log"
  : >"$CURL_LOG"
  : >"$CURL_BODY_LOG"
  : >"$BATS_TEST_TMPDIR/openssl.log"

  _info() { printf '%s\n' "$*" >&2; }
  _warn() { printf '%s\n' "$*" >&2; }
  _err() { printf '%s\n' "$*" >&2; exit 1; }
  _acg_fail() { printf '%s\n' "$*" >&2; return 1; }
  function _no_trace() {
    local wasx=0
    case $- in *x*) wasx=1; set +x;; esac
    "$@"; local rc=$?
    (( wasx )) && set -x
    return $rc
  }
  export -f _info _warn _err _acg_fail _no_trace

  curl() {
    printf '%s\n' "$*" >>"$CURL_LOG"
    local body_arg=0 has_body=0 request_body=""
    for arg in "$@"; do
      if [[ "$body_arg" == 1 ]]; then
        has_body=1
        case "$arg" in
          @-) request_body=$(cat) ;;
          @*) request_body=$(cat "${arg#@}") ;;
          *) request_body="$arg" ;;
        esac
        body_arg=0
      elif [[ "$arg" == "--data-binary" || "$arg" == "-d" || "$arg" == "--data" ]]; then
        body_arg=1
      fi
    done
    local url="${*: -1}" path="" source=0 put=0 failed=0 fmt=0 output_null=0 cfg="" code="" body="" exists_var=""
    path="${url#*/v1/secret/data/}"
    [[ "$has_body" == 1 ]] && printf '%s\t%s\n' "$path" "$request_body" >>"$CURL_BODY_LOG"
    if [[ "$url" == *source.test* || ( -n "${TEST_SOURCE_ADDR:-}" && "$url" == "${TEST_SOURCE_ADDR}"* ) ]]; then source=1; fi
    [[ "$*" != *"-X POST"* ]] || put=1
    [[ "$*" != *"-f"* && "$*" != *"-sf"* ]] || failed=1
    [[ "$*" != *"-w"* ]] || fmt=1
    [[ "$*" != *"-o /dev/null"* ]] || output_null=1
    [[ "$fmt" != 1 || "$output_null" == 1 ]] || source=1
    local prev=""
    for arg in "$@"; do
      if [[ "$prev" == "--config" ]]; then cfg="$arg"; fi
      if [[ "$prev" == "-w" ]]; then :; fi
      prev="$arg"
    done
    if [[ "$put" == 1 ]]; then
      code="${TEST_PUT_HTTP_CODE:-200}"
      printf '%s\n' "$path" >>"$BATS_TEST_TMPDIR/put-paths"
      if [[ "$code" == 2* ]]; then
        body="{}"
      else
        printf '\n%s' "$code"
        [[ "$failed" == 1 && "$code" -ge 400 ]] && return 22
        return 0
      fi
      printf '%s\n' "$request_body" | command jq -c '.data' >"$BATS_TEST_TMPDIR/put.json" 2>/dev/null || true
      printf '\n%s' "$code"
      return 0
    fi
    if [[ "$source" == 0 && "$output_null" == 0 && "${TEST_HTTP_PATH:-}" == "$path" && -n "${TEST_HTTP_CODE:-}" ]]; then
      code="$TEST_HTTP_CODE"
      if [[ "${TEST_NO_CONNECTION_PATH:-}" == "$path" ]]; then
        [[ "$fmt" == 1 ]] && printf '%s' "$code"
        return 7
      fi
      if [[ "$failed" == 1 && "$code" -ge 400 ]]; then return 22; fi
      [[ "$fmt" != 1 ]] || printf '%s' "$code"
      return 0
    fi
    if [[ "$output_null" == 1 ]]; then
      if [[ -n "${TEST_TOKEN_EXPECT:-}" ]] && ! grep -qF "X-Vault-Token: ${TEST_TOKEN_EXPECT}" "$cfg"; then code=403
      elif [[ "${TEST_HTTP_PATH:-}" == "$path" && -n "${TEST_HTTP_CODE:-}" ]]; then code="$TEST_HTTP_CODE"
      else
        case "$path" in
          redis/cart) exists_var="${TEST_REDIS_CART_EXISTS:-0}" ;;
          redis/orders-cache) exists_var="${TEST_REDIS_ORDERS_EXISTS:-0}" ;;
          postgres/orders|postgres/products|postgres/payment|ldap/admin|keycloak/admin|keycloak/clients) exists_var=1 ;;
          payment/encryption) exists_var="${TEST_PAYMENT_ENCRYPTION_EXISTS:-0}" ;;
          payment/stripe) exists_var="${TEST_PAYMENT_STRIPE_EXISTS:-0}" ;;
          payment/paypal) exists_var="${TEST_PAYMENT_PAYPAL_EXISTS:-0}" ;;
          rabbitmq/default) exists_var="${TEST_RABBITMQ_EXISTS:-0}" ;;
          minio/credentials) exists_var="${TEST_MINIO_EXISTS:-1}" ;;
          keycloak/e2e) exists_var=0 ;;
          *) exists_var=0 ;;
        esac
        [[ "$exists_var" == 1 ]] && code=200 || code=404
      fi
      printf '%s' "$code"
      [[ "${TEST_NO_CONNECTION_PATH:-}" == "$path" ]] && return 7
      return 0
    fi
    if [[ "$source" == 1 ]]; then
      case "$path" in
        redis/cart) exists_var="${TEST_SRC_REDIS_CART_EXISTS:-0}"; body='{"data":{"data":{"password":"cart-from-source"}}}' ;;
        minio/credentials) exists_var="${TEST_SRC_MINIO_EXISTS:-0}"; body='{"data":{"data":{"root-user":"src-minio-user","root-password":"src-minio-pass"}}}' ;;
        payment/encryption) exists_var="${TEST_SRC_PAYMENT_ENCRYPTION_EXISTS:-0}"; body='{"data":{"data":{"key":"encryption-from-source"}}}' ;;
        payment/stripe) exists_var="${TEST_SRC_PAYMENT_STRIPE_EXISTS:-0}"; body='{"data":{"data":{"api_key":"stripe-from-source","webhook_secret":"webhook-from-source"}}}' ;;
        payment/paypal) exists_var="${TEST_SRC_PAYMENT_PAYPAL_EXISTS:-0}"; body='{"data":{"data":{"client_id":"paypal-from-source","client_secret":"paypal-secret-from-source"}}}' ;;
        *) exists_var=0 ;;
      esac
      if [[ "${TEST_SOURCE_HTTP_CODE:-}" != "" && "${TEST_SOURCE_HTTP_PATH:-$path}" == "$path" ]]; then code="$TEST_SOURCE_HTTP_CODE"
      elif [[ "$exists_var" == 1 ]]; then code=200
      else code=404; fi
      [[ "${TEST_NO_CONNECTION_PATH:-}" != "$path" ]] || { printf '\n000'; return 7; }
      if [[ "$fmt" == 1 ]]; then
        [[ "$code" == 200 ]] && printf '%s' "$body"
        printf '\n%s' "$code"
        return 0
      fi
      if [[ "$failed" == 1 && "$code" -ge 400 ]]; then return 22; fi
      [[ "$code" == 200 ]] && printf '%s\n' "$body"
      return 0
    fi
    # Field reads from the target Vault.
    case "$path" in
      redis/cart) [[ "${TEST_REDIS_CART_EXISTS:-0}" == 1 ]] || return 22; body='{"data":{"data":{"password":"cart-existing"}}}' ;;
      redis/orders-cache) [[ "${TEST_REDIS_ORDERS_EXISTS:-0}" == 1 ]] || return 22; body='{"data":{"data":{"password":"orders-existing"}}}' ;;
      rabbitmq/default) [[ "${TEST_RABBITMQ_EXISTS:-0}" == 1 ]] || return 22; body='{"data":{"data":{"password":"rabbit-existing"}}}' ;;
      postgres/orders) body='{"data":{"data":{"password":"pg-orders"}}}' ;;
      postgres/products) body='{"data":{"data":{"password":"pg-products"}}}' ;;
      postgres/payment) body='{"data":{"data":{"password":"pg-payment"}}}' ;;
      minio/credentials) body='{"data":{"data":{"root-user":"minioadmin","root-password":"minio-pass"}}}' ;;
      payment/encryption) body='{"data":{"data":{"key":"encryption-existing"}}}' ;;
      payment/stripe) body='{"data":{"data":{"api_key":"stripe-existing","webhook_secret":"webhook-existing"}}}' ;;
      payment/paypal) body='{"data":{"data":{"client_id":"paypal-existing","client_secret":"paypal-secret-existing"}}}' ;;
      ldap/admin) body='{"data":{"data":{"admin_password":"ldap-admin","readonly_password":"ldap-readonly"}}}' ;;
      keycloak/admin) body='{"data":{"data":{"admin_password":"kc-admin","db_password":"kc-db"}}}' ;;
      keycloak/clients) body='{"data":{"data":{"argocd_client_secret":"argo","order_service_client_secret":"order","product_catalog_client_secret":"product","grafana_client_secret":"grafana"}}}' ;;
      *) return 22 ;;
    esac
    printf '%s\n' "$body"
  }

  jq() {
    local input
    local field_arg=""
    local -a args=("$@")
    input=$(cat)
    if [[ "$1" == "-r" ]]; then
      local i
      for ((i = 0; i < ${#args[@]}; i++)); do
        if [[ "${args[i]}" == "field" && $((i + 1)) -lt ${#args[@]} ]]; then
          field_arg="${args[i + 1]}"
          break
        fi
      done
    fi
    if [[ "$1" == "-c" ]]; then
      case "$input" in
        *'"password":"cart-from-source"'*) printf '{"password":"cart-from-source"}\n' ;;
        *'"root-user":"src-minio-user"'*) printf '{"root-user":"src-minio-user","root-password":"src-minio-pass"}\n' ;;
        *'"key":"encryption-from-source"'*) printf '{"key":"encryption-from-source"}\n' ;;
        *'"api_key":"stripe-from-source"'*) printf '{"api_key":"stripe-from-source","webhook_secret":"webhook-from-source"}\n' ;;
        *'"client_id":"paypal-from-source"'*) printf '{"client_id":"paypal-from-source","client_secret":"paypal-secret-from-source"}\n' ;;
      esac
      return 0
    fi
    if [[ "$1" == "-r" ]]; then
      case "$input" in
        *'"password":"cart-from-source"'*) printf 'cart-from-source\n' ;;
        *'"root-user":"src-minio-user"'*)
          [[ "${*: -1}" == *"root-user"* ]] && printf 'src-minio-user\n' || printf 'src-minio-pass\n'
          ;;
        *'"password":"cart-existing"'*) printf 'cart-existing\n' ;;
        *'"password":"orders-existing"'*) printf 'orders-existing\n' ;;
        *'"password":"rabbit-existing"'*) printf 'rabbit-existing\n' ;;
        *'"password":"pg-orders"'*) printf 'pg-orders\n' ;;
        *'"password":"pg-products"'*) printf 'pg-products\n' ;;
        *'"password":"pg-payment"'*) printf 'pg-payment\n' ;;
        *'"root-user":"minioadmin"'*)
          [[ "${field_arg}" == "root-user" ]] && printf 'minioadmin\n' || printf 'minio-pass\n'
          ;;
        *'"admin_password":"ldap-admin"'*)
          [[ "${field_arg}" == "admin_password" ]] && printf 'ldap-admin\n' || printf 'ldap-readonly\n'
          ;;
        *'"admin_password":"kc-admin"'*)
          [[ "${field_arg}" == "admin_password" ]] && printf 'kc-admin\n' || printf 'kc-db\n'
          ;;
        *'"argocd_client_secret":"argo"'*)
          case "${field_arg}" in
            argocd_client_secret) printf 'argo\n' ;;
            order_service_client_secret) printf 'order\n' ;;
            product_catalog_client_secret) printf 'product\n' ;;
            *) printf 'grafana\n' ;;
          esac
          ;;
      esac
      return 0
    fi
    printf '%s\n' "$input"
  }

  openssl() {
    if [[ "$*" == "rand -base64 32" ]]; then
      printf '%s\n' "$*" >>"$BATS_TEST_TMPDIR/openssl.log"
      local count=0
      [[ ! -f "$BATS_TEST_TMPDIR/openssl.count" ]] || count=$(cat "$BATS_TEST_TMPDIR/openssl.count")
      count=$((count + 1))
      printf '%s\n' "$count" >"$BATS_TEST_TMPDIR/openssl.count"
      case "${OPENSSL_KEY_MODE:-}" in
        malformed) printf 'MALFORMED-SENTINEL\n'; return 0 ;;
        fail) printf '%043d\n' 0 | tr '0' 'A' | tr '\n' '='; printf '\n'; return 1 ;;
      esac
      if [ "$count" -eq 1 ]; then
        printf '%043d\n' 0 | tr '0' 'A' | tr '\n' '='
      else
        printf '%043d\n' 0 | tr '0' 'B' | tr '\n' '='
      fi
      printf '\n'
      return 0
    fi
    printf 'generated-secret\n'
  }

  security() {
    return 1
  }

  export -f curl jq openssl security

  # shellcheck disable=SC1090
  source "${BATS_TEST_DIRNAME}/../../plugins/shopping_cart.sh"
}

@test "an unknown answer for an existing key stops the seeder and writes nothing" {
  export _vault_local_port=8200 _vault_root_token=root-token TEST_REDIS_CART_EXISTS=1 TEST_REDIS_ORDERS_EXISTS=1
  export TEST_PAYMENT_ENCRYPTION_EXISTS=1 TEST_PAYMENT_STRIPE_EXISTS=1 TEST_PAYMENT_PAYPAL_EXISTS=1
  export TEST_RABBITMQ_EXISTS=1 TEST_MINIO_EXISTS=1
  for spec in "redis/cart:403" "payment/stripe:503" "ldap/admin:000"; do
    path=${spec%%:*}; code=${spec##*:}
    : >"$CURL_LOG"
    export TEST_HTTP_PATH="$path" TEST_HTTP_CODE="$code"
    [[ "$code" != 000 ]] || export TEST_NO_CONNECTION_PATH="$path"
    run shopping_cart_seed_sandbox_vault_kv
    [ "$status" -eq 1 ]
    [[ "$output" == *"$path"* ]]
    [[ "$output" == *"$code"* ]]
    if grep -q 'POST ' "$CURL_LOG"; then return 1; fi
    unset TEST_NO_CONNECTION_PATH
  done
  : >"$CURL_LOG"
  mktemp() {
    local count=0
    [[ ! -f "$BATS_TEST_TMPDIR/mktemp.count" ]] || count=$(cat "$BATS_TEST_TMPDIR/mktemp.count")
    count=$((count + 1))
    printf '%s' "$count" >"$BATS_TEST_TMPDIR/mktemp.count"
    [ "$count" -ne 2 ] || return 1
    command mktemp "$@"
  }
  export -f mktemp
  run shopping_cart_seed_sandbox_vault_kv
  [ "$status" -eq 1 ]
  if grep -q 'POST ' "$CURL_LOG"; then return 1; fi
}

@test "a missing key is still created and a found key is still reused" {
  export _vault_local_port=8200 TEST_REDIS_CART_EXISTS=0 TEST_REDIS_ORDERS_EXISTS=1 TEST_RABBITMQ_EXISTS=1
  unset SEED_VAULT_TOKEN _vault_root_token
  kubectl() { printf '%s' "$(printf root-token | base64)"; }
  export -f kubectl
  export TEST_TOKEN_EXPECT=root-token
  export TEST_REDIS_CART_EXISTS=1
  run _vault_kv_exists redis/cart
  [ "$status" -eq 0 ]
  export TEST_REDIS_CART_EXISTS=0
  run shopping_cart_seed_sandbox_vault_kv
  [ "$status" -eq 0 ]
  grep -q 'POST .*redis/cart$' "$CURL_LOG"
  if grep -q 'POST .*redis/orders-cache$' "$CURL_LOG"; then return 1; fi
  if grep -q 'POST .*rabbitmq/default$' "$CURL_LOG"; then return 1; fi
}

@test "an unreachable source Vault stops the seeder instead of making a new password or a Stripe placeholder" {
  export _vault_local_port=8200 _vault_root_token=root-token SEED_VAULT_SOURCE_ADDR=http://source.test
  export TEST_HTTP_PATH=redis/cart TEST_HTTP_CODE=404 TEST_SOURCE_HTTP_PATH=redis/cart TEST_SOURCE_HTTP_CODE=503
  run shopping_cart_seed_sandbox_vault_kv
  [ "$status" -eq 1 ]
  [[ "$output" == *'redis/cart'* && "$output" == *503* ]]
  if grep -q 'POST .*redis/cart$' "$CURL_LOG"; then return 1; fi
  if grep -q 'POST .*payment/stripe$' "$CURL_LOG"; then return 1; fi
  : >"$CURL_LOG"
  export TEST_HTTP_PATH=payment/stripe TEST_SOURCE_HTTP_PATH=payment/stripe
  run shopping_cart_seed_sandbox_vault_kv
  [ "$status" -eq 1 ]
  [[ "$output" == *'payment/stripe'* && "$output" == *503* ]]
  grep -q 'POST .*redis/cart$' "$CURL_LOG"
  if grep -q 'POST .*payment/stripe$' "$CURL_LOG"; then return 1; fi
}

@test "a source Vault that does not have the key still falls back as before" {
  export _vault_local_port=8200 _vault_root_token=root-token SEED_VAULT_SOURCE_ADDR=http://source.test
  export TEST_HTTP_PATH=redis/cart TEST_HTTP_CODE=404 TEST_SRC_REDIS_CART_EXISTS=0
  run shopping_cart_seed_sandbox_vault_kv
  [ "$status" -eq 0 ]
  grep -q 'POST .*redis/cart$' "$CURL_LOG"
}

@test "every caller of the existence check handles the unknown answer" {
  local planted="$BATS_TEST_TMPDIR/planted.sh"
  unguarded() {
    awk '
      /if _vault_kv_exists / { inside = 1; calls++ }
      first { if ($0 !~ /\[\[ \$\? -eq 1 \]\] \|\| return 1/) bad++; first = 0 }
      inside && /^ *else$/ { first = 1; inside = 0 }
      /=\$\(_shopping_cart_seed_source_data / { reads++; if ($0 !~ /\|\| return 1$/) bad++ }
      END { printf "%d %d %d", calls, reads, bad }
    ' "$1"
  }
  [ "$(unguarded scripts/plugins/shopping_cart.sh)" = "14 14 0" ]
  sed '/if _vault_kv_exists "payment\/stripe"/,/fi/{/-eq 1 /d;}' scripts/plugins/shopping_cart.sh >"$planted"
  [ "$(unguarded "$planted")" = "14 14 1" ]
  sed 's/data "payment\/stripe") || return 1/data "payment\/stripe")/' scripts/plugins/shopping_cart.sh >"$planted"
  [ "$(unguarded "$planted")" = "14 14 1" ]
}

@test "reuses existing redis and rabbitmq secrets without PUT for those paths" {
  export _vault_local_port="8200"
  export _vault_root_token="root-token"
  export TEST_REDIS_CART_EXISTS="1"
  export TEST_REDIS_ORDERS_EXISTS="1"
  export TEST_RABBITMQ_EXISTS="1"

  run shopping_cart_seed_sandbox_vault_kv
  [ "$status" -eq 0 ]
  [ "$(grep -c 'POST .*redis/cart$' "$CURL_LOG")" -eq 0 ]
  [ "$(grep -c 'POST .*redis/orders-cache$' "$CURL_LOG")" -eq 0 ]
  [ "$(grep -c 'POST .*rabbitmq/default$' "$CURL_LOG")" -eq 0 ]
}

@test "puts redis and rabbitmq secrets when absent" {
  export _vault_local_port="8200"
  export _vault_root_token="root-token"
  export TEST_REDIS_CART_EXISTS="0"
  export TEST_REDIS_ORDERS_EXISTS="0"
  export TEST_RABBITMQ_EXISTS="0"

  run shopping_cart_seed_sandbox_vault_kv
  [ "$status" -eq 0 ]
  grep -q 'POST .*redis/cart$' "$CURL_LOG"
  grep -q 'POST .*redis/orders-cache$' "$CURL_LOG"
  grep -q 'POST .*rabbitmq/default$' "$CURL_LOG"
}

@test "seed helpers honor SEED_VAULT_ADDR instead of localhost port" {
  export _vault_local_port="8200"
  export _vault_root_token="root-token"
  export SEED_VAULT_ADDR="http://example:9999"
  export TEST_REDIS_CART_EXISTS="0"
  export TEST_REDIS_ORDERS_EXISTS="0"
  export TEST_RABBITMQ_EXISTS="0"

  run shopping_cart_seed_sandbox_vault_kv
  [ "$status" -eq 0 ]
  grep -q 'http://example:9999/v1/secret/data/redis/cart' "$CURL_LOG"
  run grep -q 'http://localhost:8200/v1/secret/data/redis/cart' "$CURL_LOG"
  [ "$status" -ne 0 ]
}

@test "copies redis/cart from canonical source Vault when absent in target" {
  export _vault_local_port="8200"
  export _vault_root_token="root-token"
  export TEST_REDIS_CART_EXISTS="0"
  export TEST_REDIS_ORDERS_EXISTS="0"
  export TEST_RABBITMQ_EXISTS="0"
  export SEED_VAULT_SOURCE_ADDR="http://source:8200"
  export TEST_SOURCE_ADDR="http://source:8200"
  export TEST_SRC_REDIS_CART_EXISTS="1"

  run shopping_cart_seed_sandbox_vault_kv
  [ "$status" -eq 0 ]
  grep -q 'http://source:8200/v1/secret/data/redis/cart' "$CURL_LOG"
  grep -F $'redis/cart\t' "$CURL_BODY_LOG" | grep -F 'cart-from-source'
}

@test "copies minio/credentials (multi-field) from canonical source Vault when absent in target" {
  export _vault_local_port="8200"
  export _vault_root_token="root-token"
  export TEST_REDIS_CART_EXISTS="0"
  export TEST_REDIS_ORDERS_EXISTS="0"
  export TEST_RABBITMQ_EXISTS="0"
  export TEST_MINIO_EXISTS="0"
  export SEED_VAULT_SOURCE_ADDR="http://source:8200"
  export TEST_SOURCE_ADDR="http://source:8200"
  export TEST_SRC_MINIO_EXISTS="1"

  run shopping_cart_seed_sandbox_vault_kv
  [ "$status" -eq 0 ]
  grep -q 'http://source:8200/v1/secret/data/minio/credentials' "$CURL_LOG"
  grep -F $'minio/credentials\t' "$CURL_BODY_LOG" | grep -F 'src-minio-user'
}

@test "reuses existing payment/encryption without PUT" {
  export _vault_local_port="8200"
  export _vault_root_token="root-token"
  export TEST_PAYMENT_ENCRYPTION_EXISTS="1"

  run shopping_cart_seed_sandbox_vault_kv
  [ "$status" -eq 0 ]
  [ "$(grep -c 'POST .*payment/encryption$' "$CURL_LOG")" -eq 0 ]
  [ "$(grep -c 'rand -base64 32' "$BATS_TEST_TMPDIR/openssl.log")" -eq 0 ]
}

@test "reuses existing payment/stripe without PUT" {
  export _vault_local_port="8200"
  export _vault_root_token="root-token"
  export TEST_PAYMENT_STRIPE_EXISTS="1"

  run shopping_cart_seed_sandbox_vault_kv
  [ "$status" -eq 0 ]
  [ "$(grep -c 'POST .*payment/stripe$' "$CURL_LOG")" -eq 0 ]
}

@test "reuses existing payment/paypal without PUT" {
  export _vault_local_port="8200"
  export _vault_root_token="root-token"
  export TEST_PAYMENT_PAYPAL_EXISTS="1"

  run shopping_cart_seed_sandbox_vault_kv
  [ "$status" -eq 0 ]
  [ "$(grep -c 'POST .*payment/paypal$' "$CURL_LOG")" -eq 0 ]
}

@test "copies payment/encryption from canonical source instead of writing the default" {
  export _vault_local_port="8200"
  export _vault_root_token="root-token"
  export TEST_PAYMENT_ENCRYPTION_EXISTS="0"
  export SEED_VAULT_SOURCE_ADDR="http://source:8200"
  export TEST_SOURCE_ADDR="http://source:8200"
  export TEST_SRC_PAYMENT_ENCRYPTION_EXISTS="1"

  run shopping_cart_seed_sandbox_vault_kv
  [ "$status" -eq 0 ]
  grep -q 'http://source:8200/v1/secret/data/payment/encryption' "$CURL_LOG"
  [ "$(grep -c 'POST .*payment/encryption$' "$CURL_LOG")" -eq 1 ]
  grep -F $'payment/encryption\t' "$CURL_BODY_LOG" | grep -F 'encryption-from-source'
  [ "$(grep -c 'rand -base64 32' "$BATS_TEST_TMPDIR/openssl.log")" -eq 0 ]
}

@test "copies payment/stripe from canonical source instead of writing the placeholder" {
  export _vault_local_port="8200"
  export _vault_root_token="root-token"
  export TEST_PAYMENT_STRIPE_EXISTS="0"
  export SEED_VAULT_SOURCE_ADDR="http://source:8200"
  export TEST_SOURCE_ADDR="http://source:8200"
  export TEST_SRC_PAYMENT_STRIPE_EXISTS="1"

  run shopping_cart_seed_sandbox_vault_kv
  [ "$status" -eq 0 ]
  grep -q 'http://source:8200/v1/secret/data/payment/stripe' "$CURL_LOG"
  grep -F $'payment/stripe\t' "$CURL_BODY_LOG" | grep -F 'stripe-from-source'
  run grep -E 'sk_test_placeholder' "$CURL_LOG" "$CURL_BODY_LOG"
  [ "$status" -ne 0 ]
}

@test "copies payment/paypal from canonical source instead of writing the sandbox default" {
  export _vault_local_port="8200"
  export _vault_root_token="root-token"
  export TEST_PAYMENT_PAYPAL_EXISTS="0"
  export SEED_VAULT_SOURCE_ADDR="http://source:8200"
  export TEST_SOURCE_ADDR="http://source:8200"
  export TEST_SRC_PAYMENT_PAYPAL_EXISTS="1"

  run shopping_cart_seed_sandbox_vault_kv
  [ "$status" -eq 0 ]
  grep -q 'http://source:8200/v1/secret/data/payment/paypal' "$CURL_LOG"
  grep -F $'payment/paypal\t' "$CURL_BODY_LOG" | grep -F 'paypal-from-source'
  run grep -E 'paypal_sandbox_client_id' "$CURL_LOG" "$CURL_BODY_LOG"
  [ "$status" -ne 0 ]
}

@test "seed URL carries _vault_local_port set after the plugin was sourced (no empty-port freeze)" {
  export _vault_local_port="8200"
  export _vault_root_token="root-token"
  export TEST_REDIS_CART_EXISTS="0"

  run shopping_cart_seed_sandbox_vault_kv
  [ "$status" -eq 0 ]
  grep -q 'http://localhost:8200/v1/secret/data/redis/cart' "$CURL_LOG"
  [ "$(grep -c 'http://localhost:/v1/secret/data/' "$CURL_LOG")" -eq 0 ]
}

@test "vault helpers work without prior seed-local temp state" {
  export _vault_local_port="8200"
  export _vault_root_token="root-token"

  run _vault_kv_exists "keycloak/admin"
  [ "$status" -eq 0 ]

  run _vault_kv_get_field "keycloak/admin" "admin_password"
  [ "$status" -eq 0 ]
  [ "$output" = "kc-admin" ]
}

@test "put surfaces HTTP status and path on a non-2xx write, then fails" {
  export _vault_local_port="8200"
  export _vault_root_token="root-token"
  export TEST_REDIS_CART_EXISTS="0"
  export TEST_PUT_HTTP_CODE="403"

  run shopping_cart_seed_sandbox_vault_kv
  [ "$status" -ne 0 ]
  [[ "$output" == *"Vault KV write to redis/cart failed"* ]]
  [[ "$output" == *"HTTP 403"* ]]
}

@test "fallback generates a 32-byte payment/encryption key when absent and no source" {
  export _vault_local_port=8200 _vault_root_token=root-token TEST_PAYMENT_ENCRYPTION_EXISTS=0
  local key=AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA=
  run shopping_cart_seed_sandbox_vault_kv
  [ "$status" -eq 0 ]
  grep -q '^rand -base64 32$' "$BATS_TEST_TMPDIR/openssl.log"
  [ "$(grep -c 'POST .*payment/encryption$' "$CURL_LOG")" -eq 1 ]
  grep -F -- "{\"data\":{\"key\":\"${key}\"}}" "$CURL_BODY_LOG"
  [[ "$output" != *"$key"* ]] || false
}

@test "fallback refuses a malformed generated key" {
  export _vault_local_port=8200 _vault_root_token=root-token TEST_PAYMENT_ENCRYPTION_EXISTS=0 OPENSSL_KEY_MODE=malformed
  run shopping_cart_seed_sandbox_vault_kv
  [ "$status" -ne 0 ]
  [ "$(grep -c 'POST .*payment/encryption$' "$CURL_LOG")" -eq 0 ]
  [[ "$output" == *"wrong shape"* ]] || false
  [[ "$output" != *"MALFORMED-SENTINEL"* ]] || false
}

@test "fallback fails closed when openssl fails" {
  export _vault_local_port=8200 _vault_root_token=root-token TEST_PAYMENT_ENCRYPTION_EXISTS=0 OPENSSL_KEY_MODE=fail
  local key=AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA=
  run shopping_cart_seed_sandbox_vault_kv
  [ "$status" -ne 0 ]
  [ "$(grep -c 'POST .*payment/encryption$' "$CURL_LOG")" -eq 0 ]
  [[ "$output" == *"could not generate"* ]] || false
  [[ "$output" != *"wrong shape"* ]] || false
  [[ "$output" != *"$key"* ]] || false
}

@test "two fallback runs write different keys" {
  export _vault_local_port=8200 _vault_root_token=root-token TEST_PAYMENT_ENCRYPTION_EXISTS=0
  run shopping_cart_seed_sandbox_vault_kv
  [ "$status" -eq 0 ]
  local first
  first=$(cat "$CURL_BODY_LOG")
  [[ "$first" == *'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA='* ]] || false
  : >"$CURL_LOG"
  : >"$CURL_BODY_LOG"
  run shopping_cart_seed_sandbox_vault_kv
  [ "$status" -eq 0 ]
  local second
  second=$(cat "$CURL_BODY_LOG")
  [[ "$second" == *'BBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBB='* ]] || false
  [ "$first" != "$second" ]
}

@test "plugin carries no literal payment key" {
  local plugin="${BATS_TEST_DIRNAME}/../../plugins/shopping_cart.sh"
  [ "$(grep -Ec 'key[\\"]*:[\\"]*[A-Za-z0-9+/=]{20,}' "$plugin")" -eq 0 ]
  grep -Fq 'openssl rand -base64 32' "$plugin"
  grep -Fq '_no_trace _shopping_cart_seed_payment_key' "$plugin"
}

@test "fallback key stays out of xtrace" {
  export _vault_local_port=8200 _vault_root_token=root-token TEST_PAYMENT_ENCRYPTION_EXISTS=0
  local key=AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA=
  set -x
  run shopping_cart_seed_sandbox_vault_kv
  set +x
  [ "$status" -eq 0 ]
  grep -q '^rand -base64 32$' "$BATS_TEST_TMPDIR/openssl.log"
  [[ "$output" != *"$key"* ]] || false
}

@test "a later KV call works when only GHCR_PAT was set" {
  unset _vault_root_token SEED_VAULT_TOKEN
  export GHCR_PAT=ghcr-only-token
  kubectl() {
    printf '%s\n' "$*" >> "$BATS_TEST_TMPDIR/kubectl.log"
    printf '%s' 'aHViLXJvb3QtdG9rZW4='
  }
  export -f kubectl
  run _vault_kv_put '{"password":"later-call"}' redis/cart
  [ "$status" -eq 0 ] || return 1
  grep -q 'get secret vault-root' "$BATS_TEST_TMPDIR/kubectl.log" || return 1
  grep -q 'POST .*redis/cart$' "$CURL_LOG" || return 1
}
