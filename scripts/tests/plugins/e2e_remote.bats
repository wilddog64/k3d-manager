#!/usr/bin/env bats

setup() {
  source "${BATS_TEST_DIRNAME}/../test_helpers.bash"
  init_test_env
  source "${BATS_TEST_DIRNAME}/../../plugins/e2e_remote.sh"
}

# A healthy probe blob the pure evaluator should accept.
_healthy_blob() {
  printf '%s\n' \
    'docker_ok=1' 'lock=0' 'cpu_idle2=72.8' 'cpu_idle3=58.6' \
    'mem_free=45' 'disk_gb=153'
}

_prepare_dispatch_fixture() {
  export E2E_REPORT_DIR="$BATS_TEST_TMPDIR/report"
  export E2E_M2_GHCR_TOKEN_SOURCE=none
  export E2E_M2_LOCK="$BATS_TEST_TMPDIR/runner.lock"
  DISPATCH_FIXTURE_LOG="$BATS_TEST_TMPDIR/dispatch-fixture.log"
  DISPATCH_SSH_RC=0
  : > "$DISPATCH_FIXTURE_LOG"
  _e2e_remote_load_conf() { :; }
  _e2e_remote_preflight_with_retry() {
    printf 'preflight\n' >> "$DISPATCH_FIXTURE_LOG"
    printf 'status=available\n'
    return 0
  }
  git() {
    printf 'git %s\n' "$*" >> "$DISPATCH_FIXTURE_LOG"
    case "$*" in
      *'rev-parse HEAD'*) printf '0123456789abcdef\n' ;;
      *'branch -r --contains 0123456789abcdef'*) printf 'origin/fixture\n' ;;
      *) return 91 ;;
    esac
  }
  _e2e_remote_ssh() {
    printf 'remote-helper %s\n' "$*" >> "$DISPATCH_FIXTURE_LOG"
    case "$*" in
      'mkdir '* ) return "${DISPATCH_LOCK_RC:-0}" ;;
      'cat '* ) printf 'owner=fixture pid=4242 ts=1\n'; return 0 ;;
      *'grep -qxF'*'rm -rf'*) printf 'lock-release\n' >> "$DISPATCH_FIXTURE_LOG"; return 0 ;;
      *) return 92 ;;
    esac
  }
  _e2e_remote_resolve_ghcr_token() {
    printf 'credential-resolver\n' >> "$DISPATCH_FIXTURE_LOG"
    return 1
  }
  _e2e_remote_copy_results() {
    printf 'copy-results\n' >> "$DISPATCH_FIXTURE_LOG"
    return 1
  }
  _e2e_remote_ssh_opts() { printf '%s\n' -o BatchMode=yes; }
  ssh() {
    printf 'ssh %s\n' "$*" >> "$DISPATCH_FIXTURE_LOG"
    return "$DISPATCH_SSH_RC"
  }
  scp() { printf 'scp %s\n' "$*" >> "$DISPATCH_FIXTURE_LOG"; return 93; }
}

@test "public runner functions are dispatchable (no leading underscore)" {
  for fn in e2e_runner_bootstrap e2e_runner_preflight e2e_runner_status \
            e2e_runner_dispatch e2e_result_publish e2e_result_publisher_install; do
    run declare -f "$fn"
    [ "$status" -eq 0 ]
    [[ "$fn" != _* ]]
  done
}

@test "remote lock token records the short host name" {
  mkdir -p "$BATS_TEST_TMPDIR/name-stubs"
  printf '#!/bin/sh\necho Darwin\n' > "$BATS_TEST_TMPDIR/name-stubs/uname"
  printf '#!/bin/sh\necho m5-air\n' > "$BATS_TEST_TMPDIR/name-stubs/scutil"
  chmod +x "$BATS_TEST_TMPDIR/name-stubs/uname" "$BATS_TEST_TMPDIR/name-stubs/scutil"
  PATH="$BATS_TEST_TMPDIR/name-stubs:/usr/bin:/bin" run _e2e_lock_token
  [ "$status" -eq 0 ]
  [[ "$output" == owner=m5-air\ pid=* ]]
}

@test "e2e_remote.sh sources cleanly under set -euo pipefail" {
  run bash -c '
    set -euo pipefail
    _err(){ return 1; }; _info(){ :; }; _warn(){ :; }; _run_command(){ :; }
    source scripts/plugins/e2e_remote.sh
    declare -f e2e_runner_preflight >/dev/null
  '
  [ "$status" -eq 0 ]
}

@test "eval_gates accepts a healthy runner" {
  run _e2e_remote_eval_gates "$(_healthy_blob)"
  [ "$status" -eq 0 ]
  [[ "$output" == *"status=available"* ]]
}

@test "eval_gates reports docker_down when Docker is unresponsive" {
  blob="$(printf '%s\n' docker_ok=0 lock=0 cpu_idle2=90 cpu_idle3=90 mem_free=90 disk_gb=900)"
  run _e2e_remote_eval_gates "$blob"
  [ "$status" -ne 0 ]
  [[ "$output" == *"status=docker_down"* ]]
}

@test "eval_gates reports busy when the runner lock is held" {
  blob="$(printf '%s\n' docker_ok=1 lock=1 cpu_idle2=90 cpu_idle3=90 mem_free=90 disk_gb=900)"
  run _e2e_remote_eval_gates "$blob"
  [ "$status" -ne 0 ]
  [[ "$output" == *"status=busy"* ]]
}

@test "eval_gates fails when the mean CPU idle is below the floor" {
  blob="$(printf '%s\n' docker_ok=1 lock=0 cpu_idle2=40 cpu_idle3=20 cpu_idle4=30 cpu_idle5=25 cpu_idle6=30 mem_free=90 disk_gb=900)"
  run _e2e_remote_eval_gates "$blob"
  [ "$status" -ne 0 ]
  [[ "$output" == *"status=capacity_cpu"* ]]
  [[ "$output" == *"mean 29.0%"* ]]
}

@test "one dipped sample does not refuse a mostly idle runner" {
  blob="$(printf '%s\n' docker_ok=1 lock=0 cpu_idle2=64.4 cpu_idle3=31.92 mem_free=90 disk_gb=900)"
  run _e2e_remote_eval_gates "$blob"
  [ "$status" -eq 0 ]
  [[ "$output" == *"status=available"* ]]
}

@test "eval_gates refuses a blob with no CPU samples" {
  blob="$(printf '%s\n' docker_ok=1 lock=0 mem_free=90 disk_gb=900)"
  run _e2e_remote_eval_gates "$blob"
  [ "$status" -ne 0 ]
  [[ "$output" == *"status=capacity_cpu"* ]]
}

@test "preflight retry retries capacity refusal and then succeeds" {
  local calls="$BATS_TEST_TMPDIR/calls"
  : > "$calls"
  e2e_runner_preflight() {
    local count
    count="$(wc -l < "$calls")"
    printf '%s\n' call >> "$calls"
    if [ "$count" -eq 0 ]; then
      printf 'status=capacity_cpu\n'
      return 1
    fi
    printf 'status=available\n'
    return 0
  }
  sleep() { :; }
  E2E_M2_CAPACITY_RETRY_INTERVAL=0
  run _e2e_remote_preflight_with_retry
  [ "$status" -eq 0 ]
  [ "$(wc -l < "$calls")" -eq 2 ]
  [[ "$output" == *"status=available"* ]]
}

@test "preflight retry does not retry busy refusal" {
  local calls="$BATS_TEST_TMPDIR/calls"
  : > "$calls"
  e2e_runner_preflight() {
    printf '%s\n' call >> "$calls"
    printf 'status=busy\n'
    return 1
  }
  sleep() { :; }
  run _e2e_remote_preflight_with_retry
  [ "$status" -ne 0 ]
  [ "$(wc -l < "$calls")" -eq 1 ]
  [[ "$output" == *"status=busy"* ]]
}

@test "preflight retry stops after the configured capacity retries" {
  local calls="$BATS_TEST_TMPDIR/calls"
  : > "$calls"
  e2e_runner_preflight() {
    printf '%s\n' call >> "$calls"
    printf 'status=capacity_mem\n'
    return 1
  }
  sleep() { :; }
  # Consumed indirectly by the sourced retry helper.
  # shellcheck disable=SC2034
  E2E_M2_CAPACITY_RETRIES=2
  # Consumed indirectly by the sourced retry helper.
  # shellcheck disable=SC2034
  E2E_M2_CAPACITY_RETRY_INTERVAL=0
  run _e2e_remote_preflight_with_retry
  [ "$status" -ne 0 ]
  [ "$(wc -l < "$calls")" -eq 3 ]
  [[ "$output" == *"status=capacity_mem"* ]]
}

@test "dispatch uses retry preflight and probe takes six top samples" {
  run grep -F -- 'pf="$(_e2e_remote_preflight_with_retry)"' scripts/plugins/e2e_remote.sh
  [ "$status" -eq 0 ]
  run grep -F -- 'top -l 6' scripts/plugins/e2e_remote.sh
  [ "$status" -eq 0 ]
}

