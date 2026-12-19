#!/usr/bin/env bats

setup() {
  bats_require_minimum_version 1.5.0
  source "${BATS_TEST_DIRNAME}/../test_helpers.bash"
  init_test_env
  source "${SCRIPT_DIR}/lib/foundation/scripts/lib/system.sh"
  eval "$(declare -f _run_command | sed '1s/_run_command/_real_run_command/')"
  eval "$(declare -f _helm | sed '1s/_helm/_real_helm/')"
  stub_run_command
  source "${BATS_TEST_DIRNAME}/../../plugins/argocd.sh"
  eval "$(declare -f _argocd_ensure_servicemonitors | sed '1s/_argocd_ensure_servicemonitors/_real_argocd_ensure_servicemonitors/')"
  export K3DM_STATE_DIR="$BATS_TEST_TMPDIR/state"
  export CALLS="$BATS_TEST_TMPDIR/calls"
  : >"$CALLS"
  export APP_COUNT_FILE="$BATS_TEST_TMPDIR/app-count"
  printf '0\n' >"$APP_COUNT_FILE"
  export SLEEP_LOG="$BATS_TEST_TMPDIR/sleeps"
  : >"$SLEEP_LOG"
  _stub_helm_list() {
    printf '[{"app_version":"v3.5.5","chart":"%s","name":"argocd","namespace":"cicd","revision":"7","status":"deployed","updated":"fixture"}]' "${STUB_CHART-argo-cd-10.10.4}"
  }
  _kubectl() {
    printf 'kubectl %s\n' "$*" >>"$CALLS"
    case "$*" in
      *config\ current-context*) printf '%s\n' "${STUB_CONTEXT:-k3d-k3d-cluster}" ;;
      *get\ --raw=/readyz*) return 0 ;;
      *get\ deployment\ argocd-server*) printf '%s' "${RUNNING_IMAGE-quay.io/argoproj/argocd:v3.5.5}" ;;
      *get\ deployment/argocd-server*)
        if [[ "${OLD_WORKLOAD:-}" == argocd-server ]]; then printf 'quay.io/argoproj/argocd:v3.5.5'; else printf '%s' "${VERIFY_SERVER_IMAGE-${VERIFY_IMAGE-quay.io/argoproj/argocd:v3.5.13}}"; fi ;;
      *get\ deployment/argocd-repo-server*)
        if [[ "${OLD_WORKLOAD:-}" == argocd-repo-server ]]; then printf 'quay.io/argoproj/argocd:v3.5.5'; else printf '%s' "${VERIFY_REPO_IMAGE-${VERIFY_IMAGE-quay.io/argoproj/argocd:v3.5.13}}"; fi ;;
      *get\ deployment/argocd-applicationset-controller*)
        if [[ "${OLD_WORKLOAD:-}" == argocd-applicationset-controller ]]; then printf 'quay.io/argoproj/argocd:v3.5.5'; else printf '%s' "${VERIFY_APPSET_IMAGE-${VERIFY_IMAGE-quay.io/argoproj/argocd:v3.5.13}}"; fi ;;
      *get\ deployment/argocd-notifications-controller*)
        if [[ "${OLD_WORKLOAD:-}" == argocd-notifications-controller ]]; then printf 'quay.io/argoproj/argocd:v3.5.5'; else printf '%s' "${VERIFY_NOTIFICATIONS_IMAGE-${VERIFY_IMAGE-quay.io/argoproj/argocd:v3.5.13}}"; fi ;;
      *get\ statefulset/argocd-application-controller*)
        if [[ "${OLD_WORKLOAD:-}" == argocd-application-controller ]]; then printf 'quay.io/argoproj/argocd:v3.5.5'; else printf '%s' "${VERIFY_CONTROLLER_IMAGE-${VERIFY_IMAGE-quay.io/argoproj/argocd:v3.5.13}}"; fi ;;
      *get\ deployment\ argocd-dex-server*) [[ "${DEX_EXISTS:-0}" == 1 ]] && printf 'deployment/argocd-dex-server'; return 0 ;;
      *rollout\ status\ deployment/argocd-dex-server*) [[ "${DEX_EXISTS:-0}" == 1 && "${DEX_NOT_READY:-0}" != 1 ]] ;;
      *get\ applications.argoproj.io*)
        printf 'app-get\n' >>"$CALLS"
        local app_count
        IFS= read -r app_count <"$APP_COUNT_FILE"
        app_count=$((app_count + 1))
        printf '%s\n' "$app_count" >"$APP_COUNT_FILE"
        if [[ -n "${RECOVER_AFTER_READ:-}" && "$app_count" -gt 1 && "$app_count" -lt "$RECOVER_AFTER_READ" ]]; then
          printf '{"items":[{"metadata":{"name":"demo"},"status":{"sync":{"status":"OutOfSync"},"health":{"status":"Degraded"}}}]}'
        elif [[ -n "${RECOVER_AFTER_READ:-}" && "$app_count" -ge "$RECOVER_AFTER_READ" ]]; then
          printf '{"items":[{"metadata":{"name":"demo"},"status":{"sync":{"status":"Synced"},"health":{"status":"Healthy"}}}]}'
        elif [[ "${DROP_APPS:-0}" == 1 && "$app_count" -gt 1 ]]; then
          printf '{"items":[]}'
        elif [[ "${DEGRADE_APPS:-0}" == 1 && "$app_count" -gt 1 ]]; then
          printf '{"items":[{"metadata":{"name":"demo"},"status":{"sync":{"status":"OutOfSync"},"health":{"status":"Degraded"}}}]}'
        else
          printf '{"items":[{"metadata":{"name":"demo"},"status":{"sync":{"status":"Synced"},"health":{"status":"Healthy"}}}]}'
        fi ;;
      *rollout\ status*) return 0 ;;
      *) return 0 ;;
    esac
  }
  # Helm v4.3.3 list shape captured read only on m4, 2026-12-19.
  _helm() {
    printf 'helm %s\n' "$*" >>"$CALLS"
    case "$*" in
      status*) printf '{"name":"argocd","namespace":"cicd","info":{"status":"deployed"},"version":7}' ;;
      list*)
        [[ "${LIST_FAIL:-0}" != 1 ]] || return 1
        if [[ "${STUB_LIST_JSON+x}" ]]; then printf '%s' "$STUB_LIST_JSON"; else _stub_helm_list; fi ;;
      show\ chart*) printf 'apiVersion: v2\nappVersion: "%s"\n' "${APP_VERSION-v3.5.13}" ;;
      repo\ update*) return 0 ;;
      upgrade*) [[ "${FAIL_HELM:-0}" != 1 ]] ;;
    esac
  }
  _argocd_ensure_servicemonitors() { :; }
  export ARGOCD_HELM_CHART_VERSION=10.10.5 ARGOCD_IMAGE_TAG=v3.5.13 ARGOCD_UPGRADE_SETTLE_SECONDS=0
}

