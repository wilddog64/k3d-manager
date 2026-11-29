#!/usr/bin/env bats
bats_require_minimum_version 1.5.0

setup() {
  source "${BATS_TEST_DIRNAME}/../test_helpers.bash"
  init_test_env
  source "${BATS_TEST_DIRNAME}/../../plugins/e2e.sh"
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