@test "eval_gates fails on low memory" {
  blob="$(printf '%s\n' docker_ok=1 lock=0 cpu_idle2=90 cpu_idle3=90 mem_free=10 disk_gb=900)"
  run _e2e_remote_eval_gates "$blob"
  [ "$status" -ne 0 ]
  [[ "$output" == *"status=capacity_mem"* ]]
}

@test "eval_gates fails on low disk" {
  blob="$(printf '%s\n' docker_ok=1 lock=0 cpu_idle2=90 cpu_idle3=90 mem_free=90 disk_gb=10)"
  run _e2e_remote_eval_gates "$blob"
  [ "$status" -ne 0 ]
  [[ "$output" == *"status=capacity_disk"* ]]
}

@test "empty or nonnumeric disk fails as probe_failed before capacity evaluation" {
  for disk in '' abc; do
    blob="$(printf '%s\n' docker_ok=1 lock=0 cpu_idle2=90 cpu_idle3=90 mem_free=90 "disk_gb=$disk")"
    run _e2e_remote_eval_gates "$blob"
    [ "$status" -ne 0 ]
    [[ "$output" == *"reason=cannot read free disk on runner ${E2E_M2_SSH_HOST}"* ]]
    [[ "$output" == *'status=probe_failed'* ]]
  done
}

@test "preflight does not retry an unreadable disk probe" {
  local calls="$BATS_TEST_TMPDIR/probe-calls"
  : > "$calls"
  _e2e_remote_probe() {
    printf 'probe\n' >> "$calls"
    _healthy_blob | sed 's/disk_gb=153/disk_gb=/'
  }
  sleep() { :; }
  E2E_M2_CAPACITY_RETRY_INTERVAL=0
  run _e2e_remote_preflight_with_retry
  [ "$status" -ne 0 ]
  [ "$(wc -l < "$calls" | tr -d ' ')" -eq 1 ]
  [[ "$output" == *'status=probe_failed'* ]]
}

