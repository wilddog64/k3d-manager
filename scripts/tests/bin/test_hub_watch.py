"""Prometheus and Alertmanager contract tests for the off-host hub watch."""

from pathlib import Path
import subprocess
import sys

import pytest
import yaml

ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from promtool_helper import resolve_promtool  # noqa: E402

RULE = ROOT / "scripts/etc/prometheus/hub-watch/rules.yaml"
ALERTMANAGER = ROOT / "scripts/etc/prometheus/alertmanager.yaml.tmpl"


def test_rule_contract_and_job_names_match_sender(tmp_path):
    document = yaml.safe_load(RULE.read_text())
    assert document["kind"] == "PrometheusRule"
    assert document["metadata"]["namespace"] == "monitoring"
    assert document["metadata"]["labels"]["release"] == "acg-kube-prometheus-stack"
    rules = document["spec"]["groups"][0]["rules"]
    assert [rule["alert"] for rule in rules] == ["HubSilent", "HubSilent", "HubAlertsNotDelivered",
                                                    "HubAlertsNotDelivered", "HubHeartbeatMissing"]
    assert [rule.get("for", "0s") for rule in rules] == ["0s", "0s", "0s", "0s", "15m"]
    assert all(rule["labels"] == {"severity": severity, "cluster": "hub"}
               for rule, severity in zip(rules, ["warning", "critical", "warning", "critical", "warning"]))
    assert 'job="k3dm-hub-alive"' in rules[0]["expr"]
    assert 'job="k3dm-hub-alerts"' in rules[2]["expr"]
    assert 'job="k3dm-hub-alive"' in rules[2]["expr"]
    assert "broken link to Hostinger" in rules[0]["annotations"]["description"]
    sender = (ROOT / "scripts/lib/hub_heartbeat.py").read_text()
    assert 'ALIVE_JOB = "k3dm-hub-alive"' in sender
    assert 'ALERTS_JOB = "k3dm-hub-alerts"' in sender
    prom_rules = {"groups": [{"name": "hub-watch", "rules": rules}]}
    path = tmp_path / "rules.yaml"
    path.write_text(yaml.safe_dump(prom_rules, sort_keys=False))
    result = subprocess.run([resolve_promtool(), "check", "rules", str(path)],
                            capture_output=True, text=True)
    assert result.returncode == 0, result.stdout + result.stderr


def test_promtool_fires_silent_and_alert_delivery_thresholds(tmp_path):
    document = yaml.safe_load(RULE.read_text())
    rules = document["spec"]["groups"][0]["rules"]
    (tmp_path / "rules.yaml").write_text(yaml.safe_dump({"groups": [{"name": "hub-watch", "rules": rules}]},
                                                         sort_keys=False))
    cases = [
        {
            "interval": "1m",
            "input_series": [{"series": 'push_time_seconds{job="k3dm-hub-alive"}', "values": "0+0x40"}],
            "alert_rule_test": [
                {"eval_time": "11m", "alertname": "HubSilent", "exp_alerts": [
                    {"exp_labels": {"alertname": "HubSilent", "severity": "warning", "cluster": "hub",
                                    "job": "k3dm-hub-alive"}, "exp_annotations": {
                        "summary": "Hub liveness signal is missing",
                        "description": "The hub has not sent its liveness signal for over 10 minutes. A broken link to Hostinger looks the same as a dead hub."}}]},
                {"eval_time": "31m", "alertname": "HubSilent", "exp_alerts": [
                    {"exp_labels": {"alertname": "HubSilent", "severity": "warning", "cluster": "hub",
                                    "job": "k3dm-hub-alive"}, "exp_annotations": {
                        "summary": "Hub liveness signal is missing",
                        "description": "The hub has not sent its liveness signal for over 10 minutes. A broken link to Hostinger looks the same as a dead hub."}},
                    {"exp_labels": {"alertname": "HubSilent", "severity": "critical", "cluster": "hub",
                                    "job": "k3dm-hub-alive"}, "exp_annotations": {
                        "summary": "Hub liveness signal is missing",
                        "description": "The hub has not sent its liveness signal for over 30 minutes. A broken link to Hostinger looks the same as a dead hub."}}]},
            ],
        },
        {
            "interval": "1m",
            "input_series": [
                {"series": 'push_time_seconds{job="k3dm-hub-alive"}', "values": "0+60x40"},
                {"series": 'push_time_seconds{job="k3dm-hub-alerts"}', "values": "0+0x40"},
            ],
            "alert_rule_test": [
                {"eval_time": "11m", "alertname": "HubAlertsNotDelivered", "exp_alerts": [
                    {"exp_labels": {"alertname": "HubAlertsNotDelivered", "severity": "warning", "cluster": "hub",
                                    "job": "k3dm-hub-alerts"}, "exp_annotations": {
                        "summary": "Hub alerts are not being delivered",
                        "description": "The hub is alive, but its alert delivery signal is over 10 minutes old. Check Alertmanager and the link to Hostinger."}}]},
                {"eval_time": "31m", "alertname": "HubAlertsNotDelivered", "exp_alerts": [
                    {"exp_labels": {"alertname": "HubAlertsNotDelivered", "severity": "warning", "cluster": "hub",
                                    "job": "k3dm-hub-alerts"}, "exp_annotations": {
                        "summary": "Hub alerts are not being delivered",
                        "description": "The hub is alive, but its alert delivery signal is over 10 minutes old. Check Alertmanager and the link to Hostinger."}},
                    {"exp_labels": {"alertname": "HubAlertsNotDelivered", "severity": "critical", "cluster": "hub",
                                    "job": "k3dm-hub-alerts"}, "exp_annotations": {
                        "summary": "Hub alerts are not being delivered",
                        "description": "The hub is alive, but its alert delivery signal is over 30 minutes old. Check Alertmanager and the link to Hostinger."}}]},
            ],
        },
        {"interval": "1m", "input_series": [], "alert_rule_test": [
            {"eval_time": "16m", "alertname": "HubHeartbeatMissing", "exp_alerts": [
                {"exp_labels": {"alertname": "HubHeartbeatMissing", "severity": "warning", "cluster": "hub",
                                "job": "k3dm-hub-alerts"}, "exp_annotations": {
                    "summary": "Hub heartbeat has never arrived",
                    "description": "A hub heartbeat group is missing from Pushgateway for 15 minutes."}},
                {"exp_labels": {"alertname": "HubHeartbeatMissing", "severity": "warning", "cluster": "hub",
                                "job": "k3dm-hub-alive"}, "exp_annotations": {
                    "summary": "Hub heartbeat has never arrived",
                    "description": "A hub heartbeat group is missing from Pushgateway for 15 minutes."}}]},
        ]},
    ]
    test_file = tmp_path / "tests.yaml"
    test_file.write_text(yaml.safe_dump({"rule_files": ["rules.yaml"], "evaluation_interval": "1m", "tests": cases},
                                        sort_keys=False))
    result = subprocess.run([resolve_promtool(), "test", "rules", str(test_file)],
                            cwd=tmp_path, capture_output=True, text=True)
    assert result.returncode == 0, result.stdout + result.stderr


