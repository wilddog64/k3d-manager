"""Authorization, audit, and request-rate policy for k3dm-webhook."""

import datetime
import json
import os
import stat
import threading
import time

from webhook.audit_vocab import (
    action_label,
    actor_label,
    provider_label,
    request_action_label,
    slack_id_label,
    source_command_label,
    source_id_label,
)
from webhook.config import AUDIT_DIR
from webhook.log import get_logger
from webhook.make_targets import MAKE_TARGETS

_LOG = get_logger("webhook.policy")

__all__ = [
    "_ACTION_POLICY",
    "_THREAD_COMMAND_MIN_ROLE",
    "_action_policy",
    "_audit_remote_action",
    "_effective_make_role",
    "effective_policy",
    "_normalize_actor_role",
    "_normalize_role",
    "_policy_allows",
    "_rate_limited",
    "_request_actor",
    "_request_role",
    "_role_allows",
    "strictest_role",
    "_thread_command_min_role",
]

_ROLE_LEVELS = {"reader": 1, "operator": 2, "admin": 3}
_ROLE_DEFAULT = "admin"
# Capability roles are deliberately unranked: each is allowed exactly the policy names in its set,
# never a tier, so one cannot transitively grant every lower-ranked target.
CLOUD_RUNNER_TARGETS = {"e2e-remote", "e2e", "e2e-sandbox"}
CLOUD_RUNNER_LIFECYCLE = {"cluster-up@aws", "cluster-down@aws"}
_ROLE_CAPABILITIES: dict = {
    "cloud-runner": CLOUD_RUNNER_TARGETS | CLOUD_RUNNER_LIFECYCLE,
    "dispatch-runner": {"slack-dispatch-claim", "slack-dispatch-note"},
}

_RATE_WINDOW_SECS = 60
_RATE_MAX_DEFAULT = int(os.environ.get("K3DM_RATE_MAX_PER_MIN", "60"))
_rate_lock = threading.Lock()
_rate_hits: dict = {}


def _slack_user_role(_user_id):
    """Fallback resolver used when policy is imported independently of the server."""
    return "reader"


def _rate_limited(bucket):
    """Fixed-window per-bucket limiter. Returns True if the caller is over budget."""
    now = time.time()
    with _rate_lock:
        window_start, count = _rate_hits.get(bucket, (now, 0))
        if now - window_start >= _RATE_WINDOW_SECS:
            window_start, count = now, 0
        count += 1
        _rate_hits[bucket] = (window_start, count)
        return count > _RATE_MAX_DEFAULT


_ACTION_POLICY = {
    "/api/v1/argocd-upgrade": {"name": "argocd-upgrade", "min_role": "admin"},
    "/api/v1/cve-remediate": {"name": "cve-remediate", "min_role": "operator"},
    "/api/v1/cluster-status": {"name": "cluster-status", "min_role": "reader"},
    "/api/v1/diagnostics": {"name": "diagnostics", "min_role": "reader"},
    "/api/v1/hostinger-status": {"name": "hostinger-status", "min_role": "reader"},
    "/api/v1/cluster-refresh": {"name": "cluster-refresh", "min_role": "operator"},
    "/api/v1/cluster-resume": {"name": "cluster-resume", "min_role": "admin"},
    "/api/v1/cleanup-stale-sandbox": {"name": "cleanup-stale-sandbox", "min_role": "admin"},
    "/api/v1/slack-refusal": {"name": "slack-refusal", "min_role": "reader"},
    "/api/v1/analyze": {"name": "analyze", "min_role": "operator"},
    "/api/v1/ask": {"name": "ask", "min_role": "reader"},
    "/api/v1/ask-docs": {"name": "ask-docs", "min_role": "reader"},
    "/api/v1/papercut": {"name": "papercut", "min_role": "admin"},
}

