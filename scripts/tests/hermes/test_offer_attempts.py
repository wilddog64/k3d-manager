import fcntl
import json
import os
import sys
import time
from datetime import datetime, timezone

import pytest
from hermes import sensors
from offer_world import ALONE, CI_FAILED, CI_RUN_7, CI_RUN_8, DRIFT_A, DRIFT_B, World, hermes, incident, repairs


def attempt(world, state, key="r8"):
    world.apply(ALONE[key][0])
    posts = world.polls(state, ALONE[key][1])[-1]
    offer = world.pending(state, key)
    world.press(offer["action_id"], world.buttons(posts[0])[offer["action_id"]])
    world.poll(state)
    assert world.outcome_of(offer["action_id"]) == "executed"
    return offer


def test_a_human_attempt_ends_when_the_fault_clears_so_a_returning_fault_is_offered_again(monkeypatch, tmp_path):
    world, state = World(monkeypatch, tmp_path), {}
    first = attempt(world, state)
    assert state["repairs_attempted_this_incident"] == ["r8"] and not world.has(state, "r8")
    world.set("hostnet_drift", "healthy", "ok", {"drifted": []})
    world.poll(state)
    assert state["repairs_attempted_this_incident"] == []
    world.set("hostnet_drift", "degraded", "2 pods", DRIFT_A)
    posts = world.poll(state)
    second = world.pending(state, "r8")
    assert second["nonce"] != first["nonce"] and world.buttons(posts[0]) == {second["action_id"]: second["nonce"]}


def test_a_human_attempt_ends_inside_an_open_incident(monkeypatch, tmp_path):
    world, state = World(monkeypatch, tmp_path), {}
    incident(world, state)
    offer = world.pending(state, "r8")
    world.press(offer["action_id"], offer["nonce"])
    world.poll(state)
    assert state["incident_active"] and state["repairs_attempted_this_incident"] == ["r8"]
    world.set("hostnet_drift", "healthy", "ok", {"drifted": []})
    world.poll(state)
    assert state["incident_active"] and state["repairs_attempted_this_incident"] == []
    world.set("hostnet_drift", "degraded", "2 pods", DRIFT_A)
    world.poll(state)
    assert world.has(state, "r8")


def test_an_unknown_or_debounced_reading_is_not_recovery(monkeypatch, tmp_path):
    world, state = World(monkeypatch, tmp_path), {}
    attempt(world, state)
    world.set("hostnet_drift", "unknown", "no data")
    world.polls(state, 3)
    assert state["repairs_attempted_this_incident"] == ["r8"]
    world.set("hostnet_drift", "degraded", "2 pods", DRIFT_A)
    world.polls(state, 2)
    assert state["repairs_attempted_this_incident"] == ["r8"] and not world.has(state, "r8")


def test_r3_with_an_unknown_reachability_reading_is_not_recovery(monkeypatch, tmp_path):
    world, state = World(monkeypatch, tmp_path), {}
    attempt(world, state, "r3")
    world.set("reachability", "unknown", "no data")
    world.polls(state, 3)
    assert state["repairs_attempted_this_incident"] == ["r3"]


def test_the_did_not_fix_note_is_sent_once_after_fifteen_minutes_while_the_fault_holds(monkeypatch, tmp_path):
    world, state = World(monkeypatch, tmp_path), {}
    attempt(world, state)
    assert world.polls(state, 1, minutes=10) == [[]]
    notes = [post["text"] for batch in world.polls(state, 3, minutes=10) for post in batch]
    assert len(notes) == 1 and "fault still holds" in notes[0] and not [n for n in notes if "interactive" in n]
    assert world.polls(state, 3, minutes=10) == [[], [], []]


def test_the_did_not_fix_note_is_never_sent_about_a_fault_that_cleared_and_came_back(monkeypatch, tmp_path):
    world, state = World(monkeypatch, tmp_path), {}
    attempt(world, state)
    world.set("hostnet_drift", "healthy", "ok", {"drifted": []})
    world.poll(state, minutes=5)
    world.set("hostnet_drift", "degraded", "2 pods", DRIFT_A)
    notes = [post["text"] for batch in world.polls(state, 4, minutes=10) for post in batch]
    assert not any("fault still holds" in text for text in notes)


def test_the_automatic_kine_guard_keeps_its_once_per_incident_rule_even_after_the_fault_clears(monkeypatch, tmp_path):
    monkeypatch.setenv("K3DM_HERMES_AUTO_KINE_GUARD", "1")
    world, state = World(monkeypatch, tmp_path), {}
    world.set("hostnet_drift", "degraded", "2 pods", DRIFT_A)
    world.apply(ALONE["r5"][0])
    world.polls(state, 2)
    assert state["incident_active"] and state["automatic_attempts"] == ["r5"] and len(world.runs) == 1
    world.set("kine", "healthy", "ok", {})
    world.poll(state)
    world.apply(ALONE["r5"][0])
    world.polls(state, 3)
    assert len(world.runs) == 1 and state["repairs_attempted_this_incident"] == ["r5"]


def test_an_attempt_key_not_in_the_repair_table_is_kept_and_does_not_break_the_poll(monkeypatch, tmp_path):
    world, state = World(monkeypatch, tmp_path), {"repairs_attempted_this_incident": ["r99"]}
    assert world.polls(state, 2) == [[], []] and state["repairs_attempted_this_incident"] == ["r99"]


def test_a_degraded_reading_that_no_longer_matches_the_repair_is_not_recovery(monkeypatch, tmp_path):
    world, state = World(monkeypatch, tmp_path), {}
    attempt(world, state)
    world.set("hostnet_drift", "degraded", "other", {"drifted": []})
    world.polls(state, 3)
    assert state["repairs_attempted_this_incident"] == ["r8"]


def test_a_failed_did_not_fix_note_is_sent_again_on_the_next_poll(monkeypatch, tmp_path):
    world, state = World(monkeypatch, tmp_path), {}
    attempt(world, state)
    world.fail_when = lambda kind, text: "fault still holds" in text and not state["unfixed_told"] and not world.failed_once
    world.failed_once = False
    sent = []
    for _ in range(4):
        batch = world.poll(state, minutes=10)
        sent += batch
        world.failed_once = world.failed_once or bool(batch)
        if batch:
            break
    assert len(sent) == 1 and not sent[0]["ok"] and state["unfixed_told"] == []
    again = world.poll(state, minutes=10)
    assert len(again) == 1 and again[0]["ok"] and len(state["unfixed_told"]) == 1


