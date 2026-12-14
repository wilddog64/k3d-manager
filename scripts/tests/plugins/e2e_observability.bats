#!/usr/bin/env bats

setup() {
  source "${BATS_TEST_DIRNAME}/../python_yaml.bash"
  source "${BATS_TEST_DIRNAME}/../promtool.bash"
}

EXPORTER="${BATS_TEST_DIRNAME}/../../etc/argocd/platform-ops/vulnerability-inventory-exporter.yaml"
DASH="${BATS_TEST_DIRNAME}/../../etc/argocd/platform-ops/grafana-dashboard-e2e.yaml"
HERMES_DASH="${BATS_TEST_DIRNAME}/../../etc/argocd/platform-ops/grafana-dashboard-hermes.yaml"
RULE="${BATS_TEST_DIRNAME}/../../etc/argocd/platform-ops/prometheusrule.yaml"
ARGOCD="${BATS_TEST_DIRNAME}/../../plugins/argocd.sh"
AM_TMPL="${BATS_TEST_DIRNAME}/../../etc/prometheus/alertmanager.yaml.tmpl"

@test "exporter declares the e2e reader and label selector" {
  run grep -F -- 'refresh_e2e_events' "${EXPORTER}"
  [ "${status}" -eq 0 ]
  run grep -F -- 'k3dm.k3d.io%2Fe2e-result%3Dtrue' "${EXPORTER}"
  echo "$output"; [ "${status}" -eq 0 ]
  run grep -F -- 'refresh_e2e_events()' "${EXPORTER}"
  echo "$output"; [ "${status}" -eq 0 ]
}

@test "Hermes dashboard exposes current findings and history" {
  run grep -F -- 'hermes_sensor_status' "${HERMES_DASH}"
  echo "$output"; [ "${status}" -eq 0 ]
  run grep -F -- '"title": "Current Hermes findings"' "${HERMES_DASH}"
  echo "$output"; [ "${status}" -eq 0 ]
  run grep -F -- '"title": "Sensor status history"' "${HERMES_DASH}"
  echo "$output"; [ "${status}" -eq 0 ]
}

@test "Hermes dashboard exposes failure evidence and status meanings" {
  for field in 'failed_hosts' 'ci_run_url' 'Failed hosts' 'CI run' 'Open GitHub Actions run'; do
    run grep -F -- "${field}" "${HERMES_DASH}"
    echo "$output"; [ "${status}" -eq 0 ]
  done
  run grep -F -- '0 = healthy, 1 = degraded, 2 = unknown' "${HERMES_DASH}"
  echo "$output"; [ "${status}" -eq 0 ]
  run grep -F -- '{{sensor}} ({{status}}): {{evidence}}' "${HERMES_DASH}"
  echo "$output"; [ "${status}" -eq 0 ]
  run grep -F -- 'run_url' "${EXPORTER}"
  echo "$output"; [ "${status}" -eq 0 ]
}

@test "exporter emits all five e2e_* gauges" {
  for metric in e2e_run_info e2e_last_run_pass e2e_last_run_timestamp_seconds \
                e2e_last_run_duration_seconds e2e_last_success_timestamp_seconds; do
    run grep -F -- "${metric}{" "${EXPORTER}"
    echo "$output"; [ "${status}" -eq 0 ]
  done
}

@test "exporter emits grouped e2e failure metric and dashboard table" {
  run grep -F -- 'e2e_failure_group_info{' "${EXPORTER}"
  echo "$output"; [ "${status}" -eq 0 ]
  run grep -F -- '"title": "Failure groups"' "${DASH}"
  echo "$output"; [ "${status}" -eq 0 ]
}

@test "exporter emits test-level failure metric and dashboard table" {
  run grep -F -- 'e2e_failure_info{' "${EXPORTER}"
  echo "$output"; [ "${status}" -eq 0 ]
  run grep -F -- '"title": "Failure details"' "${DASH}"
  echo "$output"; [ "${status}" -eq 0 ]
}

