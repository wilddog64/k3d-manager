import json

import pytest
from offer_world import (ALONE, CI_FAILED, CI_RUN_7, CI_RUN_8, DRIFT_A, DRIFT_B, GIB, UNSEALED, World,
                         hermes, incident, repairs)

from hermes import approvals


def test_a_press_after_the_pods_changed_between_polls_is_dropped_and_runs_nothing(monkeypatch, tmp_path):
    world, state = World(monkeypatch, tmp_path), {}
    posts = incident(world, state)
    shown = world.card_posts(posts)[0]
    action_id = world.pending(state, "r8")["action_id"]
    nonce = world.buttons(shown)[action_id]
    world.set("hostnet_drift", "degraded", "2 pods", DRIFT_B)
    world.press(action_id, nonce)
    notes = world.poll(state)
    assert world.outcome_of(action_id) == "dropped: stale or unknown approval" and world.runs == []
    assert world.pending(state, "r8")["nonce"] != nonce
    assert any("no longer valid" in post["text"] for post in notes)
    world.press(action_id, world.pending(state, "r8")["nonce"])
    world.poll(state)
    assert world.outcome_of(action_id) == "executed" and world.runs == [["bin/k3dm-hostnet-drift", "--fix"]]


def test_a_fault_that_cleared_and_returned_does_not_revive_the_old_button(monkeypatch, tmp_path):
    world, state = World(monkeypatch, tmp_path), {}
    posts = incident(world, state)
    action_id = world.pending(state, "r8")["action_id"]
    nonce = world.buttons(world.card_posts(posts)[0])[action_id]
    world.set("hostnet_drift", "healthy", "ok", {"drifted": []})
    world.poll(state)
    assert not world.has(state, "r8")
    world.set("hostnet_drift", "degraded", "2 pods", DRIFT_A)
    world.poll(state)
    assert world.pending(state, "r8")["nonce"] != nonce
    world.press(action_id, nonce)
    world.poll(state)
    assert world.outcome_of(action_id).startswith("dropped") and world.runs == []


def test_ci_run_7_then_8_then_7_does_not_revive_the_run_7_button(monkeypatch, tmp_path):
    world, state = World(monkeypatch, tmp_path), {}
    world.set("hostnet_drift", "degraded", "2 pods", DRIFT_A)
    world.set("ci", "degraded", "timed out", CI_RUN_7)
    posts = world.poll(state)
    old = world.pending(state, "r4")
    nonce = world.buttons(world.card_posts(posts)[0])[old["action_id"]]
    world.set("ci", "degraded", "timed out", CI_RUN_8)
    world.poll(state)
    assert old["action_id"] not in state["pending_repairs"]
    world.set("ci", "degraded", "timed out", CI_RUN_7)
    world.poll(state)
    assert world.pending(state, "r4")["action_id"] == old["action_id"] and world.pending(state, "r4")["nonce"] != nonce
    world.press(old["action_id"], nonce)
    world.poll(state)
    assert world.outcome_of(old["action_id"]).startswith("dropped") and world.runs == []


def test_an_unchanged_offer_keeps_its_nonce_and_a_poll_gap_over_thirty_minutes_ends_it(monkeypatch, tmp_path):
    world, state = World(monkeypatch, tmp_path), {}
    world.apply(ALONE["r8"][0])
    world.poll(state)
    first = dict(world.pending(state, "r8"))
    world.polls(state, 3)
    later = world.pending(state, "r8")
    assert later["nonce"] == first["nonce"] and later["first_offered_at"] == first["first_offered_at"]
    assert later["expires_at"] > first["expires_at"]
    world.poll(state, minutes=40)
    assert world.pending(state, "r8")["nonce"] != first["nonce"]


