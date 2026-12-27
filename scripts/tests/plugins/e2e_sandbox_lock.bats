#!/usr/bin/env bats
bats_require_minimum_version 1.5.0

setup() {
  source "${BATS_TEST_DIRNAME}/../test_helpers.bash"
  init_test_env
  source "${BATS_TEST_DIRNAME}/../../plugins/e2e.sh"
  declare -f _e2e_sandbox_enable_stripe > "$BATS_TEST_TMPDIR/stripe-function.bash"
  export E2E_REPORT_DIR="$BATS_TEST_TMPDIR/report"
  export E2E_SANDBOX_LOCK="$BATS_TEST_TMPDIR/lock"
  export _ACG_SANDBOX_URL=https://example.test/sandbox
  export E2E_TIER=local E2E_PROJECT=local
  export CALLS="$BATS_TEST_TMPDIR/calls"
  : > "$CALLS"
  _e2e_load_deps() { :; }
  _e2e_sandbox_preflight_auth() { :; }
  _e2e_sandbox_preflight_cluster() { :; }
  _e2e_sandbox_preflight_hub() { :; }
  _e2e_sandbox_cluster_ready() { :; }
  _e2e_sandbox_hub_apps_ready() { :; }
  _e2e_sandbox_provision_secrets() { :; }
  _e2e_sandbox_provision_keycloak_credentials() { :; }
  _e2e_sandbox_enable_stripe() { :; }
  _e2e_sandbox_cleanup() { printf cleanup >> "$CALLS"; }
  _e2e_sandbox_clear_profile() { :; }
  _e2e_sandbox_kc() { :; }
  _e2e_sandbox_job_manifest() { :; }
  _e2e_sandbox_wait_job() { :; }
  _e2e_write_summary() { :; }
  _e2e_write_result_event() { :; }
  _run_command() { :; }
  acg_extend_playwright() { printf 'extend\n' >> "$CALLS"; }
  _cdp_ensure_acg_session() { printf 'session:%s:%s\n' "${K3DM_NONINTERACTIVE:-}" "${K3DM_ACG_NO_GHOST_RECOVERY:-}" >> "$CALLS"; }
  _info() { :; }
  _warn() { :; }
  _err() { printf '%s\n' "$*"; }
}

as_dispatcher() { e2e_verify_sandbox "$@" || return "$?"; }

_record_phase() {
  local phase="$1" rc=0
  printf '%s\n' "$phase" >> "$CALLS"
  if [[ "${_TEST_FAIL_PHASE:-}" == "$phase" ]]; then
    rc="${_TEST_FAIL_RC:-7}"
    return "$rc"
  fi
  return 0
}

