"""Offline acceptance tests for cloud-session promote requests."""
import importlib.machinery
import importlib.util
import json
import os
import re
import shutil
import subprocess
from datetime import datetime, timezone
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parents[3]
syslib = str(ROOT / "scripts" / "lib")
import sys
if syslib not in sys.path:
    sys.path.insert(0, syslib)
LOADER = importlib.machinery.SourceFileLoader("cloud_bridge_promote", str(ROOT / "bin" / "k3dm-cloud-bridge"))
SPEC = importlib.util.spec_from_loader("cloud_bridge_promote", LOADER)
bridge = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(bridge)
REAL_PROMOTE_CLIENT = bridge._promote_client
REQUEST_HELPER_LOADER = importlib.machinery.SourceFileLoader(
    "cloud_request_promote_test", str(ROOT / "bin" / "k3dm-cloud-request"))
REQUEST_HELPER_SPEC = importlib.util.spec_from_loader("cloud_request_promote_test", REQUEST_HELPER_LOADER)
request_helper = importlib.util.module_from_spec(REQUEST_HELPER_SPEC)
REQUEST_HELPER_SPEC.loader.exec_module(request_helper)
from webhook import cloud_actions, promote_watch

NOW = 1797372000
SHA = "a" * 40
RID = "20261215T120000Z-promote-request"
APPROVAL = "p1765800000-1234abcd"
NONCE = "0123456789abcdef"
CHECK = "ABCD"


@pytest.fixture
def harness(tmp_path, monkeypatch):
    state_dir = tmp_path / "state"
    repo = tmp_path / "repo.git"
    state_dir.mkdir()
    repo.mkdir()
    subprocess.run(["git", "init", "--bare", str(repo)], check=True, capture_output=True)
    # Assert the fixture targets before any production function can use them.
    assert bridge.STATE_DIR != state_dir or state_dir.is_dir()
    assert (repo / "HEAD").is_file()
    monkeypatch.setattr(bridge, "STATE_DIR", state_dir)
    monkeypatch.setattr(bridge, "_now", lambda: datetime.fromtimestamp(NOW, timezone.utc))
    monkeypatch.setattr(bridge.time, "time", lambda: NOW)
    calls, cards, commits, logs = [], [], [], []
    replies = []
    def client(root, op, *args, timeout):
        calls.append((op, args, timeout))
        if not replies:
            raise AssertionError("unexpected promote client call")
        return replies.pop(0)
    def post(url, message, blocks):
        assert url == "slack-stub"
        cards.append((message, blocks))
        return True
    def commit(repo_arg, ref, request_id, response, *args, **kwargs):
        commits.append((request_id, response, kwargs))
        return "ref-next"
    monkeypatch.setattr(bridge, "_promote_client", client)
    monkeypatch.setattr(bridge, "_keychain_secret", lambda service: logs.append(("keychain", service)) or "slack-stub")
    monkeypatch.setattr(bridge, "post_interactive", post)
    monkeypatch.setattr(bridge, "_write_commit", commit)
    monkeypatch.setattr(bridge, "_store_outbox", lambda *args, **kwargs: logs.append(("outbox", args, kwargs)))
    monkeypatch.setattr(bridge, "_remove_outbox", lambda *args: None)
    return {"state": state_dir, "repo": repo, "calls": calls, "cards": cards, "commits": commits,
            "logs": logs, "replies": replies, "client": client, "post": post, "commit": commit}


def client_reply(rc=0, result="ok", code="", message="", data=None, output_tail="second line"):
    payload = {"v": 1, "result": result, "code": code, "message": message, "data": data or {}}
    return rc, json.dumps(payload) + "\n" + output_tail, False


def facts():
    return {"branch": "k3d-manager-v1.51.0", "subject": "Release", "ahead": ["commit"], "ahead_count": 1}


def request():
    from datetime import timedelta
    expires = datetime.fromtimestamp(NOW, timezone.utc) + timedelta(minutes=30)
    return {"schema": 1, "action": "promote-request", "args": {"sha": SHA}, "requested_by": "attacker",
            "requested_at": datetime.fromtimestamp(NOW, timezone.utc).isoformat(),
            "expires_at": expires.isoformat()}


def request_data(**changes):
    data = {"id": APPROVAL, "nonce": NONCE, "expires": NOW + 900, "check": CHECK}
    data.update(changes)
    return data


def configure_tick(monkeypatch, harness, *, request_ids=(), request_values=None, processed=None, claims=()):
    """Give process_tick a bare-repo-backed request view and isolated ledger state."""
    processed = set() if processed is None else processed
    request_values = {} if request_values is None else request_values
    monkeypatch.setattr(bridge, "_remote_tip", lambda _repo: "remote-tip")
    monkeypatch.setattr(bridge, "_fetch", lambda _repo: "fetched-ref")
    monkeypatch.setattr(bridge, "_processed", lambda *_args: processed)
    monkeypatch.setattr(bridge, "_claimed_ids", lambda: set(claims))
    monkeypatch.setattr(bridge, "_publish_outbox", lambda _repo, ref, _done: (ref, 0))
    monkeypatch.setattr(bridge, "_completed_slow_requests", lambda: [])
    monkeypatch.setattr(bridge, "_read_watching", lambda _repo, _ref: [])
    monkeypatch.setattr(bridge, "_request_ids", lambda _repo, _ref: list(request_ids))
    monkeypatch.setattr(bridge, "_read_request", lambda _repo, _ref, rid: (request_values[rid], None))
    monkeypatch.setattr(bridge, "_claim", lambda _rid: None)
    monkeypatch.setattr(bridge, "_recover_orphaned_claims", lambda _repo, ref, _done, _claims, pending_ids=None: (ref, 0))
    return processed