def test_a_new_hermes_revision_a_moved_deploy_ref_and_twelve_hours_each_end_the_offer(monkeypatch, tmp_path):
    world, state = World(monkeypatch, tmp_path), {}
    world.apply(ALONE["r8"][0] + ALONE["r6"][0] + ALONE["r9"][0])
    world.poll(state)
    first = {key: world.pending(state, key)["nonce"] for key in ("r6", "r8", "r9")}
    world.stale_revision["refs/remotes/origin/deploy/hub"] = "deploy-b"
    world.poll(state)
    assert world.pending(state, "r9")["nonce"] != first["r9"]
    assert world.pending(state, "r8")["nonce"] == first["r8"] and world.pending(state, "r6")["nonce"] == first["r6"]
    second = world.pending(state, "r6")["nonce"]
    world.polls(state, 144)
    assert world.pending(state, "r6")["nonce"] != second
    assert world.pending(state, "r8")["nonce"] == first["r8"]
    third = {key: world.pending(state, key)["nonce"] for key in ("r6", "r8", "r9")}
    world.stale_revision["HEAD"] = "rev-b"
    world.poll(state)
    assert all(world.pending(state, key)["nonce"] != third[key] for key in third)


def test_the_cli_approve_checks_the_stored_offer_against_fresh_readings(monkeypatch, tmp_path, capsys):
    world, state = World(monkeypatch, tmp_path), {}
    world.apply(ALONE["r8"][0])
    world.poll(state)
    action_id = world.pending(state, "r8")["action_id"]
    monkeypatch.setenv("K3DM_HERMES_STATE", str(world.path))
    monkeypatch.setattr("sys.argv", ["k3dm-hermes", "approve", action_id])
    world.set("hostnet_drift", "degraded", "2 pods", DRIFT_B)
    assert hermes.main() == 1
    assert json.loads(capsys.readouterr().out)["outcome"] == "refused: sensor records changed since proposal"
    assert world.runs == []
    world.set("hostnet_drift", "degraded", "2 pods", DRIFT_A)
    world.poll(state)
    assert hermes.main() == 0 and world.runs == [["bin/k3dm-hostnet-drift", "--fix"]]
    capsys.readouterr()
    world.runs.clear()
    world.poll(state)
    world.expire_clock(minutes=31)
    assert hermes.main() == 1
    assert json.loads(capsys.readouterr().out)["outcome"] == "refused: proposal expired" and world.runs == []


def _fetch_through_the_real_parser(world):
    def fetch(url, token):
        items, world.queue = world.queue, []

        class Response:
            def __enter__(self):
                return self

            def __exit__(self, *_):
                return False

            def read(self):
                return json.dumps(items).encode()
        return approvals.fetch_approvals(url, token, opener=lambda *_a, **_k: Response())
    return fetch


def test_a_button_with_a_foreign_missing_or_old_nonce_is_dropped_before_anything_runs(monkeypatch, tmp_path):
    world, state = World(monkeypatch, tmp_path), {}
    world.set("hostnet_drift", "degraded", "2 pods", DRIFT_A)
    world.set("ci", "degraded", "timed out", CI_RUN_7)
    posts = world.poll(state)
    r4, r8 = world.pending(state, "r4"), world.pending(state, "r8")
    assert r4["nonce"] != r8["nonce"]
    monkeypatch.setattr(hermes, "fetch_approvals", _fetch_through_the_real_parser(world))  # agent-audit: allow assert-removed the real fetch drops a malformed nonce, so two answers not three
    world.press(r8["action_id"], r4["nonce"])
    world.press(r8["action_id"], "ffffffffffffffff")
    world.press(r8["action_id"], None)
    world.press(r8["action_id"], "NOT-A-NONCE")
    notes = world.poll(state)
    assert [item["outcome"] for item in world.outcomes].count("dropped: stale or unknown approval") == 2
    assert world.runs == [] and len([n for n in notes if "no longer valid" in n["text"]]) == 2
    carded = {}
    for card in world.card_posts(posts):
        carded.update(world.buttons(card))
    assert carded[r8["action_id"]] == r8["nonce"] and world.pending(state, "r8")["carded"] == r8["nonce"]
    assert all("use its card or bin/k3dm-hermes approve" in n["text"] for n in notes if "no longer valid" in n["text"])
    world.press(r8["action_id"], r8["nonce"])
    world.poll(state)
    assert world.outcome_of(r8["action_id"]) == "executed"