@test "exporter normalizes nested JSON and skips invalid E2E payloads" {
  run "$(k3dm_python_yaml)" - "${EXPORTER}" <<'PY'
import sys, yaml
docs = list(yaml.safe_load_all(open(sys.argv[1])))
cm = next(d for d in docs if d and d.get("kind") == "ConfigMap"
          and d["metadata"]["name"] == "vulnerability-inventory-exporter")
src = cm["data"]["exporter.py"]
assert 'if isinstance(payload, str):' in src
assert 'if not payload.get("run_id"):' in src
assert 'continue' in src
print("ok")
PY
  echo "$output"; [ "${status}" -eq 0 ]
  [[ "${output}" == *"ok"* ]]
}

@test "exporter labels e2e gauges with the runner dimension" {
  run "$(k3dm_python_yaml)" - "${EXPORTER}" <<'PY'
import sys, yaml
docs = list(yaml.safe_load_all(open(sys.argv[1])))
cm = next(d for d in docs if d and d.get("kind") == "ConfigMap"
          and d["metadata"]["name"] == "vulnerability-inventory-exporter")
src = cm["data"]["exporter.py"]
# event carries a runner (defaulting to local-m4 for legacy events)
assert 'payload.get("runner") or "local-m4"' in src, "event runner default missing"
# runner is part of the per-run metric dimensions and the emitted label body
assert 'event["runner"]' in src, "runner not in metric dims"
assert 'runner="%s"' in src, "runner not in emitted label body"
# e2e_run_info info tuple includes runner
assert '"run_id", "tier", "runner", "service"' in src, "runner not in e2e_run_info"
print("ok")
PY
  echo "$output"; [ "${status}" -eq 0 ]
  [[ "${output}" == *"ok"* ]]
}

@test "exporter synthesizes one failure group for a test-less failed run" {
  run "$(k3dm_python_yaml)" - "${EXPORTER}" <<'PY'
import ast, sys, yaml
docs = list(yaml.safe_load_all(open(sys.argv[1])))
cm = next(d for d in docs if d and d.get("kind") == "ConfigMap"
          and d["metadata"]["name"] == "vulnerability-inventory-exporter")
src = cm["data"]["exporter.py"]
tree = ast.parse(src)
node = next(n for n in tree.body
            if isinstance(n, ast.FunctionDef) and n.name == "e2e_failure_groups")
ns = {}
exec(compile(ast.Module(body=[node], type_ignores=[]), "exporter", "exec"), ns)
groups = ns["e2e_failure_groups"]
assert groups({"phase": "installing-argocd"}, False, "product-catalog") == [{
    "kind": "aborted at installing-argocd", "target": "installing-argocd",
    "service": "product-catalog", "count": 1,
}]
assert groups({}, False, "product-catalog")[0]["kind"] == "aborted at unknown"
assert groups({}, True, "product-catalog") == []
existing = [{"kind": "auth", "target": "api", "service": "basket", "count": 2}]
assert groups({"failure_groups": existing}, False, "product-catalog") is existing
assert groups({"failure_details": [{"file": "api/cart.spec.ts"}]}, False, "product-catalog") == []
print("ok")
PY
  echo "$output"; [ "${status}" -eq 0 ]
  [[ "${output}" == *"ok"* ]]
}

@test "embedded exporter.py compiles cleanly" {
  run "$(k3dm_python_yaml)" - "${EXPORTER}" <<'PY'
import sys, yaml, tempfile, py_compile, os
docs = list(yaml.safe_load_all(open(sys.argv[1])))
cm = next(d for d in docs if d and d.get("kind") == "ConfigMap"
          and d["metadata"]["name"] == "vulnerability-inventory-exporter")
src = cm["data"]["exporter.py"]
f = tempfile.NamedTemporaryFile("w", suffix=".py", delete=False); f.write(src); f.close()
try:
    py_compile.compile(f.name, doraise=True)
finally:
    os.unlink(f.name)
print("ok")
PY
  echo "$output"; [ "${status}" -eq 0 ]
  [[ "${output}" == *"ok"* ]]
}

