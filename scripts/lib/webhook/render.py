#!/usr/bin/env python3
"""Slack response/rendering helpers for k3dm-webhook.

Phase 1 of the in-repo modularization (see
docs/plans/v1.13.0-webhook-modularization.md): Slack output helpers
extracted verbatim from bin/k3dm-webhook. No command behavior changes.
"""

import json
import re
import urllib.parse
import urllib.request

from webhook.config import SLACK_BOT_TOKEN, SLACK_CHANNEL_ID
from webhook.log import get_logger
from webhook.redact import scrub_credentials


logger = get_logger("webhook")
_SLACK_POST_ALLOWED_HOSTS = frozenset({"hooks.slack.com", "slack.com"})


def _is_allowed_slack_url(url):
    """True only for https URLs whose host is a Slack response/webhook host.

    response_url arrives in the request body and is trusted downstream, so an
    attacker-controlled value would turn _slack_post into an output-exfil /
    blind-SSRF primitive against loopback services. Slack's real response_url
    is always https://hooks.slack.com/... — reject anything else.
    """
    if not url:
        return False
    parsed = urllib.parse.urlparse(url)
    return parsed.scheme == "https" and parsed.hostname in _SLACK_POST_ALLOWED_HOSTS


def _slack_post(url, text, thread_ts=None):
    """POST a text message to a Slack incoming webhook or response_url."""
    if not _is_allowed_slack_url(url):
        return False
    payload = {"text": text, "response_type": "in_channel"}
    if thread_ts:
        payload["thread_ts"] = thread_ts
    data = json.dumps(payload).encode()
    req = urllib.request.Request(url, data=data,
                                 headers={"Content-Type": "application/json"})
    try:
        urllib.request.urlopen(req, timeout=10)
        return True
    except Exception:
        return False


def _post_slack_bot(text, thread_ts=None, channel_id=None, blocks=None):
    """POST to Slack chat.postMessage API. Returns ts on success, empty string on failure."""
    channel = channel_id or SLACK_CHANNEL_ID
    if not SLACK_BOT_TOKEN or not channel:
        return ""
    payload = {"channel": channel, "text": text}
    if thread_ts:
        payload["thread_ts"] = thread_ts
    if blocks is not None:
        payload["blocks"] = blocks
    data = json.dumps(payload).encode()
    req = urllib.request.Request(
        "https://slack.com/api/chat.postMessage",
        data=data,
        headers={
            "Authorization": f"Bearer {SLACK_BOT_TOKEN}",
            "Content-Type": "application/json; charset=utf-8",
        },
        method="POST",
    )
    try:
        with urllib.request.urlopen(req, timeout=10) as resp:
            result = json.loads(resp.read())
            if not result.get("ok"):
                error = result.get("error", "unknown")
                detail = f" needed={result['needed']}" if "needed" in result else ""
                logger.warning(
                    "slack chat.postMessage rejected channel=%s error=%s%s",
                    channel, error, detail,
                )
                return ""
            return result.get("ts", "")
    except Exception as exc:
        logger.warning(
            "slack chat.postMessage failed channel=%s error=%s",
            channel, type(exc).__name__,
        )
        return ""


def _start_bot_thread(header, channel_id=None):
    """Post a top-level Slack header and return its thread timestamp."""
    return _post_slack_bot(header, channel_id=channel_id)


def _redact_thread_question(question, *, docs=False):
    """Return a short, credential-free question suitable for a Slack header."""
    text = scrub_credentials(question)
    if docs:
        text = re.sub(r"\b(?:\d{1,3}\.){3}\d{1,3}\b", "[REDACTED IP]", text)
        text = re.sub(r"(?<!\w)(?:\+?\d[\d .()\-]{7,}\d)(?!\w)", "[REDACTED PHONE]", text)
    text = text[:199] + "…" if len(text) > 200 else text
    return text.replace("&", "&amp;").replace("<", "&lt;").replace(">", "&gt;")


def _fetch_thread_context(thread_ts, limit=20):
    """Fetch recent messages from a Slack thread; return cleaned text or empty string."""
    if not SLACK_BOT_TOKEN or not SLACK_CHANNEL_ID or not thread_ts:
        return ""
    params = urllib.parse.urlencode({
        "channel": SLACK_CHANNEL_ID,
        "ts": thread_ts,
        "limit": limit,
    })
    req = urllib.request.Request(
        f"https://slack.com/api/conversations.replies?{params}",
        headers={"Authorization": f"Bearer {SLACK_BOT_TOKEN}"},
    )
    try:
        with urllib.request.urlopen(req, timeout=10) as resp:
            data = json.loads(resp.read())
        if not data.get("ok"):
            return ""
        entries = []
        for msg in data.get("messages", []):
            subtype = msg.get("subtype")
            if subtype and subtype != "bot_message":
                continue
            text = msg.get("text", "").strip()
            if not text:
                continue
            # Skip bot status lines (hourglass, checkmarks, progress noise)
            if re.search(r'^[⏳✅❌🔄⚠️]|^\*?k3dm\*?|^:hourglass', text):
                continue
            # Strip ANSI and excessive whitespace
            text = re.sub(r'\x1b\[[0-9;]*[mK]', '', text)
            text = re.sub(r'\n{3,}', '\n\n', text).strip()
            if text:
                if re.match(r"^🤖?\s*Asking\s+\*?[^*\n…]+\*?…?$", text, re.IGNORECASE):
                    continue
                label = ("[earlier post by the k3d-manager app]"
                         if msg.get("bot_id") or msg.get("app_id")
                         else "[earlier message by a person]")
                if len(text) > 2000:
                    text = text[:2000] + "…[cut]"
                entries.append(f"{label}\n{text}")
        selected = []
        total = 0
        for entry in reversed(entries):
            cost = len(entry) + (5 if selected else 0)
            if total + cost > 12000:
                break
            selected.append(entry)
            total += cost
        selected.reverse()
        return "\n---\n".join(selected) if selected else ""
    except Exception:
        return ""
