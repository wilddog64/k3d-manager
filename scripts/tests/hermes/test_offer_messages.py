import json
import re

import pytest
from offer_world import (ALONE, CI_FAILED, CI_RUN_7, CI_RUN_8, DRIFT_A, DRIFT_B, GIB, SEALED, UNSEALED, World,
                         hermes, incident)


def cards(world, posts):
    found = {}
    for post in world.card_posts(posts):
        found.update(world.buttons(post))
    return found


@pytest.mark.parametrize("key", sorted(ALONE))
def test_each_allowed_repair_gets_one_card_when_its_own_sensor_is_degraded(monkeypatch, tmp_path, key):
    world, state = World(monkeypatch, tmp_path), {}
    readings, delay = ALONE[key]
    world.apply(readings)
    batches = world.polls(state, delay + 3)
    assert [len(batch) for batch in batches] == [0] * (delay - 1) + [1, 0, 0, 0]
    card = batches[delay - 1][0]
    offer = world.pending(state, key)
    assert world.buttons(card) == {offer["action_id"]: offer["nonce"]}
    assert "no incident open" in card["text"] and offer["action_id"] in card["text"]


def test_r1_and_r4_are_not_offered_on_their_own(monkeypatch, tmp_path):
    world, state = World(monkeypatch, tmp_path), {}
    world.set("ci", "degraded", "timed out", CI_RUN_7)
    assert world.polls(state, 4) == [[]] * 4 and world.has(state, "r4")
    control, state2 = World(monkeypatch, tmp_path), {}
    control.apply(ALONE["r8"][0])
    assert len(control.poll(state2)) == 1


def test_an_incident_lists_a_shown_offer_as_text_then_resolve_keeps_it_and_the_old_button_still_runs(monkeypatch, tmp_path):
    world, state = World(monkeypatch, tmp_path), {}
    world.apply(ALONE["r8"][0])
    first = world.poll(state)
    offer = world.pending(state, "r8")
    nonce = world.buttons(first[0])[offer["action_id"]]
    world.set("ci", "degraded", "red", CI_FAILED)
    opened = world.poll(state)
    assert world.card_posts(opened) == [] and offer["action_id"] in opened[0]["text"]
    assert state["incident_active"] and "Open repair offers" in opened[0]["text"]
    world.set("ci", "healthy")
    after = [post for batch in world.polls(state, 3) for post in batch]
    resolved = [post for post in after if "resolved" in post["text"]]
    assert len(resolved) == 1 and offer["action_id"] in resolved[0]["text"]
    assert "Nothing to approve" not in resolved[0]["text"] and world.card_posts(after) == []
    world.press(offer["action_id"], nonce)
    world.poll(state)
    assert world.outcome_of(offer["action_id"]) == "executed" and world.runs == [["bin/k3dm-hostnet-drift", "--fix"]]


def test_no_data_keeps_the_offer_without_buttons_and_a_returning_fault_keeps_its_card(monkeypatch, tmp_path):
    world, state = World(monkeypatch, tmp_path), {}
    world.apply(ALONE["r8"][0])
    first = world.poll(state)
    offer = dict(world.pending(state, "r8"))
    world.set("ci", "degraded", "red", CI_FAILED)
    world.poll(state)
    world.set("ci", "healthy")
    world.set("hostnet_drift", "unknown", "no data")
    after = [post for batch in world.polls(state, 3) for post in batch]
    resolved = [post for post in after if "resolved" in post["text"]]
    assert len(resolved) == 1 and world.card_posts(after) == []
    assert "Cannot confirm cleared, no data from hostnet_drift" in resolved[0]["text"]
    assert "Nothing to approve" not in resolved[0]["text"]
    assert state["pending_repairs"][offer["action_id"]]["confirmed"] is False
    world.set("hostnet_drift", "degraded", "2 pods", DRIFT_A)
    assert world.poll(state) == []
    assert world.pending(state, "r8")["nonce"] == offer["nonce"] and world.pending(state, "r8")["confirmed"]
    world.press(offer["action_id"], world.buttons(first[0])[offer["action_id"]])
    world.poll(state)
    assert world.outcome_of(offer["action_id"]) == "executed"


