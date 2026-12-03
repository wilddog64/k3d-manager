"""Offline tests for webhook notification route resolution, persistence, and no-spill."""

import base64
import importlib.util
from importlib.machinery import SourceFileLoader
import io
import json
import os
from pathlib import Path
import sys
import threading
import types

import pytest

REPO_ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(REPO_ROOT / "scripts" / "lib"))

from webhook import config, lifecycle, notify_routes, render  # noqa: E402

try:
    from webhook import commands as _commands_module  # noqa: E402
except ImportError:
    import webhook  # noqa: E402

    _commands_module = types.ModuleType("webhook.commands")

    def _fallback_set_status(job_dir, status, **_fields):
        Path(job_dir, "status").write_text(status)

    _commands_module.set_status = _fallback_set_status
    webhook.commands = _commands_module
    sys.modules["webhook.commands"] = _commands_module
    _COMMANDS_AVAILABLE = False
else:
    _COMMANDS_AVAILABLE = all(hasattr(_commands_module, name) for name in (
        "set_status", "record_pid", "process_start_tv", "process_matches",
    ))

_WEBHOOK = REPO_ROOT / "bin" / "k3dm-webhook"
_spec = importlib.util.spec_from_file_location(
    "k3dm_webhook_notify_route",
    _WEBHOOK,
    loader=SourceFileLoader("k3dm_webhook_notify_route", str(_WEBHOOK)),
)
wh = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(wh)
_REAL_RUNNING_CLUSTER_JOB = wh._running_cluster_job

_DEFAULT_CHANNEL = "CDEFAULT1"
_WEBHOOK_URL = "https://hooks.slack.com/services/T00000000/B00000000/testwebhook"

# Captured via P-SLACK probe on m4-air.local at 2026-11-26T21:34:25+00:00:
# chat.postMessage to nonexistent channel C0000000000 reply:
# {"error": "channel_not_found", "ok": false}
_P_SLACK_CHANNEL_NOT_FOUND = {"error": "channel_not_found", "ok": False}

# Golden baselines for unrouted requests (captured on base commit 496479d7):
_GOLDEN_UNROUTED_MAKE = {
    "status": 202,
    "response": {"job_id": "11111111", "status": "queued"},
    "job_files": {"status": "queued", "target": "test-all", "via": "webhook"},
    "post_http_calls": [],
    "notify_payload": {"channel": _DEFAULT_CHANNEL, "text": "unrouted make notice"},
    "delivery_route": "bot_fallback",
}
_GOLDEN_UNROUTED_CLUSTER_UP = {
    "status": 202,
    "response": {"job_id": "22222222", "status": "queued"},
    "job_files": {"status": "queued", "action": "up", "provider": "aws"},
    "post_http_calls": [],
    "notify_payload": {"channel": _DEFAULT_CHANNEL, "text": "unrouted cluster notice"},
    "delivery_route": "bot_fallback",
}


class _FakeHTTPResponse:
    def __init__(self, body_bytes):
        self._body = body_bytes

    def read(self):
        return self._body

    def __enter__(self):
        return self

    def __exit__(self, *_exc):
        return False


class _ThreadStub:
    def __init__(self, sink, **kwargs):
        self.kwargs = kwargs
        sink.append(kwargs)

    def start(self):
        pass


def _setup_webhook(monkeypatch, tmp_path, *, routes=None, routes_status="ok",
                   post_message_replies=None, fixed_job_id=None):
    """Isolate webhook state under tmp_path and stub Slack HTTP + route loading."""
    run_dir = tmp_path / "run"
    ledger_path = tmp_path / "commands.jsonl"
    monkeypatch.setenv("K3DM_JOB_DIR", str(tmp_path))
    monkeypatch.setenv("K3DM_RUN_DIR", str(run_dir))
    monkeypatch.setenv("K3DM_COMMAND_LEDGER", str(ledger_path))
    assert Path(os.environ["K3DM_JOB_DIR"]) == tmp_path
    assert Path(os.environ["K3DM_RUN_DIR"]) == run_dir
    assert Path(os.environ["K3DM_COMMAND_LEDGER"]) == ledger_path
    monkeypatch.setattr(wh, "JOB_DIR", tmp_path)
    monkeypatch.setattr(wh, "RUN_DIR", run_dir)
    monkeypatch.setattr(config, "JOB_DIR", tmp_path)
    if getattr(wh, "commands", None) is not None and hasattr(wh.commands, "COMMAND_LEDGER"):
        monkeypatch.setattr(wh.commands, "COMMAND_LEDGER", ledger_path)
    monkeypatch.setattr(lifecycle, "JOB_DIR", tmp_path)
    assert wh.JOB_DIR == tmp_path
    assert lifecycle.JOB_DIR == tmp_path

    monkeypatch.setattr(wh, "SLACK_BOT_TOKEN", "xoxb-test-token")
    monkeypatch.setattr(render, "SLACK_BOT_TOKEN", "xoxb-test-token")
    monkeypatch.setattr(wh, "SLACK_CHANNEL_ID", _DEFAULT_CHANNEL)
    monkeypatch.setattr(render, "SLACK_CHANNEL_ID", _DEFAULT_CHANNEL)
    monkeypatch.setattr(wh, "SLACK_WEBHOOK_URL", _WEBHOOK_URL)

    monkeypatch.setattr(wh, "_rate_limited", lambda _bucket: False)
    monkeypatch.setattr(wh, "_audit_remote_action", lambda *_args, **_kwargs: None)
    monkeypatch.setattr(wh, "_running_cluster_job", lambda: None)

    make_lock = threading.Lock()
    monkeypatch.setattr(wh, "_MAKE_JOB_LOCK", make_lock)
    monkeypatch.setitem(lifecycle._helpers, "make_job_lock", make_lock)

    if fixed_job_id is not None:
        monkeypatch.setattr(wh.uuid, "uuid4", lambda: fixed_job_id)

    load_calls = []
    route_state = {"map": {} if routes is None else dict(routes), "status": routes_status}

    def _fake_load_routes():
        load_calls.append(True)
        return dict(route_state["map"]), route_state["status"]

    monkeypatch.setattr(notify_routes, "load_routes", _fake_load_routes)

    http_calls = []
    ts_counter = [0]

    def _fake_urlopen(req, timeout=10):
        payload = json.loads(req.data.decode("utf-8"))
        http_calls.append((req.full_url, payload))
        if req.full_url == "https://slack.com/api/chat.postMessage":
            if post_message_replies is not None:
                reply = post_message_replies(payload)
            else:
                ts_counter[0] += 1
                reply = {"ok": True, "ts": f"170000000{ts_counter[0]}.000001"}
            return _FakeHTTPResponse(json.dumps(reply).encode("utf-8"))
        return _FakeHTTPResponse(b"ok")

    monkeypatch.setattr(render.urllib.request, "urlopen", _fake_urlopen)

    threads = []
    monkeypatch.setattr(
        wh,
        "threading",
        types.SimpleNamespace(
            Thread=lambda **kwargs: _ThreadStub(threads, **kwargs),
            Lock=threading.Lock,
        ),
    )

    return {
        "http_calls": http_calls,
        "load_calls": load_calls,
        "route_state": route_state,
        "threads": threads,
        "make_lock": make_lock,
    }