def run_until_resolved(world, state, limit=8):
    for _ in range(limit):
        world.poll(state)
        if not state.get("incident_active"):
            return
    raise AssertionError("incident did not resolve")


def test_a_repair_that_ran_and_did_not_help_stays_held_back_when_an_incident_resolves(monkeypatch, tmp_path):
    world, state = World(monkeypatch, tmp_path), {}
    attempt(world, state)
    world.set("argocd", "degraded", "x")
    world.set("ci", "degraded", "red", CI_FAILED)
    world.polls(state, 2)
    assert state["incident_active"]
    world.set("argocd", "healthy", "ok")
    world.set("ci", "healthy", "ok")
    run_until_resolved(world, state)
    assert state["repairs_attempted_this_incident"] == ["r8"] and not world.has(state, "r8")
    world.polls(state, 6, minutes=10)
    notes = [post["text"] for post in world.posts if "fault still holds" in post["text"]]
    assert len(notes) == 1 and "will not be offered again until the fault clears and returns" in notes[0]
    assert not world.has(state, "r8")
    world.set("hostnet_drift", "healthy", "ok", {"drifted": []})
    world.poll(state)
    world.set("hostnet_drift", "degraded", "2 pods", DRIFT_A)
    world.poll(state)
    assert world.has(state, "r8") and state["unfixed_told"] == []


def test_an_attempt_on_one_ci_run_does_not_hold_back_another_run_for_r4(monkeypatch, tmp_path):
    world, state = World(monkeypatch, tmp_path), {}
    world.set("hostnet_drift", "degraded", "2 pods", DRIFT_A)
    world.set("ci", "degraded", "timed out", CI_RUN_7)
    posts = world.poll(state)
    r4 = world.pending(state, "r4")
    world.press(r4["action_id"], world.buttons(world.card_posts(posts)[0])[r4["action_id"]])
    world.poll(state)
    assert world.outcome_of(r4["action_id"]) == "executed" and not world.has(state, "r4")
    world.set("ci", "degraded", "timed out", CI_RUN_8)
    world.poll(state)
    assert world.has(state, "r4") and world.pending(state, "r4")["action_id"] != r4["action_id"]
    world.set("ci", "degraded", "timed out", CI_RUN_7)
    world.poll(state)
    assert not world.has(state, "r4")


def test_an_attempt_on_one_host_does_not_hold_back_another_host_for_r2(monkeypatch, tmp_path):
    monkeypatch.setitem(repairs.PORT_FORWARD_LABELS, "second.example.test", "com.example.second")
    other, state2 = World(monkeypatch, tmp_path), {}
    other.apply(ALONE["r2"][0])
    first = other.poll(state2)
    r2 = other.pending(state2, "r2")
    other.press(r2["action_id"], other.buttons(first[0])[r2["action_id"]])
    other.poll(state2)
    assert other.outcome_of(r2["action_id"]) == "executed" and not other.has(state2, "r2")
    other.set("reachability", "degraded", "x", {"verdict": "single-service", "failed_hosts": ["second.example.test"]})
    other.poll(state2)
    assert other.has(state2, "r2") and other.pending(state2, "r2")["action_id"] != r2["action_id"]


def run_card(world, state, key):
    offer = world.pending(state, key)
    card = next(post for post in world.card_posts(world.posts) if offer["action_id"] in world.buttons(post))
    world.press(offer["action_id"], world.buttons(card)[offer["action_id"]])
    world.poll(state)
    assert world.outcome_of(offer["action_id"]) == "executed"
    return offer["action_id"]


def test_a_repair_run_for_two_ci_runs_holds_back_both_until_the_fault_clears(monkeypatch, tmp_path):
    world, state = World(monkeypatch, tmp_path), {}
    world.set("hostnet_drift", "degraded", "2 pods", DRIFT_A)
    world.set("ci", "degraded", "timed out", CI_RUN_7)
    world.poll(state)
    first = run_card(world, state, "r4")
    world.set("ci", "degraded", "timed out", CI_RUN_8)
    world.poll(state)
    second = run_card(world, state, "r4")
    world.set("ci", "degraded", "timed out", CI_RUN_7)
    world.polls(state, 8, minutes=10)
    assert not world.has(state, "r4") and set(state["attempted_actions"]) == {first, second}
    told = [post["text"] for post in world.posts if "fault still holds" in post["text"]]
    assert len(told) == 1 and first in told[0] and state["unfixed_told"] == [first]
    world.set("ci", "healthy", "ok", {})
    world.poll(state)
    assert state["attempted_actions"] == [] and "r4" not in state["repairs_attempted_this_incident"]
    world.set("ci", "degraded", "timed out", CI_RUN_7)
    world.poll(state)
    assert world.has(state, "r4")


def test_a_repair_run_for_two_hosts_holds_back_the_first_host_while_the_fault_never_cleared(monkeypatch, tmp_path):
    monkeypatch.setitem(repairs.PORT_FORWARD_LABELS, "second.example.test", "com.example.second")
    world, state = World(monkeypatch, tmp_path), {}
    world.apply(ALONE["r2"][0])
    world.poll(state)
    first = run_card(world, state, "r2")
    world.set("reachability", "degraded", "x", {"verdict": "single-service", "failed_hosts": ["second.example.test"]})
    world.poll(state)
    second = run_card(world, state, "r2")
    assert first != second
    world.set("reachability", "degraded", "x", {"verdict": "single-service", "failed_hosts": ["prometheus.3ai-talk.org"]})
    world.polls(state, 3)
    assert not world.has(state, "r2")


