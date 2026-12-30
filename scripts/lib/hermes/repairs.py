"""Hermes Phase 2: closed repair allowlist with human-approved execution.

No repair runs outside approve(); the poll cycle only proposes. See
docs/architecture/hermes-phase2-repair-scope.md. Phase 3 (cooldowns, budgets,
durable audit, auto-verification) is NOT implemented and needs its own scope doc.
"""

import hashlib
import json
import os
import re
import secrets
from datetime import datetime, timedelta, timezone
from pathlib import Path
import shlex
import subprocess

from hermes.records import timestamp
from hermes.sensors import GITHUB_SERVICE, _keychain_secret

ROOT = Path(__file__).resolve().parents[3]
WEBHOOK_LABEL = "com.k3d-manager.webhook"
HUB_K3S_CONTAINER = "k3d-k3d-cluster-server-0"
# Public host -> the launchd label listening on cloudflared's ingress port.
# prometheus.3ai-talk.org enters at :19090 on the auth proxy
# (com.k3d-manager.prometheus-auth-proxy); that proxy forwards to the backend
# port-forward on :19091. The other public hosts are served by different
# mechanisms (argocd via port-forward-wrapper.sh, keycloak/grafana/frontend by
# their own services), and alertmanager's ingress (:9093) does not match its
# PF listen port (:19093), so R2 is not proposable for them.
PORT_FORWARD_LABELS = {
    "prometheus.3ai-talk.org": "com.k3d-manager.prometheus-auth-proxy",
}
R10_NAMESPACES = ("identity", "monitoring", "cicd")
R10_NAME = re.compile(r"[a-z0-9]([-a-z0-9]*[a-z0-9])?")
PROPOSAL_TTL = timedelta(minutes=30)
KINE_DB_LARGE = 8 * 1024 * 1024 * 1024
HIGH_IMPACT = frozenset(("r5", "r6", "r9", "r10"))
HIGH_IMPACT_MAX_OFFER_AGE = timedelta(hours=12)
STANDALONE = frozenset(("r2", "r3", "r5", "r6", "r7", "r8", "r9", "r10"))
FAULT_SENSORS = {"r1": ("eso", "data_layer"), "r2": ("reachability",), "r3": ("reachability",), "r4": ("ci",),
                 "r5": ("kine",), "r6": ("kine",), "r7": ("eso",), "r8": ("hostnet_drift",),
                 "r9": ("values_branch",), "r10": ("superseded_jobs",)}
UNFIXED_AFTER = timedelta(minutes=15)


def _git_revision(ref):
    """Resolve a commit from this Hermes checkout without fetching."""
    try:
        result = subprocess.run(["git", "-C", str(ROOT), "rev-parse", "--verify", "--quiet",
                                 f"{ref}^{{commit}}"], capture_output=True, text=True,
                                check=False, timeout=10)
    except (OSError, subprocess.SubprocessError):
        return ""
    return result.stdout.strip() if result.returncode == 0 else ""


def _utc_now():
    return datetime.now(timezone.utc)


def _parse_utc(value):
    return datetime.fromisoformat(value.replace("Z", "+00:00"))


def _expired(proposal):
    try:
        return _utc_now() > _parse_utc(proposal.get("expires_at", ""))
    except (TypeError, ValueError):
        return True


VOLATILE_DATA_FIELDS = {
    "kine": frozenset(("last_compaction_ts", "state_db_bytes", "slow_sql_count")),
    "reachability": frozenset(("hosts",)),
    "values_branch": frozenset(("checked", "tracking_head", "stale_apps")),
    "node_pressure": frozenset(("unreadable",)),
    "superseded_jobs": frozenset(("unreadable",)),
}
VOLATILE_ITEM_FIELDS = {("vault_seal", "pods"): frozenset(("active",)),
                        ("superseded_jobs", "jobs"): frozenset(("failed_at",))}