def test_a_failed_card_is_composed_again_and_a_delivered_sibling_is_never_posted_twice(monkeypatch, tmp_path):
    world, state = World(monkeypatch, tmp_path), {}
    world.set("kine", "degraded", "stalled", {"state_db_bytes": 9 * 1024 ** 3, "stale_acg_registration": True,
                                              "compaction_failed": True, "compaction_recent": True})
    world.fail_next = [False, False]
    first = world.poll(state)
    sent = [post["text"] for post in first]
    assert len(sent) == 3 and [post["ok"] for post in first] == [False, False, True]
    assert world.pending(state, "r5")["carded"] == "" and world.pending(state, "r6")["carded"]
    second = world.poll(state)
    assert len(second) == 1 and second[0]["ok"] and second[0]["text"] == sent[0] and world.buttons(second[0])
    assert world.poll(state) == []


def test_a_card_that_failed_is_not_posted_after_its_offer_has_ended(monkeypatch, tmp_path):
    world, state = World(monkeypatch, tmp_path), {}
    world.apply(ALONE["r7"][0])
    world.fail_next = [False, False]
    world.polls(state, 2)
    assert world.has(state, "r7")
    world.set("vault_seal", "healthy", "ok", UNSEALED)
    world.set("eso", "healthy", "ok")
    assert world.poll(state) == [] and not world.has(state, "r7")


def test_an_incident_message_that_failed_is_composed_again_from_what_is_true_now(monkeypatch, tmp_path):
    world, state = World(monkeypatch, tmp_path), {}
    world.fail_next = [False]
    first = incident(world, state)
    assert not first[0]["ok"] and first[0]["text"].startswith("Hermes incident")
    second = world.poll(state)
    assert second[0]["ok"] and "Hermes incident open (ci + hostnet_drift)" in second[0]["text"]
    assert world.poll(state) == []


def test_a_failed_opening_is_not_retried_as_an_opening_once_the_incident_resolved(monkeypatch, tmp_path):
    world, state = World(monkeypatch, tmp_path), {}
    world.fail_next = [False]
    incident(world, state)
    world.set("ci", "healthy")
    world.set("hostnet_drift", "healthy", "ok", {"drifted": []})
    texts = [post["text"] for batch in world.polls(state, 4) for post in batch]
    last = max(i for i, text in enumerate(texts) if "resolved" in text)
    assert not any("incident open" in text for text in texts[last:])


def test_r1_and_r4_get_a_card_during_an_incident_but_a_changed_offer_after_it_resolved_stays_silent(monkeypatch, tmp_path):
    world, state = World(monkeypatch, tmp_path), {}
    world.set("hostnet_drift", "degraded", "2 pods", DRIFT_A)
    world.set("ci", "degraded", "timed out", CI_RUN_7)
    opened = world.poll(state)
    old = world.pending(state, "r4")
    assert old["action_id"] in cards(world, opened)
    world.set("ci", "degraded", "timed out", CI_RUN_8)
    replaced = world.poll(state)
    assert world.pending(state, "r4")["action_id"] in cards(world, replaced) and old["action_id"] not in state["pending_repairs"]
    world.set("ci", "healthy")
    world.set("hostnet_drift", "healthy", "ok", {"drifted": []})
    world.polls(state, 4)
    assert state["incident_active"] is False
    world.set("ci", "degraded", "timed out", CI_RUN_7)
    world.polls(state, 2)
    world.set("ci", "degraded", "timed out", CI_RUN_8)
    assert world.polls(state, 2) == [[], []] and world.has(state, "r4")


