"""Send hub liveness and alert-delivery signals to the Hostinger Pushgateway."""

from __future__ import annotations

import json
import os
import re
import sys
import tempfile
import time
import urllib.request
from datetime import datetime
from pathlib import Path

ALERTMANAGER_URL = "http://127.0.0.1:19093"
PUSHGATEWAY_URL = "http://127.0.0.1:9091"
ALIVE_JOB = "k3dm-hub-alive"
ALERTS_JOB = "k3dm-hub-alerts"
TIMEOUT = 5


class _NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, req, fp, code, msg, headers, newurl):
        return None


def _opener():
    return urllib.request.build_opener(urllib.request.ProxyHandler({}), _NoRedirect())


def _get_json(opener, url):
    request = urllib.request.Request(url, headers={"Accept": "application/json"})
    with opener.open(request, timeout=TIMEOUT) as response:
        if response.status != 200:
            raise ValueError("unexpected Alertmanager status")
        return json.loads(response.read().decode("utf-8"))


def _read_watchdog(opener, base, now):
    alerts = _get_json(opener, base + '/api/v2/alerts?filter=alertname%3D%22Watchdog%22')
    if not isinstance(alerts, list) or len(alerts) != 1:
        raise ValueError("Watchdog is missing or ambiguous")
    alert = alerts[0]
    status = alert.get("status") if isinstance(alert, dict) else None
    if not isinstance(status, dict) or status.get("state") != "active":
        raise ValueError("Watchdog is not active")
    if status.get("silencedBy") or status.get("inhibitedBy"):
        raise ValueError("Watchdog is silenced or inhibited")
    updated = alert.get("updatedAt")
    if not isinstance(updated, str):
        raise ValueError("Watchdog has no update time")
    stamp = datetime.fromisoformat(updated.replace("Z", "+00:00"))
    if stamp.tzinfo is None:
        raise ValueError("Watchdog update time has no zone")
    age = now - stamp.timestamp()
    if age < -60 or age >= 300:
        raise ValueError("Watchdog update is stale or in the future")


_METRIC = re.compile(r'^(alertmanager_notification_requests_(?:total|failed_total))\{([^}]*)\}\s+([0-9]+(?:\.[0-9]+)?(?:e\+[0-9]+)?)\s*$')
_LABEL = re.compile(r'([a-zA-Z_][a-zA-Z0-9_]*)="((?:[^"\\]|\\.)*)"')


def _read_counters(opener, base):
    request = urllib.request.Request(base + "/metrics", headers={"Accept": "text/plain"})
    with opener.open(request, timeout=TIMEOUT) as response:
        if response.status != 200:
            raise ValueError("unexpected metrics status")
        text = response.read().decode("utf-8")
    result = {}
    for line in text.splitlines():
        match = _METRIC.match(line)
        if not match:
            continue
        labels = dict(_LABEL.findall(match.group(2)))
        integration = labels.get("integration")
        if integration:
            slot = result.setdefault(integration, {})
            key = "total" if match.group(1).endswith("total") and not match.group(1).endswith("failed_total") else "failed"
            value = float(match.group(3))
            if not value.is_integer():
                raise ValueError("non-integer notification counter")
            slot[key] = slot.get(key, 0) + int(value)
    if not result or any(set(v) != {"total", "failed"} for v in result.values()):
        raise ValueError("notification counters are incomplete")
    if any(v["failed"] > v["total"] for v in result.values()):
        raise ValueError("notification counters are inconsistent")
    return result


def _load_state(path):
    try:
        data = json.loads(Path(path).read_text(encoding="utf-8"))
        if not isinstance(data, dict) or not data:
            return None
        for value in data.values():
            if set(value) != {"total", "failed", "blocked"} or type(value["total"]) is not int or type(value["failed"]) is not int or type(value["blocked"]) is not bool:
                return None
        return data
    except (OSError, ValueError, TypeError):
        return None


