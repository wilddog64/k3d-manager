"""Urgent bug facts for the t-rex waiting source."""
from datetime import date
from pathlib import Path

from chat_questions import clean
from urgent_bugs import fix_states, parse_bug, spec_targets
import trex_projects


def _rows(events):
    grouped = {}
    for event in events:
        key = (event.get("version"), event.get("slug"))
        grouped.setdefault(key, []).append(event)
    rows = []
    for (version, slug), items in grouped.items():
        starts = [event for event in items if event.get("event") == "start"]
        if not starts or any(event.get("event") in ("land", "abandon", "close") for event in items):
            continue
        roles = [event.get("role") for event in items if event.get("event") in ("start", "link") and event.get("role")]
        role = roles[-1] if roles else ""
        if role in ("review", "verify"):
            continue
        life = [event for event in items if event.get("event") in ("start", "resume", "codex_exit", "agent_exit")]
        if not life:
            continue
        last = life[-1]
        rows.append({"version": version, "slug": slug, "role": role,
                     "exited": last.get("event") in ("codex_exit", "agent_exit"),
                     "exit_rc": last.get("exit")})
    return rows


def collect(root, names, events, worktree_root, now):
    root = Path(root)
    today = date.fromtimestamp(now)
    result = {name: {"read": "unknown", "open": [], "more": 0, "no_priority": 0,
                     "resolved_read": "unknown", "resolved": []} for name in names}
    directory = root / "docs/bugs"
    try:
        files = sorted(path for path in directory.glob("*.md") if path.is_file())
        if not files:
            return result, False
        parsed = []
        for path in files:
            text = path.read_text(encoding="utf-8")
            fields = parse_bug(path.name, text, today)
            owners = trex_projects._bug_owners(path.name, text.splitlines(), names)
            parsed.append((path, text, fields, owners))
    except (OSError, UnicodeError, ValueError):
        return result, False

    rows = None if events is None else _rows(events)
    resolved_ts = {}
    if events is not None:
        by_run = {}
        for event in events:
            by_run.setdefault((event.get("version"), event.get("slug")), []).append(event)
        for (version, slug), items in by_run.items():
            lands = [event for event in items if event.get("event") == "land" and
                     type(event.get("ts")) in (int, float) and 0 <= now - event["ts"] <= 86400]
            if not lands:
                continue
            roles = [event.get("role") for event in items if event.get("event") in ("start", "link") and event.get("role")]
            if roles and roles[-1] in ("review", "verify"):
                continue
            target = spec_targets(root, worktree_root, version, slug)
            if target is None:
                continue
            relative_spec, named_bugs = target
            ts = max(event["ts"] for event in lands)
            for path, _, _, _ in parsed:
                relative_path = path.relative_to(root).as_posix()
                if relative_path == relative_spec or path.name in named_bugs:
                    resolved_ts[relative_path] = max(resolved_ts.get(relative_path, 0), ts)
    for name in names:
        open_docs = [item for item in parsed if name in item[3] and not item[2]["closed"]]
        urgent = [item for item in open_docs if item[2]["priority"] in ("P0", "P1")]
        missing = [item for item in open_docs if not item[2]["priority"]]
        states = fix_states(root, rows, worktree_root, [{"path": item[0].relative_to(root).as_posix(),
                                                         "name": item[2]["name"]} for item in urgent])
        urgent.sort(key=lambda item: (0 if item[2]["priority"] == "P0" else 1,
                                      0 if item[2]["age"] is None else 1,
                                      -(item[2]["age"] or 0)))
        result[name]["read"] = "ok"
        result[name]["no_priority"] = len(missing)
        result[name]["open"] = [{"file": clean(item[2]["name"], 200),
                                 "priority": item[2]["priority"], "age_days": item[2]["age"],
                                 "waiting_on": clean(item[2]["waiting"], 100),
                                 "fix": states.get(item[0].relative_to(root).as_posix(),
                                                   {"state": "unknown", "slug": None})}
                                for item in urgent[:30]]
        result[name]["more"] = max(0, len(urgent) - 30)
        result[name]["resolved_read"] = "unknown" if events is None else "ok"
        if events is None:
            continue
        resolved = []
        for path, _, bug, owners in parsed:
            relative_path = path.relative_to(root).as_posix()
            if (name in owners and bug["priority"] in ("P0", "P1") and bug["closed"]
                    and relative_path in resolved_ts):
                resolved.append({"file": clean(bug["name"], 200), "priority": bug["priority"],
                                 "resolved_ts": resolved_ts[relative_path], "_path": relative_path})
        resolved.sort(key=lambda item: -item["resolved_ts"])
        result[name]["resolved"] = [{key: value for key, value in item.items() if key != "_path"}
                                     for item in resolved[:10]]
    return result, True