def test_the_stale_press_note_names_the_current_offer_even_before_a_card_was_delivered(monkeypatch, tmp_path):
    world, state = World(monkeypatch, tmp_path), {}
    world.set("ci", "degraded", "timed out", CI_RUN_7)
    world.poll(state)
    r4 = world.pending(state, "r4")
    assert world.card_posts() == [] and r4["carded"] == ""
    world.press(r4["action_id"], "ffffffffffffffff")
    notes = world.poll(state)
    assert [n["text"] for n in notes if "no longer valid" in n["text"]] == [
        f"Hermes repair {r4['action_id']}: that button is no longer valid; nothing was run. The current offer is "
        f"{r4['action_id']}: use its card or bin/k3dm-hermes approve {r4['action_id']}."]


def test_an_approval_resample_cannot_swallow_an_incident_opening(monkeypatch, tmp_path):
    world, state = World(monkeypatch, tmp_path), {}
    world.apply(ALONE["r8"][0])
    world.poll(state)
    offer = world.pending(state, "r8")
    world.press(offer["action_id"], offer["nonce"])
    world.before_cycle[2] = lambda: world.set("ci", "degraded", "red", CI_FAILED)
    world.poll(state)
    assert world.outcome_of(offer["action_id"]) == "executed"
    assert not state.get("incident_active")
    opened = world.poll(state)
    assert state["incident_active"] and any("incident" in post["text"].lower() for post in world.delivered(opened))


def test_an_approval_resample_cannot_swallow_an_incident_resolve(monkeypatch, tmp_path):
    world, state = World(monkeypatch, tmp_path), {}
    posts = incident(world, state)
    action_id = world.pending(state, "r8")["action_id"]
    world.set("ci", "healthy")
    world.poll(state)
    world.press(action_id, world.buttons(world.card_posts(posts)[0])[action_id])
    world.poll(state)
    assert state["incident_active"] is True
    world.set("hostnet_drift", "healthy", "ok", {"drifted": []})
    texts = [post["text"] for posts in world.polls(state, 3) for post in world.delivered(posts)]
    assert state["incident_active"] is False
    assert any("resolved" in text for text in texts)


def test_an_approval_resample_cannot_run_the_automatic_kine_guard(monkeypatch, tmp_path):
    monkeypatch.setenv("K3DM_HERMES_AUTO_KINE_GUARD", "1")
    world, state = World(monkeypatch, tmp_path), {}
    world.apply(ALONE["r8"][0])
    world.poll(state)
    offer = world.pending(state, "r8")
    world.press(offer["action_id"], offer["nonce"])
    world.before_cycle[2] = lambda: world.apply(ALONE["r5"][0])
    world.poll(state)
    assert world.runs == [["bin/k3dm-hostnet-drift", "--fix"]]
    world.poll(state)
    assert [argv[0] for argv in world.runs] == ["bin/k3dm-hostnet-drift", "kubectl"]


def test_the_automatic_kine_guard_runs_before_the_cards_so_no_dead_r5_button_is_posted(monkeypatch, tmp_path):
    monkeypatch.setenv("K3DM_HERMES_AUTO_KINE_GUARD", "1")
    world, state = World(monkeypatch, tmp_path), {}
    world.apply(ALONE["r5"][0])
    world.set("ci", "degraded", "red", CI_FAILED)
    posts = world.poll(state)
    assert [argv[0] for argv in world.runs] == ["kubectl"] and not world.has(state, "r5")
    assert all("r5" not in world.buttons(post) for post in world.card_posts(posts))
    assert not any("r5-" in post["text"] and "Approve with" in post["text"] for post in posts)
    assert any("Automatic Kine guard" in post["text"] for post in world.delivered(posts))