ALIVE, ALERTS = 'push_time_seconds{job="k3dm-hub-alive"}', 'push_time_seconds{job="k3dm-hub-alerts"}'
FRESH, NAMES = "0+60x60", ("HubSilent", "HubAlertsNotDelivered", "HubHeartbeatMissing")


@pytest.mark.parametrize(("series", "minute", "expected"), [
    ({ALIVE: FRESH, ALERTS: FRESH}, 45, {}),
    ({ALIVE: "0+0x60", ALERTS: "0+0x60"}, 9, {}),
    ({ALIVE: "0+0x60", ALERTS: "0+0x60"}, 45, {"HubSilent": ["critical", "warning"]}),
    ({ALIVE: FRESH, ALERTS: "0+0x60"}, 45, {"HubAlertsNotDelivered": ["critical", "warning"]}),
    ({ALIVE: "0+0x40 2460+60x20", ALERTS: "0+0x40 2460+60x20"}, 40, {"HubSilent": ["critical", "warning"]}),
    ({ALIVE: "0+0x40 2460+60x20", ALERTS: "0+0x40 2460+60x20"}, 43, {}),
    ({ALIVE: FRESH, ALERTS: "0+0x40 2460+60x20"}, 43, {}),
    ({ALIVE: FRESH}, 14, {}),
    ({ALIVE: FRESH}, 16, {"HubHeartbeatMissing": ["warning"]}),
    ({ALERTS: FRESH}, 16, {"HubHeartbeatMissing": ["warning"]}),
], ids=["healthy", "short silence", "dead", "stuck", "dead before the return", "back again", "alerts work again", "one missing, early", "alerts missing", "alive missing"])
def test_only_the_right_report_is_open(tmp_path, series, minute, expected):
    rules = yaml.safe_load(RULE.read_text())["spec"]["groups"][0]["rules"]
    (tmp_path / "rules.yaml").write_text(yaml.safe_dump({"groups": [{"name": "hub-watch", "rules": rules}]}))
    checks = [{"eval_time": f"{minute}m",
               "expr": f'count(ALERTS{{alertname="{name}",severity="{level}",cluster="hub",alertstate="firing"}})',
               "exp_samples": [{"labels": "{}", "value": 1}] if level in expected.get(name, []) else []}
              for name in NAMES for level in ("warning", "critical")]
    case = {"interval": "1m", "input_series": [{"series": k, "values": v} for k, v in series.items()], "promql_expr_test": checks}
    (tmp_path / "tests.yaml").write_text(yaml.safe_dump({"rule_files": ["rules.yaml"], "evaluation_interval": "1m", "tests": [case]}))
    result = subprocess.run([resolve_promtool(), "test", "rules", "tests.yaml"], cwd=tmp_path, capture_output=True, text=True)
    assert result.returncode == 0, result.stdout + result.stderr


def test_alertmanager_routes_warning_to_email_and_critical_to_sms_gateway():
    config = yaml.safe_load(ALERTMANAGER.read_text())
    routes = config["route"]["routes"]
    assert any(item["matchers"] == ["severity = warning"] and item["receiver"] == "platform-warning"
               and item["group_wait"] == "10m" for item in routes)
    critical = next(item for item in config["receivers"] if item["name"] == "sms-critical")
    assert critical["email_configs"]
    assert any(item["matchers"] == ["severity = critical"] and item["receiver"] == "sms-critical"
               for item in routes)
    assert config["route"]["group_wait"] == "5m"


def test_receiver_is_clusterip_and_forward_is_hub_local():
    values = yaml.safe_load((ROOT / "scripts/etc/helm/observability/pushgateway-hub-values.yaml").read_text())
    assert values["service"]["type"] == "ClusterIP"
    deploy = (ROOT / "scripts/plugins/observability.sh").read_text()
    assert "--set service.type=ClusterIP" in deploy
    forward = (ROOT / "scripts/lib/providers/k3s-hostinger.sh").read_text()
    assert forward.count('"9091"') >= 2
    assert '"http://127.0.0.1:${local_port}${health_path}"' in forward
    assert '"${local_port}:${remote_port}"' in forward
    wrapper = forward.partition("function _hostinger_write_monitoring_port_forward_wrapper()")[2].partition("\n}\n")[0]
    assert "port-forward" in wrapper, "the function that writes the forward has another name now"
    assert "--address" not in wrapper, "without --address kubectl listens on localhost only"
