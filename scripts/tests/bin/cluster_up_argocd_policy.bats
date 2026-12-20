#!/usr/bin/env bats

setup() {
  bats_require_minimum_version 1.5.0
}

@test "cluster-up applies argocd-cm and leaves RBAC to Helm values" {
  run grep -F 'argocd/config/argocd-cm.yaml' "${BATS_TEST_DIRNAME}/../../../bin/cluster-up"
  [ "$status" -eq 0 ]
  run grep -F 'argocd-rbac-cm.yaml' "${BATS_TEST_DIRNAME}/../../../bin/cluster-up"
  [ "$status" -eq 1 ]
  run grep -i 'hermes' "${BATS_TEST_DIRNAME}/../../etc/argocd/values.yaml.tmpl"
  [ "$status" -eq 0 ]
}
