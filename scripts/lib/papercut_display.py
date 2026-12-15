"""Build and validate fixed-text paper-cut notifications."""

import re

import papercut
import papercut_group

MAX_GROUP_ROWS = 5
ROW_KEYS = ("id", "parent", "kind", "state", "blocked_kind", "title", "project", "agent", "detail", "since_ts", "progress")
WEEKLY_TITLE = re.compile(r"Paper cuts this week: ([0-9]{1,5}), phone notes: ([0-9]{1,5})")
GROUP_ID = re.compile(r"papercut/[0-9a-f]{12}")
DETAIL = re.compile(r"count [0-9]{1,5}, sessions [0-9]{1,5}, last [0-9]{4}-[0-9]{2}-[0-9]{2}")

def popup_due(enabled, new_notes, last_ts, now):
    return enabled and new_notes > 0 and now - last_ts >= 3600


def trex_items(records, notes, now, *, window_days=14):
    groups = papercut_group.group(records, now, window_days=window_days)
    groups = [g for g in groups if papercut_group.qualifies(g)][:5]
    rows = []
    for group in groups:
        rows.append({"id": "papercut/" + group["id"], "parent": None, "kind": "attention",
                     "state": "blocked", "blocked_kind": "review",
                     "title": "Paper cut repeated: {} {} {}".format(group["tool"], group["sub"] or "none", group["cat"]),
                     "project": None, "agent": None,
                     "detail": "count {}, sessions {}, last {}".format(group["count"], group["sessions"], group["last"][:10]),
                     "since_ts": int(papercut_group._date(group["first"]).timestamp()), "progress": None})
    record_count = sum(1 for record in records if record["source"] != "report" and _within(record["ts"], now, 7))
    report_count = sum(record["n"] for record in records if record["source"] == "report" and _within(record["ts"], now, 7))
    note_count = sum(1 for note in notes if _within(note["ts"], now, 7))
    total = record_count + report_count
    if total + note_count:
        rows.append({"id": "papercut/weekly", "parent": None, "kind": "attention", "state": "idle",
                     "blocked_kind": None, "title": "Paper cuts this week: {}, phone notes: {}".format(total, note_count),
                     "project": None, "agent": None, "detail": None, "since_ts": None, "progress": None})
    return rows


def _within(ts, now, days):
    age = (now - papercut_group._date(ts)).total_seconds()
    return 0 <= age <= days * 86400


def valid_row(row):
    if not isinstance(row, dict) or set(row) != set(ROW_KEYS):
        return None
    if row["parent"] is not None or row["project"] is not None or row["agent"] is not None or row["progress"] is not None:
        return None
    if row["kind"] != "attention" or (row["since_ts"] is not None and type(row["since_ts"]) is not int):
        return None
    ident = row["id"]
    if ident == "papercut/weekly":
        if row["state"] != "idle" or row["blocked_kind"] is not None or row["detail"] is not None or row["since_ts"] is not None:
            return None
        if not isinstance(row["title"], str) or not WEEKLY_TITLE.fullmatch(row["title"]):
            return None
    elif isinstance(ident, str) and GROUP_ID.fullmatch(ident):
        if row["state"] != "blocked" or row["blocked_kind"] != "review":
            return None
        if not isinstance(row["detail"], str) or not DETAIL.fullmatch(row["detail"]):
            return None
        if not isinstance(row["title"], str) or not row["title"].startswith("Paper cut repeated: "):
            return None
        parts = row["title"][len("Paper cut repeated: "):].split(" ")
        if len(parts) != 3:
            return None
        tool, sub, cat = parts
        if not (tool in papercut.TOOLS and sub in (("none",) + papercut.SUBS.get(tool, ())) and cat in papercut.CATS + papercut.SKILL_CATS):
            return None
    else:
        return None
    return {key: row[key] for key in ROW_KEYS}


def valid_rows(data):
    if not isinstance(data, list):
        return []
    accepted, seen, groups = [], set(), 0
    for row in data:
        rebuilt = valid_row(row)
        if rebuilt is None or rebuilt["id"] in seen:
            continue
        if rebuilt["id"] != "papercut/weekly":
            if groups >= MAX_GROUP_ROWS:
                continue
            groups += 1
        seen.add(rebuilt["id"])
        accepted.append(rebuilt)
    return accepted
