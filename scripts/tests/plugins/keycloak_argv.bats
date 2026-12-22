#!/usr/bin/env bats

setup() {
  exec </dev/null
  REPO_ROOT="$(cd "$(dirname "$BATS_TEST_FILENAME")/../../.." && pwd)"; export REPO_ROOT
  TEST_TMPDIR="$(mktemp -d)"; STUB_BIN="$TEST_TMPDIR/bin"
  mkdir -p "$STUB_BIN" "$TEST_TMPDIR/home" "$TEST_TMPDIR/tmp" "$TEST_TMPDIR/work"
  REAL_JQ="$(command -v jq)"; REAL_SED="$(command -v sed)"; REAL_PYTHON="$(command -v python3)"
  export HOME="$TEST_TMPDIR/home" TMPDIR="$TEST_TMPDIR/tmp" STUB_LOG="$TEST_TMPDIR/argv" STUB_DIR="$TEST_TMPDIR" REAL_JQ REAL_SED REAL_PYTHON
  cat >"$STUB_BIN/curl" <<'STUB'
#!/bin/bash
printf '%s\0' "$0" "$@" >> "$STUB_LOG"
n=0; [[ -f "$STUB_DIR/count" ]] && n=$(cat "$STUB_DIR/count"); n=$((n+1)); printf '%s' "$n" > "$STUB_DIR/count"
method=GET; write_code=0; url=; body=
headers=; flags=; has_body=0
while (($#)); do
  case "$1" in
    -X) method="$2"; shift 2 ;;
    -H)
      value="$2"
      case "$value" in @/dev/fd/*) value="$(cat "${value#@}")"; printf '%s\n' "$value" > "$STUB_DIR/header.$n" ;; esac
      headers="$headers$value"$'\n'; shift 2 ;;
    --data-binary|-d|--data)
      has_body=1
      case "$2" in
        @-) cat > "$STUB_DIR/body.$n" ;;
        @*) cat "${2#@}" > "$STUB_DIR/body.$n" ;;
        *) printf '%s' "$2" > "$STUB_DIR/body.$n" ;;
      esac
      shift 2 ;;
    --data-urlencode)
      value="$2"
      case "$value" in *@*) value="${value%%@*}=$(cat "${value#*@}")" ;; esac
      flags="$flags $1 $value"; shift 2 ;;
    -w) write_code=1; flags="$flags $1 $2"; shift 2 ;;
    -o|--max-time|--connect-timeout) flags="$flags $1 $2"; shift 2 ;;
    http*) url="$1"; shift ;;
    *) flags="$flags $1"; shift ;;
  esac
done
{
  printf '%s %s |%s | %s |' "$method" "$url" "$flags" "$(printf '%s' "$headers" | sort | tr '\n' ';')"
  if [[ "$has_body" == 1 ]]; then printf ' %s ' "$(shasum -a 256 < "$STUB_DIR/body.$n" | cut -c1-16)"; tr -s '\n ' ' ' < "$STUB_DIR/body.$n"; fi
  printf '\n'
} >> "$STUB_DIR/requests"
if [[ "${CURL_FAIL_PUT:-0}" == 1 && "$method" == PUT ]]; then exit 22; fi
if [[ "$url" == */components && "$method" == POST ]]; then : > "$STUB_DIR/component-created"; fi
if [[ "$url" == */admin/realms && "$method" == POST ]]; then : > "$STUB_DIR/realm-created"; fi
if [[ "$write_code" == 1 ]]; then case "$method" in POST) code=201;; PUT) code=204;; *) code=200;; esac; [[ "$url" == *role-mappings* ]] && code=204; printf '%s' "$code"; exit 0; fi
case "$url" in
  *components/uuid) printf '{"id":"uuid","config":{}}';;
  *components\?type=*)
    if [[ "${COMPONENT_EMPTY:-0}" == 1 && "$url" != *source* && ! -f "$STUB_DIR/component-created" ]]; then printf '[]'
    else printf '[{"id":"uuid","config":{}}]'; fi;;
  *clients\?clientId=*) if [[ "${LOOKUP_EMPTY:-0}" == 1 ]]; then printf '[]'; else printf '[{"id":"uuid"}]'; fi;;
  *users\?username=*)
    if [[ "${USER_CREATE:-0}" == 1 ]]; then
      c=0; [[ -f "$STUB_DIR/user-lookups" ]] && c=$(cat "$STUB_DIR/user-lookups"); c=$((c+1)); printf '%s' "$c" > "$STUB_DIR/user-lookups"
      if [[ "$c" == 1 ]]; then printf '[]'; else printf '[{"id":"uuid"}]'; fi
    elif [[ "${LOOKUP_EMPTY:-0}" == 1 ]]; then printf '[]'
    else printf '[{"id":"uuid"}]'; fi;;
  */roles/*) printf '{"name":"PAYMENT_USER"}';;
  */admin/realms/*) if [[ "${REALM_MISSING:-0}" == 1 && ! -f "$STUB_DIR/realm-created" && "$url" == */admin/realms/shopping-cart && "$method" == GET ]]; then exit 22; else printf '{"realm":"shopping-cart","attributes":{}}'; fi;;
  *token) printf '{"access_token":"s3cr3t-sentinel-token"}';;
  *) printf '[]';;