def _stable(sensor, data):
    """The part of a reading that identifies the fault: no counts, ages, timestamps or ordering."""
    kept = {}
    for key, value in data.items():
        if key in VOLATILE_DATA_FIELDS.get(sensor, frozenset()):
            continue
        if isinstance(value, list):
            drop = VOLATILE_ITEM_FIELDS.get((sensor, key), frozenset())
            value = sorted(({k: v for k, v in item.items() if k not in drop} if isinstance(item, dict) else item
                            for item in value), key=lambda item: json.dumps(item, sort_keys=True))
        kept[key] = value
    return kept


def _facts(sensor, item):
    """What a precondition tests in a counter or in free text that _stable drops: only whether it is true."""
    data, evidence = item.get("data") or {}, item.get("evidence") or ""
    if sensor == "kine":
        return {"slow_sql": data.get("slow_sql_count", 0) > 0, "db_large": data.get("state_db_bytes", 0) >= KINE_DB_LARGE}
    if sensor == "eso":
        parts = _parse_eso_evidence(evidence)
        return {"cosign_missing": bool(parts) and all(names == ["cosign-public-key"] for _, _, names in parts),
                "few_unsynced": bool(parts) and all(count == 1 for count, _, _ in parts)}
    if sensor == "reachability":
        return {"redirect_loop": _has_redirect_loop(item)}
    return {}


def _has_redirect_loop(item):
    return any(isinstance(row, dict) and row.get("healthy") is False and row.get("answer") == "redirect-loop"
               for row in (item.get("data", {}).get("hosts", []) if isinstance(item.get("data"), dict) else []))


def _records_digest(records, reads):
    selected = {}
    for item in records:
        sensor = item.get("sensor")
        if sensor not in reads:
            continue
        selected[sensor] = {"sensor": sensor, "status": item.get("status"),
                            "data": _stable(sensor, item.get("data") or {}), "facts": _facts(sensor, item)}
    encoded = json.dumps(selected, sort_keys=True, separators=(",", ":"), ensure_ascii=True)
    return hashlib.sha256(encoded.encode()).hexdigest()


def _rec(records, name):
    for item in records:
        if item.get("sensor") == name:
            return item
    return None


def _status(records, name):
    item = _rec(records, name)
    return item["status"] if item else "unknown"


def _sustained(history, predicate, cycles):
    """True if `predicate(cycle_degraded_list)` held for the last `cycles` cycles."""
    window = history[-cycles:]
    return len(window) >= cycles and all(predicate(cycle) for cycle in window)


def _unknown_webhook(records):
    eso = _rec(records, "eso")
    data = _rec(records, "data_layer")
    return (_status(records, "eso") == "unknown" and
            _status(records, "data_layer") == "unknown" and
            (eso or {}).get("data", {}).get("webhook_answers") is not True and
            (data or {}).get("data", {}).get("webhook_answers") is not True and
            "source unavailable" in (eso or {}).get("evidence", "").lower() and
            "source unavailable" in (data or {}).get("evidence", "").lower())


def _r1_precondition(records, _history, state):
    return _unknown_webhook(records) and state.get("repair_debounce", {}).get("r1", 0) > 1


def _r2_label(records):
    reachability = _rec(records, "reachability") or {}
    hosts = reachability.get("data", {}).get("failed_hosts", [])
    labels = {PORT_FORWARD_LABELS[host] for host in hosts if host in PORT_FORWARD_LABELS}
    return next(iter(labels)) if len(hosts) == 1 and len(labels) == 1 else ""


def _r2_precondition(records, _history, _state):
    reachability = _rec(records, "reachability") or {}
    return (not _has_redirect_loop(reachability) and _status(records, "reachability") == "degraded" and
            reachability.get("data", {}).get("verdict") == "single-service" and
            _status(records, "node_pressure") == "healthy" and
            _status(records, "data_layer") == "healthy" and bool(_r2_label(records)))


def _r3_precondition(records, history, _state):
    reachability = _rec(records, "reachability") or {}
    return (not _has_redirect_loop(reachability) and _status(records, "reachability") == "degraded" and
            reachability.get("data", {}).get("verdict") == "edge-down" and
            _sustained(history, lambda cycle: "reachability" in cycle, 2))