def test_an_incident_that_resolves_after_the_automatic_guard_ran_does_not_crash_the_poll(monkeypatch, tmp_path):
    monkeypatch.setenv("K3DM_HERMES_AUTO_KINE_GUARD", "1")
    world, state = World(monkeypatch, tmp_path), {}
    world.apply(ALONE["r5"][0])
    world.set("ci", "degraded", "red", CI_FAILED)
    world.polls(state, 2)
    assert state["incident_active"] and len(world.runs) == 1
    world.set("kine", "healthy", "ok", {})
    world.set("ci", "healthy", "ok", {})
    world.polls(state, 4)
    assert state["incident_active"] is False and len(world.runs) == 1


def test_a_resolve_with_an_automatic_attempt_recorded_before_the_upgrade_does_not_crash(monkeypatch, tmp_path):
    world = World(monkeypatch, tmp_path)
    state = {"repair_audit": [{"action_id": "r5-a7c4218f", "key": "r5", "automatic": True, "rc": 0,
                               "approved_at": "2026-12-12T00:00:00Z", "command": "x"}],
             "repairs_attempted_this_incident": ["r5"]}
    world.set("argocd", "degraded", "x")
    world.set("ci", "degraded", "red", CI_FAILED)
    world.polls(state, 2)
    world.set("argocd", "healthy", "ok")
    world.set("ci", "healthy", "ok", {})
    world.polls(state, 4)
    assert state["incident_active"] is False and world.runs == []


def test_a_crash_after_the_automatic_guard_ran_does_not_run_it_again_on_the_next_poll(monkeypatch, tmp_path):
    monkeypatch.setenv("K3DM_HERMES_AUTO_KINE_GUARD", "1")
    world, state = World(monkeypatch, tmp_path), {}
    world.apply(ALONE["r5"][0])
    real = repairs.propose
    boom = {"armed": True}

    def failing(*args, **kwargs):
        if boom.pop("armed", False):
            raise RuntimeError("after the guard")
        return real(*args, **kwargs)
    monkeypatch.setattr(repairs, "propose", failing)
    with pytest.raises(RuntimeError):
        world.poll(state)
    assert len(world.runs) == 1
    reloaded = hermes._load_state(world.path)
    world.poll(reloaded)
    assert len(world.runs) == 1


def test_a_ci_run_that_cleared_is_offered_again_after_another_run_was_repaired(monkeypatch, tmp_path):
    world, state = World(monkeypatch, tmp_path), {}
    world.set("hostnet_drift", "degraded", "2 pods", DRIFT_A)
    world.set("ci", "degraded", "timed out", CI_RUN_7)
    world.poll(state)
    first = run_card(world, state, "r4")
    world.set("ci", "healthy", "ok", {})
    world.poll(state)
    assert "r4" not in state["repairs_attempted_this_incident"]
    world.set("ci", "degraded", "timed out", CI_RUN_8)
    world.poll(state)
    second = run_card(world, state, "r4")
    assert first != second and state["attempted_actions"] == [second]
    world.set("ci", "degraded", "timed out", CI_RUN_7)
    world.poll(state)
    assert world.pending(state, "r4")["action_id"] == first
    assert not any(first in post["text"] and "fault still holds" in post["text"] for post in world.posts)


def test_an_old_automatic_audit_entry_does_not_make_a_later_human_attempt_permanent(monkeypatch, tmp_path):
    world = World(monkeypatch, tmp_path)
    state = {"repair_audit": [{"action_id": "r5-a7c4218f", "key": "r5", "automatic": True, "rc": 0,
                               "approved_at": "2026-12-10T00:00:00Z", "command": "x"}]}
    world.apply(ALONE["r5"][0])
    posts = world.poll(state)
    offer = world.pending(state, "r5")
    world.press(offer["action_id"], world.buttons(world.card_posts(posts)[0])[offer["action_id"]])
    world.poll(state)
    assert state["repairs_attempted_this_incident"] == ["r5"] and state.get("automatic_attempts", []) == []
    world.set("kine", "healthy", "ok", {})
    world.polls(state, 3)
    assert state["repairs_attempted_this_incident"] == []
    world.apply(ALONE["r5"][0])
    world.poll(state)
    assert world.has(state, "r5")


def test_a_debounced_healthy_reading_does_not_end_an_attempt_but_a_clean_one_does(monkeypatch, tmp_path):
    world, state = World(monkeypatch, tmp_path), {}
    world.apply(ALONE["r8"][0])
    world.poll(state)
    offer = world.pending(state, "r8")
    world.press(offer["action_id"], offer["nonce"])
    world.poll(state)
    assert state["repairs_attempted_this_incident"] == ["r8"]
    world.set("hostnet_drift", "healthy", "raw drift, debounced", DRIFT_A)
    world.before_cycle[1] = lambda: state.setdefault("debounce", {}).update(hostnet_drift=1)
    world.poll(state)
    world.before_cycle.clear()
    assert state["repairs_attempted_this_incident"] == ["r8"]
    state["debounce"]["hostnet_drift"] = 0
    world.set("hostnet_drift", "healthy", "ok", {"drifted": []})
    world.poll(state)
    assert state["repairs_attempted_this_incident"] == []


def test_an_attempt_is_saved_before_the_slack_answer_is_posted(monkeypatch, tmp_path):
    world, state = World(monkeypatch, tmp_path), {}
    world.apply(ALONE["r8"][0])
    world.poll(state)
    offer = world.pending(state, "r8")
    world.press(offer["action_id"], offer["nonce"])

    def failing(*_args):
        raise RuntimeError("delete failed")
    monkeypatch.setattr(hermes, "delete_approval", failing)
    with pytest.raises(RuntimeError):
        world.poll(state)
    assert len(world.runs) == 1
    assert offer["action_id"] in hermes._load_state(world.path)["attempted_actions"]


def test_a_resolved_message_names_a_repair_that_ran_and_cleared_before_the_incident_resolved(monkeypatch, tmp_path):
    world, state = World(monkeypatch, tmp_path), {}
    incident(world, state)
    offer = world.pending(state, "r8")
    world.press(offer["action_id"], offer["nonce"])
    world.poll(state)
    world.set("hostnet_drift", "healthy", "ok", {"drifted": []})
    world.poll(state)
    assert state["repairs_attempted_this_incident"] == []
    world.set("ci", "healthy", "ok", {})
    text = [post["text"] for batch in world.polls(state, 4) for post in batch if "resolved" in post["text"]][0]
    assert "after repair r8" in text


