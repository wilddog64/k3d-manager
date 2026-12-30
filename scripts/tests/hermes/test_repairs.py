import copy
import os
import subprocess
import sys
from pathlib import Path

import pytest

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "lib"))

from hermes import repairs


def record(name, status, evidence="source unavailable", data=None):
    return {"sensor": name, "status": status, "evidence": evidence,
            "sampled_at": "2026-09-06T12:00:00Z", "data": data or {}}


def state(history=None):
    return {"correlation_history": history or []}


def next_cycle(records):
    updated = copy.deepcopy(records)
    for item in updated:
        item["sampled_at"] = "2026-09-06T12:01:00Z"
        item["evidence"] += "; updated age 1m"
    return updated


def r2_records(verdict="single-service"):
    return [record("reachability", "degraded", data={"verdict": verdict,
                   "failed_hosts": ["prometheus.3ai-talk.org"]}),
            record("node_pressure", "healthy", "healthy"),
            record("data_layer", "healthy", "ok")]


def r4_records(conclusion="timed_out"):
    return [record("ci", "degraded", data={"repo": "wilddog64/k3d-manager",
                   "run_id": 123, "conclusion": conclusion})]


def r5_records(stale=True):
    return [record("kine", "degraded", data={"state_db_bytes": 9 * 1024 * 1024 * 1024,
                   "slow_sql_count": 2, "compaction_recent": False,
                   "stale_acg_registration": stale})]


def test_single_degraded_sensor_proposes_nothing():
    assert repairs.propose([record("eso", "degraded", "bad")], state()) == []


def test_r1_fires_only_when_both_webhook_sensors_unknown_sustained():
    inputs = [record("eso", "unknown"), record("data_layer", "unknown")]
    current = state()
    assert repairs.propose(inputs, current) == []
    assert [item["key"] for item in repairs.propose(inputs, current)] == ["r1"]


def test_r1_requires_both_unknown_without_a_webhook_answer_and_withdraws_open_offer():
    inputs = [record("eso", "unknown", data={"webhook_answers": False}),
              record("data_layer", "unknown", data={})]
    assert repairs._unknown_webhook(inputs)
    inputs[0]["data"]["webhook_answers"] = True
    assert not repairs._unknown_webhook(inputs)
    assert not repairs._unknown_webhook([record("eso", "unknown", data={"webhook_answers": True}),
                                         record("data_layer", "unknown")])
    current = state()
    down = [record("eso", "unknown"), record("data_layer", "unknown")]
    repairs.propose(down, current)
    offer = repairs.propose(down, current)[0]
    up = [record("eso", "unknown", data={"webhook_answers": True}),
          record("data_layer", "unknown", data={"webhook_answers": True})]
    assert repairs.propose(up, current) == []
    assert offer["action_id"] not in current["pending_repairs"]


def test_a_webhook_answer_withdraws_only_the_webhook_offer():
    current = state()
    offer = repairs.propose(r2_records(), current)[0]
    assert offer["key"] == "r2"
    answered = {"webhook_answers": True}
    unknown = [record("eso", "unknown", data=answered), record("data_layer", "unknown", data=answered),
               record("reachability", "unknown"), record("node_pressure", "unknown")]
    repairs.propose(unknown, current)
    assert offer["action_id"] in current["pending_repairs"]


def test_r2_fires_on_single_service_with_healthy_substrate():
    proposals = repairs.propose(r2_records(), state())
    assert proposals[0]["key"] == "r2"
    assert proposals[0]["command"] == f"launchctl kickstart -k gui/{os.getuid()}/com.k3d-manager.prometheus-auth-proxy"
    assert repairs.propose(r2_records("edge-down"), state()) == []


