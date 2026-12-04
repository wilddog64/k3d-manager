#!/usr/bin/env python3
"""Authentication helpers for k3dm-webhook.

In-repo modularization (see docs/plans/v1.13.0-webhook-modularization.md):
Keychain lookup, bearer-token resolution, and Slack request-signature
verification extracted verbatim from bin/k3dm-webhook. The module-level
SLACK_SIGNING_SECRET is computed at import time exactly as before.
No command behavior changes.
"""

import hmac
import os

from webhook.config import TOKEN_FILE
from webhook.proc import _spawn_capture_text
from webhook.log import get_logger


_LOG = get_logger("webhook.auth")


def _keychain_secret(service):
    try:
        rc, output, timed_out = _spawn_capture_text(
            ["security", "find-generic-password", "-s", service, "-a", "k3dm", "-w"],
            timeout=10,
        )
        return output.strip() if rc == 0 and not timed_out else ""
    except Exception:
        return ""


SLACK_SIGNING_SECRET = os.environ.get("SLACK_SIGNING_SECRET") or _keychain_secret("k3dm-slack-signing-secret")


def _get_token():
    token = os.environ.get("K3DM_WEBHOOK_TOKEN")
    if token:
        return token
    try:
        rc, output, timed_out = _spawn_capture_text(
            ["security", "find-generic-password",
             "-s", "k3dm-webhook-token", "-a", "k3dm", "-w"],
            timeout=10,
        )
        if rc == 0 and not timed_out and output.strip():
            return output.strip()
    except Exception:
        pass
    if TOKEN_FILE.exists():
        import stat
        mode = TOKEN_FILE.stat().st_mode
        if mode & (stat.S_IRWXG | stat.S_IRWXO):
            _LOG.warning("ignoring %s: group/other-accessible (chmod 600)", TOKEN_FILE)
            return None
        return TOKEN_FILE.read_text().strip()
    return None


def _get_reader_token():
    token = os.environ.get("K3DM_WEBHOOK_TOKEN_READER")
    if token:
        return token
    return _keychain_secret("k3dm-webhook-token-reader") or None


def _get_cloud_runner_token():
    token = os.environ.get("K3DM_WEBHOOK_TOKEN_CLOUD_RUNNER")
    if token:
        return token
    return _keychain_secret("k3dm-webhook-token-cloud-runner") or None


def _get_dispatch_runner_token():
    token = os.environ.get("K3DM_WEBHOOK_TOKEN_DISPATCH_RUNNER")
    if token:
        return token
    return _keychain_secret("k3dm-webhook-token-dispatch-runner") or None


def dispatch_allowlist():
    """Read the current Slack dispatch allowlist from Keychain, failing closed."""
    import re
    try:
        raw = _keychain_secret("k3dm-slack-dispatch-allowlist")
    except Exception:
        return frozenset()
    if not raw:
        return frozenset()
    return frozenset(item for item in re.split(r"[\s,]+", raw.strip())
                     if re.fullmatch(r"[A-Z0-9]{2,32}", item))


def _resolve_token_role(presented):
    """Return the role bound to the presented bearer, or None if unknown."""
    if not presented:
        return None
    admin_token = _get_token()
    if admin_token and hmac.compare_digest(presented, admin_token):
        return "admin"
    reader_token = _get_reader_token()
    if reader_token and hmac.compare_digest(presented, reader_token):
        return "reader"
    cloud_runner_token = _get_cloud_runner_token()
    if cloud_runner_token and hmac.compare_digest(presented, cloud_runner_token):
        return "cloud-runner"
    dispatch_runner_token = _get_dispatch_runner_token()
    if dispatch_runner_token and hmac.compare_digest(presented, dispatch_runner_token):
        return "dispatch-runner"
    return None


def _verify_slack_signature(raw_body, timestamp, signature):
    """Return True if the Slack request signature is valid."""
    if not SLACK_SIGNING_SECRET:
        return False
    import time
    try:
        timestamp_value = int(timestamp)
        body_text = raw_body.decode()
    except (AttributeError, TypeError, UnicodeDecodeError, ValueError):
        return False
    if abs(time.time() - timestamp_value) > 300:
        return False
    base = f"v0:{timestamp}:{body_text}"
    expected = "v0=" + hmac.new(
        SLACK_SIGNING_SECRET.encode(),
        base.encode(),
        digestmod="sha256",
    ).hexdigest()
    return hmac.compare_digest(expected, signature)


def _load_slack_role_map():
    """Parse 'U012:admin,U045:operator' from env or Keychain into {user_id: role}."""
    raw = os.environ.get("K3DM_SLACK_ROLE_MAP") or _keychain_secret("k3dm-slack-role-map")
    mapping = {}
    for pair in (raw or "").split(","):
        pair = pair.strip()
        if not pair or ":" not in pair:
            continue
        uid, _, role = pair.partition(":")
        uid = uid.strip()
        role = role.strip().lower()
        if uid and role in ("reader", "operator", "admin"):
            mapping[uid] = role
    return mapping


SLACK_ROLE_MAP = _load_slack_role_map()


def _slack_user_role(user_id):
    """Resolve a Slack user ID to reader|operator|admin. Unknown → reader (fail closed)."""
    return SLACK_ROLE_MAP.get((user_id or "").strip(), "reader")


def _slack_user_is_allowlisted(user_id):
    """Return True only when a non-empty Slack user ID is explicitly mapped."""
    return bool((user_id or "").strip() in SLACK_ROLE_MAP)
