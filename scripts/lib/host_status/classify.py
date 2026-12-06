"""Map collected host facts to operator-facing states."""


def classify(name, facts, webhook_state=None):
    if facts["launchd_status"] == "unavailable":
        return "unknown"
    if facts["launchd_status"] == "not_loaded":
        return "down"
    if name == "hermes":
        return "healthy" if facts["marker_fresh"] else "down"
    if name == "cloud-bridge":
        return "healthy" if facts["state"] == "running" and facts["marker_fresh"] else "down"
    if facts["state"] != "running":
        return "down"
    if name == "webhook":
        if facts["probe_status"] == "no_credential":
            return "unknown"
        if facts["probe_status"] == "degraded":
            return "degraded"
        if facts["probe_status"] == "ok":
            return "healthy"
        return "down"
    if facts["connector_status"] in {None, "invalid"}:
        return "unknown"
    if facts["connector_status"] == "zero":
        return "connector_down"
    if webhook_state == "down":
        return "origin_down"
    return "healthy"