def test_r2_needs_a_healthy_data_layer_to_be_offered_and_to_run(monkeypatch, tmp_path):
    world, state = World(monkeypatch, tmp_path), {}
    world.apply(ALONE["r2"][0])
    world.set("data_layer", "unknown", "source unavailable")
    world.polls(state, 3)
    assert not world.has(state, "r2")
    world.set("data_layer", "healthy")
    world.poll(state)
    offer = world.pending(state, "r2")
    world.set("data_layer", "unknown", "source unavailable")
    world.press(offer["action_id"], offer["nonce"])
    world.poll(state)
    # agent-audit: allow assert-removed the press is now refused, not dropped (child B spec); still nothing runs
    assert world.outcome_of(offer["action_id"]).startswith("refused") and world.runs == []


# (name, key, readings, volatile change, identity change)
STABLE_CASES = [
    ("kine counters", "r5", ("kine", "degraded", dict(ALONE["r5"][0][0][2], state_db_bytes=9 * GIB + 4096, slow_sql_count=0,
                                                       last_compaction_ts=1.0)), True),
    ("reachability hosts", "r3", ("reachability", "degraded", dict(ALONE["r3"][0][0][2], hosts=[{"host": "a", "ms": 9}])), True),
    ("values_branch counts", "r9", ("values_branch", "degraded", dict(ALONE["r9"][0][0][2], checked=9, tracking_head=4,
                                                                      stale_apps=1)), True),
    ("vault leader flag", "r7", ("vault_seal", "healthy", {"pods": [dict(UNSEALED["pods"][0], active=False)]}), True),
    ("node_pressure unreadable", "r2", ("node_pressure", "healthy", {"problems": [], "unreadable": ["ctx"]}), True),
    ("superseded job failed_at", "r10", ("superseded_jobs", "degraded", {
        "context": "ctx", "jobs": [{"namespace": "monitoring", "name": "job-1", "failed_at": "later"}],
        "unreadable": ["cicd"]}), True),
    ("values_branch order", "r9", ("values_branch", "degraded", {"expected": "deploy/hub", "stale": [
        {"app": "z-app", "revision": "main"}, {"app": "sample-app", "revision": "main"}]}), "order"),
    ("hostnet pod identity", "r8", ("hostnet_drift", "degraded", DRIFT_B), False),
    ("superseded job identity", "r10", ("superseded_jobs", "degraded", {
        "context": "ctx", "jobs": [{"namespace": "monitoring", "name": "job-2"}]}), False),
    ("stale app identity", "r9", ("values_branch", "degraded", {"expected": "deploy/hub", "stale": [
        {"app": "other-app", "revision": "main"}]}), False),
    ("failed host identity", "r2", ("reachability", "degraded", {"verdict": "single-service",
                                                                  "failed_hosts": ["prometheus.3ai-talk.org", "b.example.test"]}), False),
    ("compaction flag", "r6", ("kine", "degraded", {"compaction_failed": True, "compaction_recent": True}), False),
]


@pytest.mark.parametrize("name,key,change,volatile", STABLE_CASES, ids=[case[0] for case in STABLE_CASES])
def test_a_volatile_field_keeps_the_offer_and_an_identity_field_ends_it(monkeypatch, tmp_path, name, key, change, volatile):
    world, state = World(monkeypatch, tmp_path), {}
    start = ALONE[key][0]
    if volatile == "order":
        start = [("values_branch", "degraded", {"expected": "deploy/hub", "stale": [
            {"app": "sample-app", "revision": "main"}, {"app": "z-app", "revision": "main"}]})]
    world.apply(start)
    world.polls(state, ALONE[key][1] + 1)
    first = dict(world.pending(state, key))
    world.apply([change])
    world.poll(state)
    if key == "r2" and not volatile:
        assert not world.has(state, "r2")
        return
    kept = [item for item in state["pending_repairs"].values() if item["key"] == key]
    if volatile:
        assert [item["nonce"] for item in kept] == [first["nonce"]]
    else:
        assert all(item["nonce"] != first["nonce"] for item in kept)