@test "exporter RBAC is not widened (still get,list on configmaps only)" {
  run "$(k3dm_python_yaml)" - "${EXPORTER}" <<'PY'
import sys, yaml
docs = list(yaml.safe_load_all(open(sys.argv[1])))
role = next(d for d in docs if d and d.get("kind") == "Role"
            and d["metadata"]["name"] == "vulnerability-inventory-exporter-events")
rules = role["rules"]
assert len(rules) == 1, rules
r = rules[0]
assert r["resources"] == ["configmaps"], r["resources"]
assert sorted(r["verbs"]) == ["get", "list"], r["verbs"]
print("ok")
PY
  echo "$output"; [ "${status}" -eq 0 ]
  [[ "${output}" == *"ok"* ]]
}

@test "exporter maps UNKNOWN Trivy severity from CVSS score" {
  run "$(k3dm_python_yaml)" - "${EXPORTER}" <<'PY'
import sys, yaml
docs = list(yaml.safe_load_all(open(sys.argv[1])))
cm = next(d for d in docs if d and d.get("kind") == "ConfigMap"
          and d["metadata"]["name"] == "vulnerability-inventory-exporter")
src = cm["data"]["exporter.py"]
assert 'def severity_for(finding):' in src
assert 'if score >= 9.0:' in src
assert '"severity": severity_for(finding)' in src
print("ok")
PY
  echo "$output"; [ "${status}" -eq 0 ]
  [[ "${output}" == *"ok"* ]]
}

@test "exporter exposes report creation timestamps without inventing missing values" {
  run "$(k3dm_python_yaml)" - "${EXPORTER}" <<'PY'
import ast, sys, yaml, textwrap
docs = list(yaml.safe_load_all(open(sys.argv[1])))
cm = next(d for d in docs if d and d.get("kind") == "ConfigMap" and d["metadata"]["name"] == "vulnerability-inventory-exporter")
src = cm["data"]["exporter.py"]
assert 'def report_timestamp(metadata):' in src
assert 'trivy_vulnerability_report_created_timestamp_seconds' in src
assert 'if report_created > 0:' in src
assert 'metadata.creationTimestamp as Unix seconds' in src
assert 'not first detection time' in src
tree = ast.parse(src)
timestamp_fn = next(n for n in tree.body if isinstance(n, ast.FunctionDef) and n.name == "timestamp")
report_fn = next(n for n in tree.body if isinstance(n, ast.FunctionDef) and n.name == "report_timestamp")
ns = {"datetime": __import__("datetime").datetime}
exec(compile(ast.Module(body=[timestamp_fn], type_ignores=[]), "exporter", "exec"), ns)
exec(compile(ast.Module(body=[report_fn], type_ignores=[]), "exporter", "exec"), ns)
assert ns["report_timestamp"]({"creationTimestamp":"2026-10-22T12:00:00Z"}) > 0
assert ns["report_timestamp"]({}) == 0
assert '("cluster", "namespace", "resource_name", "image_repository", "image_tag", "vulnerability_id", "severity", "package", "installed_version", "fixed_version")' in src
assert 'for labels, created_seconds in report_created_state.values():' in src
print("ok")
PY
  echo "$output"; [ "${status}" -eq 0 ]
  [[ "${output}" == *"ok"* ]]
}

@test "exporter preserves remediation cache when refresh fails" {
  run "$(k3dm_python_yaml)" - "${EXPORTER}" <<'PY'
import sys, yaml
docs = list(yaml.safe_load_all(open(sys.argv[1])))
cm = next(d for d in docs if d and d.get("kind") == "ConfigMap"
          and d["metadata"]["name"] == "vulnerability-inventory-exporter")
src = cm["data"]["exporter.py"]
start = src.index('def refresh_remediation_events():')
end = src.index('def refresh_e2e_events():', start)
block = src[start:end]
assert 'except Exception:\n        # Preserve the last successful cache' in block
assert 'remediation_state = []' not in block
print('ok')
PY
  echo "$output"; [ "${status}" -eq 0 ]
  [[ "${output}" == *"ok"* ]]
}

