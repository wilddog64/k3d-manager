#!/usr/bin/env bats

setup() {
  CURL_LOG="$BATS_TEST_TMPDIR/curl.log"
  : >"$CURL_LOG"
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
    local url="${*: -1}"
    local path="${url#*/v1/secret/data/}"

    if [[ "$*" == *"-X POST"* ]]; then
      # Emulate curl -w '\n%{http_code}': body then newline then status.
      # TEST_PUT_HTTP_CODE lets a test force a failure status for one run.
      printf '\n%s' "${TEST_PUT_HTTP_CODE:-200}"
      return 0
    fi

    if [[ -n "${TEST_SOURCE_ADDR:-}" && "$url" == "${TEST_SOURCE_ADDR}"* ]]; then
      case "$path" in
        redis/cart)
          [[ "${TEST_SRC_REDIS_CART_EXISTS:-0}" == "1" ]] || return 1
          printf '{"data":{"data":{"password":"cart-from-source"}}}\n'
          ;;
        minio/credentials)
          [[ "${TEST_SRC_MINIO_EXISTS:-0}" == "1" ]] || return 1
          printf '{"data":{"data":{"root-user":"src-minio-user","root-password":"src-minio-pass"}}}\n'
          ;;
        payment/encryption)
          [[ "${TEST_SRC_PAYMENT_ENCRYPTION_EXISTS:-0}" == "1" ]] || return 1
          printf '{"data":{"data":{"key":"encryption-from-source"}}}\n'
          ;;
        payment/stripe)
          [[ "${TEST_SRC_PAYMENT_STRIPE_EXISTS:-0}" == "1" ]] || return 1
          printf '{"data":{"data":{"api_key":"stripe-from-source","webhook_secret":"webhook-from-source"}}}\n'
          ;;
        payment/paypal)
          [[ "${TEST_SRC_PAYMENT_PAYPAL_EXISTS:-0}" == "1" ]] || return 1
          printf '{"data":{"data":{"client_id":"paypal-from-source","client_secret":"paypal-secret-from-source"}}}\n'
          ;;
        *) return 1 ;;
      esac
      return 0
    fi

    case "$path" in
      redis/cart)
        [[ "${TEST_REDIS_CART_EXISTS:-0}" == "1" ]] || return 1
        printf '{"data":{"data":{"password":"cart-existing"}}}\n'
        ;;
      redis/orders-cache)
        [[ "${TEST_REDIS_ORDERS_EXISTS:-0}" == "1" ]] || return 1
        printf '{"data":{"data":{"password":"orders-existing"}}}\n'
        ;;
      rabbitmq/default)
        [[ "${TEST_RABBITMQ_EXISTS:-0}" == "1" ]] || return 1
        printf '{"data":{"data":{"password":"rabbit-existing"}}}\n'
        ;;
      postgres/orders)
        printf '{"data":{"data":{"password":"pg-orders"}}}\n'
        ;;
      postgres/products)
        printf '{"data":{"data":{"password":"pg-products"}}}\n'
        ;;
      postgres/payment)
        printf '{"data":{"data":{"password":"pg-payment"}}}\n'
        ;;
      minio/credentials)
        [[ "${TEST_MINIO_EXISTS:-1}" == "1" ]] || return 1
        printf '{"data":{"data":{"root-user":"minioadmin","root-password":"minio-pass"}}}\n'
        ;;
      payment/encryption)
        [[ "${TEST_PAYMENT_ENCRYPTION_EXISTS:-0}" == "1" ]] || return 1
        printf '{"data":{"data":{"key":"encryption-existing"}}}\n'
        ;;
      payment/stripe)
        [[ "${TEST_PAYMENT_STRIPE_EXISTS:-0}" == "1" ]] || return 1
        printf '{"data":{"data":{"api_key":"stripe-existing","webhook_secret":"webhook-existing"}}}\n'
        ;;
      payment/paypal)
        [[ "${TEST_PAYMENT_PAYPAL_EXISTS:-0}" == "1" ]] || return 1
        printf '{"data":{"data":{"client_id":"paypal-existing","client_secret":"paypal-secret-existing"}}}\n'
        ;;
      ldap/admin)
        printf '{"data":{"data":{"admin_password":"ldap-admin","readonly_password":"ldap-readonly"}}}\n'
        ;;
      keycloak/admin)
        printf '{"data":{"data":{"admin_password":"kc-admin","db_password":"kc-db"}}}\n'
        ;;
      keycloak/clients)
        printf '{"data":{"data":{"argocd_client_secret":"argo","order_service_client_secret":"order","product_catalog_client_secret":"product","grafana_client_secret":"grafana"}}}\n'
        ;;
      *)
        return 1
        ;;
    esac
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
  grep -Eq 'cart-from-source.*redis/cart$' "$CURL_LOG"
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
  grep -Eq 'src-minio-user.*minio/credentials$' "$CURL_LOG"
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
  grep -E 'POST .*payment/encryption$' "$CURL_LOG" | grep -F 'encryption-from-source'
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
  grep -Eq 'stripe-from-source.*payment/stripe$' "$CURL_LOG"
  run grep -q 'sk_test_placeholder' "$CURL_LOG"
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
  grep -Eq 'paypal-from-source.*payment/paypal$' "$CURL_LOG"
  run grep -q 'paypal_sandbox_client_id' "$CURL_LOG"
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
  grep -E 'POST .*payment/encryption$' "$CURL_LOG" | grep -F -- "-d {\"data\":{\"key\":\"${key}\"}}"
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
  first=$(grep -E 'POST .*payment/encryption$' "$CURL_LOG")
  [[ "$first" == *'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA='* ]] || false
  : >"$CURL_LOG"
  run shopping_cart_seed_sandbox_vault_kv
  [ "$status" -eq 0 ]
  local second
  second=$(grep -E 'POST .*payment/encryption$' "$CURL_LOG")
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