@test "probe handles GNU df PATH and leaves failed disk empty" {
  local stub="$BATS_TEST_TMPDIR/stub"
  mkdir -p "$stub"
  export E2E_M2_LOCK="$BATS_TEST_TMPDIR/runner.lock"
  export E2E_M2_REMOTE_REPORT_DIR="$BATS_TEST_TMPDIR/report"
  cat > "$stub/df" <<'DF'
#!/usr/bin/env bash
if [[ "$1" == "-g" ]]; then echo "df: invalid option -- 'g'" >&2; exit 1; fi
printf '%s\n' 'Filesystem 1024-blocks Used Available Capacity Mounted on' 'map auto_home 322088920 1 322088920 1% /home'
DF
  cat > "$stub/docker" <<'SH'
#!/usr/bin/env bash
exit 0
SH
  cat > "$stub/top" <<'SH'
#!/usr/bin/env bash
for n in 1 2 3 4 5 6; do echo 'CPU usage: 1% user, 1% sys, 98.0% idle'; done
SH
  cat > "$stub/memory_pressure" <<'SH'
#!/usr/bin/env bash
echo 'System-wide memory free percentage: 80%'
SH
  chmod +x "$stub"/*
  [ "$(PATH="$stub:$PATH" bash -c 'command -v df')" = "$stub/df" ]
  _e2e_remote_ssh() { PATH="$stub:$PATH" bash -s; }
  run _e2e_remote_probe
  [ "$status" -eq 0 ]
  printf '%s\n' "$output" | grep -qx 'disk_gb=307'
  cat > "$stub/df" <<'DF'
#!/usr/bin/env bash
exit 1
DF
  chmod +x "$stub/df"
  run _e2e_remote_probe
  [ "$status" -eq 0 ]
  printf '%s\n' "$output" | grep -qx 'disk_gb='
}

@test "eval_gates treats missing metrics as a capacity stop, not available" {
  blob="$(printf '%s\n' docker_ok=1 lock=0 mem_free=90 disk_gb=900)"
  run _e2e_remote_eval_gates "$blob"
  [ "$status" -ne 0 ]
  [[ "$output" != *"status=available"* ]]
}

@test "num_lt compares decimals" {
  run _e2e_num_lt 34.9 35
  [ "$status" -eq 0 ]
  run _e2e_num_lt 35.1 35
  [ "$status" -ne 0 ]
}

@test "SSH options never weaken host verification and keep BatchMode" {
  run _e2e_remote_ssh_opts
  [[ "$output" == *"BatchMode=yes"* ]]
  [[ "$output" != *"StrictHostKeyChecking=no"* ]]
  [[ "$output" != *"UserKnownHostsFile"* ]]
  [[ "$output" != *"IdentitiesOnly"* ]]
  [[ "$output" != *"IdentityAgent"* ]]
  [[ "$output" != *"-F"* ]]
}

@test "remote SSH command injects the homebrew+local PATH so tools resolve" {
  run cat scripts/plugins/e2e_remote.sh
  [[ "$output" == *"/opt/homebrew/bin:/usr/local/bin"* ]]
  [[ "$output" == *'export PATH='* ]]
}

@test "preflight reports unreachable when the probe yields nothing" {
  _e2e_remote_probe() { return 1; }
  run e2e_runner_preflight
  [ "$status" -ne 0 ]
  [[ "$output" == *"status=unreachable"* ]]
}

@test "preflight surfaces the pure gate verdict from a live probe" {
  _e2e_remote_probe() { _healthy_blob; }
  run e2e_runner_preflight
  [ "$status" -eq 0 ]
  [[ "$output" == *"status=available"* ]]
}

@test "cluster reconcile refuses to operate on the hub cluster name" {
  # Consumed indirectly by the sourced reconcile helper.
  # shellcheck disable=SC2034
  E2E_M2_RUNNER_CLUSTER="k3d-cluster"
  _e2e_remote_ssh() { return 1; }
  run _e2e_remote_reconcile_cluster
  [ "$status" -ne 0 ]
  [[ "$output" == *"hub cluster"* ]]
}

@test "cluster reconcile targets the dedicated runner context, never the hub" {
  run grep -F -- 'k3d-${E2E_M2_RUNNER_CLUSTER}' scripts/plugins/e2e_remote.sh
  [ "$status" -eq 0 ]
  run grep -F -- 'k3d cluster create ${E2E_M2_RUNNER_CLUSTER}' scripts/plugins/e2e_remote.sh
  [ "$status" -eq 0 ]
}

@test "bootstrap returns unreachable without mutating when SSH is down" {
  _e2e_remote_ssh() { return 1; }
  run e2e_runner_bootstrap
  [ "$status" -ne 0 ]
  [[ "$output" == *"status=unreachable"* ]]
}

# --- Remote dispatch (increment 4) -----------------------------------------

@test "valid_digest accepts empty, bare, and repo-qualified sha256 digests" {
  local hex="0000000000000000000000000000000000000000000000000000000000000000"
  run _e2e_valid_digest ""; [ "$status" -eq 0 ]
  run _e2e_valid_digest "sha256:${hex}"; [ "$status" -eq 0 ]
  run _e2e_valid_digest "ghcr.io/wilddog64/product-catalog@sha256:${hex}"; [ "$status" -eq 0 ]
}

@test "valid_digest rejects malformed or injection-y digests" {
  run _e2e_valid_digest "sha256:short"; [ "$status" -ne 0 ]
  run _e2e_valid_digest "latest"; [ "$status" -ne 0 ]
  run _e2e_valid_digest "sha256:0000; rm -rf /"; [ "$status" -ne 0 ]
  run _e2e_valid_digest 'sha256:$(whoami)'; [ "$status" -ne 0 ]
}

@test "runner_allowed enforces the allowlist" {
  run _e2e_runner_allowed "m2"; [ "$status" -eq 0 ]
  run _e2e_runner_allowed "local-m4"; [ "$status" -ne 0 ]
  run _e2e_runner_allowed "; ssh evil"; [ "$status" -ne 0 ]
}

@test "dispatch rejects a runner outside the allowlist" {
  export E2E_REPORT_DIR="$BATS_TEST_TMPDIR/report"
  run e2e_runner_dispatch "local-m4"
  [ "$status" -ne 0 ]
  [[ "$output" == *"not in allowlist"* ]]
}

@test "denied runners get the right redirect at every allowlist entry point before work starts" {
  export E2E_REPORT_DIR="$BATS_TEST_TMPDIR/report"
  export RUN_LOG="$BATS_TEST_TMPDIR/work.log"
  : > "$RUN_LOG"
  ssh() { echo ssh >> "$RUN_LOG"; }
  _e2e_remote_ssh() { echo remote-ssh >> "$RUN_LOG"; }
  e2e_runner_preflight() { echo preflight >> "$RUN_LOG"; }
  _e2e_remote_load_conf() { :; }

  local fn runner expected output
  for fn in e2e_runner_dispatch e2e_runner_replay e2e_runner_republish e2e_runner_unlock; do
    for runner in aws acg sandbox m4 local hub; do
      run "$fn" "$runner"
      [ "$status" -ne 0 ]
      if [[ "$runner" == aws || "$runner" == acg || "$runner" == sandbox ]]; then
        expected="[e2e-remote] runner '${runner}' is not an e2e-remote runner; for Tier 2 E2E on the ACG sandbox use 'e2e-sandbox' (Slack: k3dm e2e-sandbox)"
      else
        expected="[e2e-remote] runner '${runner}' is not an e2e-remote runner; for Tier 1 E2E on this host use 'e2e' (Slack: k3dm e2e)"
      fi
      [[ "$output" == *"$expected"* ]]
      [ ! -s "$RUN_LOG" ]
    done
  done
}

@test "unknown denied runner keeps allowlist error and allowlisted names stay permitted" {
  export E2E_RUNNER_ALLOWLIST="m2 aws"
  run _e2e_runner_denied_message nonsense
  [ "$status" -ne 0 ]
  [[ "$output" == *"runner 'nonsense' not in allowlist (m2 aws)"* ]]
  run _e2e_runner_allowed m2; [ "$status" -eq 0 ]
  run _e2e_runner_allowed aws; [ "$status" -eq 0 ]
  run _e2e_runner_allowed AWS; [ "$status" -ne 0 ]

  _e2e_remote_load_conf() { :; }
  _e2e_remote_preflight_with_retry() { printf 'status=busy\n'; return 1; }
  git() {
    case "$*" in
      *"rev-parse HEAD"*) printf 'deadbeef\n' ;;
      *"branch -r --contains"*) printf 'origin/task\n' ;;
    esac
  }
  run e2e_runner_dispatch aws
  [ "$status" -ne 0 ]
  [[ "$output" == *"status=busy"* ]]
  [[ "$output" != *"e2e-sandbox"* ]]
  [[ "$output" != *"not in allowlist"* ]]
}

@test "dispatch rejects an invalid digest" {
  export E2E_REPORT_DIR="$BATS_TEST_TMPDIR/report"
  run e2e_runner_dispatch "m2" "not-a-digest"
  [ "$status" -ne 0 ]
  [[ "$output" == *"invalid DIGEST"* ]]
}

@test "dispatch refuses to run and never falls back locally when preflight fails" {
  _prepare_dispatch_fixture
  _e2e_remote_preflight_with_retry() { printf 'status=busy\n'; return 1; }
  run e2e_runner_dispatch "m2"
  [ "$status" -ne 0 ]
  [[ "$output" == *"status=busy"* ]]
  [[ "$output" == *"no local fallback"* ]]
  run cat "$DISPATCH_FIXTURE_LOG"
  [[ "$output" != *"remote-helper"* ]]
  [[ "$output" != *"ssh "* ]]
  [[ "$output" != *"credential-resolver"* ]]
  [[ "$output" != *"copy-results"* ]]
}

@test "dispatch reports the held lock holder and preserves the lock" {
  export E2E_REPORT_DIR="$BATS_TEST_TMPDIR/report"
  export E2E_M2_LOCK="$BATS_TEST_TMPDIR/runner.lock"
  mkdir -p "$E2E_M2_LOCK"
  printf '%s\n' 'owner=m2 pid=4242 ts=1234567890' > "$E2E_M2_LOCK/meta"
  e2e_runner_preflight() { printf 'status=available\n'; return 0; }
  _e2e_remote_lock_acquire() { return 1; }
  _e2e_remote_ssh() {
    [[ "$*" == *'cat "'* ]] && cat "$E2E_M2_LOCK/meta"
  }
  git() {
    if [[ "$*" == *"branch -r --contains"* ]]; then
      printf '  origin/k3d-manager-v1.41.0\n'
    else
      printf '0123456789abcdef\n'
    fi
  }
  ssh() { printf 'SSH SHOULD NOT RUN\n' >&2; return 1; }
  run e2e_runner_dispatch "m2"
  [ "$status" -ne 0 ]
  [[ "$output" == *"busy (lock held)"* ]]
  [[ "$output" == *"owner=m2 pid=4242 ts=1234567890"* ]]
  [[ "$output" == *"not dispatching, no local fallback"* ]]
  [[ "$output" != *"SSH SHOULD NOT RUN"* ]]
  [ -d "$E2E_M2_LOCK" ]
  run cat "$E2E_M2_LOCK/meta"
  [ "$output" = "owner=m2 pid=4242 ts=1234567890" ]
}

@test "dispatch builds the correct remote command and records a transcript" {
  export E2E_REPORT_DIR="$BATS_TEST_TMPDIR/report"
  local hex="0000000000000000000000000000000000000000000000000000000000000000"
  e2e_runner_preflight() { printf 'status=available\n'; return 0; }
  git() {
    if [[ "$*" == *"branch -r --contains"* ]]; then
      printf '  origin/k3d-manager-v1.34.0\n'
    else
      printf '0123456789abcdef\n'
    fi
  }
  SSH_LOG="$BATS_TEST_TMPDIR/ssh.log"
  ssh() { printf '%s\n' "$*" > "$SSH_LOG"; echo "remote stdout"; return 0; }
  run e2e_runner_dispatch "m2" "sha256:${hex}"
  [ "$status" -eq 0 ]
  run cat "$SSH_LOG"
  [[ "$output" == *"e2e_verify_vcluster sha256:${hex}"* ]]
  [[ "$output" == *"E2E_RUNNER=m2"* ]]
  [[ "$output" == *"KUBECONFIG="* ]]
  [[ "$output" == *"e2e-runner.yaml"* ]]
  [[ "$output" == *"[ -d"* ]]
  [[ "$output" == *"git clone --quiet https://github.com/wilddog64/k3d-manager.git"* ]]
  [[ "$output" == *"fetch --quiet origin"* ]]
  [[ "$output" == *"checkout --quiet --force --detach 0123456789abcdef"* ]]
  run bash -c 'ls "$1"/dispatch/m2-*.log' "" "$E2E_REPORT_DIR"
  [ "$status" -eq 0 ]
}

@test "dispatch streams the GHCR token on stdin and not in the command string" {
  export E2E_REPORT_DIR="$BATS_TEST_TMPDIR/report"
  export E2E_M2_GHCR_TOKEN_SOURCE=gh
  local hex="0000000000000000000000000000000000000000000000000000000000000000"
  e2e_runner_preflight() { printf 'status=available\n'; return 0; }
  git() {
    if [[ "$*" == *"branch -r --contains"* ]]; then
      printf '  origin/k3d-manager-v1.34.0\n'
    else
      printf '0123456789abcdef\n'
    fi
  }
  gh() { printf 'gho_TESTTOKEN\n'; }
  SSH_LOG="$BATS_TEST_TMPDIR/ssh.log"; STDIN_LOG="$BATS_TEST_TMPDIR/stdin.log"
  ssh() { printf '%s\n' "$*" > "$SSH_LOG"; cat > "$STDIN_LOG"; return 0; }
  run e2e_runner_dispatch "m2" "sha256:${hex}"
  [ "$status" -eq 0 ]
  run cat "$STDIN_LOG"
  [ "$output" = "gho_TESTTOKEN" ]
  run cat "$SSH_LOG"
  [[ "$output" != *"gho_TESTTOKEN"* ]]
  [[ "$output" == *"read -r GHCR_PAT"* ]]
}

@test "the dispatch transcript never contains the GHCR token" {
  export E2E_REPORT_DIR="$BATS_TEST_TMPDIR/report"
  export E2E_M2_GHCR_TOKEN_SOURCE=gh
  local hex="0000000000000000000000000000000000000000000000000000000000000000"
  e2e_runner_preflight() { printf 'status=available\n'; return 0; }
  git() {
    if [[ "$*" == *"branch -r --contains"* ]]; then
      printf '  origin/k3d-manager-v1.34.0\n'
    else
      printf '0123456789abcdef\n'
    fi
  }
  gh() { printf 'gho_TESTTOKEN\n'; }
  STDIN_LOG="$BATS_TEST_TMPDIR/stdin.log"
  ssh() { cat > "$STDIN_LOG"; return 0; }
  run e2e_runner_dispatch "m2" "sha256:${hex}"
  [ "$status" -eq 0 ]
  run bash -c 'grep -F -- "gho_TESTTOKEN" "$1"/dispatch/m2-*.log' "" "$E2E_REPORT_DIR"
  [ "$status" -ne 0 ]
}

@test "dispatch returns the remote exit code when a token is streamed" {
  export E2E_REPORT_DIR="$BATS_TEST_TMPDIR/report"
  export E2E_M2_GHCR_TOKEN_SOURCE=gh
  local hex="0000000000000000000000000000000000000000000000000000000000000000"
  e2e_runner_preflight() { printf 'status=available\n'; return 0; }
  git() {
    if [[ "$*" == *"branch -r --contains"* ]]; then
      printf '  origin/k3d-manager-v1.34.0\n'
    else
      printf '0123456789abcdef\n'
    fi
  }
  gh() { printf 'gho_TESTTOKEN\n'; }
  ssh() { cat >/dev/null; return 7; }
  run e2e_runner_dispatch "m2" "sha256:${hex}"
  [ "$status" -eq 7 ]
}

@test "dispatch sends an empty credential when no token source is available" {
  export E2E_REPORT_DIR="$BATS_TEST_TMPDIR/report"
  export E2E_M2_GHCR_TOKEN_SOURCE=none
  local hex="0000000000000000000000000000000000000000000000000000000000000000"
  e2e_runner_preflight() { printf 'status=available\n'; return 0; }
  git() {
    if [[ "$*" == *"branch -r --contains"* ]]; then
      printf '  origin/k3d-manager-v1.34.0\n'
    else
      printf '0123456789abcdef\n'
    fi
  }
  SSH_LOG="$BATS_TEST_TMPDIR/ssh.log"; STDIN_LOG="$BATS_TEST_TMPDIR/stdin.log"
  ssh() { printf '%s\n' "$*" > "$SSH_LOG"; cat > "$STDIN_LOG"; return 7; }
  run e2e_runner_dispatch "m2" "sha256:${hex}"
  [ "$status" -eq 7 ]
  run cat "$STDIN_LOG"
  [ -z "$output" ]
  run cat "$SSH_LOG"
  [[ "$output" == *"read -r GHCR_PAT"* ]]
}

@test "an empty forwarded credential is treated as absent by the env resolver" {
  run bash -c '
    _info(){ :; }; _warn(){ :; }
    GHCR_PAT="" ; GITHUB_USERNAME=someone
    source scripts/plugins/shopping_cart.sh 2>/dev/null || true
    shopping_cart_load_ghcr_pat_from_env
  '
  [ "$status" -eq 1 ]
}

@test "the token resolver never prints the token value" {
  export E2E_M2_GHCR_TOKEN_SOURCE=env
  export GHCR_PAT=secret-value
  run _e2e_remote_resolve_ghcr_token
  [ "$status" -eq 0 ]
  [ "$output" = "secret-value" ]
  export E2E_M2_GHCR_TOKEN_SOURCE=none
  run _e2e_remote_resolve_ghcr_token
  [ "$status" -eq 1 ]
  [ -z "$output" ]
}

@test "dispatch refuses an unpushed SHA before SSH" {
  export E2E_REPORT_DIR="$BATS_TEST_TMPDIR/report"
  git() {
    if [[ "$*" == *"branch -r --contains"* ]]; then
      return 0
    fi
    printf 'deadbeef\n'
  }
  ssh() { printf 'SSH SHOULD NOT RUN\n' >&2; return 0; }
  run e2e_runner_dispatch "m2"
  [ "$status" -ne 0 ]
  [[ "$output" == *"is not pushed"* ]]
  [[ "$output" != *"SSH SHOULD NOT RUN"* ]]
}

@test "dispatch refuses a malformed runner repository URL" {
  export E2E_M2_REPO_URL="ssh://github.com/wilddog64/k3d-manager.git"
  run e2e_runner_dispatch "m2"
  [ "$status" -ne 0 ]
  [[ "$output" == *"invalid E2E_M2_REPO_URL"* ]]
}

@test "dispatch uses an explicit runner repository override" {
  export E2E_REPORT_DIR="$BATS_TEST_TMPDIR/report"
  export E2E_M2_REPO="/tmp/e2e-owned-runner"
  e2e_runner_preflight() { printf 'status=available\n'; return 0; }
  git() {
    if [[ "$*" == *"branch -r --contains"* ]]; then
      printf '  origin/k3d-manager-v1.34.0\n'
    else
      printf '0123456789abcdef\n'
    fi
  }
  SSH_LOG="$BATS_TEST_TMPDIR/ssh.log"
  ssh() { printf '%s\n' "$*" > "$SSH_LOG"; return 0; }
  run e2e_runner_dispatch "m2"
  [ "$status" -eq 0 ]
  run cat "$SSH_LOG"
  [[ "$output" == *"/tmp/e2e-owned-runner"* ]]
}

@test "dispatch returns the remote exit code unchanged" {
  _prepare_dispatch_fixture
  DISPATCH_SSH_RC=7
  run e2e_runner_dispatch "m2"
  [ "$status" -eq 7 ]
  run cat "$DISPATCH_FIXTURE_LOG"
  [[ "$output" == *"ssh "* ]]
  [[ "$output" == *"lock-release"* ]]
}

@test "publish-back host loads from the operator conf file and env wins" {
  local conf="$BATS_TEST_TMPDIR/e2e-remote.env"
  printf 'E2E_M2_PUBLISH_BACK_HOST=cliang@m4-air.local\n' > "$conf"
  export K3DM_E2E_REMOTE_CONF="$conf"
  E2E_M2_PUBLISH_BACK_HOST=""
  _e2e_remote_load_conf
  [ "$E2E_M2_PUBLISH_BACK_HOST" = "cliang@m4-air.local" ]

  E2E_M2_PUBLISH_BACK_HOST="env-host"
  _e2e_remote_load_conf
  [ "$E2E_M2_PUBLISH_BACK_HOST" = "env-host" ]
}

@test "publish-back conf ignores shell metacharacters and warns when absent" {
  local conf="$BATS_TEST_TMPDIR/e2e-remote.env"
  printf 'E2E_M2_PUBLISH_BACK_HOST=a;rm -rf x\n' > "$conf"
  export K3DM_E2E_REMOTE_CONF="$conf"
  E2E_M2_PUBLISH_BACK_HOST=""
  run _e2e_remote_load_conf
  [ "$status" -eq 0 ]
  [ -z "$E2E_M2_PUBLISH_BACK_HOST" ]
  [[ "$output" == *"will NOT reach the hub/Grafana"* ]]
}

@test "dispatch copies remote result files and preserves a non-zero exit code" {
  export E2E_REPORT_DIR="$BATS_TEST_TMPDIR/report"
  export E2E_M2_REMOTE_REPORT_DIR="/remote/reports"
  export E2E_M2_PUBLISH_BACK_HOST="m4-host"
  e2e_runner_preflight() { printf 'status=available\n'; return 0; }
  _e2e_remote_lock_acquire() { return 0; }
  _e2e_remote_lock_release() { return 0; }
  git() {
    if [[ "$*" == *"branch -r --contains"* ]]; then
      printf '  origin/k3d-manager-v1.34.0\n'
    else
      printf '0123456789abcdef\n'
    fi
  }
  ssh() {
    local cmd="${!#}"
    case "$cmd" in
      *e2e_verify_vcluster*)
        printf 'Summary written to /remote/reports/123-456.json\n'
        return 7
        ;;
      *123-456.failures.json*) printf '[{"status":"failed"}]\n' ;;
      *123-456.json*) printf '{"run_id":"123-456"}\n' ;;
    esac
  }
  run e2e_runner_dispatch "m2"
  [ "$status" -eq 7 ]
  local transcript
  transcript="$(ls "$E2E_REPORT_DIR"/dispatch/m2-*.log)"
  [ -s "${transcript%.log}.summary.json" ]
  [ -s "${transcript%.log}.failures.json" ]
}

@test "make e2e-remote requires RUNNER and wires to the dispatcher" {
  run grep -F -- 'e2e_runner_dispatch $(RUNNER) $(DIGEST)' Makefile
  [ "$status" -eq 0 ]
  run grep -F -- 'usage: make e2e-remote RUNNER=m2' Makefile
  [ "$status" -eq 0 ]
}

# --- Restricted result publication (increment 5) ---------------------------

_valid_payload() {
  local hex="1111111111111111111111111111111111111111111111111111111111111111"
  cat <<JSON
{"run_id":"20260822T010101Z-abc123","tier":"vcluster","runner":"m2",
 "service":"product-catalog","project":"api+flows",
 "candidate_digest":"ghcr.io/wilddog64/product-catalog@sha256:${hex}",
 "passed":42,"total":42,"failed":0,"duration_seconds":12.5,
 "timestamp":"2026-08-22T01:01:01+00:00","commit":"deadbeef",
 "exit_code":0,"phase":"complete","result":"pass"}
JSON
}

@test "publish_build accepts a valid m2 payload and emits a deterministic name" {
  local inf="$BATS_TEST_TMPDIR/in.json" outf="$BATS_TEST_TMPDIR/cm.json"
  _valid_payload > "$inf"
  run _e2e_publish_build "$inf" "$outf"
  [ "$status" -eq 0 ]
  [[ "$output" == *"runner=m2"* ]]
  [[ "$output" == *"result=pass"* ]]
  [[ "$output" == *"service=product-catalog"* ]]
  # deterministic: same run_id -> same resource name
  local n1 n2
  n1="$(sed -n 's/name=\([^ ]*\).*/\1/p' <<<"$output")"
  run _e2e_publish_build "$inf" "$outf"
  n2="$(sed -n 's/name=\([^ ]*\).*/\1/p' <<<"$output")"
  [ "$n1" = "$n2" ]
  run python3 -c 'import json,sys; d=json.load(open(sys.argv[1])); assert d["kind"]=="ConfigMap"; assert d["metadata"]["namespace"]=="platform-ops"; assert d["metadata"]["labels"]["k3dm.k3d.io/e2e-runner"]=="m2"; print("ok")' "$outf"
  [ "$status" -eq 0 ]
}

