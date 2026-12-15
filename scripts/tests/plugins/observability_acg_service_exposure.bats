#!/usr/bin/env bats
VALUES="${BATS_TEST_DIRNAME}/../../etc/helm/observability/kube-prometheus-stack-acg-values.yaml"
assert_clusterip() {
  local file="$1" service
  for service in grafana alertmanager prometheus; do
    [ "$(yq -r ".$service.service.type" "$file")" = ClusterIP ] || return 1
  done
  [ "$(yq -r '.. | select(has("nodePort")) | path | join(".")' "$file")" = '' ]
}
@test "ACG monitoring services are ClusterIP with no nodePort" {
  [[ "$VALUES" == "${BATS_TEST_DIRNAME}/../../etc/helm/observability/kube-prometheus-stack-acg-values.yaml" ]]
  assert_clusterip "$VALUES"
  local copy="${BATS_TEST_TMPDIR}/values.yaml"
  [[ "$copy" == "${BATS_TEST_TMPDIR}/values.yaml" ]]
  cp "$VALUES" "$copy"
  yq -i '.grafana.service.type = "NodePort"' "$copy"
  run assert_clusterip "$copy"
  [ "$status" -ne 0 ]
}