def _r4_precondition(records, _history, _state):
    ci = _rec(records, "ci") or {}
    data = ci.get("data", {})
    return (_status(records, "ci") == "degraded" and
            bool(data.get("run_id")) and bool(data.get("repo")) and
            data.get("conclusion") in ("timed_out", "cancelled", "stuck"))


def _r5_precondition(records, _history, _state):
    kine = _rec(records, "kine") or {}
    data = kine.get("data", {})
    return (_status(records, "kine") == "degraded" and
            data.get("stale_acg_registration") is True and
            data.get("state_db_bytes", 0) >= KINE_DB_LARGE)


def _r1_command(_records):
    return ["make", "restart-webhook"], {}


def _r2_command(records):
    # kickstart takes a service target (gui/<uid>/<label>); a bare label is rejected.
    return ["launchctl", "kickstart", "-k", f"gui/{os.getuid()}/{_r2_label(records)}"], {}


def _r3_command(_records):
    # The private provider lever is not dispatcher-routable; this public wrapper
    # calls only _hostinger_refresh_access_layer for the Hostinger provider.
    return ["scripts/k3d-manager", "refresh_access_layer"], {}


def _r4_command(records):
    data = (_rec(records, "ci") or {}).get("data", {})
    token = _keychain_secret(GITHUB_SERVICE)
    return (["gh", "api", "--method", "POST",
             f"/repos/{data['repo']}/actions/runs/{data['run_id']}/rerun-failed-jobs"],
            {"GH_TOKEN": token})


def _r5_command(_records):
    return (["kubectl", "--context", "k3d-k3d-cluster", "-n", "cicd", "scale",
             "statefulset/argocd-application-controller", "--replicas=0"], {})


def _compaction_stalled(data):
    """True when Kine reports compaction failing or not progressing under load."""
    return (data.get("compaction_failed") is True or
            (data.get("slow_sql_count", 0) > 0 and
             data.get("compaction_recent") is False))


def _r6_precondition(records, _history, _state):
    kine = _rec(records, "kine") or {}
    return (_status(records, "kine") == "degraded" and
            _compaction_stalled(kine.get("data", {})))


def _r6_command(_records):
    return (["docker", "restart", HUB_K3S_CONTAINER], {})


def _r7_precondition(records, history, _state):
    eso = _rec(records, "eso") or {}
    vault = _rec(records, "vault_seal")
    vault_status = vault.get("status") if vault else "healthy"
    parts = _parse_eso_evidence(eso.get("evidence", ""))
    pods = (vault or {}).get("data", {}).get("pods", [])
    return (_status(records, "eso") == "degraded" and
            bool(parts) and all(count == 1 and names == ["cosign-public-key"] for count, _, names in parts) and
            vault is not None and vault_status == "healthy" and
            bool(pods) and all(pod.get("sealed") is False for pod in pods) and
            _sustained(history, lambda cycle: "eso" in cycle, 2))


def _r7_command(_records):
    return (["make", "signing-restore"], {})


def _parse_eso_evidence(evidence):
    """Parse every semicolon separated ESO failure group, rejecting unknown shapes."""
    parts = []
    for raw in str(evidence or "").split(";"):
        part = raw.strip()
        if not part:
            continue
        match = re.fullmatch(r"(\d+)/(\d+) not synced: (.+)", part)
        if not match:
            return None
        names = [name.strip() for name in match.group(3).split(",")]
        if not names or any(not name for name in names):
            return None
        parts.append((int(match.group(1)), int(match.group(2)), names))
    return parts or None


def _r8_precondition(records, _history, _state):
    drift = _rec(records, "hostnet_drift") or {}
    return (_status(records, "hostnet_drift") == "degraded" and
            any(item.get("owner_kind") == "DaemonSet"
                for item in drift.get("data", {}).get("drifted", [])))


def _r8_command(_records):
    return (["bin/k3dm-hostnet-drift", "--fix"], {})


def _r9_precondition(records, _history, _state):
    item = _rec(records, "values_branch") or {}
    expected = item.get("data", {}).get("expected", "")
    return (_status(records, "values_branch") == "degraded" and
            bool(item.get("data", {}).get("stale")) and expected == "deploy/hub")


