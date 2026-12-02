#!/usr/bin/env bats
bats_require_minimum_version 1.5.0

REPO_ROOT="$(cd "${BATS_TEST_DIRNAME}/../../.." && pwd)"

@test "system overrides: failure handler redacts inline VAULT_TOKEN commands" {
  source "${REPO_ROOT}/scripts/lib/system.sh"
  source "${REPO_ROOT}/scripts/lib/system_overrides.sh"

  _err() {
    printf '%s\n' "$*" >&2
    return 1
  }

  run _run_command_handle_failure "kubectl" 2 0 1 env "VAULT_TOKEN=hvs.secret" vault status
  [ "${status}" -eq 2 ]
  [ -z "${output}" ]
}

@test "system overrides: docker password forms are redacted from failures" {
  source "${REPO_ROOT}/scripts/lib/system.sh"
  source "${REPO_ROOT}/scripts/lib/system_overrides.sh"
  _err() { printf '%s\n' "$*" >&2; return 1; }

  local flag='--docker''-password'
  run --separate-stderr _run_command_handle_failure kubectl 2 0 0 "${flag}=EQUALS-SENTINEL"
  [ "$status" -eq 1 ]
  [[ "$stderr" != *EQUALS-SENTINEL* ]]
  [[ "$output" != *EQUALS-SENTINEL* ]]

  run --separate-stderr _run_command_handle_failure kubectl 2 0 0 "$flag" SPACE-SENTINEL
  [ "$status" -eq 1 ]
  [[ "$stderr" != *SPACE-SENTINEL* ]]
  [[ "$output" != *SPACE-SENTINEL* ]]
}

@test "system overrides: ordinary failure arguments remain visible" {
  source "${REPO_ROOT}/scripts/lib/system.sh"
  source "${REPO_ROOT}/scripts/lib/system_overrides.sh"
  _err() { printf '%s\n' "$*" >&2; return 1; }

  run _run_command_handle_failure kubectl 2 0 0 get pods
  [ "$status" -eq 1 ]
  [[ "$output" == *"get pods"* ]]
}