@test "terminal remediation outcomes are excluded from current status" {
  run "$(k3dm_python_yaml)" - "${EXPORTER}" <<'PY'
import sys, yaml
docs = list(yaml.safe_load_all(open(sys.argv[1])))
cm = next(d for d in docs if d and d.get("kind") == "ConfigMap"
          and d["metadata"]["name"] == "vulnerability-inventory-exporter")
src = cm["data"]["exporter.py"]
assert 'if event["display_state"] in ("superseded", "deployment_advanced"):' in src
assert 'event["current"] = False' in src
print("ok")
PY
  echo "$output"; [ "${status}" -eq 0 ]
  [[ "${output}" == *"ok"* ]]
}

@test "e2e dashboard CM parses and its embedded JSON references e2e_* metrics" {
  run "$(k3dm_python_yaml)" - "${DASH}" <<'PY'
import sys, yaml, json
d = yaml.safe_load(open(sys.argv[1]))
assert d["kind"] == "ConfigMap"
assert d["metadata"]["namespace"] == "monitoring"
assert d["metadata"]["labels"]["grafana_dashboard"] == "1"
blob = d["data"]["e2e.json"]
dash = json.loads(blob)
assert dash["uid"] == "e2e-verification"
for m in ("e2e_last_run_pass", "e2e_last_success_timestamp_seconds",
          "e2e_last_run_duration_seconds", "e2e_run_info"):
    assert m in blob, "dashboard missing " + m
vars = {v["name"]: v for v in dash["templating"]["list"]}
assert "runner" in vars, "dashboard missing runner template variable"
assert vars["runner"]["current"]["value"] == "$__all", "runner var must default to All"
for p in dash["panels"]:
    for t in p.get("targets", []):
        assert 'runner=~"$runner"' in t["expr"], "panel %s not filtered by runner" % p["id"]
print("ok")
PY
  echo "$output"; [ "${status}" -eq 0 ]
  [[ "${output}" == *"ok"* ]]
}

@test "E2E failure metrics carry run provenance and matching current status" {
  run "$(k3dm_python_yaml)" - "${EXPORTER}" <<'PY'
import sys, yaml
cm = next(d for d in yaml.safe_load_all(open(sys.argv[1])) if d and d.get("kind") == "ConfigMap" and d["metadata"]["name"] == "vulnerability-inventory-exporter")
src = cm["data"]["exporter.py"]
assert '"run_date": e2e_time(event["event_seconds"]) or "N/A"' in src
assert src.count('"run_status": e2e_run_status(event, e2e_state)') == 2
assert 'lines.append("e2e_run_info{" + info_body + "} " + num(event["run_seconds"]))' in src
print("ok")
PY
  echo "$output"; [ "${status}" -eq 0 ]
  [[ "${output}" == *"ok"* ]]
}

@test "E2E fixed status requires a later pass with identical run dimensions" {
  run "$(k3dm_python_yaml)" - "${EXPORTER}" <<'PY'
import sys, yaml, textwrap
cm = next(d for d in yaml.safe_load_all(open(sys.argv[1])) if d and d.get("kind") == "ConfigMap" and d["metadata"]["name"] == "vulnerability-inventory-exporter")
src = cm["data"]["exporter.py"]
start = src.index("def e2e_time(seconds):")
end = src.index("def e2e_app_service", start)
time_module = __import__("time")
import os
os.environ["TZ"] = "PST8PDT,M3.2.0,M11.1.0"
time_module.tzset()
namespace = {"time": time_module}
exec(textwrap.dedent(src[start:end]), namespace)
status = namespace["e2e_run_status"]
failed = {"passed": False, "tier": "2", "service": "basket", "project": "suite-a", "runner": "m4", "run_seconds": 100}
assert namespace["e2e_time"](1794086678) == "2026-11-07 13:24 PST"
assert namespace["e2e_time"](1783000000) == "2026-07-02 06:46 PDT"
assert namespace["e2e_time"](0) == ""
assert status(failed, [failed, {**failed, "passed": True, "run_seconds": 1794086678}]) == "fixed: passed 2026-11-07 13:24 PST"
for key, value in (("tier", "1"), ("service", "payment"), ("project", "suite-b"), ("runner", "m2")):
    unrelated = {**failed, key: value, "passed": True, "run_seconds": 200}
    assert status(failed, [failed, unrelated]) == "still failing", key
assert status(failed, [failed, {**failed, "passed": True, "run_seconds": 99}]) == "still failing"
print("ok")
PY
  echo "$output"; [ "${status}" -eq 0 ]
  [[ "${output}" == *"ok"* ]]
}

