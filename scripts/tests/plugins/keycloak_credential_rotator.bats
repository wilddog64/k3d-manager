#!/usr/bin/env bats

setup() {
  source "${BATS_TEST_DIRNAME}/../test_helpers.bash"
  init_test_env
  PLUGINS_DIR="$BATS_TEST_TMPDIR/plugins"
  mkdir -p "$PLUGINS_DIR"
  ln -s "${SCRIPT_DIR}/plugins/eso.sh" "$PLUGINS_DIR/eso.sh"
  cat >"$PLUGINS_DIR/vault.sh" <<'STUB'
_vault_configure_secret_writer_role() { return 0; }
STUB
  export PLUGINS_DIR
  source "${BATS_TEST_DIRNAME}/../../plugins/keycloak.sh"
  manifest="${SCRIPT_DIR}/etc/argocd/platform-ops/keycloak-credential-rotator.yaml"
  body="$(yq -r 'select(.kind == "CronJob") | .spec.jobTemplate.spec.template.spec.containers[0].args[0]' "$manifest")"
}

@test "keycloak rotator: CronJob has identity schedule and concurrency policy" {
  [ "$(yq -r 'select(.kind == "CronJob") | .metadata.namespace' "$manifest")" = "identity" ]
  [ "$(yq -r 'select(.kind == "CronJob") | .spec.schedule' "$manifest")" = "0 0 1 * *" ]
  [ "$(yq -r 'select(.kind == "CronJob") | .spec.concurrencyPolicy' "$manifest")" = "Forbid" ]
}

@test "keycloak rotator: Vault payload preserves db_password" {
  local forward rollback
  # Scope each assertion to the single line performing that write. A body-wide grep cannot
  # distinguish the forward write from the rollback write, and the rollback write mentions
  # db_password too — so a body-wide check stays green even when the forward write drops it.
  forward="$(grep -F 'old_db' <<<"$body")"
  [ -n "$forward" ]
  grep -Fq 'index("\n") as $i' <<<"$forward"
  [[ "$forward" == *'db_password:.[ $i + 1:]'* ]]

  rollback="$(grep -F '$admin_secret' <<<"$body")"
  [ -n "$rollback" ]
  [[ "$rollback" == *'admin_password:.data.data.admin_password,db_password:.data.data.db_password'* ]]
}

@test "keycloak rotator: never mutates keycloak-secrets ExternalSecret" {
  run grep -E 'keycloak-secrets.*(annotate|patch|force-sync)|(annotate|patch|force-sync).*keycloak-secrets' <<<"$body"
  [ "$status" -ne 0 ]
}

@test "keycloak rotator: uses the master realm" {
  [[ "$body" == *"realms/master"* ]]
  run grep -F 'realms/home' <<<"$body"
  [ "$status" -ne 0 ]
}

@test "keycloak rotator: rollback trap precedes reset-password" {
  # The first reset-password is inside rollback(), which is defined before the trap; the second is the forward one.
  [ "$(grep -c 'reset-password' <<<"$body")" -eq 2 ]
  [ "$(grep -cF "trap 'rollback; rm -rf \"\$work\"' EXIT" <<<"$body")" -eq 1 ]
  trap_line="$(grep -nF "trap 'rollback; rm -rf \"\$work\"' EXIT" <<<"$body" | cut -d: -f1)"
  reset_line="$(grep -n 'reset-password' <<<"$body" | tail -1 | cut -d: -f1)"
  [ "$trap_line" -lt "$reset_line" ]
}

@test "keycloak rotator: password is not placed in URL or -u argv" {
  run grep -E -- '(-u[[:space:]]+[^|]*\$|https?[^" ]*password=)' <<<"$body"
  [ "$status" -ne 0 ]
}

@test "keycloak rotator: no request body carrying a password is passed in argv" {
  run grep -E -- '-d[[:space:]]+"\$(token|rollback|verify)_body"' <<<"$body"
  [ "$status" -ne 0 ]

  # Login, both password changes and the Vault rollback on stdin; three token forms and the Vault write from a file.
  [ "$(grep -cE -- '--data @-' <<<"$body")" -eq 4 ]
  [ "$(grep -cE -- '--data(-binary)? "@\$work/' <<<"$body")" -eq 4 ]
}

@test "keycloak rotator: every curl is captured or redirected" {
  while IFS= read -r line; do
    case "$line" in
      *curl*)
        [[ "$line" == *'$(curl '* || "$line" == *'| curl '* || "$line" == *'>/dev/null'* ]]
        ;;
    esac
  done <<<"$body"
}

@test "keycloak rotator: apply path applies the manifest" {
  apply_log="$BATS_TEST_TMPDIR/apply.log"
  export apply_log
  _kubectl() { printf '%s\n' "$*" >>"$apply_log"; }
  export -f _kubectl
  _vault_configure_secret_writer_role() { :; }
  export -f _vault_configure_secret_writer_role
  _keycloak_apply_credential_rotator
  grep -F -- "$manifest" "$apply_log"
}

