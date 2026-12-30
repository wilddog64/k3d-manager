import importlib.machinery
import importlib.util
import json
import os
import sys
import time
from datetime import datetime
from pathlib import Path
from zoneinfo import ZoneInfo

ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT / "scripts" / "lib"))

from hermes import pager
from hermes.records import record
from hermes.sensors import argocd

def keychain(values):
    return lambda service: values.get(service, "")


def webhook_down():
    return [record("eso", "unknown", "ESO status source unavailable"),
            record("data_layer", "unknown", "data layer status source unavailable"),
            record("node_pressure", "healthy", "all readable nodes healthy"),
            record("ci", "healthy", "ok")]


def all_healthy():
    return [record("eso", "healthy", "ok"), record("data_layer", "healthy", "ok"),
            record("node_pressure", "healthy", "ok"),
            record("ci", "healthy", "ok")]


# agent-audit: allow assert-removed the Gmail send path and its Keychain items are gone, see docs/plans/v1.51.2-batch-6b-hermes-texts.md (Files)
def _local(hour, minute=0, day=15):
    return datetime(2026, 9, day, hour, minute, tzinfo=ZoneInfo("America/Los_Angeles"))


def _send_ok(sent):
    def send(text):
        sent.append(text)
        return True
    return send


def test_send_text_uses_only_explicit_stub_stdin_and_hides_output(tmp_path, capfd):
    stub = tmp_path / "send-stub"
    capture = tmp_path / "received"
    stub.write_text("#!/bin/sh\ncat > \"$CAPTURE_PATH\"\necho private-output >&2\n"
                    "if grep -qx fail \"$CAPTURE_PATH\"; then exit 1; fi\n")
    stub.chmod(0o700)
    assert stub.is_file() and os.access(stub, os.X_OK)
    old = os.environ.get("CAPTURE_PATH")
    os.environ["CAPTURE_PATH"] = str(capture)
    try:
        assert pager.send_text("x" * 500, program=str(stub))
    finally:
        if old is None:
            os.environ.pop("CAPTURE_PATH", None)
        else:
            os.environ["CAPTURE_PATH"] = old
    assert capture.read_text() == "x" * 300
    failed_stub = tmp_path / "failed-send-stub"
    failed_stub.write_text("#!/bin/sh\necho private-output\nexit 1\n")
    failed_stub.chmod(0o700)
    assert failed_stub.is_file() and os.access(failed_stub, os.X_OK)
    assert not pager.send_text("fail", program=str(failed_stub), timeout=2)
    captured = capfd.readouterr()
    assert captured.out == "" and captured.err == ""


def test_webhook_down_pages_once_after_two_polls_then_recovers():
    state = {}
    assert pager.health_events(webhook_down(), state) == []
    second = pager.health_events(webhook_down(), state)
    assert len(second) == 1 and "webhook DOWN" in second[0]
    assert pager.health_events(webhook_down(), state) == []
    recovered = pager.health_events(all_healthy(), state)
    assert recovered == ["Hermes: k3dm webhook recovered"]
    assert pager.health_events(all_healthy(), state) == []


def webhook_late(answer=True):
    return [record("eso", "unknown", "source unavailable", data={"webhook_answers": answer}),
            record("data_layer", "unknown", "source unavailable", data={"webhook_answers": answer})]


def test_webhook_late_page_and_recovery_are_independent_of_down_page():
    state = {}
    for _ in range(20):
        events = pager.health_events(webhook_late(), state)
        assert not any("DOWN" in event for event in events)
        if _ == 5:
            assert events == ["Hermes: k3dm webhook is up, but its health report is late, empty or not readable for 30+ min"]
        else:
            assert events == []
    assert pager.health_events(all_healthy(), state) == ["Hermes: k3dm webhook health report is back"]
    assert pager.health_events(all_healthy(), state) == []


def test_webhook_down_late_transitions_and_missed_answer():
    state = {}
    assert pager.health_events(webhook_down(), state) == []
    assert "DOWN" in pager.health_events(webhook_down(), state)[0]
    assert pager.health_events(webhook_late(), state) == ["Hermes: k3dm webhook recovered"]
    assert pager.health_events(webhook_late(False), state) == []
    assert pager.health_events(webhook_late(), state) == []
    assert pager.health_events(webhook_late(), state) == []
    assert pager.health_events(webhook_down(), state) == []
    assert "DOWN" in pager.health_events(webhook_down(), state)[0]
    assert pager.health_events(all_healthy(), state) == ["Hermes: k3dm webhook recovered"]