def test_the_stale_press_note_names_the_current_offer_or_says_none_is_open(monkeypatch, tmp_path):
    world, state = World(monkeypatch, tmp_path), {}
    world.apply(ALONE["r8"][0])
    world.poll(state)
    offer = world.pending(state, "r8")
    world.press(offer["action_id"], "ffffffffffffffff")
    notes = [post["text"] for post in world.poll(state)]
    assert any(f"The current offer is {offer['action_id']}: use its card or bin/k3dm-hermes approve" in text for text in notes)
    world.set("hostnet_drift", "healthy", "ok", {"drifted": []})
    world.poll(state)
    world.press(offer["action_id"], offer["nonce"])
    assert any("No offer for it is open." in post["text"] for post in world.poll(state))
    assert world.runs == []


def test_state_from_before_the_change_gets_a_nonce_and_a_card_on_the_next_poll(monkeypatch, tmp_path):
    world, state = World(monkeypatch, tmp_path), {}
    world.apply(ALONE["r8"][0])
    world.poll(state)
    for item in state["pending_repairs"].values():
        for field in ("nonce", "carded", "texted", "confirmed", "first_offered_at"):
            item.pop(field, None)
    state["incident_nonce"] = "0123456789abcdef"
    posts = world.poll(state)
    offer = world.pending(state, "r8")
    assert offer["nonce"] and offer["first_offered_at"] and cards(world, posts) == {offer["action_id"]: offer["nonce"]}


def test_the_automatic_kine_notice_is_composed_again_when_its_post_fails(monkeypatch, tmp_path):
    monkeypatch.setenv("K3DM_HERMES_AUTO_KINE_GUARD", "1")
    world, state = World(monkeypatch, tmp_path), {}
    world.apply(ALONE["r5"][0])
    world.fail_next = [False]
    first = world.poll(state)
    assert [argv[0] for argv in world.runs] == ["kubectl"] and not first[0]["ok"]
    second = world.poll(state)
    assert len(second) == 1 and "Automatic Kine guard" in second[0]["text"]
    assert world.poll(state) == [] and len(world.runs) == 1


@pytest.mark.parametrize("drain", ("unset", "nosecret"))
def test_without_a_working_drain_a_text_card_is_posted_once_not_every_poll(monkeypatch, tmp_path, drain):
    world, state = World(monkeypatch, tmp_path, drain_mode=drain), {}
    world.apply(ALONE["r8"][0])
    batches = world.polls(state, 6)
    sent = [post for batch in batches for post in batch]
    offer = world.pending(state, "r8")
    assert len(sent) == 1 and sent[0]["kind"] == "summary" and offer["action_id"] in sent[0]["text"]
    assert offer["texted"] == offer["nonce"] and not offer.get("carded")


def test_a_deploy_ref_that_moved_while_the_values_branch_had_no_data_ends_the_r9_button_for_good(monkeypatch, tmp_path):
    world, state = World(monkeypatch, tmp_path), {}
    world.apply(ALONE["r9"][0])
    posts = world.polls(state, ALONE["r9"][1])[-1]
    offer = dict(world.pending(state, "r9"))
    nonce = world.buttons(posts[0])[offer["action_id"]]
    world.stale_revision["refs/remotes/origin/deploy/hub"] = "deploy-b"
    world.set("values_branch", "unknown", "no data")
    world.poll(state)
    world.stale_revision["refs/remotes/origin/deploy/hub"] = "deploy-a"
    world.apply(ALONE["r9"][0])
    world.polls(state, 2)
    world.press(offer["action_id"], nonce)
    world.poll(state)
    assert world.outcome_of(offer["action_id"]).startswith("dropped") and world.runs == []