@test "E2E tables share owner-service filters and exact run ID selection" {
  run "$(k3dm_python_yaml)" - "${DASH}" <<'PY'
import sys, yaml, json
obj = yaml.safe_load(open(sys.argv[1]))
dash = json.loads(obj["data"]["e2e.json"])
vars = {v["name"]: v for v in dash["templating"]["list"]}
assert vars["run_id"]["query"] == "label_values(e2e_run_info, run_id)"
for panel_id in (5, 6, 7):
    panel = next(p for p in dash["panels"] if p["id"] == panel_id)
    expr = panel["targets"][0]["expr"]
    for label in ("tier", "runner", "run_id"):
        assert label + '=~"$' + label + '"' in expr, (panel_id, expr)
for panel_id in (6, 7):
    expr = next(p for p in dash["panels"] if p["id"] == panel_id)["targets"][0]["expr"]
    assert 'exported_service=~"$service"' in expr, expr
print("ok")
PY
  echo "$output"; [ "${status}" -eq 0 ]
  [[ "${output}" == *"ok"* ]]
}

@test "prometheusrule defines the e2e alerts group and all alerts" {
  run "$(k3dm_python_yaml)" - "${RULE}" <<'PY'
import sys, yaml
r = list(yaml.safe_load_all(open(sys.argv[1])))[0]
groups = {g["name"]: g for g in r["spec"]["groups"]}
assert "e2e.alerts" in groups, list(groups)
rules = groups["e2e.alerts"]["rules"]
alerts = [rule["alert"] for rule in rules]
assert alerts == ["E2EVerificationFailing", "E2EVerificationStale", "E2EResultsMissing"], alerts
for rule in rules:
    if rule["alert"] == "E2EResultsMissing":
        continue
    has_runner = "$labels.runner" in rule["annotations"]["summary"]
    assert has_runner == (rule["alert"] == "E2EVerificationFailing"), rule["alert"]
print("ok")
PY
  echo "$output"; [ "${status}" -eq 0 ]
  [[ "${output}" == *"ok"* ]]
}

@test "e2e alerts aggregate away the scrape target and name the exported service" {
  run "$(k3dm_python_yaml)" - "${RULE}" <<'PY'
import sys, yaml
r = list(yaml.safe_load_all(open(sys.argv[1])))[0]
groups = {g["name"]: g for g in r["spec"]["groups"]}
for rule in groups["e2e.alerts"]["rules"]:
    if rule["alert"] == "E2EResultsMissing":
        continue
    expr = rule["expr"]
    want = ("max by (tier, exported_service, project)" if rule["alert"] == "E2EVerificationStale"
            else "max by (tier, exported_service, project, runner)")
    assert want + " (" in expr, (rule["alert"], expr)
    for field in ("summary", "description"):
        text = rule["annotations"][field]
        assert "$labels.service " not in text and "$labels.service}" not in text, (rule["alert"], field)
        assert "$labels.exported_service" in text, (rule["alert"], field)
print("ok")
PY
  echo "$output"; [ "${status}" -eq 0 ]
  [[ "${output}" == *"ok"* ]]
}

