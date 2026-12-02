"""Fixed-path, read-only test run endpoint checks."""

import importlib.machinery
import importlib.util
from pathlib import Path
import sys
from datetime import datetime, timedelta, timezone

import pytest

ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT / "scripts/lib"))
spec = importlib.util.spec_from_loader("webhook_test_runs", importlib.machinery.SourceFileLoader(
    "webhook_test_runs", str(ROOT / "bin/k3dm-webhook")))
wh = importlib.util.module_from_spec(spec)
spec.loader.exec_module(wh)


def invoke(path, role, monkeypatch, loaded=None):
    captured = {}
    monkeypatch.setattr(wh, "_rate_limited", lambda _key: False)
    monkeypatch.setattr(wh, "_load_test_run", lambda: loaded)
    monkeypatch.setattr(wh, "_spawn_capture_text", lambda *a, **k: (_ for _ in ()).throw(AssertionError("spawn")))
    handler = object.__new__(wh._Handler)
    handler.path = path
    handler.headers = {}
    handler._token_role = role
    handler._auth = lambda: True
    handler._json = lambda code, body: captured.update(status=code, body=body)
    handler.send_response = lambda *_: None
    wh._Handler.do_GET(handler)
    return captured


@pytest.fixture(autouse=True)
def scratch_store(tmp_path, monkeypatch):
    store = tmp_path / "test-runs"
    assert store.is_relative_to(tmp_path)
    monkeypatch.setattr(wh, "_test_runs_directory", lambda: store)


def test_reader_returns_record_and_does_not_start_work(monkeypatch):
    record = {"schema_version": 1, "finished_at": "2026-12-02T00:00:00Z", "failures": []}
    result = invoke("/api/v1/test-runs/latest", "reader", monkeypatch, (record, 2))
    assert result["status"] == 200
    assert result["body"]["record_status"] == "ok"
    assert result["body"]["age_seconds"] == 2


def test_absent_and_corrupt_record_responses_are_fixed(monkeypatch, tmp_path):
    assert invoke("/api/v1/test-runs/latest", "reader", monkeypatch)["body"] == {"record_status": "no_record"}
    target = wh._test_runs_directory()
    assert target.is_relative_to(tmp_path)
    target.mkdir(parents=True, exist_ok=True)
    (target / "latest.json").write_text("invalid json")
    assert invoke("/api/v1/test-runs/latest", "reader", monkeypatch)["body"] == {
        "record_status": "corrupt_record"}


@pytest.mark.parametrize("path", ["/api/v1/test-runs/latest?f=x", "/api/v1/test-runs/../x"])
def test_no_path_or_query_selection(path, monkeypatch):
    assert invoke(path, "reader", monkeypatch)["status"] == 404


def test_cloud_runner_is_forbidden_and_missing_auth_is_unauthorized(monkeypatch):
    assert invoke("/api/v1/test-runs/latest", "cloud-runner", monkeypatch)["status"] == 403
    handler = object.__new__(wh._Handler)
    handler.headers = {}
    handler._auth = lambda: False
    handler._json = lambda code, body: setattr(handler, "result", (code, body))
    wh._Handler.do_GET(handler)
    assert handler.result[0] == 401


def test_action_is_fixed_zero_argument_and_reader(monkeypatch):
    from webhook.cloud_actions import ACTION_ALLOWLIST
    from importlib.machinery import SourceFileLoader
    spec = importlib.util.spec_from_loader("cloud_bridge_test", SourceFileLoader(
        "cloud_bridge_test", str(ROOT / "bin/k3dm-cloud-bridge")))
    bridge = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(bridge)
    assert ACTION_ALLOWLIST["test-run-diagnostics"] == ("GET", "/api/v1/test-runs/latest", {}, None)
    current = datetime.now(timezone.utc)
    raw = {"schema": 1, "action": "test-run-diagnostics", "args": {}, "requested_by": "agent",
           "requested_at": current.isoformat(), "expires_at": (current + timedelta(minutes=30)).isoformat()}
    assert bridge.validate_request(raw)[1] is None
    assert bridge.validate_request({**raw, "args": {"path": "x"}})[1] == "unexpected argument"


def test_webhook_test_metrics_republish_does_not_record(monkeypatch, tmp_path):
    log_path = tmp_path / "test-all.log"
    log_path.write_text("offline fixture\n")
    assert log_path.is_relative_to(tmp_path)
    calls = []
    monkeypatch.setattr(wh, "PUSHGATEWAY_URL", "")
    monkeypatch.setattr(wh, "_spawn_capture_text",
                        lambda command, **kwargs: (calls.append((command, kwargs)) or (0, "metrics pushed", False)))
    monkeypatch.setattr(wh, "_notify_job", lambda *_args: None)
    wh._publish_test_metrics("job", log_path, 0, 12)
    assert len(calls) == 1
    assert "--record" not in calls[0][0]