_THREAD_COMMAND_MIN_ROLE = {
    "kill": "operator",
    "diagnosis": "reader",
    "status": "reader",
    "logs": "reader",
    "ask": "reader",
    "claude": "reader",
    "gemini": "reader",
    "codex": "reader",
    "cluster-status": "reader",
    "hostinger-status": "reader",
    "cluster-refresh": "operator",
    "refresh": "operator",
    "cluster-resume": "admin",
    "resume": "admin",
    "cluster-down": "admin",
    "down": "admin",
    "cluster-up": "admin",
    "up": "admin",
    "cleanup-stale-sandbox": "admin",
    "cluster-diagnose": "reader",
    "k3dm": "admin",
    "argocd-upgrade": "admin",
}


def _thread_command_min_role(command):
    """Return the min role required for a Slack thread command (default reader)."""
    cmd = command.strip().lstrip("/").lower().split()[0] if command.strip() else ""
    return _THREAD_COMMAND_MIN_ROLE.get(cmd, "reader")


def _normalize_role(role):
    role = (role or "").strip().lower()
    return role if role in _ROLE_LEVELS else _ROLE_DEFAULT


def _normalize_actor_role(role):
    """Normalize a caller's role. Unknown values fail closed to reader."""
    role = (role or "").strip().lower()
    return role if role in _ROLE_LEVELS else "reader"


def _request_role(headers, token_role=None):
    if token_role is not None and token_role not in _ROLE_LEVELS:
        return token_role
    raw = headers.get("X-K3DM-Role")
    if raw is None:
        role = _ROLE_DEFAULT if token_role is None else token_role
    else:
        raw = raw.strip().lower()
        role = raw if raw in _ROLE_LEVELS else "reader"  # present-but-invalid → fail closed
    if token_role is not None and _ROLE_LEVELS[role] > _ROLE_LEVELS[token_role]:
        return token_role
    return role


def _effective_make_role(headers, body, token_role=None):
    """Cap a relayed request's role at the caller's mapped Slack role (unknown → reader)."""
    header_role = _request_role(headers, token_role)
    if header_role not in _ROLE_LEVELS or headers.get("X-K3DM-Role") is None:
        return header_role
    user_role = _slack_user_role(str(body.get("slack_user_id", "")))
    if user_role not in _ROLE_LEVELS:
        user_role = "reader"
    return header_role if _ROLE_LEVELS[header_role] <= _ROLE_LEVELS[user_role] else user_role


def _request_actor(headers):
    actor = (headers.get("X-K3DM-Actor", "") or "").strip()
    return actor or "direct-token"


def _role_allows(actual_role, required_role):
    if actual_role in _ROLE_CAPABILITIES:
        return False
    return _ROLE_LEVELS[_normalize_actor_role(actual_role)] >= _ROLE_LEVELS[_normalize_role(required_role)]


def _policy_allows(role, policy):
    """Authorize a request role against an effective policy; unranked roles need a capability set."""
    if "roles" in policy and role not in policy["roles"]:
        return False
    if role in _ROLE_CAPABILITIES:
        name = policy["name"]
        capabilities = _ROLE_CAPABILITIES[role]
        if role == "dispatch-runner":
            return name in capabilities
        if name.startswith("make:"):
            return name.removeprefix("make:") in capabilities
        if name in {"cluster-up", "cluster-down"}:
            return f"{name}@{policy.get('provider')}" in capabilities
        return False
    if role not in _ROLE_LEVELS:
        return False
    return _role_allows(role, policy["min_role"])


def dispatch_route_policy(path):
    """Return the capability policy for one dispatch runner endpoint."""
    import re
    from slack_dispatch.records import S_ID_RE
    if path == "/api/v1/slack-dispatch/claim":
        return {"action_name": "slack-dispatch-claim", "min_role": "admin", "roles": {"dispatch-runner"}}
    match = re.fullmatch(r"/api/v1/slack-dispatch/([^/]+)/note", path)
    if match and S_ID_RE.fullmatch(match.group(1)):
        return {"action_name": "slack-dispatch-note", "min_role": "admin",
                "roles": {"dispatch-runner"}, "record_id": match.group(1)}
    return None


