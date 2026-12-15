"""Slack lifecycle policy: which clusters Slack may bring up or tear down, and what it says otherwise."""

import re
import unicodedata

SLACK_TEARDOWN_PROVIDERS = frozenset({"aws", "gcp", "az"})
"""Only throwaway ACG sandbox providers (operator decision 2026-12-12). If a real, non-sandbox cloud account is ever attached to one of these providers, remove it from this set in the same change so its teardown becomes console-only."""

DRY_RUN_TOKENS = frozenset({"dry", "dry-run", "--dry-run", "dryrun"})
TRUST_TOKENS = frozenset({"--trust-vault-ca", "trust-vault-ca"})
K3S_NAMES = {"aws": "k3s-aws", "gcp": "k3s-gcp", "az": "k3s-az"}
CONSOLE_WORDS = {"hostinger": "hostinger", "k3s-hostinger": "hostinger", "hub": "hub", "k3d": "hub"}
UP_CONSOLE_WORDS = {"hostinger": "hostinger", "k3s-hostinger": "hostinger"}
CONSOLE_COMMANDS = {
    ("down", "hostinger"): "make down CLUSTER_PROVIDER=k3s-hostinger",
    ("down", "hub"): "make down CLUSTER_PROVIDER=k3d",
    ("up", "hostinger"): "make up CLUSTER_PROVIDER=k3s-hostinger",
}
ENV_SCRUB = (
    "CLUSTER_PROVIDER", "KEEP_LOCAL", "DELETE_HUB", "DISCARD_HUB_DATA", "CLEANUP_STALE", "CONFIRM",
    "MAKEFLAGS", "GNUMAKEFLAGS", "MAKEFILES", "MAKEOVERRIDES", "HUB_CLUSTER_NAME",
    "K3DM_ALLOW_GUI_SECURITY_AGENT", "BASH_ENV", "ENV",
)
REASONS = {"console": "console-only", "unavailable": "not-from-slack", "preview": "not-from-slack", "usage": "usage"}
WORKER_COMMANDS = ("/cluster-down", "/cluster-up", "/cluster-resume", "/argocd-upgrade")
WORKER_FIELDS = frozenset({"command", "reason", "provider", "channel_id", "slack_user_id"})
API_PROVIDER_TEXT = "provider is required: one of aws, gcp, az"
RESUME_TEXT = "`cluster-resume` from Slack accepts exactly one of `aws`, `gcp`, `az`; nothing ran."


def command_args(command):
    text = str(command).lower()
    if any(unicodedata.category(c) in ("Cc", "Cf", "Zs", "Zl", "Zp") and c not in " \t\n\r\x0b\x0c" for c in text):
        return None
    return text.split()[1:]


def resume_provider(tokens):
    console = [CONSOLE_WORDS[token] for token in tokens or () if token in CONSOLE_WORDS]
    if console:
        return None, console[0]
    return (tokens[0], tokens[0]) if tokens and len(tokens) == 1 and tokens[0] in SLACK_TEARDOWN_PROVIDERS else (None, "")


def classify_down(tokens):
    if tokens is None:
        return ("unavailable", None)
    for token in tokens:
        if token in CONSOLE_WORDS:
            return ("console", CONSOLE_WORDS[token])
    if any(token in DRY_RUN_TOKENS for token in tokens):
        return ("preview", None)
    if not tokens:
        return ("usage", None)
    if len(tokens) == 1 and tokens[0] in SLACK_TEARDOWN_PROVIDERS:
        return ("ok", tokens[0])
    return ("unavailable", None)


def classify_up(tokens):
    if tokens is None:
        return ("usage", None)
    for token in tokens:
        if token in UP_CONSOLE_WORDS:
            return ("console", UP_CONSOLE_WORDS[token])
    if any(token in DRY_RUN_TOKENS for token in tokens):
        return ("preview", None)
    if len(tokens) == 1 and tokens[0] in SLACK_TEARDOWN_PROVIDERS:
        return ("ok", tokens[0])
    if len(tokens) == 1 and tokens[0] in TRUST_TOKENS:
        return ("trust", None)
    return ("usage", None)


def _verb(command_name):
    verb = str(command_name).lstrip("/")
    if verb == "cluster-down":
        return "down"
    if verb == "cluster-up":
        return "up"
    raise ValueError("unsupported command name")


def refusal_text(kind, value, command_name):
    verb = _verb(command_name)
    if kind == "usage":
        if verb == "down":
            return (
                f"Name the cluster: `{command_name} <aws|gcp|az>`. "
                "Hostinger and the hub are torn down from the operator's laptop console only, never from Slack."
            )
        return (
            f"Name the cluster: `{command_name} <aws|gcp|az>`. "
            "Hostinger is brought up from the operator's laptop console only, never from Slack."
        )
    if kind == "preview":
        return (
            "A dry-run word is not available from Slack: a preview of `up` still changes the cluster "
            "(`make up` goes on to the observability and platform-ops steps). Run any preview from the operator's laptop console."
        )
    if kind == "console":
        console = CONSOLE_COMMANDS[(verb, value)]
        if verb == "down" and value == "hub":
            return (
                f"`{command_name} hub` is not available from Slack. "
                f"Tear down the hub from the operator's laptop console: `{console}` (this deletes only the hub)."
            )
        action = "Tear down" if verb == "down" else "Bring up"
        return (
            f"`{command_name} hostinger` is not available from Slack. "
            f"{action} Hostinger from the operator's laptop console: `{console}`."
        )
    if kind == "unavailable" and verb == "down":
        return (
            f"`{command_name}` from Slack accepts exactly one of `aws`, `gcp`, `az`. "
            "Any other cluster is torn down from the operator's laptop console, not from Slack."
        )
    raise ValueError("unsupported refusal kind")


def down_argv(provider):
    if provider not in SLACK_TEARDOWN_PROVIDERS:
        raise ValueError("provider is not allowed for a Slack teardown")
    return ["make", "down", "KEEP_LOCAL=1", f"CLUSTER_PROVIDER={K3S_NAMES[provider]}"]


def scrub_env(env):
    return {key: value for key, value in env.items() if key not in ENV_SCRUB}


def cluster_refusal(action, provider, trust_vault_ca=False):
    tokens = [provider] if isinstance(provider, str) else []
    if action == "down":
        kind, value = classify_down(tokens)
        return None if kind == "ok" else refusal_text(kind, value, "cluster-down")
    if action == "resume":
        return None if tokens and tokens[0] in SLACK_TEARDOWN_PROVIDERS else RESUME_TEXT
    if action == "up":
        kind, value = classify_up(tokens)
        return refusal_text(kind, value, "cluster-up") if kind == "console" else None
    return "Unsupported cluster action; nothing ran."


def api_cluster_refusal(action, provider, trust_only=False):
    """Return (reason, text) for a refused POST /api/v1/cluster body, else None. Exact values only."""
    if trust_only and provider is None:
        return None
    kind, value = (classify_down if action == "down" else classify_up)([provider] if isinstance(provider, str) else [])
    if kind == "ok":
        return None
    if kind == "console":
        return (REASONS[kind], refusal_text(kind, value, f"cluster-{action}"))
    return ("invalid-request", API_PROVIDER_TEXT)


def worker_refusal_valid(body):
    return (
        set(body) == WORKER_FIELDS
        and body["command"] in WORKER_COMMANDS
        and body["reason"] in REASONS.values()
        and body["provider"] in ("", "hostinger", "hub")
        and all(isinstance(body[k], str) and re.fullmatch(r"[A-Z0-9_-]{1,32}", body[k]) for k in ("channel_id", "slack_user_id"))
    )