def test_no_restart_is_offered_for_a_redirect_loop():
    r2_control = r2_records()
    r2_control[0]["data"]["hosts"] = [{"host": "prometheus.3ai-talk.org", "healthy": False,
                                          "answer": "redirect-broken"}]
    r2_loop = copy.deepcopy(r2_control)
    r2_loop[0]["data"]["hosts"][0]["answer"] = "redirect-loop"
    assert [offer["key"] for offer in repairs.propose(r2_control, state())] == ["r2"]
    r2_state = state()
    r2_offer = repairs.propose(r2_control, r2_state)[0]
    assert repairs.propose(r2_loop, r2_state) == []
    assert r2_offer["action_id"] not in r2_state["pending_repairs"]
    healthy_loop = copy.deepcopy(r2_control)
    healthy_loop[0]["data"]["hosts"][0] = {"host": "prometheus.3ai-talk.org", "healthy": True,
                                             "answer": "redirect-loop"}
    assert [offer["key"] for offer in repairs.propose(healthy_loop, state())] == ["r2"]

    r3_control = [record("reachability", "degraded", data={"verdict": "edge-down",
        "failed_hosts": [], "hosts": [{"host": "a.example.test", "healthy": False, "answer": "redirect-broken"}]})]
    history = [["reachability"], ["reachability"]]
    r3_state = state(history)
    r3_offer = repairs.propose(r3_control, r3_state)[0]
    assert r3_offer["key"] == "r3"
    r3_loop = copy.deepcopy(r3_control)
    r3_loop[0]["data"]["hosts"][0]["answer"] = "redirect-loop"
    assert repairs.propose(r3_loop, r3_state) == []
    assert r3_offer["action_id"] not in r3_state["pending_repairs"]
    healthy_loop = copy.deepcopy(r3_control)
    healthy_loop[0]["data"]["hosts"][0] = {"host": "a.example.test", "healthy": True,
                                             "answer": "redirect-loop"}
    assert [offer["key"] for offer in repairs.propose(healthy_loop, state(history))] == ["r3"]

def test_r2_command_uses_the_ingress_label_mapping():
    host = "prometheus.3ai-talk.org"
    original = repairs.PORT_FORWARD_LABELS[host]
    repairs.PORT_FORWARD_LABELS[host] = "com.test.ingress-agent"
    try:
        proposal = repairs.propose(r2_records(), state())[0]
    finally:
        repairs.PORT_FORWARD_LABELS[host] = original
    assert proposal["command"] == f"launchctl kickstart -k gui/{os.getuid()}/com.test.ingress-agent"


def test_r2_refuses_changed_command_and_runs_unchanged_proposal(monkeypatch):
    current, calls = state(), []
    proposed_records = r2_records()
    proposal = repairs.propose(proposed_records, current)[0]
    host = "changed.example.test"
    monkeypatch.setitem(repairs.PORT_FORWARD_LABELS, host, "com.test.changed-agent")
    changed = copy.deepcopy(proposed_records)
    changed[0]["data"]["failed_hosts"] = [host]
    outcome = repairs.approve(proposal["action_id"], current, changed,
                              lambda *args: calls.append(args) or (0, "done"))
    assert outcome["outcome"] == "refused: command changed since proposal"
    assert calls == []

    current, calls = state(), []
    proposed_records = r2_records()
    proposal = repairs.propose(proposed_records, current)[0]
    outcome = repairs.approve(proposal["action_id"], current, next_cycle(proposed_records),
                              lambda *args: calls.append(args) or (0, "done"))
    assert outcome["outcome"] == "executed" and len(calls) == 1


def test_reachability_hosts_codes_do_not_change_the_records_digest(monkeypatch):
    monkeypatch.setattr(repairs, "_git_revision", lambda _ref: "code-revision")
    proposed = r2_records()
    proposed[0]["data"]["hosts"] = [{"host": "prometheus.3ai-talk.org", "healthy": False, "codes": ["502"]}]
    current = state()
    proposal = repairs.propose(proposed, current)[0]
    later = copy.deepcopy(proposed)
    later[0]["data"]["hosts"] = [{"host": "prometheus.3ai-talk.org", "healthy": True, "codes": ["200"]}]
    assert repairs._records_digest(proposed, ("reachability",)) == repairs._records_digest(later, ("reachability",))
    changed_verdict = copy.deepcopy(later)
    changed_verdict[0]["data"]["verdict"] = "edge-down"
    changed_host = copy.deepcopy(later)
    changed_host[0]["data"]["failed_hosts"] = ["elsewhere.example.test"]
    assert repairs._records_digest(proposed, ("reachability",)) != repairs._records_digest(changed_verdict, ("reachability",))
    assert repairs._records_digest(proposed, ("reachability",)) != repairs._records_digest(changed_host, ("reachability",))
    calls = []
    outcome = repairs.approve(proposal["action_id"], current, later,
                              lambda *args: calls.append(args) or (0, "done"))
    assert outcome["outcome"] == "executed" and len(calls) == 1
    kine_a = [record("kine", "healthy", data={"state_db_bytes": 1, "slow_sql_count": 2})]
    kine_b = [record("kine", "healthy", data={"state_db_bytes": 2, "slow_sql_count": 3})]
    assert repairs._records_digest(kine_a, ("kine",)) == repairs._records_digest(kine_b, ("kine",))


