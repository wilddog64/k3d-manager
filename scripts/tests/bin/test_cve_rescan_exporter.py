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
    helpers = [node for node in tree.body if isinstance(node, ast.FunctionDef) and node.name in ("esc", "num", "timestamp", "event_payload", "cve_ids", "reintroduced_rows", "reintroduced_metric_lines", "refresh_cve_ledgers", "utc_seconds", "fmt_duration", "timeline_rows", "timeline_metric_lines")]
    env = {"ssl": ssl, "json": json, "datetime": __import__("datetime").datetime, "BaseHTTPRequestHandler": BaseHTTPRequestHandler, "sys": __import__("sys")}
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
    env = namespace_for("refresh_remediation_events", "refresh_cve_ledgers", "reintroduced_rows", "Handler", "security_fields", "remediation_metric_lines", "reintroduced_metric_lines")
    env.update({"BASE": "https://stub", "TOKEN": "fixture", "CA": "/fake/ca", "state": {}, "report_created_state": {}, "image_scan_coverage_state": {}, "remediation_state": [], "e2e_state": [], "hermes_state": {}, "reintroduced_state": [], "cve_ledger_refresh_ok": 1, "live_image_advanced": lambda event: False})
    item1 = {"metadata": {"name": "e1"}, "data": {"state": "applied", "service": "svc", "created_at": "2026-01-01T00:00:00Z", "event.json": json.dumps({"id": "e1", "service": "svc", "requested_at": "2026-01-01T00:00:00Z", "cve_ids": "HIGH|CVE-1|1"}), "security_verification_state": "still_detected", "security_remaining_target_ids": "CVE-1;CVE-2"}}
    item2 = {"metadata": {"name": "e2"}, "data": {"state": "failed", "service": "svc2", "created_at": "2026-01-02T00:00:00Z", "event.json": json.dumps({"id": "e2", "service": "svc2", "requested_at": "2026-01-02T00:00:00Z"})}}
    class Response:
        def __enter__(self): return self
        def __exit__(self, *args): return False
        def read(self, *args): return json.dumps({"items": [item1, item2]}).encode()
    called = []
    env["urlopen"] = lambda *args, **kwargs: (called.append(args), Response())[1]
    env["Request"] = lambda url: type("Req", (), {"full_url": url, "add_header": lambda *args: None})()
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


def test_reintroduced_rows_states_and_unknowns():
    rows_fn = namespace_for("reintroduced_rows")["reintroduced_rows"]
    ledger = {"metadata": {"labels": {"k3dm.k3d.io/cve-ledger-service": "svc"}}, "data": {
        "register.json": json.dumps({
            "CVE-OPEN": {"verified_at": "2026-01-01T00:00:00Z", "fixed_by": "fix-1", "verified_digest": "sha256:" + "a" * 64},
            "CVE-CLOSED": {"verified_at": "2026-03-01T00:00:00Z", "fixed_by": "fix-2", "verified_digest": "sha256:" + "b" * 64},
        }),
        "reintroduced.json": json.dumps({
            "CVE-OPEN": {"cluster": "c", "state": "reintroduced", "detected_at": "2026-02-01T00:00:00Z", "last_seen_at": "2026-02-02T00:00:00Z", "back_in_digest": "sha256:" + "c" * 64},
            "CVE-CLOSED": {"cluster": "c", "state": "drift", "detected_at": "2026-02-01T00:00:00Z"},
            "CVE-ORPHAN": {"state": "drift", "detected_at": "2026-02-01T00:00:00Z"},
            "CVE-UNKNOWN": {},
        }),
    }}
    rows = rows_fn([ledger, {"data": {"register.json": "not-json", "reintroduced.json": "{}"}}])
    by_cve = {row["cve"]: row for row in rows}
    assert by_cve["CVE-OPEN"]["state"] == "reintroduced"
    assert by_cve["CVE-CLOSED"]["state"] == "closed"
    assert by_cve["CVE-ORPHAN"]["state"] == "orphaned"
    assert by_cve["CVE-UNKNOWN"]["state"] == "orphaned"
    assert by_cve["CVE-UNKNOWN"]["fixed_by"] == "unknown"
    assert by_cve["CVE-OPEN"]["verified_digest"] == "sha256:" + "a" * 12
    assert by_cve["CVE-OPEN"]["back_in_digest"] == "sha256:" + "c" * 12
    assert all(value != "" for row in rows for value in row.values())
    assert len(rows) == 4