def _save_state(path, data):
    target = Path(path)
    target.parent.mkdir(mode=0o700, parents=True, exist_ok=True)
    fd, temporary = tempfile.mkstemp(prefix=".hub-heartbeat-", dir=str(target.parent))
    try:
        os.fchmod(fd, 0o600)
        with os.fdopen(fd, "w", encoding="utf-8") as stream:
            json.dump(data, stream, sort_keys=True, separators=(",", ":"))
            stream.write("\n")
            stream.flush()
            os.fsync(stream.fileno())
        os.replace(temporary, target)
        os.chmod(target, 0o600)
    finally:
        try:
            os.unlink(temporary)
        except FileNotFoundError:
            pass


def _blocked_state(counters, previous):
    current = {}
    blocked = False
    for name, values in counters.items():
        old = previous.get(name) if previous else None
        if old is None or values["total"] < old["total"] or values["failed"] < old["failed"]:
            is_blocked = False
        elif values["failed"] > old["failed"]:
            is_blocked = True
        elif values["total"] > old["total"]:
            is_blocked = False
        else:
            is_blocked = old["blocked"]
        current[name] = {**values, "blocked": is_blocked}
        blocked = blocked or is_blocked
    return current, blocked


def _post(opener, base, job, body):
    request = urllib.request.Request(base + "/metrics/job/" + job, data=body.encode("ascii"), method="POST",
                                     headers={"Content-Type": "text/plain; version=0.0.4; charset=utf-8"})
    with opener.open(request, timeout=TIMEOUT) as response:
        return response.status in (200, 202)


def run(*, alertmanager_url=ALERTMANAGER_URL, pushgateway_url=PUSHGATEWAY_URL, role_path=None, state_path=None,
        now=None, opener=None, log=None):
    """Run once. URLs and paths are injectable for isolated tests."""
    log = log or sys.stderr
    role_path = Path(role_path) if role_path else Path(os.environ.get("XDG_CONFIG_HOME") or (Path.home() / ".config")) / "k3d-manager/machine-role"
    try:
        role_matches = role_path.read_text(encoding="utf-8") in ("hub", "hub\n")
    except (OSError, ValueError):
        role_matches = False
    if not role_matches:
        print("k3dm-hub-heartbeat: machine role is not hub", file=log)
        return 1
    state_path = Path(state_path) if state_path else Path.home() / ".local/share/k3d-manager/hub-heartbeat/state.json"
    alertmanager_url = alertmanager_url.rstrip("/")
    pushgateway_url = pushgateway_url.rstrip("/")
    client = opener or _opener()
    try:
        counters = _read_counters(client, alertmanager_url)
        current, blocked = _blocked_state(counters, _load_state(state_path))
        _save_state(state_path, current)
    except Exception as exc:
        counters, blocked = None, True
        print(f"k3dm-hub-heartbeat: notification counters unavailable ({type(exc).__name__})", file=log)
    try:
        watchdog_ok = bool(counters is not None)
        if watchdog_ok:
            _read_watchdog(client, alertmanager_url, time.time() if now is None else now)
    except Exception as exc:
        watchdog_ok = False
        print(f"k3dm-hub-heartbeat: Watchdog check failed ({type(exc).__name__})", file=log)
    if watchdog_ok and not blocked:
        try:
            alerts_sent = _post(client, pushgateway_url, ALERTS_JOB, "k3dm_hub_alerts_work 1\n")
            if not alerts_sent:
                print("k3dm-hub-heartbeat: alerts signal was not accepted", file=log)
        except Exception as exc:
            print(f"k3dm-hub-heartbeat: alerts signal failed ({type(exc).__name__})", file=log)
    try:
        return 0 if _post(client, pushgateway_url, ALIVE_JOB, "k3dm_hub_alive 1\n") else 1
    except Exception as exc:
        print(f"k3dm-hub-heartbeat: alive signal failed ({type(exc).__name__})", file=log)
        return 1
