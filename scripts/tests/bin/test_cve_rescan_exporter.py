import ast
import json
import ssl
from http.server import BaseHTTPRequestHandler
from pathlib import Path

import yaml


ROOT = Path(__file__).resolve().parents[3]
EXPORTER = ROOT / "scripts/etc/argocd/platform-ops/vulnerability-inventory-exporter.yaml"


def source():
    docs = list(yaml.safe_load_all(EXPORTER.read_text()))
    return next(doc["data"]["exporter.py"] for doc in docs if doc and doc.get("kind") == "ConfigMap"
                and doc["metadata"]["name"] == "vulnerability-inventory-exporter")


def namespace_for(*names):
    tree = ast.parse(source())
    selected = [node for node in tree.body if isinstance(node, (ast.FunctionDef, ast.ClassDef))
                and node.name in names]
    helpers = [node for node in tree.body if isinstance(node, ast.FunctionDef) and node.name in ("esc", "num", "timestamp", "event_payload", "cve_ids")]
    env = {"ssl": ssl, "json": json, "datetime": __import__("datetime").datetime, "BaseHTTPRequestHandler": BaseHTTPRequestHandler}
    exec(compile(ast.Module(body=helpers + selected, type_ignores=[]), "exporter", "exec"), env)
    return env


def fields():
    return namespace_for("security_fields")["security_fields"]


def test_security_fields_defaults_and_unknown_values():
    fn = fields()
    assert fn({}, "applied")["security_state"] == "pending_scan"
    assert fn({"security_verification_state": ""}, "applied")["security_state"] == "pending_scan"
    assert fn({"security_verification_state": "made_up"}, "applied")["security_state"] == "inconclusive"
    assert fn({}, "failed")["security_state"] == "not_applicable"
    for value in ("pending_scan", "verified_eliminated", "still_detected", "scan_failed", "inconclusive"):
        assert fn({"security_verification_state": value}, "applied")["security_state"] == value


def test_security_fields_never_returns_empty_strings():
    fn = fields()
    applied = fn({}, "applied")
    assert all(value for value in applied.values()) and applied["security_reason"] == "unknown"
    failed = fn({}, "failed")
    assert failed.pop("security_state") == "not_applicable" and len(failed) == 7
    assert set(failed.values()) == {"n/a"}
    eliminated = fn({"security_verification_state": "verified_eliminated", "security_remaining_target_count": "0"}, "applied")
    assert eliminated["remaining_target_ids"] == "none" and eliminated["remaining_target_count"] == "0"
    assert fn({"security_verification_state": "still_detected", "security_remaining_target_ids": "CVE-1"}, "applied")["remaining_target_ids"] == "CVE-1"


def event(i, state="applied", security_state="still_detected"):
    labels = {"event_id": str(i), "cluster": "c", "namespace": "n", "service": "svc", "image_repository": "repo", "to_image": "repo@sha", "display_state": state, "current": True, "requested_seconds": "1", "applied_seconds": "2", "cve_ids": "CVE-1", "requested_at": "now", "applied_at": "now", "display_reason": "reason", "security_state": security_state}
    labels.update({key: "unknown" for key in ("security_reason", "scanned_at", "db_updated_at", "target_count", "remaining_target_count", "remaining_target_ids", "scanner_version")})
    return labels


def test_event_info_carries_rescan_labels_and_series_count_is_unchanged():
    lines = namespace_for("remediation_metric_lines")["remediation_metric_lines"]([event(i) for i in range(200)])
    info = [line for line in lines if line.startswith("cve_remediation_event_info{")]
    assert len(info) == 200
    for label in ("security_state", "security_reason", "scanned_at", "db_updated_at", "target_count",
                  "remaining_target_count", "remaining_target_ids", "scanner_version"):
        assert all("," + label + '="' in line for line in info), label
    assert sum(line.startswith("cve_remediation_security_state{") for line in lines) == 200