@test "pin is nonempty and deploy path pins chart" {
  run grep -F 'ARGOCD_HELM_CHART_VERSION="10.10.5"' "${BATS_TEST_DIRNAME}/../../etc/argocd/vars.sh"
  [ "$status" -eq 0 ]
}

@test "dry run snapshots baseline without upgrade or apply" {
  run argocd_upgrade --dry-run
  [ "$status" -eq 0 ]
  [[ "$output" == *"helm upgrade --install"* ]]
  run grep -E 'helm upgrade|kubectl .*apply' "$CALLS"
  [ "$status" -eq 1 ]
  [ -n "$(find "$K3DM_STATE_DIR" -name before.json -type f -print -quit)" ]
}

@test "equal target exits without helm upgrade" {
  export RUNNING_IMAGE=quay.io/argoproj/argocd:v3.5.13
  export STUB_CHART=argo-cd-10.10.5
  _helm() {
    case "$*" in status*) printf '{"name":"argocd","namespace":"cicd","info":{"status":"deployed"},"version":8}' ;; list*) _stub_helm_list ;; show\ chart*) printf 'appVersion: "v3.5.13"\n' ;; repo\ update*) return 0 ;; esac
  }
  run argocd_upgrade
  [ "$status" -eq 0 ]
  [[ "$output" == *"already at 10.10.5"* ]]
}

@test "unknown version and unreachable context stop before upgrade" {
  _helm() { case "$*" in status*) printf '{"name":"argocd","namespace":"cicd","info":{"status":"deployed"},"version":7}' ;; list*) _stub_helm_list ;; repo\ update*) return 0 ;; show\ chart*) return 1 ;; esac; }
  run argocd_upgrade
  [ "$status" -ne 0 ]
  _kubectl() { return 1; }
  run argocd_upgrade
  [ "$status" -ne 0 ]
}