def _r9_command(records):
    return (["./scripts/k3d-manager", "deploy_argocd_applicationsets", "--confirm"],
            {"K3D_MANAGER_BRANCH": "deploy/hub"})


def _r10_targets(records):
    item = _rec(records, "superseded_jobs") or {}
    data = item.get("data", {})
    context = data.get("context")
    for namespace in sorted(R10_NAMESPACES):
        names = sorted({job.get("name") for job in data.get("jobs", [])
                        if isinstance(job, dict) and job.get("namespace") == namespace
                        and isinstance(job.get("name"), str)
                        and len(job["name"]) <= 63
                        and R10_NAME.fullmatch(job["name"])})
        if names and context:
            return context, namespace, names
    return None


def _r10_precondition(records, _history, _state):
    return _status(records, "superseded_jobs") == "degraded" and _r10_targets(records) is not None


def _r10_command(records):
    context, namespace, names = _r10_targets(records)
    return (["kubectl", "--context", context, "-n", namespace, "delete", "job", "--wait=false", "--", *names], {})


REPAIRS = {
    "r1": {"key": "r1", "name": "Restart webhook", "precondition": _r1_precondition,
           "build_command": _r1_command, "cwd": ROOT,
           "reads": ("eso", "data_layer"),
           "blast_radius": "one local webhook LaunchAgent", "reversible": True,
           "needs_scope": None},
    "r2": {"key": "r2", "name": "Kick zombie port-forward", "precondition": _r2_precondition,
           "build_command": _r2_command, "cwd": None,
           "reads": ("reachability", "node_pressure", "data_layer"),
           "blast_radius": "one local port-forward LaunchAgent", "reversible": True,
           "needs_scope": None},
    "r3": {"key": "r3", "name": "Refresh Hostinger edge access layer", "precondition": _r3_precondition,
           "build_command": _r3_command, "cwd": ROOT,
           "reads": ("reachability",),
           "blast_radius": "local edge and port-forward access layer", "reversible": True,
           "needs_scope": None},
    "r4": {"key": "r4", "name": "Rerun transient CI jobs", "precondition": _r4_precondition,
           "build_command": _r4_command, "cwd": None,
           "reads": ("ci",),
           "blast_radius": "one GitHub Actions run re-execution", "reversible": True,
           "needs_scope": "actions:write"},
    "r5": {"key": "r5", "name": "Quarantine stale ACG reconciliation", "precondition": _r5_precondition,
           "build_command": _r5_command, "cwd": None,
           "reads": ("kine",),
           "blast_radius": "hub ArgoCD application controller; GitOps reconciliation pauses", "reversible": True,
           "needs_scope": "local hub kubeconfig"},
    # Proposal-only on purpose. The 2026-09-11 incident established that pausing
    # the ArgoCD controller (R5) relieves Kine pressure but does NOT revive a
    # stalled compaction goroutine -- only restarting the K3s server did. R5 is
    # therefore the wrong lever for a stall, and this one is never auto-executed:
    # restarting the control plane is a human decision.
    "r6": {"key": "r6", "name": "Restart hub K3s server to revive stalled Kine compaction",
           "precondition": _r6_precondition, "build_command": _r6_command, "cwd": None,
           "reads": ("kine",),
           "blast_radius": "hub control plane restarts; brief apiserver outage", "reversible": False,
           "needs_scope": "local docker socket"},
    "r7": {"key": "r7", "name": "Restore cosign signing key and ESO grant",
           "precondition": _r7_precondition, "build_command": _r7_command, "cwd": ROOT,
           "reads": ("eso", "vault_seal"),
           "blast_radius": "Vault secret/cosign/signing, cosign-verify policy, ESO role grant, one ExternalSecret resync",
           "reversible": True, "needs_scope": "macOS Keychain (k3d-manager-signing), local hub kubeconfig"},
    "r8": {"key": "r8", "name": "Recycle drifted host-network DaemonSet pods",
           "precondition": _r8_precondition, "build_command": _r8_command, "cwd": ROOT,
           "reads": ("hostnet_drift",),
           "blast_radius": "DaemonSet pods on stale node IPs are recreated", "reversible": True,
           "needs_scope": "local hub kubeconfig"},
    "r9": {"key": "r9", "name": "Reapply ApplicationSets pinned to deploy/hub",
           "precondition": _r9_precondition, "build_command": _r9_command, "cwd": ROOT,
           "reads": ("values_branch",),
           "blast_radius": "every k3d-manager-sourced Application on the hub and app cluster re-targets deploy/hub and syncs",
           "reversible": False, "needs_scope": "local hub kubeconfig"},
    "r10": {"key": "r10", "name": "Delete failed Jobs superseded by a newer CronJob spec",
            "precondition": _r10_precondition, "build_command": _r10_command, "cwd": None,
            "reads": ("superseded_jobs",),
            "blast_radius": "named failed Job objects (and their finished pods) in one allowlisted namespace; CronJobs untouched",
            "reversible": False, "needs_scope": "local hub kubeconfig"},
}