def test_missing_data_on_a_sensor_the_repair_reads_keeps_the_offer_and_posts_nothing(monkeypatch, tmp_path):
    world, state = World(monkeypatch, tmp_path), {}
    world.apply(ALONE["r7"][0])
    world.polls(state, 2)
    offer = dict(world.pending(state, "r7"))
    world.set("vault_seal", "unknown", "no data")
    world.polls(state, 3)
    world.set("vault_seal", "degraded", "sealed", {"pods": [dict(SEALED["pods"][0])]})
    world.apply(ALONE["r7"][0])
    world.polls(state, 3)
    assert world.pending(state, "r7")["nonce"] == offer["nonce"] and len(world.posts) == 1
    other, state2 = World(monkeypatch, tmp_path), {}
    other.apply(ALONE["r2"][0])
    other.poll(state2)
    first = dict(other.pending(state2, "r2"))
    other.set("data_layer", "unknown", "no data")
    other.poll(state2)
    other.set("data_layer", "healthy", "x")
    other.poll(state2)
    assert other.pending(state2, "r2")["nonce"] == first["nonce"] and len(other.posts) == 1


def test_a_press_on_an_unconfirmed_offer_is_refused_and_the_offer_gets_a_new_button_and_card(monkeypatch, tmp_path):
    world, state = World(monkeypatch, tmp_path), {}
    world.apply(ALONE["r8"][0])
    posts = world.poll(state)
    offer = dict(world.pending(state, "r8"))
    world.set("hostnet_drift", "unknown", "no data")
    world.press(offer["action_id"], world.buttons(posts[0])[offer["action_id"]])
    world.poll(state)
    assert world.outcome_of(offer["action_id"]).startswith("refused") and world.runs == []
    kept = state["pending_repairs"][offer["action_id"]]
    assert kept["nonce"] != offer["nonce"] and kept["carded"] == offer["nonce"] and kept["confirmed"] is False
    world.apply(ALONE["r8"][0])
    posts = world.poll(state)
    fresh = world.buttons(world.card_posts(posts)[0])[offer["action_id"]]
    assert fresh == kept["nonce"]
    world.press(offer["action_id"], offer["nonce"])
    world.press(offer["action_id"], fresh)
    world.poll(state)
    assert [item["outcome"] for item in world.outcomes] == ["dropped: stale or unknown approval", "executed"]
    assert len(world.runs) == 1


def test_an_r3_offer_keeps_its_button_when_data_goes_missing_and_returns_with_the_same_reading(monkeypatch, tmp_path):
    world, state = World(monkeypatch, tmp_path), {}
    world.apply(ALONE["r3"][0])
    world.polls(state, 2)
    offer = dict(world.pending(state, "r3"))
    world.set("reachability", "unknown", "no data")
    world.poll(state)
    world.apply(ALONE["r3"][0])
    world.polls(state, 3)
    assert world.pending(state, "r3")["nonce"] == offer["nonce"] and len(world.posts) == 1


def test_the_resolved_message_names_the_time_the_attempt_and_claims_a_card_only_for_a_delivered_offer(monkeypatch, tmp_path):
    world, state = World(monkeypatch, tmp_path), {}
    world.set("argocd", "degraded", "x")
    world.set("ci", "degraded", "failure", CI_FAILED)
    world.polls(state, 2)
    world.set("argocd", "healthy", "ok")
    world.polls(state, 2)
    world.set("ci", "degraded", "timed out", CI_RUN_7)
    text = world.poll(state)[0]["text"]
    assert "Open repair offers" in text and "r4-9acfddad" in text and not world.pending(state, "r4")["carded"]
    assert "has its own card" not in text
    assert re.search(r"resolved at \d\d:\d\dZ without a repair", text)


def test_the_resolved_message_names_the_repair_that_was_run(monkeypatch, tmp_path):
    world, state = World(monkeypatch, tmp_path), {}
    incident(world, state)
    offer = world.pending(state, "r8")
    world.press(offer["action_id"], offer["nonce"])
    world.poll(state)
    world.set("ci", "healthy", "ok", {})
    world.set("hostnet_drift", "healthy", "ok", {"drifted": []})
    done = [post["text"] for batch in world.polls(state, 4) for post in batch if "resolved" in post["text"]]
    assert done and re.search(r"resolved at \d\d:\d\dZ after repair r8", done[0])