def test_reintroduced_rows_bounded_open_first_and_emitted(monkeypatch):
    env = namespace_for("refresh_remediation_events", "refresh_cve_ledgers", "reintroduced_rows", "Handler", "security_fields", "remediation_metric_lines", "reintroduced_metric_lines")
    env.update({"BASE": "https://stub", "TOKEN": "fixture", "CA": "/fake/ca", "state": {}, "report_created_state": {}, "image_scan_coverage_state": {}, "remediation_state": [], "e2e_state": [], "hermes_state": {}, "reintroduced_state": [{"service": "svc", "cluster": "c", "cve": "CVE-OLD", "state": "drift", "fixed_by": "old", "fixed_at": "then", "verified_digest": "v", "back_in_digest": "b", "detected_at": "2000", "last_seen_at": "2000"}], "cve_ledger_refresh_ok": 1, "live_image_advanced": lambda event: False})
    rows = {"CVE-%03d" % i: {"cluster": "c", "state": "drift", "detected_at": "2026-%02d-01T00:00:00Z" % ((i % 12) + 1), "last_seen_at": "2026-12-01T00:00:00Z"} for i in range(600)}
    register = {cve: {"verified_at": ("2027-01-01T00:00:00Z" if int(cve[4:]) < 200 else "2025-01-01T00:00:00Z"), "fixed_by": "fix", "verified_digest": "sha256:" + "a" * 64} for cve in rows}
    rows["CVE-OPEN"] = {"cluster": 'c\"\n', "state": "reintroduced", "detected_at": "2026-12-31T00:00:00Z", "last_seen_at": "2026-12-31T00:00:00Z", "back_in_digest": "sha256:" + "b" * 64}
    register["CVE-OPEN"] = {"verified_at": "2025-01-01T00:00:00Z", "fixed_by": "fix\"\n", "verified_digest": "sha256:" + "a" * 64}
    ledger = {"metadata": {"labels": {"k3dm.k3d.io/cve-ledger-service": "svc"}}, "data": {"register.json": json.dumps(register), "reintroduced.json": json.dumps(rows)}}
    item = {"metadata": {"name": "event"}, "data": {"state": "applied", "service": "svc", "created_at": "2026-01-01T00:00:00Z", "event.json": json.dumps({"id": "e1", "service": "svc", "requested_at": "2026-01-01T00:00:00Z"})}}
    class Response:
        def __init__(self, body): self.body = body
        def __enter__(self): return self
        def __exit__(self, *args): return False
        def read(self, *args): return json.dumps(self.body).encode()
    responses = [Response({"items": [item]}), Response({"items": [ledger]})]
    env["urlopen"] = lambda *args, **kwargs: responses.pop(0)
    env["Request"] = lambda url: type("Req", (), {"full_url": url, "add_header": lambda *args: None})()
    monkeypatch.setattr(ssl, "create_default_context", lambda **kwargs: object())
    env["refresh_remediation_events"]()
    assert len(env["reintroduced_state"]) == 500
    assert env["reintroduced_state"][0]["cve"] == "CVE-OPEN"
    assert env["reintroduced_state"][0]["state"] == "reintroduced"
    assert all(row["state"] not in ("closed", "orphaned") for row in env["reintroduced_state"][:400])
    assert any(row["state"] == "closed" for row in env["reintroduced_state"][400:])
    handler = env["Handler"]
    import io
    request = object.__new__(handler)
    request.path = "/metrics"; request.wfile = io.BytesIO()
    request.send_response = lambda code: None; request.send_header = lambda *args: None; request.end_headers = lambda: None
    request.do_GET()
    page = request.wfile.getvalue().decode()
    sample = next(line for line in page.splitlines() if line.startswith("cve_reintroduced_info{"))
    assert 'service="svc"' in sample and 'cluster="c\\\"\\n"' in sample
    assert 'fixed_by="fix\\\"\\n"' in sample
    assert "cve_ledger_refresh_ok 1" in page
    assert "# HELP cve_reintroduced_info" in page and "# TYPE cve_reintroduced_info gauge" in page

    previous = env["reintroduced_state"]
    updated_item = {"metadata": {"name": "event-2"}, "data": {"state": "applied", "service": "svc", "created_at": "2026-01-03T00:00:00Z", "event.json": json.dumps({"id": "e2", "service": "svc", "requested_at": "2026-01-03T00:00:00Z"})}}
    def urlopen(request, **kwargs):
        if "cve-ledger" in request.full_url:
            raise OSError("ledger unavailable")
        return Response({"items": [updated_item]})
    env["urlopen"] = urlopen
    env["refresh_remediation_events"]()
    assert env["reintroduced_state"] == previous
    assert [event["event_id"] for event in env["remediation_state"]] == ["e2"]
    request = object.__new__(handler)
    request.path = "/metrics"; request.wfile = io.BytesIO()
    request.send_response = lambda code: None; request.send_header = lambda *args: None; request.end_headers = lambda: None
    request.do_GET()
    assert "cve_ledger_refresh_ok 0" in request.wfile.getvalue().decode()