def test_promote_request_row_and_validation(harness):
    assert cloud_actions.ACTION_ALLOWLIST["promote-request"] == ("LOCAL", "", {"sha": cloud_actions.SHA40_RE}, None)
    assert "promote-request" in cloud_actions.LOCAL_ACTIONS
    raw = request()
    assert bridge.validate_request(raw, datetime.fromtimestamp(NOW, timezone.utc))[0] == raw
    for sha in (None, "a" * 39, "a" * 41, "a" * 64, "A" * 40):
        bad = request()
        if sha is None:
            bad["args"] = {}
        else:
            bad["args"]["sha"] = sha
        assert bridge.validate_request(bad, datetime.fromtimestamp(NOW, timezone.utc))[0] is None
    bad = request(); bad["args"]["extra"] = "x"
    assert bridge.validate_request(bad, datetime.fromtimestamp(NOW, timezone.utc))[0] is None
    bad = request(); bad["notify_route"] = "route"
    assert bridge.validate_request(bad, datetime.fromtimestamp(NOW, timezone.utc))[0] is None


def test_local_action_never_reaches_the_webhook(harness, monkeypatch):
    local_request = request()
    real_request_body = bridge._request_body
    token_reads, url_opens, webhook_calls = [], [], []
    monkeypatch.setattr(bridge, "_get_cloud_runner_token", lambda: token_reads.append("cloud"))
    monkeypatch.setattr(bridge, "_get_reader_token", lambda: token_reads.append("reader"))
    monkeypatch.setattr(bridge.urllib.request, "urlopen", lambda *args, **kwargs: url_opens.append(args))
    assert bridge.LOCAL_ACTIONS == cloud_actions.LOCAL_ACTIONS
    with pytest.raises(ValueError):
        bridge._request_body(local_request)
    with pytest.raises(ValueError):
        bridge._call_webhook(local_request)
    assert token_reads == [] and url_opens == []

    configure_tick(monkeypatch, harness, request_ids=[RID], request_values={RID: local_request})
    harness["replies"].append(client_reply(1, "refused", "not_newest_green", "not newest"))
    monkeypatch.setattr(bridge, "_call_webhook", lambda *args, **kwargs: webhook_calls.append(args))
    monkeypatch.setattr(bridge, "_request_body", lambda *args, **kwargs: webhook_calls.append(args))
    bridge.process_tick(harness["repo"], ROOT)
    assert webhook_calls == []
    assert token_reads == [] and url_opens == []
    monkeypatch.setattr(bridge, "_request_body", real_request_body)
    assert bridge._request_body({"action": "health", "args": {}}) == b""


def test_limit_refuses_inside_the_interval_across_sessions(harness):
    state = {"v": 1, "last_accepted": NOW - 100, "entries": []}
    promote_watch.save(harness["state"] / "promote-watch.json", state)
    assert promote_watch.load(bridge._promote_watch_path()) == state
    assert promote_watch.check_limit(state, NOW, bridge.PROMOTE_REQUEST_INTERVAL_SECONDS) is not None
    _, response = bridge.handle_promote_request(harness["repo"], "r", RID, request(), ROOT, NOW)
    assert response["status"] == "rejected" and "30 minutes" in response["reason"]
    assert harness["calls"] == []
    state["last_accepted"] = NOW - bridge.PROMOTE_REQUEST_INTERVAL_SECONDS
    promote_watch.save(harness["state"] / "promote-watch.json", state)
    harness["replies"].append(client_reply(data=facts()))
    harness["replies"].append(client_reply(data=request_data()))
    bridge.handle_promote_request(harness["repo"], "r", RID, request(), ROOT, NOW)
    assert [call[0] for call in harness["calls"]] == ["evaluate", "request"]
    state["last_accepted"] = NOW + 10
    promote_watch.save(harness["state"] / "promote-watch.json", state)
    harness["calls"].clear()
    _, response = bridge.handle_promote_request(harness["repo"], "r", RID, request(), ROOT, NOW)
    assert response["status"] == "rejected" and harness["calls"] == []


def test_limit_counts_before_evaluate(harness, monkeypatch):
    for reply in (client_reply(1, "refused", "not_newest_green", "no"), client_reply(75, "error")):
        harness["replies"].append(reply)
        bridge.handle_promote_request(harness["repo"], "r", RID, request(), ROOT, NOW)
        assert promote_watch.load(harness["state"] / "promote-watch.json")["last_accepted"] == NOW
        promote_watch.save(harness["state"] / "promote-watch.json", {"v": 1, "last_accepted": None, "entries": []})
    monkeypatch.setattr(promote_watch, "save", lambda *_args: (_ for _ in ()).throw(promote_watch.PromoteStateError("bad")))
    calls = len(harness["calls"])
    _, response = bridge.handle_promote_request(harness["repo"], "r", RID, request(), ROOT, NOW)
    assert response["status"] == "error" and len(harness["calls"]) == calls