_RECOMMENDATIONS = {
    "r1": ("the webhook is unavailable while its health checks are unknown", "webhook-backed health checks remain unavailable"),
    "r2": ("one failed public service has a healthy substrate", "the service remains unreachable"),
    "r3": ("the edge probe is down across two cycles", "public endpoints remain unreachable"),
    "r4": ("the named CI run timed out, was cancelled, or is stuck", "the failed CI run remains unresolved"),
    "r5": ("stale ACG registration is driving a large Kine database", "Kine pressure may continue to grow"),
    "r6": ("Kine compaction is stalled and restarting the hub is acceptable", "Kine compaction remains stalled"),
    "r7": ("only the cosign key is missing and Vault is unsealed", "image signature checks keep failing; it will not clear on its own"),
    "r8": ("a DaemonSet pod is using a stale host network IP", "pods continue using stale host network IPs"),
    "r9": ("the live ApplicationSets are stale against deploy/hub", "the hub continues running stale ApplicationSets"),
    "r10": ("failed Jobs are superseded by the current CronJob template", "the superseded failed Jobs remain visible"),
}
for _repair_key, (_approve_when, _if_ignored) in _RECOMMENDATIONS.items():
    REPAIRS[_repair_key]["approve_when"] = _approve_when
    REPAIRS[_repair_key]["if_ignored"] = _if_ignored


def _update_r1_debounce(records, state):
    debounce = state.setdefault("repair_debounce", {})
    debounce["r1"] = debounce.get("r1", 0) + 1 if _unknown_webhook(records) else 0


def _evidence(records, key):
    relevant = {"r1": ("eso", "data_layer"), "r2": ("reachability", "node_pressure", "data_layer"),
                "r3": ("reachability",), "r4": ("ci",), "r5": ("kine",),
                "r6": ("kine",), "r7": ("eso", "vault_seal"), "r8": ("hostnet_drift",),
                "r9": ("values_branch",), "r10": ("superseded_jobs",)}[key]
    return "; ".join(item.get("evidence", "") for item in records
                     if item.get("sensor") in relevant)


def _too_old(offer):
    if offer.get("key") not in HIGH_IMPACT:
        return False
    try:
        return _utc_now() - _parse_utc(offer["first_offered_at"]) >= HIGH_IMPACT_MAX_OFFER_AGE
    except (KeyError, TypeError, ValueError):
        return True


def fault_state(key, records, history, state):
    """holds: the condition is true. unknown: a sensor the repair reads has no data. cleared: its fault sensors are healthy. changed: else."""
    if REPAIRS[key]["precondition"](records, history, state):
        return "holds"
    if any(_status(records, name) == "unknown" for name in REPAIRS[key]["reads"]):
        return "unknown"
    debounce = state.get("debounce", {})
    return "cleared" if all(_status(records, name) == "healthy" and not debounce.get(name) and
                            not (_rec(records, name) or {}).get("data", {}).get("pending")
                            for name in FAULT_SENSORS[key]) else "changed"