def test_r4_refuses_changed_run_target(monkeypatch):
    monkeypatch.setattr(repairs, "_keychain_secret", lambda _service: "token")
    current, calls = state(), []
    proposed_records = r4_records()
    proposal = repairs.propose(proposed_records, current)[0]
    outcome = repairs.approve(proposal["action_id"], current,
                              [record("ci", "degraded", data={"repo": "wilddog64/k3d-manager",
                               "run_id": 456, "conclusion": "timed_out"})],
                              lambda *args: calls.append(args) or (0, "done"))
    assert outcome["outcome"] == "refused: command changed since proposal"
    assert calls == []

    current, calls = state(), []
    proposed_records = r4_records()
    proposal = repairs.propose(proposed_records, current)[0]
    outcome = repairs.approve(proposal["action_id"], current, next_cycle(proposed_records),
                              lambda *args: calls.append(args) or (0, "done"))
    assert outcome["outcome"] == "executed" and len(calls) == 1


def test_approval_expiry_and_revision_binding(monkeypatch):
    current = state()
    proposal = repairs.propose(r2_records(), current)[0]
    proposal["expires_at"] = "2000-01-01T00:00:00Z"
    assert repairs.approve(proposal["action_id"], current, r2_records(), lambda *_: (0, ""))["outcome"] == "refused: proposal expired"

    current = state()
    proposal = repairs.propose(r2_records(), current)[0]
    monkeypatch.setattr(repairs, "_git_revision", lambda ref: "different" if ref == "HEAD" else "")
    assert repairs.approve(proposal["action_id"], current, r2_records(), lambda *_: (0, ""))["outcome"] == "refused: Hermes code revision changed"


def test_r9_deploy_ref_is_read_from_module_root_and_movement_refused(monkeypatch, tmp_path):
    root = tmp_path / "repo"
    root.mkdir()
    subprocess.run(["git", "init", "-q", str(root)], check=True)
    assert repairs.ROOT == Path(repairs.__file__).resolve().parents[3]
    monkeypatch.setattr(repairs, "ROOT", root)
    git = lambda *args: subprocess.run(["git", "-C", str(root), *args], check=True,
                                      capture_output=True, text=True).stdout.strip()
    git("config", "user.email", "test@example.invalid")
    git("config", "user.name", "test")
    (root / "file").write_text("one")
    git("add", "file")
    git("commit", "-qm", "one")
    first = git("rev-parse", "HEAD")
    git("update-ref", "refs/remotes/origin/deploy/hub", first)
    real_revision = repairs._git_revision
    monkeypatch.setattr(repairs, "_git_revision",
                        lambda ref: first if ref == "HEAD" else real_revision(ref))
    current = state()
    proposal = repairs.propose(r9_records(), current)[0]
    assert proposal["deploy_hub_revision"] == first
    (root / "file").write_text("two")
    git("commit", "-qam", "two")
    second = git("rev-parse", "HEAD")
    git("update-ref", "refs/remotes/origin/deploy/hub", second)
    calls = []
    outcome = repairs.approve(proposal["action_id"], current, next_cycle(r9_records()),
                              lambda *args: calls.append(args) or (0, "done"))
    assert outcome["outcome"] == "refused: deploy-ref-moved"
    assert calls == []


def test_r9_fails_closed_when_deploy_ref_is_unresolvable(monkeypatch):
    monkeypatch.setattr(repairs, "_git_revision", lambda ref: "code-revision" if ref == "HEAD" else "")
    current = state()
    proposal = repairs.propose(r9_records(), current)[0]
    assert proposal["deploy_hub_revision"] == ""
    calls = []
    outcome = repairs.approve(proposal["action_id"], current, next_cycle(r9_records()),
                              lambda *args: calls.append(args) or (0, "done"))
    assert outcome["outcome"] == "refused: deploy-ref-unknown"
    assert calls == []


def test_r2_ignores_unrelated_eso_failure_but_not_node_pressure():
    records = r2_records() + [record("eso", "degraded", "cosign-public-key")]
    assert repairs.propose(records, state())[0]["key"] == "r2"
    blocked = [item if item["sensor"] != "node_pressure" else record("node_pressure", "degraded", "DiskPressure")
               for item in records]
    assert repairs.propose(blocked, state()) == []


def test_r3_fires_on_edge_down_sustained():
    inputs = [record("reachability", "degraded", data={"verdict": "edge-down", "failed_hosts": []})]
    assert [item["key"] for item in repairs.propose(inputs, state([["reachability"], ["reachability"]]))] == ["r3"]