def test_unreadable_promote_state_fails_closed(harness, monkeypatch):
    path = harness["state"] / "promote-watch.json"
    malformed = ["not json", json.dumps({"v": 1, "last_accepted": None, "entries": [], "x": 1}),
                 json.dumps({"v": 2, "last_accepted": None, "entries": []}),
                 json.dumps({"v": 1, "last_accepted": True, "entries": []}),
                 json.dumps({"v": 1, "last_accepted": float("nan"), "entries": []}),
                 json.dumps({"v": 1, "last_accepted": None, "entries": [{"bad": 1}] * 21})]
    for content in malformed:
        path.write_text(content)
        _, response = bridge.handle_promote_request(harness["repo"], "r", RID, request(), ROOT, NOW)
        assert response["status"] == "error" and response["reason"] == "promote state is unreadable on the bridge"
    entry = {"request_id": RID, "approval_id": APPROVAL, "sha": SHA, "branch": "k3d-manager-v1.51.0",
             "expires": NOW + 900, "card": "posted", "notice_published": True}
    for field, value in (("approval_id", "bad"), ("card", "bad"), ("extra", True)):
        bad = dict(entry); bad[field] = value
        path.write_text(json.dumps({"v": 1, "last_accepted": None, "entries": [bad]}))
        _, response = bridge.handle_promote_request(harness["repo"], "r", RID, request(), ROOT, NOW)
        assert response["status"] == "error"
    monkeypatch.setattr(bridge, "_remote_tip", lambda _repo: "tip")
    monkeypatch.setattr(bridge, "_fetch", lambda _repo: "ref")
    monkeypatch.setattr(bridge, "_processed", lambda *_: set())
    monkeypatch.setattr(bridge, "_claimed_ids", lambda: {RID})
    monkeypatch.setattr(bridge, "_request_ids", lambda *_: [])
    path.write_text("not json")
    bridge.process_tick(harness["repo"], ROOT)
    assert not harness["commits"]
    healthy = {"v": 1, "last_accepted": None, "entries": [entry]}
    monkeypatch.setattr(bridge, "_promote_client", lambda *_args, **_kwargs: (75, "", False))
    promote_watch.save(path, healthy)
    bridge.process_tick(harness["repo"], ROOT)
    assert not harness["commits"]
    healthy["entries"] = []
    promote_watch.save(path, healthy)
    monkeypatch.setattr(bridge, "_request_ids", lambda *_: [RID])
    monkeypatch.setattr(bridge, "_read_request", lambda *_: (None, None))


def test_evaluate_mapping(harness, monkeypatch):
    cases = [(client_reply(1, "refused", "not_newest_green", "bad\nmessage"), "rejected"),
             (client_reply(2, "error"), "error"), ((75, "", False), "error"), ((0, "", True), "error"),
             (OSError("missing"), "error"), ((0, "bad", False), "error")]
    for result, expected in cases:
        def client(*_args, result=result, **_kwargs):
            if isinstance(result, Exception): raise result
            return result
        harness["calls"].clear(); harness["cards"].clear()
        monkeypatch.setattr(bridge, "_promote_client", client)
        _, response = bridge.handle_promote_request(harness["repo"], "r", RID, request(), ROOT, NOW)
        assert response["status"] == expected
        assert len(harness["calls"]) == 0 and not harness["cards"]
        promote_watch.save(harness["state"] / "promote-watch.json", {"v": 1, "last_accepted": None, "entries": []})


def test_request_argv_is_exactly_the_constants(harness, monkeypatch):
    invocations = []
    reply_queue = []
    def spawn(argv, **kwargs):
        invocations.append((argv, kwargs))
        return reply_queue.pop(0)
    monkeypatch.setattr(bridge, "_promote_client", REAL_PROMOTE_CLIENT)
    monkeypatch.setattr(bridge, "_spawn_capture_text", spawn)
    cases = [(request(), facts()),
             ({**request(), "requested_by": "some-other-session"},
              {**facts(), "branch": "k3d-manager-v2.3.4"})]
    for index, (cloud_request, evaluation) in enumerate(cases):
        cloud_request["requested_at"] = f"2026-12-15T12:0{index}:00+00:00"
        cloud_request["expires_at"] = f"2026-12-15T12:3{index}:00+00:00"
        promote_watch.save(harness["state"] / "promote-watch.json", {"v": 1, "last_accepted": None, "entries": []})
        reply_queue.extend([client_reply(data=evaluation), client_reply(data=request_data())])
        bridge.handle_promote_request(harness["repo"], "r", f"20261215T12000{index}Z-promote-request",
                                      cloud_request, ROOT, NOW)
    client_argv = [argv for argv, _kwargs in invocations]
    assert [argv[1] for argv in client_argv] == ["evaluate", "request", "evaluate", "request"]
    assert client_argv[0][2:] == ["--sha", SHA]
    assert client_argv[1][2:] == ["--sha", SHA, "--branch", "k3d-manager-v1.51.0", "--channel",
                                  "cloud-session", "--requested-by", "claude-cloud"]
    assert client_argv[3][2:] == ["--sha", SHA, "--branch", "k3d-manager-v2.3.4", "--channel",
                                  "cloud-session", "--requested-by", "claude-cloud"]
    assert all(argv[0] != "/bin/bash" for argv in client_argv)
    assert all("cwd" not in kwargs for _argv, kwargs in invocations)
    assert {argv[1] for argv in client_argv} <= {"evaluate", "request", "show"}


