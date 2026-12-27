"""Prometheus and Alertmanager contract for the webhook delivery alert."""

from pathlib import Path
import json
import re
import subprocess
import sys

import yaml

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from promtool_helper import resolve_promtool  # noqa: E402

ROOT = Path(__file__).parents[3]
RULE = ROOT / "scripts/etc/prometheus/rules/alert-delivery.yaml"
ALERTMANAGER = ROOT / "scripts/etc/prometheus/alertmanager.yaml.tmpl"
ALERTMANAGER_CONFIG = ROOT / "scripts/etc/argocd/platform-ops/alertmanager-config.yaml"
ALERT_NAME = "AlertWebhookDeliveryFailing"


def prom_rule():
    document = yaml.safe_load(RULE.read_text())
    assert document["kind"] == "PrometheusRule"
    assert document["metadata"]["namespace"] == "monitoring"
    group = document["spec"]["groups"][0]
    return group, group["rules"][0]


def run_rules(tmp_path, value_series, expected_alerts):
    assert tmp_path.name.startswith("test_")
    group, rule = prom_rule()
    rules = {
        "groups": [{
            "name": group["name"],
            "interval": group["interval"],
            "rules": [rule],
        }]
    }
    tests = {
        "rule_files": ["rules.yml"],
        "evaluation_interval": "1m",
        "tests": [{
            "interval": "1m",
            "input_series": value_series,
            "alert_rule_test": expected_alerts,
        }],
    }
    (tmp_path / "rules.yml").write_text(yaml.safe_dump(rules, sort_keys=False))
    tests_text = yaml.safe_dump(tests, sort_keys=False)
    for series in value_series:
        values = series["values"]
        tests_text = tests_text.replace(f"values: {values}", f"values: {json.dumps(values)}")
    (tmp_path / "tests.yml").write_text(tests_text)
    result = subprocess.run([resolve_promtool(), "test", "rules", "tests.yml"],
                            cwd=tmp_path, text=True, capture_output=True)
    assert result.returncode == 0, result.stdout + result.stderr


def failed_webhook(values):
    return {
        "series": 'alertmanager_notifications_failed_total{namespace="monitoring",integration="webhook"}',
        "values": values,
    }


def alert_at(eval_time):
    _, rule = prom_rule()
    return {
        "eval_time": eval_time,
        "alertname": ALERT_NAME,
        "exp_alerts": [{
            "exp_labels": {"alertname": ALERT_NAME, **rule["labels"], "integration": "webhook"},
            "exp_annotations": rule["annotations"],
        }],
    }


def test_fires_when_deliveries_keep_failing(tmp_path):
    run_rules(tmp_path, [failed_webhook("0+1x45")], [alert_at("31m")])


def test_quiet_for_one_failure(tmp_path):
    run_rules(tmp_path, [failed_webhook("0x5 1x30")], [
        {"eval_time": f"{minute}m", "alertname": ALERT_NAME, "exp_alerts": []} for minute in range(1, 37)])


def test_quiet_when_only_email_fails(tmp_path):
    email_failure = {
        "series": 'alertmanager_notifications_failed_total{namespace="monitoring",integration="email"}',
        "values": "0+1x45",
    }
    run_rules(tmp_path, [email_failure], [{"eval_time": "31m",
                "alertname": ALERT_NAME, "exp_alerts": []}])


def _matcher_matches(matcher, labels):
    key, operator, value = re.fullmatch(r'\s*(\w+)\s*(=~|!~|=|!=)\s*"?([^"\n]*)"?\s*', matcher).groups()
    actual = labels.get(key, "")
    if operator == "=":
        return actual == value
    if operator == "!=":
        return actual != value
    if operator == "=~":
        return re.fullmatch(value, actual) is not None
    return re.fullmatch(value, actual) is None


def _route_matches(route, labels):
    return all(_matcher_matches(item, labels) for item in route.get("matchers", []))


def test_goes_to_email_and_never_to_the_webhook():
    _, rule = prom_rule()
    labels = {"alertname": rule["alert"], **rule["labels"]}
    config = yaml.safe_load(ALERTMANAGER.read_text())
    selected = config["route"]["receiver"]
    for route in config["route"].get("routes", []):
        if _route_matches(route, labels):
            selected = route["receiver"]
            break
    receiver = next(item for item in config["receivers"] if item["name"] == selected)
    assert selected == "platform-warning"
    assert receiver.get("email_configs")
    assert not receiver.get("webhook_configs")

    alert_config = yaml.safe_load(ALERTMANAGER_CONFIG.read_text())
    root_matchers = alert_config["spec"]["route"].get("matchers", [])
    assert not all(_matcher_matches(
        f'{item["name"]} {item["matchType"]} "{item["value"]}"', labels)
        for item in root_matchers
    )


def test_the_text_names_the_repair():
    _, rule = prom_rule()
    description = rule["annotations"]["description"]
    for expected in (
        "Diagnosis in Slack", "CVE repair", "~/Library/Logs/k3dm-webhook.log",
        "401", "make rotate-webhook-token RESYNC=1", "by e-mail",
    ):
        assert expected in description