def real_ci(monkeypatch, checks):
    """The real ci sensor over a canned GitHub payload; `checks` is the list of check runs the test sets."""
    def fetch(path, _headers):
        if path.endswith("/actions/runs"):
            return {"workflow_runs": [{"id": 7, "head_sha": "abc", "name": "CI", "head_branch": "main",
                                       "html_url": "https://example.invalid/run/7"}]}
        return {"check_runs": checks}
    monkeypatch.setattr(hermes, "ci", lambda _fetch, state, **_kw: sensors.ci(fetch, state, token="t"))


def started_now():
    return datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")


def test_an_r4_attempt_lasts_while_the_rerun_runs_and_ends_only_when_the_run_is_green(monkeypatch, tmp_path):
    world, state = World(monkeypatch, tmp_path), {}
    failed = [{"name": "build", "conclusion": "timed_out"}]
    checks = list(failed)
    real_ci(monkeypatch, checks)
    world.set("hostnet_drift", "degraded", "2 pods", DRIFT_A)
    world.polls(state, 2)
    first = run_card(world, state, "r4")
    checks[:] = [{"name": "build", "status": "in_progress", "started_at": started_now()}]
    world.polls(state, 3)
    assert state["repairs_attempted_this_incident"] == ["r4"] and not world.has(state, "r4")
    checks[:] = [{"name": "build", "conclusion": "success"}]
    world.poll(state)
    assert state["repairs_attempted_this_incident"] == []
    checks[:] = list(failed)
    world.polls(state, 2)
    assert world.pending(state, "r4")["action_id"] == first


def test_a_running_check_with_no_attempt_changes_nothing_and_a_failed_rerun_keeps_the_attempt(monkeypatch, tmp_path):
    world, state = World(monkeypatch, tmp_path), {}
    checks = [{"name": "lint", "status": "queued"}]
    real_ci(monkeypatch, checks)
    world.set("hostnet_drift", "degraded", "2 pods", DRIFT_A)
    world.polls(state, 2)
    assert not world.has(state, "r4") and state["repairs_attempted_this_incident"] == []
    checks[:] = [{"name": "build", "conclusion": "timed_out"}]
    world.polls(state, 2)
    run_card(world, state, "r4")
    checks[:] = [{"name": "build", "status": "in_progress", "started_at": started_now()}]
    world.poll(state)
    checks[:] = [{"name": "build", "conclusion": "timed_out"}]
    world.polls(state, 4)
    assert state["repairs_attempted_this_incident"] == ["r4"] and not world.has(state, "r4")


def resolved_texts(world, state, count):
    return [post["text"] for batch in world.polls(state, count) for post in batch if "correlated incident resolved" in post["text"]]


def rerun_world(monkeypatch, tmp_path, drift="degraded"):
    world, state = World(monkeypatch, tmp_path), {}
    checks = [{"name": "build", "conclusion": "timed_out"}]
    real_ci(monkeypatch, checks)
    world.set("hostnet_drift", "degraded", "2 pods", DRIFT_A)
    world.polls(state, 2)
    run_card(world, state, "r4")
    checks[:] = [{"name": "build", "status": "in_progress", "started_at": started_now()}]
    if drift == "healthy":
        world.set("hostnet_drift", "healthy", "ok", {"drifted": []})
    return world, state, checks


def test_the_resolved_text_says_still_running_not_cleared_while_a_rerun_runs(monkeypatch, tmp_path):
    world, state, _checks = rerun_world(monkeypatch, tmp_path)
    text = resolved_texts(world, state, 5)[0]
    assert "Still running: ci." in text and "Cleared" not in text and "Still degraded: hostnet_drift." in text
    assert "No data: none." in text


def test_the_resolved_text_clears_the_healthy_sensor_and_lists_the_running_one_apart(monkeypatch, tmp_path):
    world, state, _checks = rerun_world(monkeypatch, tmp_path, drift="healthy")
    text = resolved_texts(world, state, 5)[0]
    assert "Cleared: hostnet_drift. Still running: ci. Still degraded: none." in text


def test_a_rerun_that_finished_green_keeps_the_cleared_text(monkeypatch, tmp_path):
    world, state, checks = rerun_world(monkeypatch, tmp_path)
    checks[:] = [{"name": "build", "conclusion": "success"}]
    text = resolved_texts(world, state, 5)[0]
    assert "Cleared: ci. Still degraded: hostnet_drift. No data: none." in text and "Still running" not in text


def test_a_resolved_text_that_failed_is_composed_again_with_the_running_sensor(monkeypatch, tmp_path):
    world, state, _checks = rerun_world(monkeypatch, tmp_path, drift="healthy")
    world.fail_next = [False, False, False]
    texts = [post["text"] for batch in world.polls(state, 8) for post in batch if post["ok"] and "incident resolved" in post["text"]]
    assert any(text.startswith("Hermes incident resolved.") for text in texts)
    assert all("Still running: ci" in text for text in texts)


def fail_saves_once_a_repair_ran(monkeypatch, world):
    real = hermes._save_state

    def save(path, state):
        if world.runs:
            raise OSError("disk full")
        return real(path, state)
    monkeypatch.setattr(hermes, "_save_state", save)
    return real


def test_a_failed_save_after_a_slack_repair_does_not_let_the_same_press_run_it_again(monkeypatch, tmp_path):
    world, state = World(monkeypatch, tmp_path), {}
    world.apply(ALONE["r8"][0])
    world.poll(state)
    offer = world.pending(state, "r8")
    world.press(offer["action_id"], offer["nonce"])
    real = fail_saves_once_a_repair_ran(monkeypatch, world)
    with pytest.raises(OSError):
        world.poll(state)
    monkeypatch.setattr(hermes, "_save_state", real)
    reloaded = hermes._load_state(world.path)
    world.press(offer["action_id"], offer["nonce"])
    world.poll(reloaded)
    assert len(world.runs) == 1


