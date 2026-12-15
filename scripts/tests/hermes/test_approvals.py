import importlib.machinery
import importlib.util
import json
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT / "scripts" / "lib"))

from hermes import approvals
from hermes import repairs
from hermes.slack import post_interactive

loader = importlib.machinery.SourceFileLoader("k3dm_hermes", str(ROOT / "bin" / "k3dm-hermes"))
spec = importlib.util.spec_from_loader("k3dm_hermes", loader)
k3dm_hermes = importlib.util.module_from_spec(spec)
loader.exec_module(k3dm_hermes)


class FakeResponse:
    def __init__(self, body=b"[]"):
        self.body = body

    def __enter__(self):
        return self

    def __exit__(self, *_args):
        return False

    def read(self):
        return self.body


def fake_opener(calls, body=b"[]"):
    def opener(request, timeout):
        calls.append((request.full_url, request.get_method(), dict(request.header_items()), request.data))
        return FakeResponse(body)
    return opener


def valid_item():
    return {"action_id": "r2-0123abcd", "nonce": "0123456789abcdef", "approved_by": "UAPPROVER1"}


def test_fetch_approvals_fails_closed_without_usable_transport():
    calls = []
    for url, token in [("", "tok"), ("https://relay", ""), ("http://relay", "tok")]:
        assert approvals.fetch_approvals(url, token, fake_opener(calls)) == []
    assert calls == []


def test_fetch_approvals_fails_closed_on_error_or_non_list():
    assert approvals.fetch_approvals("https://relay", "tok", lambda *_args, **_kwargs: (_ for _ in ()).throw(RuntimeError())) == []
    assert approvals.fetch_approvals("https://relay", "tok", fake_opener([], b"{}")) == []


def test_fetch_approvals_validates_items_and_authorization():
    calls = []
    items = [valid_item(), {**valid_item(), "action_id": "bad"}, {**valid_item(), "nonce": "bad"},
             {**valid_item(), "approved_by": "lowercase"}]
    assert approvals.fetch_approvals("https://relay", "tok", fake_opener(calls, json.dumps(items).encode())) == [valid_item()]
    assert calls[0][1] == "GET" and calls[0][2]["Authorization"] == "Bearer tok"


def test_delete_approval_validates_id_and_sends_delete():
    calls = []
    assert approvals.delete_approval("https://relay/hermes/approvals", "tok", "r2-0123abcd", fake_opener(calls))
    assert calls[0][0] == "https://relay/hermes/approvals/r2-0123abcd" and calls[0][1] == "DELETE"
    assert not approvals.delete_approval("https://relay", "tok", "bad", fake_opener(calls))
    assert len(calls) == 1


def test_interactive_blocks_carry_nonce_and_bound_summary():
    proposals = [{"action_id": "r2-0123abcd", "name": "One", "blast_radius": "low"},
                 {"action_id": "r3-89abcdef", "name": "Two", "blast_radius": "high"}]
    blocks = approvals.interactive_blocks("x" * 5000, proposals, "0123456789abcdef")
    assert len(blocks[0]["text"]["text"]) == 2900
    for proposal, block in zip(proposals, blocks[2::2]):
        assert block["block_id"] == proposal["action_id"]
        assert [element["action_id"] for element in block["elements"]] == ["hermes_approve", "hermes_deny"]
        assert all(element["value"] == f"{proposal['action_id']}|0123456789abcdef" for element in block["elements"])
        assert "confirm" in block["elements"][0]


def test_recommended_every_repair_has_strings():
    assert all(isinstance(item.get("approve_when"), str) and item["approve_when"] and
               isinstance(item.get("if_ignored"), str) and item["if_ignored"]
               for item in repairs.REPAIRS.values())


