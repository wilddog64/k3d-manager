#!/usr/bin/env bats

MAKEFILE="${BATS_TEST_DIRNAME}/../../../Makefile"

@test "make up reconciles platform-ops after observability" {
  run awk '/^up:/,/^$$/' "${MAKEFILE}"

  [ "${status}" -eq 0 ]
  grep -Fq "@\$(MAKE) --no-print-directory observability" <<< "${output}"
  grep -Fq "@\$(MAKE) --no-print-directory platform-ops" <<< "${output}"
  grep -Fq 'ifeq ($(or $(filter 1,$(DRY_RUN)),$(filter 1,$(K3DM_DEPLOY_DRY_RUN))),)' <<< "${output}"
  grep -Fq "[make] DRY_RUN: observability and platform-ops skipped" <<< "${output}"
}

@test "platform-ops target uses the scoped CVE reconciler" {
  run awk '/^platform-ops:/,/^$$/' "${MAKEFILE}"

  [ "${status}" -eq 0 ]
  curdir_literal='$'
  curdir_literal+='(CURDIR)'
  grep -Fq "git -C \"${curdir_literal}\" archive" <<< "${output}"
  [[ "${output}" == *'tar -x -C'* ]]
  [[ "${output}" == *'./scripts/k3d-manager deploy_argocd_platform_ops --confirm'* ]]
}

@test 'pinned targets fetch deploy/hub into a private ref and resolve that ref' {
  run awk '/^appsets-reapply:/,/^## Report Applications/' "${MAKEFILE}"
  [ "${status}" -eq 0 ]
  [[ "${output}" == *"'+refs/heads/deploy/hub:'"* ]]
  [[ "${output}" == *'refs/k3dm/appsets-'* ]]
  [[ "${output}" != *'FETCH_HEAD'* ]]
  run awk '/^platform-ops:/,/^## Apply hub PrometheusRules/' "${MAKEFILE}"
  [ "${status}" -eq 0 ]
  [[ "${output}" == *'refs/k3dm/platform-ops-'* ]]
  [[ "${output}" != *'FETCH_HEAD'* ]]
}