@test "publish_build accepts a real null-heavy summary (no digest, unparsed results)" {
  local inf="$BATS_TEST_TMPDIR/in.json" outf="$BATS_TEST_TMPDIR/cm.json"
  # Mirrors _e2e_write_summary output when no DIGEST is set and Playwright
  # stats were not parsed: candidate_digest / passed / total / failed /
  # duration_seconds are all JSON null.
  cat > "$inf" <<'JSON'
{"run_id":"20260822T020202Z-def456","tier":"vcluster","runner":"m2",
 "service":"product-catalog","project":"api+flows","candidate_digest":null,
 "passed":null,"total":null,"failed":null,"duration_seconds":null,
 "timestamp":"2026-08-22T02:02:02+00:00","commit":"cafef00d",
 "exit_code":1,"phase":"job","result":"fail"}
JSON
  run _e2e_publish_build "$inf" "$outf"
  [ "$status" -eq 0 ]
  [[ "$output" == *"result=fail"* ]]
  run python3 -c 'import json,sys
d=json.load(open(sys.argv[1]))
e=json.loads(d["data"]["event.json"])
assert e["candidate_digest"]=="", e["candidate_digest"]
assert e["duration_seconds"]=="", e["duration_seconds"]
assert e["total"]=="", e["total"]
assert e["passed"]=="false", e["passed"]
assert e["phase"]=="job", e["phase"]
print("ok")' "$outf"
  [ "$status" -eq 0 ]
}