def _action_id(key, argv):
    return f"{key}-" + hashlib.sha1((key + shlex.join(argv)).encode()).hexdigest()[:8]


def _deploy_revision(key):
    return _git_revision("refs/remotes/origin/deploy/hub") if key == "r9" else ""


def _reading_matches(old, records, state):
    """One button rule: an offer's nonce lives while every reading Hermes has still equals the card's.

    A missing or still-debouncing reading counts neither way; a known one that differs ends the nonce for good.
    """
    stored = old.get("readings") or {}
    for name in REPAIRS[old["key"]]["reads"]:
        item = _rec(records, name)
        if not item or item["status"] == "unknown" or (item["status"] == "healthy" and state.get("debounce", {}).get(name)):
            continue
        if stored.get(name) != _records_digest(records, (name,)):
            return False
    return bool(stored)


def _automatic_attempts(state):
    """Keys run by the automatic Kine guard this incident."""
    return state.setdefault("automatic_attempts", [])


def _ran_ids(state, key):
    """Action ids run for this key since its attempts last ended; old state has none, so the key holds back every offer of it."""
    return [item for item in state.setdefault("attempted_actions", []) if item.startswith(key + "-")]


def _interrupted(state):
    """Keys of attempts a crash interrupted: the unreported one in `running`, then the reported ones, until a clean healthy reading of the fault."""
    return [item["key"] for item in [state.get("running") or {}, *state.get("interrupted", [])] if item.get("key")]


def _attempted(state, key, action_id):
    """A human attempt covers every action id run for the key since it last ended; the automatic guard covers its key."""
    if key in _interrupted(state):
        return True
    if key not in state.get("repairs_attempted_this_incident", []):
        return False
    if key in _automatic_attempts(state):
        return True
    ran = _ran_ids(state, key)
    return not ran or action_id in ran


def end_cleared_attempts(state, records):
    """A human attempt ends once its fault sensors report healthy; unknown or debounced readings never end one."""
    attempted = state.setdefault("repairs_attempted_this_incident", [])
    automatic = _automatic_attempts(state)
    history = state.get("correlation_history", [])
    held = [key for key in automatic if state.get("incident_active")]
    kept = [key for key in attempted
            if key in held or key not in REPAIRS or fault_state(key, records, history, state) != "cleared"]
    for key in set(attempted) - set(kept):
        for name in ("unfixed_told", "attempted_actions"):
            state[name] = [item for item in state.get(name, []) if not item.startswith(key + "-")]
    state["repairs_attempted_this_incident"] = kept
    state["automatic_attempts"] = [key for key in automatic if key in kept]
    state["interrupted"] = [item for item in state.get("interrupted", []) if item.get("key") in REPAIRS and
                            fault_state(item["key"], records, history, state) != "cleared"]


def unfixed_attempts(state, records):
    """Human attempts older than 15 minutes whose fault still holds, not yet told: [(key, action_id)]."""
    history, told = state.get("correlation_history", []), state.setdefault("unfixed_told", [])
    found = []
    for key in dict.fromkeys(state.get("repairs_attempted_this_incident", [])):
        if key not in REPAIRS or key in _interrupted(state) or fault_state(key, records, history, state) != "holds":
            continue
        argv, _env = REPAIRS[key]["build_command"](records)
        current = _action_id(key, argv)
        ran = [item for item in state.get("repair_audit", []) if item.get("action_id") == current and not item.get("automatic")]
        if not ran or current in told or current not in _ran_ids(state, key):
            continue
        try:
            age = _utc_now() - _parse_utc(ran[-1]["approved_at"])
        except (KeyError, ValueError):
            continue
        if age >= UNFIXED_AFTER:
            found.append((key, current))
    return found