def _post(path, body, *, role="admin", actor=""):
    encoded = json.dumps(body).encode("utf-8")
    handler = object.__new__(wh._Handler)
    handler.path = path
    handler.headers = {"Content-Length": str(len(encoded)), **({"X-K3DM-Actor": actor} if actor else {})}
    handler.rfile = io.BytesIO(encoded)
    responses = []
    handler._auth = lambda: True
    handler._token_role = role
    handler._json = lambda status, payload: responses.append((status, payload))
    handler.do_POST()
    assert len(responses) == 1
    return responses[0]


def _get(path, *, role="admin"):
    handler = object.__new__(wh._Handler)
    handler.path = path
    handler.headers = {}
    responses = []
    handler._auth = lambda: True
    handler._token_role = role
    handler._json = lambda status, payload: responses.append((status, payload))
    handler.do_GET()
    assert len(responses) == 1
    return responses[0]


@pytest.mark.parametrize("status_value", ["running", "queued"])
def test_N2_restart_records_unrecoverable_jobs_as_lost(monkeypatch, tmp_path, status_value):
    _setup_webhook(monkeypatch, tmp_path)
    job = tmp_path / "a1b2c3d4"
    job.mkdir()
    (job / "action").write_text("up")
    (job / "status").write_text(status_value)
    wh._clear_stale_jobs()
    assert (job / "status").read_text() == "lost"


def test_N2_over_age_cluster_job_is_lost(monkeypatch, tmp_path):
    _setup_webhook(monkeypatch, tmp_path)
    monkeypatch.setattr(wh, "_running_cluster_job", _REAL_RUNNING_CLUSTER_JOB)
    job = tmp_path / "a1b2c3d4"
    job.mkdir()
    (job / "action").write_text("up")
    (job / "status").write_text("queued")
    old = 1
    os.utime(job, (old, old))
    monkeypatch.setattr(wh, "_MAX_JOB_AGE_SECS", 1)
    assert wh._running_cluster_job() is None
    assert (job / "status").read_text() == "lost"


def test_N7_live_job_from_before_restart_blocks_new_cluster_job(monkeypatch, tmp_path):
    _setup_webhook(monkeypatch, tmp_path)
    monkeypatch.setattr(wh, "_running_cluster_job", _REAL_RUNNING_CLUSTER_JOB)
    old_job = tmp_path / "a1b2c3d4"
    old_job.mkdir()
    (old_job / "action").write_text("up")
    (old_job / "provider").write_text("aws")
    (old_job / "status").write_text("running")
    (old_job / "pid").write_text(json.dumps({"pid": os.getpid(), "started_ts": "2026-12-02T00:00:00+00:00", "start_tv": [1, 2]}))
    if getattr(wh, "commands", None) is not None and hasattr(wh.commands, "process_matches"):
        monkeypatch.setattr(wh.commands, "process_matches", lambda _job: (
            "ok", {"pid": os.getpid(), "started_ts": "2026-12-02T00:00:00+00:00", "start_tv": [1, 2]},
        ))
    wh._clear_stale_jobs()
    status, payload = _post("/api/v1/cluster", {"action": "up", "provider": "aws"})
    assert status == 409, payload


def _read_delivery(job_dir):
    return [json.loads(line) for line in (job_dir / "delivery.jsonl").read_text(encoding="utf-8").splitlines()]