@test "older target is refused without downgrade flag" {
  export STUB_CHART=argo-cd-10.10.6
  _helm() { case "$*" in status*) printf '{"name":"argocd","namespace":"cicd","info":{"status":"deployed"},"version":7}' ;; list*) _stub_helm_list ;; show\ chart*) printf 'appVersion: "v3.5.13"\n' ;; repo\ update*) return 0 ;; esac; }
  run argocd_upgrade --to 10.10.5
  [ "$status" -ne 0 ]
  [[ "$output" == *"refusing downgrade 10.10.6 -> 10.10.5"* ]]
  run grep -E 'helm upgrade|kubectl .*apply' "$CALLS"
  [ "$status" -eq 1 ]
}

@test "upgrade writes after snapshot and invokes chart deploy helper" {
  run argocd_upgrade
  [ "$status" -eq 0 ]
  grep -q '^helm upgrade' "$CALLS"
  [ -n "$(find "$K3DM_STATE_DIR" -name after.json -type f -print -quit)" ]
  [ -n "$(find "$K3DM_STATE_DIR" -name metadata.json -type f -print -quit)" ]
}

@test "degraded baseline Application fails postcheck and prints rollback hint" {
  export DEGRADE_APPS=1
  run argocd_upgrade
  [ "$status" -ne 0 ]
  [[ "$output" == *"helm rollback argocd 7 -n cicd"* ]]
  [[ "$output" == *"demo"* ]]
  [ -n "$(find "$K3DM_STATE_DIR" -name after.json -type f -print -quit)" ]
}

@test "a context other than the hub stops before any helm call" {
  STUB_CONTEXT=sandbox-acg run argocd_upgrade
  [ "$status" -ne 0 ]
  [[ "$output" == *"is not the hub"* ]]
  run grep -E '^helm ' "$CALLS"
  [ "$status" -eq 1 ]
}

@test "an Application missing after the upgrade fails the postcheck" {
  DROP_APPS=1 run argocd_upgrade
  [ "$status" -ne 0 ]
  [[ "$output" == *'"name": "demo"'* ]]
  [[ "$output" == *"Missing"* ]]
  [[ "$output" == *"helm rollback argocd 7 -n cicd"* ]]
}

@test "same chart with a newer image upgrades and passes the image flag" {
  export STUB_CHART=argo-cd-10.10.5 RUNNING_IMAGE=quay.io/argoproj/argocd:v3.5.5
  run argocd_upgrade
  [ "$status" -eq 0 ]
  run grep -c '^helm upgrade' "$CALLS"
  [ "$output" -eq 1 ]
  run grep '^helm upgrade' "$CALLS"
  [[ "$output" == *"global.image.tag=v3.5.13"* ]]
  export RUNNING_IMAGE=quay.io/argoproj/argocd:v3.5.13
  : >"$CALLS"
  run argocd_upgrade
  [ "$status" -eq 0 ]
  [[ "$output" == *"already at"* ]]
  run ! grep '^helm upgrade' "$CALLS"
}

@test "no override uses the chart's own version" {
  export ARGOCD_IMAGE_TAG= APP_VERSION=v3.5.5 STUB_CHART=argo-cd-10.10.5
  export RUNNING_IMAGE=quay.io/argoproj/argocd:v3.5.5
  run argocd_upgrade
  [ "$status" -eq 0 ]
  [[ "$output" == *"already at"* ]]
  export APP_VERSION=v3.5.7 VERIFY_IMAGE=quay.io/argoproj/argocd:v3.5.7
  : >"$CALLS"
  run argocd_upgrade
  [ "$status" -eq 0 ]
  run grep -c '^helm upgrade' "$CALLS"
  [ "$output" -eq 1 ]
  run grep '^helm upgrade' "$CALLS"
  [[ "$output" != *"global.image.tag"* ]]
}

@test "an older image is refused without --allow-downgrade" {
  export STUB_CHART=argo-cd-10.10.5 RUNNING_IMAGE=quay.io/argoproj/argocd:v3.5.14
  run argocd_upgrade
  [ "$status" -ne 0 ]
  [[ "$output" == *"refusing image downgrade"* ]]
  run ! grep '^helm upgrade' "$CALLS"
  : >"$CALLS"
  run argocd_upgrade --allow-downgrade
  [ "$status" -eq 0 ]
  run grep -c '^helm upgrade' "$CALLS"
  [ "$output" -eq 1 ]
}