@test "publish_build rejects the local-m4 runner (local publishes itself)" {
  local inf="$BATS_TEST_TMPDIR/in.json" outf="$BATS_TEST_TMPDIR/cm.json"
  _valid_payload | sed 's/"runner":"m2"/"runner":"local-m4"/' > "$inf"
  run _e2e_publish_build "$inf" "$outf"
  [ "$status" -ne 0 ]
  [[ "$output" == *"not permitted"* ]]
}

@test "publish_build rejects unexpected keys (namespace/kubeconfig/labels injection)" {
  local inf="$BATS_TEST_TMPDIR/in.json" outf="$BATS_TEST_TMPDIR/cm.json"
  local hex="1111111111111111111111111111111111111111111111111111111111111111"
  local base
  base='"run_id":"r1","tier":"vcluster","runner":"m2","service":"product-catalog","project":"p","candidate_digest":"","duration_seconds":1,"timestamp":"2026-08-22T01:01:01Z","exit_code":0,"phase":"complete","result":"pass"'
  for bad in '"namespace":"kube-system"' '"kubeconfig":"/etc/x"' '"labels":{"a":"b"}'; do
    printf '{%s,%s}\n' "$base" "$bad" > "$inf"
    run _e2e_publish_build "$inf" "$outf"
    [ "$status" -ne 0 ]
    [[ "$output" == *"unexpected keys"* ]]
  done
}

@test "publish_build rejects missing required fields" {
  local inf="$BATS_TEST_TMPDIR/in.json" outf="$BATS_TEST_TMPDIR/cm.json"
  _valid_payload | sed 's/"run_id":"[^"]*",//' > "$inf"
  run _e2e_publish_build "$inf" "$outf"
  [ "$status" -ne 0 ]
  [[ "$output" == *"missing required"* ]]
}

@test "publish_build rejects a malformed digest and a bad exit code" {
  local inf="$BATS_TEST_TMPDIR/in.json" outf="$BATS_TEST_TMPDIR/cm.json"
  _valid_payload | sed 's#ghcr.io/wilddog64/product-catalog@sha256:[0-9a-f]*#sha256:nope#' > "$inf"
  run _e2e_publish_build "$inf" "$outf"
  [ "$status" -ne 0 ]
  _valid_payload | sed 's/"exit_code":0/"exit_code":999/' > "$inf"
  run _e2e_publish_build "$inf" "$outf"
  [ "$status" -ne 0 ]
}

@test "publish_build rejects an invalid result value" {
  local inf="$BATS_TEST_TMPDIR/in.json" outf="$BATS_TEST_TMPDIR/cm.json"
  _valid_payload | sed 's/"result":"pass"/"result":"maybe"/' > "$inf"
  run _e2e_publish_build "$inf" "$outf"
  [ "$status" -ne 0 ]
}

@test "publish_build rejects non-JSON payloads" {
  local inf="$BATS_TEST_TMPDIR/in.json" outf="$BATS_TEST_TMPDIR/cm.json"
  printf 'not json at all' > "$inf"
  run _e2e_publish_build "$inf" "$outf"
  [ "$status" -ne 0 ]
}

@test "e2e_result_publish applies to the hub context and audits the outcome" {
  export E2E_REPORT_DIR="$BATS_TEST_TMPDIR/report"
  export E2E_PUBLISH_AUDIT_LOG="$BATS_TEST_TMPDIR/audit.log"
  run e2e_result_publish <<<"$(_valid_payload)"
  [ "$status" -eq 0 ]
  run cat "$KUBECTL_LOG"
  [[ "$output" == *"--context k3d-k3d-cluster"* ]]
  [[ "$output" == *"-n platform-ops apply -f"* ]]
  run cat "$E2E_PUBLISH_AUDIT_LOG"
  [[ "$output" == *"outcome=applied"* ]]
  [[ "$output" == *"runner=m2"* ]]
  [[ "$output" != *"sha256:"* ]]
}

@test "e2e_result_publish rejects an empty stdin payload" {
  export E2E_REPORT_DIR="$BATS_TEST_TMPDIR/report"
  export E2E_PUBLISH_AUDIT_LOG="$BATS_TEST_TMPDIR/audit.log"
  run e2e_result_publish <<<""
  [ "$status" -ne 0 ]
  run cat "$E2E_PUBLISH_AUDIT_LOG"
  [[ "$output" == *"outcome=rejected"* ]]
}

@test "e2e_result_publish rejects a bad payload and does not apply" {
  export E2E_REPORT_DIR="$BATS_TEST_TMPDIR/report"
  export E2E_PUBLISH_AUDIT_LOG="$BATS_TEST_TMPDIR/audit.log"
  run e2e_result_publish <<<'{"runner":"m2"}'
  [ "$status" -ne 0 ]
  run cat "$KUBECTL_LOG"
  [[ "$output" != *"apply -f"* ]]
  run cat "$E2E_PUBLISH_AUDIT_LOG"
  [[ "$output" == *"outcome=rejected"* ]]
}

@test "publisher install builds a restricted forced-command authorized_keys entry" {
  export HOME="$BATS_TEST_TMPDIR/home"
  mkdir -p "$HOME"
  unset E2E_PUBLISH_FROM
  local pub="$BATS_TEST_TMPDIR/m2.pub"
  echo "ssh-ed25519 AAAAC3NzaC1fakekeymaterial m2-runner" > "$pub"
  run e2e_result_publisher_install "$pub"
  [ "$status" -eq 0 ]
  run cat "$HOME/.ssh/authorized_keys"
  [[ "$output" != *'from='* ]]
  [[ "$output" == *'command="'* ]]
  [[ "$output" == *"e2e_result_publish"* ]]
  [[ "$output" == *"restrict"* ]]
  [[ "$output" == *"no-pty"* ]]
  [[ "$output" == *"e2e-m2-publisher"* ]]
  # idempotent: a second install does not duplicate the entry
  run e2e_result_publisher_install "$pub"
  [ "$status" -eq 0 ]
  run grep -c "e2e-m2-publisher" "$HOME/.ssh/authorized_keys"
  [ "$output" -eq 1 ]

  export HOME="$BATS_TEST_TMPDIR/pinned-home"
  mkdir -p "$HOME"
  export E2E_PUBLISH_FROM="192.168.39.0/24"
  run e2e_result_publisher_install "$pub"
  [ "$status" -eq 0 ]
  run cat "$HOME/.ssh/authorized_keys"
  [[ "$output" == 'from="192.168.39.0/24",command='* ]]
}

@test "publisher install refuses a non-key file" {
  export HOME="$BATS_TEST_TMPDIR/home2"
  mkdir -p "$HOME"
  echo "this is not a key" > "$BATS_TEST_TMPDIR/notkey"
  run e2e_result_publisher_install "$BATS_TEST_TMPDIR/notkey"
  [ "$status" -ne 0 ]
}