def test_open_late_page_survives_a_missed_answer_and_a_real_outage():
    state = {}
    for _ in range(6):
        pager.health_events(webhook_late(), state)
    assert pager.health_events(webhook_late(False), state) == []
    for _ in range(8):
        assert pager.health_events(webhook_late(), state) == []
    assert pager.health_events(webhook_late(False), state) == []
    events = pager.health_events(webhook_late(False), state)
    assert len(events) == 1 and "DOWN" in events[0]
    assert pager.health_events(all_healthy(), state) == [
        "Hermes: k3dm webhook recovered", "Hermes: k3dm webhook health report is back"]


def test_webhook_late_ends_only_when_sensor_is_known():
    state = {}
    for _ in range(6):
        pager.health_events(webhook_late(), state)
    mixed = webhook_late()
    mixed[0] = record("eso", "healthy", "ok")
    assert pager.health_events(mixed, state) == ["Hermes: k3dm webhook health report is back"]


def test_other_sensor_unknown_pages_after_six_polls_with_evidence():
    stuck = [record("eso", "healthy", "ok"), record("data_layer", "healthy", "ok"),
             record("node_pressure", "healthy", "ok"),
             record("argocd", "unknown", "ArgoCD status source unavailable: credential rejected")]
    state = {}
    results = [pager.health_events(stuck, state) for _ in range(7)]
    assert results[:5] == [[]] * 5
    assert len(results[5]) == 1 and "argocd" in results[5][0] and "credential rejected" in results[5][0]
    assert results[6] == []
    healthy = stuck[:2] + [record("argocd", "healthy", "12 applications healthy")]
    assert pager.health_events(healthy, state) == ["Hermes: argocd check recovered"]


def test_node_pressure_unknown_pages_as_a_generic_sensor_after_six_polls():
    records = [record("eso", "healthy", "ok"), record("data_layer", "healthy", "ok"),
               record("node_pressure", "unknown", "node status source unavailable")]
    state = {}
    results = [pager.health_events(records, state) for _ in range(7)]
    assert len(results[5]) == 1 and "node_pressure check unknown" in results[5][0]


def test_single_flap_never_pages():
    state = {}
    for _ in range(10):
        assert pager.health_events(webhook_down()[:1] + all_healthy()[1:], state) == []
        assert pager.health_events(all_healthy(), state) == []


def test_job_failure_pages_after_two_failed_polls_then_recovers():
    state = {}
    assert pager.job_events(state, "RuntimeError") == []
    failing = pager.job_events(state, "RuntimeError")
    assert len(failing) == 1 and "RuntimeError" in failing[0]
    assert pager.job_events(state, "RuntimeError") == []
    assert pager.job_events(state, None) == ["Hermes: poll job recovered"]
    assert pager.job_events(state, None) == []


def github_get(code_scanning, dependabot, calls=None):
    def get(path, headers):
        if calls is not None:
            calls.append((path, headers))
        if "code-scanning" in path:
            return code_scanning
        if "dependabot" in path:
            return dependabot
        raise AssertionError(path)
    return get


CS_HIGH = {"number": 3, "rule": {"security_severity_level": "high"}}
CS_LOW = {"number": 4, "rule": {"security_severity_level": "low"}}
DEP_CRIT = {"number": 9, "security_advisory": {"severity": "critical"}}


def test_security_pages_new_severe_alerts_once_per_hour():
    state = {}
    calls = []
    keys = keychain({"audit": "tok"})
    first = pager.security_events(github_get([CS_HIGH, CS_LOW], [DEP_CRIT], calls), keys,
                                  state, "2026-09-15T13", "audit", "o/r")
    assert len(first) == 1
    assert "2 new" in first[0] and "code-scanning #3" in first[0] and "dependabot #9" in first[0]
    assert "#4" not in first[0]
    assert calls[0][1] == {"Authorization": "token tok"}
    assert pager.security_events(github_get([CS_HIGH], [DEP_CRIT], calls), keys,
                                 state, "2026-09-15T13", "audit", "o/r") == []
    assert len(calls) == 2
    assert pager.security_events(github_get([CS_HIGH], [DEP_CRIT]), keys,
                                 state, "2026-09-15T14", "audit", "o/r") == []
    newer = {"number": 10, "security_vulnerability": {"severity": "HIGH"}}
    third = pager.security_events(github_get([CS_HIGH], [DEP_CRIT, newer]), keys,
                                  state, "2026-09-15T15", "audit", "o/r")
    assert len(third) == 1 and "1 new" in third[0] and "dependabot #10" in third[0]


