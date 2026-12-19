#!/usr/bin/env bats

setup() {
  source "${BATS_TEST_DIRNAME}/../test_helpers.bash"
  init_test_env
  HOME="$BATS_TEST_TMPDIR/home"
  mkdir -p "$HOME"
  export HOME
  source "${HUB_RECOVERY_SCRIPT:-${BATS_TEST_DIRNAME}/../../plugins/hub_recovery.sh}"
  keycloak_smoke_vault_preseed() { :; }
  HOSTNET_DRIFT_BIN="$BATS_TEST_TMPDIR/hostnet-drift-default"
  printf '#!/usr/bin/env bash\nexit 0\n' >"$HOSTNET_DRIFT_BIN"
  chmod +x "$HOSTNET_DRIFT_BIN"
  export HOSTNET_DRIFT_BIN
  RECOVERY_ROOT="${BATS_TEST_TMPDIR}/recovery"
  mkdir -p "$RECOVERY_ROOT/server-db"
  : > "$RECOVERY_ROOT/server-db/state.db"
  : > "$RECOVERY_ROOT/server-token"
  cat > "$RECOVERY_ROOT/pv-pvc.yaml" <<'YAML'
kind: PersistentVolumeClaim
metadata:
  name: data-vault-0
YAML
  local record node namespace claim storage
  while IFS='|' read -r node namespace claim storage; do
    mkdir -p "$RECOVERY_ROOT/$storage/pvc-00000000-0000-0000-0000-000000000000_${namespace}_${claim}"
    printf '%s\n' "  name: $claim" >> "$RECOVERY_ROOT/pv-pvc.yaml"
  done < <(_hub_recovery_records)
  TARGET_ROOT="${BATS_TEST_TMPDIR}/targets"
  export HUB_RECOVERY_LOCAL_PATH_ROOT="$TARGET_ROOT"
  TARGETS_FILE="${BATS_TEST_TMPDIR}/targets.tsv"
  PV_JSON='{"items":['
  local separator=""
  while IFS='|' read -r node namespace claim storage; do
    PV_JSON+="${separator}{\"spec\":{\"claimRef\":{\"namespace\":\"${namespace}\",\"name\":\"${claim}\"},\"local\":{\"path\":\"${TARGET_ROOT}/pvc-00000000-0000-0000-0000-000000000001_${namespace}_${claim}\"},\"nodeAffinity\":{\"required\":{\"nodeSelectorTerms\":[{\"matchExpressions\":[{\"key\":\"kubernetes.io/hostname\",\"values\":[\"k3d-k3d-cluster-${node}\"]}]}]}}}}"
    separator=','
  done < <(_hub_recovery_records)
  PV_JSON+=']}'
  _kubectl() { printf '%s\n' "$PV_JSON"; }
  local uuid
  while IFS='|' read -r node namespace claim storage; do
    uuid="00000000-0000-0000-0000-000000000001"
    mkdir -p "$TARGET_ROOT/pvc-${uuid}_${namespace}_${claim}"
    printf '%s|%s|%s|k3d-k3d-cluster-%s|%s/pvc-%s_%s_%s\n' "$node" "$namespace" "$claim" "$node" "$TARGET_ROOT" "$uuid" "$namespace" "$claim" >> "$TARGETS_FILE"
  done < <(_hub_recovery_records)
}

@test "hub recovery records: maps five restorable claims without Trivy" {
  run _hub_recovery_records
  [ "$status" -eq 0 ]
  [ "$(printf '%s\n' "$output" | wc -l | tr -d ' ')" -eq 5 ]
  [[ "$output" != *trivy* ]]
}

@test "hub_recovery_validate: accepts the complete five-claim source map" {
  run hub_recovery_validate "$RECOVERY_ROOT"
  [ "$status" -eq 0 ]
  [[ "$output" == *"5 logical claims"* ]]
}

@test "hub_recovery_validate: a pre-2026-10-09 snapshot with retired ldap claims still validates" {
  mkdir -p "$RECOVERY_ROOT/node-agent-0-storage/pvc-00000000-0000-0000-0000-000000000000_identity_ldap-data-pvc"
  mkdir -p "$RECOVERY_ROOT/node-agent-0-storage/pvc-00000000-0000-0000-0000-000000000000_identity_ldap-config-pvc"
  run hub_recovery_validate "$RECOVERY_ROOT"
  [ "$status" -eq 0 ]
  [[ "$output" == *"5 logical claims"* ]]
}

@test "hub recovery records: retired osixia ldap claims are not captured" {
  run _hub_recovery_records
  [ "$status" -eq 0 ]
  [[ "$output" != *"ldap-data-pvc"* ]]
  [[ "$output" != *"ldap-config-pvc"* ]]
  [[ "$output" == *"identity|data-openldap-0"* ]]
}

@test "_hub_recovery_sync_vault_root_token: accepts a matching Keychain read-back" {
  _is_mac() { return 0; }
  _kubectl() { printf '%s' 'dGVzdC1yb290LXRva2Vu'; }
  security() {
    case "$1" in
      -i) cat >/dev/null; return 0 ;;
      find-generic-password) printf '%s\n' 'test-root-token'; return 0 ;;
      *) return 1 ;;
    esac
  }
  export -f _is_mac _kubectl security

  run _hub_recovery_sync_vault_root_token hub
  [ "$status" -eq 0 ]
  [[ "$output" != *'test-root-token'* ]]
}

@test "_hub_recovery_sync_vault_root_token: rejects a mismatching Keychain read-back" {
  _is_mac() { return 0; }
  _kubectl() { printf '%s' 'dGVzdC1yb290LXRva2Vu'; }
  security() {
    case "$1" in
      -i) cat >/dev/null; return 0 ;;
      find-generic-password) printf '%s\n' 'different-token'; return 0 ;;
      *) return 1 ;;
    esac
  }
  export -f _is_mac _kubectl security

  run _hub_recovery_sync_vault_root_token hub
  [ "$status" -eq 1 ]
  [[ "$output" == *'Keychain service k3dm-vault-root-token did not retain the Vault root token'* ]]
  [[ "$output" == *'security unlock-keychain'* ]]
  [[ "$output" != *'test-root-token'* ]]
}

@test "_hub_recovery_sync_vault_root_token: rejects a failed Keychain read-back without exposing the token" {
  local argv_log="${BATS_TEST_TMPDIR}/security-argv.log"
  _is_mac() { return 0; }
  _kubectl() { printf '%s' 'dGVzdC1yb290LXRva2Vu'; }
  security() {
    printf '%s\n' "$*" >> "$argv_log"
    case "$1" in
      -i) cat >/dev/null; return 0 ;;
      find-generic-password) return 1 ;;
      *) return 1 ;;
    esac
  }
  export -f _is_mac _kubectl security

  run _hub_recovery_sync_vault_root_token hub
  [ "$status" -eq 1 ]
  [[ "$output" == *'Keychain service k3dm-vault-root-token could not be read back'* ]]
  [[ "$output" == *'security unlock-keychain'* ]]
  [[ "$output" != *'test-root-token'* ]]
  run cat "$argv_log"
  [[ "$output" != *'test-root-token'* ]]
}