@pytest.mark.parametrize(("path", "body"), [
    ("/api/v1/cluster", {"action": "up"}),
    ("/api/v1/cluster", {"action": "up", "provider": "unknown"}),
    ("/api/v1/cluster-resume", {}),
    ("/api/v1/cluster-resume", {"provider": "hostinger"}),
    ("/api/v1/cluster-refresh", {}),
    ("/api/v1/cluster-refresh", {"provider": "hub"}),
])
def test_mutating_cluster_routes_reject_missing_provider_before_overlap_lock(monkeypatch, tmp_path, path, body):
    _setup_webhook(monkeypatch, tmp_path)
    before = set(tmp_path.iterdir())
    wh._JOB_OVERLAP_LOCK.acquire()
    try:
        status, payload = _post(path, body)
    finally:
        wh._JOB_OVERLAP_LOCK.release()
    assert status == 400 and "provider is required" in payload["error"]
    assert set(tmp_path.iterdir()) == before


@pytest.mark.parametrize(("identity", "expected", "message"), [
    ("ok", 202, None),
    ("gone", 409, "pid no longer matches the job"),
    ("unavailable", 503, "cannot check process identity"),
])
def test_api_kill_for_detached_jobs_checks_identity_and_returns_contract_codes(
        monkeypatch, tmp_path, identity, expected, message):
    _setup_webhook(monkeypatch, tmp_path)
    job_id = "a1b2c3d4"
    job = tmp_path / job_id
    job.mkdir()
    (job / "status").write_text("detached")
    (job / "pid").write_text(json.dumps({"pid": 321, "started_ts": "2026-12-02T00:00:00+00:00", "start_tv": [1, 2]}))
    monkeypatch.setattr(wh, "_safe_job_dir", lambda _job_id: job)
    monkeypatch.setattr(wh.commands, "process_matches", lambda _path: (identity, {"pid": 321, "started_ts": "2026-12-02T00:00:00+00:00"}))
    signals = []
    monkeypatch.setattr(wh.os, "killpg", lambda pid, sig: signals.append((pid, sig)))
    status, body = _post("/api/v1/cluster", {"action": "kill", "job_id": job_id})
    assert status == expected
    if message:
        assert body["error"] == message
    else:
        assert body == {"status": "detached", "kill_requested": True, "job_id": job_id}
        assert (job / "status").read_text() == "detached"
    assert signals == ([(321, wh.signal.SIGTERM)] if identity == "ok" else [])


def test_make_route_refuses_while_detached_make_child_exists(monkeypatch, tmp_path):
    ctx = _setup_webhook(monkeypatch, tmp_path)
    detached = tmp_path / "detached-make"
    detached.mkdir()
    (detached / "target").write_text("test-all")
    (detached / "status").write_text("detached")
    status, payload = _post("/api/v1/make", {"target": "test-all"})
    assert status == 409 and "detached" in payload["error"]
    assert not ctx["threads"]


def test_cluster_route_refuses_while_detached_cluster_child_exists(monkeypatch, tmp_path):
    ctx = _setup_webhook(monkeypatch, tmp_path)
    monkeypatch.setattr(wh, "_running_cluster_job", _REAL_RUNNING_CLUSTER_JOB)
    detached = tmp_path / "a1b2c3d4"
    detached.mkdir()
    (detached / "action").write_text("up")
    (detached / "status").write_text("detached")
    status, payload = _post("/api/v1/cluster", {"action": "up", "provider": "aws"})
    assert status == 409 and "a1b2c3d4" in payload["error"]
    assert not ctx["threads"]


@pytest.mark.parametrize(("status_value", "classification"), [
    ("lost", "lost"),
    ("detached", "in_progress"),
])
def test_job_status_route_classifies_lost_terminal_and_detached_in_progress(
        monkeypatch, tmp_path, status_value, classification):
    _setup_webhook(monkeypatch, tmp_path)
    job = tmp_path / "c0ffee00"
    job.mkdir()
    (job / "status").write_text(status_value)
    status, payload = _get("/api/v1/status/c0ffee00")
    assert status == 200 and payload["status"] == status_value
    assert payload["result_classification"] == classification


def test_BM1_make_with_notify_route_persists_and_posts_in_one_thread(monkeypatch, tmp_path):
    ctx = _setup_webhook(monkeypatch, tmp_path, routes={"ci": "C99999999"})
    status, payload = _post("/api/v1/make", {"target": "test-all", "notify_route": "ci"})

    assert status == 202
    job_id = payload["job_id"]
    job_dir = tmp_path / job_id
    assert (job_dir / "notify_route").read_text() == "ci"
    assert (job_dir / "channel_id").read_text() == "C99999999"
    assert (job_dir / "thread_ts").read_text() == "1700000001.000001"
    assert (job_dir / "thread_source").read_text() == "bot"
    assert len(ctx["load_calls"]) == 1

    assert len(ctx["http_calls"]) == 1
    assert ctx["http_calls"][0][0] == "https://slack.com/api/chat.postMessage"
    assert ctx["http_calls"][0][1]["channel"] == "C99999999"
    assert "thread_ts" not in ctx["http_calls"][0][1]

    assert wh._notify_job(job_id, "started") is True
    assert wh._notify_job(job_id, "finished") is True

    assert len(ctx["http_calls"]) == 3
    for url, body in ctx["http_calls"][1:]:
        assert url == "https://slack.com/api/chat.postMessage"
        assert body["channel"] == "C99999999"
        assert body["thread_ts"] == "1700000001.000001"
    assert all(url != _WEBHOOK_URL for url, _ in ctx["http_calls"])
    assert all(body.get("channel") != _DEFAULT_CHANNEL for _, body in ctx["http_calls"])

    records = _read_delivery(job_dir)
    assert len(records) == 2
    assert all(rec["notify_route"] == "ci" for rec in records)
    assert all(rec["route"] == "bot_thread" for rec in records)
    assert all(rec["delivered"] is True for rec in records)