@test "e2e staleness is fresh if any runner passed recently" {
  rules_file="${BATS_TEST_TMPDIR}/e2e-rules.yml"
  test_file="${BATS_TEST_TMPDIR}/e2e-staleness.test.yml"
  "$(k3dm_python_yaml)" - "${RULE}" "${rules_file}" <<'PY'
import sys, yaml
document = next(d for d in yaml.safe_load_all(open(sys.argv[1]))
                if d and d.get("kind") == "PrometheusRule")
yaml.safe_dump({"groups": document["spec"]["groups"]}, open(sys.argv[2], "w"), sort_keys=False)
PY
  "$(k3dm_python_yaml)" - "${rules_file}" "${test_file}" <<'PY'
import sys
rules_file, test_file = sys.argv[1:]
open(test_file, "w").write(f"""rule_files:
  - {rules_file}
evaluation_interval: 1m
tests:
  - interval: 1m
    input_series:
      - series: 'e2e_last_success_timestamp_seconds{{tier=\"vcluster\", exported_service=\"product-catalog\", project=\"api+flows\", runner=\"local-m4\"}}'
        values: '0x7200'
      - series: 'e2e_last_success_timestamp_seconds{{tier=\"vcluster\", exported_service=\"product-catalog\", project=\"api+flows\", runner=\"m2\"}}'
        values: '259200x7200'
    alert_rule_test:
      - eval_time: 5d
        alertname: E2EVerificationStale
        exp_alerts: []
  - interval: 1m
    input_series:
      - series: 'e2e_last_success_timestamp_seconds{{tier=\"vcluster\", exported_service=\"product-catalog\", project=\"api+flows\", runner=\"local-m4\"}}'
        values: '0x7200'
      - series: 'e2e_last_success_timestamp_seconds{{tier=\"vcluster\", exported_service=\"product-catalog\", project=\"api+flows\", runner=\"m2\"}}'
        values: '0x7200'
    alert_rule_test:
      - eval_time: 5d
        alertname: E2EVerificationStale
        exp_alerts:
          - exp_labels:
              alertname: E2EVerificationStale
              exported_service: product-catalog
              project: api+flows
              tier: e2e
              group: e2e
              severity: warning
            exp_annotations:
              summary: 'no passing e2e for product-catalog/vcluster on any runner in >3d'
              description: 'No passing e2e run for product-catalog on the vcluster substrate on any runner in over 3 days; the verification signal is stale.'
""")
PY
  run k3dm_promtool test rules "${test_file}"
  echo "$output"; [ "${status}" -eq 0 ]
}

@test "E2EResultsMissing fires only when the hub has no e2e results" {
  rules_file="${BATS_TEST_TMPDIR}/e2e-rules-missing.yml"
  test_file="${BATS_TEST_TMPDIR}/e2e-missing.test.yml"
  "$(k3dm_python_yaml)" - "${RULE}" "${rules_file}" <<'PY'
import sys, yaml
document = next(d for d in yaml.safe_load_all(open(sys.argv[1]))
                if d and d.get("kind") == "PrometheusRule")
group = next(g for g in document["spec"]["groups"] if g["name"] == "e2e.alerts")
yaml.safe_dump({"groups": [group]}, open(sys.argv[2], "w"), sort_keys=False)
PY
  {
    printf '%s\n' 'rule_files:' "  - ${rules_file}" 'evaluation_interval: 1m' 'tests:'
    printf '%s\n' '  - interval: 1m' '    input_series: []' '    alert_rule_test:'
    printf '%s\n' '      - eval_time: 7h' '        alertname: E2EResultsMissing' '        exp_alerts:'
    printf '%s\n' '          - exp_labels:' '              alertname: E2EResultsMissing' '              group: e2e' '              severity: warning'
    printf '%s\n' '            exp_annotations:' "              summary: 'no e2e results on the hub'" "              description: 'The hub has no e2e result ConfigMaps (k3dm.k3d.io/e2e-result=true), so E2EVerificationStale cannot fire. After a hub rebuild run make e2e-republish RUNNER=m2; otherwise check vulnerability-inventory-exporter in platform-ops.'"
    printf '%s\n' '  - interval: 1m' '    input_series:' '      - series: '\''e2e_last_run_pass{tier="vcluster", exported_service="basket", project="api+flows", runner="m2"}'\''' '        values: '\''0x420'\''' '    alert_rule_test:'
    printf '%s\n' '      - eval_time: 7h' '        alertname: E2EResultsMissing' '        exp_alerts: []'
  } > "${test_file}"
  run k3dm_promtool test rules "${test_file}"
  echo "$output"; [ "${status}" -eq 0 ]
}

