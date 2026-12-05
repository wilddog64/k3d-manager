#!/usr/bin/env bats

VALUES="${BATS_TEST_DIRNAME}/../../etc/helm/observability/kube-prometheus-stack-values.yaml"
ACG_VALUES="${BATS_TEST_DIRNAME}/../../etc/helm/observability/kube-prometheus-stack-acg-values.yaml"

@test "hub Grafana persistence uses a PVC without root chown or rolling updates" {
  [ "$(realpath "${VALUES}")" = "$(realpath "${BATS_TEST_DIRNAME}/../../etc/helm/observability/kube-prometheus-stack-values.yaml")" ]
  [ "$(yq -r '.grafana.image.tag' "${VALUES}")" = "12.4.15" ]

  run yq -o=json -I=0 '.grafana.persistence' "${VALUES}"
  [ "${status}" -eq 0 ]
  [ "${output}" = '{"enabled":true,"type":"pvc","size":"1Gi","accessModes":["ReadWriteOnce"]}' ]
}

@test "hub Grafana init chown data is explicitly disabled" {
  run yq -r '.grafana.initChownData.enabled' "${VALUES}"
  [ "${status}" -eq 0 ]
  [ "${output}" = "false" ]
}

@test "hub Grafana deployment strategy recreates pods" {
  run yq -o=json -I=0 '.grafana.deploymentStrategy' "${VALUES}"
  [ "${status}" -eq 0 ]
  [ "${output}" = '{"type":"Recreate"}' ]
}

@test "ACG Grafana values have no hub persistence settings" {
  run yq -r '[.grafana | has("persistence"), has("initChownData"), has("deploymentStrategy")] | any' "${ACG_VALUES}"
  [ "${status}" -eq 0 ]
  [ "${output}" = "false" ]
}