@test "an override older than the target chart is refused" {
  export APP_VERSION=v3.6.6
  run argocd_upgrade
  [ "$status" -ne 0 ]
  [[ "$output" == *"older than target chart appVersion"* ]]
  run ! grep '^helm upgrade' "$CALLS"
  export APP_VERSION=v3.5.7
  : >"$CALLS"
  run argocd_upgrade
  [ "$status" -eq 0 ]
}

@test "an invalid or unreadable version stops before helm upgrade" {
  local bad_tag
  for bad_tag in latest v3.5 'v3.5.13;x' 'v3.5.13@sha256:abc'; do
    export ARGOCD_IMAGE_TAG="$bad_tag"
    run argocd_upgrade
    [ "$status" -ne 0 ]
    [[ "$output" == *"invalid ARGOCD_IMAGE_TAG"* ]]
    run ! grep '^helm upgrade' "$CALLS"
    : >"$CALLS"
  done
  export ARGOCD_IMAGE_TAG=v3.5.13 RUNNING_IMAGE=
  run argocd_upgrade
  [ "$status" -ne 0 ]
  [[ "$output" == *"valid running Argo CD image tag"* ]]
  run ! grep '^helm upgrade' "$CALLS"
  : >"$CALLS"
  export RUNNING_IMAGE=quay.io/argoproj/argocd:v3.5.5 APP_VERSION=
  run argocd_upgrade
  [ "$status" -ne 0 ]
  [[ "$output" == *"valid chart appVersion"* ]]
  run ! grep '^helm upgrade' "$CALLS"
  export ARGOCD_IMAGE_TAG=latest
  : >"$CALLS"
  run _argocd_helm_deploy_release 0 1
  [ "$status" -ne 0 ]
  run ! grep '^helm upgrade' "$CALLS"
  run _real_argocd_ensure_servicemonitors
  [ "$status" -ne 0 ]
  run ! grep '^helm ' "$CALLS"
}

@test "the final check fails when a workload still runs the old image" {
  local workload
  for workload in argocd-server argocd-repo-server argocd-applicationset-controller argocd-notifications-controller argocd-application-controller; do
    export OLD_WORKLOAD="$workload" VERIFY_IMAGE=quay.io/argoproj/argocd:v3.5.13
    run argocd_upgrade
    [ "$status" -ne 0 ]
    [[ "$output" == *"postcheck failed"* ]]
    [[ "$output" == *"helm rollback argocd 7 -n cicd"* ]]
    : >"$CALLS"
    rm -rf "$K3DM_STATE_DIR"
  done
  unset OLD_WORKLOAD
  export VERIFY_IMAGE=quay.io/argoproj/argocd:v3.5.13
  run argocd_upgrade
  [ "$status" -eq 0 ]
}

@test "dry run shows the image flag and changes nothing" {
  run argocd_upgrade --dry-run
  [ "$status" -eq 0 ]
  [[ "$output" == *"global.image.tag=v3.5.13"* ]]
  run ! grep '^helm upgrade' "$CALLS"
  export ARGOCD_IMAGE_TAG=
  : >"$CALLS"
  run argocd_upgrade --dry-run
  [ "$status" -eq 0 ]
  [[ "$output" != *"global.image.tag"* ]]
  run ! grep '^helm upgrade' "$CALLS"
}

@test "an upgrade without Dex completes" {
  export DEX_EXISTS=0 ARGOCD_UPGRADE_SETTLE_SECONDS=2
  run argocd_upgrade
  [ "$status" -eq 0 ]
  export DEX_EXISTS=1 DEX_NOT_READY=0
  : >"$CALLS"
  rm -rf "$K3DM_STATE_DIR"
  run argocd_upgrade
  [ "$status" -eq 0 ]
  export DEX_NOT_READY=1
  : >"$CALLS"
  rm -rf "$K3DM_STATE_DIR"
  run argocd_upgrade
  [ "$status" -ne 0 ]
  [[ "$output" == *"helm rollback"* ]]
}