@test "argocd platform-ops deploy applies the e2e dashboard" {
  run grep -F -- 'grafana-dashboard-e2e.yaml' "${ARGOCD}"
  echo "$output"; [ "${status}" -eq 0 ]
}

@test "Alertmanager has a non-null severity warning route" {
  run yq -r '.route.routes[] | select(.matchers[] == "severity = warning") | .receiver' "${AM_TMPL}"
  echo "$output"; [ "${status}" -eq 0 ]
  [ -n "${output}" ]
  [ "${output}" != "null" ]
}

@test "Alertmanager warning catch-all follows the named allowlist" {
  allow="$(yq -r '.route.routes | to_entries | map(select(.value.matchers[] | contains("alertname =~"))) | .[0].key' "${AM_TMPL}")"
  warning="$(yq -r '.route.routes | to_entries | map(select(.value.matchers[] | contains("severity = warning"))) | .[0].key' "${AM_TMPL}")"
  [[ "${allow}" =~ ^[0-9]+$ ]]
  [[ "${warning}" =~ ^[0-9]+$ ]]
  [ "${warning}" -gt "${allow}" ]
}

@test "e2e runs carry a run date and say whether a failure was fixed later" {
  run "$(k3dm_python_yaml)" - "${EXPORTER}" "${DASH}" <<'PY'
import ast, json, os, sys, time, yaml
docs = list(yaml.safe_load_all(open(sys.argv[1])))
cm = next(d for d in docs if d and d.get("kind") == "ConfigMap"
          and d["metadata"]["name"] == "vulnerability-inventory-exporter")
src = cm["data"]["exporter.py"]
tree = ast.parse(src)
ns = {"time": time}
for node in ast.walk(tree):
    if isinstance(node, ast.FunctionDef) and node.name in ("e2e_time", "e2e_run_status"):
        exec(compile(ast.Module(body=[node], type_ignores=[]), "exporter", "exec"), ns)
def ev(seconds, passed, service="product-catalog"):
    return {"tier": "vcluster", "service": service, "project": "api+flows",
            "runner": "local-m4", "run_seconds": seconds, "passed": passed}
old_fail = ev(1791290346, False)
fix = ev(1791290881, True)
open_fail = ev(1791400000, False)
other = ev(1791500000, True, service="basket")
events = [old_fail, fix, open_fail, other]
os.environ["TZ"] = "PST8PDT,M3.2.0,M11.1.0"
time.tzset()
assert ns["e2e_time"](1794086678) == "2026-11-07 13:24 PST", ns["e2e_time"](1794086678)
assert ns["e2e_time"](1783000000) == "2026-07-02 06:46 PDT", ns["e2e_time"](1783000000)
assert ns["e2e_run_status"](fix, events) == "passed"
assert ns["e2e_run_status"](old_fail, events) == "fixed: passed 2026-10-06 05:48 PDT", ns["e2e_run_status"](old_fail, events)
assert ns["e2e_run_status"](open_fail, events) == "still failing"
assert 'info["run_date"]' in src and 'info["run_status"]' in src
dash = json.loads(yaml.safe_load(open(sys.argv[2]))["data"]["e2e.json"])
panel = next(p for p in dash["panels"] if p["title"] == "Recent runs")
org = panel["transformations"][0]["options"]
assert org["indexByName"]["run_date"] == 0 and org["indexByName"]["run_status"] == 1
assert org["renameByName"]["run_status"] == "Status now"
assert panel["options"]["sortBy"][0] == {"displayName": "Run date", "desc": True}
deploy = next(d for d in docs if d and d.get("kind") == "Deployment" and d["metadata"]["name"] == "vulnerability-inventory-exporter")
container = deploy["spec"]["template"]["spec"]["containers"][0]
assert container["name"] == "exporter", "fixture must target the exporter container"
assert {item["name"]: item["value"] for item in container["env"]}["TZ"] == "PST8PDT,M3.2.0,M11.1.0"
table_ids = (5, 6, 7)
tables = [next(p for p in dash["panels"] if p["id"] == panel_id) for panel_id in table_ids]
assert all("UTC" not in json.dumps(p) for p in tables), "E2E table includes UTC label"
assert all(p["transformations"][0]["options"]["renameByName"]["run_date"] == "Run date" for p in tables)
failure_groups = next(p for p in tables if p["id"] == 6)
order = failure_groups["transformations"][0]["options"]["indexByName"]
assert {name: order[name] for name in
        ("run_id", "runner", "run_date", "tier", "target", "exported_service", "kind", "run_status")} == {
            "run_id": 0, "runner": 1, "run_date": 2, "tier": 3,
            "target": 4, "exported_service": 5, "kind": 6, "run_status": 7}
print("ok")
PY
  echo "$output"; [ "${status}" -eq 0 ]
  [[ "${output}" == *"ok"* ]]
}

