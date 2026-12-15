"""Shared harness for the repair-offer tests: it drives the real `_poll_cycle` in its real order.

One poll samples (stubbed sensors), correlates, builds offers, posts (stubbed Slack transport) and
then drains presses. Nothing here posts, flushes or drains on its own, so a missing step in
`_poll_cycle` shows as a failing test.
"""
import contextlib
import importlib.machinery
import importlib.util
import io
import json
import sys
from datetime import datetime, timedelta, timezone
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT / "scripts" / "lib"))

from hermes import audit, docs_drift, repairs  # noqa: E402

loader = importlib.machinery.SourceFileLoader("k3dm_hermes_offers", str(ROOT / "bin" / "k3dm-hermes"))
spec = importlib.util.spec_from_loader("k3dm_hermes_offers", loader)
hermes = importlib.util.module_from_spec(spec)
loader.exec_module(hermes)

SENSORS = ("eso", "argocd", "values_branch", "reachability", "node_pressure", "data_layer",
           "hostnet_drift", "vault_seal", "superseded_jobs", "kine", "vectordb", "alert_delivery",
           "slack_app_config", "slack_relay_reachable", "ci", "app_health")
GIB = 1024 * 1024 * 1024
DRIFT_A = {"drifted": [{"namespace": "monitoring", "pod": "node-exporter-a", "pod_ip": "10.0.0.1",
                        "node_ip": "10.0.0.9", "owner_kind": "DaemonSet"}]}
DRIFT_B = {"drifted": [{"namespace": "monitoring", "pod": "node-exporter-b", "pod_ip": "10.0.0.2",
                        "node_ip": "10.0.0.9", "owner_kind": "DaemonSet"}]}
CI_RUN_7 = {"repo": "owner/repo", "run_id": 7, "conclusion": "timed_out"}
CI_RUN_8 = {"repo": "owner/repo", "run_id": 8, "conclusion": "timed_out"}
CI_FAILED = {"repo": "owner/repo", "run_id": 9, "conclusion": "failure"}
UNSEALED = {"pods": [{"name": "vault-0", "sealed": False, "initialized": True, "active": True}]}
SEALED = {"pods": [{"name": "vault-0", "sealed": True, "initialized": True, "active": False}]}
ESO_BAD = "1/20 not synced: cosign-public-key"
# key: readings that make the repair due on their own, and the polls it takes to be offered
ALONE = {
    "r2": ([("reachability", "degraded", {"verdict": "single-service",
                                          "failed_hosts": ["prometheus.3ai-talk.org"]}),
            ("node_pressure", "healthy", {"problems": [], "unreadable": []}),
            ("data_layer", "healthy", {})], 1),
    "r3": ([("reachability", "degraded", {"verdict": "edge-down", "failed_hosts": ["a.example.test"]})], 2),
    "r5": ([("kine", "degraded", {"state_db_bytes": 9 * GIB, "slow_sql_count": 0, "compaction_recent": True,
                                  "compaction_failed": False, "stale_acg_registration": True})], 1),
    "r6": ([("kine", "degraded", {"compaction_failed": True})], 1),
    "r7": ([("eso", "degraded", {}, ESO_BAD), ("vault_seal", "healthy", UNSEALED)], 2),
    "r8": ([("hostnet_drift", "degraded", DRIFT_A)], 1),
    "r9": ([("values_branch", "degraded", {"expected": "deploy/hub",
                                           "stale": [{"app": "sample-app", "revision": "main"}]})], 1),
    "r10": ([("superseded_jobs", "degraded", {"context": "ctx",
                                              "jobs": [{"namespace": "monitoring", "name": "job-1"}]})], 1),
}