@test "remote path never exfiltrates M4 kubeconfig, Vault, or Cloudflare secrets" {
  local f="scripts/plugins/e2e_remote.sh"
  run grep -nE '\b(scp|rsync)\b' "$f"; [ "$status" -ne 0 ]
  run grep -niE 'VAULT_TOKEN|cloudflare|CF_API' "$f"; [ "$status" -ne 0 ]
  # ignore comment lines — the file documents that we do NOT weaken host checks
  run bash -c "grep -vE '^[[:space:]]*#' '$f' | grep -nE 'StrictHostKeyChecking=no|UserKnownHostsFile'"
  [ "$status" -ne 0 ]
  # the M4 publish kubeconfig must only ever be used M4-side, never pushed to M2
  run grep -nE '_e2e_remote_ssh.*E2E_PUBLISH_KUBECONFIG' "$f"; [ "$status" -ne 0 ]
  run grep -nE 'remote=.*GHCR_PAT=' "$f"; [ "$status" -ne 0 ]
}

# --- Failure behavior and operations (increment 6) -------------------------

@test "public failure/ops functions are dispatchable (no leading underscore)" {
  for fn in e2e_runner_publish_back e2e_runner_publish_replay \
            e2e_runner_replay e2e_runner_republish e2e_runner_unlock e2e_runner_health; do
    run declare -f "$fn"
    [ "$status" -eq 0 ]
    [[ "$fn" != _* ]]
  done
}

