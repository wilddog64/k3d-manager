#!/usr/bin/env bats

setup() {
  source "${BATS_TEST_DIRNAME}/../test_helpers.bash"
  init_test_env
  PLUGINS_DIR="$BATS_TEST_TMPDIR/plugins"
  mkdir -p "$PLUGINS_DIR"
  for plugin in eso observability ldap keycloak; do
    ln -s "${SCRIPT_DIR}/plugins/${plugin}.sh" "$PLUGINS_DIR/${plugin}.sh"
  done
  cat >"$PLUGINS_DIR/vault.sh" <<'STUB'
_vault_configure_secret_writer_role() { return 0; }
STUB
  export PLUGINS_DIR
  # shellcheck disable=SC1090
  source "${SCRIPT_DIR}/plugins/argocd.sh"
  # shellcheck disable=SC1090
  source "${SCRIPT_DIR}/plugins/keycloak.sh"
  platform_ops_dir="${SCRIPT_DIR}/etc/argocd/platform-ops"
}

@test "platform-ops updates an installed Keycloak rotator and its Vault role" {
  local calls="$BATS_TEST_TMPDIR/keycloak-calls"
  _kubectl() {
    printf '%s\n' "$*" >>"$calls"
    case "$*" in
      *"get cronjob keycloak-credential-rotator"*) printf 'cronjob.batch/keycloak-credential-rotator\n' ;;
    esac
    return 0
  }
  _vault_configure_secret_writer_role() { printf 'vault %s\n' "$*" >>"$calls"; }
  _info() { printf '%s\n' "$*"; }
  export -f _kubectl _vault_configure_secret_writer_role _info
  run _argocd_platform_ops_rotator Keycloak identity _argocd_apply_existing_keycloak_rotator
  [ "$status" -eq 0 ]
  [[ "$output" == *"Keycloak rotator: applied"* ]]
  grep -F "apply -f ${platform_ops_dir}/keycloak-credential-rotator.yaml" "$calls"
  grep -F 'vault secrets vault keycloak-credential-rotator identity secret keycloak/admin keycloak-rotation keycloak-rotation' "$calls"
}

@test "platform-ops leaves an absent Keycloak rotator and Vault role alone" {
  local calls="$BATS_TEST_TMPDIR/keycloak-calls"
  _kubectl() {
    printf '%s\n' "$*" >>"$calls"
    case "$*" in
      *"get cronjob keycloak-credential-rotator"*) return 0 ;;
      *"get namespace"*) return 0 ;;
    esac
    return 0
  }
  _vault_configure_secret_writer_role() { printf 'vault %s\n' "$*" >>"$calls"; }
  _info() { printf '%s\n' "$*"; }
  export -f _kubectl _vault_configure_secret_writer_role _info
  run _argocd_platform_ops_rotator Keycloak identity _argocd_apply_existing_keycloak_rotator
  [ "$status" -eq 0 ]
  [[ "$output" == *"Keycloak rotator: skipped (not installed)"* ]]
  [[ "$output" == *"not installed here, left alone"* ]]
  run grep -F 'apply -f' "$calls"
  [ "$status" -ne 0 ]
  run grep -F 'vault ' "$calls"
  [ "$status" -ne 0 ]
}

@test "platform-ops reports a failed Keycloak rotator lookup as an error" {
  _kubectl() {
    case "$*" in
      *"get namespace identity"*) return 0 ;;
      *"get cronjob keycloak-credential-rotator"*) return 42 ;;
    esac
    return 0
  }
  _err() { printf '%s\n' "$*"; }
  _info() { printf '%s\n' "$*"; }
  export -f _kubectl _err _info
  run _argocd_platform_ops_rotator Keycloak identity _argocd_apply_existing_keycloak_rotator
  [ "$status" -eq 1 ]
  [[ "$output" == *"Keycloak rotator: failed"* ]]
  [[ "$output" == *"failed to check whether it is installed"* ]]
}

# Runs the real loop with a recorder in place of the helper, and compares its calls with the manifests in a folder.
unreached_rotators() {
  local dir="$1" manifest name func calls
  _argocd_platform_ops_rotator() { printf '%s\n' "$3" >>"$BATS_TEST_TMPDIR/reached"; }
  : >"$BATS_TEST_TMPDIR/reached"
  LDAP_ROTATOR_ENABLED=1 _argocd_platform_ops_rotators >/dev/null
  calls="$(cat "$BATS_TEST_TMPDIR/reached")"
  for manifest in "$dir"/*-credential-rotator.yaml; do
    name="${manifest##*/}"; name="${name%-credential-rotator.yaml}"
    case "$name" in
      argocd) func=_argocd_apply_credential_rotator ;;
      grafana) func=_observability_apply_grafana_rotator ;;
      ldap) func=_ldap_deploy_password_rotator ;;
      keycloak) func=_argocd_apply_existing_keycloak_rotator ;;
      *) func="no function known for $name" ;;
    esac
    grep -Fxq -- "$func" <<<"$calls" || printf '%s\n' "$name"
  done
}