class World:
    def __init__(self, monkeypatch, tmp_path, drain_mode="url"):
        self.monkeypatch = monkeypatch
        self.path = tmp_path / "state.json"
        self.readings = {}
        self.runs = []
        self.run_rc = 0
        self.posts = []
        self.fail_next = []
        self.fail_when = None
        self.queue = []
        self.outcomes = []
        self.stale_revision = {"HEAD": "rev-a", "refs/remotes/origin/deploy/hub": "deploy-a"}
        self.now = datetime(2026, 12, 12, 0, 0, 0, tzinfo=timezone.utc)
        if drain_mode == "unset":
            monkeypatch.delenv("K3DM_HERMES_APPROVAL_DRAIN_URL", raising=False)
        else:
            monkeypatch.setenv("K3DM_HERMES_APPROVAL_DRAIN_URL", "https://drain")
        for name in SENSORS:
            monkeypatch.setattr(hermes, name, lambda *a, __n=name, **kw: self.record(__n))
        monkeypatch.setattr(hermes, "_keychain_secret", lambda service: (
            "" if drain_mode == "nosecret" and service == hermes.APPROVAL_DRAIN_SERVICE else "tok"))
        monkeypatch.setattr(repairs, "_keychain_secret", lambda *_: "stub-credential")
        for name in ("_refresh_index", "_publish_status", "_push_kine_metrics", "_push_public_endpoints", "_publish_health_metrics",
                     "_publish_disk_metrics", "_publish_orbstack_metrics", "_orbstack_notice",
                     "_publish_cni_ipam_metrics", "_publish_pr_checks", "_publish_inventory",
                     "_schedule_e2e", "_write_heartbeat_marker", "_slack_config_notification",
                     "_status_notification", "_file_app_health_bugs"):
            monkeypatch.setattr(hermes, name, lambda *a, **k: None)
        monkeypatch.setattr(hermes, "_status_due", lambda *a: False)
        monkeypatch.setattr(hermes, "token_expiry_advisory", lambda *a, **k: None)
        monkeypatch.setattr(audit, "monthly_audit_advisory", lambda *a, **k: None)
        monkeypatch.setattr(docs_drift, "weekly_docs_drift_advisory", lambda *a, **k: "off")
        monkeypatch.setattr(hermes.pager, "health_events", lambda *a: [])
        monkeypatch.setattr(hermes.pager, "security_events", lambda *a: [])
        monkeypatch.setattr(hermes.pager, "job_events", lambda *a: [])
        monkeypatch.setattr(hermes, "_page", lambda *a: [])
        monkeypatch.setattr(hermes, "_slack_config_store", lambda: None)
        monkeypatch.setattr(hermes, "post_interactive", lambda _r, text, blocks: self.post("interactive", text, blocks))
        monkeypatch.setattr(hermes, "post_summary", lambda _r, text: self.post("summary", text, None))
        monkeypatch.setattr(hermes, "_repair_runner",
                            lambda argv, env, cwd: self.runs.append(argv) or (self.run_rc, "out"))
        monkeypatch.setattr(hermes, "fetch_approvals", self.fetch)
        monkeypatch.setattr(hermes, "delete_approval", lambda *_: True)
        monkeypatch.setattr(repairs, "_git_revision", lambda ref: self.stale_revision[ref])
        monkeypatch.setattr(repairs, "_utc_now", lambda: self.now)
        stamp = lambda: self.now.isoformat().replace("+00:00", "Z")  # noqa: E731
        monkeypatch.setattr(repairs, "timestamp", stamp)
        monkeypatch.setattr(hermes, "timestamp", stamp)
        self.cycle_calls = 0
        self.before_cycle = {}
        run_cycle = hermes._run_cycle

        def counted(*a, **k):
            self.cycle_calls += 1
            if self.cycle_calls in self.before_cycle:
                self.before_cycle[self.cycle_calls]()
            return run_cycle(*a, **k)
        monkeypatch.setattr(hermes, "_run_cycle", counted)
        drain = hermes._drain_approvals
        monkeypatch.setattr(hermes, "_drain_approvals", lambda *a: self.outcomes.extend(drain(*a)) or [])
        self.set("data_layer", "healthy")

    def record(self, name):
        status, evidence, data = self.readings.get(name, ("healthy", "ok", {}))
        return {"sensor": name, "status": status, "evidence": evidence,
                "sampled_at": "2026-12-12T00:00:00Z", "data": data}

    def set(self, name, status, evidence="x", data=None):
        self.readings[name] = (status, evidence, data if data is not None else {})

    def apply(self, readings):
        for item in readings:
            self.set(item[0], item[1], item[3] if len(item) > 3 else "x", item[2])

    def fetch(self, *_):
        items, self.queue = self.queue, []
        return items

    def post(self, kind, text, blocks):
        ok = self.fail_next.pop(0) if self.fail_next else True
        if self.fail_when is not None and self.fail_when(kind, text):
            ok = False
        self.posts.append({"kind": kind, "text": text, "blocks": blocks, "ok": ok})
        return ok

    def poll(self, state, minutes=5):
        """One real `_poll_cycle`; returns the posts it made."""
        self.now += timedelta(minutes=minutes)
        before = len(self.posts)
        self.outcomes = []
        self.cycle_calls = 0
        with contextlib.redirect_stdout(io.StringIO()):
            hermes._poll_cycle(state, self.path, now=1000.0, status_runner=None)
        return self.posts[before:]

    def polls(self, state, count, minutes=5):
        return [self.poll(state, minutes) for _ in range(count)]

    def press(self, action_id, nonce):
        self.queue.append({"action_id": action_id, "nonce": nonce, "approved_by": "UAPPROVER1"})

    def pending(self, state, key):
        return next(item for item in state["pending_repairs"].values() if item["key"] == key)

    def has(self, state, key):
        return any(item["key"] == key for item in state["pending_repairs"].values())

    def delivered(self, posts=None):
        return [post for post in (self.posts if posts is None else posts) if post["ok"]]

    def buttons(self, post):
        found = {}
        for block in post["blocks"] or []:
            if block.get("type") == "actions":
                found[block["block_id"]] = block["elements"][0]["value"].split("|")[1]
        return found

    def card_posts(self, posts=None):
        return [post for post in self.delivered(posts) if post["kind"] == "interactive"]

    def outcome_of(self, action_id):
        return next((item["outcome"] for item in self.outcomes if item["action_id"] == action_id), None)

    def expire_clock(self, **delta):
        self.now += timedelta(**delta)


def incident(world, state):
    world.set("hostnet_drift", "degraded", "2 pods", DRIFT_A)
    world.set("ci", "degraded", "red", CI_FAILED)
    return world.poll(state)


def dump(value):
    return json.dumps(value, sort_keys=True)
