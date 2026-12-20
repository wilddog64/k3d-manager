"""Daily, safe Slack reminders for open urgent bug documents."""
import re
import urgent_bugs


_BRANCH = re.compile(r"^[A-Za-z0-9._/-]+$")
_COMMIT = re.compile(r"^[0-9a-fA-F]{7,40}$")


def _render(rows, branch, commit, today):
    items = [row for name, text in rows
             if (row := urgent_bugs.parse_urgent_bug(name, text, today)) is not None]
    missing = sum(row["priority"] not in ("P0", "P1", "P2", "P3") for row in items)
    due = [row for row in items if (row["priority"] == "P0" and (row["age"] is None or row["age"] >= 1)) or
           (row["priority"] == "P1" and (row["age"] is None or row["age"] >= 3))]
    due.sort(key=lambda row: (0 if row["priority"] == "P0" else 1,
                              -(row["age"] if row["age"] is not None else 10**9)))
    safe_branch = branch.removeprefix("origin/")
    if not _BRANCH.fullmatch(safe_branch):
        safe_branch = "unknown branch"
    safe_commit = commit[:8] if _COMMIT.fullmatch(commit or "") else "unknown"
    lines = [f"Open urgent bugs (k3d-manager, release branch {safe_branch} at {safe_commit}):"]
    for row in due[:15]:
        age = "age unknown" if row["age"] is None else f"{row['age']} day{'s' if row['age'] != 1 else ''}"
        lines.append(f"- {row['priority']}, {age}: {row['name']}, waiting on: {row['waiting']}")
    if len(due) > 15:
        lines.append(f"and {len(due) - 15} more")
    if missing:
        lines.append(f"{missing} open bug(s) without a valid priority")
    if not due and not missing:
        return None
    lines.append("This comes every day until they are closed.")
    return "\n".join(lines)


def daily_reminder(read_bugs, state, now, environ, post):
    if environ.get("K3DM_HERMES_URGENT_BUGS_ENABLED", "1") == "0":
        return "disabled"
    if post is None:
        return "no_relay"
    day = now.date().isoformat()
    if state.get("urgent_bugs_day") == day:
        return "already"
    if now.hour < 9:
        return "early"
    try:
        rows, branch, commit = read_bugs()
        message = _render(rows, branch, commit, now.date())
    except Exception as exc:
        message = f"Hermes could not read the bug list: {type(exc).__name__}. Open P0/P1 bugs are unknown today."
    if message is None:
        state["urgent_bugs_day"] = day
        return "quiet"
    try:
        posted = bool(post(message))
    except Exception:
        posted = False
    if not posted:
        return "post_failed"
    state["urgent_bugs_day"] = day
    return "posted"