def propose(records, state):
    """Build the current offers: an unchanged offer is renewed, any other change starts a new offer."""
    _update_r1_debounce(records, state)
    history = state.setdefault("correlation_history", [])
    pending = state.setdefault("pending_repairs", {})
    state.setdefault("repairs_attempted_this_incident", [])
    revision = _git_revision("HEAD")
    current = {}
    for key, repair in REPAIRS.items():
        if not repair["precondition"](records, history, state):
            continue
        argv, _env = repair["build_command"](records)
        command = shlex.join(argv)
        proposed_at = timestamp()
        action_id = _action_id(key, argv)
        if _attempted(state, key, action_id):
            continue
        digest = _records_digest(records, repair["reads"])
        deploy = _deploy_revision(key)
        earlier = pending.get(action_id) or {}
        same = bool(earlier.get("nonce")) and not (
            _expired(earlier) or _too_old(earlier) or earlier.get("records_digest") != digest or
            earlier.get("hermes_revision") != revision or earlier.get("deploy_hub_revision", "") != deploy)
        expires_at = (_parse_utc(proposed_at) + PROPOSAL_TTL).isoformat().replace("+00:00", "Z")
        evidence = _evidence(records, key)
        if same:
            current[action_id] = dict(earlier, expires_at=expires_at, evidence=evidence)
            continue
        current[action_id] = {"action_id": action_id, "key": key, "name": repair["name"],
                              "command": command, "blast_radius": repair["blast_radius"],
                              "approve_when": repair["approve_when"], "if_ignored": repair["if_ignored"],
                              "proposed_at": proposed_at, "first_offered_at": proposed_at,
                              "expires_at": expires_at, "records_digest": digest,
                              "hermes_revision": revision, "deploy_hub_revision": deploy,
                              "readings": {name: _records_digest(records, (name,)) for name in repair["reads"]},
                              "nonce": secrets.token_hex(8), "carded": "", "evidence": evidence}
    for offer in current.values():
        offer["confirmed"] = True
    for action_id, old in pending.items():
        if (current.get(action_id) or {}).get("nonce") == old.get("nonce") or old.get("key") not in REPAIRS:
            continue
        if _attempted(state, old["key"], action_id):
            continue
        ended = _expired(old) or _too_old(old)
        usable = bool(old.get("nonce")) and not ended and old.get("hermes_revision") == revision and \
            old.get("deploy_hub_revision", "") == _deploy_revision(old["key"])
        webhook_answered = old.get("key") == "r1" and any(
            (_rec(records, name) or {}).get("data", {}).get("webhook_answers") is True
            for name in ("eso", "data_layer"))
        if action_id not in current and usable and not webhook_answered and _reading_matches(old, records, state):
            current[action_id] = dict(old, confirmed=False)
    state["pending_repairs"] = current
    return [offer for offer in current.values() if offer["confirmed"]]


def _webhook_agent_present():
    try:
        result = subprocess.run(["launchctl", "list"], capture_output=True, text=True,
                                check=False, timeout=10)
        return result.returncode == 0 and WEBHOOK_LABEL in result.stdout
    except (OSError, subprocess.SubprocessError):
        return False


def _start(state, key, action_id, save, automatic=False):
    """Record the attempt as started and save it before the runner is called; False (nothing recorded) if the save fails."""
    if state.get("running"):
        return False
    _ran_ids(state, key)
    state["running"] = {"action_id": action_id, "key": key, "started_at": timestamp()}
    state.setdefault("repairs_attempted_this_incident", []).append(key)
    state["attempted_actions"].append(action_id)
    if automatic:
        _automatic_attempts(state).append(key)
    try:
        if save:
            save()
    except Exception:
        state.pop("running")
        state["repairs_attempted_this_incident"].remove(key)
        state["attempted_actions"].remove(action_id)
        if automatic:
            state["automatic_attempts"].remove(key)
        return False
    return True