@test "a failed helm upgrade is reported with the way back" {
  local fake_bin="$BATS_TEST_TMPDIR/fake-bin"
  mkdir -p "$fake_bin"
  cat >"$fake_bin/helm" <<'EOF'
#!/bin/sh
case "$1" in
  version) printf 'v3.14.0\n' ;;
  status) printf '{"name":"argocd","namespace":"cicd","info":{"status":"deployed"},"version":7}\n' ;;
  list) printf '[{"app_version":"v3.5.5","chart":"argo-cd-10.10.4","name":"argocd","namespace":"cicd","revision":"7","status":"deployed","updated":"fixture"}]\n' ;;
  repo) exit 0 ;;
  show) printf 'apiVersion: v2\nappVersion: "v3.5.13"\n' ;;
  upgrade) exit 1 ;;
  *) exit 0 ;;
esac
EOF
  chmod +x "$fake_bin/helm"
  export PATH="$fake_bin:$PATH"
  _helm() { _real_helm "$@"; }
  _run_command() { _real_run_command "$@"; }
  _argocd_ensure_servicemonitors() { : >"$BATS_TEST_TMPDIR/servicemonitors-called"; }
  run argocd_upgrade
  [ "$status" -ne 0 ]
  [[ "$output" == *"rollback argocd 7 -n cicd"* ]]
  [[ "$output" != *"completed"* ]]
  [ ! -e "$BATS_TEST_TMPDIR/servicemonitors-called" ]
}

@test "the ServiceMonitor step still gets the values file" {
  local info_file="$BATS_TEST_TMPDIR/service-monitor-input"
  _argocd_ensure_servicemonitors() {
    [[ -s "$1" ]] || return 1
    printf '%s\n' "$1" >"$info_file"
  }
  run _argocd_helm_deploy_release 1 1
  [ "$status" -eq 0 ]
  local values_file
  IFS= read -r values_file <"$info_file"
  [ -s "$info_file" ]
  [ ! -e "$values_file" ]
  _argocd_ensure_servicemonitors() { exit 1; }
  run _argocd_helm_deploy_release 1 1
  [ "$status" -eq 0 ]
  [[ "$output" == *"ServiceMonitor ensure failed; continuing"* ]]
}

@test "an unreadable installed chart version stops before any write" {
  export STUB_CHART=argo-cd-10.10.4
  local bad_list
  for bad_list in '[]' '[{"chart":"argo-cd-"}]' '[{"chart":"other-1.2.3"}]'; do
    export STUB_LIST_JSON="$bad_list"
    : >"$CALLS"
    rm -rf "$K3DM_STATE_DIR"
    run argocd_upgrade
    [ "$status" -ne 0 ]
    [[ "$output" == *"could not read the installed chart version"* ]]
    run ! grep '^helm upgrade' "$CALLS"
    [[ ! -d "$K3DM_STATE_DIR/argocd-upgrade" ]]
  done
  unset STUB_LIST_JSON
  export LIST_FAIL=1
  : >"$CALLS"
  run argocd_upgrade
  [ "$status" -ne 0 ]
  [[ "$output" == *"could not read the installed chart version"* ]]
  run ! grep '^helm upgrade' "$CALLS"
  [[ ! -d "$K3DM_STATE_DIR/argocd-upgrade" ]]
  unset LIST_FAIL
  : >"$CALLS"
  run argocd_upgrade
  [ "$status" -eq 0 ]
  run grep '^helm upgrade' "$CALLS"
  [ "$status" -eq 0 ]
}

@test "a healthy upgrade does not wait for the settle time" {
  export ARGOCD_UPGRADE_SETTLE_SECONDS=60
  sleep() {
    printf '%s\n' "$*" >>"$SLEEP_LOG"
    SECONDS=$((SECONDS + ${1:-0}))
  }
  run argocd_upgrade
  [ "$status" -eq 0 ]
  [[ "$output" != *"jq: error"* ]]
  [ ! -s "$SLEEP_LOG" ]

  export RECOVER_AFTER_READ=4
  printf '0\n' >"$APP_COUNT_FILE"
  : >"$SLEEP_LOG" "$CALLS"
  rm -rf "$K3DM_STATE_DIR"
  run argocd_upgrade
  [ "$status" -eq 0 ]
  [[ "$output" != *"jq: error"* ]]
  [ -s "$SLEEP_LOG" ]
  local app_reads
  IFS= read -r app_reads <"$APP_COUNT_FILE"
  [ "$app_reads" -eq 4 ]
}