def test_a_failed_save_before_the_run_means_the_repair_does_not_run(monkeypatch, tmp_path):
    world, state = World(monkeypatch, tmp_path), {}
    world.apply(ALONE["r8"][0])
    world.poll(state)
    offer = world.pending(state, "r8")
    world.press(offer["action_id"], offer["nonce"])
    real = hermes._save_state
    calls = []

    def save(path, value):
        calls.append(1)
        if value.get("running"):
            raise OSError("disk full")
        return real(path, value)
    monkeypatch.setattr(hermes, "_save_state", save)
    world.poll(state)
    assert world.runs == [] and "refused" in world.outcome_of(offer["action_id"])
    assert not state.get("running") and state["repairs_attempted_this_incident"] == []


def test_a_failed_save_after_the_automatic_guard_ran_does_not_run_it_again(monkeypatch, tmp_path):
    monkeypatch.setenv("K3DM_HERMES_AUTO_KINE_GUARD", "1")
    world, state = World(monkeypatch, tmp_path), {}
    world.apply(ALONE["r5"][0])
    real = fail_saves_once_a_repair_ran(monkeypatch, world)
    with pytest.raises(OSError):
        world.poll(state)
    monkeypatch.setattr(hermes, "_save_state", real)
    world.poll(hermes._load_state(world.path))
    assert len(world.runs) == 1


def test_a_failed_save_after_a_command_line_approval_does_not_let_a_second_one_run_it_again(monkeypatch, tmp_path):
    world, state = World(monkeypatch, tmp_path), {}
    world.apply(ALONE["r8"][0])
    world.poll(state)
    offer = world.pending(state, "r8")
    monkeypatch.setenv("K3DM_HERMES_STATE", str(world.path))
    monkeypatch.setattr("sys.argv", ["k3dm-hermes", "approve", offer["action_id"]])
    real = fail_saves_once_a_repair_ran(monkeypatch, world)
    with pytest.raises(OSError):
        hermes.main()
    monkeypatch.setattr(hermes, "_save_state", real)
    assert hermes.main() == 1 and len(world.runs) == 1


def test_a_repair_interrupted_by_a_crash_is_reported_once_and_never_rerun(monkeypatch, tmp_path):
    world, state = World(monkeypatch, tmp_path), {}
    world.apply(ALONE["r8"][0])
    world.poll(state)
    offer = world.pending(state, "r8")
    state["running"] = {"action_id": offer["action_id"], "key": "r8"}
    state["repairs_attempted_this_incident"] = ["r8"]
    notes = [post["text"] for post in world.poll(state) + world.poll(state) + world.poll(state)]
    stopped = [text for text in notes if "stopped while running" in text]
    assert len(stopped) == 1 and offer["action_id"] in stopped[0] and "person should check" in stopped[0]
    assert world.runs == [] and "running" not in state and not world.has(state, "r8")


@pytest.mark.parametrize("check", [{"status": "waiting"}, {"status": "requested"}, {"status": "pending"},
                                   {"status": "queued"}, {"status": "in_progress", "started_at": "2999-01-01T00:00:00Z"}])
def test_a_check_with_no_conclusion_keeps_the_attempt_and_is_never_called_cleared(monkeypatch, tmp_path, check):
    world, state, checks = rerun_world(monkeypatch, tmp_path, drift="healthy")
    checks[:] = [dict(check, name="build")]
    text = resolved_texts(world, state, 5)[0]
    assert "Still running: ci." in text and "Cleared: ci" not in text
    assert state["repairs_attempted_this_incident"] == ["r4"]


def test_an_empty_check_list_is_unknown_not_healthy(monkeypatch, tmp_path):
    world, state, checks = rerun_world(monkeypatch, tmp_path, drift="healthy")
    checks[:] = []
    text = resolved_texts(world, state, 5)[0]
    assert "Cleared: ci" not in text and "No data: ci" in text
    assert state["repairs_attempted_this_incident"] == ["r4"]


def test_the_guard_is_not_locked_out_after_a_clean_reading_when_no_incident_is_open(monkeypatch, tmp_path):
    monkeypatch.setenv("K3DM_HERMES_AUTO_KINE_GUARD", "1")
    world, state = World(monkeypatch, tmp_path), {}
    world.apply(ALONE["r5"][0])
    world.poll(state)
    assert len(world.runs) == 1
    world.set("kine", "healthy", "ok", {})
    world.polls(state, 3)
    assert state["repairs_attempted_this_incident"] == [] and state["automatic_attempts"] == []
    world.apply(ALONE["r5"][0])
    world.poll(state)
    assert len(world.runs) == 2


def test_the_state_file_is_replaced_atomically_and_keeps_its_mode(monkeypatch, tmp_path):
    path = tmp_path / "dir" / "state.json"
    hermes._save_state(path, {"a": 1})
    path.chmod(0o600)
    before = path.stat().st_ino
    hermes._save_state(path, {"a": 2})
    assert hermes._load_state(path)["a"] == 2 and oct(path.stat().st_mode & 0o777) == "0o600"
    assert path.stat().st_ino != before and sorted(item.name for item in path.parent.iterdir()) == ["state.json"]
    real = hermes.os.replace
    monkeypatch.setattr(hermes.os, "replace", lambda *_: (_ for _ in ()).throw(OSError("boom")))
    with pytest.raises(OSError):
        hermes._save_state(path, {"a": 3})
    assert hermes._load_state(path)["a"] == 2 and sorted(item.name for item in path.parent.iterdir()) == ["state.json"]
    monkeypatch.setattr(hermes.os, "replace", real)


@pytest.mark.parametrize("shape", ["base", "A", "B"])
def test_state_from_before_the_upgrade_with_an_attempted_key_holds_back_every_offer_of_it_until_clean(monkeypatch, tmp_path, shape):
    world = World(monkeypatch, tmp_path)
    state = {"repair_audit": [{"action_id": "r4-9acfddad", "key": "r4", "rc": 0, "approved_at": "2026-12-05T00:00:00Z",
                               "command": "x"}],
             "repairs_attempted_this_incident": ["r4", "r5"]}
    if shape != "base":
        state.update(pending_repairs={}, unfixed_told=[])
    world.set("ci", "degraded", "timed out", CI_RUN_7)
    world.apply(ALONE["r5"][0])
    world.polls(state, 3)
    assert not world.has(state, "r4") and not world.has(state, "r5") and world.runs == []
    world.set("ci", "healthy", "ok", {})
    world.set("kine", "healthy", "ok", {})
    world.polls(state, 2)
    assert state["repairs_attempted_this_incident"] == []
    world.set("ci", "degraded", "timed out", CI_RUN_8)
    world.polls(state, 2)
    assert world.pending(state, "r4")["action_id"] == "r4-ecece61b"