@test "hub_recovery_plan: emits the dependency map by logical claim" {
  run hub_recovery_plan "$RECOVERY_ROOT"
  [ "$status" -eq 0 ]
  [ "$(printf '%s\n' "$output" | grep -c '^RESTORE ' )" -eq 5 ]
  [[ "$output" == *"node=server-0 claim=secrets/data-vault-0"* ]]
  [[ "$output" == *"node=agent-1 claim=identity/postgres-keycloak-pvc"* ]]
}

@test "hub_recovery_validate: rejects a duplicate captured claim" {
  mkdir -p "$RECOVERY_ROOT/node-agent-0-storage/pvc-11111111-1111-1111-1111-111111111111_identity_data-openldap-0"
  run hub_recovery_validate "$RECOVERY_ROOT"
  [ "$status" -ne 0 ]
  [[ "$output" == *"Expected exactly one source tree"* ]]
}

@test "hub_recovery_validate: rejects an unexpected PVC tree" {
  mkdir -p "$RECOVERY_ROOT/node-agent-0-storage/pvc-22222222-2222-2222-2222-222222222222_extra_unknown"
  run hub_recovery_validate "$RECOVERY_ROOT"
  [ "$status" -ne 0 ]
  [[ "$output" == *"expected 5"* ]]
}

@test "hub_recovery_validate: ignores files below a mapped PVC root" {
  mkdir -p "$RECOVERY_ROOT/node-agent-0-storage/pvc-00000000-0000-0000-0000-000000000000_identity_data-openldap-0/database"
  run hub_recovery_validate "$RECOVERY_ROOT"
  [ "$status" -eq 0 ]
}

@test "hub_recovery_restore: plans all mapped claims by default" {
  run hub_recovery_restore "$RECOVERY_ROOT" "$TARGETS_FILE"
  [ "$status" -eq 0 ]
  [ "$(printf '%s\n' "$output" | grep -c '^RESTORE ' )" -eq 5 ]
  [[ "$output" == *"Dry-run only"* ]]
}

@test "hub_recovery_restore: rejects a target with the wrong logical claim" {
  sed -i.bak 's/data-vault-0$/other-claim/' "$TARGETS_FILE"
  run hub_recovery_restore "$RECOVERY_ROOT" "$TARGETS_FILE"
  [ "$status" -ne 0 ]
  [[ "$output" == *"Invalid or absent target for secrets/data-vault-0"* ]]
}

@test "hub_recovery_targets: renders exactly one current PV target per claim" {
  run hub_recovery_targets
  [ "$status" -eq 0 ]
  [ "$(printf '%s\n' "$output" | grep -c '^agent\|^server' )" -eq 5 ]
  [[ "$output" == *"server-0|secrets|data-vault-0|k3d-k3d-cluster-server-0|${TARGET_ROOT}/pvc-"* ]]
}

@test "hub_recovery_targets: rejects a PV assigned to the wrong node" {
  PV_JSON="${PV_JSON/k3d-k3d-cluster-agent-1/k3d-k3d-cluster-agent-2}"
  run hub_recovery_targets
  [ "$status" -ne 0 ]
  [[ "$output" == *"PV target node mismatch"* ]]
}

@test "_hub_recovery_render_cloudflared_config: k3d overrides only the frontend origin" {
  local config="${BATS_TEST_DIRNAME}/../../etc/cloudflared/config.yml"
  local table="${BATS_TEST_DIRNAME}/../../etc/cloudflared/origins.tsv"
  run _hub_recovery_render_cloudflared_config k3d "$config" "$table"
  [ "$status" -eq 0 ]
  [ "$(printf '%s\n' "$output" | wc -l | tr -d ' ')" -eq "$(wc -l < "$config" | tr -d ' ')" ]
  [[ "$output" == *"service: http://127.0.0.1:8000"* ]]
  [[ "$output" != *"frontend.3ai-talk.org"$'\n'"    service: http://127.0.0.2:18082"* ]]
}

@test "_hub_recovery_render_cloudflared_config: hostinger and unknown providers preserve config" {
  local config="${BATS_TEST_DIRNAME}/../../etc/cloudflared/config.yml"
  local table="${BATS_TEST_DIRNAME}/../../etc/cloudflared/origins.tsv"
  local expected
  expected=$(<"$config")
  run _hub_recovery_render_cloudflared_config k3s-hostinger "$config" "$table"
  [ "$status" -eq 0 ]
  [ "$output" = "$expected" ]
  run _hub_recovery_render_cloudflared_config unknown "$config" "$table"
  [ "$status" -eq 0 ]
  [ "$output" = "$expected" ]
}

@test "_hub_recovery_install_cloudflared_config: app context frontend uses k3s-hostinger" {
  _kubectl() { return 0; }
  _info() { :; }
  export -f _kubectl _info
  run _hub_recovery_install_cloudflared_config hub-context app-context
  [ "$status" -eq 0 ]
  grep -Fq 'service: http://127.0.0.2:18082' "$HOME/.cloudflared/config.yml"
}

@test "_hub_recovery_install_cloudflared_config: only hub frontend uses k3d" {
  _kubectl() {
    [[ "$*" == *"--context hub-context"*"get deployment frontend"* ]]
  }
  _info() { :; }
  export -f _kubectl _info
  run _hub_recovery_install_cloudflared_config hub-context app-context
  [ "$status" -eq 0 ]
  grep -Fq 'service: http://127.0.0.1:8000' "$HOME/.cloudflared/config.yml"
}

@test "_hub_recovery_install_cloudflared_config: missing frontend keeps k3s-hostinger with warning" {
  _kubectl() { return 1; }
  run _hub_recovery_install_cloudflared_config hub-context app-context
  [ "$status" -eq 0 ]
  [[ "$output" == *"no frontend deployment found"* ]]
  grep -Fq 'service: http://127.0.0.2:18082' "$HOME/.cloudflared/config.yml"
}

@test "_hub_recovery_install_cloudflared_config: explicit provider override wins" {
  HUB_RECOVERY_FRONTEND_PROVIDER=k3d
  _kubectl() {
    [[ "$*" == *"--context app-context"*"get deployment frontend"* ]]
  }
  _info() { :; }
  export HUB_RECOVERY_FRONTEND_PROVIDER
  export -f _kubectl _info
  run _hub_recovery_install_cloudflared_config hub-context app-context
  [ "$status" -eq 0 ]
  grep -Fq 'service: http://127.0.0.1:8000' "$HOME/.cloudflared/config.yml"
}