def test_existing_remediation_series_keep_their_labels():
    lines = namespace_for("remediation_metric_lines")["remediation_metric_lines"]([event(1)])
    expected = '{event_id="1",cluster="c",namespace="n",service="svc",image_repository="repo",to_image="repo@sha",state="applied",current="true"}'
    for metric in ("cve_remediation_state", "cve_remediation_requested_timestamp_seconds", "cve_remediation_applied_timestamp_seconds"):
        assert next(line for line in lines if line.startswith(metric + "{" )).split("}")[0] + "}" == metric + expected


def test_remaining_ids_are_bounded():
    got = fields()({"security_verification_state": "still_detected", "security_remaining_target_ids": "x" * 300}, "applied")
    assert len(got["remaining_target_ids"]) == 256


def test_failed_events_are_not_applicable_in_the_security_series():
    lines = namespace_for("remediation_metric_lines")["remediation_metric_lines"]([event(1, "failed", "not_applicable"), event(2)])
    samples = [line for line in lines if line.startswith("cve_remediation_security_state{")]
    assert len(samples) == 2 and sum('security_state="not_applicable"' not in line for line in samples) == 1


def test_rescan_fields_reach_the_metrics_page(monkeypatch):
    env = namespace_for("refresh_remediation_events", "Handler", "security_fields", "remediation_metric_lines")
    env.update({"BASE": "https://stub", "TOKEN": "fixture", "CA": "/fake/ca", "state": {}, "report_created_state": {}, "image_scan_coverage_state": {}, "remediation_state": [], "e2e_state": [], "hermes_state": {}, "live_image_advanced": lambda event: False})
    item1 = {"metadata": {"name": "e1"}, "data": {"state": "applied", "service": "svc", "created_at": "2026-01-01T00:00:00Z", "event.json": json.dumps({"id": "e1", "service": "svc", "requested_at": "2026-01-01T00:00:00Z", "cve_ids": "HIGH|CVE-1|1"}), "security_verification_state": "still_detected", "security_remaining_target_ids": "CVE-1;CVE-2"}}
    item2 = {"metadata": {"name": "e2"}, "data": {"state": "failed", "service": "svc2", "created_at": "2026-01-02T00:00:00Z", "event.json": json.dumps({"id": "e2", "service": "svc2", "requested_at": "2026-01-02T00:00:00Z"})}}
    class Response:
        def __enter__(self): return self
        def __exit__(self, *args): return False
        def read(self, *args): return json.dumps({"items": [item1, item2]}).encode()
    called = []
    env["urlopen"] = lambda *args, **kwargs: (called.append(args), Response())[1]
    env["Request"] = lambda url: type("Req", (), {"add_header": lambda *args: None})()
    monkeypatch.setattr(ssl, "create_default_context", lambda **kwargs: object())
    env["refresh_remediation_events"]()
    assert called and len(env["remediation_state"]) == 2
    handler = env["Handler"]
    # Exercise the actual handler with a small writable response stream.
    import io
    request = object.__new__(handler)
    request.path = "/metrics"; request.wfile = io.BytesIO()
    request.send_response = lambda code: None; request.send_header = lambda *args: None; request.end_headers = lambda: None
    request.do_GET()
    page = request.wfile.getvalue().decode()
    def samples(metric):
        return [line for line in page.splitlines() if line.startswith(metric + "{")]
    assert sum("CVE-1;CVE-2" in line for line in samples("cve_remediation_event_info")) == 1
    assert sum('security_state="still_detected"' in line for line in samples("cve_remediation_security_state")) == 1
    assert sum('security_state="not_applicable"' in line for line in samples("cve_remediation_security_state")) == 1
    assert "# HELP cve_remediation_security_state" in page and "# TYPE cve_remediation_security_state gauge" in page
    for metric in ("cve_remediation_state", "cve_remediation_requested_timestamp_seconds",
                   "cve_remediation_applied_timestamp_seconds", "cve_remediation_event_info"):
        assert len(samples(metric)) == 2, metric
