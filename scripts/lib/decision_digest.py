"""Read-only decision and landing digest helpers."""

import datetime as dt
import json
import re
from pathlib import Path

from waiting_queue import clean


DATE_RE = re.compile(r"\b(\d{4}-\d{2}-\d{2})\b")
QUOTE_RE = re.compile(r'"([^"\r\n]*)"')
FIELD_RE = re.compile(r"^\*\*(Approval|Intent approved):\*\*\s*(.*)$", re.I)
DONE = ("LANDED", "VERIFIED", "LIVE-VERIFIED", "CLOSED", "SUPERSEDED")


def _valid_date(line):
    for match in DATE_RE.finditer(line):
        try:
            return dt.date.fromisoformat(match.group(1)).isoformat()
        except ValueError:
            continue
    return None


def approval(text):
    """Classify only the documented approval fields in the first 25 lines."""
    fields = {"Approval": [], "Intent approved": []}
    for line in str(text).splitlines()[:25]:
        match = FIELD_RE.match(line)
        if match:
            key = "Approval" if match.group(1).lower() == "approval" else "Intent approved"
            fields[key].append(match.group(2).strip())
    primary = fields["Approval"][0] if fields["Approval"] else None
    intent = fields["Intent approved"][0] if fields["Intent approved"] else None
    line = primary if primary is not None else intent
    if line is None:
        return {"state": "none", "date": None, "quote": None}
    first = re.match(r"([A-Za-z]+)\b", line)
    word = first.group(1).lower() if first else ""
    state = "none"
    if word == "standing":
        state = "standing"
    elif word == "pending":
        state = "pending"
    elif word in ("operator", "explicit", "approved") and _valid_date(line):
        state = "operator"
    elif intent is not None and intent.lower().startswith("standing"):
        state, line = "standing", intent
    quote_match = QUOTE_RE.search(line)
    return {"state": state, "date": _valid_date(line),
            "quote": quote_match.group(1) if quote_match else None}


def _event_time(event):
    value = event.get("ts")
    if isinstance(value, (int, float)) and not isinstance(value, bool):
        try:
            return dt.datetime.fromtimestamp(value, dt.timezone.utc)
        except (OverflowError, OSError):
            return None
    if isinstance(value, str):
        try:
            parsed = dt.datetime.fromisoformat(value.replace("Z", "+00:00"))
            return parsed.replace(tzinfo=dt.timezone.utc) if parsed.tzinfo is None else parsed.astimezone(dt.timezone.utc)
        except ValueError:
            return None
    return None


def landings(lines, since):
    """Return in-window landings and the count of malformed ledger lines."""
    if isinstance(since, dt.date) and not isinstance(since, dt.datetime):
        since = dt.datetime.combine(since, dt.time.min, dt.timezone.utc)
    elif since.tzinfo is None:
        since = since.replace(tzinfo=dt.timezone.utc)
    events = []
    broken = 0
    for line in lines:
        try:
            event = json.loads(line)
            if not isinstance(event, dict):
                raise ValueError("not object")
            stamp = _event_time(event)
            if stamp is None:
                raise ValueError("missing timestamp")
            events.append((stamp, event))
        except (ValueError, TypeError, json.JSONDecodeError):
            broken += 1
    result = []
    starts = {}
    for stamp, event in events:
        key = (event.get("repo"), event.get("version"), event.get("slug"))
        if event.get("event") == "start" and all(key):
            starts.setdefault(key, []).append((stamp, event))
    for stamp, event in events:
        if event.get("event") != "land" or stamp < since:
            continue
        key = (event.get("repo"), event.get("version"), event.get("slug"))
        matches = [(start_stamp, start) for start_stamp, start in starts.get(key, []) if start_stamp <= stamp]
        selected = max(matches, key=lambda item: item[0])[1] if matches else {}
        result.append({"date": stamp.astimezone().date().isoformat(), "repo": event.get("repo", ""),
                       "version": event.get("version", ""), "slug": event.get("slug", ""),
                       "spec": selected.get("spec")})
    return sorted(result, key=lambda item: (item["date"], item["slug"]), reverse=True), broken


def _first_field(text, name):
    match = re.search(r"^\*\*" + re.escape(name) + r":\*\*\s*(.*)$", text, re.I | re.M)
    return match.group(1).strip() if match else ""


def _first_word(value):
    return value.split(maxsplit=1)[0].rstrip("—-:,;") if value else ""


def _doc(path):
    text = path.read_text(encoding="utf-8")
    title = next((line.lstrip("# ").strip() for line in text.splitlines() if line.startswith("#")), path.stem)
    return text, title


def _rows(items, heading):
    if not items:
        return ["none"]
    rows = [f"{heading}: {len(items)}"]
    rows.extend(f"- {item}" for item in items[:20])
    if len(items) > 20:
        rows.append(f"… and {len(items) - 20} more")
    return rows