def test_request_reply_validation(harness):
    cases = [({"extra": 1}, 0, "unknown"), ({"v": True}, 0, "unknown"), ({"id": "bad"}, 0, "unknown"),
             ({"nonce": "bad"}, 0, "unknown"), ({"check": "bad!"}, 0, "unknown"), ({"expires": True}, 0, "unknown"),
             ({"expires": 1.5}, 0, "unknown")]
    for changes, rc, expected in cases:
        harness["replies"].extend([client_reply(data=facts()), client_reply(data=request_data(**changes))])
        _, response = bridge.handle_promote_request(harness["repo"], "r", RID, request(), ROOT, NOW)
        assert response["status"] == "error" and expected in response["reason"]
        state = promote_watch.load(harness["state"] / "promote-watch.json")
        assert not state["entries"] and not harness["cards"]
        promote_watch.save(harness["state"] / "promote-watch.json", {"v": 1, "last_accepted": None, "entries": []})
    harness["replies"].extend([client_reply(data=facts()), (75, "", False)])
    _, response = bridge.handle_promote_request(harness["repo"], "r", RID, request(), ROOT, NOW)
    assert "outcome unknown" in response["reason"]
    promote_watch.save(harness["state"] / "promote-watch.json", {"v": 1, "last_accepted": None, "entries": []})
    harness["replies"].extend([client_reply(data=facts()), (0, "", True)])
    _, response = bridge.handle_promote_request(harness["repo"], "r", RID, request(), ROOT, NOW)
    assert "outcome unknown" in response["reason"]
    assert harness["calls"].count(("request", ("--sha", SHA, "--branch", "k3d-manager-v1.51.0",
                                                  "--channel", "cloud-session", "--requested-by", "claude-cloud"), 20)) == 9


def test_card_delivered_writes_pending_notice_without_secrets(harness):
    harness["replies"].extend([client_reply(data=facts()), client_reply(data=request_data())])
    ref, response = bridge.handle_promote_request(harness["repo"], "ref", RID, request(), ROOT, NOW)
    assert response is None and ref == "ref-next"
    state = promote_watch.load(harness["state"] / "promote-watch.json")
    assert set(state["entries"][0]) == promote_watch.KEYS
    notice = harness["commits"][0][1]
    assert set(notice["body"]) == {"status", "approval_id", "sha", "branch", "expires_at"}
    outputs = json.dumps([notice, state, harness["logs"], harness["commits"]])
    assert NONCE not in outputs and CHECK not in outputs
    card_text = harness["cards"][0][0]
    assert NONCE in json.dumps(harness["cards"]) and CHECK in card_text


def test_card_not_delivered(harness, monkeypatch):
    for value in ("", False, RuntimeError("slack down")):
        post_calls = []
        monkeypatch.setattr(bridge, "_keychain_secret", lambda _service: value if isinstance(value, str) else "url")
        def post(*_args, value=value):
            post_calls.append(value)
            if isinstance(value, Exception):
                raise value
            return value
        monkeypatch.setattr(bridge, "post_interactive", post)
        harness["calls"].clear()
        harness["replies"].extend([client_reply(data=facts()), client_reply(data=request_data())])
        _, response = bridge.handle_promote_request(harness["repo"], "r", RID, request(), ROOT, NOW)
        assert response["status"] == "error" and APPROVAL in response["reason"]
        assert promote_watch.load(harness["state"] / "promote-watch.json")["entries"]
        assert not any(kwargs.get("pending") for _, _, kwargs in harness["commits"])
        assert len(post_calls) == 1
        assert sum(call[0] == "request" for call in harness["calls"]) == 1
        promote_watch.save(harness["state"] / "promote-watch.json", {"v": 1, "last_accepted": None, "entries": []})


def test_poll_finals(harness, monkeypatch):
    assert harness["state"].is_dir() and (harness["repo"] / "HEAD").is_file()
    cases = [
        ("pending", None, None, None), ("approved", None, None, None),
        ("consumed", None, SHA, "hub-promote/20261215T120000Z"),
        ("consumed", None, "b" * 40, "hub-promote/20261215T120000Z"),
        ("denied", "cancelled", None, None), ("denied", None, None, None),
        ("refused", "not_green", None, None), ("refused", "unknown", None, None),
        ("refused", None, None, None), ("expired", None, None, None),
        ("expired", None, None, None),
    ]
    entry = {"request_id": RID, "approval_id": APPROVAL, "sha": SHA, "branch": "k3d-manager-v1.51.0",
             "expires": NOW + 900, "card": "posted", "notice_published": True}
    outputs = []
    for index, (state_name, reason, new_sha, tag) in enumerate(cases):
        state_path = harness["state"] / "promote-watch.json"
        promote_watch.save(state_path, {"v": 1, "last_accepted": NOW, "entries": [entry.copy()]})
        data = {"id": APPROVAL, "state": state_name, "sha": SHA, "branch": entry["branch"],
                "channel": "cloud-session", "requested_by": "claude-cloud", "created": NOW - 5,
                    "expires": NOW + 900, "approver": "operator" if index == 10 else None,
                "approved_at": None, "reason": reason, "refusals": [], "push_at": None,
                "old": "c" * 40, "new": new_sha, "tag": tag, "check": CHECK}
        configure_tick(monkeypatch, harness)
        harness["calls"].clear()
        harness["replies"].append(client_reply(data=data))
        before = len(harness["commits"])
        bridge.process_tick(harness["repo"], ROOT)
        assert harness["calls"] == [("show", ("--id", APPROVAL), 20)]
        if index < 2:
            assert len(harness["commits"]) == before
            assert promote_watch.load(state_path)["entries"]
            outputs.append(None)
            continue
        response = harness["commits"][-1][1]
        outputs.append(response)
        if index == 2:
            assert response["status"] == "ok" and response["body"]["status"] == "promoted"
        elif index == 3:
            assert response["status"] == "error"
        elif index == 4:
            assert response["reason"] == "cancelled by the operator"
        elif index == 5:
            assert response["reason"] == "denied by the operator"
        elif index == 6:
            assert response["reason"] == "refused: not_green"
        elif index in (7, 8):
            assert response["reason"] == "refused"
        elif index == 9:
            assert response["reason"] == "not approved before it expired"
        else:
            assert response["reason"] == "approved but not deployed before it expired"
    assert ["promoted" in json.dumps(item) for item in outputs] == [False, False, True] + [False] * 8