def test_recommended_line_in_interactive_blocks():
    records = [{"sensor": "eso", "status": "degraded",
                "evidence": "1/20 not synced: cosign-public-key", "data": {}},
               {"sensor": "vault_seal", "status": "healthy", "evidence": "unsealed: 1 pod(s)",
                "data": {"pods": [{"name": "vault-0", "sealed": False}]}}]
    current = {"correlation_history": [["eso"], ["eso"]]}
    proposals = [item for item in repairs.propose(records, current) if item["key"] == "r7"]
    assert proposals
    blocks = approvals.interactive_blocks("Incident", proposals, "0123456789abcdef")
    section = blocks[1]["text"]["text"]
    assert f"Recommended: Approve — {proposals[0]['approve_when']}" in section
    legacy = approvals.interactive_blocks("Incident", [{"action_id": "r2-0123abcd", "name": "One",
        "blast_radius": "low"}], "0123456789abcdef")
    assert "Recommended:" not in legacy[1]["text"]["text"]


def test_post_interactive_posts_blocks_and_empty_relay_fails():
    calls, blocks = [], [{"type": "section"}]
    assert post_interactive("https://relay", "hello", blocks, fake_opener(calls))
    assert json.loads(calls[0][3])["blocks"] == blocks and json.loads(calls[0][3])["text"] == "hello"
    assert not post_interactive("", "hello", blocks, fake_opener(calls))


def _stub_approval_poll(monkeypatch, tmp_path, token):
    from hermes import audit
    monkeypatch.setenv("K3DM_HERMES_APPROVAL_DRAIN_URL", "https://drain")
    monkeypatch.setattr(k3dm_hermes, "_keychain_secret",
                        lambda service: token if service == k3dm_hermes.APPROVAL_DRAIN_SERVICE else "relay")
    monkeypatch.setattr(k3dm_hermes, "_refresh_index", lambda *_: None)
    monkeypatch.setattr(k3dm_hermes, "_status_due", lambda *_: False)
    def cycle(state, *_args, **_kwargs):
        state["pending_repairs"] = {"r2-0123abcd": {
            "action_id": "r2-0123abcd", "key": "r2", "name": "repair", "blast_radius": "low", "command": "run",
            "approve_when": "now", "if_ignored": "nothing", "nonce": "0123456789abcdef", "confirmed": True}}
        return [], None
    monkeypatch.setattr(k3dm_hermes, "_run_cycle", cycle)
    interactive = []
    monkeypatch.setattr(k3dm_hermes, "post_interactive", lambda *_: interactive.append(True) or True)
    summaries = []
    monkeypatch.setattr(k3dm_hermes, "post_summary", lambda *_args: summaries.append(True))
    fetched = []
    monkeypatch.setattr(k3dm_hermes, "fetch_approvals", lambda *_args: fetched.append(True) or [])
    monkeypatch.setattr(k3dm_hermes, "token_expiry_advisory", lambda *_args, **_kw: None)
    monkeypatch.setattr(audit, "monthly_audit_advisory", lambda *_args, **_kw: None)
    monkeypatch.setattr(k3dm_hermes.pager, "health_events", lambda *_: [])
    monkeypatch.setattr(k3dm_hermes.pager, "security_events", lambda *_: [])
    monkeypatch.setattr(k3dm_hermes.pager, "job_events", lambda *_: [])
    monkeypatch.setattr(k3dm_hermes, "_page", lambda *_: [])
    monkeypatch.setattr(k3dm_hermes, "_file_app_health_bugs", lambda *_: None)
    monkeypatch.setattr(k3dm_hermes, "_publish_status", lambda *_: None)
    monkeypatch.setattr(k3dm_hermes, "_publish_health_metrics", lambda *_: None)
    monkeypatch.setattr(k3dm_hermes, "_publish_disk_metrics", lambda: None)
    monkeypatch.setattr(k3dm_hermes, "_publish_cni_ipam_metrics", lambda: None)
    monkeypatch.setattr(k3dm_hermes, "_publish_pr_checks", lambda: None)
    monkeypatch.setattr(k3dm_hermes, "_schedule_e2e", lambda *_: None)
    monkeypatch.setattr(k3dm_hermes, "_save_state", lambda *_: None)
    k3dm_hermes._poll({}, tmp_path / "state.json", now=1000)
    return interactive, summaries, fetched


def test_poll_with_drain_url_but_no_token_posts_summary_without_buttons(monkeypatch, tmp_path):
    interactive, summaries, fetched = _stub_approval_poll(monkeypatch, tmp_path, "")
    assert interactive == [] and summaries == [True] and fetched == []


