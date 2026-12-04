"""Offline auth, route-policy, audit and render tests for dispatch capability."""

import json
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT / "scripts" / "lib"))

from webhook import auth, policy, render


def test_dispatch_token_and_routes(monkeypatch):
    monkeypatch.setattr(auth, "_get_token", lambda: "${ADMIN}")
    monkeypatch.setattr(auth, "_get_reader_token", lambda: "${READER}")
    monkeypatch.setattr(auth, "_get_cloud_runner_token", lambda: "${CLOUD}")
    monkeypatch.setattr(auth, "_get_dispatch_runner_token", lambda: "${DISPATCH}")
    assert auth._resolve_token_role("${DISPATCH}") == "dispatch-runner"
    paths = ("/api/v1/slack-dispatch/claim", "/api/v1/slack-dispatch/s1-1234abcd/note")
    for path in paths:
        route = policy.dispatch_route_policy(path)
        effective = policy.effective_policy(route, path, {})
        assert policy._policy_allows("dispatch-runner", effective)
        for role in ("admin", "reader", "cloud-runner"):
            assert not policy._policy_allows(role, effective)
        admin_header_role = policy._request_role({"X-K3DM-Role": "admin"}, "admin")
        assert not policy._policy_allows(admin_header_role, effective)
    assert policy.dispatch_route_policy("/api/v1/slack-dispatch/s1-1234abcd\n/note") is None
    assert policy.dispatch_route_policy("/api/v1/slack-dispatch/s1-1234abcd/note/") is None
    admin_route = {"action_name": "argocd-upgrade", "min_role": "admin"}
    assert policy._policy_allows("admin", policy.effective_policy(admin_route, "/api/v1/argocd-upgrade", {}))
    for path, route in policy._ACTION_POLICY.items():
        assert not policy._policy_allows("dispatch-runner", route), path


def test_roles_survive_effective_policy_and_header_cannot_override():
    route = {"action_name": "restricted", "min_role": "admin", "roles": {"dispatch-runner"}}
    effective = policy.effective_policy(route, "/restricted", {})
    assert effective["roles"] == {"dispatch-runner"}
    for role in ("admin", "reader", "cloud-runner"):
        assert not policy._policy_allows(role, effective)


def test_allowlist_reads_each_time_and_fails_closed(monkeypatch):
    values = iter(("AB,C-D xyz\nZZ", "xy", ""))
    monkeypatch.setattr(auth, "_keychain_secret", lambda _service: next(values))
    assert auth.dispatch_allowlist() == frozenset({"AB", "ZZ"})
    assert auth.dispatch_allowlist() == frozenset()
    assert auth.dispatch_allowlist() == frozenset()
    monkeypatch.setattr(auth, "_keychain_secret", lambda _service: "${ERROR}")
    assert auth.dispatch_allowlist() == frozenset()
    monkeypatch.setattr(auth, "_keychain_secret", lambda _service: (_ for _ in ()).throw(OSError("unreadable")))
    assert auth.dispatch_allowlist() == frozenset()


def test_render_blocks_and_legacy_body(monkeypatch):
    captured = []
    class Response:
        def __enter__(self): return self
        def __exit__(self, *_args): return None
        def read(self): return b'{"ok":true,"ts":"123"}'
    def post(request, timeout):
        captured.append(request.data)
        return Response()
    monkeypatch.setattr(render, "SLACK_BOT_TOKEN", "${TOKEN}")
    monkeypatch.setattr(render, "SLACK_CHANNEL_ID", "C1")
    monkeypatch.setattr(render.urllib.request, "urlopen", post)
    assert render._post_slack_bot("text") == "123"
    old_body = captured[-1]
    assert render._post_slack_bot("text", blocks=[{"type": "section"}]) == "123"
    assert json.loads(captured[-1])["blocks"] == [{"type": "section"}]
    monkeypatch.setattr(render.json, "dumps", lambda *a, **kw: "")
    # Exact legacy serialization remains the original channel/text payload when blocks are omitted.
    assert json.loads(old_body) == {"channel": "C1", "text": "text"}


def test_audit_records_capability_role_as_is(tmp_path, monkeypatch):
    monkeypatch.setattr(policy, "AUDIT_DIR", tmp_path)
    policy._audit_remote_action("/x", "x", "actor", "cloud-runner", True)
    row = json.loads((tmp_path / "remote-operator.jsonl").read_text().splitlines()[0])
    assert row["role"] == "cloud-runner"