_install_dispatcher_phase_stubs() {
  _e2e_load_deps() { _record_phase _e2e_load_deps; }
  _e2e_sandbox_preflight_auth() { _record_phase _e2e_sandbox_preflight_auth; }
  _e2e_sandbox_preflight_cluster() { _record_phase _e2e_sandbox_preflight_cluster; }
  _e2e_sandbox_preflight_hub() { _record_phase _e2e_sandbox_preflight_hub; }
  _e2e_sandbox_cluster_ready() { _record_phase _e2e_sandbox_cluster_ready; return "${_TEST_CLUSTER_READY_RC:-0}"; }
  _e2e_sandbox_provision_cluster() { _record_phase _e2e_sandbox_provision_cluster; }
  acg_extend_playwright() { _record_phase acg_extend_playwright; }
  _e2e_sandbox_kc() {
    local phase
    case "$*" in
      'get nodes'*) phase='_e2e_sandbox_kc get nodes' ;;
      'apply '*) phase='_e2e_sandbox_kc apply' ;;
      '-n shopping-cart-apps logs'*) return 0 ;;
      *) phase="_e2e_sandbox_kc $*" ;;
    esac
    _record_phase "$phase"
  }
  _e2e_sandbox_hub_apps_ready() { _record_phase _e2e_sandbox_hub_apps_ready; }
  _e2e_sandbox_provision_secrets() { _record_phase _e2e_sandbox_provision_secrets; }
  _e2e_sandbox_provision_keycloak_credentials() { _record_phase _e2e_sandbox_provision_keycloak_credentials; }
  _e2e_sandbox_set_profile() { _record_phase _e2e_sandbox_set_profile; }
  _e2e_sandbox_wait_gateway() { _record_phase _e2e_sandbox_wait_gateway; }
  _e2e_sandbox_enable_stripe() {
    _record_phase _e2e_sandbox_enable_stripe || return "$?"
    _e2e_sandbox_kc stripe-control
  }
  _e2e_sandbox_job_manifest() { _record_phase _e2e_sandbox_job_manifest; }
  _e2e_sandbox_wait_job() { _record_phase _e2e_sandbox_wait_job; return "${_TEST_WAIT_RC:-0}"; }
  _e2e_write_summary() {
    printf '_e2e_write_summary %s %s %s %s\n' "$1" "$2" "$3" "$4" >> "$CALLS"
    _TEST_SUMMARY_PHASE="$4"
  }
  _e2e_sandbox_cleanup() { _record_phase _e2e_sandbox_cleanup; }
  _e2e_sandbox_clear_profile() { :; }
  _e2e_write_result_event() { _record_phase _e2e_write_result_event; }
  _run_command() { :; }
}

@test "held lock refuses before any side effect for both provision modes" {
  mkdir -p "$E2E_SANDBOX_LOCK" "$E2E_REPORT_DIR"
  printf 'owner=%s pid=999999 ts=%s via=bridge token=held\n' "$(hostname -s)" "$(date +%s)" > "$E2E_SANDBOX_LOCK/meta"
  touch "$E2E_REPORT_DIR/existing"
  for provision in 0 1; do
    E2E_SANDBOX_PROVISION="$provision" run e2e_verify_sandbox
    [ "$status" -ne 0 ]
    [[ "$output" == *"sandbox busy (lock: $E2E_SANDBOX_LOCK; via=bridge"* ]]
    [[ "$output" != *"owner="* && "$output" != *"pid="* ]]
    [ -d "$E2E_SANDBOX_LOCK" ]
    [ "$(find "$E2E_REPORT_DIR" -type f | wc -l | tr -d ' ')" -eq 1 ]
    [ ! -s "$CALLS" ]
  done
}

@test "lock ownership uses the computer short name helper" {
  mkdir -p "$BATS_TEST_TMPDIR/name-stubs"
  printf '#!/bin/sh\necho Darwin\n' > "$BATS_TEST_TMPDIR/name-stubs/uname"
  printf '#!/bin/sh\necho m5-air\n' > "$BATS_TEST_TMPDIR/name-stubs/scutil"
  chmod +x "$BATS_TEST_TMPDIR/name-stubs/uname" "$BATS_TEST_TMPDIR/name-stubs/scutil"
  printf '#!/bin/sh\necho Mac\n' > "$BATS_TEST_TMPDIR/name-stubs/hostname"
  chmod +x "$BATS_TEST_TMPDIR/name-stubs/hostname"
  _e2e_sandbox_preflight_cluster() { cp "$E2E_SANDBOX_LOCK/meta" "$BATS_TEST_TMPDIR/meta-seen"; }
  PATH="$BATS_TEST_TMPDIR/name-stubs:/usr/bin:/bin" run e2e_verify_sandbox
  [ "$status" -eq 0 ]
  grep -q '^owner=m5-air pid=' "$BATS_TEST_TMPDIR/meta-seen"
  [ ! -e "$E2E_SANDBOX_LOCK" ]
}