def test_security_fails_quiet_and_retries_without_token_or_on_error():
    state = {}

    def broken(path, headers):
        raise OSError("403")

    assert pager.security_events(broken, keychain({}), state, "h1", "audit", "o/r") == []
    assert pager.security_events(broken, keychain({"audit": "tok"}), state, "h1", "audit", "o/r") == []
    assert "pager_security_hour" not in state


def test_deliver_counts_only_successful_texts_and_resets_utc_day():
    state = {"texts": {"page-a": {"text": "a", "up": None, "open": True,
                                    "texted": None, "reminded": False, "owed": False},
                       "page-b": {"text": "b", "up": None, "open": True,
                                    "texted": None, "reminded": False, "owed": False}}}
    sent = []
    calls = []

    def send(text):
        calls.append(text)
        if text == "a":
            return False
        sent.append(text)
        return True

    assert pager.deliver(state, _local(7), send, budget=1) == []
    assert state["pager_budget"]["count"] == 0
    assert state["texts"]["page-a"]["texted"] is None
    state["texts"].pop("page-a")
    assert pager.deliver(state, _local(8), _send_ok(sent), budget=1) == ["b"]
    assert state["pager_budget"]["count"] == 1
    assert pager.deliver(state, _local(7, day=16), _send_ok(sent), budget=1) == []
    assert state["pager_budget"] == {"day": "2026-09-16", "count": 0}
    assert calls == ["a"] and sent == ["b"]


def test_daily_limit_posts_once_when_due_and_budget_positive_control_sends():
    state = {"texts": {"page": {"text": "down", "up": None, "open": True,
                                  "texted": None, "reminded": False, "owed": False}},
             "pager_budget": {"day": "2026-09-15", "count": 1}}
    notices = []
    assert pager.deliver(state, _local(7), _send_ok([]), budget=1, notify=notices.append) == []
    assert pager.deliver(state, _local(8), _send_ok([]), budget=1, notify=notices.append) == []
    assert notices == ["Hermes reached its limit of 1 texts today. Slack still gets everything."]
    state["pager_budget"]["count"] = 0
    sent = []
    assert pager.deliver(state, _local(9), _send_ok(sent), budget=1) == ["down"]


def test_daily_limit_follows_the_local_day_not_utc():
    def page():
        return {"page": {"text": "down", "up": None, "open": True,
                         "texted": None, "reminded": False, "owed": False}}

    state = {"texts": page()}
    sent = []
    assert pager.deliver(state, _local(15), _send_ok(sent), budget=1) == ["down"]
    state["texts"] = page()
    assert pager.deliver(state, _local(18), _send_ok(sent), budget=1) == []
    assert pager.deliver(state, _local(22), _send_ok(sent), budget=1) == []
    assert pager.deliver(state, _local(7, day=16), _send_ok(sent), budget=1) == ["down"]
    state["texts"] = page()
    assert pager.deliver(state, _local(16, day=16), _send_ok(sent), budget=1) == []
    assert state["pager_budget"] == {"day": "2026-09-16", "count": 1}


