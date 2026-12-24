#!/usr/bin/env bats

setup() {
  exec </dev/null
  REPO_ROOT="$(cd "$(dirname "$BATS_TEST_FILENAME")/../../.." && pwd)"
  export REPO_ROOT
  TEST_TMPDIR="$(mktemp -d)"; STUB_BIN="$TEST_TMPDIR/bin"
  mkdir -p "$STUB_BIN" "$TEST_TMPDIR/home" "$TEST_TMPDIR/tmp"
  REAL_JQ="$(command -v jq)"; REAL_SED="$(command -v sed)"; REAL_PYTHON="$(command -v python3)"
  export HOME="$TEST_TMPDIR/home" TMPDIR="$TEST_TMPDIR/tmp" STUB_LOG="$TEST_TMPDIR/argv" STUB_DIR="$TEST_TMPDIR" REAL_JQ REAL_SED REAL_PYTHON
  cat >"$STUB_BIN/curl" <<'STUB'
#!/bin/bash
printf '%s\0' "$0" "$@" >> "$STUB_LOG"
n=0; [[ -f "$STUB_DIR/count" ]] && n=$(cat "$STUB_DIR/count"); n=$((n+1)); printf '%s' "$n" > "$STUB_DIR/count"
while (($#)); do case "$1" in -H) case "$2" in @/dev/fd/*) cat "${2#@}" > "$STUB_DIR/header.$n";; esac; shift 2;; --data-binary) case "$2" in @-) cat > "$STUB_DIR/body.$n";; @*) cat "${2#@}" > "$STUB_DIR/body.$n";; *) printf '%s' "$2" > "$STUB_DIR/body.$n";; esac; shift 2;; -d) printf '%s' "$2" > "$STUB_DIR/body.$n"; shift 2;; *) shift;; esac; done
[[ -f "$STUB_DIR/response" ]] && cat "$STUB_DIR/response"
[[ -n "${CURL_HTTP_CODE:-}" ]] && printf '%s' "$CURL_HTTP_CODE"
exit "${CURL_RC:-0}"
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
for ((i=1;i<=$#;i++)); do eval "arg=\${$i}"; if [[ "$arg" == --patch-file ]]; then j=$((i+1)); eval "path=\${$j}"; cat "$path" > "$STUB_DIR/patch"; fi; done
cat > "$STUB_DIR/kubectl-stdin"
exit "${KUBECTL_RC:-0}"
STUB
  chmod +x "$STUB_BIN"/*; export PATH="$STUB_BIN:$PATH"
}

teardown() { rm -rf "$TEST_TMPDIR"; }

@test "admin token login sends the body through stdin" {
  sed -n '/^function _acg_keycloak_admin_token()/,/^}/p' "$REPO_ROOT/bin/cluster-up" > "$STUB_DIR/function.sh"
  [ -s "$STUB_DIR/function.sh" ]
  source "$STUB_DIR/function.sh"
  _kc_admin_pass='s3cr3t-sentinel!@#%^*'
  _acg_keycloak_admin_token http://kc/token first >/dev/null
  _acg_keycloak_admin_token http://kc/token second >/dev/null
  [ -s "$STUB_LOG" ]
  [ "$(cat "$STUB_DIR/body.1")" = 'client_id=admin-cli&grant_type=password&username=admin&password=s3cr3t-sentinel!@#%^*' ]
  [ "$(cat "$STUB_DIR/body.2")" = 'client_id=admin-cli&username=admin&password=s3cr3t-sentinel!@#%^*&grant_type=password' ]
  local logged
  logged=$(tr '\0' '\n' < "$STUB_LOG")
  [[ "$logged" != *'s3cr3t-sentinel'* ]]
  [[ "$logged" == *'-X'*POST*'http://kc/token'* ]]
}

@test "realm json gets the five secrets without arguments" {
  sed -n '/^function _acg_render_realm_json()/,/^}/p' "$REPO_ROOT/bin/cluster-up" > "$STUB_DIR/function.sh"
  [ -s "$STUB_DIR/function.sh" ]
  printf '${ARGOCD_CLIENT_SECRET}|${ORDER_SERVICE_CLIENT_SECRET}|${PRODUCT_CATALOG_CLIENT_SECRET}|${GRAFANA_CLIENT_SECRET}|${LDAP_BIND_CREDENTIAL}\r\n\n' > "$STUB_DIR/template"
  source "$STUB_DIR/function.sh"
  _argocd_client_secret=a; _order_client_secret=o; _product_client_secret=p; _grafana_client_secret=g; _ldap_bind_pass='bind&/\'
  _acg_render_realm_json "$STUB_DIR/template" "$STUB_DIR/out"
  [ -s "$STUB_LOG" ]
  printf 'a|o|p|g|bind&/\\\r\n' > "$STUB_DIR/expected"
  cmp "$STUB_DIR/expected" "$STUB_DIR/out"
  [ "$(python3 -c 'import os,stat,sys; print(oct(stat.S_IMODE(os.stat(sys.argv[1]).st_mode)))' "$STUB_DIR/out")" = 0o600 ]
  [[ "$(tr '\0' '\n' < "$STUB_LOG")" != *'bind&/'* ]]
  local final_newlines count
  for count in 0 1 2; do
    printf 'x${ARGOCD_CLIENT_SECRET}' > "$STUB_DIR/template"
    for ((final_newlines=0; final_newlines<count; final_newlines++)); do printf '\n' >> "$STUB_DIR/template"; done
    _acg_render_realm_json "$STUB_DIR/template" "$STUB_DIR/out"
    printf 'xa\n' > "$STUB_DIR/expected"
    cmp "$STUB_DIR/expected" "$STUB_DIR/out"
  done
}

@test "realm import and argocd redirect keep the token out of argv" {
  sed -n '/^function _acg_keycloak_import_realm()/,/^}/p' "$REPO_ROOT/bin/cluster-up" > "$STUB_DIR/import.sh"
  sed -n '/^function _acg_keycloak_argocd_redirect()/,/^}/p' "$REPO_ROOT/bin/cluster-up" > "$STUB_DIR/redirect.sh"
  [ -s "$STUB_DIR/import.sh" ] && [ -s "$STUB_DIR/redirect.sh" ]
  printf '{"realm":"shopping-cart"}\n' > "$STUB_DIR/realm"
  printf '201' > "$STUB_DIR/response"
  source "$REPO_ROOT/scripts/lib/system.sh"; source "$REPO_ROOT/scripts/lib/core.sh"
  source "$STUB_DIR/import.sh"; source "$STUB_DIR/redirect.sh"
  _acg_keycloak_import_realm s3cr3t-sentinel-token "$STUB_DIR/realm" http://kc/admin/realms
  _acg_keycloak_argocd_redirect s3cr3t-sentinel-token uuid https://argocd.example.test
  [ -s "$STUB_LOG" ]
  [ "$(cat "$STUB_DIR/header.1")" = 'Authorization: Bearer s3cr3t-sentinel-token' ]
  [ "$(cat "$STUB_DIR/body.1")" = '{"realm":"shopping-cart"}' ]
  [ "$(cat "$STUB_DIR/header.2")" = 'Authorization: Bearer s3cr3t-sentinel-token' ]
  [ "$(cat "$STUB_DIR/body.2")" = '{"redirectUris":["http://localhost:8080/*","http://argocd.shopping-cart.local/*","https://argocd.shopping-cart.local/*","https://argocd.example.test/*"],"webOrigins":["+"]}' ]
  local logged
  logged=$(tr '\0' '\n' < "$STUB_LOG")
  [[ "$logged" != *s3cr3t-sentinel-token* ]]
  [[ "$logged" == *'-X'*POST*'/admin/realms'* ]]
  [[ "$logged" == *'-X'*PUT*'/clients/uuid'* ]]
  [ "$(tr '\0' '\n' < "$STUB_LOG" | grep -A1 -x -- '--max-time' | grep -cx 0)" -eq 2 ]
}

@test "ldap provider sends both secrets through stdin" {
  sed -n '/^function _acg_keycloak_add_ldap_provider()/,/^}/p' "$REPO_ROOT/bin/cluster-up" > "$STUB_DIR/function.sh"
  [ -s "$STUB_DIR/function.sh" ]
  source "$STUB_DIR/function.sh"
  _acg_keycloak_add_ldap_provider keycloak-0 s3cr3t-sentinel-admin s3cr3t-sentinel-bind
  [ -s "$STUB_LOG" ]
  [ "$(cat "$STUB_DIR/kubectl-stdin")" = $'s3cr3t-sentinel-admin\ns3cr3t-sentinel-bind' ]
  [[ "$(tr '\0' '\n' < "$STUB_LOG")" != *s3cr3t-sentinel-admin* ]]
  [[ "$(tr '\0' '\n' < "$STUB_LOG")" != *s3cr3t-sentinel-bind* ]]
}

@test "ldap provider keeps blanks at the ends of a password" {
  sed -n '/^function _acg_keycloak_add_ldap_provider()/,/^}/p' "$REPO_ROOT/bin/cluster-up" > "$STUB_DIR/function.sh"
  local reads
  reads=$(grep -E '^ *(IFS= )?read -r (KC_ADMIN_PASS|LDAP_BIND)$' "$STUB_DIR/function.sh")
  [ "$(printf '%s\n' "$reads" | wc -l | tr -d ' ')" = 2 ]
  run sh -c "$reads"'
printf "[%s][%s]" "$KC_ADMIN_PASS" "$LDAP_BIND"' <<<$'  made up \n\tbind\\x  '
  [ "$output" = $'[  made up ][\tbind\\x  ]' ]
}

@test "argocd oidc patch goes through a pipe" {
  sed -n '/^function _acg_patch_argocd_oidc_secret()/,/^}/p' "$REPO_ROOT/bin/cluster-up" > "$STUB_DIR/function.sh"
  [ -s "$STUB_DIR/function.sh" ]
  source "$STUB_DIR/function.sh"
  _acg_patch_argocd_oidc_secret s3cr3t-sentinel-client
  [ -s "$STUB_LOG" ]
  [ "$(cat "$STUB_DIR/patch")" = '{"stringData":{"oidc.keycloak.clientSecret":"s3cr3t-sentinel-client"}}' ]
  [[ "$(tr '\0' '\n' < "$STUB_LOG")" == *'/dev/fd/'* ]]
  [[ "$(tr '\0' '\n' < "$STUB_LOG")" != *s3cr3t-sentinel-client* ]]
  export KUBECTL_RC=1
  run bash -c 'source "$STUB_DIR/function.sh"; _acg_patch_argocd_oidc_secret sentinel'
  [ "$status" -ne 0 ]
}

@test "cluster-up calls each new function and keeps no secret argument" {
  local flat="$STUB_DIR/top-level" name count
  awk '/^function /{f=1} !f{print} f&&/^[})]/{f=0}' "$REPO_ROOT/bin/cluster-up" | awk '{ if (sub(/\\$/, "")) printf "%s ", $0; else print }' > "$flat"
  grep -q 'patch configmap argocd-cm' "$flat"
  for name in _acg_render_realm_json _acg_keycloak_import_realm _acg_keycloak_add_ldap_provider _acg_patch_argocd_oidc_secret _acg_keycloak_argocd_redirect; do
    count="$(grep -c "$name" "$flat")" || true
    [ "$count" -eq 1 ] || { echo "$name: $count calls"; return 1; }
  done
  [ "$(grep -c '_acg_keycloak_admin_token "http://localhost:.* first' "$flat")" -eq 1 ]
  [ "$(grep -c '_acg_keycloak_admin_token "http://keycloak.shopping-cart.local/.* second' "$flat")" -eq 1 ]
  run grep -nE 'Authorization: Bearer \$|[&"]password=\$|KC_ADMIN_PASS="?\$\{|LDAP_BIND="?\$\{|sed .*(_CLIENT_SECRET|LDAP_BIND_CREDENTIAL)|patch secret .*--patch[ =]' "$flat"
  [ "$status" -eq 1 ]
}