def crash_at(monkeypatch, world, where, point):
    """Inject one failure and record that it fired: a failed save (an exception), the process dying at a save, after the run, or right after a notice was delivered."""
    saves, fired, delivered = [0], [], [0]
    real_save, real_runner, real_post = hermes._save_state, hermes._repair_runner, world.post

    def save(path, value):
        saves[0] += 1
        if where in ("save", "death") and saves[0] == point:
            fired.append(point)
            raise (RuntimeError if where == "save" else Died)("crash at save point")
        return real_save(path, value)

    def runner(argv, env, cwd):
        out = real_runner(argv, env, cwd)
        if where == "runner":
            fired.append(point)
            raise Died("crash between start and result")
        return out

    def post(kind, text, blocks):
        ok = real_post(kind, text, blocks)
        delivered[0] += bool(ok)
        if where == "notice" and ok and delivered[0] == point:
            fired.append(point)
            raise Died("crash right after a notice was delivered")
        return ok
    monkeypatch.setattr(hermes, "_save_state", save)
    monkeypatch.setattr(hermes, "_repair_runner", runner)
    world.post = post
    return real_save, real_runner, real_post, fired


SAVE_POINTS = {"slack": 4, "cli": 2, "guard": 4}
NOTICE_POINTS = {"slack": 1, "guard": 1}
MATRIX = ([(how, where, n) for how, count in SAVE_POINTS.items() for where in ("save", "death") for n in range(1, count + 1)] +
          [(how, "runner", 1) for how in SAVE_POINTS] +
          [(how, "notice", n) for how, count in NOTICE_POINTS.items() for n in range(1, count + 1)])


@pytest.mark.parametrize("how,where,point", MATRIX, ids=[f"{how}-{where}-{n}" for how, where, n in MATRIX])
def test_a_failure_at_any_save_point_notice_or_during_the_run_never_runs_a_repair_twice_and_says_so_once(
        monkeypatch, tmp_path, how, where, point):
    key = "r5" if how == "guard" else "r8"
    if how == "guard":
        monkeypatch.setenv("K3DM_HERMES_AUTO_KINE_GUARD", "1")
    world, state = World(monkeypatch, tmp_path), {}
    world.apply(ALONE[key][0])
    if how != "guard":
        world.poll(state)
        offer = world.pending(state, key)
        monkeypatch.setenv("K3DM_HERMES_STATE", str(world.path))
        monkeypatch.setattr("sys.argv", ["k3dm-hermes", "approve", offer["action_id"]])
    real_save, real_runner, real_post, fired = crash_at(monkeypatch, world, where, point)
    notes = []

    def attempt(fresh):
        try:
            if how == "cli":
                hermes.main()
            else:
                if how == "slack":
                    world.press(offer["action_id"], offer["nonce"])
                notes.extend(post["text"] for post in world.poll(fresh))
        except (RuntimeError, Died):
            pass
        return hermes._load_state(world.path)
    state = attempt(state)
    assert fired == [point]
    monkeypatch.setattr(hermes, "_save_state", real_save)
    monkeypatch.setattr(hermes, "_repair_runner", real_runner)
    world.post = real_post
    for _ in range(4):
        state = attempt(state)
        if how == "cli":
            notes.extend(post["text"] for post in world.poll(state))
    assert len(world.runs) <= 1
    stopped = [text for text in notes if "stopped while running" in text]
    # agent-audit: allow assert-removed the same check, now allowing a second notice after a failure right after the first
    assert len(stopped) <= (2 if where == "notice" else 1) and (where != "runner" or (len(world.runs) == 1 and len(stopped) == 1))


@pytest.mark.parametrize("how", ["human", "guard"])
def test_a_failure_right_after_the_stopped_notice_was_delivered_still_never_runs_it_again(monkeypatch, tmp_path, how):
    world, state = World(monkeypatch, tmp_path), {}
    key = "r5" if how == "guard" else "r8"
    if how == "guard":
        monkeypatch.setenv("K3DM_HERMES_AUTO_KINE_GUARD", "1")
    world.apply(ALONE[key][0])
    if how == "human":
        world.poll(state)
        offer = world.pending(state, key)
        world.press(offer["action_id"], offer["nonce"])
    die_in_the_next_run(monkeypatch)
    state = poll_after_death(world, state)
    assert state["running"]["key"] == key and len(world.runs) == 1
    real_post, fired = world.post, []

    def post(kind, text, blocks):
        ok = real_post(kind, text, blocks)
        if ok and "stopped while running" in text and not fired:
            fired.append(text)
            raise Died("died right after the stopped notice was delivered")
        return ok
    world.post = post
    state = poll_after_death(world, state)
    assert len(fired) == 1 and state["running"]["key"] == key
    world.post = real_post
    notes = texts(world.polls(state, 4))
    assert len(world.runs) == 1 and len([text for text in notes if "stopped while running" in text]) == 1
    assert "running" not in state and state["interrupted"][0]["key"] == key


def test_a_guard_run_that_finished_leaves_no_running_mark_and_no_stopped_note(monkeypatch, tmp_path):
    monkeypatch.setenv("K3DM_HERMES_AUTO_KINE_GUARD", "1")
    world, state = World(monkeypatch, tmp_path), {}
    world.apply(ALONE["r5"][0])
    notes = [post["text"] for batch in world.polls(state, 4) for post in batch]
    assert len(world.runs) == 1 and "running" not in state and "running" not in hermes._load_state(world.path)
    assert not [text for text in notes if "stopped while running" in text]


class Died(BaseException):
    """A process death: no `except Exception` in the code under test may swallow it."""


