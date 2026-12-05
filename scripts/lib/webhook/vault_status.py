"""Bounded, read-only Vault health probes for the cloud diagnostics job."""

import json
import re
from datetime import datetime, timezone


_CONTEXTS = {"hub": "k3d-k3d-cluster", "hostinger": "ubuntu-hostinger"}
_POD_PHASES = {"Pending", "Running", "Succeeded", "Failed", "Unknown"}
_ERROR_MARKERS = {
    "timeout": ("client.timeout", "context deadline exceeded", "i/o timeout"),
    "not_found": ("notfound", "not found"),
    "unreachable": ("connection refused", "no such host", "unable to connect"),
}


def _probe(context, *args):
    return ["kubectl", "--context", context, "--request-timeout=10s", *args]


PROBES = {
    "k3d-k3d-cluster": [
        _probe("k3d-k3d-cluster", "get", "--raw", "/readyz"),
        _probe("k3d-k3d-cluster", "-n", "secrets", "get", "pod", "vault-0", "-o",
               'jsonpath=K3DM|{.status.phase}|{.status.conditions[?(@.type=="Ready")].status}|{.status.containerStatuses[?(@.name=="vault")].restartCount}|END'),
        _probe("k3d-k3d-cluster", "get", "--raw",
               "/api/v1/namespaces/secrets/services/vault:8200/proxy/v1/sys/seal-status"),
        _probe("k3d-k3d-cluster", "get", "clustersecretstore", "vault-backend", "-o",
               'jsonpath=K3DM|{.status.conditions[?(@.type=="Ready")].status}|{.status.conditions[?(@.type=="Ready")].reason}|{.status.conditions[?(@.type=="Ready")].lastTransitionTime}|END'),
        _probe("k3d-k3d-cluster", "-n", "secrets", "get", "cronjob", "vault-unseal-watchdog", "-o",
               'jsonpath=K3DM|{.spec.suspend}|{.status.lastScheduleTime}|{.status.lastSuccessfulTime}|END'),
    ],
    "ubuntu-hostinger": [
        _probe("ubuntu-hostinger", "get", "--raw", "/readyz"),
        _probe("ubuntu-hostinger", "-n", "secrets", "get", "pod", "vault-0", "-o",
               'jsonpath=K3DM|{.status.phase}|{.status.conditions[?(@.type=="Ready")].status}|{.status.containerStatuses[?(@.name=="vault")].restartCount}|END'),
        _probe("ubuntu-hostinger", "get", "--raw",
               "/api/v1/namespaces/secrets/services/vault:8200/proxy/v1/sys/seal-status"),
        _probe("ubuntu-hostinger", "get", "clustersecretstore", "vault-backend", "-o",
               'jsonpath=K3DM|{.status.conditions[?(@.type=="Ready")].status}|{.status.conditions[?(@.type=="Ready")].reason}|{.status.conditions[?(@.type=="Ready")].lastTransitionTime}|END'),
        _probe("ubuntu-hostinger", "-n", "secrets", "get", "cronjob", "vault-unseal-watchdog", "-o",
               'jsonpath=K3DM|{.spec.suspend}|{.status.lastScheduleTime}|{.status.lastSuccessfulTime}|END'),
    ],
}


def _error(rc, output, timed_out):
    if timed_out:
        return "timeout"
    lowered = output.lower()
    for name, markers in _ERROR_MARKERS.items():
        if any(marker in lowered for marker in markers):
            return name
    return "parse" if rc == 0 else "error"


def _first_match(output):
    for line in output.splitlines():
        match = re.match(r"^K3DM\|(.*)\|END$", line.strip())
        if match:
            return match.group(1).split("|")
    return None


def _first_json(output):
    for line in output.splitlines():
        try:
            value = json.loads(line.strip())
        except (TypeError, ValueError):
            continue
        if isinstance(value, dict):
            return value
    return None


def _bool(value):
    if isinstance(value, bool):
        return value
    return "unknown"


def _bounded(value, pattern):
    if isinstance(value, str) and re.fullmatch(pattern, value):
        return value
    return None


def _timestamp(value):
    if not isinstance(value, str) or not value:
        return None, None
    try:
        parsed = datetime.fromisoformat(value.replace("Z", "+00:00"))
        if parsed.tzinfo is None:
            return None, None
        parsed = parsed.astimezone(timezone.utc)
    except ValueError:
        return None, None
    return parsed.isoformat(timespec="seconds").replace("+00:00", "Z"), parsed.timestamp()


def _utc_now(now):
    return datetime.fromtimestamp(now, timezone.utc).isoformat(timespec="seconds").replace("+00:00", "Z")


