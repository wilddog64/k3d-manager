"""Fixed, evidence-only incident cause rules. This module performs no I/O."""

CAUSES = ("check_missing", "tunnel_or_edge", "service_behind",
          "app_cluster_unreachable", "app_not_ready")
SOURCES = ("reachability", "local_origins", "tunnel_ready", "app_api", "app_workloads")


def _rows(bundle):
    if not isinstance(bundle, dict) or bundle.get("schema_version") != 2:
        return {}
    sources = bundle.get("sources")
    if not isinstance(sources, list):
        return {}
    return {row.get("name"): row for row in sources if isinstance(row, dict)
            and row.get("name") in SOURCES and row.get("collection_result") == "ok"}


def _findings(rows):
    missing_by_cause = {
        "check_missing": ("reachability",),
        "tunnel_or_edge": ("reachability", "local_origins", "tunnel_ready"),
        "service_behind": ("reachability", "local_origins"),
        "app_cluster_unreachable": ("app_api",),
        "app_not_ready": ("app_workloads",),
    }
    def missing(cause):
        return [name for name in missing_by_cause[cause] if name not in rows]
    result = []
    reach = rows.get("reachability", {}).get("data", {})
    failing = {item.get("host") for item in reach.get("hosts", [])
               if isinstance(item, dict) and item.get("healthy") is False}
    local_rows = rows.get("local_origins", {}).get("data", {}).get("hosts", [])
    local = {}
    for item in local_rows:
        if not isinstance(item, dict):
            continue
        code = item.get("code", "?")
        local[item.get("host")] = (item.get("transport_result") == "answered" and
                                     isinstance(code, str) and len(code) == 3 and code.isdigit() and
                                     (200 <= int(code) <= 399 or int(code) in (401, 403)))
    ready = rows.get("tunnel_ready", {}).get("data", {}).get("connector_status")
    api = rows.get("app_api", {}).get("data", {}).get("transport_result")
    workload = rows.get("app_workloads", {}).get("data", {})
    verdicts = {}
    verdicts["check_missing"] = ("supported" if "reachability" not in rows else "contradicted")
    up = [host for host in failing if local.get(host) is True]
    down = [host for host in failing if host in local and not local[host]]
    verdicts["tunnel_or_edge"] = ("supported" if failing and len(up) == len(failing) else
        "contradicted" if failing and len(down) == len(failing) and ready == "ready" else
        "possible" if up or ready == "zero" else "insufficient_evidence")
    verdicts["service_behind"] = ("supported" if failing and len(down) == len(failing) else
        "contradicted" if failing and len(up) == len(failing) else
        "possible" if down else "insufficient_evidence")
    verdicts["app_cluster_unreachable"] = ("supported" if api in ("refused", "timed_out", "not_resolved") else
        "contradicted" if api in ("answered", "unauthorised") else
        "possible" if api == "server_error" else "insufficient_evidence")
    not_ready, total = workload.get("not_ready"), workload.get("total")
    verdicts["app_not_ready"] = ("supported" if isinstance(not_ready, int) and not_ready > 0 else
        "contradicted" if isinstance(total, int) and total > 0 and not_ready == 0 else
        "insufficient_evidence")
    for cause in CAUSES:
        result.append({"cause": cause, "verdict": verdicts[cause], "missing": missing(cause)})
    return result


def scope(bundle):
    rows = _rows(bundle)
    verdict = rows.get("reachability", {}).get("data", {}).get("verdict")
    return {"edge-down": "all_sites", "single-service": "some_sites", "ok": "no_site"}.get(verdict, "unknown")


def classify(bundle):
    rows = _rows(bundle)
    if not isinstance(bundle, dict) or bundle.get("schema_version") != 2 or not isinstance(bundle.get("sources"), list):
        return [{"cause": cause, "verdict": "insufficient_evidence",
                 "missing": list({"check_missing": ("reachability",),
                                  "tunnel_or_edge": ("reachability", "local_origins", "tunnel_ready"),
                                  "service_behind": ("reachability", "local_origins"),
                                  "app_cluster_unreachable": ("app_api",),
                                  "app_not_ready": ("app_workloads",)}[cause])} for cause in CAUSES]
    return _findings(rows)