def test_day_window_boundaries_and_recovery_episode_rules():
    zone = ZoneInfo("America/Los_Angeles")
    state = {"pager_open": [], "texts": {}}
    down, up = "page is down", "page recovered"
    pager._transition(state, "page", True, down, up)
    sent = []
    for hour, minute in ((23, 0), (6, 59)):
        assert pager.deliver(state, _local(hour, minute), _send_ok(sent)) == []
    assert sent == [] and state["texts"]["page"]["texted"] is None
    before_night = {"pager_open": [], "texts": {}}
    pager._transition(before_night, "page", True, down, up)
    assert pager.deliver(before_night, _local(22, 59), _send_ok(sent)) == [down]
    assert sent == [down]
    assert pager.deliver(state, _local(7), _send_ok(sent)) == [down]
    assert pager._transition(state, "page", False, down, up) == [up]
    assert pager.deliver(state, _local(23), _send_ok(sent)) == []
    assert pager.deliver(state, _local(7, day=16), _send_ok(sent)) == [up]
    assert "page" not in state["texts"]

    overnight = {"pager_open": [], "texts": {}}
    pager._transition(overnight, "page", True, down, up)
    assert pager._transition(overnight, "page", False, down, up) == [up]
    assert pager.deliver(overnight, _local(6, 59, day=16), _send_ok(sent)) == []
    assert pager.deliver(overnight, _local(7, day=16), _send_ok(sent)) == []
    assert "page" not in overnight["texts"]

    owed = {"pager_open": [], "texts": {}}
    pager._transition(owed, "page", True, down, up)
    assert pager.deliver(owed, _local(7, day=16), _send_ok(sent)) == [down]
    pager._transition(owed, "page", False, down, up)
    pager._transition(owed, "page", True, down, up)
    assert owed["texts"]["page"]["owed"] is True
    pager._transition(owed, "page", False, down, up)
    assert pager.deliver(owed, _local(8, day=16), _send_ok(sent)) == [up]
    assert "page" not in owed["texts"]

    assert zone.key == "America/Los_Angeles"


def test_recovery_stays_owed_through_several_episodes_at_night():
    state, sent = {}, []
    down, up = "page is down", "page recovered"
    pager._transition(state, "page", True, down, up)
    assert pager.deliver(state, _local(22), _send_ok(sent)) == [down]
    for firing in (False, True, False, True, False):
        pager._transition(state, "page", firing, down, up)
        assert pager.deliver(state, _local(23, 30), _send_ok(sent)) == []
    assert pager.deliver(state, _local(7, day=16), _send_ok(sent)) == [up]
    assert "page" not in state["texts"]


def test_send_text_takes_its_program_from_the_environment_and_kills_the_whole_group(tmp_path, monkeypatch):
    stub, child = tmp_path / "send-stub", tmp_path / "child"
    stub.write_text(f"#!/bin/sh\nsleep 60 &\necho $! > '{child}'\nwait\n")
    stub.chmod(0o700)
    monkeypatch.setenv("K3DM_IMESSAGE_NOTIFY_BIN", str(stub))
    began = time.monotonic()
    assert pager.send_text("x", timeout=1) is False
    assert time.monotonic() - began < 10
    pid = int(child.read_text())
    for _ in range(50):
        try:
            os.kill(pid, 0)
        except ProcessLookupError:
            break
        time.sleep(0.1)
    else:
        raise AssertionError("the child of the send program still runs")
    monkeypatch.setenv("K3DM_IMESSAGE_NOTIFY_BIN", str(tmp_path / "missing"))
    assert pager.send_text("x") is False


def _due_of_each_kind():
    def item(text, **more):
        return {"text": text, "up": None, "open": True, "texted": None, "reminded": False, "owed": False, **more}
    old = "2026-09-14T12:00:00+00:00"
    return {"texts": {"repair:b": item("old offer", texted=old), "repair:a": item("new offer"),
                      "security:dependabot #9": item("o/r"), "security:code-scanning #3": item("o/r"),
                      "closed": item("x", open=False, up="closed recovered", texted=old), "page": item("page is down")}}


def test_night_sends_nothing_and_the_morning_sends_each_kind_in_order():
    state, sent = _due_of_each_kind(), []
    before = json.dumps(state["texts"])
    for hour, minute in ((23, 0), (0, 0), (3, 0), (6, 59)):
        assert pager.deliver(state, _local(hour, minute), _send_ok(sent)) == []
    assert json.dumps(state["texts"]) == before
    assert pager.deliver(state, _local(7), _send_ok(sent)) == [
        "page is down", "closed recovered",
        "Hermes security: 2 new critical/high alert(s) in o/r: code-scanning #3, dependabot #9",
        "Hermes offers a repair: new offer. Approve it in Slack.",
        "Hermes still waits for your answer: old offer. Approve it in Slack."]
    assert pager.deliver(state, _local(8), _send_ok(sent)) == []


def test_a_failed_poll_sends_only_pages():
    state = _due_of_each_kind()
    others = {k: dict(v) for k, v in state["texts"].items() if ":" in k}
    assert pager.deliver(state, _local(12), _send_ok([]), only_pages=True) == ["page is down", "closed recovered"]
    assert {k: v for k, v in state["texts"].items() if ":" in k} == others