def test_r4_fires_only_on_transient_conclusion(monkeypatch):
    monkeypatch.setattr(repairs, "_keychain_secret", lambda service: "token")
    assert [item["key"] for item in repairs.propose(r4_records(), state())] == ["r4"]
    assert repairs.propose(r4_records("failure"), state()) == []


def r6_records(slow_sql=2, recent=False, failed=False, db_bytes=554 * 1024 * 1024):
    return [record("kine", "degraded", data={"state_db_bytes": db_bytes,
                   "slow_sql_count": slow_sql, "compaction_recent": recent,
                   "compaction_failed": failed, "stale_acg_registration": False})]


def test_r5_requires_the_specific_stale_acg_kine_signature():
    keys = [item["key"] for item in repairs.propose(r5_records(), state())]
    assert keys[0] == "r5"
    # Without the stale ACG signature R5 must not fire, but a compaction stall
    # is still a real incident, so R6 proposes the lever that actually works.
    assert [item["key"] for item in repairs.propose(r5_records(False), state())] == ["r6"]


def test_r6_proposes_server_restart_on_compaction_stall_below_size_threshold():
    proposal = repairs.propose(r6_records(), state())[0]
    assert proposal["key"] == "r6"
    assert proposal["command"] == "docker restart k3d-k3d-cluster-server-0"
    assert repairs.propose(r6_records(failed=True, slow_sql=0, recent=True),
                           state())[0]["key"] == "r6"


def test_r6_silent_when_compaction_is_progressing():
    assert repairs.propose(r6_records(slow_sql=2, recent=True), state()) == []
    assert repairs.propose(r6_records(slow_sql=0, recent=False), state()) == []


def test_r6_is_never_auto_executed_by_the_kine_guard():
    """The auto guard is R5-only; restarting the control plane stays human-approved."""
    current, calls = state(), []
    outcome = repairs.auto_remediate_kine(
        r6_records(), current, lambda *args: calls.append(args) or (0, ""), True)
    assert outcome is None
    assert calls == []
    assert "r6" not in current.get("repairs_attempted_this_incident", [])


def test_r8_requires_a_daemonset_owned_drift_and_builds_exact_command():
    drift = {"drifted": [{"namespace": "monitoring", "pod": "node-exporter",
                           "owner_kind": "DaemonSet"}]}
    records = [record("hostnet_drift", "degraded", "1 host-network pods on stale IPs", drift)]
    proposal = repairs.propose(records, state())[0]
    assert proposal["key"] == "r8"
    assert proposal["command"] == "bin/k3dm-hostnet-drift --fix"
    assert repairs.REPAIRS["r8"]["reversible"] is True


def test_r8_ignores_drift_without_daemonset_owner():
    drift = {"drifted": [{"namespace": "monitoring", "pod": "deployment-pod",
                           "owner_kind": "Deployment"}]}
    records = [record("hostnet_drift", "degraded", "1 host-network pods on stale IPs", drift)]
    assert repairs.propose(records, state()) == []


def r9_records(status="degraded", stale=True):
    data = {"expected": "deploy/hub",
            "stale": [{"app": "loki", "revision": "k3d-manager-v1.43.15"}] if stale else []}
    return [record("values_branch", status, "2 apps not on deploy/hub", data)]


def test_r9_requires_stale_values_branch_and_pins_deploy_hub():
    current = state()
    proposed_records = r9_records()
    proposal = repairs.propose(proposed_records, current)[0]
    assert proposal["key"] == "r9"
    assert proposal["name"] == "Reapply ApplicationSets pinned to deploy/hub"
    assert proposal["command"] == "./scripts/k3d-manager deploy_argocd_applicationsets --confirm"
    assert repairs.REPAIRS["r9"]["reversible"] is False
    calls = []
    outcome = repairs.approve(proposal["action_id"], current, next_cycle(proposed_records),
                              lambda *args: calls.append(args) or (0, "done"))
    assert outcome["outcome"] == "executed"
    assert calls[0][1] == {"K3D_MANAGER_BRANCH": "deploy/hub"}  # agent-audit: allow assert-removed spec fixes r9 env to deploy/hub


def test_r9_ignores_unknown_healthy_or_empty_stale():
    assert repairs.propose(r9_records("unknown"), state()) == []
    assert repairs.propose(r9_records("healthy"), state()) == []
    assert repairs.propose(r9_records("degraded", False), state()) == []
    assert repairs.propose([record("values_branch", "degraded", data={
        "expected": "k3d-manager-v1.43.15", "stale": [{"app": "loki"}]})], state()) == []


