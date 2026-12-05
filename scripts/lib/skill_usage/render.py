"""Render skill usage metrics with deterministic, allowlisted labels."""
from pathlib import PurePosixPath

WINDOWS = {"7d": 7 * 86400, "30d": 30 * 86400, "all": None}
RULES = ("bugfix", "verify-dispatch", "spec-review")


def _sessions(cache):
    sessions = {}
    for relative, entry in cache.get("files", {}).items():
        p = PurePosixPath(relative)
        key = p.parts[0] if len(p.parts) > 1 and p.parts[0].endswith(".jsonl") is False else p.stem
        # Subagent layout is <uuid>/subagents/<name>.jsonl; top-level is <uuid>.jsonl.
        if len(p.parts) >= 3 and p.parts[1] == "subagents":
            key = p.parts[0]
        elif len(p.parts) == 1:
            key = p.stem
        session = sessions.setdefault(key, {"skill_calls": {}, "user_commands": {}, "triggers": {}, "last_ts": 0,
                                            "bad_lines": 0, "invalid_names": 0})
        scan = entry.get("scan", {})
        session["last_ts"] = max(session["last_ts"], scan.get("last_ts", 0))
        session["bad_lines"] += scan.get("bad_lines", 0)
        session["invalid_names"] += scan.get("invalid_names", 0)
        for kind in ("skill_calls", "user_commands"):
            for name, times in scan.get(kind, {}).items():
                session[kind].setdefault(name, []).extend(times)
        session["triggers"].update(scan.get("triggers", {}))
    return sessions


def render(cache, installed, now, scan_ok=1, last_scan=None):
    sessions = _sessions(cache)
    out = []
    def emit(metric, labels, value):
        label_text = "{" + ",".join(f'{key}="{val}"' for key, val in sorted(labels.items())) + "}" if labels else ""
        out.append(f"{metric}{label_text} {value}")
    emit("k3dm_skill_sessions_scanned", {}, len(sessions))
    emit("k3dm_skill_cache_sessions", {}, len(sessions))
    emit("k3dm_skill_bad_lines", {}, sum(s["bad_lines"] for s in sessions.values()))
    emit("k3dm_skill_invalid_names", {}, sum(s["invalid_names"] for s in sessions.values()))
    emit("k3dm_skill_scan_ok", {}, scan_ok)
    emit("k3dm_skill_last_scan_timestamp_seconds", {}, now if last_scan is None else last_scan)
    skill_last = {skill: 0 for skill in installed}
    for skill, mode in sorted(installed.items()):
        emit("k3dm_skill_installed", {"skill": skill, "mode": mode}, 1)
        for by, field in (("skill_tool", "skill_calls"), ("slash_command", "user_commands")):
            times = [t for s in sessions.values() for t in s[field].get(skill, [])]
            if times:
                skill_last[skill] = max(skill_last[skill], max(times))
            for window, seconds in WINDOWS.items():
                value = sum(1 for t in times if seconds is None or now - seconds <= t <= now)
                emit("k3dm_skill_invocations", {"skill": skill, "by": by, "window": window}, value)
        emit("k3dm_skill_last_used_timestamp_seconds", {"skill": skill}, skill_last[skill])
    for rule in RULES:
        for window, seconds in WINDOWS.items():
            eligible = [s for s in sessions.values() if s["triggers"].get(rule)
                        and (seconds is None or now - seconds <= s["last_ts"] <= now)]
            missed = sum(1 for s in eligible if not s["skill_calls"].get(rule) and not s["user_commands"].get(rule))
            emit("k3dm_skill_opportunity_sessions", {"skill": rule, "window": window}, len(eligible))
            emit("k3dm_skill_missed_sessions", {"skill": rule, "window": window}, missed)
    return "\n".join(out) + "\n"