def test_promote_refusal_codes_match_hub_approval(harness):
    source = (ROOT / "scripts/lib/hub_approval.py").read_text(encoding="utf-8")
    mover_match = re.search(r"MOVERS\s*=\s*frozenset\(\((.*?)\)\)", source, re.DOTALL)
    reason_match = re.search(r"r\[['\"]reason['\"]\].*?in\s+MOVERS\s*\|\s*\{([^}]*)\}", source, re.DOTALL)
    assert mover_match and reason_match
    mover_codes = set(re.findall(r"['\"]([a-z_]+)['\"]", mover_match.group(1)))
    reason_codes = set(re.findall(r"['\"]([a-z_]+)['\"]", reason_match.group(1)))
    expected = (mover_codes | reason_codes) - {"cancelled"}
    assert bridge.PROMOTE_REFUSAL_CODES == expected


def test_poll_bounds(harness, monkeypatch):
    assert harness["state"].is_dir() and (harness["repo"] / "HEAD").is_file()
    def watched(index, expires=None):
        return {"request_id": f"20261215T120000Z-promote-{index}", "approval_id": f"p176580000{index}-1234abcd",
                "sha": SHA, "branch": "k3d-manager-v1.51.0", "expires": NOW + 900 if expires is None else expires,
                "card": "posted", "notice_published": True}
    entries = [watched(i) for i in range(bridge.MAX_PER_TICK + 1)]
    promote_watch.save(harness["state"] / "promote-watch.json", {"v": 1, "last_accepted": NOW, "entries": entries})
    configure_tick(monkeypatch, harness)
    harness["replies"].extend([client_reply(1, "refused", "not_found") for _ in range(bridge.MAX_PER_TICK)])
    bridge.process_tick(harness["repo"], ROOT)
    assert [call[0] for call in harness["calls"]].count("show") == bridge.MAX_PER_TICK
    assert len(promote_watch.load(harness["state"] / "promote-watch.json")["entries"]) == bridge.MAX_PER_TICK + 1

    base_entry = watched(0)
    malformed_replies = [client_reply(75, "error"), (0, "", True),
                         (0, json.dumps({"v": 1, "result": "ok", "data": {}}), False)]
    for key, value in (("id", "p1-deadbeef"), ("sha", "b" * 40), ("tag", "bad")):
        bad_data = {"id": APPROVAL, "state": "consumed", "sha": SHA, "branch": base_entry["branch"],
                    "channel": "cloud-session", "requested_by": "claude-cloud", "created": NOW,
                    "expires": NOW + 900, "approver": "operator", "approved_at": NOW, "reason": None,
                    "refusals": [], "push_at": NOW, "old": None, "new": SHA,
                    "tag": "hub-promote/20261215T120000Z", "check": CHECK}
        bad_data[key] = value
        malformed_replies.append(client_reply(data=bad_data))
    for reply in malformed_replies:
        promote_watch.save(harness["state"] / "promote-watch.json", {"v": 1, "last_accepted": NOW,
                                                                         "entries": [base_entry.copy()]})
        harness["calls"].clear(); harness["replies"].append(reply)
        bridge.process_tick(harness["repo"], ROOT)
        assert promote_watch.load(harness["state"] / "promote-watch.json")["entries"]

    expired = watched(99, NOW - 601)
    promote_watch.save(harness["state"] / "promote-watch.json", {"v": 1, "last_accepted": NOW,
                                                                     "entries": [expired]})
    harness["calls"].clear()
    bridge.process_tick(harness["repo"], ROOT)
    assert harness["commits"][-1][1]["reason"] == "promote watch expired; ask the operator"

    promote_watch.save(harness["state"] / "promote-watch.json", {"v": 1, "last_accepted": NOW,
                                                                     "entries": [base_entry.copy()]})
    harness["calls"].clear()
    harness["replies"].append((75, "", False))
    bridge.process_tick(harness["repo"], ROOT, last_tip="remote-tip")
    assert harness["calls"] == [("show", ("--id", base_entry["approval_id"]), 20)]
    assert promote_watch.load(harness["state"] / "promote-watch.json")["entries"]