@pytest.mark.parametrize("action", ["up", "down"])
def test_BM1_cluster_up_down_with_notify_route_persists_and_posts_in_one_thread(monkeypatch, tmp_path, action):
    ctx = _setup_webhook(monkeypatch, tmp_path, routes={"sandbox": "C88888888"})
    status, payload = _post("/api/v1/cluster", {"action": action, "provider": "aws", "notify_route": "sandbox"})

    assert status == 202
    job_id = payload["job_id"]
    job_dir = tmp_path / job_id
    assert (job_dir / "notify_route").read_text() == "sandbox"
    assert (job_dir / "channel_id").read_text() == "C88888888"
    assert len(ctx["load_calls"]) == 1

    assert wh._notify_job(job_id, f"cluster-{action} started") is True
    assert wh._notify_job(job_id, f"cluster-{action} complete") is True

    assert len(ctx["http_calls"]) == 2
    first_url, first_body = ctx["http_calls"][0]
    second_url, second_body = ctx["http_calls"][1]
    assert first_url == "https://slack.com/api/chat.postMessage"
    assert first_body["channel"] == "C88888888"
    assert "thread_ts" not in first_body
    assert second_url == "https://slack.com/api/chat.postMessage"
    assert second_body["channel"] == "C88888888"
    assert second_body["thread_ts"] == "1700000001.000001"
    assert (job_dir / "thread_ts").read_text() == "1700000001.000001"

    records = _read_delivery(job_dir)
    assert len(records) == 2
    assert all(rec["notify_route"] == "sandbox" for rec in records)
    assert all(rec["delivered"] is True for rec in records)


def test_BM2_unrouted_make_and_cluster_match_golden_baseline(monkeypatch, tmp_path):
    make_ctx = _setup_webhook(monkeypatch, tmp_path, routes={"ci": "C99999999"}, fixed_job_id="11111111-aaaa")
    make_status, make_resp = _post("/api/v1/make", {"target": "test-all"})
    assert make_status == _GOLDEN_UNROUTED_MAKE["status"]
    assert make_resp == _GOLDEN_UNROUTED_MAKE["response"]
    assert make_ctx["load_calls"] == []
    assert make_ctx["http_calls"] == _GOLDEN_UNROUTED_MAKE["post_http_calls"]

    make_dir = tmp_path / "11111111"
    make_files = {p.name: p.read_text() for p in make_dir.iterdir()}
    assert make_files == _GOLDEN_UNROUTED_MAKE["job_files"]

    assert wh._notify_job("11111111", "unrouted make notice") is True
    assert make_ctx["http_calls"] == [
        ("https://slack.com/api/chat.postMessage", _GOLDEN_UNROUTED_MAKE["notify_payload"]),
    ]
    make_delivery = _read_delivery(make_dir)[-1]
    assert make_delivery["route"] == _GOLDEN_UNROUTED_MAKE["delivery_route"]
    assert make_delivery["delivered"] is True
    assert make_delivery["channel_id"] is None

    cluster_ctx = _setup_webhook(monkeypatch, tmp_path, routes={"ci": "C99999999"}, fixed_job_id="22222222-bbbb")
    cluster_status, cluster_resp = _post("/api/v1/cluster", {"action": "up", "provider": "aws"})
    assert cluster_status == _GOLDEN_UNROUTED_CLUSTER_UP["status"]
    assert cluster_resp == _GOLDEN_UNROUTED_CLUSTER_UP["response"]
    assert cluster_ctx["load_calls"] == []
    assert cluster_ctx["http_calls"] == _GOLDEN_UNROUTED_CLUSTER_UP["post_http_calls"]

    cluster_dir = tmp_path / "22222222"
    cluster_files = {p.name: p.read_text() for p in cluster_dir.iterdir()}
    assert cluster_files == _GOLDEN_UNROUTED_CLUSTER_UP["job_files"]

    assert wh._notify_job("22222222", "unrouted cluster notice") is True
    assert cluster_ctx["http_calls"] == [
        ("https://slack.com/api/chat.postMessage", _GOLDEN_UNROUTED_CLUSTER_UP["notify_payload"]),
    ]
    cluster_delivery = _read_delivery(cluster_dir)[-1]
    assert cluster_delivery["route"] == _GOLDEN_UNROUTED_CLUSTER_UP["delivery_route"]
    assert cluster_delivery["delivered"] is True
    assert cluster_delivery["channel_id"] is None


def test_BM3_map_change_after_creation_does_not_move_later_or_orphan_messages(monkeypatch, tmp_path):
    ctx = _setup_webhook(monkeypatch, tmp_path, routes={"ci": "C11111111"})
    status, payload = _post("/api/v1/cluster", {"action": "up", "provider": "aws", "notify_route": "ci"})
    assert status == 202
    job_id = payload["job_id"]

    assert wh._notify_job(job_id, "first message") is True
    assert ctx["http_calls"][-1][1]["channel"] == "C11111111"

    # Change the map to point the alias at a different channel, then remove it altogether.
    ctx["route_state"]["map"] = {"ci": "C22222222"}
    assert wh._notify_job(job_id, "second message after remap") is True
    assert ctx["http_calls"][-1][1]["channel"] == "C11111111"
    assert ctx["http_calls"][-1][1]["thread_ts"] == "1700000001.000001"

    ctx["route_state"]["map"] = {}
    ctx["route_state"]["status"] = "absent"
    wh._clear_stale_jobs()
    assert ctx["http_calls"][-1][1]["channel"] == "C11111111"
    assert ctx["http_calls"][-1][1]["thread_ts"] == "1700000001.000001"
    assert "lost" in ctx["http_calls"][-1][1]["text"]  # agent-audit: allow assert-removed plan 2 renames the restart outcome orphaned -> lost (M2/N2)
    assert all(body.get("channel") == "C11111111" for _, body in ctx["http_calls"])