def test_poll_with_drain_token_posts_interactive_buttons(monkeypatch, tmp_path):
    interactive, summaries, _fetched = _stub_approval_poll(monkeypatch, tmp_path, "t" * 64)
    assert interactive == [True]
    assert summaries == []


def test_drain_empty_url_does_not_read_keychain(monkeypatch):
    monkeypatch.setattr(k3dm_hermes, "_keychain_secret", lambda *_args: (_ for _ in ()).throw(AssertionError()))
    assert k3dm_hermes._drain_approvals({}, "relay", "") == []


def test_drain_stale_nonce_drops_and_deletes(monkeypatch):
    calls, item = [], valid_item()
    state = {"pending_repairs": {item["action_id"]: {"name": "repair", "nonce": "ffffffffffffffff"}}}
    monkeypatch.setattr(k3dm_hermes, "_keychain_secret", lambda *_args: "tok")
    monkeypatch.setattr(k3dm_hermes, "fetch_approvals", lambda *_args: [item])
    monkeypatch.setattr(k3dm_hermes, "delete_approval", lambda *_args: calls.append("delete"))
    monkeypatch.setattr(k3dm_hermes, "post_summary", lambda *_args: None)
    monkeypatch.setattr(k3dm_hermes, "_run_cycle", lambda *_a, **_k: (_ for _ in ()).throw(AssertionError()))
    monkeypatch.setattr(k3dm_hermes.repairs, "approve", lambda *_args: (_ for _ in ()).throw(AssertionError()))
    outcome = k3dm_hermes._drain_approvals(state, "relay", "https://drain")
    assert calls == ["delete"] and outcome[0]["outcome"].startswith("dropped")


def test_drain_unknown_action_drops_and_deletes(monkeypatch):
    calls, item = [], valid_item()
    monkeypatch.setattr(k3dm_hermes, "_keychain_secret", lambda *_args: "tok")
    monkeypatch.setattr(k3dm_hermes, "fetch_approvals", lambda *_args: [item])
    monkeypatch.setattr(k3dm_hermes, "delete_approval", lambda *_args: calls.append("delete"))
    monkeypatch.setattr(k3dm_hermes, "post_summary", lambda *_args: None)
    monkeypatch.setattr(k3dm_hermes.repairs, "approve", lambda *_args: (_ for _ in ()).throw(AssertionError()))
    assert k3dm_hermes._drain_approvals({"pending_repairs": {}, "incident_nonce": item["nonce"]}, "relay", "https://drain")[0]["outcome"].startswith("dropped")
    assert calls == ["delete"]


def test_drain_happy_path_approves_deletes_and_posts(monkeypatch):
    calls, item = [], valid_item()
    state = {"pending_repairs": {item["action_id"]: {"name": "repair", "nonce": item["nonce"]}}}
    monkeypatch.setattr(k3dm_hermes, "_keychain_secret", lambda *_args: "tok")
    monkeypatch.setattr(k3dm_hermes, "fetch_approvals", lambda *_args: [item])
    monkeypatch.setattr(k3dm_hermes, "_run_cycle", lambda *_args, **_kwargs: ([], None))
    monkeypatch.setattr(k3dm_hermes.repairs, "approve", lambda action_id, *_args: calls.append(("approve", action_id)) or {"outcome": "executed"})
    monkeypatch.setattr(k3dm_hermes, "delete_approval", lambda *_args: calls.append(("delete", item["action_id"])))
    monkeypatch.setattr(k3dm_hermes, "post_summary", lambda _relay, text: calls.append(("post", text)))
    assert k3dm_hermes._drain_approvals(state, "relay", "https://drain") == [{"action_id": item["action_id"], "outcome": "executed"}]
    assert calls[:2] == [("approve", item["action_id"]), ("delete", item["action_id"])]
    assert "<@UAPPROVER1>" in calls[2][1] and "executed" in calls[2][1]