def test_reintroduced_rows_survive_nulls_and_sort_unknown_times_last():
    rows_fn = namespace_for("reintroduced_rows")["reintroduced_rows"]
    returned = {"CVE-%03d" % i: {"state": "drift", "detected_at": "2026-01-01T00:00:00Z"} for i in range(500)}
    returned["CVE-NO-TIME"] = {"state": "drift", "cluster": "x" * 5000}
    register = {cve: {"verified_at": "2025-01-01T00:00:00Z"} for cve in returned}
    good = {"metadata": {"labels": None}, "data": {"register.json": json.dumps(register), "reintroduced.json": json.dumps(returned)}}
    rows = rows_fn([{"metadata": None, "data": None}, good])
    assert len(rows) == 500 and rows[0]["service"] == "unknown"
    assert "CVE-NO-TIME" not in [row["cve"] for row in rows]
    del returned["CVE-000"]
    good["data"]["reintroduced.json"] = json.dumps(returned)
    rows = rows_fn([good])
    assert rows[-1]["cve"] == "CVE-NO-TIME" and len(rows[-1]["cluster"]) == 80


def test_timeline_rows_compute_the_range_and_exposure():
    fn = namespace_for("utc_seconds", "fmt_duration", "timeline_rows")["timeline_rows"]
    e = event(1)
    e.update({"state": "applied", "requested_at": "2026-01-02T00:00:00Z", "applied_at": "2026-01-01T01:20:30Z",
              "targets_json": json.dumps([{"id": "CVE-1", "published_date": "2026-01-01T01:00:00Z"}]),
              "timeline_json": json.dumps({"CVE-1": {"fix_first_seen": "2026-01-01T01:00:05Z", "last_scan_without_fix": "2025-12-31T01:00:03Z", "published": "2026-01-01T01:00:00Z"}})})
    rows, dropped = fn([e])
    assert dropped == 0 and len(rows) == 1
    assert rows[0]["delay_min"] == "0d 00h 20m"
    assert rows[0]["delay_max"] == "1d 00h 21m"
    assert rows[0]["exposure"] == "0d 00h 20m"
    e["timeline_json"] = json.dumps({"CVE-1": {"fix_first_seen": "2025-12-31T00:00:00Z", "last_scan_without_fix": "2026-01-01T01:00:00Z"}})
    rows, _ = fn([e])
    assert rows[0]["delay_min"] == rows[0]["delay_max"] == "unknown"