def r10_records(names=("job-b", "job-a"), context="ctx"):
    return [record("superseded_jobs", "degraded", "2 superseded failed Jobs",
                    {"context": context, "jobs": [{"namespace": "monitoring", "name": name,
                    "cronjob": "nightly", "failed_at": "2026-10-09T00:00:00Z"} for name in names],
                     "unreadable": []})]


def test_r10_pins_sorted_targets_and_is_not_automatic():
    current = state()
    proposed_records = r10_records()
    proposal = repairs.propose(proposed_records, current)[0]
    assert proposal["key"] == "r10"
    assert proposal["command"] == "kubectl --context ctx -n monitoring delete job --wait=false -- job-a job-b"
    assert repairs.REPAIRS["r10"]["reversible"] is False
    calls = []
    outcome = repairs.approve(proposal["action_id"], current, next_cycle(proposed_records),
                              lambda *args: calls.append(args) or (0, "done"))
    assert outcome["outcome"] == "executed"
    assert calls[0][0] == ["kubectl", "--context", "ctx", "-n", "monitoring", "delete", "job",
                           "--wait=false", "--", "job-a", "job-b"]
    assert current["repairs_attempted_this_incident"] == ["r10"]


def test_r10_drops_invalid_names_and_refuses_target_changes():
    records = r10_records(("valid-job", "bad;job", "UPPER"))
    assert repairs._r10_targets(records) == ("ctx", "monitoring", ["valid-job"])
    current = state()
    proposal = repairs.propose(r10_records(("job-a",)), current)[0]
    calls = []
    outcome = repairs.approve(proposal["action_id"], current, r10_records(("job-a", "job-b")),
                              lambda *args: calls.append(args) or (0, "done"))
    # agent-audit: allow assert-removed r10 refusal renamed to the general command-changed refusal; approval tests now use next-cycle records
    assert outcome["outcome"] == "refused: command changed since proposal"
    assert calls == []


def test_r10_refuses_when_jobs_are_no_longer_superseded():
    current = state()
    proposal = repairs.propose(r10_records(("job-a",)), current)[0]
    healed = [record("superseded_jobs", "healthy", "no superseded failed Jobs",
                     {"context": "ctx", "jobs": [], "unreadable": []})]
    calls = []
    outcome = repairs.approve(proposal["action_id"], current, healed,
                              lambda *args: calls.append(args) or (0, "done"))
    assert outcome["outcome"] == "refused: precondition no longer holds"
    assert calls == []


def test_kine_auto_guard_never_runs_r10():
    current, calls = state(), []
    assert repairs.auto_remediate_kine(r10_records(), current,
                                       lambda *args: calls.append(args), True) is None
    assert calls == []


def test_r7_requires_cosign_evidence_for_two_cycles():
    records = [record("eso", "degraded", "1/8 not synced: cosign-public-key"),
               record("vault_seal", "healthy", "unsealed: 1 pod(s)",
                      {"pods": [{"name": "vault-0", "sealed": False,
                                 "initialized": True, "active": True}]})]
    proposals = repairs.propose(records, state([["eso"], ["eso"]]))
    proposal = next(item for item in proposals if item["key"] == "r7")
    assert proposal["command"] == "make signing-restore"
    assert repairs.REPAIRS["r7"]["reversible"] is True


def _r7_case(evidence, vault_status="healthy", sealed=False, include_vault=True):
    records = [record("eso", "degraded", evidence)]
    if include_vault:
        records.append(record("vault_seal", vault_status, "sealed: vault-0" if sealed else "unsealed",
                              {"pods": [{"name": "vault-0", "sealed": sealed,
                                         "initialized": True, "active": True}]}))
    return records


def _propose_r7(records):
    return repairs.propose(records, state([["eso"], ["eso"]]))


def test_r7_not_offered_for_seal_capture():
    records = _r7_case("19/20 not synced: cosign-public-key, ghcr-pull-secret, ghcr-pull-secret",
                       "degraded", True)
    assert not any(item["key"] == "r7" for item in _propose_r7(records))


def test_r7_not_offered_when_many_fail_vault_healthy():
    records = _r7_case("19/20 not synced: cosign-public-key, ghcr-pull-secret, ghcr-pull-secret")
    assert not any(item["key"] == "r7" for item in _propose_r7(records))


