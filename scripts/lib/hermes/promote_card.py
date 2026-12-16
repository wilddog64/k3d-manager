"""Slack card for a cloud-session promote request."""
from datetime import datetime, timezone


def _safe(value):
    value = "".join(c for c in str(value) if ord(c) >= 32 and ord(c) != 127 and c != "`")[:120]
    return value.replace("&", "&amp;").replace("<", "&lt;").replace(">", "&gt;")


def promote_card(approval_id, nonce, check, expires, sha, facts, now):
    branch = _safe(facts["branch"])
    subject = _safe(facts["subject"])
    ahead = [_safe(line) for line in facts.get("ahead", [])[:5]]
    ahead_count = facts.get("ahead_count", len(facts.get("ahead", [])))
    expires_at = datetime.fromtimestamp(expires, timezone.utc)
    minutes = max(0, int((expires - now) // 60))
    sha7 = sha[:7]
    def render(lines):
        remaining = max(0, ahead_count - len(lines))
        text = (f"Promote request {approval_id}\nRequester: claude-cloud (cloud session)\n"
                f"Commit: `{sha}` ({sha7})\nBranch: {branch}\nSubject: {subject}\n"
                + "\n".join(f"Ahead: {line}" for line in lines)
                + (f"\nand {remaining} more" if remaining else "")
                + f"\nExpires {expires_at:%H:%M} UTC ({minutes} minutes left). Check: `{check}`.\n"
                f"After Approve: send /hermes-totp {approval_id} {check} <code>, then on the hub run "
                f"bin/k3dm-hub-deploy {sha} --approval {approval_id}\n"
                "Use a code with at least 10 s left. Do not use the code showing when this card was posted.")
        return text
    while True:
        text = render(ahead)
        if len(text) < 2900 or not ahead:
            break
        ahead.pop()
    confirm = {"title": {"type": "plain_text", "text": "Approve promote?"},
               "text": {"type": "plain_text", "text": f"Promote {sha7} on {branch}?"},
               "confirm": {"type": "plain_text", "text": "Approve"},
               "deny": {"type": "plain_text", "text": "Cancel"}}
    value = f"{approval_id}|{nonce}"
    blocks = [{"type": "section", "text": {"type": "mrkdwn", "text": text}},
              {"type": "actions", "block_id": approval_id, "elements": [
                  {"type": "button", "action_id": "hermes_approve", "style": "primary",
                   "text": {"type": "plain_text", "text": "Approve"}, "value": value, "confirm": confirm},
                  {"type": "button", "action_id": "hermes_deny", "style": "danger",
                   "text": {"type": "plain_text", "text": "Deny"}, "value": value}]}]
    return text, blocks