def approve(action_id, state, records_now, runner, save=None):
    """Re-validate and execute one pending, allowlisted repair after human approval."""
    proposal = state.setdefault("pending_repairs", {}).get(action_id)
    if not proposal:
        return {"outcome": "refused: unknown action-id", "action_id": action_id}
    if proposal.get("confirmed") is False:
        proposal["nonce"] = secrets.token_hex(8)
        return {"outcome": "refused: a sensor has no data, so the fault cannot be confirmed", "action_id": action_id}
    if state.get("running"):
        return {"outcome": "refused: an interrupted repair is not reported yet; try after the next poll", "action_id": action_id}
    state["pending_repairs"].pop(action_id, None)
    key = proposal.get("key")
    repair = REPAIRS.get(key)
    if not repair:
        return {"outcome": "refused: action is not allowlisted", "action_id": action_id}
    if _attempted(state, key, action_id):
        return {"outcome": "refused: repair already attempted this incident", "action_id": action_id}
    current_revision = _git_revision("HEAD")
    if not proposal.get("hermes_revision") or not current_revision or proposal["hermes_revision"] != current_revision:
        return {"outcome": "refused: Hermes code revision changed", "action_id": action_id}
    if key == "r9":
        stored_deploy = proposal.get("deploy_hub_revision", "")
        current_deploy = _deploy_revision("r9")
        if not stored_deploy or not current_deploy:
            return {"outcome": "refused: deploy-ref-unknown", "action_id": action_id}
        if stored_deploy != current_deploy:
            return {"outcome": "refused: deploy-ref-moved", "action_id": action_id}
    history = state.setdefault("correlation_history", [])
    if not repair["precondition"](records_now, history, state):
        return {"outcome": "refused: precondition no longer holds", "action_id": action_id}
    if key == "r1" and not _webhook_agent_present():
        return {"outcome": "refused: webhook LaunchAgent not present", "action_id": action_id}

    argv, env = repair["build_command"](records_now)
    if shlex.join(argv) != proposal["command"]:
        return {"outcome": "refused: command changed since proposal", "action_id": action_id}
    action_id = _action_id(key, argv)
    if _attempted(state, key, action_id):
        return {"outcome": "refused: repair already attempted this incident", "action_id": action_id}
    if proposal.get("records_digest") != _records_digest(records_now, repair["reads"]):
        return {"outcome": "refused: sensor records changed since proposal", "action_id": action_id}
    if key == "r4" and not env.get("GH_TOKEN"):
        return {"outcome": "skipped: hermes GitHub token unavailable", "action_id": action_id}
    if _expired(proposal):
        return {"outcome": "refused: proposal expired", "action_id": action_id}
    if _too_old(proposal):
        return {"outcome": "refused: offer older than 12 hours", "action_id": action_id}
    command = shlex.join(argv)
    if not _start(state, key, action_id, save):
        return {"outcome": "refused: could not record the attempt, so it did not run", "action_id": action_id}
    rc, output = runner(argv, env, repair["cwd"])
    audit = {"action_id": action_id, "command": command, "key": key,
             "approved_at": timestamp(), "rc": rc}
    state.setdefault("repair_audit", []).append(audit)
    state.pop("running", None)
    if key == "r4" and "resource not accessible" in output.lower():
        return {"outcome": "skipped: token lacks actions:write", "action_id": action_id,
                "rc": rc}
    return {"outcome": "executed" if rc == 0 else "failed", "action_id": action_id,
            "rc": rc, "output": output}


def auto_remediate_kine(records, state, runner, enabled=False, save=None):
    """Execute only the opt-in, bounded Kine circuit breaker once per incident."""
    if not enabled or "r5" in state.get("repairs_attempted_this_incident", []) or "r5" in _interrupted(state):
        return None
    _automatic_attempts(state)
    repair = REPAIRS["r5"]
    if not repair["precondition"](records, state.get("correlation_history", []), state):
        return None
    argv, env = repair["build_command"](records)
    action_id = _action_id("r5", argv)
    state.setdefault("pending_repairs", {}).pop(action_id, None)
    if not _start(state, "r5", action_id, save, automatic=True):
        return None
    rc, output = runner(argv, env, repair["cwd"])
    state.setdefault("repair_audit", []).append(
        {"action_id": action_id, "command": shlex.join(argv), "key": "r5",
         "approved_at": timestamp(), "rc": rc, "automatic": True})
    state.pop("running", None)
    return {"outcome": "executed" if rc == 0 else "failed", "action_id": action_id,
            "rc": rc, "output": output, "automatic": True}