def test_r7_not_offered_when_vault_degraded_one_failing():
    records = _r7_case("1/20 not synced: cosign-public-key", "degraded", False)
    assert not any(item["key"] == "r7" for item in _propose_r7(records))


def test_r7_not_offered_when_vault_seal_missing():
    records = _r7_case("1/20 not synced: cosign-public-key", include_vault=False)
    assert not any(item["key"] == "r7" for item in _propose_r7(records))


def test_r7_not_offered_on_unparseable_evidence():
    records = _r7_case("cosign-public-key not synced")
    assert not any(item["key"] == "r7" for item in _propose_r7(records))


def test_r7_not_offered_on_first_sealed_cycle():
    records = _r7_case("1/20 not synced: cosign-public-key", sealed=True)
    assert not any(item["key"] == "r7" for item in _propose_r7(records))


def test_r7_offered_when_only_cosign_fails():
    records = _r7_case("1/20 not synced: cosign-public-key")
    proposal = next(item for item in _propose_r7(records) if item["key"] == "r7")
    assert "unsealed" in proposal["evidence"]


def test_r7_offered_when_every_group_reports_only_cosign():
    records = _r7_case("1/8 not synced: cosign-public-key; 1/20 not synced: cosign-public-key")
    assert any(item["key"] == "r7" for item in _propose_r7(records))


@pytest.mark.parametrize("evidence", [
    "1/20 not synced: cosign-public-key; 19/20 not synced: a, b",
    "Ready=False; 1/20 not synced: cosign-public-key",
    "2/20 not synced: cosign-public-key, ghcr-pull-secret",
    "2/20 not synced: cosign-public-key",
    "1/20 not synced: my-cosign-public-key-backup",
])
def test_r7_rejects_other_or_malformed_evidence_groups(evidence):
    assert not any(item["key"] == "r7" for item in _propose_r7(_r7_case(evidence)))


def test_r7_not_offered_when_vault_seal_has_no_pods():
    records = _r7_case("1/20 not synced: cosign-public-key")
    vault = next(item for item in records if item["sensor"] == "vault_seal")
    vault["data"] = {"pods": []}
    assert not any(item["key"] == "r7" for item in _propose_r7(records))


def test_r7_approve_refused_when_vault_seals(monkeypatch):
    records = _r7_case("1/20 not synced: cosign-public-key")
    current = state([["eso"], ["eso"]])
    proposal = next(item for item in repairs.propose(records, current) if item["key"] == "r7")
    monkeypatch.setattr(repairs, "_git_revision", lambda *_: proposal["hermes_revision"])
    now_sealed = _r7_case("1/20 not synced: cosign-public-key", "degraded", True)
    result = repairs.approve(proposal["action_id"], current, now_sealed, lambda *_: (0, ""))
    assert result["outcome"] == "refused: precondition no longer holds"


def test_r7_digest_covers_vault_seal():
    healthy = _r7_case("1/20 not synced: cosign-public-key")
    sealed = _r7_case("1/20 not synced: cosign-public-key", "healthy", True)
    assert repairs._records_digest(healthy, repairs.REPAIRS["r7"]["reads"]) != \
        repairs._records_digest(sealed, repairs.REPAIRS["r7"]["reads"])


def test_r7_does_not_fire_for_one_cycle_or_other_eso_evidence():
    records = [record("eso", "degraded", "1/8 not synced: cosign-public-key")]
    assert not any(item["key"] == "r7" for item in repairs.propose(records, state([["eso"]])))
    other = [record("eso", "degraded", "1/8 not synced: grafana-admin")]
    assert not any(item["key"] == "r7" for item in repairs.propose(other, state([["eso"], ["eso"]])))


def test_r5_auto_guard_is_opt_in_and_runs_once():
    current, calls = state(), []
    assert repairs.auto_remediate_kine(r5_records(), current, lambda *args: calls.append(args), False) is None
    proposal = repairs.propose(r5_records(), current)[0]
    outcome = repairs.auto_remediate_kine(r5_records(), current,
                                          lambda *args: calls.append(args) or (0, "paused"), True)
    assert outcome["outcome"] == "executed" and outcome["automatic"] is True
    assert calls[-1][0][-1] == "--replicas=0"
    assert proposal["action_id"] not in current["pending_repairs"]
    assert repairs.auto_remediate_kine(r5_records(), current, lambda *_: (0, ""), True) is None


