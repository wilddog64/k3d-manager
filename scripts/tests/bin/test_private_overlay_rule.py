"""Prometheus rule and isolation tests for private monitoring overlays."""

from pathlib import Path
import json
import subprocess
import sys

import yaml

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from promtool_helper import resolve_promtool  # noqa: E402

ROOT = Path(__file__).parents[3]
RULE = ROOT / "scripts/etc/prometheus/rules/private-overlay.yaml"
PUBLIC_RULE = ROOT / "scripts/etc/prometheus/rules/public-endpoints.yaml"
ALERT = "PrivateOverlayNotLoaded"


def _run(tmp_path, rule, series, alert_tests):
    tmp_path.mkdir(parents=True, exist_ok=True)
    (tmp_path / "rules.yml").write_text(yaml.safe_dump({"groups": [rule]}, sort_keys=False))
    tests = {"rule_files": ["rules.yml"], "evaluation_interval": "1m", "tests": [{
        "interval": "1m", "input_series": series, "alert_rule_test": alert_tests,
    }]}
    text = yaml.safe_dump(tests, sort_keys=False)
    for item in series:
        text = text.replace(f"values: {item['values']}", f"values: {json.dumps(item['values'])}")
    (tmp_path / "tests.yml").write_text(text)
    result = subprocess.run([resolve_promtool(), "test", "rules", "tests.yml"],
                            cwd=tmp_path, text=True, capture_output=True)
    assert result.returncode == 0, result.stdout + result.stderr


def _private_rule():
    document = yaml.safe_load(RULE.read_text())
    assert document["kind"] == "PrometheusRule"
    assert document["metadata"]["namespace"] == "monitoring"
    return document["spec"]["groups"][0]


def test_missing_marker_fires_after_fifteen_minutes(tmp_path):
    group = _private_rule()
    rule = group["rules"][0]
    _run(tmp_path, {"name": group["name"], "rules": [rule]}, [], [
        {"eval_time": "14m", "alertname": ALERT, "exp_alerts": []},
        {"eval_time": "16m", "alertname": ALERT, "exp_alerts": [{
            "exp_labels": {"alertname": ALERT, **rule["labels"]},
            "exp_annotations": rule["annotations"],
        }]},
    ])


def test_present_marker_is_quiet(tmp_path):
    group = _private_rule()
    rule = group["rules"][0]
    _run(tmp_path, {"name": group["name"], "rules": [rule]}, [
        {"series": "k3dm_private_overlay_loaded", "values": "1+0x20"},
    ], [{"eval_time": "16m", "alertname": ALERT, "exp_alerts": []}])


