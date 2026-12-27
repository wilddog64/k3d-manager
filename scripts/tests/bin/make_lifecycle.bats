#!/usr/bin/env bats

MAKEFILE="${BATS_TEST_DIRNAME}/../../../Makefile"

_up_fixture() {
  UP_ROOT="$BATS_TEST_TMPDIR/up"
  export UP_LOG="$BATS_TEST_TMPDIR/up.log"
  mkdir -p "$UP_ROOT/bin"
  : > "$UP_LOG"
  cp "$MAKEFILE" "$UP_ROOT/Makefile"
  printf '\nobservability platform-ops install-hub-pushgateway-port-forward:\n\t@echo $@ >> "$(UP_LOG)"\n' > "$UP_ROOT/stub.mk"
  for name in cluster-up hub-up k3dm-require-role; do
    printf '#!/bin/sh\necho %s >> "$UP_LOG"\n' "$name" > "$UP_ROOT/bin/$name"
    chmod +x "$UP_ROOT/bin/$name"
  done
  [ "$(cd "$UP_ROOT" && pwd -P)" != "$(cd "$BATS_TEST_DIRNAME/../../.." && pwd -P)" ]
}

_fixture_up() {
  env -u DRY_RUN -u K3DM_DEPLOY_DRY_RUN MAKEFILES= make -C "$UP_ROOT" -f Makefile -f stub.mk "MAKE=make -f Makefile -f stub.mk" up "$@"
}

@test "HD-E4 make up runs the follow-up steps, and a dry run skips all of them" {
  _up_fixture
  for provider in k3s-aws k3d; do
    : > "$UP_LOG"
    run _fixture_up "CLUSTER_PROVIDER=$provider"
    [ "$status" -eq 0 ]
    grep -qx observability "$UP_LOG"
    grep -qx platform-ops "$UP_LOG"
    [[ "$output" != *'skipped'* ]] || false
    for flag in DRY_RUN=1 K3DM_DEPLOY_DRY_RUN=1; do
      : > "$UP_LOG"
      run _fixture_up "CLUSTER_PROVIDER=$provider" "$flag"
      [ "$status" -eq 0 ]
      grep -Eq '^(cluster-up|hub-up)$' "$UP_LOG"
      [ "$(grep -Ec '^(observability|platform-ops|install-)' "$UP_LOG" || true)" -eq 0 ]
      [[ "$output" == *'[make] DRY_RUN: observability and platform-ops skipped'* ]] || false
    done
  done
}

@test "make help advertises guarded stale cleanup" {
  run make help
  [ "$status" -eq 0 ]
  [[ "$output" == *"make cleanup-stale-sandbox"* ]]
  [[ "$output" == *"make cleanup-stale-clusters"* ]]
  [[ "$output" == *"make cleanup-stale-resources"* ]]
  [[ "$output" == *"CLEANUP_STALE=1"* ]]
}

@test "make down gates stale cleanup behind CLEANUP_STALE" {
  run make -pn
  [ "$status" -eq 0 ]
  [[ "$output" == *"CLEANUP_STALE = 0"* ]]
  [[ "$output" == *'$(MAKE) --no-print-directory cleanup-stale-resources CLUSTER_PROVIDER="$(CLUSTER_PROVIDER)" CONFIRM=1'* ]]
  run make -s down-hub-flag
  [ "$status" -eq 0 ]
  [ -z "$output" ]
  run make -s down-hub-flag CLEANUP_STALE=1 DELETE_HUB=1
  [ "$status" -eq 0 ]
  [ -z "$output" ]
  run make -s down-hub-flag DELETE_HUB=1
  [ "$status" -eq 0 ]
  [ "$output" = "--delete-hub" ]
}

@test "cleanup-stale-resources dispatches both paths for AWS" {
  run make -pn
  [ "$status" -eq 0 ]
  [[ "$output" == *'cleanup-stale-clusters CONFIRM="$(CONFIRM)"'* ]]
  [[ "$output" == *'cleanup-stale-sandbox CLUSTER_PROVIDER=k3s-aws CONFIRM="$(if $(filter 1 true yes,$(CONFIRM)),1,0)"'* ]]
}

@test "make help advertises count-driven fleet rungs" {
  run make help
  [ "$status" -eq 0 ]
  [[ "$output" == *"make fleet-render"* ]]
  [[ "$output" == *"make fleet-validate"* ]]
  [[ "$output" == *"make fleet-plan"* ]]
  [[ "$output" == *"make fleet-up"* ]]
  [[ "$output" == *"make fleet-render ACG_AGENT_COUNT=4"* ]]
  [[ "$output" == *"make fleet-up ACG_AGENT_COUNT=4"* ]]
}

@test "fleet-render is offline and count-asserts the requested fleet" {
  run make fleet-render ACG_AGENT_COUNT=4
  [ "$status" -eq 0 ]
  [ "$(printf '%s\n' "$output" | grep -c '^  Agent[0-9][0-9]*Instance:')" -eq 4 ]
  [ "$(printf '%s\n' "$output" | grep -c '^  Agent[0-9][0-9]*PublicIP:')" -eq 4 ]
}

@test "fleet-render skips non-AWS providers without invoking AWS" {
  run make fleet-render CLUSTER_PROVIDER=k3s-gcp
  [ "$status" -eq 0 ]
  [[ "$output" == *"fleet-render skipped"* ]]
}