def test_the_automatic_guard_never_leaves_a_manual_r5_card_beside_its_own_run_when_an_incident_sensor_clears(monkeypatch, tmp_path):
    monkeypatch.setenv("K3DM_HERMES_AUTO_KINE_GUARD", "1")
    world, state = World(monkeypatch, tmp_path), {}
    world.apply(ALONE["r5"][0])
    world.set("hostnet_drift", "degraded", "2 pods", DRIFT_A)
    world.polls(state, 2)
    assert len(world.runs) == 1
    world.set("hostnet_drift", "healthy", "ok", {"drifted": []})
    batches = world.polls(state, 8)
    assert state["incident_active"] is False and len(world.runs) == 2
    assert not world.has(state, "r5") and not world.card_posts([post for batch in batches for post in batch])


def test_a_hermes_revision_that_changed_while_data_was_missing_ends_the_button_for_good(monkeypatch, tmp_path):
    world, state = World(monkeypatch, tmp_path), {}
    world.apply(ALONE["r8"][0])
    posts = world.poll(state)
    offer = dict(world.pending(state, "r8"))
    nonce = world.buttons(posts[0])[offer["action_id"]]
    world.set("hostnet_drift", "unknown", "no data")
    world.stale_revision["HEAD"] = "rev-b"
    world.poll(state)
    world.stale_revision["HEAD"] = "rev-a"
    world.apply(ALONE["r8"][0])
    world.poll(state)
    assert world.pending(state, "r8")["nonce"] != nonce
    world.press(offer["action_id"], nonce)
    world.poll(state)
    assert world.outcome_of(offer["action_id"]).startswith("dropped") and world.runs == []


def _old_button(world, state, key):
    world.apply(ALONE[key][0])
    posts = [post for batch in world.polls(state, ALONE[key][1]) for post in batch]
    offer = dict(world.pending(state, key))
    return offer, world.buttons(world.card_posts(posts)[0])[offer["action_id"]]


def _old_button_is_dead(world, state, offer, nonce):
    world.press(offer["action_id"], nonce)
    world.poll(state)
    assert world.outcome_of(offer["action_id"]).startswith("dropped") and world.runs == []


def test_a_known_recovery_ends_the_button_even_while_another_reading_is_missing(monkeypatch, tmp_path):
    world, state = World(monkeypatch, tmp_path), {}
    offer, nonce = _old_button(world, state, "r2")
    world.set("reachability", "healthy", "ok", {"verdict": "ok", "failed_hosts": []})
    world.set("node_pressure", "unknown", "no data")
    world.poll(state)
    world.apply(ALONE["r2"][0])
    world.polls(state, 2)
    _old_button_is_dead(world, state, offer, nonce)


def test_a_vault_that_went_unknown_then_sealed_then_unsealed_does_not_revive_the_r7_button(monkeypatch, tmp_path):
    world, state = World(monkeypatch, tmp_path), {}
    offer, nonce = _old_button(world, state, "r7")
    world.set("vault_seal", "unknown", "no data")
    world.poll(state)
    world.set("vault_seal", "degraded", "sealed", SEALED)
    world.poll(state)
    world.set("vault_seal", "healthy", "ok", UNSEALED)
    world.polls(state, 3)
    _old_button_is_dead(world, state, offer, nonce)


def test_a_different_reading_seen_while_another_was_missing_ends_the_button_for_good(monkeypatch, tmp_path):
    world, state = World(monkeypatch, tmp_path), {}
    offer, nonce = _old_button(world, state, "r8")
    world.set("hostnet_drift", "unknown", "no data")
    world.poll(state)
    world.set("hostnet_drift", "healthy", "ok", {"drifted": []})
    world.poll(state)
    world.apply(ALONE["r8"][0])
    world.polls(state, 2)
    _old_button_is_dead(world, state, offer, nonce)