@test "hub_recovery_reconcile: dry run prints steps and invokes no operations" {
  local calls="${BATS_TEST_TMPDIR}/reconcile-calls"
  : > "$calls"
  _kubectl() { echo kubectl >> "$calls"; }
  security() { echo security >> "$calls"; }
  register_app_cluster() { echo register >> "$calls"; }
  docker_stub() { echo docker >> "$calls"; }
  export HUB_RECOVERY_DOCKER_BIN=docker_stub
  export -f _kubectl security register_app_cluster docker_stub
  run hub_recovery_reconcile
  [ "$status" -eq 0 ]
  for step in {1..13}; do
    [[ "$output" == *"${step}."* ]]
  done
  [[ "$output" == *"k3d serverlb upstreams"* ]]
  [[ "$output" == *"ArgoCD admin Vault mirror"* ]]
  [[ "$output" == *"Other app-cluster registrations"* ]]
  [ ! -s "$calls" ]
}

@test "_hub_recovery_ensure_identity_bootstrap: missing Application is applied" {
  local calls="${BATS_TEST_TMPDIR}/identity-bootstrap-calls"
  : >"$calls"
  _kubectl() {
    printf '%s\n' "$*" >>"$calls"
    [[ "$*" == *"get application shopping-cart-identity"* ]] && return 1
    return 0
  }
  _info() { :; }
  _warn() { :; }
  run _hub_recovery_ensure_identity_bootstrap hub-context
  [ "$status" -eq 0 ]
  run grep -F -- "apply -f ${SCRIPT_DIR}/etc/argocd/identity/shopping-cart-identity-application.yaml" "$calls"
  [ "$status" -eq 0 ]
}

@test "_hub_recovery_ensure_identity_bootstrap: existing Application is not applied" {
  local calls="${BATS_TEST_TMPDIR}/identity-bootstrap-present-calls"
  : >"$calls"
  export HUB_RECOVERY_INFRA_ROOT="${BATS_TEST_TMPDIR}/no-infra"
  _kubectl() {
    printf '%s\n' "$*" >>"$calls"
    return 0
  }
  _info() { :; }
  _warn() { :; }
  run _hub_recovery_ensure_identity_bootstrap hub-context
  [ "$status" -eq 0 ]
  run grep -F -- 'apply -f' "$calls"
  [ "$status" -ne 0 ]
}

@test "_hub_recovery_ensure_identity_bootstrap: present OIDC ExternalSecret is applied" {
  local calls="${BATS_TEST_TMPDIR}/identity-bootstrap-oidc-calls"
  local infra="${BATS_TEST_TMPDIR}/infra"
  mkdir -p "${infra}/argocd/config"
  : >"${infra}/argocd/config/argocd-secret.yaml"
  : >"$calls"
  _kubectl() {
    printf '%s\n' "$*" >>"$calls"
    return 0
  }
  _info() { :; }
  _warn() { :; }
  HUB_RECOVERY_INFRA_ROOT="$infra" run _hub_recovery_ensure_identity_bootstrap hub-context
  [ "$status" -eq 0 ]
  run grep -F -- "apply -f ${infra}/argocd/config/argocd-secret.yaml" "$calls"
  [ "$status" -eq 0 ]
}

@test "_hub_recovery_ensure_identity_bootstrap: absent OIDC ExternalSecret warns and succeeds" {
  export HUB_RECOVERY_INFRA_ROOT="${BATS_TEST_TMPDIR}/no-infra"
  _kubectl() { return 0; }
  _info() { :; }
  _warn() { printf '%s\n' "$*"; }
  run _hub_recovery_ensure_identity_bootstrap hub-context
  [ "$status" -eq 0 ]
  [[ "$output" == *"not found; ArgoCD SSO needs ExternalSecret"* ]]
}

@test "hub_recovery_reconcile: bootstraps identity before retrying its sync" {
  local calls="${BATS_TEST_TMPDIR}/identity-bootstrap-order"
  : >"$calls"
  keycloak_smoke_vault_preseed() { :; }
  _hub_recovery_ensure_identity_bootstrap() { echo bootstrap >>"$calls"; }
  _hub_recovery_retry_failed_identity_sync() { echo retry >>"$calls"; }
  _hub_recovery_ensure_serverlb_upstreams() { :; }
  _hub_recovery_reconcile_hostnet_drift() { :; }
  _hub_recovery_sync_vault_root_token() { :; }
  _hub_recovery_ensure_eso_apps_role() { :; }
  _hub_recovery_restore_signing() { :; }
  register_app_cluster() { :; }
  argocd_reconcile_app_cluster_registrations() { :; }
  _hub_recovery_seed_app_cluster_reader() { :; }
  _hub_recovery_scale_openldap() { :; }
  _hub_recovery_replay_identity_hook() { :; }
  keycloak_seed_smoke_user() { :; }
  _hub_recovery_mirror_argocd_admin() { :; }
  _hub_recovery_install_cloudflared_config() { :; }
  run hub_recovery_reconcile --confirm
  [ "$status" -eq 0 ]
  [ "$(sed -n '1p' "$calls")" = bootstrap ]
  [ "$(sed -n '2p' "$calls")" = retry ]
}

@test "_hub_recovery_retry_failed_identity_sync: Failed phase requests one cicd patch" {
  local calls="${BATS_TEST_TMPDIR}/identity-retry-calls"
  : > "$calls"
  _kubectl() {
    printf '%s\n' "$*" >> "$calls"
    case "$*" in
      *"get application shopping-cart-identity"*) printf 'Failed'; return 0 ;;
      *"patch application shopping-cart-identity"*) return 0 ;;
    esac
    return 1
  }
  _info() { :; }
  _warn() { :; }
  run _hub_recovery_retry_failed_identity_sync hub-context
  [ "$status" -eq 0 ]
  [ "$(grep -c 'patch application shopping-cart-identity' "$calls")" -eq 1 ]
  grep -q -- '-n cicd' "$calls"
}

@test "_hub_recovery_retry_failed_identity_sync: Succeeded, Running and empty phases do not patch" {
  local phase calls="${BATS_TEST_TMPDIR}/identity-no-retry-calls"
  for phase in Succeeded Running empty; do
    : > "$calls"
    _kubectl() {
      printf '%s\n' "$*" >> "$calls"
      case "$*" in
        *"get application shopping-cart-identity"*) [[ "$IDENTITY_PHASE" != empty ]] && printf '%s' "$IDENTITY_PHASE"; return 0 ;;
      esac
      return 1
    }
    _info() { :; }
    _warn() { :; }
    IDENTITY_PHASE="$phase" run _hub_recovery_retry_failed_identity_sync hub-context
    [ "$status" -eq 0 ]
    run grep -q 'patch application shopping-cart-identity' "$calls"
    [ "$status" -ne 0 ]
  done
}