@test "Hermes dashboard panels 7 and 8 show public answers and check age without changing panels 1-6" {
  dashboard="${BATS_TEST_DIRNAME}/../../etc/argocd/platform-ops/grafana-dashboard-hermes.yaml"
  [ -f "${dashboard}" ]
  python3 - "${dashboard}" <<'PY'
import json
import sys
import yaml
path = sys.argv[1]
with open(path, encoding="utf-8") as stream:
    current_doc = yaml.safe_load(stream)
current = json.loads(current_doc["data"]["hermes.json"])
panels = {panel["id"]: panel for panel in current["panels"]}
assert set(panels) == set(range(1, 9))
assert len(panels) == len(current["panels"])
before = [
    [1, "stat", "Active incident", [0, 0, 6, 5], ["sum(hermes_incident_active) or vector(0)"]],
    [2, "stat", "Minutes since last poll", [6, 0, 6, 5], ["max((time() - hermes_last_poll_timestamp_seconds) / 60)"]],
    [3, "stat", "Degraded sensors", [12, 0, 6, 5], ["count(hermes_sensor_status{status=\"degraded\"}) or vector(0)"]],
    [4, "stat", "Unknown sensors", [18, 0, 6, 5], ["count(hermes_sensor_status{status=\"unknown\"}) or vector(0)"]],
    [5, "table", "Current Hermes findings", [0, 5, 24, 10], ["hermes_sensor_status"]],
    [6, "timeseries", "Sensor status history", [0, 15, 24, 9], ["hermes_sensor_status"]],
]
assert [[panel["id"], panel["type"], panel["title"], [panel["gridPos"][key] for key in "xywh"],
         [target["expr"] for target in panel["targets"]]] for panel in current["panels"][:6]] == before
assert panels[7]["targets"][0]["expr"] == "max by (host, answer) (k3dm_public_endpoint_answer)"
assert panels[8]["targets"][0]["expr"] == "max((time() - k3dm_public_endpoint_last_check_timestamp_seconds) / 60)"
for panel_id in (2, 8):
    assert panels[panel_id]["fieldConfig"]["defaults"]["thresholds"] == {"steps": [
        {"color": "green", "value": None}, {"color": "orange", "value": 45}, {"color": "red", "value": 90}]}
override = next(item for item in panels[7]["fieldConfig"]["overrides"]
                if item["matcher"] == {"id": "byName", "options": "Answer"})
props = {item["id"]: item["value"] for item in override["properties"]}
assert props["custom.cellOptions"] == {"type": "color-text"}
mapping = props["mappings"][0]["options"]
expected = {"page": ("Page", "green"), "login": ("Asks for login (service behind not proven)", "gray"),
            "redirect-page": ("Redirects to page", "green"),
            "redirect-login": ("Redirects to a login (service behind not proven)", "gray"),
            "redirect-loop": ("Redirect loop", "red"), "redirect-broken": ("Redirect ends badly", "orange"),
            "down": ("Down", "red")}
assert {key: (mapping[key]["text"], mapping[key]["color"]) for key in expected} == expected
PY
}