def test_timeline_rows_never_show_zero_or_negative_for_missing_data():
    fn = namespace_for("utc_seconds", "fmt_duration", "timeline_rows")["timeline_rows"]
    base = event(1)
    base.update({"state": "applied", "requested_at": "2026-01-02T00:00:00Z", "applied_at": "2026-01-01T01:20:30Z",
                 "targets_json": json.dumps([{"id": "CVE-1", "published_date": "2026-01-03T00:00:00Z"}])})
    rows, _ = fn([base])
    assert rows[0]["fix_first_seen"] == rows[0]["delay_min"] == rows[0]["delay_max"] == "unknown"
    base["timeline_json"] = json.dumps({"CVE-1": {"fix_first_seen": "2026-01-01T01:00:00Z", "last_scan_without_fix": "", "published": "2026-01-03T00:00:00Z"}})
    rows, _ = fn([base])
    assert rows[0]["fix_first_seen"] == "on or before 2026-01-01T01:00:00Z"
    assert rows[0]["delay_max"] == rows[0]["exposure"] == "unknown"
    base["state"] = "failed"
    rows, _ = fn([base])
    assert rows[0]["patch_live"] == "not yet" and rows[0]["delay_min"] == rows[0]["delay_max"] == rows[0]["exposure"] == "unknown"


def test_timeline_rows_reject_naive_dates_and_fall_back_to_target_publication():
    fn = namespace_for("utc_seconds", "fmt_duration", "timeline_rows")["timeline_rows"]
    e = event(1)
    e.update({"state": "applied", "requested_at": "2026-12-20T00:00:00Z", "applied_at": "2026-12-21T00:00:00Z",
              "targets_json": json.dumps([{"id": "CVE-1", "published_date": "2026-01-02T00:00:00Z"}]),
              "timeline_json": json.dumps({"CVE-1": {"fix_first_seen": "2026-12-20T00:00:00"}})})
    rows, _ = fn([e])
    assert rows[0]["published"] == "2026-01-02T00:00:00Z"
    assert rows[0]["fix_first_seen"] == "unknown"


def test_timeline_rows_bound_labels_timestamps_and_target_ids():
    env = namespace_for("utc_seconds", "fmt_duration", "timeline_rows")
    fn = env["timeline_rows"]
    e = event("e" * 5000)
    e.update({"service": "s" * 5000, "cluster": "c" * 5000, "state": "applied",
              "requested_at": "2026-12-20T00:00:00Z", "applied_at": "2026-12-21T00:00:00Z",
              "targets_json": json.dumps([{"id": "x" * 65}, {"id": "y" * 64}]),
              "timeline_json": json.dumps({"y" * 64: {"fix_first_seen": "2026-12-20T00:00:00." + "1" * 1000 + "Z",
                                                     "published": "2026-12-20T00:00:00." + "1" * 1000 + "Z"}})})
    long_fraction = "2026-12-20T00:00:00." + "1" * 1000 + "Z"
    assert env["utc_seconds"](long_fraction) is None
    rows, _ = fn([e])
    assert len(rows) == 1 and rows[0]["cve"] == "y" * 64
    assert len(rows[0]["service"]) == len(rows[0]["cluster"]) == len(rows[0]["event"]) == 80
    assert rows[0]["published"] == rows[0]["fix_first_seen"] == "unknown"


def test_timeline_rows_order_same_time_events_descending_then_cves_ascending():
    fn = namespace_for("utc_seconds", "fmt_duration", "timeline_rows")["timeline_rows"]
    events = []
    for event_id, ids in (("event-a", ["CVE-Z", "CVE-A"]), ("event-b", ["CVE-Y", "CVE-B"])):
        e = event(event_id)
        e.update({"event_id": event_id, "requested_at": "2026-12-20T00:00:00Z",
                  "targets_json": json.dumps([{"id": cve} for cve in ids]), "timeline_json": "{}"})
        events.append(e)
    rows, _ = fn(events)
    assert [(row["event"], row["cve"]) for row in rows] == [
        ("event-b", "CVE-B"), ("event-b", "CVE-Y"), ("event-a", "CVE-A"), ("event-a", "CVE-Z")]