esac
STUB
  for tool in jq sed python3; do
    case "$tool" in jq) real="$REAL_JQ";; sed) real="$REAL_SED";; python3) real="$REAL_PYTHON";; esac
    cat >"$STUB_BIN/$tool" <<STUB
#!/bin/bash
printf '%s\\0' "\$0" "\$@" >> "\$STUB_LOG"
exec "$real" "\$@"
STUB
  done
  cat >"$STUB_BIN/kubectl" <<'STUB'
#!/bin/bash
printf '%s\0' "$0" "$@" >> "$STUB_LOG"
if [[ "$*" == *KEYCLOAK_ADMIN_PASSWORD* ]]; then printf 'c2VjcmV0\n'; fi
if [[ "$*" == *root_token* ]]; then printf ''; fi
exit 0
STUB
  chmod +x "$STUB_BIN"/*; export PATH="$STUB_BIN:$PATH"
  source "$REPO_ROOT/scripts/lib/system.sh"
  source "$REPO_ROOT/scripts/lib/core.sh"
  source "$REPO_ROOT/scripts/plugins/keycloak.sh"
}

teardown() { rm -rf "$TEST_TMPDIR"; }

step() { printf '## %s\n' "$*" >> "$STUB_DIR/requests"; }

no_secret_in_argv() {
  [ -s "$STUB_LOG" ] || return 1
  if tr '\0' '\n' < "$STUB_LOG" | grep -Fn 's3cr3t-sentinel'; then return 1; fi
}

drive_every_bearer_function() {
  local kc=http://kc t=s3cr3t-sentinel-token r=shopping-cart w="$STUB_DIR/work"
  export E2E_KC_CLIENT_SECRET=s3cr3t-sentinel-client E2E_KC_USER_PASSWORD=s3cr3t-sentinel-password
  printf '{"clients":[{"clientId":"argocd","secret":"s3cr3t-sentinel-client"}]}\n' > "$STUB_DIR/realm.json"
  step reconcile_realm_client
  _keycloak_reconcile_realm_client "$kc" "$t" "$r" argocd "$STUB_DIR/realm.json"
  step ensure_e2e_client create
  LOOKUP_EMPTY=1 _keycloak_ensure_e2e_client "$kc" "$t" "$r" s3cr3t-sentinel-client
  step ensure_e2e_client update
  _keycloak_ensure_e2e_client "$kc" "$t" "$r" s3cr3t-sentinel-client
  step ensure_e2e_identity update
  _keycloak_ensure_e2e_identity "$kc" "$t" "$r"
  step ensure_e2e_identity create
  USER_CREATE=1 _keycloak_ensure_e2e_identity "$kc" "$t" "$r"
  step smoke_ensure_client create
  LOOKUP_EMPTY=1 _keycloak_smoke_ensure_client "$kc" "$t" "$r" smoke
  step smoke_ensure_client exists
  _keycloak_smoke_ensure_client "$kc" "$t" "$r" smoke
  step smoke_ensure_user update
  _keycloak_smoke_ensure_user "$kc" "$t" "$r" smoke
  rm -f "$STUB_DIR/user-lookups"
  step smoke_ensure_user create
  USER_CREATE=1 _keycloak_smoke_ensure_user "$kc" "$t" "$r" smoke
  step smoke_set_password
  _keycloak_smoke_set_password "$kc" "$t" "$r" uuid s3cr3t-sentinel-password "$w"
  step smoke_ensure_realm create
  ( REALM_MISSING=1 _keycloak_smoke_ensure_realm "$kc" "$t" "$r" https://front.test "$w" ) || true
  step smoke_ensure_realm update
  _keycloak_smoke_ensure_realm "$kc" "$t" "$r" https://front.test "$w"
  step smoke_ensure_ldap_component create
  COMPONENT_EMPTY=1 _keycloak_smoke_ensure_ldap_component "$kc" "$t" "$r" source s3cr3t-sentinel-bind "$w"
  step smoke_ensure_ldap_component update
  _keycloak_smoke_ensure_ldap_component "$kc" "$t" "$r" source s3cr3t-sentinel-bind "$w"
  step seed_smoke_user
  ( set +eT; _keycloak_smoke_password() { printf s3cr3t-sentinel-password; }; keycloak_seed_smoke_user )
}

@test "keycloak bearer calls keep the token out of argv" {
  drive_every_bearer_function
  no_secret_in_argv
  cat "$STUB_DIR"/header.* | sort -u > "$STUB_DIR/headers"
  [ "$(cat "$STUB_DIR/headers")" = 'Authorization: Bearer s3cr3t-sentinel-token' ]
  # Recorded 2026-12-22 on m4 from keycloak.sh before this change (85e867a2), one line per request:
  # method, URL | flags | headers | first 16 characters of the body's SHA-256, body with short spaces.
  # The three requests after "smoke_ensure_realm create" are new: the old code ended the run there.
  sed 's/ *$//' "$STUB_DIR/requests" > "$STUB_DIR/requests.got"
  diff - "$STUB_DIR/requests.got" <<'GOLDEN'
## reconcile_realm_client
GET http://kc/admin/realms/shopping-cart/clients?clientId=argocd | --max-time 30 -sf | Authorization: Bearer s3cr3t-sentinel-token; |
PUT http://kc/admin/realms/shopping-cart/clients/uuid | --max-time 30 -sf | Authorization: Bearer s3cr3t-sentinel-token;Content-Type: application/json; | 1cc38e60aee770c7 { "clientId": "argocd", "secret": "s3cr3t-sentinel-client", "id": "uuid" }
## ensure_e2e_client create
GET http://kc/admin/realms/shopping-cart/clients?clientId=e2e-tests | --max-time 30 -sf | Authorization: Bearer s3cr3t-sentinel-token; |
POST http://kc/admin/realms/shopping-cart/clients | --max-time 30 -sS -o /dev/null -w %{http_code} | Authorization: Bearer s3cr3t-sentinel-token;Content-Type: application/json; | 58ffee0213d5b7f0 {"clientId":"e2e-tests","name":"e2e-tests","enabled":true,"protocol":"openid-connect","publicClient":false,"clientAuthenticatorType":"client-secret","secret":"s3cr3t-sentinel-client","directAccessGrantsEnabled":true,"standardFlowEnabled":false,"implicitFlowEnabled":false,"serviceAccountsEnabled":false,"redirectUris":[],"webOrigins":[]}
## ensure_e2e_client update
GET http://kc/admin/realms/shopping-cart/clients?clientId=e2e-tests | --max-time 30 -sf | Authorization: Bearer s3cr3t-sentinel-token; |
PUT http://kc/admin/realms/shopping-cart/clients/uuid | --max-time 30 -sS -o /dev/null -w %{http_code} | Authorization: Bearer s3cr3t-sentinel-token;Content-Type: application/json; | 5e651c0f43269105 { "clientId": "e2e-tests", "name": "e2e-tests", "enabled": true, "protocol": "openid-connect", "publicClient": false, "clientAuthenticatorType": "client-secret", "secret": "s3cr3t-sentinel-client", "directAccessGrantsEnabled": true, "standardFlowEnabled": false, "implicitFlowEnabled": false, "serviceAccountsEnabled": false, "redirectUris": [], "webOrigins": [], "id": "uuid" }
## ensure_e2e_identity update
POST http://kc/admin/realms/shopping-cart/roles | --max-time 30 -sS -o /dev/null -w %{http_code} | Authorization: Bearer s3cr3t-sentinel-token;Content-Type: application/json; | f9b29d0a7271527a {"name":"PAYMENT_USER"}
POST http://kc/admin/realms/shopping-cart/roles | --max-time 30 -sS -o /dev/null -w %{http_code} | Authorization: Bearer s3cr3t-sentinel-token;Content-Type: application/json; | 510819bc4995f008 {"name":"PAYMENT_WRITE"}
GET http://kc/admin/realms/shopping-cart/clients?clientId=e2e-tests | --max-time 30 -sf | Authorization: Bearer s3cr3t-sentinel-token; |
PUT http://kc/admin/realms/shopping-cart/clients/uuid | --max-time 30 -sS -o /dev/null -w %{http_code} | Authorization: Bearer s3cr3t-sentinel-token;Content-Type: application/json; | 5e651c0f43269105 { "clientId": "e2e-tests", "name": "e2e-tests", "enabled": true, "protocol": "openid-connect", "publicClient": false, "clientAuthenticatorType": "client-secret", "secret": "s3cr3t-sentinel-client", "directAccessGrantsEnabled": true, "standardFlowEnabled": false, "implicitFlowEnabled": false, "serviceAccountsEnabled": false, "redirectUris": [], "webOrigins": [], "id": "uuid" }
GET http://kc/admin/realms/shopping-cart/users?username=e2e-user&exact=true | --max-time 30 -sf | Authorization: Bearer s3cr3t-sentinel-token; |
PUT http://kc/admin/realms/shopping-cart/users/uuid/reset-password | --max-time 30 -sS -o /dev/null -w %{http_code} | Authorization: Bearer s3cr3t-sentinel-token;Content-Type: application/json; | b1adbfc6e61a5068 {"type":"password","value":"s3cr3t-sentinel-password","temporary":false}
GET http://kc/admin/realms/shopping-cart/roles/PAYMENT_USER | --max-time 30 -sf | Authorization: Bearer s3cr3t-sentinel-token; |
GET http://kc/admin/realms/shopping-cart/roles/PAYMENT_WRITE | --max-time 30 -sf | Authorization: Bearer s3cr3t-sentinel-token; |
POST http://kc/admin/realms/shopping-cart/users/uuid/role-mappings/realm | --max-time 30 -sS -o /dev/null -w %{http_code} | Authorization: Bearer s3cr3t-sentinel-token;Content-Type: application/json; | 5bcd915127b4e9ef [ { "name": "PAYMENT_USER" }, { "name": "PAYMENT_USER" } ]
## ensure_e2e_identity create
POST http://kc/admin/realms/shopping-cart/roles | --max-time 30 -sS -o /dev/null -w %{http_code} | Authorization: Bearer s3cr3t-sentinel-token;Content-Type: application/json; | f9b29d0a7271527a {"name":"PAYMENT_USER"}
POST http://kc/admin/realms/shopping-cart/roles | --max-time 30 -sS -o /dev/null -w %{http_code} | Authorization: Bearer s3cr3t-sentinel-token;Content-Type: application/json; | 510819bc4995f008 {"name":"PAYMENT_WRITE"}
GET http://kc/admin/realms/shopping-cart/clients?clientId=e2e-tests | --max-time 30 -sf | Authorization: Bearer s3cr3t-sentinel-token; |
PUT http://kc/admin/realms/shopping-cart/clients/uuid | --max-time 30 -sS -o /dev/null -w %{http_code} | Authorization: Bearer s3cr3t-sentinel-token;Content-Type: application/json; | 5e651c0f43269105 { "clientId": "e2e-tests", "name": "e2e-tests", "enabled": true, "protocol": "openid-connect", "publicClient": false, "clientAuthenticatorType": "client-secret", "secret": "s3cr3t-sentinel-client", "directAccessGrantsEnabled": true, "standardFlowEnabled": false, "implicitFlowEnabled": false, "serviceAccountsEnabled": false, "redirectUris": [], "webOrigins": [], "id": "uuid" }
GET http://kc/admin/realms/shopping-cart/users?username=e2e-user&exact=true | --max-time 30 -sf | Authorization: Bearer s3cr3t-sentinel-token; |
POST http://kc/admin/realms/shopping-cart/users | --max-time 30 -sS -o /dev/null -w %{http_code} | Authorization: Bearer s3cr3t-sentinel-token;Content-Type: application/json; | 8bb7063e2c5a8a75 {"username":"e2e-user","enabled":true,"emailVerified":true,"email":"e2e-user@example.invalid","firstName":"E2E","lastName":"User","requiredActions":[]}
GET http://kc/admin/realms/shopping-cart/users?username=e2e-user&exact=true | --max-time 30 -sf | Authorization: Bearer s3cr3t-sentinel-token; |
PUT http://kc/admin/realms/shopping-cart/users/uuid/reset-password | --max-time 30 -sS -o /dev/null -w %{http_code} | Authorization: Bearer s3cr3t-sentinel-token;Content-Type: application/json; | b1adbfc6e61a5068 {"type":"password","value":"s3cr3t-sentinel-password","temporary":false}
GET http://kc/admin/realms/shopping-cart/roles/PAYMENT_USER | --max-time 30 -sf | Authorization: Bearer s3cr3t-sentinel-token; |
GET http://kc/admin/realms/shopping-cart/roles/PAYMENT_WRITE | --max-time 30 -sf | Authorization: Bearer s3cr3t-sentinel-token; |
POST http://kc/admin/realms/shopping-cart/users/uuid/role-mappings/realm | --max-time 30 -sS -o /dev/null -w %{http_code} | Authorization: Bearer s3cr3t-sentinel-token;Content-Type: application/json; | 5bcd915127b4e9ef [ { "name": "PAYMENT_USER" }, { "name": "PAYMENT_USER" } ]
## smoke_ensure_client create
GET http://kc/admin/realms/shopping-cart/clients?clientId=smoke | --max-time 30 -sf | Authorization: Bearer s3cr3t-sentinel-token; |
POST http://kc/admin/realms/shopping-cart/clients | --max-time 30 -sf | Authorization: Bearer s3cr3t-sentinel-token;Content-Type: application/json; | 422907dcca3f4f4c { "clientId": "smoke", "enabled": true, "protocol": "openid-connect", "publicClient": true, "directAccessGrantsEnabled": true, "standardFlowEnabled": false, "serviceAccountsEnabled": false }
## smoke_ensure_client exists
GET http://kc/admin/realms/shopping-cart/clients?clientId=smoke | --max-time 30 -sf | Authorization: Bearer s3cr3t-sentinel-token; |
## smoke_ensure_user update
GET http://kc/admin/realms/shopping-cart/users?username=smoke&exact=true | --max-time 30 -sf | Authorization: Bearer s3cr3t-sentinel-token; |
PUT http://kc/admin/realms/shopping-cart/users/uuid | --max-time 30 -sf | Authorization: Bearer s3cr3t-sentinel-token;Content-Type: application/json; | ce9fabc3a4e81df7 { "enabled": true, "emailVerified": true, "email": "smoke@k3dm.local", "firstName": "smoke", "lastName": "smoke", "requiredActions": [] }
## smoke_ensure_user create
GET http://kc/admin/realms/shopping-cart/users?username=smoke&exact=true | --max-time 30 -sf | Authorization: Bearer s3cr3t-sentinel-token; |
POST http://kc/admin/realms/shopping-cart/users | --max-time 30 -sf | Authorization: Bearer s3cr3t-sentinel-token;Content-Type: application/json; | 0378d16202034be8 { "username": "smoke", "enabled": true, "emailVerified": true, "email": "smoke@k3dm.local", "firstName": "smoke", "lastName": "smoke", "requiredActions": [] }
GET http://kc/admin/realms/shopping-cart/users?username=smoke&exact=true | --max-time 30 -sf | Authorization: Bearer s3cr3t-sentinel-token; |
PUT http://kc/admin/realms/shopping-cart/users/uuid | --max-time 30 -sf | Authorization: Bearer s3cr3t-sentinel-token;Content-Type: application/json; | ce9fabc3a4e81df7 { "enabled": true, "emailVerified": true, "email": "smoke@k3dm.local", "firstName": "smoke", "lastName": "smoke", "requiredActions": [] }
## smoke_set_password
PUT http://kc/admin/realms/shopping-cart/users/uuid/reset-password | --max-time 30 -sf | Authorization: Bearer s3cr3t-sentinel-token;Content-Type: application/json; | ed74a28d916085db { "type": "password", "value": "s3cr3t-sentinel-password", "temporary": false }
## smoke_ensure_realm create
GET http://kc/admin/realms/shopping-cart | --max-time 30 -sf -o /dev/null | Authorization: Bearer s3cr3t-sentinel-token; |
POST http://kc/admin/realms | --max-time 30 -sf | Authorization: Bearer s3cr3t-sentinel-token;Content-Type: application/json; | 3365ddca8d46cc02 { "realm": "shopping-cart", "enabled": true, "displayName": "Shopping Cart", "sslRequired": "external", "registrationAllowed": false, "loginWithEmailAllowed": true, "attributes": { "frontendUrl": "https://front.test" } }
GET http://kc/admin/realms/shopping-cart | --max-time 30 -sf | Authorization: Bearer s3cr3t-sentinel-token; |
PUT http://kc/admin/realms/shopping-cart | --max-time 30 -sf | Authorization: Bearer s3cr3t-sentinel-token;Content-Type: application/json; | b69623e52237099d { "realm": "shopping-cart", "attributes": { "frontendUrl": "https://front.test" } }
## smoke_ensure_realm update
GET http://kc/admin/realms/shopping-cart | --max-time 30 -sf -o /dev/null | Authorization: Bearer s3cr3t-sentinel-token; |
GET http://kc/admin/realms/shopping-cart | --max-time 30 -sf | Authorization: Bearer s3cr3t-sentinel-token; |
PUT http://kc/admin/realms/shopping-cart | --max-time 30 -sf | Authorization: Bearer s3cr3t-sentinel-token;Content-Type: application/json; | b69623e52237099d { "realm": "shopping-cart", "attributes": { "frontendUrl": "https://front.test" } }
## smoke_ensure_ldap_component create
GET http://kc/admin/realms/shopping-cart/components?type=org.keycloak.storage.UserStorageProvider | --max-time 30 -sf | Authorization: Bearer s3cr3t-sentinel-token; |
GET http://kc/admin/realms/source/components?type=org.keycloak.storage.UserStorageProvider | --max-time 30 -sf | Authorization: Bearer s3cr3t-sentinel-token; |
POST http://kc/admin/realms/shopping-cart/components | --max-time 30 -sf | Authorization: Bearer s3cr3t-sentinel-token;Content-Type: application/json; | f99bd6117fbc0389 { "config": {} }
GET http://kc/admin/realms/shopping-cart/components?type=org.keycloak.storage.UserStorageProvider | --max-time 30 -sf | Authorization: Bearer s3cr3t-sentinel-token; |
GET http://kc/admin/realms/shopping-cart/components/uuid | --max-time 30 -sf | Authorization: Bearer s3cr3t-sentinel-token; |
PUT http://kc/admin/realms/shopping-cart/components/uuid | --max-time 30 -sf | Authorization: Bearer s3cr3t-sentinel-token;Content-Type: application/json; | e5015c94f2d6b81e { "id": "uuid", "config": { "bindCredential": [ "s3cr3t-sentinel-bind" ] } }
## smoke_ensure_ldap_component update
GET http://kc/admin/realms/shopping-cart/components?type=org.keycloak.storage.UserStorageProvider | --max-time 30 -sf | Authorization: Bearer s3cr3t-sentinel-token; |
GET http://kc/admin/realms/shopping-cart/components/uuid | --max-time 30 -sf | Authorization: Bearer s3cr3t-sentinel-token; |
PUT http://kc/admin/realms/shopping-cart/components/uuid | --max-time 30 -sf | Authorization: Bearer s3cr3t-sentinel-token;Content-Type: application/json; | e5015c94f2d6b81e { "id": "uuid", "config": { "bindCredential": [ "s3cr3t-sentinel-bind" ] } }
## seed_smoke_user
GET http://keycloak.shopping-cart.local/realms/master/protocol/openid-connect/token | --max-time 30 -sf --data-urlencode grant_type=password --data-urlencode client_id=admin-cli --data-urlencode username=admin --data-urlencode password=secret |  |
GET http://keycloak.shopping-cart.local/admin/realms/shopping-cart | --max-time 30 -sf -o /dev/null | Authorization: Bearer s3cr3t-sentinel-token; |
GET http://keycloak.shopping-cart.local/admin/realms/shopping-cart/clients?clientId=k3dm-smoke | --max-time 30 -sf | Authorization: Bearer s3cr3t-sentinel-token; |
GET http://keycloak.shopping-cart.local/admin/realms/shopping-cart/users?username=k3dm-smoke&exact=true | --max-time 30 -sf | Authorization: Bearer s3cr3t-sentinel-token; |
PUT http://keycloak.shopping-cart.local/admin/realms/shopping-cart/users/uuid | --max-time 30 -sf | Authorization: Bearer s3cr3t-sentinel-token;Content-Type: application/json; | ad0708b8d70ea44d { "enabled": true, "emailVerified": true, "email": "k3dm-smoke@k3dm.local", "firstName": "k3dm-smoke", "lastName": "smoke", "requiredActions": [] }
PUT http://keycloak.shopping-cart.local/admin/realms/shopping-cart/users/uuid/reset-password | --max-time 30 -sf | Authorization: Bearer s3cr3t-sentinel-token;Content-Type: application/json; | ed74a28d916085db { "type": "password", "value": "s3cr3t-sentinel-password", "temporary": false }
GOLDEN
}

@test "keycloak secret json is built from stdin" {
  local v='s3cr3t-sentinel "q" & / \ %d $x' w="$STUB_DIR/work" n
  printf '%s' "$v" | jq -Rs '{clients:[{clientId:"argocd",secret:.}]}' > "$STUB_DIR/realm.json"
  : > "$STUB_LOG"
  _keycloak_reconcile_realm_client http://kc token shopping-cart argocd "$STUB_DIR/realm.json"
  n=$(cat "$STUB_DIR/count")
  [ "$(jq -r .secret < "$STUB_DIR/body.$n")" = "$v" ]
  LOOKUP_EMPTY=1 _keycloak_ensure_e2e_client http://kc token shopping-cart "$v"
  n=$(cat "$STUB_DIR/count")
  [ "$(jq -r .secret < "$STUB_DIR/body.$n")" = "$v" ]
  [ "$(wc -l < "$STUB_DIR/body.$n")" -eq 0 ]
  E2E_KC_CLIENT_SECRET=x E2E_KC_USER_PASSWORD="$v" _keycloak_ensure_e2e_identity http://kc token shopping-cart
  n=$(( $(cat "$STUB_DIR/count") - 3 ))
  [ "$(jq -r .value < "$STUB_DIR/body.$n")" = "$v" ]
  [ "$(wc -l < "$STUB_DIR/body.$n")" -eq 0 ]
  _keycloak_smoke_set_password http://kc token shopping-cart uuid "$v" "$w"
  n=$(cat "$STUB_DIR/count")
  [ "$(jq -r .value < "$STUB_DIR/body.$n")" = "$v" ]
  _keycloak_smoke_ensure_ldap_component http://kc token shopping-cart source "$v" "$w"
  n=$(cat "$STUB_DIR/count")
  [ "$(jq -r '.config.bindCredential[0]' < "$STUB_DIR/body.$n")" = "$v" ]
  no_secret_in_argv
}

@test "a failed client update stops the step" {
  printf '{"clients":[{"clientId":"argocd"}]}\n' > "$STUB_DIR/realm.json"
  export CURL_FAIL_PUT=1
  run bash -c 'source "$REPO_ROOT/scripts/lib/system.sh"; source "$REPO_ROOT/scripts/lib/core.sh"; source "$REPO_ROOT/scripts/plugins/keycloak.sh"; if _keycloak_reconcile_realm_client http://kc token shopping-cart argocd "$STUB_DIR/realm.json"; then echo took-then; else echo took-else; fi'
  grep -q '^PUT ' "$STUB_DIR/requests"
  [[ "$output" == *took-else* ]]
  [[ "$output" != *"Reconciled"* ]]
}