@test "keycloak rotator: apply path configures the exact Vault role" {
  role_log="$BATS_TEST_TMPDIR/role.log"
  _kubectl() { :; }
  export -f _kubectl
  _vault_configure_secret_writer_role() { printf '%s\n' "$*" >"$role_log"; }
  export -f _vault_configure_secret_writer_role
  run _keycloak_apply_credential_rotator
  [ "$status" -eq 0 ]
  [ "$(cat "$role_log")" = "secrets vault keycloak-credential-rotator identity secret keycloak/admin keycloak-rotation keycloak-rotation" ]
}

@test "keycloak rotator: absent manifest is a no-op" {
  SCRIPT_DIR="$BATS_TEST_TMPDIR/empty"
  mkdir -p "$SCRIPT_DIR"
  _kubectl() { return 1; }
  export -f _kubectl
  run _keycloak_apply_credential_rotator
  [ "$status" -eq 0 ]
}

@test "keycloak rotator: absent Vault role helper is safe" {
  unset -f _vault_configure_secret_writer_role
  _kubectl() { :; }
  export -f _kubectl
  run _keycloak_apply_credential_rotator
  [ "$status" -eq 0 ]
}

@test "keycloak rotator: failed manifest apply does not write the Vault role" {
  local role_log="$BATS_TEST_TMPDIR/failed-apply-role.log"
  _kubectl() { return 7; }
  _vault_configure_secret_writer_role() { printf 'called\n' >>"$role_log"; }
  export -f _kubectl _vault_configure_secret_writer_role
  run _keycloak_apply_credential_rotator
  [ "$status" -eq 1 ]
  [ ! -e "$role_log" ]
}

@test "keycloak rotator: failed Vault role reports an error" {
  _kubectl() { return 0; }
  _vault_configure_secret_writer_role() { return 9; }
  _err() { printf '%s\n' "$*"; }
  export -f _kubectl _vault_configure_secret_writer_role _err
  run _keycloak_apply_credential_rotator
  [ "$status" -eq 1 ]
  [[ "$output" == *"failed to configure Keycloak rotation Vault role"* ]]
}

@test "keycloak rotator: the Keycloak deploy stops when the rotator fails" {
  local body
  body="$(declare -f deploy_keycloak)"
  [ "$(grep -c '_keycloak_apply_credential_rotator' <<<"$body")" -eq 1 ]
  grep -Eq '_keycloak_apply_credential_rotator \|\| return 1' <<<"$body"
}

# Runs the job's own script. The stubs answer by address; the Vault write that stores the new value always fails,
# so the rollback runs. WRITE_BACK_FAILS=1 makes the write of the old value fail too.
run_rotation() {
  local stub="$BATS_TEST_TMPDIR/stub"
  mkdir -p "$stub"
  printf 'made-up-jwt' >"$BATS_TEST_TMPDIR/jwt"
  cat >"$stub/curl" <<'STUB'
#!/bin/sh
all="$*"
case "$all" in
  *"--data @-"*) cat >/dev/null ;;
esac
case "$all" in
  *--config*) echo slack >>"$CALLS"; printf 200 ;;
  *auth/kubernetes/login*) echo '{"auth":{"client_token":"made-up"}}' ;;
  *"-X PUT"*secret/data/keycloak/admin*vault_forward*|*vault_forward_body*) echo forward >>"$CALLS"; exit 22 ;;
  *"-X PUT"*secret/data/keycloak/admin*) echo write-back >>"$CALLS"; [ "$WRITE_BACK_FAILS" = 1 ] && exit 22; exit 0 ;;
  *secret/data/keycloak/admin*) echo '{"data":{"data":{"admin_password":"made-up-old","db_password":"made-up-db"}}}' ;;
  *openid-connect/token*) echo '{"access_token":"made-up"}' ;;
  *reset-password*) echo reset >>"$CALLS" ;;
  *users?username*) echo '[{"id":"made-up-id"}]' ;;
  *) echo "unexpected: $all" >>"$CALLS"; exit 99 ;;
esac
STUB
  cat >"$stub/kubectl" <<'STUB'
#!/bin/sh
printf 'https://slack.invalid/made-up' | base64
STUB
  chmod +x "$stub/curl" "$stub/kubectl"
  printf '%s\n' "${body//\/var\/run\/secrets\/kubernetes.io\/serviceaccount\/token/$BATS_TEST_TMPDIR/jwt}" >"$BATS_TEST_TMPDIR/rotate.sh"
  export CALLS="$BATS_TEST_TMPDIR/calls"
  : >"$CALLS"
  PATH="$stub:$PATH" WRITE_BACK_FAILS="$1" run /bin/sh -e "$BATS_TEST_TMPDIR/rotate.sh"
}

@test "keycloak rotator: a failed write of the old value to Vault sends the alert" {
  run_rotation 1
  [ "$status" -ne 0 ]
  [ "$(paste -sd ' ' "$CALLS")" = "reset forward reset write-back slack" ]
}

@test "keycloak rotator: a complete rollback sends no alert" {
  run_rotation 0
  [ "$status" -ne 0 ]
  [ "$(paste -sd ' ' "$CALLS")" = "reset forward reset write-back" ]
}