def test_a_flapping_sensor_with_no_known_change_keeps_one_button_and_posts_nothing(monkeypatch, tmp_path):
    world, state = World(monkeypatch, tmp_path), {}
    offer, nonce = _old_button(world, state, "r7")
    before = len(world.posts)
    for index in range(6):
        world.set("vault_seal", "unknown" if index % 2 else "healthy", "x", {} if index % 2 else UNSEALED)
        world.poll(state)
    assert len(world.posts) == before and world.pending(state, "r7")["nonce"] == nonce


def test_a_debouncing_reading_counts_neither_way(monkeypatch, tmp_path):
    world, state = World(monkeypatch, tmp_path), {}
    offer, nonce = _old_button(world, state, "r8")
    world.set("hostnet_drift", "healthy", "debouncing", DRIFT_B)
    world.before_cycle[1] = lambda: state.setdefault("debounce", {}).update(hostnet_drift=1)
    world.poll(state)
    world.before_cycle.clear()
    assert state["pending_repairs"][offer["action_id"]]["nonce"] == nonce
    assert state["pending_repairs"][offer["action_id"]]["confirmed"] is False


def test_the_unconfirmed_text_names_missing_data_or_says_the_readings_are_settling(monkeypatch, tmp_path):
    world, state = World(monkeypatch, tmp_path), {}
    _old_button(world, state, "r8")
    state["incident_active"] = True
    state["pending_repairs"] = {key: dict(value, confirmed=False) for key, value in state["pending_repairs"].items()}
    records = [world.record("hostnet_drift")]
    text = hermes._incident_text(state, records, None)
    assert "readings still settling" in text and "no data from :" not in text
    records = [{"sensor": "hostnet_drift", "status": "unknown", "evidence": "x", "data": {}}]
    assert "no data from hostnet_drift" in hermes._incident_text(state, records, None)


def test_a_repair_made_outside_an_incident_is_not_credited_to_a_later_incident(monkeypatch, tmp_path):
    world, state = World(monkeypatch, tmp_path), {}
    offer, nonce = _old_button(world, state, "r8")
    world.press(offer["action_id"], nonce)
    world.poll(state)
    world.set("hostnet_drift", "healthy", "ok", {"drifted": []})
    world.polls(state, 3)
    world.set("argocd", "degraded", "x")
    world.set("ci", "degraded", "red", CI_FAILED)
    world.polls(state, 2)
    world.set("argocd", "healthy", "ok")
    world.set("ci", "healthy", "ok", {})
    text = [post["text"] for batch in world.polls(state, 4) for post in batch if "correlated incident resolved" in post["text"]][0]
    assert "without a repair" in text and "after repair" not in text


def test_an_incident_from_before_the_upgrade_gets_no_attribution(monkeypatch, tmp_path):
    world = World(monkeypatch, tmp_path)
    state = {"incident_active": True, "incident_sensors": ["argocd", "ci"], "correlation_history": [["argocd", "ci"]]}
    text = [post["text"] for batch in world.polls(state, 4) for post in batch if "correlated incident resolved" in post["text"]][0]
    assert re.search(r"resolved at \d\d:\d\dZ\.", text) and "repair" not in text.split("resolved at")[1]


def test_a_crash_after_the_notices_does_not_repeat_them_or_revive_an_old_button(monkeypatch, tmp_path):
    world, state = World(monkeypatch, tmp_path), {}
    world.apply(ALONE["r8"][0])
    real = hermes._drain_approvals

    def crash(*_args):
        raise RuntimeError("after the notices")
    monkeypatch.setattr(hermes, "_drain_approvals", crash)
    with pytest.raises(RuntimeError):
        world.poll(state)
    assert len(world.card_posts()) == 1
    monkeypatch.setattr(hermes, "_drain_approvals", real)
    state = hermes._load_state(world.path)
    offer = dict(world.pending(state, "r8"))
    world.polls(state, 2)
    assert len(world.card_posts()) == 1
    world.set("hostnet_drift", "healthy", "ok", {"drifted": []})
    world.poll(state)
    world.apply(ALONE["r8"][0])
    world.polls(state, 2)
    world.press(offer["action_id"], offer["nonce"])
    world.poll(state)
    assert world.outcome_of(offer["action_id"]).startswith("dropped") and world.runs == []