def _action_policy(path, body):
    if path == "/api/v1/cluster":
        action = body.get("action", "")
        if action == "trust-vault-ca" or (action == "up" and bool(body.get("trust_vault_ca"))):
            return {"name": "cluster-trust-vault-ca", "min_role": "admin"}
        if action == "kill":
            return {"name": "cluster-kill", "min_role": "operator"}
        if action in ("up", "down"):
            return {"name": f"cluster-{action}", "min_role": "admin",
                    "provider": body.get("provider", "")}
    if path == "/api/v1/make":
        target = str(body.get("target", "")).strip()
        spec = MAKE_TARGETS.get(target)
        return {"name": f"make:{target or 'help'}", "min_role": spec["min_role"] if spec else "reader"}
    return _ACTION_POLICY.get(path)


def strictest_role(*roles):
    """Return the highest-privilege requirement among the given roles; None values ignored."""
    present = [_normalize_role(r) for r in roles if r]
    return max(present, key=lambda r: _ROLE_LEVELS[r]) if present else _ROLE_DEFAULT


def effective_policy(route, path, body):
    """Resolve the one (action_name, min_role) pair a request must satisfy."""
    dynamic = _action_policy(path, body)
    if route is None:
        return dynamic
    min_role = strictest_role(route["min_role"], (dynamic or {}).get("min_role"))
    result = {"name": (dynamic or {}).get("name") or route["action_name"], "min_role": min_role}
    for source in (route, dynamic or {}):
        if "roles" in source:
            result["roles"] = set(source["roles"])
    if dynamic and "provider" in dynamic:
        result["provider"] = dynamic["provider"]
    return result


def _audit_open(path):
    fd = os.open(path, os.O_WRONLY | os.O_APPEND | os.O_CREAT | os.O_NONBLOCK | os.O_NOFOLLOW, 0o600)
    if not stat.S_ISREG(os.fstat(fd).st_mode):
        os.close(fd)
        raise OSError("audit destination is not a regular file")
    try:
        os.fchmod(fd, 0o600)
    except OSError:
        _LOG.error("audit file mode not narrowed path=%s", path)
    return os.fdopen(fd, "a", encoding="utf-8")


def _audit_remote_action(path, action_name, actor, role, allowed, body=None, reason="", *,
                         slack_user_id="", channel_id="", source_id="", decision="",
                         provider="", provenance=None):
    try:
        body = body if isinstance(body, dict) else {}
        decision = decision if decision in ("allowed", "denied") else ("allowed" if allowed else "denied")
        AUDIT_DIR.mkdir(mode=0o700, parents=True, exist_ok=True)
        try:
            os.chmod(AUDIT_DIR, 0o700)
        except OSError:
            _LOG.error("audit directory mode not narrowed path=%s", AUDIT_DIR)
        payload = {
            "ts": datetime.datetime.now(tz=datetime.timezone.utc).isoformat(),
            "path": path,
            "action": action_label(action_name),
            "actor": actor_label(actor),
            "role": role if role in _ROLE_CAPABILITIES else _normalize_actor_role(role),
            "allowed": decision == "allowed",
            "decision": decision,
            "reason": reason,
            "provider": provider_label(provider or body.get("provider", "")),
            "request_action": request_action_label(body.get("action", "")),
            "source_command": source_command_label(body.get("_source_command", "")),
            "slack_user_id": slack_id_label(slack_user_id or body.get("slack_user_id", "")),
            "channel_id": slack_id_label(channel_id or body.get("channel_id", "")),
            "source_id": source_id_label(source_id),
            "provenance": dict(provenance) if isinstance(provenance, dict) else {},
        }
        with _audit_open(AUDIT_DIR / "remote-operator.jsonl") as handle:
            handle.write(json.dumps(payload, separators=(",", ":")) + "\n")
    except Exception:
        pass
