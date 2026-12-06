#!/usr/bin/env bats
# shellcheck disable=SC1091

setup() {
  source "${BATS_TEST_DIRNAME}/../python_yaml.bash"
  source "${BATS_TEST_DIRNAME}/../promtool.bash"
}

RULE="${BATS_TEST_DIRNAME}/../../etc/argocd/platform-ops/prometheusrule.yaml"

@test "ComponentInventoryStale uses newest observation and handles absence boundaries" {
  rules_file="${BATS_TEST_TMPDIR}/inventory-rules.yml"
  test_file="${BATS_TEST_TMPDIR}/inventory.test.yml"
  "$(k3dm_python_yaml)" - "${RULE}" "${rules_file}" <<'PY'
import sys, yaml
document = next(d for d in yaml.safe_load_all(open(sys.argv[1]))
                if d and d.get("kind") == "PrometheusRule")
group = next(g for g in document["spec"]["groups"]
             if g["name"] == "component-inventory.alerts")
yaml.safe_dump({"groups": [group]}, open(sys.argv[2], "w"), sort_keys=False)
PY
  cat > "${test_file}" <<EOF2
rule_files:
  - ${rules_file}
evaluation_interval: 1m
tests:
  - interval: 1m
    input_series:
      - series: 'k3dm_component_observed_timestamp_seconds{component="fresh"}'
        values: '0+60x2879'
      - series: 'k3dm_component_observed_timestamp_seconds{component="old"}'
        values: '0+0x2879'
    alert_rule_test:
      - eval_time: 2d
        alertname: ComponentInventoryStale
        exp_alerts: []
  - interval: 1m
    input_series:
      - series: 'k3dm_component_observed_timestamp_seconds{component="old"}'
        values: '0+0x800'
    alert_rule_test:
      - eval_time: 12h15m
        alertname: ComponentInventoryStale
        exp_alerts: []
      - eval_time: 12h16m
        alertname: ComponentInventoryStale
        exp_alerts:
          - exp_labels:
              alertname: ComponentInventoryStale
              group: component-inventory
              severity: warning
              cluster: hub
            exp_annotations:
              summary: 'Hub component inventory is absent or stale'
              description: 'Hermes inventory_last_attempt and inventory_last_result record collection outcome; outcome ok means collection ran and exited 0, not that Pushgateway delivery succeeded. Check the Pushgateway tunnel or run make component-inventory-push.'
  - interval: 1m
    input_series: []
    alert_rule_test:
      - eval_time: 14m
        alertname: ComponentInventoryStale
        exp_alerts: []
      - eval_time: 15m
        alertname: ComponentInventoryStale
        exp_alerts:
          - exp_labels:
              alertname: ComponentInventoryStale
              group: component-inventory
              severity: warning
              cluster: hub
            exp_annotations:
              summary: 'Hub component inventory is absent or stale'
              description: 'Hermes inventory_last_attempt and inventory_last_result record collection outcome; outcome ok means collection ran and exited 0, not that Pushgateway delivery succeeded. Check the Pushgateway tunnel or run make component-inventory-push.'
EOF2
  run k3dm_promtool test rules "${test_file}"
  echo "${output}"
  [ "${status}" -eq 0 ]
}

@test "ComponentInventoryStale has the expected expression and placement" {
  run grep -n -A 15 '^    - name: component-inventory.alerts$' "${RULE}"
  [ "${status}" -eq 0 ]
  [[ "${output}" == *"max(k3dm_component_observed_timestamp_seconds) > 43200 or absent(k3dm_component_observed_timestamp_seconds)"* ]]
  [[ "${output}" == *"for: 15m"* ]]
  [[ "${output}" == *"cluster: hub"* ]]
  [ "$(grep -c '^    - name: component-inventory.alerts$' "${RULE}")" -eq 1 ]
  [ "$(grep -n '^    - name: dispatch.alerts$' "${RULE}" | cut -d: -f1)" -lt \
    "$(grep -n '^    - name: component-inventory.alerts$' "${RULE}" | cut -d: -f1)" ]
}