@test "_hub_recovery_retry_failed_identity_sync: patch failure is non-fatal" {
  _kubectl() {
    case "$*" in
      *"get application shopping-cart-identity"*) printf 'Error'; return 0 ;;
      *"patch application shopping-cart-identity"*) return 1 ;;
    esac
    return 1
  }
  _info() { :; }
  _warn() { :; }
  run _hub_recovery_retry_failed_identity_sync hub-context
  [ "$status" -eq 0 ]
}

@test "hub_recovery_reconcile: hostnet drift runs after serverlb and failure is non-fatal" {
  local calls="${BATS_TEST_TMPDIR}/hostnet-reconcile-calls"
  local drift="${BATS_TEST_TMPDIR}/hostnet-drift"
  : >"$calls"
  cat >"$drift" <<'STUB'
#!/usr/bin/env bash
printf 'drift %s\n' "$*" >>"$HOSTNET_CALLS"
exit 1
STUB
  chmod +x "$drift"
  export HOSTNET_DRIFT_BIN="$drift" HOSTNET_CALLS="$calls"
  _hub_recovery_ensure_identity_bootstrap() { :; }
  _hub_recovery_ensure_serverlb_upstreams() { echo serverlb >>"$calls"; }
  _hub_recovery_sync_vault_root_token() { :; }
  _hub_recovery_ensure_eso_apps_role() { :; }
  _hub_recovery_restore_signing() { :; }
  register_app_cluster() { :; }
  argocd_reconcile_app_cluster_registrations() { :; }
  _hub_recovery_seed_app_cluster_reader() { :; }
  _hub_recovery_scale_openldap() { :; }
  _hub_recovery_replay_identity_hook() { :; }
  keycloak_seed_smoke_user() { :; }
  _hub_recovery_mirror_argocd_admin() { :; }
  _hub_recovery_install_cloudflared_config() { echo continued >>"$calls"; }
  _warn() { echo warn >>"$calls"; }
  run hub_recovery_reconcile --confirm
  [ "$status" -eq 0 ]
  [ "$(sed -n '1p' "$calls")" = serverlb ]
  grep -q '^drift --context k3d-k3d-cluster --fix$' "$calls"
  grep -q '^continued$' "$calls"
}

@test "hub_recovery_reconcile: confirm invokes app-cluster registration reconcile" {
  local calls="${BATS_TEST_TMPDIR}/reconcile-confirm-calls"
  : >"$calls"
  _hub_recovery_ensure_serverlb_upstreams() { :; }
  _hub_recovery_sync_vault_root_token() { :; }
  _hub_recovery_ensure_eso_apps_role() { :; }
  _hub_recovery_restore_signing() { :; }
  register_app_cluster() { :; }
  argocd_reconcile_app_cluster_registrations() { echo reconcile >>"$calls"; }
  _hub_recovery_seed_app_cluster_reader() { :; }
  _hub_recovery_scale_openldap() { :; }
  _hub_recovery_replay_identity_hook() { :; }
  keycloak_seed_smoke_user() { :; }
  _hub_recovery_mirror_argocd_admin() { :; }
  _hub_recovery_install_cloudflared_config() { :; }
  export -f _hub_recovery_ensure_serverlb_upstreams _hub_recovery_sync_vault_root_token
  export -f _hub_recovery_ensure_eso_apps_role _hub_recovery_restore_signing register_app_cluster argocd_reconcile_app_cluster_registrations
  export -f _hub_recovery_seed_app_cluster_reader _hub_recovery_scale_openldap _hub_recovery_replay_identity_hook
  export -f keycloak_seed_smoke_user _hub_recovery_mirror_argocd_admin _hub_recovery_install_cloudflared_config
  run hub_recovery_reconcile --confirm
  [ "$status" -eq 0 ]
  [ "$(<"$calls")" = reconcile ]
}

@test "hub_recovery_reconcile: restores signing after ESO policy with a pinned context" {
  local calls="${BATS_TEST_TMPDIR}/signing-calls"
  : >"$calls"
  _hub_recovery_ensure_serverlb_upstreams() { :; }
  _hub_recovery_sync_vault_root_token() { :; }
  _hub_recovery_ensure_eso_apps_role() { echo eso >>"$calls"; }
  _hub_recovery_restore_signing() { printf 'signing %s\n' "$1" >>"$calls"; }
  register_app_cluster() { :; }
  argocd_reconcile_app_cluster_registrations() { :; }
  _hub_recovery_seed_app_cluster_reader() { :; }
  _hub_recovery_scale_openldap() { :; }
  _hub_recovery_replay_identity_hook() { :; }
  keycloak_seed_smoke_user() { :; }
  _hub_recovery_mirror_argocd_admin() { :; }
  _hub_recovery_install_cloudflared_config() { :; }
  export -f _hub_recovery_ensure_serverlb_upstreams _hub_recovery_sync_vault_root_token
  export -f _hub_recovery_ensure_eso_apps_role _hub_recovery_restore_signing register_app_cluster
  export -f argocd_reconcile_app_cluster_registrations _hub_recovery_seed_app_cluster_reader
  export -f _hub_recovery_scale_openldap _hub_recovery_replay_identity_hook
  export -f keycloak_seed_smoke_user _hub_recovery_mirror_argocd_admin _hub_recovery_install_cloudflared_config
  run hub_recovery_reconcile --confirm
  [ "$status" -eq 0 ]
  [ "$(<"$calls")" = $'eso\nsigning k3d-k3d-cluster' ]
}

@test "hub_recovery_reconcile: signing restore failure warns and continues" {
  local calls="${BATS_TEST_TMPDIR}/after-signing"
  : >"$calls"
  _hub_recovery_ensure_serverlb_upstreams() { :; }
  _hub_recovery_sync_vault_root_token() { :; }
  _hub_recovery_ensure_eso_apps_role() { :; }
  _kubectl() { printf 'apiVersion: v1\n'; }
  signing_restore() { return 1; }
  register_app_cluster() { :; }
  argocd_reconcile_app_cluster_registrations() { :; }
  _hub_recovery_seed_app_cluster_reader() { :; }
  _hub_recovery_scale_openldap() { :; }
  _hub_recovery_replay_identity_hook() { :; }
  keycloak_seed_smoke_user() { :; }
  _hub_recovery_mirror_argocd_admin() { :; }
  _hub_recovery_install_cloudflared_config() { echo continued >"$calls"; }
  _warn() { echo "$*"; }
  export -f _hub_recovery_ensure_serverlb_upstreams _hub_recovery_sync_vault_root_token
  export -f _hub_recovery_ensure_eso_apps_role _kubectl signing_restore register_app_cluster
  export -f argocd_reconcile_app_cluster_registrations _hub_recovery_seed_app_cluster_reader
  export -f _hub_recovery_scale_openldap _hub_recovery_replay_identity_hook
  export -f keycloak_seed_smoke_user _hub_recovery_mirror_argocd_admin _hub_recovery_install_cloudflared_config _warn
  run hub_recovery_reconcile --confirm
  [ "$status" -eq 0 ]
  [ "$(<"$calls")" = continued ]
  [[ "$output" == *"cosign signing restore failed"* ]]
}