def test_every_card_carries_its_own_offers_nonce_and_marks_that_nonce_carded(monkeypatch, tmp_path):
    world, state = World(monkeypatch, tmp_path), {}
    world.set("hostnet_drift", "degraded", "2 pods", DRIFT_A)
    world.set("ci", "degraded", "timed out", CI_RUN_7)
    posts = world.poll(state)
    buttons = {}
    for card in world.card_posts(posts):
        buttons.update(world.buttons(card))
    assert set(buttons) == {item["action_id"] for item in state["pending_repairs"].values()}
    assert all(buttons[item["action_id"]] == item["nonce"] and item["carded"] == item["nonce"]
               for item in state["pending_repairs"].values())
    assert len(set(buttons.values())) == 2


def test_interactive_blocks_use_each_proposals_own_nonce_and_fall_back_to_the_argument():
    own = {"action_id": "r8-89abcdef", "name": "Two", "blast_radius": "low", "nonce": "bbbbbbbbbbbbbbbb"}
    bare = {"action_id": "d1-0123abcd", "name": "One", "blast_radius": "low"}
    blocks = approvals.interactive_blocks("m", [own, bare], "aaaaaaaaaaaaaaaa")
    values = [block["elements"][0]["value"] for block in blocks if block.get("type") == "actions"]
    assert values == ["r8-89abcdef|bbbbbbbbbbbbbbbb", "d1-0123abcd|aaaaaaaaaaaaaaaa"]
    assert repairs.HIGH_IMPACT == {"r5", "r6", "r9", "r10"}


