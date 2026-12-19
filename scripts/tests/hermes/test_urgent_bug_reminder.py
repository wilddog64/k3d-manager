from datetime import date, datetime, timedelta
import importlib.util
from importlib.machinery import SourceFileLoader
from pathlib import Path
from zoneinfo import ZoneInfo

from hermes import urgent_bug_reminder as reminder


TZ = ZoneInfo("America/Los_Angeles")
ROOT = Path(__file__).resolve().parents[3]
SPEC = importlib.util.spec_from_loader(
    "hermes_urgent_reminder_cycle",
    SourceFileLoader("hermes_urgent_reminder_cycle", str(ROOT / "bin/k3dm-hermes")))
hermes = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(hermes)


def _now(day="2026-12-19", hour=9, minute=0):
    return datetime.fromisoformat(f"{day}T{hour:02}:{minute:02}:00").replace(tzinfo=TZ)


def _bug(name, priority, status="OPEN", waiting="dispatch", extra=""):
    text = (f"**Status:** {status}\n**Priority:** {priority}\n**Waiting on:** {waiting}\n"
            f"{extra}\n## Details\nCANARY <!channel>")
    return name, text


def _run(rows, state=None, now=None, post=None, reader=None, env=None):
    posts = []
    def capture(text):
        posts.append(text)
        return True if post is None else post(text)
    result = reminder.daily_reminder(reader or (lambda: (rows, "origin/k3d-manager-v1.51.0", "4acd20cb")),
                                    state if state is not None else {}, now or _now(),
                                    env if env is not None else {}, capture)
    return result, posts


def test_p0_after_one_day_p1_after_three():
    rows = [_bug("2026-12-19-p0today.md", "P0"), _bug("2026-12-18-p0one.md", "P0"),
            _bug("2026-12-17-p1two.md", "P1"), _bug("2026-12-16-p1three.md", "P1"),
            _bug("2026-11-09-p2.md", "P2"), _bug("2026-11-09-landed.md", "P0", "LANDED")]
    result, posts = _run(rows)
    assert result == "posted"
    assert posts == ["Open urgent bugs (k3d-manager, release branch k3d-manager-v1.51.0 at 4acd20cb):\n"
                     "- P0, 1 day: 2026-12-18-p0one.md, waiting on: dispatch\n"
                     "- P1, 3 days: 2026-12-16-p1three.md, waiting on: dispatch\n"
                     "This comes every day until they are closed."]
    unknown, texts = _run([_bug("unknown-age.md", "P0")])
    assert unknown == "posted" and "P0, age unknown" in texts[0]
    many = [((date(2026, 12, 18) - timedelta(days=i)).isoformat() + f"-p{i}.md",
             "**Priority:** P0\n**Status:** OPEN") for i in range(20)]
    many.append(("closed-no-priority.md", "## Status\nFixed in v1.2.3\n"))
    _, texts = _run(many)
    bug_lines = [line for line in texts[0].splitlines() if line.startswith("- P0,")]
    assert len(bug_lines) == 15
    assert "and 5 more" in texts[0]
    assert "without a valid priority" not in texts[0]
    _, texts = _run([("missing.md", "**Status:** OPEN")])
    assert "1 open bug(s) without a valid priority" in texts[0]


def test_once_a_day_after_nine():
    state = {}
    reader = lambda: ([_bug("2026-12-18-p0.md", "P0")], "origin/k3d-manager-v1.51.0", "4acd20cb")
    assert reminder.daily_reminder(reader, state, _now(hour=8, minute=59), {}, lambda _: True) == "early"
    assert reminder.daily_reminder(reader, state, _now(), {}, lambda _: True) == "posted"
    assert reminder.daily_reminder(reader, state, _now(hour=9, minute=5), {}, lambda _: True) == "already"
    assert reminder.daily_reminder(reader, state, _now("2026-12-20"), {}, lambda text: "2 days" in text) == "posted"


def test_contained_or_being_fixed_is_still_listed():
    rows = [_bug("2026-12-10-contained.md", "P0", "OPEN — contained"),
            _bug("2026-12-10-fixing.md", "P0", waiting="fix running"),
            _bug("2026-12-10-deferred.md", "P0", "DEFERRED")]
    _, posts = _run(rows)
    assert len(posts) == 1 and "contained.md" in posts[0] and "fixing.md" in posts[0] and "deferred.md" in posts[0]


def test_editing_the_doc_does_not_restart_the_age():
    _, posts = _run([("2026-12-18-p0.md", "**Status:** OPEN\n**Priority:** P0\n"
                      "**Waiting on:** dispatch — since 2026-12-19\n")])
    assert "P0, 1 day" in posts[0]


def test_failed_post_is_tried_again():
    state = {}
    reader = lambda: ([_bug("2026-12-10-p0.md", "P0")], "origin/k3d-manager-v1.51.0", "4acd20cb")
    assert reminder.daily_reminder(reader, state, _now(), {}, lambda _: False) == "post_failed"
    assert reminder.daily_reminder(reader, state, _now(), {}, lambda _: (_ for _ in ()).throw(OSError())) == "post_failed"
    assert reminder.daily_reminder(reader, state, _now(), {}, lambda _: True) == "posted"
    assert state["urgent_bugs_day"] == "2026-12-19"