def test_BM4_delivery_jsonl_records_notify_route_key_for_routed_and_unrouted(monkeypatch, tmp_path):
    _setup_webhook(monkeypatch, tmp_path, routes={"ci": "C99999999"})
    routed_dir = tmp_path / "aaaa0001"
    routed_dir.mkdir()
    (routed_dir / "channel_id").write_text("C99999999")
    (routed_dir / "notify_route").write_text("ci")
    assert wh._notify_job("aaaa0001", "routed ok") is True
    routed_rec = _read_delivery(routed_dir)[-1]
    assert routed_rec["notify_route"] == "ci"
    assert routed_rec["route"] == "bot_thread"
    assert routed_rec["delivered"] is True

    unrouted_dir = tmp_path / "aaaa0002"
    unrouted_dir.mkdir()
    assert wh._notify_job("aaaa0002", "unrouted ok") is True
    unrouted_rec = _read_delivery(unrouted_dir)[-1]
    assert "notify_route" in unrouted_rec
    assert unrouted_rec["notify_route"] is None
    assert unrouted_rec["route"] == "bot_fallback"
    assert unrouted_rec["delivered"] is True


def test_BN1_routed_job_all_posts_fail_never_spills_to_webhook_or_default(monkeypatch, tmp_path):
    ctx = _setup_webhook(
        monkeypatch,
        tmp_path,
        routes={"ci": "C0000000000"},
        post_message_replies=lambda _payload: _P_SLACK_CHANNEL_NOT_FOUND,
    )
    job_dir = tmp_path / "deadbeef"
    job_dir.mkdir()
    (job_dir / "channel_id").write_text("C0000000000")
    (job_dir / "notify_route").write_text("ci")

    assert wh._notify_job("deadbeef", "routed failure notice") is False

    assert len(ctx["http_calls"]) >= 1
    assert all(url == "https://slack.com/api/chat.postMessage" for url, _ in ctx["http_calls"])
    assert all(url != _WEBHOOK_URL for url, _ in ctx["http_calls"])
    assert all(body["channel"] == "C0000000000" for _, body in ctx["http_calls"])
    assert all(body["channel"] != _DEFAULT_CHANNEL for _, body in ctx["http_calls"])

    records = _read_delivery(job_dir)
    assert len(records) == 1
    assert records[0]["notify_route"] == "ci"
    assert records[0]["delivered"] is False
    assert records[0]["channel_id"] == "C0000000000"
    assert records[0]["route"] == "bot_fallback"


def test_BN1_routed_job_missing_channel_id_never_falls_back_to_default_or_webhook(monkeypatch, tmp_path):
    ctx = _setup_webhook(monkeypatch, tmp_path, routes={"ci": "C0000000000"})
    job_dir = tmp_path / "deadb000"
    job_dir.mkdir()
    (job_dir / "notify_route").write_text("ci")

    assert wh._notify_job("deadb000", "routed without channel") is False
    assert ctx["http_calls"] == []
    records = _read_delivery(job_dir)
    assert records[0]["notify_route"] == "ci"
    assert records[0]["delivered"] is False


def test_BN1_control_unrouted_job_all_posts_fail_still_falls_back_to_webhook(monkeypatch, tmp_path):
    ctx = _setup_webhook(
        monkeypatch,
        tmp_path,
        routes={"ci": "C0000000000"},
        post_message_replies=lambda _payload: _P_SLACK_CHANNEL_NOT_FOUND,
    )
    job_dir = tmp_path / "cafebabe"
    job_dir.mkdir()
    (job_dir / "channel_id").write_text("C0000000000")

    assert wh._notify_job("cafebabe", "unrouted failure notice") is True
    assert any(url == _WEBHOOK_URL for url, _ in ctx["http_calls"])
    records = _read_delivery(job_dir)
    assert records[-1]["route"] == "webhook_fallback"
    assert records[-1]["delivered"] is True


@pytest.mark.parametrize("endpoint,base_body", [
    ("/api/v1/make", {"target": "test-all"}),
    ("/api/v1/cluster", {"action": "up", "provider": "aws"}),
    ("/api/v1/cluster", {"action": "down", "provider": "aws"}),
])
@pytest.mark.parametrize("field,value", [
    ("channel_id", "C12345678"),
    ("response_url", "https://hooks.slack.com/commands/T1/B1/resp"),
    ("thread_ts", "1700000000.000001"),
])
def test_BN2_rejects_notify_route_combined_with_slack_context(monkeypatch, tmp_path, endpoint, base_body, field, value):
    ctx = _setup_webhook(monkeypatch, tmp_path, routes={"ci": "C99999999"})
    body = {**base_body, "notify_route": "ci", field: value}
    status, payload = _post(endpoint, body)

    assert status == 400
    assert payload == {"error": "notify_route cannot be combined with Slack context"}
    assert list(tmp_path.iterdir()) == []
    assert ctx["threads"] == []
    assert ctx["http_calls"] == []
    assert not ctx["make_lock"].locked()