@test "lock token carries only owner/pid/ts and no shell metacharacters" {
  run _e2e_lock_token
  [ "$status" -eq 0 ]
  [[ "$output" =~ ^owner=[^[:space:]\;\|\&\$\`]+\ pid=[0-9]+\ ts=[0-9]+$ ]]
}

@test "the runner lock is a directory (atomic mkdir), probed with -e" {
  local f="scripts/plugins/e2e_remote.sh"
  run grep -E 'mkdir .*\$\{E2E_M2_LOCK\}' "$f"; [ "$status" -eq 0 ]
  run grep -F -- 'if [ -e "${E2E_M2_LOCK}" ]; then echo lock=1' "$f"; [ "$status" -eq 0 ]
  # the old plain-file probe must be gone
  run grep -F -- 'if [ -f "${E2E_M2_LOCK}" ]; then echo lock=1' "$f"; [ "$status" -ne 0 ]
}

@test "lock acquire records the owner token via mkdir + meta" {
  SSHLOG="$BATS_TEST_TMPDIR/ssh.log"; : > "$SSHLOG"
  _e2e_remote_ssh() { echo "$*" >> "$SSHLOG"; return 0; }
  run _e2e_remote_lock_acquire "owner=m4 pid=1 ts=1"
  [ "$status" -eq 0 ]
  run cat "$SSHLOG"
  [[ "$output" == *"mkdir"* ]]
  [[ "$output" == *'${E2E_M2_LOCK}'* ]] || [[ "$output" == *"/meta"* ]]
  [[ "$output" == *"owner=m4 pid=1 ts=1"* ]]
}

@test "lock release only removes when the owner meta matches (never blind rm)" {
  SSHLOG="$BATS_TEST_TMPDIR/ssh.log"; : > "$SSHLOG"
  _e2e_remote_ssh() { echo "$*" >> "$SSHLOG"; return 0; }
  run _e2e_remote_lock_release "owner=m4 pid=1 ts=1"
  [ "$status" -eq 0 ]
  run cat "$SSHLOG"
  [[ "$output" == *"grep -qxF"* ]]
  [[ "$output" == *"owner=m4 pid=1 ts=1"* ]]
  [[ "$output" == *"rm -rf"* ]]
}

@test "dispatch refuses and never falls back locally when the lock is held" {
  _prepare_dispatch_fixture
  DISPATCH_LOCK_RC=1
  run e2e_runner_dispatch "m2"
  [ "$status" -ne 0 ]
  [[ "$output" == *"busy (lock held)"* ]]
  [[ "$output" == *"no local fallback"* ]]
  run cat "$DISPATCH_FIXTURE_LOG"
  [[ "$output" == *"preflight"* ]]
  [[ "$output" == *"remote-helper mkdir "* ]]
  [[ "$output" == *"remote-helper cat "* ]]
  [[ "$output" != *$'\nssh '* ]]
  [[ "$output" != *"credential-resolver"* ]]
  [[ "$output" != *"copy-results"* ]]
  [[ "$output" != *"scp "* ]]
  [[ "$output" != *"e2e_verify_vcluster"* ]]
}

@test "dispatch chains publish-back after E2E and returns zero after lock release" {
  _prepare_dispatch_fixture
  run e2e_runner_dispatch "m2"
  [ "$status" -eq 0 ]
  run cat "$DISPATCH_FIXTURE_LOG"
  [[ "$output" == *"e2e_verify_vcluster"* ]]
  [[ "$output" == *"e2e_runner_publish_back"* ]]
  [[ "$output" == *"e2e_verify_vcluster "*'rc=$?;'*'e2e_runner_publish_back $rc || true; exit $rc'* ]]
  [[ "$output" == *"credential-resolver"* ]]
  [[ "$output" == *"copy-results"* ]]
  [[ "$output" == *"lock-release"* ]]
  [[ "$output" != *"scp "* ]]
}

@test "dispatch preserves a nonzero SSH exit after tee and failed result copy" {
  _prepare_dispatch_fixture
  DISPATCH_SSH_RC=23
  run e2e_runner_dispatch "m2"
  [ "$status" -eq 23 ]
  run cat "$DISPATCH_FIXTURE_LOG"
  [[ "$output" == *"ssh "*"e2e_verify_vcluster"* ]]
  [[ "$output" == *"e2e_runner_publish_back"* ]]
  [[ "$output" == *"e2e_verify_vcluster "*'rc=$?;'*'e2e_runner_publish_back $rc || true; exit $rc'* ]]
  [[ "$output" == *"copy-results"* ]]
  [[ "$output" == *"lock-release"* ]]
}

@test "newest_summary returns the latest run json and skips retention markers" {
  export E2E_REPORT_DIR="$BATS_TEST_TMPDIR/report"; mkdir -p "$E2E_REPORT_DIR"
  : > "$E2E_REPORT_DIR/a.json";        touch -t 202601010000 "$E2E_REPORT_DIR/a.json"
  : > "$E2E_REPORT_DIR/b.json";        touch -t 202601020000 "$E2E_REPORT_DIR/b.json"
  : > "$E2E_REPORT_DIR/c.publication_pending.json"; touch -t 202601030000 "$E2E_REPORT_DIR/c.publication_pending.json"
  : > "$E2E_REPORT_DIR/d.published.json";           touch -t 202601040000 "$E2E_REPORT_DIR/d.published.json"
  : > "$E2E_REPORT_DIR/e.failures.json";            touch -t 202601050000 "$E2E_REPORT_DIR/e.failures.json"
  run _e2e_newest_summary
  [ "$status" -eq 0 ]
  [[ "$output" == *"/b.json" ]]
}

@test "synth_summary writes a schema-valid failed summary carrying the exit code" {
  export E2E_REPORT_DIR="$BATS_TEST_TMPDIR/report"; mkdir -p "$E2E_REPORT_DIR"
  run _e2e_synth_summary 3
  [ "$status" -eq 0 ]
  local f="$output"
  [ -s "$f" ]
  run python3 -c 'import json,sys
d=json.load(open(sys.argv[1]))
assert d["tier"]=="vcluster", d["tier"]
assert d["result"]=="fail", d["result"]
assert d["exit_code"]==3, d["exit_code"]
for k in ("run_id","runner","service","candidate_digest","passed","total","failed","duration_seconds","timestamp","commit","phase"):
    assert k in d, k
print("ok")' "$f"
  [ "$status" -eq 0 ]
}

@test "synth_summary clamps an out-of-range exit code" {
  export E2E_REPORT_DIR="$BATS_TEST_TMPDIR/report"; mkdir -p "$E2E_REPORT_DIR"
  run _e2e_synth_summary 999
  [ "$status" -eq 0 ]
  run python3 -c 'import json,sys; d=json.load(open(sys.argv[1])); assert d["exit_code"]==1, d["exit_code"]; print("ok")' "$output"
  [ "$status" -eq 0 ]
}

@test "publish_back_push fails when no M4 target is configured" {
  E2E_PUBLISH_BACK_HOST=""
  echo '{}' > "$BATS_TEST_TMPDIR/r.json"
  run _e2e_publish_back_push "$BATS_TEST_TMPDIR/r.json"
  [ "$status" -ne 0 ]
}

@test "publish_back_push uses the dedicated key and streams the file over stdin" {
  # Consumed indirectly by the sourced publish-back helper.
  # shellcheck disable=SC2034
  E2E_PUBLISH_BACK_HOST="m4host"
  # Consumed indirectly by the sourced publish-back helper.
  # shellcheck disable=SC2034
  E2E_PUBLISH_BACK_KEY="$BATS_TEST_TMPDIR/e2e-m4-publisher"
  : > "$E2E_PUBLISH_BACK_KEY"
  SSH_LOG="$BATS_TEST_TMPDIR/ssh.log"; STDIN_LOG="$BATS_TEST_TMPDIR/stdin.log"
  ssh() { printf '%s\n' "$@" > "$SSH_LOG"; cat > "$STDIN_LOG"; return 0; }
  printf 'PAYLOAD-BODY' > "$BATS_TEST_TMPDIR/r.json"
  run _e2e_publish_back_push "$BATS_TEST_TMPDIR/r.json"
  [ "$status" -eq 0 ]
  local -a argv
  read_lines "$SSH_LOG" argv
  local sep=-1 i
  for ((i=0; i<${#argv[@]}; i++)); do [[ "${argv[$i]}" == -- ]] && sep=$i; done
  [ "${argv[0]}" = "-F" ]; [ "${argv[1]}" = "/dev/null" ]
  [ "${argv[2]}" = "-i" ]; [ "${argv[3]}" = "$E2E_PUBLISH_BACK_KEY" ]
  [ "${argv[4]}" = "-o" ]; [ "${argv[5]}" = "AddressFamily=inet" ]
  [ "${argv[6]}" = "-o" ]; [ "${argv[7]}" = "IdentitiesOnly=yes" ]
  [ "${argv[8]}" = "-o" ]; [ "${argv[9]}" = "IdentityAgent=none" ]
  [ "$sep" -gt 9 ]; [ "${argv[$((sep+1))]}" = "m4host" ]; [ "${argv[$((sep+2))]}" = "false" ]
  run cat "$STDIN_LOG"
  [ "$output" = "PAYLOAD-BODY" ]
}

@test "publish_back refuses empty, missing, directory, and unreadable keys before ssh" {
  E2E_PUBLISH_BACK_HOST=m4host
  SSH_CALLED="$BATS_TEST_TMPDIR/ssh-called"; : > "$SSH_CALLED"
  ssh() { echo called >> "$SSH_CALLED"; }
  printf '{}' > "$BATS_TEST_TMPDIR/payload.json"
  for key in '' "$BATS_TEST_TMPDIR/missing" "$BATS_TEST_TMPDIR/keydir"; do
    [ "$key" = '' ] || { [ "$key" = "$BATS_TEST_TMPDIR/keydir" ] && mkdir -p "$key"; }
    E2E_PUBLISH_BACK_KEY="$key"
    if _e2e_publish_back_push "$BATS_TEST_TMPDIR/payload.json"; then status=0; else status=$?; fi
    [ "$status" -ne 0 ]
    [ ! -s "$SSH_CALLED" ]
  done
  if [ "$(id -u)" -ne 0 ]; then
    : > "$BATS_TEST_TMPDIR/unreadable"; chmod 000 "$BATS_TEST_TMPDIR/unreadable"
    E2E_PUBLISH_BACK_KEY="$BATS_TEST_TMPDIR/unreadable"
    if _e2e_publish_back_push "$BATS_TEST_TMPDIR/payload.json"; then status=0; else status=$?; fi
    [ "$status" -ne 0 ]
    [ ! -s "$SSH_CALLED" ]
  fi
}

@test "publish_back ssh -G excludes agent and config identities, with positive control" {
  local key="$BATS_TEST_TMPDIR/publisher" extra="$BATS_TEST_TMPDIR/extra" log="$BATS_TEST_TMPDIR/argv"
  : > "$key"; : > "$extra"
  E2E_PUBLISH_BACK_HOST=m4host; E2E_PUBLISH_BACK_KEY="$key"
  SSH_AUTH_SOCK="$BATS_TEST_TMPDIR/dummy-agent"; export SSH_AUTH_SOCK
  ssh() { printf '%s\n' "$@" > "$log"; }
  printf '{}' > "$BATS_TEST_TMPDIR/payload.json"
  run _e2e_publish_back_push "$BATS_TEST_TMPDIR/payload.json"
  [ "$status" -eq 0 ]
  local -a argv
  read_lines "$log" argv
  run command ssh -G "${argv[@]}"
  [ "$status" -eq 0 ]
  [[ "$output" == *$'identitiesonly yes'* ]]
  [[ "$output" == *$'identityagent none'* ]]
  [ "$(printf '%s\n' "$output" | grep -c '^identityfile ')" -eq 1 ]
  [[ "$output" == *"identityfile $key"* ]]

  printf 'Host *\n  IdentityFile %s\n' "$extra" > "$BATS_TEST_TMPDIR/ssh_config"
  run command ssh -G -F "$BATS_TEST_TMPDIR/ssh_config" -i "$key" -o AddressFamily=inet m4host
  [ "$status" -eq 0 ]
  [[ "$output" == *$'identitiesonly no'* ]]
  [[ "$output" != *$'identityagent none'* ]]
  [ "$(printf '%s\n' "$output" | grep -c '^identityfile ')" -eq 2 ]
}

@test "publish_back synthesizes a summary when the run left none, and returns 0" {
  export E2E_REPORT_DIR="$BATS_TEST_TMPDIR/report"; mkdir -p "$E2E_REPORT_DIR"
  PUSH_LOG="$BATS_TEST_TMPDIR/push.log"
  _e2e_publish_back_push() { echo "$1" > "$PUSH_LOG"; return 0; }
  run e2e_runner_publish_back 2
  [ "$status" -eq 0 ]
  run cat "$PUSH_LOG"
  [[ "$output" == *"/synth-"* ]]
}

@test "publish_back retains a publication_pending marker when M4 is unavailable" {
  export E2E_REPORT_DIR="$BATS_TEST_TMPDIR/report"; mkdir -p "$E2E_REPORT_DIR"
  printf '{"run_id":"x"}' > "$E2E_REPORT_DIR/run.json"
  _e2e_publish_back_push() { return 1; }
  run e2e_runner_publish_back 0
  [ "$status" -eq 0 ]
  run bash -c 'ls "$1"/*.publication_pending.json' "" "$E2E_REPORT_DIR"
  [ "$status" -eq 0 ]
}

@test "publish_replay pushes retained results and renames them published, idempotently" {
  export E2E_REPORT_DIR="$BATS_TEST_TMPDIR/report"; mkdir -p "$E2E_REPORT_DIR"
  printf '{}' > "$E2E_REPORT_DIR/one.publication_pending.json"
  printf '{}' > "$E2E_REPORT_DIR/two.publication_pending.json"
  _e2e_publish_back_push() { return 0; }
  run e2e_runner_publish_replay
  [ "$status" -eq 0 ]
  run bash -c 'ls "$1"/*.publication_pending.json 2>/dev/null' "" "$E2E_REPORT_DIR"
  [ "$status" -ne 0 ]
  run bash -c 'ls "$1"/*.published.json' "" "$E2E_REPORT_DIR"
  [ "$status" -eq 0 ]
}

@test "publish_replay reports still-pending (non-zero) when a push fails" {
  export E2E_REPORT_DIR="$BATS_TEST_TMPDIR/report"; mkdir -p "$E2E_REPORT_DIR"
  printf '{}' > "$E2E_REPORT_DIR/one.publication_pending.json"
  _e2e_publish_back_push() { return 1; }
  run e2e_runner_publish_replay
  [ "$status" -ne 0 ]
  [[ "$output" == *"still_pending=1"* ]]
}

@test "M4 replay enforces the allowlist and the reachability guard" {
  _e2e_remote_load_conf() { :; }
  _e2e_valid_repo_url() { return 0; }
  git() { case "$*" in *'rev-parse HEAD'*) echo abcdef12;; *'branch -r --contains'*) echo origin/main;; *) return 1;; esac; }
  run e2e_runner_replay "local-m4"
  [ "$status" -ne 0 ]
  [[ "$output" == *"not in allowlist"* ]]

  _e2e_remote_ssh() { return 1; }
  run e2e_runner_replay "m2"
  [ "$status" -ne 0 ]
  [[ "$output" == *"unreachable"* ]]
}

@test "M4 replay drives the remote publish_replay when the runner is reachable" {
  _e2e_remote_load_conf() { :; }
  _e2e_valid_repo_url() { return 0; }
  E2E_M2_REPO_URL=https://example.invalid/repo.git
  E2E_M2_REPO=/runner/repo; E2E_M2_LOCK=/runner/lock
  E2E_M2_REMOTE_REPORT_DIR=/runner/reports; E2E_M2_PUBLISH_BACK_HOST=m4; E2E_M2_PUBLISH_BACK_KEY=/key
  git() { case "$*" in *'rev-parse HEAD'*) echo abcdef12;; *'branch -r --contains'*) echo origin/main;; *) return 1;; esac; }
  SSHLOG="$BATS_TEST_TMPDIR/ssh.log"; : > "$SSHLOG"
  _e2e_remote_ssh() { echo "$*" >> "$SSHLOG"; return 0; }
  run e2e_runner_replay "m2"
  [ "$status" -eq 0 ]
  run cat "$SSHLOG"
  [[ "$output" == *"e2e_runner_publish_replay"* ]]
  [[ "$output" == *'runner lock held; refusing replay'* ]]
  [[ "$output" == *'fetch --quiet origin'* ]]
  [[ "$output" == *'checkout --force --detach abcdef12'* ]]
  [[ "$output" == *'runner source pinned to abcdef12'* ]]
}

@test "replay refuses unpushed HEAD and invalid URL before SSH" {
  _e2e_remote_load_conf() { :; }; E2E_M2_REPO_URL=https://github.com/example/repo.git
  git() { case "$*" in *'rev-parse HEAD'*) echo abcdef12;; *'branch -r --contains'*) echo '';; *) return 1;; esac; }
  SSH_CALLED="$BATS_TEST_TMPDIR/replay-ssh-called"; : > "$SSH_CALLED"
  _e2e_remote_ssh() { echo called >> "$SSH_CALLED"; return 0; }
  run e2e_runner_replay m2
  [ "$status" -ne 0 ]; [ ! -s "$SSH_CALLED" ]; [[ "$output" == *"not pushed"* ]]
  _e2e_valid_repo_url() { return 1; }
  run e2e_runner_replay m2
  [ "$status" -ne 0 ]; [ ! -s "$SSH_CALLED" ]; [[ "$output" == *"invalid E2E_M2_REPO_URL"* ]]
}

@test "M4 republish keeps the newest result per service and tier in run order" {
  local fixture="$BATS_TEST_TMPDIR/remote"; mkdir -p "$fixture"
  printf '%s\n' '{"run_id":"1-1","service":"product-catalog","tier":"vcluster","timestamp":"2026-10-14T01:00:00Z"}' > "$fixture/1-1.json"
  printf '%s\n' '{"run_id":"2-2","service":"basket","tier":"vcluster","timestamp":"2026-10-14T02:00:00Z"}' > "$fixture/2-2.json"
  printf '%s\n' '{"run_id":"3-3","service":"product-catalog","tier":"vcluster","timestamp":"2026-10-14T03:00:00Z"}' > "$fixture/3-3.json"
  printf '%s\n' '{"run_id":"4-4","service":"product-catalog","tier":"vcluster"}' > "$fixture/4-4.json"
  printf '%s\n' '{}' > "$fixture/5-5.failures.json"
  printf '%s\n' '{}' > "$fixture/6-6.publication_pending.json"
  printf '%s\n' 'not json' > "$fixture/7-7.json"
  PUBLISH_LOG="$BATS_TEST_TMPDIR/published.log"; : > "$PUBLISH_LOG"
  local calls=0
  _e2e_remote_ssh() {
    calls=$((calls + 1))
    if [ "$calls" -eq 1 ]; then return 0; fi
    (cd "$fixture" && tar -cf - -- *.json)
  }
  e2e_result_publish() {
    python3 -c 'import json,sys; print(json.load(sys.stdin)["run_id"])' >> "$PUBLISH_LOG"
  }
  run e2e_runner_republish m2
  [ "$status" -eq 0 ]
  [ "$(cat "$PUBLISH_LOG")" = $'2-2\n3-3' ]
  [[ "$output" == *"published=2 failed=0 skipped=2"* ]]
}

@test "M4 republish continues after a publish failure" {
  local fixture="$BATS_TEST_TMPDIR/remote"; mkdir -p "$fixture"
  printf '%s\n' '{"run_id":"1-1","service":"basket","tier":"vcluster","timestamp":"2026-10-14T01:00:00Z"}' > "$fixture/1-1.json"
  printf '%s\n' '{"run_id":"2-2","service":"product-catalog","tier":"vcluster","timestamp":"2026-10-14T02:00:00Z"}' > "$fixture/2-2.json"
  PUBLISH_LOG="$BATS_TEST_TMPDIR/published.log"; : > "$PUBLISH_LOG"
  local calls=0
  _e2e_remote_ssh() {
    calls=$((calls + 1))
    if [ "$calls" -eq 1 ]; then return 0; fi
    (cd "$fixture" && tar -cf - -- *.json)
  }
  e2e_result_publish() {
    local run_id; run_id="$(python3 -c 'import json,sys; print(json.load(sys.stdin)["run_id"])')"
    echo "$run_id" >> "$PUBLISH_LOG"
    [ "$run_id" != "1-1" ]
  }
  run e2e_runner_republish m2
  [ "$status" -ne 0 ]
  [ "$(cat "$PUBLISH_LOG")" = $'1-1\n2-2' ]
  [[ "$output" == *"published=1 failed=1 skipped=0"* ]]
}

@test "M4 republish treats a failed fetch as nothing to do" {
  local calls=0
  _e2e_remote_ssh() {
    calls=$((calls + 1))
    [ "$calls" -eq 1 ] && return 0
    return 1
  }
  e2e_result_publish() { fail "publish must not run"; }
  run e2e_runner_republish m2
  [ "$status" -eq 0 ]
  [[ "$output" == *"nothing to republish"* ]]
}

@test "M4 republish enforces the allowlist and reachability guard" {
  run e2e_runner_republish local-m4
  [ "$status" -ne 0 ]
  [[ "$output" == *"not in allowlist"* ]]

  _e2e_remote_ssh() { return 1; }
  run e2e_runner_republish m2
  [ "$status" -ne 0 ]
  [[ "$output" == *"unreachable"* ]]
}

@test "unlock reports nothing to clear when no lock is present" {
  _e2e_remote_ssh() { echo "age=-1"; return 0; }
  run e2e_runner_unlock "m2"
  [ "$status" -eq 0 ]
  [[ "$output" == *"nothing to clear"* ]]
}

@test "unlock refuses while an E2E run is still active" {
  _e2e_remote_ssh() { printf 'age=99999\nrunning=1\n'; return 0; }
  run e2e_runner_unlock "m2"
  [ "$status" -ne 0 ]
  [[ "$output" == *"still active"* ]]
}

@test "unlock refuses a fresh (not-yet-stale) lock" {
  export E2E_M2_LOCK_MAX_AGE=7200
  _e2e_remote_ssh() { printf 'age=10\nrunning=0\n'; return 0; }
  run e2e_runner_unlock "m2"
  [ "$status" -ne 0 ]
  [[ "$output" == *"not yet stale"* ]]
}

@test "unlock clears a stale lock past the max age with no live run" {
  export E2E_M2_LOCK_MAX_AGE=7200
  _e2e_remote_ssh() { printf 'age=8000\nrunning=0\n'; return 0; }
  run e2e_runner_unlock "m2"
  [ "$status" -eq 0 ]
  [[ "$output" == *"cleared stale lock"* ]]
}

@test "unlock enforces the allowlist" {
  run e2e_runner_unlock "local-m4"
  [ "$status" -ne 0 ]
  [[ "$output" == *"not in allowlist"* ]]
}

@test "health reports a hub outage as critical, distinct from runner state" {
  # Consumed indirectly by the shared _kubectl mock.
  # shellcheck disable=SC2034
  KUBECTL_EXIT_CODES=(1)
  e2e_runner_status() { printf 'status=available\n'; }
  run e2e_runner_health
  [ "$status" -ne 0 ]
  [[ "$output" == *"hub=unreachable"* ]]
  [[ "$output" == *"severity=critical"* ]]
}

@test "health is ok when the hub is up and the runner is available" {
  e2e_runner_status() { printf 'status=available\n'; }
  run e2e_runner_health
  [ "$status" -eq 0 ]
  [[ "$output" == *"hub=ok"* ]]
  [[ "$output" == *"runner_status=available"* ]]
  [[ "$output" == *"severity=ok"* ]]
}

@test "an unavailable runner is a warning, but critical when a run was requested" {
  e2e_runner_status() { printf 'status=busy\n'; }
  run e2e_runner_health
  [ "$status" -eq 0 ]
  [[ "$output" == *"severity=warning"* ]]

  E2E_RUN_REQUESTED=1 run e2e_runner_health
  [ "$status" -ne 0 ]
  [[ "$output" == *"severity=critical"* ]]
}

@test "the failure path never auto-restarts OrbStack, deletes a cluster, or blind-clears the lock" {
  local f="scripts/plugins/e2e_remote.sh"
  # we never delete a k3d cluster anywhere in this module
  run grep -nE 'k3d cluster (delete|rm)' "$f"; [ "$status" -ne 0 ]
  # the only rm of the runner lock lives behind the ownership/age guards
  run bash -c "grep -nE 'rm -rf .*E2E_M2_LOCK' '$f' | wc -l | tr -d ' '"
  [ "$output" -le 2 ]
}

@test "make targets wire the failure/ops entry points" {
  run grep -F -- 'e2e_runner_health $(RUNNER)' Makefile
  [ "$status" -eq 0 ]
  run grep -F -- 'e2e_runner_replay $(RUNNER)' Makefile
  [ "$status" -eq 0 ]
  run grep -F -- 'e2e_runner_unlock $(RUNNER)' Makefile
  [ "$status" -eq 0 ]
}