def collect(context, provider, spawn, now):
    """Collect five fixed probes and return a bounded, truthful status object."""
    if context not in PROBES or _CONTEXTS.get(provider) != context:
        raise ValueError("unsupported Vault status target")
    raw = []
    errors = {}
    for index, cmd in enumerate(PROBES[context]):
        rc, output, timed_out = spawn(cmd, timeout=15)
        output = output if isinstance(output, str) else ""
        if index == 0:
            ok = rc == 0 and not timed_out and any(line.strip() == "ok" for line in output.splitlines())
            raw.append(ok)
            if not ok:
                errors["kubernetes_api"] = _error(rc, output, timed_out)
        elif timed_out or rc != 0:
            raw.append(None)
            errors[{1: "vault_pod", 2: "vault", 3: "secret_store", 4: "unseal_watchdog"}[index]] = _error(rc, output, timed_out)
        elif index in (1, 3, 4):
            values = _first_match(output)
            expected = {1: 3, 3: 3, 4: 3}[index]
            raw.append(values if values is not None and len(values) == expected else None)
            if raw[-1] is None:
                errors[{1: "vault_pod", 3: "secret_store", 4: "unseal_watchdog"}[index]] = "parse"
        else:
            value = _first_json(output)
            raw.append(value)
            if value is None:
                errors["vault"] = "parse"

    api_ok = raw[0]
    vault = {"reachable": "unknown", "initialized": "unknown", "sealed": "unknown", "type": None,
             "version": None, "pod_phase": "unknown", "pod_ready": "unknown", "restarts": None}
    store = {"name": "vault-backend", "ready": "unknown", "reason": None, "age_seconds": None}
    watchdog = {"suspended": "unknown", "last_success_at": None, "age_seconds": None, "state": "unknown"}
    if api_ok:
        pod = raw[1]
        seal = raw[2]
        store_values = raw[3]
        watchdog_values = raw[4]
        if isinstance(pod, list):
            vault["pod_phase"] = pod[0] if pod[0] in _POD_PHASES else "unknown"
            vault["pod_ready"] = True if pod[1] == "True" else False if pod[1] == "False" else "unknown"
            if re.fullmatch(r"[0-9]{1,6}", pod[2]):
                vault["restarts"] = int(pod[2])
        if isinstance(seal, dict):
            vault["reachable"] = True
            vault["initialized"] = _bool(seal.get("initialized"))
            vault["sealed"] = _bool(seal.get("sealed"))
            vault["type"] = _bounded(seal.get("type"), r"[a-z0-9_-]{1,32}")
            vault["version"] = _bounded(seal.get("version"), r"[0-9A-Za-z.+_-]{1,40}")
        else:
            vault["reachable"] = False
        if isinstance(store_values, list):
            store["ready"] = True if store_values[0] == "True" else False if store_values[0] == "False" else "unknown"
            store["reason"] = _bounded(store_values[1], r"[A-Za-z]{1,40}")
            _, transition = _timestamp(store_values[2])
            if transition is not None:
                store["age_seconds"] = max(0, int(now - transition))
        if isinstance(watchdog_values, list):
            suspended = True if watchdog_values[0] == "true" else False if watchdog_values[0] == "false" else "unknown"
            watchdog["suspended"] = suspended
            schedule_at, schedule_epoch = _timestamp(watchdog_values[1])
            success_at, success_epoch = _timestamp(watchdog_values[2])
            if success_at and success_epoch <= now + 300:
                watchdog["last_success_at"] = success_at
                watchdog["age_seconds"] = max(0, int(now - success_epoch))
            if suspended is True:
                watchdog["state"] = "suspended"
            elif suspended is False and success_epoch is not None:
                if success_epoch > now + 300:
                    watchdog["state"] = "unknown"
                else:
                    watchdog["state"] = "fresh" if now - success_epoch <= 900 else "stale"
            elif suspended is False and schedule_epoch is not None:
                watchdog["state"] = "stale"

    bad = (vault["reachable"] is False or vault["sealed"] is True or vault["initialized"] is False
           or vault["pod_ready"] is False or store["ready"] is False
           or watchdog["state"] in {"stale", "suspended"})
    good = (api_ok and vault["reachable"] is True and vault["sealed"] is False
            and vault["initialized"] is True and vault["pod_ready"] is True
            and store["ready"] is True and watchdog["state"] == "fresh")
    overall = "unknown" if not api_ok else "healthy" if good else "degraded" if bad else "unknown"
    values = [api_ok, *vault.values(), *store.values(), *watchdog.values()]
    partial = any(value == "unknown" or value is None for value in values)
    api_error = errors.get("kubernetes_api", "error")
    api_state = api_error if api_error in {"timeout", "unreachable"} else "error"
    return {"schema": 1, "provider": provider, "checked_at": _utc_now(now),
            "kubernetes_api": {"state": "ok" if api_ok else api_state},
            "vault": vault, "secret_store": store, "unseal_watchdog": watchdog,
            "overall": overall, "partial": partial, "errors": errors}


def render(result):
    """Return canonical JSON, enforcing the job-status transport window."""
    rendered = json.dumps(result, sort_keys=True, separators=(",", ":"))
    if len(rendered.encode("utf-8")) > 1800:
        raise ValueError("Vault status result exceeds 1800 bytes")
    return rendered