def test_restart_paths(harness, monkeypatch):
    assert harness["state"].is_dir() and (harness["repo"] / "HEAD").is_file()
    path = harness["state"] / "promote-watch.json"
    entry = {"request_id": RID, "approval_id": APPROVAL, "sha": SHA, "branch": "k3d-manager-v1.51.0",
             "expires": NOW + 900, "card": "unposted", "notice_published": False}
    promote_watch.save(path, {"v": 1, "last_accepted": NOW, "entries": [entry]})
    processed = set()
    configure_tick(monkeypatch, harness, processed=processed, claims={RID})
    events = []
    real_save = promote_watch.save
    def record_save(save_path, state):
        if save_path == path and not state["entries"]:
            events.append("removed")
        return real_save(save_path, state)
    monkeypatch.setattr(promote_watch, "save", record_save)
    monkeypatch.setattr(bridge, "_store_outbox", lambda *args, **kwargs: events.append("outbox"))
    monkeypatch.setattr(bridge, "_remove_outbox", lambda *_args: events.append("outbox-removed"))
    real_recover = bridge._recover_orphaned_claims
    def recover(*args, **kwargs):
        events.append("recover")
        return real_recover(*args, **kwargs)
    monkeypatch.setattr(bridge, "_recover_orphaned_claims", recover)
    # Keep the harness's commit recorder while recording ordering in the test.
    def write_commit(*args, **kwargs):
        events.append("commit")
        return harness["commit"](*args, **kwargs)
    monkeypatch.setattr(bridge, "_write_commit", write_commit)
    result_ref, count = bridge.process_tick(harness["repo"], ROOT)
    commit_index = events.index("commit")
    remove_index = events.index("removed")
    assert events.index("recover") < commit_index < remove_index
    assert events[:3] == ["recover", "outbox", "commit"]
    assert result_ref == "ref-next" and count == 1
    assert processed == {RID}
    assert harness["commits"][-1][1]["status"] == "error"
    assert "not delivered" in harness["commits"][-1][1]["reason"]
    assert promote_watch.load(path)["entries"] == []
    assert harness["cards"] == []


def test_crash_after_final_commit_pushes_no_duplicate(harness, monkeypatch):
    assert harness["state"].is_dir() and (harness["repo"] / "HEAD").exists()
    entry = {"request_id": RID, "approval_id": APPROVAL, "sha": SHA, "branch": "k3d-manager-v1.51.0",
             "expires": NOW + 900, "card": "posted", "notice_published": True}
    promote_watch.save(harness["state"] / "promote-watch.json", {"v": 1, "last_accepted": NOW, "entries": [entry]})
    monkeypatch.setattr(bridge, "_remote_tip", lambda _repo: "tip")
    monkeypatch.setattr(bridge, "_fetch", lambda _repo: "ref")
    monkeypatch.setattr(bridge, "_processed", lambda *_: {RID})
    monkeypatch.setattr(bridge, "_claimed_ids", lambda: set())
    monkeypatch.setattr(bridge, "_request_ids", lambda *_: [])
    before = len(harness["commits"])
    bridge.process_tick(harness["repo"], ROOT)
    assert len(harness["commits"]) == before
    state = promote_watch.load(harness["state"] / "promote-watch.json")
    assert state["entries"] == []
    state["entries"] = [entry]; promote_watch.save(harness["state"] / "promote-watch.json", state)
    monkeypatch.setattr(bridge, "_processed", lambda *_: set())


def test_pending_notice_is_retried(harness, monkeypatch):
    assert harness["state"].is_dir() and (harness["repo"] / "HEAD").exists()
    entry = {"request_id": RID, "approval_id": APPROVAL, "sha": SHA, "branch": "k3d-manager-v1.51.0",
             "expires": NOW + 900, "card": "posted", "notice_published": False}
    promote_watch.save(harness["state"] / "promote-watch.json", {"v": 1, "last_accepted": NOW, "entries": [entry]})
    monkeypatch.setattr(bridge, "_remote_tip", lambda _repo: "tip")
    monkeypatch.setattr(bridge, "_fetch", lambda _repo: "ref")
    monkeypatch.setattr(bridge, "_processed", lambda *_: set())
    monkeypatch.setattr(bridge, "_claimed_ids", lambda: set())
    monkeypatch.setattr(bridge, "_request_ids", lambda *_: [])
    monkeypatch.setattr(bridge, "_promote_client", lambda *_args, **_kwargs: (75, "", False))
    original = bridge._write_commit
    attempts = [0]
    def fail_once(*args, **kwargs):
        if kwargs.get("pending") and attempts[0] == 0:
            attempts[0] += 1
            raise RuntimeError("transient")
        return original(*args, **kwargs)
    monkeypatch.setattr(bridge, "_write_commit", fail_once)
    configure_tick(monkeypatch, harness)
    bridge.process_tick(harness["repo"], ROOT)
    assert not promote_watch.load(harness["state"] / "promote-watch.json")["entries"][0]["notice_published"]
    monkeypatch.setattr(bridge, "_promote_client", lambda *_args, **_kwargs: (75, "", False))
    monkeypatch.setattr(bridge, "_write_commit", harness["commit"])
    commits_before_retry = len(harness["commits"])
    bridge.process_tick(harness["repo"], ROOT)
    retried = promote_watch.load(harness["state"] / "promote-watch.json")["entries"][0]
    assert retried["notice_published"] is True
    assert any(item[0] == RID and item[2].get("pending") is True
               for item in harness["commits"][commits_before_retry:])

    # A restart with a posted card and an unpublished notice resumes the same write.
    entry["notice_published"] = False
    promote_watch.save(harness["state"] / "promote-watch.json", {"v": 1, "last_accepted": NOW, "entries": [entry.copy()]})
    commits_before_restart = len(harness["commits"])
    bridge.process_tick(harness["repo"], ROOT)
    restarted = promote_watch.load(harness["state"] / "promote-watch.json")["entries"][0]
    assert restarted["notice_published"] is True
    assert any(item[0] == RID and item[2].get("pending") is True
               for item in harness["commits"][commits_before_restart:])

    # An already-processed request is cleaned up without publishing another notice.
    promote_watch.save(harness["state"] / "promote-watch.json", {"v": 1, "last_accepted": NOW, "entries": [entry.copy()]})
    monkeypatch.setattr(bridge, "_processed", lambda *_args: {RID})
    commits_before_processed = len(harness["commits"])
    bridge.process_tick(harness["repo"], ROOT)
    assert len(harness["commits"]) == commits_before_processed
    assert promote_watch.load(harness["state"] / "promote-watch.json")["entries"] == []


