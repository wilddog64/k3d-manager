"""Fixed vocabularies for audit lines: free text never reaches the audit file."""

import re

PROVIDERS = {
    "aws": "aws", "k3s-aws": "aws", "gcp": "gcp", "k3s-gcp": "gcp", "az": "az", "k3s-az": "az",
    "hostinger": "hostinger", "k3s-hostinger": "hostinger", "hub": "hub", "k3d": "hub",
}
REQUEST_ACTIONS = frozenset({"up", "down", "kill", "trust-vault-ca"})
SOURCE_COMMANDS = frozenset({
    "/cluster-up", "/cluster-down", "/cluster-status", "/cluster-diagnose", "/cluster-refresh",
    "/cluster-resume", "/cleanup-stale-sandbox", "/ask", "/ask-docs", "/claude", "/gemini",
    "/codex", "/argocd-upgrade", "/hermes-auth", "/k3dm", "direct-api", "unknown",
})
PROVENANCE_FIELDS = ("bot_id", "app_id", "client_msg_id", "bot_profile")
_SLACK_ID_RE = re.compile(r"[A-Z0-9_-]{1,32}")
_SOURCE_ID_RE = re.compile(r"[A-Za-z0-9._-]{1,64}")
_ACTOR_RE = re.compile(r"[A-Za-z0-9][A-Za-z0-9:_.@-]{0,79}")
_ACTION_RE = re.compile(r"[a-z0-9][a-z0-9:_.-]{0,63}")


def _shaped(value, pattern):
    if not value:
        return ""
    return value if isinstance(value, str) and pattern.fullmatch(value) else "other"


def provider_label(value):
    if not value:
        return ""
    return PROVIDERS.get(value, "other") if isinstance(value, str) else "other"


def request_action_label(value):
    if not value:
        return ""
    return value if isinstance(value, str) and value in REQUEST_ACTIONS else "other"


def source_command_label(value):
    if not value:
        return ""
    return value if isinstance(value, str) and value in SOURCE_COMMANDS else "other"


def slack_id_label(value):
    return _shaped(value, _SLACK_ID_RE)


def source_id_label(value):
    return _shaped(value, _SOURCE_ID_RE)


def actor_label(value):
    return _shaped(value, _ACTOR_RE)


def action_label(value):
    return _shaped(value, _ACTION_RE)


def provenance_from_event(ev):
    ev = ev if isinstance(ev, dict) else {}
    result = {f"has_{name}": bool(ev.get(name)) for name in PROVENANCE_FIELDS}
    subtype = ev.get("subtype", "")
    result["subtype"] = subtype if subtype in ("", "thread_broadcast") else "other"
    return result