@pytest.mark.parametrize("body", [
    {"action": "kill", "job_id": "deadbeef", "notify_route": "ci"},
    {"action": "trust-vault-ca", "notify_route": "ci"},
    {"action": "resume", "notify_route": "ci"},
    {"action": "status", "notify_route": "ci"},
    {"notify_route": "ci"},
])
def test_BN2_rejects_notify_route_on_unsupported_cluster_actions(monkeypatch, tmp_path, body):
    ctx = _setup_webhook(monkeypatch, tmp_path, routes={"ci": "C99999999"})
    status, payload = _post("/api/v1/cluster", body)

    assert status == 400
    assert payload == {"error": notify_routes.UNSUPPORTED_REASON}
    assert list(tmp_path.iterdir()) == []
    assert ctx["threads"] == []


@pytest.mark.parametrize("endpoint,base_body", [
    ("/api/v1/cluster-status", {"provider": "hostinger"}),
    ("/api/v1/diagnostics", {"provider": "hostinger", "action": "get-pods-all"}),
    ("/api/v1/hostinger-status", {}),
])
def test_BN2_rejects_notify_route_on_status_and_diagnostics_endpoints(monkeypatch, tmp_path, endpoint, base_body):
    ctx = _setup_webhook(monkeypatch, tmp_path, routes={"ci": "C99999999"})
    status, payload = _post(endpoint, {**base_body, "notify_route": "ci"})

    assert status == 400
    assert payload == {"error": notify_routes.UNSUPPORTED_REASON}
    assert list(tmp_path.iterdir()) == []
    assert ctx["threads"] == []


@pytest.mark.parametrize("endpoint,base_body", [
    ("/api/v1/cluster-status", {"provider": "hostinger"}),
    ("/api/v1/diagnostics", {"provider": "hostinger", "action": "get-pods-all"}),
    ("/api/v1/hostinger-status", {}),
])
def test_BN2_control_status_and_diagnostics_without_notify_route_accepted(monkeypatch, tmp_path, endpoint, base_body):
    ctx = _setup_webhook(monkeypatch, tmp_path, routes={"ci": "C99999999"})
    status, payload = _post(endpoint, base_body)

    assert status == 202
    assert "job_id" in payload
    assert len(ctx["threads"]) == 1


@pytest.mark.parametrize("endpoint,base_body", [
    ("/api/v1/make", {"target": "test-all"}),
    ("/api/v1/cluster", {"action": "up", "provider": "aws"}),
])
@pytest.mark.parametrize("alias,routes,routes_status", [
    ("BAD_ALIAS", {"secretalias": "C77777777"}, "ok"),
    ("", {"secretalias": "C77777777"}, "ok"),
    ("1bad", {"secretalias": "C77777777"}, "ok"),
    ("bad space", {"secretalias": "C77777777"}, "ok"),
    (None, {"secretalias": "C77777777"}, "ok"),
    (123, {"secretalias": "C77777777"}, "ok"),
    ("unknownalias", {"secretalias": "C77777777"}, "ok"),
    ("default", {"secretalias": "C77777777"}, "ok"),
    ("ci", {}, "absent"),
    ("ci", {}, "invalid"),
])
def test_BN3_rejects_invalid_unknown_absent_or_corrupt_route_without_disclosure(
    monkeypatch, tmp_path, endpoint, base_body, alias, routes, routes_status,
):
    ctx = _setup_webhook(monkeypatch, tmp_path, routes=routes, routes_status=routes_status)
    status, payload = _post(endpoint, {**base_body, "notify_route": alias})

    assert status == 400
    assert payload == {"error": notify_routes.INVALID_REASON}
    serialized = json.dumps(payload)
    for forbidden in ("secretalias", "C77777777", "unknownalias", "BAD_ALIAS", _DEFAULT_CHANNEL):
        assert forbidden not in serialized
    assert list(tmp_path.iterdir()) == []
    assert ctx["threads"] == []
    assert ctx["http_calls"] == []
    assert not ctx["make_lock"].locked()


def test_BN4_routed_make_label_escapes_slack_mentions(monkeypatch, tmp_path):
    ctx = _setup_webhook(monkeypatch, tmp_path, routes={"ci": "C99999999"})
    job_id = "f1e2d3c4"
    job_dir = tmp_path / job_id
    job_dir.mkdir()
    (job_dir / "channel_id").write_text("C99999999")
    (job_dir / "notify_route").write_text("ci")

    posted = []
    spawned_cmds = []
    monkeypatch.setattr(lifecycle, "_notify_job", lambda jid, text: posted.append((jid, text)) or True)
    monkeypatch.setattr(lifecycle, "_spawn_job", lambda cmd, *_args, **_kwargs: spawned_cmds.append(cmd) or 424242)
    monkeypatch.setattr(os, "waitpid", lambda pid, _opts: (pid, 0))
    ctx["make_lock"].acquire()

    lifecycle._run_make_target(job_id, ["find-similar-docs", "Q=<!channel> & <@U123>"], 30, "tester")

    assert not ctx["make_lock"].locked()
    assert len(posted) == 2
    for jid, text in posted:
        assert jid == job_id
        assert "<!channel>" not in text
        assert "<@U123>" not in text
        assert "&lt;!channel&gt; &amp; &lt;@U123&gt;" in text

    expected_b64 = base64.b64encode(b"<!channel> & <@U123>").decode("ascii")
    assert spawned_cmds == [["make", "--no-print-directory", "find-similar-docs", f"Q_B64={expected_b64}"]]