def test_failed_final_commit_keeps_the_watch_entry(harness, monkeypatch):
    assert harness["state"].is_dir() and (harness["repo"] / "HEAD").is_file()
    entry = {"request_id": RID, "approval_id": APPROVAL, "sha": SHA, "branch": "k3d-manager-v1.51.0",
             "expires": NOW + 900, "card": "posted", "notice_published": True}
    state_path = harness["state"] / "promote-watch.json"
    promote_watch.save(state_path, {"v": 1, "last_accepted": NOW, "entries": [entry.copy()]})
    processed = configure_tick(monkeypatch, harness)
    consumed = {"id": APPROVAL, "state": "consumed", "sha": SHA, "branch": entry["branch"],
                "channel": "cloud-session", "requested_by": "claude-cloud", "created": NOW - 10,
                "expires": NOW + 900, "approver": "operator", "approved_at": NOW, "reason": None,
                "refusals": [], "push_at": NOW, "old": "b" * 40, "new": SHA,
                "tag": "hub-promote/20261215T120000Z", "check": CHECK}
    harness["replies"].append(client_reply(data=consumed))
    def fail_final(*_args, pending=False, **_kwargs):
        if not pending:
            raise RuntimeError("final commit failed")
        return "ref-next"
    monkeypatch.setattr(bridge, "_write_commit", fail_final)
    with pytest.raises(RuntimeError, match="final commit failed"):
        bridge.process_tick(harness["repo"], ROOT)
    assert promote_watch.load(state_path)["entries"] == [entry]
    assert RID not in processed

    # Positive control: with the commit working, the final answer is stored and the watch is removed.
    promote_watch.save(state_path, {"v": 1, "last_accepted": NOW, "entries": [entry.copy()]})
    processed.clear()
    harness["replies"].append(client_reply(data=consumed))
    commits_before = len(harness["commits"])
    monkeypatch.setattr(bridge, "_write_commit", harness["commit"])
    bridge.process_tick(harness["repo"], ROOT)
    assert promote_watch.load(state_path)["entries"] == []
    assert RID in processed
    assert any(item[0] == RID and item[1].get("body", {}).get("status") == "promoted"
               for item in harness["commits"][commits_before:])


