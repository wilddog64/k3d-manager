"""Collect allowlisted launchd, marker and loopback HTTP facts."""
import importlib.machinery
import importlib.util
import json
import math
import os
import re
import subprocess
import urllib.error
import urllib.request
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]
HEARTBEAT_PATH = ROOT / "bin" / "k3dm-heartbeat"
SPEC = importlib.util.spec_from_loader("host_status_heartbeat", importlib.machinery.SourceFileLoader(
    "host_status_heartbeat", str(HEARTBEAT_PATH)))
HEARTBEAT = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(HEARTBEAT)
LABELS = {"hermes": "com.k3d-manager.hermes", "webhook": "com.k3d-manager.webhook",
          "cloud-bridge": "com.k3d-manager.cloud-bridge",
          "cloudflare-tunnel": "com.k3d-manager.cloudflare-tunnel"}
MARKERS = {"hermes": Path.home() / ".k3dm/hermes/heartbeat.timestamp",
           "cloud-bridge": Path.home() / ".k3d-manager/cloud-bridge/heartbeat.timestamp"}
WEBHOOK_URL = "http://127.0.0.1:7443/api/v1/health?quick=1"
WEBHOOK_TIMEOUT_SECONDS = 15
LISTENER_RE = re.compile(r"(127\.0\.0\.1|\[::1\]):(\d+) \(LISTEN\)")
LSOF = "/usr/sbin/lsof"


def _run(argv, runner=subprocess.run):
    uid = str(os.getuid())
    allowed = [["launchctl", "print", f"gui/{uid}/{label}"] for label in LABELS.values()]
    allowed.append([LSOF, "-nP", "-iTCP", "-sTCP:LISTEN", "-a", "-c", "cloudflared"])
    if argv not in allowed:
        raise ValueError("command is not allowlisted")
    return runner(argv, capture_output=True, text=True, timeout=5, check=False)


def _launchd(name, runner=_run):
    label = LABELS[name]
    try:
        result = runner(["launchctl", "print", f"gui/{os.getuid()}/{label}"])
    except (subprocess.TimeoutExpired, OSError):
        return {"launchd_status": "unavailable", "state": None, "pid": None, "last_exit_code": None}
    if result.returncode:
        if result.returncode == 113 and "Could not find service" in (result.stdout + result.stderr):
            return {"launchd_status": "not_loaded", "state": None, "pid": None, "last_exit_code": None}
        return {"launchd_status": "unavailable", "state": None, "pid": None, "last_exit_code": None}
    state, pid, exit_code = None, None, None
    for line in result.stdout.splitlines():
        if not line.startswith("\t") or line.startswith("\t\t") or " = " not in line:
            continue
        key, value = line.strip().split(" = ", 1)
        if key == "state":
            state = value if value in {"running", "not running", "waiting", "exited"} else "other"
        elif key in {"pid", "last exit code"}:
            if key == "last exit code" and value == "(never exited)":
                continue
            try:
                parsed = int(value)
            except ValueError:
                continue
            if key == "pid":
                pid = parsed
            else:
                exit_code = parsed
    return {"launchd_status": "loaded", "state": state, "pid": pid, "last_exit_code": exit_code}


def _marker(path, now, age_limit):
    fresh = HEARTBEAT._marker_fresh(path, age_limit, now)
    try:
        value = float(Path(path).expanduser().read_text(encoding="ascii").strip())
        age = int(now - value) if math.isfinite(value) else None
    except (OSError, ValueError, TypeError):
        age = None
    return fresh, age


class _NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, request, response, code, message, headers, new_url):
        return None


def _connector(runner=_run, opener=None):
    try:
        result = runner([LSOF, "-nP", "-iTCP", "-sTCP:LISTEN", "-a", "-c", "cloudflared"])
    except (subprocess.TimeoutExpired, OSError):
        return None, None, None
    if result.returncode:
        return None, None, None
    match = LISTENER_RE.search(result.stdout)
    if not match:
        return None, None, None
    host, port = match.groups()
    host = "[::1]" if host == "[::1]" else host
    url = f"http://{host}:{port}/ready"
    client = opener or urllib.request.build_opener(urllib.request.ProxyHandler({}), _NoRedirect()).open
    try:
        response = client(url, timeout=2)
        http_status = response.status
        with response:
            body = response.read(65536)
    except urllib.error.HTTPError as error:
        http_status = error.code
        try:
            body = error.read(65536)
        except OSError:
            return "invalid", None, None
    except (OSError, TimeoutError, ValueError):
        return None, None, None
    try:
        payload = json.loads(body)
        status, ready = payload.get("status"), payload.get("readyConnections")
        if (not isinstance(payload, dict) or isinstance(status, bool) or not isinstance(status, int) or
                isinstance(ready, bool) or not isinstance(ready, int) or ready < 0):
            raise ValueError
    except (ValueError, TypeError, AttributeError):
        return "invalid", None, None
    if ready == 0 and http_status in {200, 503}:
        return "zero", status, 0
    if http_status == 200 and status == 200 and ready > 0:
        return "ready", status, ready
    return "invalid", status, ready


def collect(now=None, webhook_url=WEBHOOK_URL, runner=_run, opener=None):
    import time
    now = int(time.time()) if now is None else now
    services = {}
    for name in ("hermes", "webhook", "cloud-bridge", "cloudflare-tunnel"):
        facts = _launchd(name, runner)
        facts.update(marker_fresh=None, marker_age_seconds=None, probe_status=None, all_ok=None,
                     connector_status=None, ready_connections=None, ready_http_status=None)
        if name in MARKERS:
            limit = 1200 if name == "hermes" else 180
            facts["marker_fresh"], facts["marker_age_seconds"] = _marker(MARKERS[name], now, limit)
        elif facts["launchd_status"] == "loaded" and facts["state"] == "running" and name == "webhook":
            try:
                responsive, all_ok = HEARTBEAT._webhook({"webhook_url": webhook_url}, WEBHOOK_TIMEOUT_SECONDS)
                facts["probe_status"] = "ok" if responsive and all_ok else "degraded" if responsive else "failed"
                facts["all_ok"] = all_ok if responsive else None
            except (ValueError, subprocess.TimeoutExpired, OSError):
                facts["probe_status"] = "no_credential"
        elif facts["launchd_status"] == "loaded" and facts["state"] == "running" and name == "cloudflare-tunnel":
            status, http_status, ready = _connector(runner, opener)
            facts.update(connector_status=status, ready_http_status=http_status, ready_connections=ready)
        services[name] = facts
    return {"observed_at": int(now), "services": services}
