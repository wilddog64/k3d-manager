#!/usr/bin/env bats

VALUES="${BATS_TEST_DIRNAME}/../../etc/helm/observability/kube-prometheus-stack-values.yaml"
ACG_VALUES="${BATS_TEST_DIRNAME}/../../etc/helm/observability/kube-prometheus-stack-acg-values.yaml"

forbidden_plugin_forms() {
  local file="$1"
  [ "$(yq -r '(.grafana | has("plugins")) or (.grafana.env | has("GF_PLUGINS_PREINSTALL_SYNC")) or (.grafana.env | has("GF_INSTALL_PLUGINS"))' "$file")" = "false" ]
}

@test "hub Grafana preinstalls exactly the pinned Business Charts plugin" {
  run yq -o=json -I=0 '.grafana.env' "${VALUES}"
  [ "${status}" -eq 0 ]
  [ "${output}" = '{"GF_PLUGINS_PREINSTALL":"volkovlabs-echarts-panel@7.3.0"}' ]
}

@test "hub Grafana values exclude forbidden plugin installation forms" {
  forbidden_plugin_forms "${VALUES}"
}

@test "ACG Grafana values do not preinstall Business Charts" {
  run yq -r '(.grafana.env // {}) | has("GF_PLUGINS_PREINSTALL")' "${ACG_VALUES}"
  [ "${status}" -eq 0 ]
  [ "${output}" = "false" ]
}

@test "forbidden plugin forms are rejected by positive controls" {
  local fixture="${BATS_TEST_TMPDIR}/values.yaml" form
  [[ "${fixture}" == "${BATS_TEST_TMPDIR}/values.yaml" ]]
  for form in plugins sync install; do
    cp "${VALUES}" "${fixture}"
    case "${form}" in
      plugins) yq -i '.grafana.plugins = ["volkovlabs-echarts-panel@7.3.0"]' "${fixture}" ;;
      sync) yq -i '.grafana.env.GF_PLUGINS_PREINSTALL_SYNC = "volkovlabs-echarts-panel@7.3.0"' "${fixture}" ;;
      install) yq -i '.grafana.env.GF_INSTALL_PLUGINS = "volkovlabs-echarts-panel@7.3.0"' "${fixture}" ;;
    esac
    run forbidden_plugin_forms "${fixture}"
    [ "${status}" -ne 0 ]
  done
}