def test_approve_refuses_when_precondition_no_longer_holds():
    current = state()
    proposal = repairs.propose(r2_records(), current)[0]
    calls = []
    outcome = repairs.approve(proposal["action_id"], current,
                              [record("reachability", "healthy", "healthy"),
                               record("node_pressure", "healthy", "healthy")],
                              lambda *args: calls.append(args))
    assert outcome["outcome"] == "refused: precondition no longer holds"
    assert not calls


def test_approve_refuses_unknown_or_non_allowlist_action():
    current = state()
    assert repairs.approve("bogus", current, [], lambda *_: (0, ""))["outcome"].startswith("refused")
    current["pending_repairs"] = {"bad": {"key": "not-r", "action_id": "bad"}}
    assert repairs.approve("bad", current, [], lambda *_: (0, ""))["outcome"] == "refused: action is not allowlisted"


def test_approve_runs_lever_and_records_audit():
    current = state()
    proposed_records = r2_records()
    proposal = repairs.propose(proposed_records, current)[0]
    calls = []

    def runner(argv, env, cwd):
        calls.append((argv, env, cwd))
        return 0, "done"

    outcome = repairs.approve(proposal["action_id"], current, next_cycle(proposed_records), runner)
    assert outcome["outcome"] == "executed"
    assert calls == [(["launchctl", "kickstart", "-k", f"gui/{os.getuid()}/com.k3d-manager.prometheus-auth-proxy"], {}, None)]
    assert current["repair_audit"][0]["action_id"] == proposal["action_id"]
    assert current["repairs_attempted_this_incident"] == ["r2"]


def test_r4_degrades_to_skipped_on_permission_error(monkeypatch):
    monkeypatch.setattr(repairs, "_keychain_secret", lambda service: "token")
    current = state()
    proposed_records = r4_records()
    proposal = repairs.propose(proposed_records, current)[0]
    outcome = repairs.approve(proposal["action_id"], current, next_cycle(proposed_records),
                              lambda *_: (1, "Resource not accessible by personal access token"))
    assert outcome["outcome"] == "skipped: token lacks actions:write"


def test_r4_refuses_when_hermes_token_missing_no_ambient_auth(monkeypatch):
    monkeypatch.setattr(repairs, "_keychain_secret", lambda service: "")
    current = state()
    proposed_records = r4_records()
    proposal = repairs.propose(proposed_records, current)[0]
    calls = []
    outcome = repairs.approve(proposal["action_id"], current, next_cycle(proposed_records),
                              lambda *a: calls.append(a) or (0, ""))
    assert outcome["outcome"] == "skipped: hermes GitHub token unavailable"
    assert not calls
    assert "r4" not in current.get("repairs_attempted_this_incident", [])


def test_r4_business_logic_403_is_not_misclassified_as_missing_scope(monkeypatch):
    monkeypatch.setattr(repairs, "_keychain_secret", lambda service: "token")
    current = state()
    proposed_records = r4_records()
    proposal = repairs.propose(proposed_records, current)[0]
    outcome = repairs.approve(proposal["action_id"], current, next_cycle(proposed_records),
                              lambda *_: (1, "This workflow run cannot be retried (HTTP 403)"))
    assert outcome["outcome"] == "failed"


def test_approve_refuses_second_run_of_the_same_action_already_attempted():
    current = state()
    proposed_records = r2_records()
    proposal = repairs.propose(proposed_records, current)[0]
    assert repairs.approve(proposal["action_id"], current, next_cycle(proposed_records),
                           lambda *_: (0, "done"))["outcome"] == "executed"
    current["pending_repairs"][proposal["action_id"]] = proposal
    outcome = repairs.approve(proposal["action_id"], current, r2_records(), lambda *_: (0, "done"))
    assert outcome["outcome"] == "refused: repair already attempted this incident"


def test_propose_is_idempotent_per_condition():
    current = state()
    first = repairs.propose(r2_records(), current)
    second = repairs.propose(r2_records(), current)
    assert first[0]["action_id"] == second[0]["action_id"]
    assert list(current["pending_repairs"]) == [first[0]["action_id"]]


def test_r4_precondition_requires_repo_to_avoid_keyerror():
    records = [record("ci", "degraded", data={"run_id": 123, "conclusion": "timed_out"})]
    assert repairs.propose(records, state()) == []


def test_approve_pops_pending_proposal():
    current = state()
    proposed_records = r2_records()
    proposal = repairs.propose(proposed_records, current)[0]
    assert proposal["action_id"] in current["pending_repairs"]
    repairs.approve(proposal["action_id"], current, next_cycle(proposed_records), lambda *_: (0, "done"))
    assert proposal["action_id"] not in current["pending_repairs"]