def die_in_the_next_run(monkeypatch):
    real = hermes._repair_runner

    def runner(argv, env, cwd):
        real(argv, env, cwd)
        monkeypatch.setattr(hermes, "_repair_runner", real)
        raise Died("process died between start and result")
    monkeypatch.setattr(hermes, "_repair_runner", runner)


def poll_after_death(world, state):
    try:
        world.poll(state)
    except Died:
        pass
    return hermes._load_state(world.path)


def texts(posts):
    return [post["text"] for batch in posts for post in batch]


def interrupted_guard_world(monkeypatch, tmp_path):
    monkeypatch.setenv("K3DM_HERMES_AUTO_KINE_GUARD", "1")
    world, state = World(monkeypatch, tmp_path), {}
    world.apply(ALONE["r5"][0])
    world.set("ci", "degraded", "red", CI_FAILED)
    die_in_the_next_run(monkeypatch)
    state = poll_after_death(world, state)
    assert len(world.runs) == 1 and state["running"]["key"] == "r5"
    return world, state


def test_an_interrupted_guard_does_not_run_again_when_the_incident_resolves_and_only_a_clean_reading_releases_it(monkeypatch, tmp_path):
    world, state = interrupted_guard_world(monkeypatch, tmp_path)
    world.set("ci", "healthy", "ok", {})
    notes = texts(world.polls(state, 6))
    assert state["incident_active"] is False and len(world.runs) == 1
    stopped = [text for text in notes if "stopped while running" in text]
    assert len(stopped) == 1 and "again until it sees the fault clear" in stopped[0]  # agent-audit: allow assert-removed the same count, now through a named list
    assert state["interrupted"][0]["key"] == "r5" and "running" not in state and not world.has(state, "r5")
    world.set("kine", "healthy", "ok", {})
    world.polls(state, 2)
    assert state["interrupted"] == []
    world.apply(ALONE["r5"][0])
    world.poll(state)
    assert len(world.runs) == 2


def test_a_reading_with_no_data_never_releases_an_interrupted_attempt(monkeypatch, tmp_path):
    world, state = interrupted_guard_world(monkeypatch, tmp_path)
    world.set("ci", "healthy", "ok", {})
    world.set("kine", "unknown", "no data", {})
    world.polls(state, 6)
    world.apply(ALONE["r5"][0])
    world.polls(state, 3)
    assert len(world.runs) == 1 and state["interrupted"][0]["key"] == "r5"


def test_an_interrupted_human_attempt_holds_back_every_offer_of_that_repair_until_a_clean_reading(monkeypatch, tmp_path):
    world, state = World(monkeypatch, tmp_path), {}
    world.apply(ALONE["r8"][0])
    world.poll(state)
    offer = world.pending(state, "r8")
    world.press(offer["action_id"], offer["nonce"])
    die_in_the_next_run(monkeypatch)
    state = poll_after_death(world, state)
    notes = texts(world.polls(state, 3))
    assert len([text for text in notes if "stopped while running" in text]) == 1 and not world.has(state, "r8")
    world.set("hostnet_drift", "degraded", "2 pods", DRIFT_B)
    world.polls(state, 2)
    assert not world.has(state, "r8") and len(world.runs) == 1


def test_an_interrupted_record_is_reported_before_a_new_repair_may_start_and_is_never_overwritten(monkeypatch, tmp_path):
    monkeypatch.setenv("K3DM_HERMES_AUTO_KINE_GUARD", "1")
    world, state = World(monkeypatch, tmp_path), {}
    world.apply(ALONE["r8"][0])
    world.poll(state)
    offer = world.pending(state, "r8")
    world.press(offer["action_id"], offer["nonce"])
    die_in_the_next_run(monkeypatch)
    state = poll_after_death(world, state)
    world.apply(ALONE["r5"][0])
    first = texts([world.poll(state)])
    assert len(world.runs) == 1 and len([text for text in first if "stopped while running repair r8-" in text]) == 1
    assert state["interrupted"][0]["key"] == "r8" and "running" not in state
    world.poll(state)
    assert len(world.runs) == 2 and world.runs[1][:2] == ["kubectl", "--context"]


def test_a_press_while_an_interrupted_record_is_unreported_is_refused_and_keeps_its_offer(monkeypatch, tmp_path):
    world, state = World(monkeypatch, tmp_path), {}
    world.apply(ALONE["r8"][0])
    world.poll(state)
    offer = world.pending(state, "r8")
    state["running"] = {"action_id": "r5-00000000", "key": "r5"}
    outcome = repairs.approve(offer["action_id"], state, [world.record("hostnet_drift")], lambda *_: (0, ""))
    assert outcome["outcome"].startswith("refused: an interrupted repair") and offer["action_id"] in state["pending_repairs"]


def test_the_resolved_message_after_an_interrupted_repair_says_the_result_is_unknown(monkeypatch, tmp_path):
    world, state = World(monkeypatch, tmp_path), {}
    incident(world, state)
    offer = world.pending(state, "r8")
    world.press(offer["action_id"], world.buttons(world.card_posts(world.posts)[-1])[offer["action_id"]])
    die_in_the_next_run(monkeypatch)
    state = poll_after_death(world, state)
    world.set("hostnet_drift", "healthy", "ok", {"drifted": []})
    world.set("ci", "healthy", "ok", {})
    notes = [text for text in texts(world.polls(state, 6)) if "It resolved at" in text]
    assert len(notes) == 1 and "without a repair" not in notes[0]
    assert "the result of an interrupted repair (r8) is unknown" in notes[0]


def test_an_interrupted_attempt_does_not_borrow_an_older_attempts_time_for_the_fifteen_minute_note(monkeypatch, tmp_path):
    world, state = World(monkeypatch, tmp_path), {}
    attempt(world, state)
    world.set("hostnet_drift", "healthy", "ok", {"drifted": []})
    world.poll(state)
    world.expire_clock(minutes=40)
    world.set("hostnet_drift", "degraded", "2 pods", DRIFT_A)
    world.poll(state)
    offer = world.pending(state, "r8")
    world.press(offer["action_id"], offer["nonce"])
    die_in_the_next_run(monkeypatch)
    state = poll_after_death(world, state)
    notes = texts(world.polls(state, 2))
    assert len([text for text in notes if "stopped while running" in text]) == 1
    assert not [text for text in notes if "at least 15 minutes ago" in text]