def aged_offer(world, state, key, minutes):
    """Poll every five minutes until the offer is about `minutes` old and return it (renewed on the last poll)."""
    world.polls(state, minutes // 5 + 1)
    return world.pending(state, key)


def test_a_slack_press_at_twelve_hours_is_refused_even_though_the_offer_was_renewed_a_minute_before(monkeypatch, tmp_path):
    world, state = World(monkeypatch, tmp_path), {}
    world.apply(ALONE["r6"][0])
    offer = aged_offer(world, state, "r6", 715)
    world.press(offer["action_id"], offer["nonce"])
    world.before_cycle[2] = lambda: world.expire_clock(minutes=4)
    world.poll(state, minutes=3)
    world.before_cycle.clear()
    assert world.outcome_of(offer["action_id"]) == "refused: offer older than 12 hours" and world.runs == []


def test_the_cli_approve_refuses_a_twelve_hour_old_offer_and_runs_a_low_impact_one_of_the_same_age(monkeypatch, tmp_path, capsys):
    world, state = World(monkeypatch, tmp_path), {}
    world.apply(ALONE["r6"][0] + ALONE["r8"][0])
    world.polls(state, 144)
    old, low = world.pending(state, "r6"), world.pending(state, "r8")
    world.expire_clock(minutes=8)
    monkeypatch.setenv("K3DM_HERMES_STATE", str(world.path))
    monkeypatch.setattr("sys.argv", ["k3dm-hermes", "approve", old["action_id"]])
    assert hermes.main() == 1
    assert json.loads(capsys.readouterr().out)["outcome"] == "refused: offer older than 12 hours" and world.runs == []
    monkeypatch.setattr("sys.argv", ["k3dm-hermes", "approve", low["action_id"]])
    assert hermes.main() == 0 and world.runs == [["bin/k3dm-hostnet-drift", "--fix"]]


def test_an_approval_resample_leaves_the_sensor_counters_alone(monkeypatch, tmp_path):
    world, state = World(monkeypatch, tmp_path), {}

    def counting(_run, current):
        counts = current.setdefault("debounce", {})
        counts["hostnet_drift"] = counts.get("hostnet_drift", 0) + 1
        return world.record("hostnet_drift")
    world.apply(ALONE["r8"][0])
    monkeypatch.setattr(hermes, "hostnet_drift", counting)
    world.poll(state)
    assert state["debounce"]["hostnet_drift"] == 1
    offer = world.pending(state, "r8")
    world.press(offer["action_id"], offer["nonce"])
    world.poll(state)
    assert world.outcome_of(offer["action_id"]) == "executed" and state["debounce"]["hostnet_drift"] == 2


def test_a_press_never_rotates_the_slack_token_and_a_poll_rotation_is_still_persisted(monkeypatch, tmp_path):
    world, state = World(monkeypatch, tmp_path), {}
    calls = []

    def config(_api, current, store=None, now=None, may_rotate=False, state_path=None, **_kwargs):
        calls.append(may_rotate)
        if may_rotate:
            current.setdefault("slack_config", {})["rotated_at"] = len(calls)
        return world.record("slack_app_config")
    monkeypatch.setattr(hermes, "slack_app_config", config)
    world.apply(ALONE["r8"][0])
    world.poll(state)
    offer = world.pending(state, "r8")
    world.press(offer["action_id"], offer["nonce"])
    world.poll(state)
    assert calls == [True, True, False] and world.outcome_of(offer["action_id"]) == "executed"
    assert json.loads(world.path.read_text())["slack_config"]["rotated_at"] == 2


def test_the_automatic_guard_runs_once_when_kine_first_qualifies_on_the_poll_that_resolves_an_incident(monkeypatch, tmp_path):
    monkeypatch.setenv("K3DM_HERMES_AUTO_KINE_GUARD", "1")
    world, state = World(monkeypatch, tmp_path), {}
    world.set("argocd", "degraded", "x")
    world.set("ci", "degraded", "red", CI_FAILED)
    world.polls(state, 2)
    assert state["incident_active"] and world.runs == []
    world.set("argocd", "healthy", "ok")
    world.set("ci", "healthy", "ok")
    world.polls(state, 2)
    world.apply(ALONE["r5"][0])
    batches = world.polls(state, 5)
    assert state["incident_active"] is False and len(world.runs) == 1
    assert not world.has(state, "r5") and not world.card_posts([post for batch in batches for post in batch])


def test_the_twelve_hour_limit_is_checked_last_so_validation_time_cannot_cross_it(monkeypatch, tmp_path):
    world, state = World(monkeypatch, tmp_path), {}
    world.apply(ALONE["r6"][0])
    offer = aged_offer(world, state, "r6", 715)
    world.press(offer["action_id"], offer["nonce"])
    real = repairs._git_revision

    def slow_validation():
        world.expire_clock(minutes=4, seconds=58)
        monkeypatch.setattr(repairs, "_git_revision", lambda ref: world.expire_clock(seconds=3) or real(ref))
    world.before_cycle[2] = slow_validation
    world.poll(state, minutes=0)
    assert world.outcome_of(offer["action_id"]) == "refused: offer older than 12 hours" and world.runs == []


def test_a_database_size_that_crosses_the_r5_threshold_changes_the_snapshot_but_a_larger_one_does_not(monkeypatch):
    kine = lambda size, slow: [{"sensor": "kine", "status": "degraded", "evidence": "x",  # noqa: E731
                                "data": {"state_db_bytes": size, "slow_sql_count": slow, "stale_acg_registration": True}}]
    digest = lambda size, slow: repairs._records_digest(kine(size, slow), ("kine",))  # noqa: E731
    assert digest(9 * GIB, 1) == digest(12 * GIB, 7)
    assert digest(9 * GIB, 1) != digest(7 * GIB, 1) and digest(9 * GIB, 1) != digest(9 * GIB, 0)
    eso = lambda text: [{"sensor": "eso", "status": "degraded", "evidence": text, "data": {}}]  # noqa: E731
    same = repairs._records_digest(eso("1/20 not synced: cosign-public-key"), ("eso",))
    # agent-audit: allow assert-removed a second missing key now changes the offer, bug 2026-11-18 r7
    assert same != repairs._records_digest(eso("2/20 not synced: cosign-public-key, tls"), ("eso",))
    assert same != repairs._records_digest(eso("1/20 not synced: other-key"), ("eso",))
    assert same != repairs._records_digest(eso("5/20 not synced: cosign-public-key"), ("eso",))