def build(repo_root, since, *, ledger_path=None, queue_items=None, now=None):
    """Build all four sections; source errors remain visibly unknown."""
    root = Path(repo_root)
    if now is None:
        now = dt.datetime.now(dt.timezone.utc)
    if now.tzinfo is None:
        now = now.replace(tzinfo=dt.timezone.utc)
    start = since if isinstance(since, dt.datetime) else now - dt.timedelta(days=since)
    if start.tzinfo is None:
        start = start.replace(tzinfo=dt.timezone.utc)
    docs = {}
    for folder in (root / "docs/plans", root / "docs/bugs"):
        if folder.exists():
            for path in folder.glob("*.md"):
                docs[path.relative_to(root).as_posix()] = path
    approval_rows = []
    approvals = {}
    docs_error = None
    for rel, path in docs.items():
        try:
            text, title = _doc(path)
            record = approval(text)
            approvals[rel] = record
            if record["state"] == "operator" and record["date"] and start.astimezone().date().isoformat() <= record["date"] <= now.astimezone().date().isoformat():
                status = _first_word(_first_field(text, "Status")) or "unknown status"
                quote = clean(record["quote"] or "")[:160] or "no words recorded"
                approval_rows.append((record["date"], rel,
                                      f"{record['date']} — {quote} — {clean(title)} — {clean(status)}"))
        except (OSError, UnicodeError) as error:
            docs_error = type(error).__name__
    approval_rows.sort(key=lambda row: row[0], reverse=True)
    ledger_path = Path(ledger_path) if ledger_path else Path.home() / ".local/share/k3d-manager/worktrees/ledger.jsonl"
    try:
        with ledger_path.open(encoding="utf-8") as stream:
            landed, broken = landings(stream, start)
        ledger_error = None
    except OSError as error:
        landed, broken, ledger_error = [], 0, type(error).__name__
    own_names = {root.name, "k3d-manager", "wilddog64/k3d-manager"}
    own = [item for item in landed if item["repo"] in own_names]
    landed_by_spec = {}
    for item in own:
        if item.get("spec"):
            landed_by_spec.setdefault(item["spec"], item["date"])
    approval_rows = [(date, row + (f" — landed {landed_by_spec[rel]}" if rel in landed_by_spec else ""))
                     for date, rel, row in approval_rows]
    repo_counts = {}
    for item in landed:
        repo_counts[item["repo"]] = repo_counts.get(item["repo"], 0) + 1
    landing_rows = [f"{repo}: {count}" for repo, count in sorted(repo_counts.items())]
    landing_rows.extend(f"{item['date']} — {clean(item['slug'])} — {clean(item.get('spec') or 'unknown document')}" for item in own)
    unapproved, standing = [], 0
    for item in own:
        spec = item.get("spec")
        record = approvals.get(spec, {"state": "none"})
        if spec not in docs:
            record = {"state": "none"}
        if record["state"] == "standing":
            standing += 1
        elif record["state"] in ("none", "pending"):
            unapproved.append(f"{item['date']} — {clean(item['slug'])} — {clean(spec or 'gone document')}")
    waiting = []
    for rel, path in docs.items():
        try:
            text, title = _doc(path)
            record = approval(text)
            status = _first_word(_first_field(text, "Status")).upper()
            if record["state"] == "pending" and not any(status.startswith(done) for done in DONE):
                date = re.search(r"\d{4}-\d{2}-\d{2}", path.name)
                waiting.append((date.group(0) if date else "9999-99-99", path.name,
                                f"{clean(title)} — {clean(_first_word(_first_field(text, 'Status')) or 'unknown status')}"))
        except (OSError, UnicodeError):
            continue
    waiting.sort()
    queue = []
    queue_error = None
    if queue_items is not None:
        try:
            from waiting_queue import render
            queue = [clean(line) for line in render(queue_items).splitlines()]
        except Exception as error:
            queue_error = type(error).__name__
    sections = {
        "approved": [row for _, row in approval_rows], "landed": landing_rows,
        "unapproved": unapproved, "waiting": [row for _, _, row in waiting],
    }
    unknown = {}
    if ledger_error:
        unknown["landings"] = ledger_error
    if queue_error:
        unknown["queue"] = queue_error
    if docs_error:
        unknown["documents"] = docs_error
    counts = {key: len(value) for key, value in sections.items()}
    counts["landed"] = sum(repo_counts.values())
    return {"sections": sections, "counts": counts,
            "standing": standing, "broken_lines": broken, "queue": queue,
            "unknown": unknown, "landed_repositories": repo_counts}


def render(data):
    sections = data["sections"]
    lines = ["What you asked for or approved:"]
    if "documents" in data["unknown"]:
        lines.append(f"unknown: {data['unknown']['documents']}")
    else:
        lines += _rows(sections["approved"], "Count")
    lines += ["", "What landed:"]
    if "landings" in data["unknown"]:
        lines.append(f"unknown: {data['unknown']['landings']}")
    else:
        lines.append(f"Count: {sum(data['landed_repositories'].values())}" if data["landed_repositories"] else "none")
        lines.extend(f"- {repo}: {count}" for repo, count in sorted(data["landed_repositories"].items()))
        own_rows = [row for row in sections["landed"] if " — " in row and row.split(" — ", 1)[0][:4].isdigit()]
        lines.extend(f"- {row}" for row in own_rows[:20])
        if len(own_rows) > 20:
            lines.append(f"… and {len(own_rows) - 20} more")
        if data["broken_lines"]:
            lines.append(f"Broken ledger lines: {data['broken_lines']}")
    lines += ["", "Landed without an approval on record:"]
    missing = data["unknown"].get("landings") or data["unknown"].get("documents")
    if missing:
        lines.append(f"unknown: {missing}")
    else:
        lines += _rows(sections["unapproved"], "Count")
        lines.append(f"Under your standing approval: {data['standing']}")
    lines += ["", "What waits for you:"]
    if "documents" in data["unknown"]:
        lines.append(f"unknown: {data['unknown']['documents']}")
    else:
        lines += _rows(sections["waiting"], "Count")
    if "queue" in data["unknown"]:
        lines.append(f"unknown: {data['unknown']['queue']}")
    else:
        lines.extend(data["queue"])
    lines += ["", "Not shown: what was said only in the chat, and approvals of other repositories."]
    return "\n".join(lines)