def test_helper_waits_on_a_promote_notice(tmp_path, harness):
    helper_root = tmp_path / "helper-checkout"
    helper_path = helper_root / "bin/k3dm-cloud-request"
    scratch_home = tmp_path / "home"
    scratch_home.mkdir(parents=True)
    assert scratch_home.is_dir()
    assert harness["repo"].is_dir() and subprocess.run(
        ["git", "--git-dir", str(harness["repo"]), "rev-parse", "--is-bare-repository"],
        capture_output=True, text=True, check=True).stdout.strip() == "true"
    (helper_root / "bin").mkdir(parents=True)
    shutil.copy2(ROOT / "bin/k3dm-cloud-request", helper_path)
    shutil.copytree(ROOT / "scripts/lib", helper_root / "scripts/lib")
    git_root = subprocess.run(["which", "git"], capture_output=True, text=True, check=True).stdout.strip()
    subprocess.run([git_root, "init", str(helper_root)], check=True, capture_output=True)
    subprocess.run([git_root, "-C", str(helper_root), "config", "user.name", "Bridge Test"], check=True)
    subprocess.run([git_root, "-C", str(helper_root), "config", "user.email", "bridge-test@example.invalid"], check=True)
    subprocess.run([git_root, "-C", str(helper_root), "remote", "add", "origin", str(harness["repo"])], check=True)
    stub_bin = tmp_path / "stub-bin"
    stub_bin.mkdir()
    git_stub = stub_bin / "git"
    git_stub.write_text("""#!/usr/bin/env python3
import json, os, pathlib, subprocess, sys
args = sys.argv[1:]
state = pathlib.Path(os.environ['PROMOTE_HELPER_STATE'])
assert pathlib.Path(os.environ['PROMOTE_HELPER_REPO']).is_dir()
if args[0] == 'show':
    path = args[1].split(':', 1)[1]
    rid = path.split('/')[-1].split('.')[0]
    if path.endswith('.pending.json'):
        value = {'schema': 1, 'id': rid, 'action': os.environ.get('PROMOTE_PENDING_ACTION', 'promote-request'),
                 'status': 'ok', 'http_status': 202,
                 'body': {'status': 'approval-pending', 'approval_id': 'p1765800000-1234abcd',
                          'expires_at': '2099-12-15T12:30:00Z'}}
        print(json.dumps(value))
    elif path.endswith('.json'):
        count = int(state.read_text()) + 1 if state.exists() else 1
        state.write_text(str(count))
        if count == 1 or os.environ.get('PROMOTE_PENDING_ACTION') != 'promote-request':
            value = {'status': 'ok', 'body': {'status': 'approval-pending',
                     'approval_id': 'p1765800000-1234abcd', 'expires_at': '2099-12-15T12:30:00Z'}}
        else:
            status = os.environ.get('PROMOTE_FINAL_STATUS', 'ok')
            value = {'status': status, 'body': {'status': 'promoted' if status == 'ok' else 'rejected'}}
        print(json.dumps(value))
else:
    result = subprocess.run([os.environ['PROMOTE_REAL_GIT'], *args], check=False)
    raise SystemExit(result.returncode)
""", encoding="utf-8")
    git_stub.chmod(0o755)

    def run_helper(label, *, final_status="ok", pending_action="promote-request", timeout="1"):
        state_file = tmp_path / f"helper-{label}.count"
        env = os.environ.copy()
        env.update({"HOME": str(scratch_home), "PATH": f"{stub_bin}:{env['PATH']}",
                    "PROMOTE_HELPER_STATE": str(state_file), "PROMOTE_HELPER_REPO": str(harness["repo"]),
                    "PROMOTE_REAL_GIT": git_root,
                    "PROMOTE_FINAL_STATUS": final_status, "PROMOTE_PENDING_ACTION": pending_action})
        return subprocess.run([sys.executable, str(helper_path), "promote-request", "--arg", f"sha={SHA}",
                               "--wait-final", "--timeout", timeout, "--poll-interval", "0.01"],
                              cwd=helper_root, env=env, capture_output=True, text=True, check=False)

    promoted = run_helper("promoted")
    assert promoted.returncode == 0 and "awaiting operator approval" in promoted.stderr
    assert '"status": "promoted"' in promoted.stdout
    rejected = run_helper("rejected", final_status="rejected")
    assert rejected.returncode == 3 and "awaiting operator approval" in rejected.stderr
    ignored = run_helper("wrong-action", pending_action="sandbox-up", timeout="0.05")
    assert ignored.returncode == 5 and "awaiting operator approval" not in ignored.stderr


def test_handler_never_falls_through(harness, monkeypatch):
    request_ids = [f"20261215T120000Z-promote-{index}" for index in range(bridge.MAX_PER_TICK)]
    request_values = {rid: request() for rid in request_ids}
    configure_tick(monkeypatch, harness, request_ids=request_ids, request_values=request_values)
    outcomes = [bridge._response(rid, "promote-request", "rejected", 0, reason="stub refusal")
                for rid in request_ids[:-1]] + [None]
    calls = [0]
    def handle(_repo, ref, rid, _request, _root, _now):
        outcome = outcomes[calls[0]]
        calls[0] += 1
        return ref, outcome
    monkeypatch.setattr(bridge, "handle_promote_request", handle)
    tail_calls = []
    monkeypatch.setattr(bridge, "_run_request_tail", lambda *args, **kwargs: tail_calls.append(args))
    next_ref, count = bridge.process_tick(harness["repo"], ROOT)
    assert next_ref is None and count == bridge.MAX_PER_TICK
    assert tail_calls == []
    assert len(harness["commits"]) == bridge.MAX_PER_TICK - 1
    assert all(call[1]["status"] == "rejected" for call in harness["commits"])
    assert {call[0] for call in harness["commits"]} == set(request_ids[:-1])


def test_promote_docs_strings(harness):
    n = bridge.PROMOTE_REQUEST_INTERVAL_SECONDS // 60
    docs = [ROOT / "docs/howto/cloud-session-requests.md", ROOT / "docs/howto/hub-promote.md",
            ROOT / "docs/architecture/cloud-bridge.md"]
    def carries_new_strings(path):
        content = path.read_text(encoding="utf-8")
        if path.name == "cloud-session-requests.md":
            return ("promote-request" in content
                    and f"one promote request is allowed per {n} minutes" in content
                    and "Nothing changes unless the operator approves" in content)
        if path.name == "hub-promote.md":
            return "promote-request" in content and "operator must approve it" in content.lower()
        return "Local promote action" in content and "operator approval" in content

    for path in docs:
        assert path.is_file()
        assert carries_new_strings(path)
    old = ROOT / "scripts/tests/fixtures/remote-promote-3a-docs"
    expected = {"cloud-session-requests.md", "hub-promote.md", "cloud-bridge.md"}
    assert old.is_dir()
    old_docs = {path.name: path for path in old.iterdir() if path.is_file()}
    assert set(old_docs) == expected
    assert all(not carries_new_strings(path) for path in old_docs.values())
