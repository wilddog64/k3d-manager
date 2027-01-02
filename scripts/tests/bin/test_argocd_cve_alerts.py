"""Promtool coverage for Argo CD CVE scan alerts and their mail route."""

from __future__ import annotations

import re
import subprocess
import sys
from pathlib import Path

import pytest
import yaml

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from promtool_helper import resolve_promtool  # noqa: E402

pytestmark = pytest.mark.external("runs pinned promtool")
ROOT = Path(__file__).resolve().parents[3]
RULES = ROOT / "scripts/etc/argocd/platform-ops/prometheusrule.yaml"
ALERTS = ("ArgoCDUpgradeRemovesCVEs", "ArgoCDCVEScanStale", "ArgoCDCVEScanNeverRan")


def _rules() -> dict:
    doc = yaml.safe_load(RULES.read_text())
    return next(group for group in doc["spec"]["groups"] if group["name"] == "argocd-cve.alerts")


def _promtool_case(tmp_path: Path, series: list[dict], checks: list[dict]) -> None:
    tmp_path.mkdir(parents=True, exist_ok=True)
    rules_path = tmp_path / "rules.yaml"
    rules_path.write_text(yaml.safe_dump({"groups": [_rules()]}))
    test_path = tmp_path / "test.yaml"
    test_path.write_text(yaml.safe_dump({
        "rule_files": ["rules.yaml"], "evaluation_interval": "1m",
        "tests": [{"interval": "1m", "input_series": series, "alert_rule_test": checks}],
    }))
    result = subprocess.run([resolve_promtool(), "test", "rules", str(test_path)],
                            capture_output=True, text=True, cwd=tmp_path, check=False)
    assert result.returncode == 0, result.stdout + result.stderr


def test_upgrade_alert_fires_resolves_and_survives_new_release(tmp_path: Path) -> None:
    labels_a = 'job="k3dm-argocd-cve-scan",current="v3.5.13",newest="v3.6.7",chart="10.21.2"'
    labels_b = 'job="k3dm-argocd-cve-scan",current="v3.6.7",newest="v3.7.1",chart="10.22.0"'
    _promtool_case(tmp_path, [
        {"series": f"k3dm_argocd_cve_removed_by_upgrade{{{labels_a}}}", "values": "12+0x15 stale"},
        {"series": f"k3dm_argocd_cve_removed_by_upgrade{{{labels_b}}}", "values": "_x16 4+0x20"},
        {"series": 'k3dm_argocd_cve_open{job="k3dm-argocd-cve-scan",severity="HIGH"}', "values": "26+0x40"},
        {"series": 'k3dm_argocd_cve_open{job="k3dm-argocd-cve-scan",severity="CRITICAL"}', "values": "1+0x40"},
    ], [
        {"eval_time": "14m", "alertname": ALERTS[0], "exp_alerts": []},
        {"eval_time": "15m", "alertname": ALERTS[0], "exp_alerts": [{
            "exp_labels": {"severity": "warning", "group": "argocd-cve", "cluster": "hub"},
            "exp_annotations": {"summary": "A newer Argo CD version removes serious CVEs",
                "description": "Argo CD v3.6.7 (chart 10.21.2) removes 12 of 27 HIGH and CRITICAL CVEs of v3.5.13. The upgrade of the hub is done by hand."},
        }]},
        {"eval_time": "16m", "alertname": ALERTS[0], "exp_alerts": [{
            "exp_labels": {"severity": "warning", "group": "argocd-cve", "cluster": "hub"},
            "exp_annotations": {"summary": "A newer Argo CD version removes serious CVEs",
                                "description": "Argo CD v3.7.1 (chart 10.22.0) removes 4 of 27 HIGH and CRITICAL CVEs of v3.6.7. The upgrade of the hub is done by hand."},
        }]},
        {"eval_time": "36m", "alertname": ALERTS[0], "exp_alerts": [{
            "exp_labels": {"severity": "warning", "group": "argocd-cve", "cluster": "hub"},
            "exp_annotations": {"summary": "A newer Argo CD version removes serious CVEs",
                                "description": "Argo CD v3.7.1 (chart 10.22.0) removes 4 of 27 HIGH and CRITICAL CVEs of v3.6.7. The upgrade of the hub is done by hand."},
        }]},
    ])
    _promtool_case(tmp_path / "resolved", [
        {"series": f"k3dm_argocd_cve_removed_by_upgrade{{{labels_a}}}", "values": "12+0x15 0+0x20"},
        {"series": 'k3dm_argocd_cve_open{job="k3dm-argocd-cve-scan",severity="HIGH"}', "values": "26+0x40"},
        {"series": 'k3dm_argocd_cve_open{job="k3dm-argocd-cve-scan",severity="CRITICAL"}', "values": "1+0x40"},
    ], [
        {"eval_time": "15m", "alertname": ALERTS[0], "exp_alerts": [{"exp_labels": {
            "severity": "warning", "group": "argocd-cve", "cluster": "hub"},
            "exp_annotations": {"summary": "A newer Argo CD version removes serious CVEs",
                                "description": "Argo CD v3.6.7 (chart 10.21.2) removes 12 of 27 HIGH and CRITICAL CVEs of v3.5.13. The upgrade of the hub is done by hand."}}]},
        {"eval_time": "16m", "alertname": ALERTS[0], "exp_alerts": []},
    ])
    group = _rules()
    upgrade = next(r for r in group["rules"] if r["alert"] == ALERTS[0])
    assert "max(" in upgrade["expr"]