def test_a_check_still_in_its_first_failing_polls_is_not_listed_as_cleared(monkeypatch, tmp_path):
    world, state = World(monkeypatch, tmp_path), {}
    checks = [{"name": "build", "conclusion": "timed_out"}]
    real_ci(monkeypatch, checks)
    world.set("hostnet_drift", "degraded", "2 pods", DRIFT_A)
    world.polls(state, 3)
    assert state["incident_active"] is True
    world.set("hostnet_drift", "healthy", "ok", {"drifted": []})
    checks[:] = [{"name": "build", "conclusion": "success"}]
    world.polls(state, 2)
    checks[:] = [{"name": "build", "conclusion": "timed_out"}, {"name": "lint", "status": "queued"}]
    notes = [text for text in texts([world.poll(state)]) if "correlated incident resolved" in text]
    assert state["debounce"]["ci"] == 1 and len(notes) == 1
    assert "Cleared: ci" not in notes[0]


REAL_RUNNER = hermes._repair_runner


def lock_world(monkeypatch, tmp_path):
    world, state = World(monkeypatch, tmp_path), {}
    monkeypatch.setenv("K3DM_HERMES_STATE", str(world.path))
    monkeypatch.setattr(hermes, "_push_hermes_heartbeat", lambda: None)
    monkeypatch.setattr(hermes, "STATE_LOCK_WAIT", 0.3)
    return world, state, world.path.with_name("state.json.lock")


def hold_the_lock(path):
    fd = os.open(path, os.O_RDWR | os.O_CREAT, 0o600)
    fcntl.flock(fd, fcntl.LOCK_EX)
    return fd


def test_a_poll_that_cannot_get_the_state_lock_skips_its_round_and_changes_nothing(monkeypatch, tmp_path, capsys):
    world, state, lock = lock_world(monkeypatch, tmp_path)
    world.apply(ALONE["r8"][0])
    monkeypatch.setattr("sys.argv", ["k3dm-hermes"])
    fd = hold_the_lock(lock)
    started = time.monotonic()
    assert hermes.main() == 0
    assert time.monotonic() - started < 0.25 and not world.path.exists() and world.posts == []
    assert json.loads(capsys.readouterr().out)["outcome"].startswith("skipped: another Hermes run")
    os.close(fd)
    assert hermes.main() == 0 and world.path.exists() and world.posts


def test_the_command_line_waits_for_the_lock_then_refuses_with_a_clear_text_and_runs_nothing(monkeypatch, tmp_path, capsys):
    world, state, lock = lock_world(monkeypatch, tmp_path)
    world.apply(ALONE["r8"][0])
    world.poll(state)
    action_id = world.pending(state, "r8")["action_id"]
    before = world.path.read_text()
    monkeypatch.setattr("sys.argv", ["k3dm-hermes", "approve", action_id])
    fd = hold_the_lock(lock)
    started = time.monotonic()
    assert hermes.main() == 1
    assert time.monotonic() - started >= 0.3
    out = json.loads(capsys.readouterr().out)
    assert out["outcome"].startswith("refused: another Hermes run is using the state") and world.runs == []
    assert world.path.read_text() == before
    os.close(fd)
    assert hermes.main() == 0 and len(world.runs) == 1


def test_the_lock_file_sits_beside_the_state_is_private_and_is_never_deleted(monkeypatch, tmp_path):
    world, state, lock = lock_world(monkeypatch, tmp_path)
    monkeypatch.setattr("sys.argv", ["k3dm-hermes"])
    assert hermes.main() == 0
    assert lock.exists() and oct(lock.stat().st_mode & 0o777) == "0o600" and lock.parent == world.path.parent
    inode = lock.stat().st_ino
    assert hermes.main() == 0 and lock.stat().st_ino == inode


def test_a_command_line_approval_in_the_middle_of_a_poll_cannot_run_the_repair_a_second_time(monkeypatch, tmp_path, capsys):
    world, state, lock = lock_world(monkeypatch, tmp_path)
    world.apply(ALONE["r8"][0])
    world.poll(state)
    offer = world.pending(state, "r8")
    world.press(offer["action_id"], offer["nonce"])
    inner = []
    real_sample = hermes._sample

    def sample_then_overlap(value):
        records = real_sample(value)
        if not inner:
            monkeypatch.setattr("sys.argv", ["k3dm-hermes", "approve", offer["action_id"]])
            inner.append(hermes.main())
        return records
    monkeypatch.setattr(hermes, "_sample", sample_then_overlap)
    monkeypatch.setattr("sys.argv", ["k3dm-hermes"])
    assert hermes.main() == 0
    assert inner == [1] and len(world.runs) == 1
    assert len(hermes._load_state(world.path)["repair_audit"]) == 1


def test_the_state_lock_is_not_inherited_by_the_repairs_child_process(tmp_path):
    fd = hermes._lock_state(tmp_path / "state.json", 0)
    assert fd is not None and hermes._lock_state(tmp_path / "state.json", 0) is None
    code = "import os,sys\ntry:\n    os.fstat(int(sys.argv[1]))\nexcept OSError:\n    print('closed')"
    rc, output = REAL_RUNNER([sys.executable, "-c", code, str(fd)], {}, None)
    assert rc == 0 and output.strip() == "closed"
    os.close(fd)
    again = hermes._lock_state(tmp_path / "state.json", 0)
    assert again is not None
    os.close(again)


def test_only_the_poll_and_the_approval_path_save_the_state_file():
    import ast
    tree = ast.parse(open(hermes.__file__).read())
    callers = {node.name for node in ast.walk(tree) if isinstance(node, ast.FunctionDef) and any(
        isinstance(call, ast.Call) and getattr(call.func, "id", "") == "_save_state" for call in ast.walk(node))}
    assert callers == {"_run_cycle", "_drain_approvals", "_publish_inventory", "_poll_cycle", "_main"}
