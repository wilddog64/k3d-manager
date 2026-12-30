"""Hermes iMessage pager: a short allowlist of must-know events texted to the operator's phone.

Paging deliberately bypasses the two-signal correlator. Every page is de-duplicated
(one text on the way down, one on recovery) and capped by a daily budget kept in state.
Delivery uses the hub's iMessage helper and never reads a messaging credential from Keychain.
"""

import os
import signal
import subprocess
from datetime import datetime, timezone
from pathlib import Path

SMS_MAX_CHARS = 300
WEBHOOK_SENSORS = ("eso", "data_layer")
WEBHOOK_DOWN_CYCLES = 2
SENSOR_UNKNOWN_CYCLES = 6
JOB_FAILURE_CYCLES = 2
SEVERE = ("critical", "high")


def send_text(text, program=None, timeout=35):
    """Send one text over stdin; return success and never expose helper output."""
    if program is None:
        program = os.environ.get("K3DM_IMESSAGE_NOTIFY_BIN")
    if not program:
        program = str(Path(__file__).resolve().parents[3] / "bin" / "k3dm-imessage-notify")
    try:
        process = subprocess.Popen([program], stdin=subprocess.PIPE, stdout=subprocess.DEVNULL,
                                   stderr=subprocess.DEVNULL, start_new_session=True)
        try:
            process.communicate(text[:SMS_MAX_CHARS].encode(), timeout=timeout)
        except subprocess.TimeoutExpired:
            try:
                os.killpg(process.pid, signal.SIGKILL)
            except ProcessLookupError:
                pass
            process.communicate()
            return False
        return process.returncode == 0
    except Exception:
        return False


def _streak(state, key, active):
    streaks = state.setdefault("pager_streaks", {})
    streaks[key] = streaks.get(key, 0) + 1 if active else 0
    return streaks[key]


def _transition(state, key, firing, down_text, up_text):
    open_pages = state.setdefault("pager_open", [])
    texts = state.setdefault("texts", {})
    if firing and key not in open_pages:
        open_pages.append(key)
        previous = texts.get(key)
        texts[key] = {"text": down_text, "up": None, "open": True,
                      "texted": None, "reminded": False,
                      "owed": bool(previous and (previous.get("texted") or previous.get("owed")))}
        return [down_text]
    if not firing and key in open_pages:
        open_pages.remove(key)
        item = texts.get(key)
        if item is not None:
            if not item.get("texted") and not item.get("owed"):
                texts.pop(key, None)
            else:
                item["open"] = False
                item["up"] = up_text
        return [up_text]
    return []


def health_events(records, state):
    """Return page texts for webhook failure/late health and other stuck sensors."""
    by_sensor = {item["sensor"]: item for item in records}
    both_unknown = all(by_sensor.get(name, {}).get("status") == "unknown" for name in WEBHOOK_SENSORS)
    webhook_answers = any(by_sensor.get(name, {}).get("data", {}).get("webhook_answers") is True
                          for name in WEBHOOK_SENSORS)
    webhook_down = both_unknown and not webhook_answers
    cycles = _streak(state, "webhook", webhook_down)
    events = _transition(state, "webhook", cycles >= WEBHOOK_DOWN_CYCLES,
                         "Hermes: k3dm webhook DOWN (no health for 2 polls). "
                         "Try: make restart-webhook",
                         "Hermes: k3dm webhook recovered")
    if both_unknown and webhook_answers:
        late_cycles = _streak(state, "webhook-late", True)
        events += _transition(state, "webhook-late", late_cycles >= SENSOR_UNKNOWN_CYCLES,
                              "Hermes: k3dm webhook is up, but its health report is late, empty or not readable for 30+ min",
                              "Hermes: k3dm webhook health report is back")
    elif not both_unknown:
        _streak(state, "webhook-late", False)
        events += _transition(state, "webhook-late", False, "", "Hermes: k3dm webhook health report is back")
    for item in records:
        name = item["sensor"]
        if name in WEBHOOK_SENSORS:
            continue
        cycles = _streak(state, f"unknown:{name}", item["status"] == "unknown")
        events += _transition(state, f"unknown:{name}", cycles >= SENSOR_UNKNOWN_CYCLES,
                              f"Hermes: {name} check unknown 30+ min: {item['evidence']}",
                              f"Hermes: {name} check recovered")
    return events


def job_events(state, failure):
    """Return page texts for the Hermes poll job failing (failure = exception name or None)."""
    cycles = _streak(state, "job", failure is not None)
    return _transition(state, "job", cycles >= JOB_FAILURE_CYCLES,
                       f"Hermes: poll job failing ({failure}). "
                       "Check ~/Library/Logs/k3dm-hermes.log",
                       "Hermes: poll job recovered")