def test_no_repair_runs_in_poll_path():
    current = state()
    proposals = repairs.propose(r2_records(), current)
    assert proposals and "repair_audit" not in current


def test_r4_command_uses_keychain_pat(monkeypatch):
    monkeypatch.setattr(repairs, "_keychain_secret",
                        lambda service: "pat-token" if service == repairs.GITHUB_SERVICE else "")

    _argv, env = repairs._r4_command(r4_records())

    assert env == {"GH_TOKEN": "pat-token"}


def test_blind_webhook_all_none_still_reads_as_webhook_down():
    from hermes.sensors import data_layer, eso
    unreachable = "cluster unreachable (kube context 'ubuntu-hostinger' unusable)"
    payload = {"services": [{"name": name, "ok": None, "detail": unreachable}
                            for name in ("Frontend", "ESO ExternalSecrets", "Hub ESO ExternalSecrets", "Data layer")]}
    fetch = lambda _url, _headers: payload
    current = {}
    records = [eso(fetch, current, token="x"), data_layer(fetch, current, token="x")]
    assert records[1]["status"] == "unknown"
    assert "source unavailable" in records[1]["evidence"]
    assert repairs._unknown_webhook(records)


def test_every_data_layer_source_cause_still_reads_as_webhook_down():
    from hermes.sensors import data_layer
    eso_down = {"sensor": "eso", "status": "unknown", "evidence": "ESO status source unavailable"}

    def raises(*_args):
        raise TimeoutError()

    fetches = [lambda *_: {"services": []},
               lambda *_: {"services": [{"name": "Frontend", "ok": None}]},
               raises]
    for fetch in fetches:
        assert repairs._unknown_webhook([eso_down, data_layer(fetch, {}, token="x")])
    absent = data_layer(lambda *_: {"services": [{"name": "Frontend", "ok": True}]}, {}, token="x")
    assert not repairs._unknown_webhook([eso_down, absent])


def test_data_layer_none_is_healthy_only_when_not_deployed():
    from hermes.sensors import data_layer

    def fetch_with(detail):
        payload = {"services": [{"name": "Frontend", "ok": True, "detail": "HTTP 200"},
                                {"name": "Data layer", "ok": None, "detail": detail}]}
        return lambda _url, _headers: payload

    absent = "not deployed (namespace shopping-cart-data absent on ubuntu-hostinger)"
    assert data_layer(fetch_with(absent), {}, token="x")["status"] == "healthy"
    ungraded = data_layer(fetch_with("cluster unreachable (kube context unusable)"), {}, token="x")
    assert ungraded["status"] == "unknown"
    assert "source unavailable" not in ungraded["evidence"]


def test_r5_approval_survives_kine_counters_moving_between_cycles(monkeypatch):
    monkeypatch.setattr(repairs, "_git_revision", lambda ref: "code-revision" if ref == "HEAD" else "")
    monkeypatch.setattr(repairs, "_hub_kubeconfig_present", lambda: True, raising=False)
    current = state()
    proposal = repairs.propose(r5_records(), current)[0]
    assert proposal["key"] == "r5"
    later = next_cycle(r5_records())
    later[0]["data"]["state_db_bytes"] += 4096
    later[0]["data"]["slow_sql_count"] += 3
    calls = []
    outcome = repairs.approve(proposal["action_id"], copy.deepcopy(current), later,
                              lambda *args: calls.append(args) or (0, "done"))
    assert outcome["outcome"] != "refused: sensor records changed since proposal"
    assert len(calls) == 1
    flipped = next_cycle(r5_records())
    flipped[0]["data"]["compaction_recent"] = True
    calls = []
    outcome = repairs.approve(proposal["action_id"], copy.deepcopy(current), flipped,
                              lambda *args: calls.append(args) or (0, "done"))
    assert outcome["outcome"] == "refused: sensor records changed since proposal"
    assert calls == []


def test_approve_refuses_the_same_command_under_another_action_id_after_it_ran():
    current = state()
    proposed_records = r2_records()
    proposal = repairs.propose(proposed_records, current)[0]
    assert repairs.approve(proposal["action_id"], current, next_cycle(proposed_records),
                           lambda *_: (0, "done"))["outcome"] == "executed"
    current["pending_repairs"]["r2-stale"] = {**proposal, "action_id": "r2-stale"}
    outcome = repairs.approve("r2-stale", current, r2_records(), lambda *_: (0, "done"))
    assert outcome["outcome"] == "refused: repair already attempted this incident"