@test "platform-ops reaches every rotator manifest in the folder" {
  local scratch="$BATS_TEST_TMPDIR/platform-ops"
  mkdir -p "$scratch"
  cp "${platform_ops_dir}"/*-credential-rotator.yaml "$scratch/"
  [ -f "$scratch/keycloak-credential-rotator.yaml" ]
  run unreached_rotators "$scratch"
  [ "$status" -eq 0 ]
  [ -z "$output" ]
  cp "${platform_ops_dir}/argocd-credential-rotator.yaml" "$scratch/planted-credential-rotator.yaml"
  run unreached_rotators "$scratch"
  [ "$output" = planted ]
}

scan_legacy_base64() {
  grep -rn -- 'base64 --decode' "$1"
}

@test "container templates use BusyBox-compatible base64 -d" {
  run scan_legacy_base64 "${SCRIPT_DIR}/etc"
  [ "$status" -eq 1 ]
}

@test "base64 guard detects a planted invocation in a scratch tree" {
  scratch_etc="${BATS_TEST_TMPDIR}/etc"
  mkdir -p "${scratch_etc}/ldap"
  printf '%s\n' 'base64 --decode' > "${scratch_etc}/ldap/planted.yaml.tmpl"
  run scan_legacy_base64 "$scratch_etc"
  [ "$status" -eq 0 ]
  [[ "$output" == *"${scratch_etc}/ldap/planted.yaml.tmpl"* ]]
}

@test "platform-ops rotators decode Kubernetes Secret data" {
  for manifest in \
    "${platform_ops_dir}/keycloak-credential-rotator.yaml" \
    "${platform_ops_dir}/argocd-credential-rotator.yaml" \
    "${platform_ops_dir}/grafana-credential-rotator.yaml"; do
    run grep -F -- 'base64 -d' "${manifest}"
    [ "$status" -eq 0 ]
  done
}

@test "platform-ops rotator notices report failures, skips and success safely" {
  for manifest in "${platform_ops_dir}"/{grafana,argocd,keycloak}-credential-rotator.yaml; do
    mkdir -p "$BATS_TEST_TMPDIR/work"
    # Exercise each notice block, including Keycloak's rollback warning.
    awk '/if \[ -n "\$slack_url" \]; then/ { n++; file=dir "/notice" n; print "set -eu" > file; print "work=\"" dir "/work\"" > file; capture=1 } capture { sub(/^ +/, ""); print > file; if ($0 == "fi") { close(file); capture=0 } }' dir="$BATS_TEST_TMPDIR" "$manifest"
    for block in "$BATS_TEST_TMPDIR"/notice*; do
      mkdir -p "$BATS_TEST_TMPDIR/stubs"
      cat > "$BATS_TEST_TMPDIR/stubs/curl" <<'STUB'
#!/bin/sh
while [ "$#" -gt 0 ]; do
  if [ "$1" = -o ]; then shift; printf '%s' "${REPLY_BODY:-no_service}" > "$1"; fi
  shift
done
printf '%s' "$HTTP_STATUS"
STUB
      chmod +x "$BATS_TEST_TMPDIR/stubs/curl"
      run env PATH="$BATS_TEST_TMPDIR/stubs:$PATH" slack_url='https://secret-webhook-marker' HTTP_STATUS=404 /bin/sh "$block"
      [ "$status" -eq 0 ]
      [[ "$output" == *'WARN slack notice not delivered: HTTP 404 no_service'* ]]
      [[ "$output" != *'secret-webhook-marker'* ]]
      run env PATH="$BATS_TEST_TMPDIR/stubs:$PATH" slack_url='https://secret-webhook-marker' HTTP_STATUS=200 /bin/sh "$block"
      [ "$status" -eq 0 ]
      [[ "$output" != *WARN* ]]
      run env PATH="$BATS_TEST_TMPDIR/stubs:$PATH" slack_url='' HTTP_STATUS=200 /bin/sh "$block"
      [ "$status" -eq 0 ]
      [[ "$output" == *'WARN slack notice skipped'* ]]
      run env PATH="$BATS_TEST_TMPDIR/stubs:$PATH" slack_url='https://secret-webhook-marker' HTTP_STATUS=404 REPLY_BODY='https://secret-webhook-marker' /bin/sh "$block"
      [ "$status" -eq 0 ]
      [[ "$output" != *'secret-webhook-marker'* ]]
    done
    rm -f "$BATS_TEST_TMPDIR"/notice*
  done
}

@test "rotators disarm the restore trap before the Slack notice" {
  for manifest in "${platform_ops_dir}"/{grafana,argocd,keycloak}-credential-rotator.yaml; do
    phase2=0
    case "$manifest" in
      *keycloak*) phase2="$(grep -nF "trap 'rollback; rm -rf \"\$work\"' EXIT" "$manifest" | cut -d: -f1)" ;;
      *) phase2="$(grep -nF "trap 'restore; rm -rf \"\$work\"' EXIT" "$manifest" | cut -d: -f1)" ;;
    esac
    phase3="$(grep -nF "trap 'rm -rf \"\$work\"' EXIT" "$manifest" | tail -1 | cut -d: -f1)"
    slack="$(grep -nF 'slack_url="$(kubectl' "$manifest" | tail -1 | cut -d: -f1)"
    [ -n "$phase2" ]
    [ -n "$phase3" ]
    [ -n "$slack" ]
    [ "$phase2" -lt "$phase3" ]
    [ "$phase3" -lt "$slack" ]
  done
}