def test_BN4_control_unrouted_make_label_not_escaped(monkeypatch, tmp_path):
    ctx = _setup_webhook(monkeypatch, tmp_path, routes={"ci": "C99999999"})
    job_id = "f1e2d3c5"
    job_dir = tmp_path / job_id
    job_dir.mkdir()

    posted = []
    monkeypatch.setattr(lifecycle, "_notify_job", lambda jid, text: posted.append((jid, text)) or True)
    monkeypatch.setattr(lifecycle, "_spawn_job", lambda *_args, **_kwargs: 424243)
    monkeypatch.setattr(os, "waitpid", lambda pid, _opts: (pid, 0))
    ctx["make_lock"].acquire()

    lifecycle._run_make_target(job_id, ["find-similar-docs", "Q=<!channel>"], 30, "tester")

    assert not ctx["make_lock"].locked()
    assert len(posted) == 2
    for jid, text in posted:
        assert jid == job_id
        assert "Q=<!channel>" in text
        assert "&lt;!channel&gt;" not in text


@pytest.mark.parametrize("text, expected", [
    ("<!channel>", "&lt;!channel&gt;"),
    ("<@U12345678>", "&lt;@U12345678&gt;"),
    ("```", "ˋˋˋ"),
    ("a&b", "a&amp;b"),
    ("plain text", "plain text"),
])
def test_escape_code_block(text, expected):
    assert notify_routes.escape_code_block(text) == expected


def test_routed_make_output_escapes_mentions_and_fences(monkeypatch, tmp_path):
    ctx = _setup_webhook(monkeypatch, tmp_path, routes={"ci": "C99999999"})
    job_id = "f1e2d3c6"
    job_dir = tmp_path / job_id
    job_dir.mkdir()
    (job_dir / "notify_route").write_text("ci")
    source = "``` <!channel> <@U12345678> &"
    posted = []
    timer = {}

    class DeferredTimer:
        def __init__(self, _delay, callback):
            timer["callback"] = callback

        def start(self):
            pass

        def cancel(self):
            pass

    def spawn(_cmd, log_file, **_kwargs):
        log_file.write_text(source)
        timer["callback"]()
        return 424244

    monkeypatch.setattr(threading, "Timer", DeferredTimer)
    monkeypatch.setattr(lifecycle, "_notify_job", lambda jid, text: posted.append((jid, text)) or True)
    monkeypatch.setattr(lifecycle, "_spawn_job", spawn)
    monkeypatch.setattr(os, "waitpid", lambda pid, _opts: (pid, 0))
    ctx["make_lock"].acquire()

    lifecycle._run_make_target(job_id, ["find-similar-docs", "Q=ignored"], 30, "tester")

    messages = [text for jid, text in posted if jid == job_id]
    assert len(messages) == 3
    for message in messages[1:]:
        assert "<!" not in message
        assert "<@" not in message
        assert message.count("```") == 2
        assert "ˋˋˋ &lt;!channel&gt; &lt;@U12345678&gt; &amp;" in message


def test_unrouted_make_output_remains_raw(monkeypatch, tmp_path):
    ctx = _setup_webhook(monkeypatch, tmp_path, routes={"ci": "C99999999"})
    job_id = "f1e2d3c7"
    job_dir = tmp_path / job_id
    job_dir.mkdir()
    source = "``` <!channel> <@U12345678> &"
    posted = []

    def spawn(_cmd, log_file, **_kwargs):
        log_file.write_text(source)
        return 424245

    monkeypatch.setattr(lifecycle, "_notify_job", lambda jid, text: posted.append((jid, text)) or True)
    monkeypatch.setattr(lifecycle, "_spawn_job", spawn)
    monkeypatch.setattr(os, "waitpid", lambda pid, _opts: (pid, 0))
    ctx["make_lock"].acquire()

    lifecycle._run_make_target(job_id, ["find-similar-docs", "Q=ignored"], 30, "tester")

    final = posted[-1][1]
    assert final == f"✅ *make find-similar-docs Q=ignored* succeeded — job `{job_id}`\n```{source}```"


def test_cloud_runner_tier2_make_refuses_active_cluster_and_keeps_make_lock_free(monkeypatch, tmp_path):
    _setup_webhook(monkeypatch, tmp_path)
    _enable_cloud_runner_overlap_role(monkeypatch)
    monkeypatch.setattr(wh, "_running_cluster_job", lambda: ("cluster123", "down"))
    status, payload = _post("/api/v1/make", {"target": "e2e-sandbox"}, role="cloud-runner")
    assert (status, payload) == (409, {"error": "cluster job cluster123 (down) is active"})
    assert not wh._MAKE_JOB_LOCK.locked()


@pytest.mark.parametrize("target", ["e2e-sandbox", "e2e-sandbox-provision"])
@pytest.mark.parametrize("status_value", ["queued", "running"])
def test_cloud_runner_cluster_refuses_active_tier2_job(monkeypatch, tmp_path, target, status_value):
    _setup_webhook(monkeypatch, tmp_path)
    _enable_cloud_runner_overlap_role(monkeypatch)
    tier2 = tmp_path / "tier2-job"
    tier2.mkdir()
    (tier2 / "target").write_text(target)
    (tier2 / "status").write_text(status_value)
    (tier2 / "via").write_text("bridge")
    status, payload = _post("/api/v1/cluster", {"action": "down", "provider": "aws"}, role="cloud-runner")
    assert status == 409
    assert "tier2-job" in payload["error"]
    assert not wh._MAKE_JOB_LOCK.locked()