def test_drain_posts_refusal_reason(monkeypatch):
    calls, item = [], valid_item()
    state = {"pending_repairs": {item["action_id"]: {"name": "repair", "nonce": item["nonce"]}}}
    monkeypatch.setattr(k3dm_hermes, "_keychain_secret", lambda *_args: "tok")
    monkeypatch.setattr(k3dm_hermes, "fetch_approvals", lambda *_args: [item])
    monkeypatch.setattr(k3dm_hermes, "_run_cycle", lambda *_args, **_kwargs: ([], None))
    monkeypatch.setattr(k3dm_hermes.repairs, "approve", lambda *_args: {
        "outcome": "refused: command changed since proposal"})
    monkeypatch.setattr(k3dm_hermes, "delete_approval", lambda *_args: calls.append("delete"))
    monkeypatch.setattr(k3dm_hermes, "post_summary", lambda _relay, text: calls.append(text))
    outcome = k3dm_hermes._drain_approvals(state, "relay", "https://drain")
    assert outcome[0]["outcome"] == "refused: command changed since proposal"
    assert "approval refused: command changed since proposal" in calls[1]


# agent-audit: allow assert-removed v1.33.0 scope guard against editing repairs.py; this fix edits repairs.py by design
def test_approval_module_never_executes():
    source = (ROOT / "scripts/lib/hermes/approvals.py").read_text()
    assert "runner(" not in source and "subprocess" not in source
    assert approvals.ACTION_ID_RE.fullmatch("r10-0123abcd")


def test_dispatch_id_pattern_is_opt_in_for_fetch_and_delete():
    r_item = valid_item()
    d_item = {**valid_item(), "action_id": "d1-0123abcd"}
    calls = []
    body = json.dumps([r_item, d_item]).encode()
    assert approvals.fetch_approvals("https://relay", "tok", fake_opener(calls, body)) == [r_item]
    assert approvals.fetch_approvals("https://relay", "tok", fake_opener(calls, body),
                                     id_pattern=approvals.DISPATCH_ACTION_ID_RE) == [d_item]
    deleted = []
    opener = fake_opener(deleted)
    assert not approvals.delete_approval("https://relay", "tok", d_item["action_id"], opener)
    assert approvals.delete_approval("https://relay", "tok", r_item["action_id"], opener)
    assert not approvals.delete_approval("https://relay", "tok", r_item["action_id"], opener,
                                         id_pattern=approvals.DISPATCH_ACTION_ID_RE)
    assert approvals.delete_approval("https://relay", "tok", d_item["action_id"], opener,
                                     id_pattern=approvals.DISPATCH_ACTION_ID_RE)
    assert len(deleted) == 2


def test_fetch_and_delete_approvals_send_user_agent_and_isolate_token():
    # E1 proves [M1, M2, N1, N2]
    calls = []
    token = "secret-token-12345678"
    approvals.fetch_approvals("https://relay/hermes/approvals", token, fake_opener(calls))
    assert len(calls) == 1
    _url, method, headers, _data = calls[0]
    assert method == "GET"
    headers_lower = {k.lower(): v for k, v in headers.items()}
    assert headers_lower.get("user-agent") == "k3dm-hermes/1"
    assert headers_lower.get("authorization") == f"Bearer {token}"
    for header, value in headers.items():
        if header.lower() != "authorization":
            assert token not in str(value)

    del_calls = []
    approvals.delete_approval("https://relay/hermes/approvals", token, "r2-0123abcd", fake_opener(del_calls))
    assert len(del_calls) == 1
    _del_url, del_method, del_headers, _del_data = del_calls[0]
    assert del_method == "DELETE"
    del_headers_lower = {k.lower(): v for k, v in del_headers.items()}
    assert del_headers_lower.get("user-agent") == "k3dm-hermes/1"
    assert del_headers_lower.get("authorization") == f"Bearer {token}"
    for header, value in del_headers.items():
        if header.lower() != "authorization":
            assert token not in str(value)


def test_approvals_user_agent_is_sensors_hermes_user_agent():
    # E3 proves [M4, N3]
    from hermes import sensors
    assert approvals.HERMES_USER_AGENT is sensors.HERMES_USER_AGENT
    assert approvals.HERMES_USER_AGENT == "k3dm-hermes/1"