def test_timeline_rows_bounded_and_emitted(monkeypatch):
    env = namespace_for("utc_seconds", "fmt_duration", "timeline_rows", "timeline_metric_lines")
    events = []
    for i in range(300):
        e = event(i)
        e.update({"requested_at": "%04d-01-01T00:00:00Z" % (2026 + i),
                  "targets_json": json.dumps([{"id": "CVE-%d-%d" % (i, n)} for n in range(5)]),
                  "timeline_json": "{}"})
        events.append(e)
    rows, dropped = env["timeline_rows"](events)
    assert len(rows) == 500 and dropped == 1000
    assert rows[0]["event"] == "299"
    lines = env["timeline_metric_lines"](events)
    assert any(line.startswith("# HELP cve_remediation_timeline_rows_dropped") for line in lines)
    assert "# TYPE cve_remediation_timeline_rows_dropped gauge" in lines
    assert "cve_remediation_timeline_rows_dropped 1000" in lines


    env = namespace_for("refresh_remediation_events", "Handler", "security_fields", "remediation_metric_lines",
                       "reintroduced_metric_lines", "timeline_rows", "timeline_metric_lines")
    env.update({"BASE": "https://stub", "TOKEN": "fixture", "CA": "/fake/ca", "state": {},
                "report_created_state": {}, "image_scan_coverage_state": {}, "remediation_state": [],
                "e2e_state": [], "hermes_state": {}, "reintroduced_state": [], "cve_ledger_refresh_ok": 1,
                "live_image_advanced": lambda event: False, "refresh_cve_ledgers": lambda: None})
    items = []
    for i in range(200):
        requested = "%04d-01-01T00:00:00Z" % (2026 + i)
        targets = [{"id": "CVE-%03d-%d" % (i, n), "package": "pkg-%d" % n,
                    "published_date": "2026-01-01T00:00:00Z"} for n in range(5)]
        if i == 199:
            targets.append({"id": targets[0]["id"], "package": "second-package"})
        timeline = {target["id"]: {"fix_first_seen": "2026-01-01T00:00:00Z",
                                    "last_scan_without_fix": "2025-12-31T00:00:00Z",
                                    "published": "2026-01-01T00:00:00Z"} for target in targets}
        payload = {"id": "e%03d" % i, "service": 'svc"\n', "cluster": "cluster-a", "requested_at": requested}
        items.append({"metadata": {"name": "event-%03d" % i}, "data": {
            "state": "applied", "service": 'svc"\n', "created_at": requested,
            "applied_at": "2026-01-02T00:00:00Z", "event.json": json.dumps(payload),
            "targets.json": json.dumps(targets), "timeline.json": json.dumps(timeline)}})

    class Response:
        def __enter__(self): return self
        def __exit__(self, *args): return False
        def read(self, *args): return json.dumps({"items": items}).encode()

    env["urlopen"] = lambda *args, **kwargs: Response()
    env["Request"] = lambda url: type("Req", (), {"full_url": url, "add_header": lambda *args: None})()
    monkeypatch.setattr(ssl, "create_default_context", lambda **kwargs: object())
    env["refresh_remediation_events"]()
    assert len(env["remediation_state"]) == 200
    assert env["remediation_state"][0]["targets_json"]
    request = object.__new__(env["Handler"])
    import io
    request.path = "/metrics"; request.wfile = io.BytesIO()
    request.send_response = lambda code: None; request.send_header = lambda *args: None; request.end_headers = lambda: None
    request.do_GET()
    page = request.wfile.getvalue().decode()
    rows = [line for line in page.splitlines() if line.startswith("cve_remediation_timeline_info{")]
    assert len(rows) == 500
    assert "cve_remediation_timeline_rows_dropped 500" in page
    assert '# HELP cve_remediation_timeline_rows_dropped' in page
    assert '# TYPE cve_remediation_timeline_rows_dropped gauge' in page
    assert 'service="svc\\"\\n"' in rows[0]
    first_event_rows = [line for line in rows if 'event="e199"' in line]
    assert sum('cve="CVE-199-0"' in line for line in first_event_rows) == 1
    assert all('service=' in line for line in rows)

def test_fmt_duration_and_utc_seconds():
    env = namespace_for("utc_seconds", "fmt_duration")
    fmt, utc = env["fmt_duration"], env["utc_seconds"]
    assert fmt(0) == "0d 00h 00m"
    assert fmt(59) == "0d 00h 00m" and fmt(59, round_up=True) == "0d 00h 01m"
    assert fmt(93780) == "1d 02h 03m"
    assert fmt(None) == fmt(-1) == "unknown"
    assert utc("2026-01-01T00:00:00Z") == utc("2026-01-01T00:00:00+00:00")
    assert utc("2026-01-01T00:00:00") is None and utc("garbage") is None