@pytest.mark.parametrize("action", ["up", "down", "resume"])
@pytest.mark.parametrize("status_value", ["queued", "running"])
def test_running_cluster_job_finds_queued_and_running_actions(monkeypatch, tmp_path, action, status_value):
    monkeypatch.setattr(wh, "JOB_DIR", tmp_path)
    cluster = tmp_path / "cluster-job"
    cluster.mkdir()
    (cluster / "action").write_text(action)
    (cluster / "status").write_text(status_value)
    assert wh._running_cluster_job() == ("cluster-job", action)


def test_admin_cluster_request_is_not_refused_by_tier2_check(monkeypatch, tmp_path):
    role = "admin"
    ctx = _setup_webhook(monkeypatch, tmp_path)
    tier2 = tmp_path / "tier2-job"
    tier2.mkdir()
    (tier2 / "target").write_text("e2e-sandbox")
    (tier2 / "status").write_text("running")
    status, payload = _post("/api/v1/cluster", {"action": "down", "provider": "aws"}, role=role)
    assert status == 202
    assert payload["job_id"]
    assert ctx["threads"]


@pytest.mark.parametrize("role", ["operator", "admin"])
def test_operator_make_request_is_not_refused_by_cluster_check(monkeypatch, tmp_path, role):
    ctx = _setup_webhook(monkeypatch, tmp_path)
    cluster = tmp_path / "cluster-job"
    cluster.mkdir()
    (cluster / "action").write_text("down")
    (cluster / "status").write_text("running")
    status, payload = _post("/api/v1/make", {"target": "e2e-sandbox"}, role=role)
    assert status == 202
    assert payload["job_id"]
    assert ctx["threads"]


def test_cloud_runner_sandbox_lock_refuses_cluster_with_via(monkeypatch, tmp_path):
    _setup_webhook(monkeypatch, tmp_path)
    _enable_cloud_runner_overlap_role(monkeypatch)
    lock = tmp_path / "sandbox.lock"
    lock.mkdir()
    (lock / "meta").write_text("owner=test via=bridge token=synthetic\n")
    monkeypatch.setenv("E2E_SANDBOX_LOCK", str(lock))
    status, payload = _post("/api/v1/cluster", {"action": "up", "provider": "aws"}, role="cloud-runner")
    assert status == 409
    assert payload == {"error": "a Tier 2 run (via=bridge) is active"}


def test_empty_sandbox_lock_override_uses_scratch_report_dir(monkeypatch, tmp_path):
    _setup_webhook(monkeypatch, tmp_path)
    monkeypatch.setattr(wh, "_policy_allows", lambda _role, _policy: True)
    monkeypatch.setattr(wh, "_role_allows", lambda _role, _required: True)
    reports = tmp_path / "reports"
    reports.mkdir()
    monkeypatch.setenv("E2E_REPORT_DIR", str(reports))
    monkeypatch.setenv("E2E_SANDBOX_LOCK", "")
    status, _payload = _post("/api/v1/cluster", {"action": "down", "provider": "aws"}, role="cloud-runner")
    assert status == 202


def test_make_via_is_server_selected_and_ignores_request_fields(monkeypatch, tmp_path):
    ctx = _setup_webhook(monkeypatch, tmp_path)
    _enable_cloud_runner_overlap_role(monkeypatch)
    status, payload = _post(
        "/api/v1/make",
        {"target": "e2e-sandbox", "via": "webhook", "K3DM_E2E_VIA": "fake"},
        role="cloud-runner",
    )
    assert status == 202
    assert (tmp_path / payload["job_id"] / "via").read_text() == "bridge"
    assert ctx["threads"][-1]["kwargs"]["via"] == "bridge"


@pytest.mark.parametrize("actor, expected", [("slack:U123", "slack"), ("direct-token", "webhook")])
def test_make_via_labels_slack_and_other_callers(monkeypatch, tmp_path, actor, expected):
    ctx = _setup_webhook(monkeypatch, tmp_path)
    status, payload = _post("/api/v1/make", {"target": "test-all"}, actor=actor)
    assert status == 202
    assert (tmp_path / payload["job_id"] / "via").read_text() == expected
    assert ctx["threads"][-1]["kwargs"]["via"] == expected


def test_concurrent_cloud_runner_down_and_tier2_make_cannot_both_be_accepted(monkeypatch, tmp_path):
    _setup_webhook(monkeypatch, tmp_path)
    _enable_cloud_runner_overlap_role(monkeypatch)
    outcomes = []
    barrier = threading.Barrier(2)

    def request(path, body):
        barrier.wait()
        outcomes.append(_post(path, body, role="cloud-runner"))

    workers = [
        threading.Thread(target=request, args=("/api/v1/cluster", {"action": "down", "provider": "aws"})),
        threading.Thread(target=request, args=("/api/v1/make", {"target": "e2e-sandbox"})),
    ]
    for worker in workers:
        worker.start()
    for worker in workers:
        worker.join()
    assert sorted(status for status, _payload in outcomes) == [202, 409]


def _enable_cloud_runner_overlap_role(monkeypatch):
    original = wh._policy_allows
    monkeypatch.setattr(wh, "_policy_allows", lambda role, policy: role == "cloud-runner" or original(role, policy))
    original_role_allows = wh._role_allows
    monkeypatch.setattr(wh, "_role_allows", lambda role, required: role == "cloud-runner" or original_role_allows(role, required))