def test_a_closed_security_alert_takes_its_record_away():
    state, keys = {}, keychain({"audit": "tok"})
    pager.security_events(github_get([CS_HIGH], [DEP_CRIT]), keys, state, "h1", "audit", "o/r")
    assert sorted(state["texts"]) == ["security:code-scanning #3", "security:dependabot #9"]
    pager.security_events(github_get([], [DEP_CRIT]), keys, state, "h2", "audit", "o/r")
    assert sorted(state["texts"]) == ["security:dependabot #9"]


def test_a_quiet_poll_keeps_the_failure_streak():
    state, notices = _due_of_each_kind(), []
    for hour in (9, 10):
        pager.deliver(state, _local(hour), lambda _text: False, notify=notices.append)
    pager.deliver(state, _local(23), _send_ok([]), notify=notices.append)
    pager.deliver({**state, "texts": {}}, _local(12), _send_ok([]), notify=notices.append)
    assert state["text_health"]["fail_streak"] == 2 and notices == []
    pager.deliver(state, _local(13), lambda _text: False, notify=notices.append)
    assert notices == ["Hermes cannot send texts from this Mac. Slack still gets everything."]


def test_an_offer_that_slack_does_not_show_waits_and_an_ended_one_goes_away(monkeypatch):
    hermes = load_hermes()
    sent = []
    monkeypatch.setattr(hermes, "post_summary", lambda relay, text: True)
    monkeypatch.setattr(hermes.pager, "send_text", _send_ok(sent))
    offer = {"action_id": "r1-a", "name": "restart webhook", "key": "r1", "confirmed": True}
    state = {"pending_repairs": {"r1-a": offer}, "incident_active": False}
    hermes._page(state, [], "relay", now=_local(8))
    assert sent == []
    state["incident_active"] = True
    hermes._page(state, [], "relay", now=_local(9))
    assert len(sent) == 1
    offer["confirmed"] = False
    hermes._page(state, [], "relay", now=_local(14))
    offer["confirmed"] = True
    assert len(sent) == 1 and state["texts"]["repair:r1-a"]["texted"]
    hermes._page(state, [], "relay", now=_local(15))
    assert sent[1:] == ["Hermes still waits for your answer: restart webhook. Approve it in Slack."]
    state["pending_repairs"] = {}
    hermes._page(state, [], "relay", now=_local(16))
    assert state["texts"] == {} and len(sent) == 2


def test_offer_first_text_reminder_once_and_nonce_change_does_not_duplicate():
    sent = []
    state = {"texts": {"repair:r1": {"text": "restart webhook", "up": None, "open": True,
                                      "texted": None, "reminded": False, "owed": False}}}
    assert pager.deliver(state, _local(7), _send_ok(sent)) == [
        "Hermes offers a repair: restart webhook. Approve it in Slack."]
    first = state["texts"]["repair:r1"]["texted"]
    assert pager.deliver(state, _local(11), _send_ok(sent)) == [
        "Hermes still waits for your answer: restart webhook. Approve it in Slack."]
    assert pager.deliver(state, _local(22), _send_ok(sent)) == []
    assert len(sent) == 2 and first == "2026-09-15T14:00:00+00:00"


def test_security_new_alerts_batch_sorted_and_upgrade_seen_alerts_not_recorded():
    state = {"pager_security_seen": ["code-scanning #3", "dependabot #9"]}
    newer = {"number": 10, "security_advisory": {"severity": "critical"}}
    alerts = pager.security_events(github_get([CS_HIGH], [DEP_CRIT, newer]),
                                   keychain({"audit": "tok"}), state, "h1", "audit", "o/r")
    assert len(alerts) == 1 and "dependabot #10" in alerts[0]
    assert "security:code-scanning #3" not in state["texts"]
    sent = []
    assert pager.deliver(state, _local(7), _send_ok(sent)) == [
        "Hermes security: 1 new critical/high alert(s) in o/r: dependabot #10"]
    assert state["texts"]["security:dependabot #10"]["texted"] is not None