@test "_hub_recovery_restore_signing: pins the hub context and removes the temp kubeconfig" {
  local seen="${BATS_TEST_TMPDIR}/seen" tmp="${BATS_TEST_TMPDIR}/t"
  mkdir -p "$tmp"
  _kubectl() { printf 'apiVersion: v1\ncurrent-context: %s\n' "$3"; }
  signing_restore() { cat "$KUBECONFIG" >"$seen"; }
  _warn() { echo "WARN $*"; }
  TMPDIR="$tmp" run _hub_recovery_restore_signing k3d-k3d-cluster
  [ "$status" -eq 0 ]
  grep -q 'current-context: k3d-k3d-cluster' "$seen"
  [ -z "$(ls -A "$tmp")" ]
}

@test "_hub_recovery_restore_signing: a signing_restore that exits (via _err) warns and continues" {
  local tmp="${BATS_TEST_TMPDIR}/t" after="${BATS_TEST_TMPDIR}/after"
  mkdir -p "$tmp"
  [[ "$tmp" == "${BATS_TEST_TMPDIR}"/* ]]
  _kubectl() { printf 'apiVersion: v1\ncurrent-context: %s\n' "$3"; }
  signing_restore() { echo "ERROR: [signing] no Vault key and no Keychain backup" >&2; exit 1; }
  _warn() { echo "WARN $*"; }
  run bash -c 'source /dev/stdin <<<"$1"; TMPDIR="$2" _hub_recovery_restore_signing k3d-k3d-cluster; echo continued >"$3"' _ \
    "$(declare -f _kubectl signing_restore _warn _hub_recovery_restore_signing)" "$tmp" "$after"
  [ "$status" -eq 0 ]
  [ "$(cat "$after")" = continued ]
  [[ "$output" == *"cosign signing restore failed; continuing recovery"* ]]
  [ -z "$(ls -A "$tmp")" ]
}

@test "_hub_recovery_restore_signing: a pin failure warns, skips the restore and leaves no temp file" {
  local tmp="${BATS_TEST_TMPDIR}/t" called="${BATS_TEST_TMPDIR}/called"
  mkdir -p "$tmp"
  _kubectl() { return 1; }
  signing_restore() { echo called >"$called"; }
  _warn() { echo "WARN $*"; }
  TMPDIR="$tmp" run _hub_recovery_restore_signing k3d-k3d-cluster
  [ "$status" -eq 0 ]
  [[ "$output" == *"could not pin kubeconfig"* ]]
  [[ "$output" != *"unexpected EOF"* ]]
  [ ! -e "$called" ]
  [ -z "$(ls -A "$tmp")" ]
}

# _kubectl contract (scripts/lib/foundation/scripts/lib/system.sh _kubectl -> _run_command): a failing
# kubectl exits the process unless --no-exit is passed, even when the call is an if condition.
_missing_app_context_kubectl() {
  _kubectl() {
    local no_exit=0 a
    for a in "$@"; do [[ "$a" == --no-exit ]] && no_exit=1; done
    if [[ " $* " == *" --context ubuntu-hostinger "* ]]; then
      (( no_exit )) && return 1
      exit 1
    fi
    [[ " $* " == *" get deployment frontend "* ]] && return 0
    return 1
  }
}

@test "_hub_recovery_seed_app_cluster_reader: a missing app context skips the seed instead of exiting" {
  _missing_app_context_kubectl
  _warn() { echo "WARN $*"; }
  run bash -c 'source /dev/stdin <<<"$1"; _hub_recovery_seed_app_cluster_reader k3d-k3d-cluster ubuntu-hostinger; echo "rc=$?"' _ \
    "$(declare -f _kubectl _warn _hub_recovery_seed_app_cluster_reader)"
  [ "$status" -eq 0 ]
  [[ "$output" == *"app context 'ubuntu-hostinger' unavailable; skipping CVE reader seed"* ]]
  [[ "$output" == *"rc=0"* ]]
}

@test "_hub_recovery_seed_app_cluster_reader: a reachable app context goes on to read the reader Secret" {
  local calls="${BATS_TEST_TMPDIR}/calls"
  _kubectl() { printf '%s\n' "$*" >>"$calls"; return 0; }
  _warn() { echo "WARN $*"; }
  run _hub_recovery_seed_app_cluster_reader k3d-k3d-cluster ubuntu-hostinger
  grep -q 'get secret hub-cve-inventory-reader-token' "$calls"
  [[ "$output" != *"unavailable; skipping CVE reader seed"* ]]
}

@test "CVE reader seed uses ArgoCD server for loopback and preserves public positive control" {
  local payload_log="$BATS_TEST_TMPDIR/seed-payload" app_server='https://127.0.0.1:6443' argo_server='https://host.k3d.internal:6443' argo_present=1
  local argo_encoded
  argo_encoded="$(printf '%s' "$argo_server" | base64 | tr -d '\n')"
  _kubectl() {
    case "$*" in
      *'get namespace platform'*) return 0 ;;
      *'config view'*) printf '%s' "$app_server" ;;
      *'get secret cluster-ubuntu-hostinger'*)
        [ "$argo_present" -eq 1 ] || return 1
        printf '%s' "$argo_encoded"
        ;;
      *'get secret hub-cve-inventory-reader-token'*)
        case "$*" in *'.data.token'*) printf '%s' dG9rZW4= ;; *'.data.ca'*) printf '%s' Y2E= ;; esac
        ;;
      *'get secret vault-root'*) printf '%s' cm9vdA== ;;
      *'exec -i vault-0'*) cat > "$payload_log" ;;
      *) return 1 ;;
    esac
  }
  _warn() { printf 'WARN %s\n' "$*" >&2; }
  _err() { printf 'ERROR %s\n' "$*" >&2; return 1; }
  : > "$payload_log"
  run _hub_recovery_seed_app_cluster_reader k3d-k3d-cluster ubuntu-hostinger
  [ "$status" -eq 0 ]
  [ "$(tail -n +2 "$payload_log" | jq -r .server)" = "$argo_server" ]
  argo_present=0
  : > "$payload_log"
  run _hub_recovery_seed_app_cluster_reader k3d-k3d-cluster ubuntu-hostinger
  [ "$status" -eq 0 ]
  [[ "$output" == *'ArgoCD cluster secret unavailable'* ]] || false
  [ ! -s "$payload_log" ]
  app_server=https://203.0.113.10:6443
  argo_present=1
  : > "$payload_log"
  run _hub_recovery_seed_app_cluster_reader k3d-k3d-cluster ubuntu-hostinger
  [ "$status" -eq 0 ]
  [ "$(tail -n +2 "$payload_log" | jq -r .server)" = "$app_server" ]
}

@test "_hub_recovery_frontend_origin_provider: a missing app context falls through to the hub frontend" {
  _missing_app_context_kubectl
  _warn() { echo "WARN $*"; }
  unset HUB_RECOVERY_FRONTEND_PROVIDER
  run bash -c 'source /dev/stdin <<<"$1"; _hub_recovery_frontend_origin_provider k3d-k3d-cluster ubuntu-hostinger' _ \
    "$(declare -f _kubectl _warn _hub_recovery_frontend_origin_provider)"
  [ "$status" -eq 0 ]
  [ "$output" = k3d ]
}

@test "hub_recovery_reconcile: the dry list names the cosign step" {
  run hub_recovery_reconcile
  [ "$status" -eq 0 ]
  [[ "$output" == *"6. Cosign signing key"* ]]
}

@test "hub_recovery never generates or rotates a signing key" {
  run grep -nE 'signing_(init|rotate_key)' "${BATS_TEST_DIRNAME}/../../plugins/hub_recovery.sh"
  [ "$status" -ne 0 ]
}

@test "_hub_recovery_render_serverlb_values: servers on 6443, servers then agents on 80/443" {
  local input expected
  input=$'agent k3d-c-agent-1\nloadbalancer k3d-c-serverlb\nserver k3d-c-server-0\nagent k3d-c-agent-0'
  expected=$(cat <<'YAML'
ports:
  6443.tcp:
  - k3d-c-server-0
  80.tcp:
  - k3d-c-server-0
  - k3d-c-agent-0
  - k3d-c-agent-1
  443.tcp:
  - k3d-c-server-0
  - k3d-c-agent-0
  - k3d-c-agent-1
settings:
  workerConnections: 1024
YAML
)
  run _hub_recovery_render_serverlb_values <<< "$input"
  [ "$status" -eq 0 ]
  [ "$output" = "$expected" ]
}

@test "_hub_recovery_render_serverlb_values: fails with no server container" {
  run _hub_recovery_render_serverlb_values <<< $'agent k3d-c-agent-0\nagent k3d-c-agent-1'
  [ "$status" -ne 0 ]
}

@test "_hub_recovery_serverlb_upstream_pairs: empty inline lists yield no pairs" {
  run _hub_recovery_serverlb_upstream_pairs <<'YAML'
ports:
  6443.tcp: []
  80.tcp: []
  443.tcp: []
YAML
  [ "$status" -eq 0 ]
  [ -z "$output" ]
}

@test "_hub_recovery_ensure_serverlb_upstreams: matching upstreams do not restart the LB" {
  SERVERLB_CALLS="${BATS_TEST_TMPDIR}/serverlb-calls"
  : > "$SERVERLB_CALLS"
  docker_stub() {
    case "$1" in
      ps) printf '%s\n' 'agent k3d-c-agent-1' 'server k3d-c-server-0' 'agent k3d-c-agent-0' ;;
      exec) cat <<'YAML'
ports:
  6443.tcp:
  - k3d-c-server-0
  80.tcp:
  - k3d-c-agent-1
  - k3d-c-server-0
  - k3d-c-agent-0
  443.tcp:
  - k3d-c-agent-0
  - k3d-c-agent-1
  - k3d-c-server-0
settings:
  workerConnections: 1024
YAML
        ;;
      cp|restart) printf '%s\n' "$1" >> "$SERVERLB_CALLS" ;;
    esac
  }
  export HUB_RECOVERY_DOCKER_BIN=docker_stub SERVERLB_CALLS
  export -f docker_stub
  run _hub_recovery_ensure_serverlb_upstreams k3d-k3d-cluster c
  [ "$status" -eq 0 ]
  [ ! -s "$SERVERLB_CALLS" ]
}

@test "_hub_recovery_ensure_serverlb_upstreams: empty upstreams rewrite values and restart only the LB" {
  SERVERLB_CALLS="${BATS_TEST_TMPDIR}/serverlb-calls"
  SERVERLB_VALUES="${BATS_TEST_TMPDIR}/serverlb-values.yaml"
  : > "$SERVERLB_CALLS"
  docker_stub() {
    case "$1" in
      ps) printf '%s\n' 'agent k3d-c-agent-1' 'server k3d-c-server-0' 'agent k3d-c-agent-0' ;;
      exec) cat <<'YAML'
ports:
  6443.tcp: []
  80.tcp: []
  443.tcp: []
YAML
        ;;
      cp) cp "$2" "$SERVERLB_VALUES"; printf 'cp %s\n' "$3" >> "$SERVERLB_CALLS" ;;
      restart) printf '%s\n' "$2" >> "$SERVERLB_CALLS" ;;
    esac
  }
  _kubectl() { return 0; }
  export HUB_RECOVERY_DOCKER_BIN=docker_stub SERVERLB_CALLS SERVERLB_VALUES
  export -f docker_stub _kubectl
  run _hub_recovery_ensure_serverlb_upstreams k3d-k3d-cluster c
  [ "$status" -eq 0 ]
  grep -qx 'cp k3d-c-serverlb:/etc/confd/values.yaml' "$SERVERLB_CALLS"
  grep -A1 '^  6443.tcp:$' "$SERVERLB_VALUES" | grep -qx '  - k3d-c-server-0'
  [ "$(tail -n 1 "$SERVERLB_CALLS")" = "k3d-c-serverlb" ]
  [ "$(wc -l < "$SERVERLB_CALLS" | tr -d ' ')" -eq 2 ]
}

@test "_hub_recovery_ensure_serverlb_upstreams: fails when the host API never becomes ready" {
  SERVERLB_CALLS="${BATS_TEST_TMPDIR}/serverlb-calls"
  : > "$SERVERLB_CALLS"
  docker_stub() {
    case "$1" in
      ps) printf '%s\n' 'server k3d-c-server-0' ;;
      exec) cat <<'YAML'
ports:
  6443.tcp: []
  80.tcp: []
  443.tcp: []
YAML
        ;;
      cp) : ;;
      restart) printf '%s\n' "$2" >> "$SERVERLB_CALLS" ;;
    esac
  }
  _kubectl() { return 1; }
  export HUB_RECOVERY_DOCKER_BIN=docker_stub HUB_RECOVERY_SERVERLB_WAIT_SECONDS=0 SERVERLB_CALLS
  export -f docker_stub _kubectl
  run _hub_recovery_ensure_serverlb_upstreams k3d-k3d-cluster c
  [ "$status" -ne 0 ]
}

@test "_hub_recovery_ensure_serverlb_upstreams: unreadable LB values fail without restart" {
  SERVERLB_CALLS="${BATS_TEST_TMPDIR}/serverlb-calls"
  : > "$SERVERLB_CALLS"
  docker_stub() {
    case "$1" in
      ps) printf '%s\n' 'server k3d-c-server-0' ;;
      exec) return 1 ;;
      restart) printf '%s\n' "$2" >> "$SERVERLB_CALLS" ;;
    esac
  }
  export HUB_RECOVERY_DOCKER_BIN=docker_stub SERVERLB_CALLS
  export -f docker_stub
  run _hub_recovery_ensure_serverlb_upstreams k3d-k3d-cluster c
  [ "$status" -ne 0 ]
  [ ! -s "$SERVERLB_CALLS" ]
}

function _stub_argocd_admin_mirror_dependencies() {
  MIRROR_CALLS="${BATS_TEST_TMPDIR}/argocd-admin-mirror-calls"
  MIRROR_ROOT_TOKEN_B64="cm9vdC10b2tlbg=="
  MIRROR_PASSWORD="stub-argocd-password"
  MIRROR_PASSWORD_B64="c3R1Yi1hcmdvY2QtcGFzc3dvcmQ="
  MIRROR_VAULT_PASSWORD="vault-argocd-password"
  MIRROR_KV_GET_STATUS=1
  MIRROR_CURL_CODE=200
  : > "$MIRROR_CALLS"
  export MIRROR_CALLS MIRROR_ROOT_TOKEN_B64 MIRROR_PASSWORD MIRROR_PASSWORD_B64 MIRROR_VAULT_PASSWORD MIRROR_KV_GET_STATUS MIRROR_CURL_CODE
  _kubectl() {
    case "$*" in
      *"get secret vault-root"*) printf '%s' "$MIRROR_ROOT_TOKEN_B64" ;;
      *"get secret argocd-initial-admin-secret"*)
        local secret_attempt
        secret_attempt=$(grep -c '^get secret argocd-initial-admin-secret' "$MIRROR_CALLS" || true)
        printf 'get secret argocd-initial-admin-secret\n' >> "$MIRROR_CALLS"
        if [[ "${MIRROR_EMPTY_ATTEMPTS:-0}" -ge $((secret_attempt + 1)) ]]; then
          return 0
        fi
        printf '%s' "$MIRROR_PASSWORD_B64"
        ;;
      *"vault kv get"*) cat >/dev/null; printf '%s' "$MIRROR_VAULT_PASSWORD"; printf 'kv get\n' >> "$MIRROR_CALLS"; return "$MIRROR_KV_GET_STATUS" ;;
      *"vault kv put"*)
        local stdin
        stdin=$(cat)
        printf '%s\n' "$stdin" | tail -n 1 | jq -e 'select(.username == "admin")' >/dev/null
        printf 'kv put argocd/admin username\n' >> "$MIRROR_CALLS"
        ;;
    esac
  }
  curl() {
    local curl_count
    curl_count=$(grep -c '^curl$' "$MIRROR_CALLS" || true)
    printf 'curl\n' >> "$MIRROR_CALLS"
    if [[ "$curl_count" -eq 0 ]]; then
      printf '%s' "${MIRROR_VAULT_CURL_CODE:-$MIRROR_CURL_CODE}"
    else
      printf '%s' "$MIRROR_CURL_CODE"
    fi
  }
  _no_trace() { "$@"; }
  _info() { printf 'info %s\n' "$*" >> "$MIRROR_CALLS"; }
  _warn() { printf 'warn %s\n' "$*" >> "$MIRROR_CALLS"; }
  _err() { printf 'err\n' >> "$MIRROR_CALLS"; }
}

@test "make argocd-admin-resync: invokes only the public mirror action" {
  local manager_stub="${BATS_TEST_TMPDIR}/k3dm-manager-stub"
  local calls="${BATS_TEST_TMPDIR}/manager-calls"
  cat > "$manager_stub" <<'SH'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "$MANAGER_CALLS"
SH
  chmod +x "$manager_stub"
  export MANAGER_CALLS="$calls"
  run make --no-print-directory -f "${BATS_TEST_DIRNAME}/../../../Makefile" \
    K3DM_MANAGER_BIN="$manager_stub" argocd-admin-resync
  [ "$status" -eq 0 ]
  [ "$(cat "$calls")" = "hub_recovery_argocd_admin_resync" ]
}

@test "_hub_recovery_mirror_argocd_admin: keeps an ArgoCD-accepted Vault password" {
  _stub_argocd_admin_mirror_dependencies
  MIRROR_KV_GET_STATUS=0
  export MIRROR_KV_GET_STATUS
  run _hub_recovery_mirror_argocd_admin hub-context
  [ "$status" -eq 0 ]
  grep -Fq curl "$MIRROR_CALLS"
  run grep -Fq 'kv put' "$MIRROR_CALLS"
  [ "$status" -ne 0 ]
  run grep -Fq "$MIRROR_PASSWORD" "$MIRROR_CALLS"
  [ "$status" -ne 0 ]
}

@test "_hub_recovery_mirror_argocd_admin: replaces rejected Vault password with accepted initial secret" {
  _stub_argocd_admin_mirror_dependencies
  MIRROR_KV_GET_STATUS=0
  MIRROR_VAULT_CURL_CODE=401
  export MIRROR_KV_GET_STATUS MIRROR_VAULT_CURL_CODE
  run _hub_recovery_mirror_argocd_admin hub-context
  [ "$status" -eq 0 ]
  grep -Fq 'kv put' "$MIRROR_CALLS"
  grep -Fq 'replacing it from argocd-initial-admin-secret' "$MIRROR_CALLS"
}

@test "_hub_recovery_mirror_argocd_admin: removes its password temp files" {
  _stub_argocd_admin_mirror_dependencies
  MIRROR_KV_GET_STATUS=0
  MIRROR_VAULT_CURL_CODE=401
  export MIRROR_KV_GET_STATUS MIRROR_VAULT_CURL_CODE
  mirror_tmp="$(mktemp -d)"
  TMPDIR="$mirror_tmp" run _hub_recovery_mirror_argocd_admin hub-context
  [ "$status" -eq 0 ]
  leftover="$(find "$mirror_tmp" -type f | wc -l | tr -d ' ')"
  rm -rf "$mirror_tmp"
  [ "$leftover" -eq 0 ]
}

@test "_hub_recovery_mirror_argocd_admin: keeps rejected Vault password when ArgoCD is unreachable" {
  _stub_argocd_admin_mirror_dependencies
  MIRROR_KV_GET_STATUS=0
  MIRROR_VAULT_CURL_CODE=503
  export MIRROR_KV_GET_STATUS MIRROR_VAULT_CURL_CODE
  run _hub_recovery_mirror_argocd_admin hub-context
  [ "$status" -eq 0 ]
  run grep -Fq 'kv put' "$MIRROR_CALLS"
  [ "$status" -ne 0 ]
  grep -Fq 'keeping Vault value' "$MIRROR_CALLS"
}

@test "_hub_recovery_mirror_argocd_admin: does not expose passwords in mirror logs" {
  _stub_argocd_admin_mirror_dependencies
  MIRROR_KV_GET_STATUS=0
  MIRROR_VAULT_CURL_CODE=401
  export MIRROR_KV_GET_STATUS MIRROR_VAULT_CURL_CODE
  run _hub_recovery_mirror_argocd_admin hub-context
  [ "$status" -eq 0 ]
  [[ "$output" != *"$MIRROR_PASSWORD"* ]]
  [[ "$output" != *"$MIRROR_VAULT_PASSWORD"* ]]
  [[ "$(cat "$MIRROR_CALLS")" != *"$MIRROR_PASSWORD"* ]]
  [[ "$(cat "$MIRROR_CALLS")" != *"$MIRROR_VAULT_PASSWORD"* ]]
}

@test "_hub_recovery_mirror_argocd_admin: stores an ArgoCD-verified initial password" {
  _stub_argocd_admin_mirror_dependencies
  run _hub_recovery_mirror_argocd_admin hub-context
  [ "$status" -eq 0 ]
  grep -Fq 'kv put' "$MIRROR_CALLS"
  grep -Fq argocd/admin "$MIRROR_CALLS"
  grep -Fq username "$MIRROR_CALLS"
  run grep -Fq "$MIRROR_PASSWORD" "$MIRROR_CALLS"
  [ "$status" -ne 0 ]
}

@test "_hub_recovery_mirror_argocd_admin: does not store a rejected initial password" {
  _stub_argocd_admin_mirror_dependencies
  MIRROR_CURL_CODE=401
  run _hub_recovery_mirror_argocd_admin hub-context
  [ "$status" -eq 0 ]
  grep -Fq curl "$MIRROR_CALLS"
  run grep -Fq 'kv put' "$MIRROR_CALLS"
  [ "$status" -ne 0 ]
  run grep -Fq "$MIRROR_PASSWORD" "$MIRROR_CALLS"
  [ "$status" -ne 0 ]
}

@test "_hub_recovery_mirror_argocd_admin: skips an absent initial secret" {
  _stub_argocd_admin_mirror_dependencies
  MIRROR_PASSWORD_B64=""
  HUB_RECOVERY_MIRROR_RETRY_DELAY=0
  export HUB_RECOVERY_MIRROR_RETRY_DELAY
  run _hub_recovery_mirror_argocd_admin hub-context
  [ "$status" -eq 0 ]
  run grep -Fq curl "$MIRROR_CALLS"
  [ "$status" -ne 0 ]
  run grep -Fq 'kv put' "$MIRROR_CALLS"
  [ "$status" -ne 0 ]
  run grep -Fq "$MIRROR_PASSWORD" "$MIRROR_CALLS"
  [ "$status" -ne 0 ]
}

@test "_hub_recovery_mirror_argocd_admin: retries until the initial secret appears" {
  _stub_argocd_admin_mirror_dependencies
  MIRROR_EMPTY_ATTEMPTS=2
  HUB_RECOVERY_MIRROR_RETRY_DELAY=0
  export MIRROR_EMPTY_ATTEMPTS HUB_RECOVERY_MIRROR_RETRY_DELAY
  run _hub_recovery_mirror_argocd_admin hub-context
  [ "$status" -eq 0 ]
  grep -Fq 'kv put' "$MIRROR_CALLS"
  [ "$(grep -c '^get secret argocd-initial-admin-secret' "$MIRROR_CALLS")" -eq 3 ]
  run grep -Fq "$MIRROR_PASSWORD" "$MIRROR_CALLS"
  [ "$status" -ne 0 ]
}

@test "_hub_recovery_mirror_argocd_admin: exhausted secret retry stays non-fatal" {
  _stub_argocd_admin_mirror_dependencies
  MIRROR_EMPTY_ATTEMPTS=10
  HUB_RECOVERY_MIRROR_RETRY_DELAY=0
  export MIRROR_EMPTY_ATTEMPTS HUB_RECOVERY_MIRROR_RETRY_DELAY
  run _hub_recovery_mirror_argocd_admin hub-context
  [ "$status" -eq 0 ]
  run grep -Fq curl "$MIRROR_CALLS"
  [ "$status" -ne 0 ]
  run grep -Fq 'kv put' "$MIRROR_CALLS"
  [ "$status" -ne 0 ]
  [ "$(grep -c '^get secret argocd-initial-admin-secret' "$MIRROR_CALLS")" -eq 10 ]
  [ "$(grep -c '^warn ' "$MIRROR_CALLS")" -eq 1 ]
  run grep -Fq "$MIRROR_PASSWORD" "$MIRROR_CALLS"
  [ "$status" -ne 0 ]
}

@test "_hub_recovery_mirror_argocd_admin: fails when the Vault root token is absent" {
  _stub_argocd_admin_mirror_dependencies
  MIRROR_ROOT_TOKEN_B64=""
  run _hub_recovery_mirror_argocd_admin hub-context
  [ "$status" -eq 1 ]
  run grep -Fq curl "$MIRROR_CALLS"
  [ "$status" -ne 0 ]
  run grep -Fq 'kv put' "$MIRROR_CALLS"
  [ "$status" -ne 0 ]
  run grep -Fq "$MIRROR_PASSWORD" "$MIRROR_CALLS"
  [ "$status" -ne 0 ]
}

@test "hub_recovery_reconcile: hub self-registration uses its own cluster name, not ubuntu-k3s" {
  local seen="${BATS_TEST_TMPDIR}/hub-reg-name"
  : >"$seen"
  _hub_recovery_ensure_serverlb_upstreams() { :; }
  _hub_recovery_sync_vault_root_token() { :; }
  _hub_recovery_ensure_eso_apps_role() { :; }
  _hub_recovery_restore_signing() { :; }
  register_app_cluster() { printf '%s\n' "${ARGOCD_APP_CLUSTER_NAME}" >>"$seen"; }
  argocd_reconcile_app_cluster_registrations() { :; }
  _hub_recovery_seed_app_cluster_reader() { :; }
  _hub_recovery_scale_openldap() { :; }
  _hub_recovery_replay_identity_hook() { :; }
  keycloak_seed_smoke_user() { :; }
  _hub_recovery_mirror_argocd_admin() { :; }
  _hub_recovery_install_cloudflared_config() { :; }
  export -f _hub_recovery_ensure_serverlb_upstreams _hub_recovery_sync_vault_root_token
  export -f _hub_recovery_ensure_eso_apps_role _hub_recovery_restore_signing register_app_cluster argocd_reconcile_app_cluster_registrations
  export -f _hub_recovery_seed_app_cluster_reader _hub_recovery_scale_openldap _hub_recovery_replay_identity_hook
  export -f keycloak_seed_smoke_user _hub_recovery_mirror_argocd_admin _hub_recovery_install_cloudflared_config
  run hub_recovery_reconcile --confirm
  [ "$status" -eq 0 ]
  [ "$(<"$seen")" = k3d-cluster ]
  run grep -Fqx ubuntu-k3s "$seen"
  [ "$status" -ne 0 ]
}