def _old_button_is_dead_after(world, state, key, readings, restore):
    world.apply(readings)
    world.polls(state, 2)
    old = world.pending(state, key)
    for step in restore[:-1]:
        world.apply(step)
        world.poll(state)
    world.apply(restore[-1])
    world.polls(state, 2)
    assert world.pending(state, key)["nonce"] != old["nonce"]
    world.press(old["action_id"], old["nonce"])
    world.poll(state)
    return world.outcome_of(old["action_id"]), world.runs


def test_a_different_missing_key_in_between_does_not_revive_the_cosign_button(monkeypatch, tmp_path):
    world, state = World(monkeypatch, tmp_path), {}
    other = [("eso", "degraded", {}, "1/20 not synced: other-key"), ("vault_seal", "healthy", UNSEALED)]
    outcome, runs = _old_button_is_dead_after(world, state, "r7", ALONE["r7"][0], [other, ALONE["r7"][0]])
    assert outcome.startswith("dropped") and runs == []


def test_slow_sql_going_to_none_and_back_does_not_revive_the_r6_button(monkeypatch, tmp_path):
    world, state = World(monkeypatch, tmp_path), {}
    slow = lambda count: [("kine", "degraded", {"compaction_failed": False, "compaction_recent": False,  # noqa: E731
                                                "state_db_bytes": GIB, "slow_sql_count": count})]
    outcome, runs = _old_button_is_dead_after(world, state, "r6", slow(1), [slow(0), slow(1)])
    assert outcome.startswith("dropped") and runs == []


@pytest.mark.parametrize("after,fault,cleared", [
    (("hostnet_drift", "healthy", {"drifted": []}), "cleared", True),
    (("hostnet_drift", "unknown", {}), "unknown", False),
    (("hostnet_drift", "degraded", {"drifted": [{"owner_kind": "ReplicaSet", "pod": "p"}]}), "changed", False),
    (("hostnet_drift", "degraded", DRIFT_A), "holds", False),
], ids=["healthy", "no-data", "other-fault", "still-holds"])
def test_the_command_line_says_cleared_only_for_a_clean_healthy_reading_after_the_run(monkeypatch, tmp_path, capsys, after, fault, cleared):
    world, state = World(monkeypatch, tmp_path), {}
    world.apply(ALONE["r8"][0])
    world.poll(state)
    action_id = world.pending(state, "r8")["action_id"]
    monkeypatch.setenv("K3DM_HERMES_STATE", str(world.path))
    monkeypatch.setattr("sys.argv", ["k3dm-hermes", "approve", action_id])
    monkeypatch.setattr(hermes, "_repair_runner", lambda argv, env, cwd: world.set(*after[:2], "x", after[2]) or (0, "out"))
    assert hermes.main() == 0
    outcome = json.loads(capsys.readouterr().out)
    assert outcome["post_repair_fault"] == fault and outcome["post_repair_precondition_cleared"] is cleared


def test_an_offer_from_before_the_change_without_stored_readings_is_not_kept_unconfirmed(monkeypatch, tmp_path):
    world, state = World(monkeypatch, tmp_path), {}
    world.apply(ALONE["r8"][0])
    world.poll(state)
    offer = state["pending_repairs"][world.pending(state, "r8")["action_id"]]
    offer.pop("readings")
    world.set("hostnet_drift", "unknown", "no data")
    world.poll(state)
    assert not world.has(state, "r8")