def _open_severe(github_get, headers, repo):
    ids = []
    for alert in github_get(f"/repos/{repo}/code-scanning/alerts?state=open&per_page=100",
                            headers):
        if ((alert.get("rule") or {}).get("security_severity_level") or "").lower() in SEVERE:
            ids.append(f"code-scanning #{alert.get('number')}")
    for alert in github_get(f"/repos/{repo}/dependabot/alerts?state=open&per_page=100",
                            headers):
        advisory = alert.get("security_advisory") or {}
        vuln = alert.get("security_vulnerability") or {}
        if ((advisory.get("severity") or vuln.get("severity")) or "").lower() in SEVERE:
            ids.append(f"dependabot #{alert.get('number')}")
    return ids


def security_events(github_get, keychain, state, this_hour, token_service, repo):
    """Once per UTC hour, page on newly opened critical/high CodeQL or Dependabot alerts."""
    if state.get("pager_security_hour") == this_hour:
        return []
    token = keychain(token_service)
    if not token:
        return []
    try:
        current = _open_severe(github_get, {"Authorization": f"token {token}"}, repo)
    except Exception:
        return []
    state["pager_security_hour"] = this_hour
    seen = set(state.get("pager_security_seen", []))
    new = [item for item in current if item not in seen]
    state["pager_security_seen"] = sorted(current)
    texts = state.setdefault("texts", {})
    prefix = "security:"
    open_keys = {prefix + item for item in current}
    for key in [key for key in texts if key.startswith(prefix) and key not in open_keys]:
        del texts[key]
    for item in new:
        key = prefix + item
        texts[key] = {"text": repo, "up": None, "open": True, "texted": None,
                      "reminded": False, "owed": False}
    if not new:
        return []
    return [f"Hermes security: {len(new)} new critical/high alert(s) in {repo}: "
            + ", ".join(new)]


def deliver(state, now, send, budget=10, only_pages=False, notify=None):
    """Send due records in order, with day window, retry, reminder and health accounting."""
    if now is None:
        now = datetime.now().astimezone()
    if now.tzinfo is None or now.utcoffset() is None:
        raise ValueError("now must be timezone-aware")
    now_utc = now.astimezone(timezone.utc)
    local_hour = now.hour
    if local_hour < 7 or local_hour >= 23:
        return []
    day = now.date().isoformat()
    health = state.setdefault("text_health", {"fail_streak": 0, "fail_notified": False,
                                                "limit_day": None})
    counter = state.setdefault("pager_budget", {"day": day, "count": 0})
    if counter.get("day") != day:
        counter.update({"day": day, "count": 0})
    items = state.setdefault("texts", {})
    due = []
    security_by_repo = {}
    for key, item in items.items():
        if key.startswith("repair:") or key.startswith("security:"):
            if only_pages:
                continue
        if key.startswith("security:") and not item.get("texted"):
            security_by_repo.setdefault(item["text"], []).append(key)
        elif key.startswith("repair:"):
            if not item.get("visible", True):
                continue
            if not item.get("texted"):
                due.append((3, key, f"Hermes offers a repair: {item['text']}. Approve it in Slack."))
            elif not item.get("reminded") and (now_utc - datetime.fromisoformat(item["texted"]).astimezone(timezone.utc)).total_seconds() >= 4 * 3600:
                due.append((4, key, f"Hermes still waits for your answer: {item['text']}. Approve it in Slack."))
        elif item.get("open"):
            if not item.get("texted"):
                due.append((0, key, item["text"]))
        elif item.get("up"):
            due.append((1, key, item["up"]))
    for repo, keys in security_by_repo.items():
        ids = sorted(key.removeprefix("security:") for key in keys)
        due.append((2, "security:" + repo, f"Hermes security: {len(ids)} new critical/high alert(s) in {repo}: "
                    + ", ".join(ids)))
    due.sort(key=lambda entry: (entry[0], entry[1]))
    sent = []
    failed = False
    for _priority, key, text in due:
        if counter["count"] >= budget:
            if health.get("limit_day") != day:
                health["limit_day"] = day
                if notify:
                    notify(f"Hermes reached its limit of {budget} texts today. Slack still gets everything.")
            break
        if not send(text):
            failed = True
            break
        counter["count"] += 1
        sent.append(text)
        if key.startswith("security:"):
            for alert_key in security_by_repo[key.removeprefix("security:")]:
                items[alert_key]["texted"] = now_utc.isoformat()
            continue
        item = items[key]
        if key.startswith("repair:") and item.get("texted"):
            item["reminded"] = True
        elif key.startswith("repair:"):
            item["texted"] = now_utc.isoformat()
        elif item.get("open"):
            item["texted"] = now_utc.isoformat()
            item["owed"] = False
        else:
            item["up"] = None
            item["owed"] = False
            items.pop(key, None)
    if failed:
        health["fail_streak"] = health.get("fail_streak", 0) + 1
        if health["fail_streak"] >= 3 and not health.get("fail_notified"):
            health["fail_notified"] = True
            if notify:
                notify("Hermes cannot send texts from this Mac. Slack still gets everything.")
    elif sent:
        health["fail_streak"] = 0
        if health.get("fail_notified"):
            health["fail_notified"] = False
            if notify:
                notify("Hermes can send texts again.")
    return sent