def test_unreadable_or_old_list_is_said():
    state = {}
    def fails():
        raise TimeoutError()
    result, posts = _run([], state, reader=fails)
    assert result == "posted" and "TimeoutError" in posts[0] and state["urgent_bugs_day"] == "2026-12-19"
    assert _run([_bug("2026-12-19-today.md", "P0")])[0] == "quiet"


def test_no_text_from_a_doc_is_posted():
    _, posts = _run([_bug("2026-12-10-CANARY-<!channel>.md", "P0", extra="CANARY <!channel>")],
                    reader=lambda: ([_bug("2026-12-10-CANARY-<!channel>.md", "P0", extra="CANARY <!channel>")],
                                    "origin/bad ! branch", "bad"))
    assert "CANARY" not in posts[0] and "<!channel>" not in posts[0]
    assert "<unsafe file name>" in posts[0] and "unknown branch" in posts[0] and "unknown" in posts[0]


def test_reads_the_fetched_branch_not_the_checkout():
    _, posts = _run([_bug("2026-12-10-origin.md", "P0")])
    assert "origin.md" in posts[0]


def _quiet_cycle(monkeypatch, state_file, now):
    from hermes import audit, docs_drift

    monkeypatch.setattr(hermes, "_refresh_index", lambda state, _now: None)
    monkeypatch.setattr(hermes, "_status_due", lambda *_: False)
    monkeypatch.setattr(hermes, "_run_cycle", lambda *_a, **_k: ([], None))
    monkeypatch.setattr(hermes, "_keychain_secret", lambda *_: "relay")
    monkeypatch.setattr(hermes, "_post_notices", lambda *_: None)
    monkeypatch.setattr(hermes, "_drain_approvals", lambda *_: [])
    monkeypatch.setattr(hermes, "token_expiry_advisory", lambda *_a, **_k: None)
    monkeypatch.setattr(audit, "monthly_audit_advisory", lambda *_a, **_k: None)
    monkeypatch.setattr(docs_drift, "weekly_docs_drift_advisory", lambda *_a, **_k: "already")
    for name in ("health_events", "security_events", "job_events"):
        monkeypatch.setattr(hermes.pager, name, lambda *_a, **_k: [])
    for name in ("_page", "_file_app_health_bugs", "_publish_status", "_push_kine_metrics",
                 "_push_public_endpoints", "_publish_health_metrics", "_publish_disk_metrics",
                 "_publish_orbstack_metrics", "_orbstack_notice", "_publish_cni_ipam_metrics",
                 "_publish_pr_checks", "_publish_inventory", "_schedule_e2e"):
        monkeypatch.setattr(hermes, name, lambda *_a, **_k: [])
    heartbeats = []
    monkeypatch.setattr(hermes, "_write_heartbeat_marker", heartbeats.append)
    return heartbeats


def test_poll_cycle_posts_once_and_saves_day_then_survives_reminder_error(monkeypatch, tmp_path):
    monkeypatch.setenv("K3DM_HERMES_URGENT_BUGS_ENABLED", "1")
    now = _now().timestamp()
    state_file = tmp_path / "state.json"
    posts = []
    heartbeats = _quiet_cycle(monkeypatch, state_file, now)
    real_save_state = hermes._save_state
    day_saves = []

    def save_state(path, state):
        if state.get("urgent_bugs_day"):
            day_saves.append(state["urgent_bugs_day"])
        return real_save_state(path, state)

    monkeypatch.setattr(hermes, "_save_state", save_state)
    monkeypatch.setattr(hermes, "_read_urgent_bugs", lambda *_: (
        [_bug("2026-12-18-due.md", "P0")], "origin/k3d-manager-v1.51.0", "4acd20cb"))
    monkeypatch.setattr(hermes, "post_summary", lambda _relay, text: posts.append(text) or True)
    state = {}
    assert hermes._poll_cycle(state, state_file, now=now) == 0
    assert len(posts) == 1 and "2026-12-18-due.md" in posts[0]
    assert __import__("json").loads(state_file.read_text())["urgent_bugs_day"] == "2026-12-19"
    assert day_saves.count("2026-12-19") >= 2
    assert heartbeats

    posts.clear()
    heartbeats.clear()
    monkeypatch.setattr(reminder, "daily_reminder",
                        lambda *_a, **_k: (_ for _ in ()).throw(OSError("injected")))
    assert hermes._poll_cycle({}, state_file, now=now + 86400) == 0
    assert heartbeats


def test_switch_off():
    calls = []
    assert reminder.daily_reminder(lambda: calls.append(1), {}, _now(), {"K3DM_HERMES_URGENT_BUGS_ENABLED": "0"}, None) == "disabled"
    assert reminder.daily_reminder(lambda: calls.append(1), {}, _now(), {}, None) == "no_relay"
    assert calls == []