def test_stale_and_never_ran_thresholds(tmp_path: Path) -> None:
    stale = [{"series": 'k3dm_argocd_cve_scan_last_success_timestamp_seconds{job="k3dm-argocd-cve-scan"}',
              "values": "0+0x2400"}]
    _promtool_case(tmp_path / "stale", stale, [
        {"eval_time": "35h", "alertname": ALERTS[1], "exp_alerts": []},
        {"eval_time": "37h", "alertname": ALERTS[1], "exp_alerts": [{"exp_labels": {
            "severity": "warning", "group": "argocd-cve", "cluster": "hub"},
            "exp_annotations": {"summary": "Argo CD CVE scan has not succeeded for 36 hours",
                                "description": "The Argo CD CVE scan has not successfully reported to Prometheus for more than 36 hours; check the CronJob and Pushgateway."}}]},
        {"eval_time": "48h", "alertname": ALERTS[2], "exp_alerts": []},
    ])
    _promtool_case(tmp_path / "never", [], [
        {"eval_time": "47h", "alertname": ALERTS[2], "exp_alerts": []},
        {"eval_time": "48h", "alertname": ALERTS[2], "exp_alerts": [{"exp_labels": {
            "severity": "warning", "group": "argocd-cve", "cluster": "hub"},
            "exp_annotations": {"summary": "Argo CD CVE scan has never succeeded",
                                "description": "No successful Argo CD CVE scan metric exists on the hub."}}]},
    ])


def _receiver(config: dict, labels: dict[str, str]) -> str:
    """The first route whose matchers all hold, as Alertmanager picks it (no route here has `continue`)."""
    for route in config["route"]["routes"]:
        assert "continue" not in route and "routes" not in route
        for matcher in route["matchers"]:
            name, op, value = re.fullmatch(r"(\w+)\s*(=~|=)\s*\"?([^\"]*)\"?", matcher).groups()
            actual = labels.get(name, "")
            if not (actual == value if op == "=" else re.fullmatch(value, actual)):
                break
        else:
            return route["receiver"]
    return config["route"]["receiver"]


def test_the_three_alerts_go_to_the_warning_mailbox() -> None:
    config = yaml.safe_load((ROOT / "scripts/etc/prometheus/alertmanager.yaml.tmpl").read_text())
    rules = {rule["alert"]: rule["labels"] for rule in _rules()["rules"]}
    assert set(rules) == set(ALERTS)
    for alert, labels in rules.items():
        assert _receiver(config, {"alertname": alert, **labels}) == "platform-warning"
    assert _receiver(config, {"alertname": "x", "severity": "critical", "cluster": "hub"}) == "sms-critical"
    assert _receiver(config, {"alertname": "x", "severity": "info"}) == "null"