@test "Mac hostname aliases do not make another computer's lock stale" {
  mkdir -p "$BATS_TEST_TMPDIR/name-stubs" "$E2E_SANDBOX_LOCK"
  printf '#!/bin/sh\necho Darwin\n' > "$BATS_TEST_TMPDIR/name-stubs/uname"
  printf '#!/bin/sh\necho m4-air\n' > "$BATS_TEST_TMPDIR/name-stubs/scutil"
  printf '#!/bin/sh\necho Mac\n' > "$BATS_TEST_TMPDIR/name-stubs/hostname"
  chmod +x "$BATS_TEST_TMPDIR/name-stubs"/*
  printf 'owner=Mac pid=999999 ts=1 via=bridge token=foreign\n' > "$E2E_SANDBOX_LOCK/meta"
  PATH="$BATS_TEST_TMPDIR/name-stubs:/usr/bin:/bin" run e2e_verify_sandbox
  [ "$status" -ne 0 ]
  [[ "$output" == *'holder unknown'* ]]
  [[ "$output" != *'stale:'* ]]
  [ -d "$E2E_SANDBOX_LOCK" ]
  [ ! -s "$CALLS" ]
}

@test "owned lock is removed on normal completion and foreign token is preserved" {
  run e2e_verify_sandbox
  [ "$status" -eq 0 ]
  [ ! -e "$E2E_SANDBOX_LOCK" ]
  mkdir -p "$E2E_SANDBOX_LOCK"
  printf 'owner=other pid=1 ts=1 via=tmux token=foreign\n' > "$E2E_SANDBOX_LOCK/meta"
  _E2E_SANDBOX_LOCK_TOKEN=mine
  _e2e_sandbox_lock_release
  [ -d "$E2E_SANDBOX_LOCK" ]
  grep -q 'token=foreign' "$E2E_SANDBOX_LOCK/meta"
}

@test "owned lock is removed after a failed sandbox phase" {
  _e2e_sandbox_preflight_auth() { return 7; }
  strict_run() { set -e; e2e_verify_sandbox; }
  run strict_run
  [ "$status" -eq 7 ]
  [ ! -e "$E2E_SANDBOX_LOCK" ]
}

@test "session failure marks acg-session and releases the lock" {
  _cdp_ensure_acg_session() { printf 'ACG_SESSION_EXPIRED\n' >> "$CALLS"; return 9; }
  export K3DM_E2E_VIA=bridge
  strict_run() { set -e; e2e_verify_sandbox; }
  run strict_run
  [ "$status" -eq 9 ]
  [ ! -e "$E2E_SANDBOX_LOCK" ]
  grep -q ACG_SESSION_EXPIRED "$CALLS"
}

@test "INT, TERM, and HUP release the owned lock" {
  local signal expected pid
  for signal in INT TERM HUP; do
    rm -rf "$E2E_SANDBOX_LOCK"
    cat > "$BATS_TEST_TMPDIR/signal-driver.sh" <<'DRIVER'
#!/usr/bin/env bash
set -e
source "$E2E_SOURCE"
_e2e_load_deps() { :; }
_e2e_sandbox_preflight_auth() { sleep 20; }
_e2e_sandbox_cleanup() { :; }
_e2e_write_summary() { :; }
_e2e_write_result_event() { :; }
_e2e_sandbox_clear_profile() { :; }
e2e_verify_sandbox
DRIVER
    export E2E_SOURCE="${BATS_TEST_DIRNAME}/../../plugins/e2e.sh"
    bash "$BATS_TEST_TMPDIR/signal-driver.sh" &
    pid=$!
    for _ in {1..50}; do
      [ -d "$E2E_SANDBOX_LOCK" ] && break
      sleep 0.05
    done
    [ -d "$E2E_SANDBOX_LOCK" ]
    kill -s "$signal" "$pid"
    wait "$pid" || true
    [ ! -e "$E2E_SANDBOX_LOCK" ]
  done
}

@test "slack and bridge run session setup before extend; tmux and unknown keep sequence" {
  for via in bridge slack; do
    : > "$CALLS"
    export K3DM_E2E_VIA="$via"
    run e2e_verify_sandbox
    [ "$status" -eq 0 ]
    [ "$(cat "$CALLS")" = $'session:1:1\nextend\ncleanup' ]
  done
  for via in tmux unknown; do
    : > "$CALLS"
    K3DM_E2E_VIA="$via" run e2e_verify_sandbox
    [ "$status" -eq 0 ]
    [ "$(cat "$CALLS")" = $'extend\ncleanup' ]
  done
  : > "$CALLS"
  unset K3DM_E2E_VIA
  run e2e_verify_sandbox
  [ "$status" -eq 0 ]
  [ "$(cat "$CALLS")" = $'extend\ncleanup' ]
}

@test "dispatcher stops at each guarded phase and releases its lock" {
  _install_dispatcher_phase_stubs
  local phase next rc
  local -a phases=(
    _e2e_sandbox_preflight_auth
    _e2e_sandbox_preflight_cluster
    _e2e_sandbox_preflight_hub
    acg_extend_playwright
    '_e2e_sandbox_kc get nodes'
    _e2e_sandbox_hub_apps_ready
    _e2e_sandbox_provision_secrets
    _e2e_sandbox_provision_keycloak_credentials
    _e2e_sandbox_enable_stripe
    _e2e_sandbox_job_manifest
    '_e2e_sandbox_kc apply'
  )
  local -a nexts=(
    _e2e_sandbox_preflight_cluster _e2e_sandbox_preflight_hub acg_extend_playwright
    '_e2e_sandbox_kc get nodes' _e2e_sandbox_hub_apps_ready
    _e2e_sandbox_provision_secrets _e2e_sandbox_provision_keycloak_credentials
    _e2e_sandbox_enable_stripe _e2e_sandbox_job_manifest
    '_e2e_sandbox_kc apply' _e2e_sandbox_wait_job
  )
  rc=21
  for ((i=0; i<${#phases[@]}; i++)); do
    phase="${phases[$i]}"; next="${nexts[$i]}"
    if [[ -n "${_TEST_PHASE_FILTER:-}" && "$phase" != "$_TEST_PHASE_FILTER" ]]; then
      continue
    fi
    : > "$CALLS"
    rm -rf "$E2E_SANDBOX_LOCK"
    export _TEST_FAIL_PHASE="$phase" _TEST_FAIL_RC="$rc"
    run as_dispatcher
    [ "$status" -eq "$rc" ]
    run ! grep -Fxq "$next" "$CALLS"
    [ "$status" -eq 1 ]
    run ! grep -q '^_e2e_sandbox_wait_job$' "$CALLS"
    [ "$status" -eq 1 ]
    [ ! -e "$E2E_SANDBOX_LOCK" ]
    rc=$((rc + 1))
  done
}

@test "dispatcher provision branch stops at hub preflight and cluster provision" {
  _install_dispatcher_phase_stubs
  export E2E_SANDBOX_PROVISION=1 _TEST_CLUSTER_READY_RC=1
  for phase in _e2e_sandbox_preflight_hub _e2e_sandbox_provision_cluster; do
    if [[ -n "${_TEST_PHASE_FILTER:-}" && "$phase" != "$_TEST_PHASE_FILTER" ]]; then
      continue
    fi
    : > "$CALLS"
    rm -rf "$E2E_SANDBOX_LOCK"
    export _TEST_FAIL_PHASE="$phase" _TEST_FAIL_RC=24
    run as_dispatcher
    [ "$status" -eq 24 ]
    if [[ "$phase" == _e2e_sandbox_preflight_hub ]]; then
      run ! grep -Fxq _e2e_sandbox_provision_cluster "$CALLS"
      [ "$status" -eq 1 ]
    else
      run ! grep -Fxq _e2e_sandbox_preflight_cluster "$CALLS"
      [ "$status" -eq 1 ]
    fi
    [ ! -e "$E2E_SANDBOX_LOCK" ]
  done
}

@test "dispatcher dependency load and plugin source failures release lock before summary setup" {
  _install_dispatcher_phase_stubs
  export _TEST_FAIL_PHASE=_e2e_load_deps _TEST_FAIL_RC=28
  run as_dispatcher
  [ "$status" -eq 28 ]
  [ ! -e "$E2E_SANDBOX_LOCK" ]
  run ! grep -q '^_e2e_write_summary ' "$CALLS"
  [ "$status" -eq 1 ]

  : > "$CALLS"
  rm -rf "$E2E_SANDBOX_LOCK"
  unset -f acg_extend_playwright
  mkdir -p "$BATS_TEST_TMPDIR/plugin-source"
  printf 'return 29\n' > "$BATS_TEST_TMPDIR/plugin-source/acg.sh"
  export PLUGINS_DIR="$BATS_TEST_TMPDIR/plugin-source" _TEST_FAIL_PHASE= _TEST_FAIL_RC=0
  run as_dispatcher
  [ "$status" -eq 29 ]
  [ ! -e "$E2E_SANDBOX_LOCK" ]
  run ! grep -q '^_e2e_write_summary ' "$CALLS"
  [ "$status" -eq 1 ]
}

@test "dispatcher succeeds through every phase and returns the wait-job result" {
  _install_dispatcher_phase_stubs
  local wait_rc expected actual
  expected=$'_e2e_load_deps\n_e2e_sandbox_preflight_auth\n_e2e_sandbox_preflight_cluster\n_e2e_sandbox_preflight_hub\nacg_extend_playwright\n_e2e_sandbox_kc get nodes\n_e2e_sandbox_hub_apps_ready\n_e2e_sandbox_provision_secrets\n_e2e_sandbox_provision_keycloak_credentials\n_e2e_sandbox_enable_stripe\n_e2e_sandbox_kc stripe-control\n_e2e_sandbox_job_manifest\n_e2e_sandbox_kc apply\n_e2e_sandbox_wait_job'
  for wait_rc in 0 3; do
    : > "$CALLS"
    rm -rf "$E2E_SANDBOX_LOCK"
    export _TEST_FAIL_PHASE= _TEST_WAIT_RC="$wait_rc"
    run as_dispatcher
    [ "$status" -eq "$wait_rc" ]
    [ "$(grep -c '^_e2e_sandbox_kc ' "$CALLS")" -eq 3 ]
    actual="$(grep -E '^(_e2e_load_deps|_e2e_sandbox_preflight_auth|_e2e_sandbox_preflight_cluster|_e2e_sandbox_preflight_hub|acg_extend_playwright|_e2e_sandbox_kc (get nodes|stripe-control|apply)|_e2e_sandbox_hub_apps_ready|_e2e_sandbox_provision_secrets|_e2e_sandbox_provision_keycloak_credentials|_e2e_sandbox_enable_stripe|_e2e_sandbox_job_manifest|_e2e_sandbox_wait_job)$' "$CALLS")"
    [ "$actual" = "$expected" ]
    [ ! -e "$E2E_SANDBOX_LOCK" ]
  done
}

@test "dispatcher failure summary names preflight cluster and cleanup runs" {
  _install_dispatcher_phase_stubs
  export _TEST_FAIL_PHASE=_e2e_sandbox_preflight_cluster _TEST_FAIL_RC=26
  run as_dispatcher
  [ "$status" -eq 26 ]
  grep -q '^_e2e_write_summary .* 26 preflight-cluster$' "$CALLS"
  grep -Fxq _e2e_sandbox_cleanup "$CALLS"
}

@test "Stripe gateway failure stops before rollout and Playwright" {
  _install_dispatcher_phase_stubs
  source "$BATS_TEST_TMPDIR/stripe-function.bash"
  export _TEST_FAIL_PHASE=_e2e_sandbox_wait_gateway _TEST_FAIL_RC=27
  run as_dispatcher
  [ "$status" -eq 27 ]
  run ! grep -q 'rollout restart' "$CALLS"
  [ "$status" -eq 1 ]
  run ! grep -Fxq _e2e_sandbox_wait_job "$CALLS"
  [ "$status" -eq 1 ]
}