def test_example_overlay(tmp_path):
    rules = [
        {"alert": "PrivatePortExposed", "expr": 'max_over_time(probe_success{job="private-port-example",instance=~"192.0.2.10:111[1-6]"}[10m]) == 1', "labels": {"severity": "critical"}, "annotations": {"summary": "closed port is reachable"}},
        {"alert": "PrivatePortControlUnknown", "expr": 'max_over_time(probe_success{job="private-port-example",instance="192.0.2.10:1117"}[10m]) == 0', "labels": {"severity": "warning"}, "annotations": {"summary": "control unavailable"}},
        {"alert": "PrivatePortProbeIncomplete", "expr": '(count(max_over_time(probe_success{job="private-port-example",instance=~"192.0.2.10:111[1-7]"}[10m])) or vector(0)) < 7', "labels": {"severity": "warning"}, "annotations": {"summary": "probe series missing"}},
        {"alert": ALERT, "expr": "absent(k3dm_private_overlay_loaded)", "for": "15m", "labels": {"severity": "warning", "cluster": "hub"}, "annotations": {"summary": "not loaded"}},
    ]
    marker_rule = {"record": "k3dm_private_overlay_loaded", "expr": "vector(1)"}

    def samples(open_ports, control_open=True, count=7, single_sample=False, marker=True):
        result = []
        for port in range(1111, 1111 + count):
            opened = (port in open_ports) or (port == 1117 and control_open)
            value = "1" if opened else "0"
            values = "0 1 0+0x15" if single_sample and opened else f"{value}+0x20"
            result.append({"series": f'probe_success{{job="private-port-example",instance="192.0.2.10:{port}"}}', "values": values})
        if marker:
            result.append({"series": "k3dm_private_overlay_loaded", "values": "1+0x20"})
        return result

    def expected(names, eval_time="10m"):
        entries = []
        for rule in rules:
            if rule.get("alert") in names:
                extra = {"job": "private-port-example", "instance": "192.0.2.10:1111"} if rule["alert"] == "PrivatePortExposed" else {}
                extra = {"job": "private-port-example", "instance": "192.0.2.10:1117"} if rule["alert"] == "PrivatePortControlUnknown" else extra
                entries.append({"eval_time": eval_time, "alertname": rule["alert"], "exp_alerts": [{
                    "exp_labels": {"alertname": rule["alert"], **rule["labels"], **extra},
                    "exp_annotations": rule["annotations"],
                }]})
            elif rule.get("alert"):
                entries.append({"eval_time": eval_time, "alertname": rule["alert"], "exp_alerts": []})
        return entries

    cases = [
        (samples({1111}), {"PrivatePortExposed"}),
        (samples({1111}, control_open=False), {"PrivatePortExposed", "PrivatePortControlUnknown"}),
        (samples(set()), set()),
        (samples(set(), control_open=False), {"PrivatePortControlUnknown"}),
        (samples({1111}, single_sample=True), {"PrivatePortExposed"}),
        (samples(set(), count=6), {"PrivatePortProbeIncomplete"}),
        ([{"series": "k3dm_private_overlay_loaded", "values": "1+0x20"}], {"PrivatePortProbeIncomplete"}),
    ]
    for index, (series, names) in enumerate(cases):
        group = {"name": "private.port.example", "interval": "1m", "rules": rules + [marker_rule]}
        _run(tmp_path / f"case_{index}", group, series, expected(names))

    missing_group = {"name": "private.port.example", "interval": "1m", "rules": [rule for rule in rules if rule["alert"] != ALERT] + [{
        "alert": ALERT, "expr": "absent(k3dm_private_overlay_loaded)", "for": "15m",
        "labels": {"severity": "warning", "cluster": "hub"}, "annotations": {"summary": "not loaded"},
    }]}
    missing_rule = missing_group["rules"][-1]
    (tmp_path / "missing").mkdir()
    _run(tmp_path / "missing", missing_group, samples(set(), marker=False), [
        {"eval_time": "16m", "alertname": ALERT, "exp_alerts": [{
            "exp_labels": {"alertname": ALERT, **missing_rule["labels"]},
            "exp_annotations": missing_rule["annotations"],
        }]},
    ])


def test_public_endpoint_rules_ignore_the_example(tmp_path):
    document = yaml.safe_load(PUBLIC_RULE.read_text())
    rules = document["spec"]["groups"][0]["rules"]
    public = [{"series": 'probe_success{job="blackbox-example",instance="public-example"}', "values": "1+0x20"}]
    # The private job is ignored; healthy public probes keep public alerts quiet.
    private = [{"series": 'probe_success{job="private-port-example",instance="192.0.2.10:1111"}', "values": "0+0x20"}]
    _run(tmp_path, {"name": "public.endpoints", "rules": rules}, private + public, [
        {"eval_time": "10m", "alertname": "PublicEndpointDown", "exp_alerts": []},
        {"eval_time": "10m", "alertname": "CloudflareTunnelDown", "exp_alerts": []},
        {"eval_time": "16m", "alertname": "PublicEndpointProbeAbsent", "exp_alerts": []},
    ])
    control_path = tmp_path / "control"
    control_path.mkdir()
    down = [{"series": 'probe_success{job="blackbox-example",instance="public-example"}', "values": "0+0x10"},
            {"series": 'probe_success{job="blackbox-example",instance="healthy-example"}', "values": "1+0x10"}]
    _run(control_path, {"name": "public.endpoints", "rules": rules}, down, [
        {"eval_time": "6m", "alertname": "PublicEndpointDown", "exp_alerts": [{
            "exp_labels": {"alertname": "PublicEndpointDown", "severity": "critical", "cluster": "hub", "job": "blackbox-example", "instance": "public-example"},
            "exp_annotations": {
                "summary": "Public endpoint public-example is failing its probe",
                "description": "public-example has failed the blackbox probe for 5 minutes. Last status code: .",
            },
        }]},
    ])

