"""Bounded, read-only facts from local origins and the app cluster."""

import concurrent.futures
import json
import re
import subprocess


def kube_result(code, stderr):
    if code == 0:
        return "answered"
    message = stderr.lower()
    rules = (("not_configured", ("does not exist", "context")),
             ("refused", ("was refused", "connection refused")),
             ("timed_out", ("deadline exceeded", "i/o timeout", "timed out", "handshake timeout")),
             ("not_resolved", ("no such host",)),
             ("unauthorised", ("must be logged in", "provide credentials", "forbidden")),
             ("server_error", ("error on the server", "internalerror", "serviceunavailable")))
    for result, phrases in rules:
        if result == "not_configured":
            if all(phrase in message for phrase in phrases):
                return result
        elif any(phrase in message for phrase in phrases):
            return result
    return "other"


def _kubectl(runner, context, resource):
    if not context:
        return None
    code, stdout, stderr = runner(["kubectl", "--context", context, "get", "--raw", resource,
                                  "--request-timeout=5s"], 8)
    return code, stdout, kube_result(code, stderr)


def app_api(runner, context):
    result = _kubectl(runner, context, "/readyz")
    if result is None:
        return None
    code, _stdout, transport = result
    return {"exit_status": code, "transport_result": transport}


def app_workloads(runner, context, namespace="shopping-cart-apps"):
    result = _kubectl(runner, context,
                      f"/apis/apps/v1/namespaces/{namespace}/deployments?limit=100")
    if result is None:
        return None
    code, stdout, transport = result
    data = {"exit_status": code, "transport_result": transport}
    if code == 0:
        try:
            payload = json.loads(stdout)
        except (TypeError, ValueError) as exc:
            raise ValueError("invalid deployment response") from exc
        if not isinstance(payload, dict) or not isinstance(payload.get("items"), list):
            raise ValueError("invalid deployment response")
        items = payload["items"]
        data.update(total=len(items), not_ready=sum(
            (item.get("spec", {}).get("replicas", 1) > item.get("status", {}).get("readyReplicas", 0))
            for item in items if isinstance(item, dict)))
    return data


def origins(config=None):
    if config is None:
        from hermes.sensors import CLOUDFLARED_CONFIG
        config = CLOUDFLARED_CONFIG
    result = {}
    host = None
    address_re = re.compile(r"http://127\.0\.0\.\d{1,3}:\d{1,5}")
    try:
        lines = open(config, encoding="utf-8")
    except OSError:
        return result
    with lines:
        for raw in lines:
            line = raw.strip()
            match = re.match(r"-?\s*hostname:\s*(.+)$", line)
            if match:
                host = match.group(1).strip().strip("\"'")
            elif line.startswith("service:") and host:
                service = line.split(":", 1)[1].strip().strip("\"'")
                if host not in result and address_re.fullmatch(service):
                    result[host] = service
    return result


def _origin_one(runner, host, address):
    try:
        code, stdout, _stderr = runner(["curl", "-s", "--max-time", "3", "-o", "/dev/null",
                                       "-w", "%{http_code}", "-H", f"Host: {host}", "--",
                                       address + "/"], 5)
        exit_status = code
        status = stdout.strip() if code == 0 and re.fullmatch(r"\d{3}", stdout.strip()) else "000"
        result = "answered" if code == 0 else {7: "refused", 28: "timed_out"}.get(code, "other")
    except subprocess.TimeoutExpired:
        exit_status, status, result = None, "000", "timed_out"
    return {"host": host, "code": status, "exit_status": exit_status,
            "transport_result": result}


def local_origins(runner, record, origin_map):
    data = record.get("data") if isinstance(record, dict) else None
    hosts = data.get("hosts", []) if isinstance(data, dict) else []
    targets = [(row.get("host"), origin_map.get(row.get("host"))) for row in hosts
               if isinstance(row, dict) and row.get("healthy") is False and origin_map.get(row.get("host"))]
    targets = targets[:20]
    if not targets:
        return None
    with concurrent.futures.ThreadPoolExecutor(max_workers=len(targets)) as pool:
        rows = list(pool.map(lambda pair: _origin_one(runner, *pair), targets))
    return {"hosts": rows}