def test_three_failed_poll_attempts_notify_once_then_recovery_notifies():
    state = {"texts": {"page": {"text": "down", "up": None, "open": True,
                                 "texted": None, "reminded": False, "owed": False}}}
    notices = []
    assert pager.deliver(state, _local(7), lambda _text: False, notify=notices.append) == []
    assert pager.deliver(state, _local(8), lambda _text: False, notify=notices.append) == []
    assert pager.deliver(state, _local(9), lambda _text: False, notify=notices.append) == []
    assert notices == ["Hermes cannot send texts from this Mac. Slack still gets everything."]
    assert state["texts"]["page"]["texted"] is None
    assert pager.deliver(state, _local(10), _send_ok([]), notify=notices.append) == ["down"]
    assert notices[-1] == "Hermes can send texts again."


def test_argocd_rejected_credential_is_named_in_evidence():
    out = argocd(lambda *_: (20, '{"level":"fatal","msg":"rpc error: code = Unauthenticated desc = invalid session"}'),
                 {}, token="x")
    assert out["status"] == "unknown"
    assert "credential rejected" in out["evidence"]
    assert "source unavailable" in out["evidence"]
    assert argocd(lambda *_: (1, "dial tcp: timeout"), {}, token="x")["evidence"] == "ArgoCD status source unavailable"


def load_hermes():
    loader = importlib.machinery.SourceFileLoader("k3dm_hermes_pager", str(ROOT / "bin" / "k3dm-hermes"))
    spec = importlib.util.spec_from_loader("k3dm_hermes_pager", loader)
    module = importlib.util.module_from_spec(spec)
    loader.exec_module(module)
    return module


def test_failed_poll_pages_job_failure_and_reraises(tmp_path, monkeypatch):
    hermes = load_hermes()
    state_path = tmp_path / "state.json"
    pages = []
    monkeypatch.setenv("K3DM_HERMES_STATE", str(state_path))
    monkeypatch.setattr(sys, "argv", ["k3dm-hermes"])
    monkeypatch.setattr(hermes, "_poll", lambda *_: (_ for _ in ()).throw(RuntimeError("boom")))
    monkeypatch.setattr(hermes, "_keychain_secret", lambda service: "")
    monkeypatch.setattr(hermes.pager, "send_text", lambda _text: False)
    monkeypatch.setattr(hermes, "post_summary", lambda relay, text: pages.append(text))
    only_pages, deliver = [], hermes.pager.deliver
    monkeypatch.setattr(hermes.pager, "deliver", lambda *args, **more: only_pages.append(more["only_pages"]) or deliver(*args, **more))
    for _ in range(2):
        try:
            hermes.main()
        except RuntimeError:
            pass
        else:
            raise AssertionError("main must re-raise")
    assert len(pages) == 1 and "poll job failing (RuntimeError)" in pages[0]
    assert json.loads(state_path.read_text())["pager_open"] == ["job"]
    assert only_pages == [True, True]


def test_page_adds_one_offer_record_and_preserves_slack_post(monkeypatch):
    hermes = load_hermes()
    slack = []
    sent = []
    monkeypatch.setattr(hermes, "post_summary", lambda relay, text: slack.append((relay, text)) or True)
    monkeypatch.setattr(hermes.pager, "send_text", _send_ok(sent))
    state = {"pending_repairs": {"r1": {"action_id": "r1", "name": "restart webhook",
                                          "key": "r1", "confirmed": True}},
             "incident_active": True}
    text = "Hermes: page is down"
    hermes._page(state, [text], "relay", now=_local(7))
    assert slack == [("relay", text)]
    assert sent == ["Hermes offers a repair: restart webhook. Approve it in Slack."]
    assert state["texts"]["repair:r1"]["texted"] is not None
    state["pending_repairs"]["r1"]["nonce"] = "changed-readings"
    hermes._page(state, [], "relay", now=_local(8))
    assert sent == ["Hermes offers a repair: restart webhook. Approve it in Slack."]


def test_failed_poll_page_path_is_silent_at_night_but_keeps_slack(monkeypatch):
    hermes = load_hermes()
    slack = []
    sent = []
    monkeypatch.setattr(hermes, "post_summary", lambda relay, text: slack.append(text) or True)
    monkeypatch.setattr(hermes.pager, "send_text", _send_ok(sent))
    state = {}
    assert hermes.pager.job_events(state, "RuntimeError") == []
    text = hermes.pager.job_events(state, "RuntimeError")
    hermes._page(state, text, "relay", only_pages=True, now=_local(23))
    assert slack == text and sent == []
    assert state["texts"]["job"]["texted"] is None
