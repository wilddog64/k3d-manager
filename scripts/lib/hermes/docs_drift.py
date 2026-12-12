"""Read-only drift reporting for architecture documentation."""
from datetime import datetime

DEFAULT_THRESHOLD = 10
SUBJECTS_SHOWN = 5


def parse_covers(text: str) -> list[str] | None:
    import re
    lines = text.replace("\r\n", "\n").splitlines()
    active, fence = [], None
    for i, line in enumerate(lines):
        marker = re.match(r"^ {0,3}(`{3,}|~{3,})", line)
        if fence:
            if marker and marker.group(1)[0] == fence[0] and len(marker.group(1)) >= len(fence):
                fence = None
            continue
        if marker:
            fence = marker.group(1)
            continue
        active.append(i)
    h1 = next((i for i in active if re.match(r"^# .+", lines[i])), None)
    expected = (next((i for i in range(h1 + 1, len(lines)) if lines[i].strip()), None)
                if h1 is not None else None)
    for i, line in enumerate(lines):
        if i not in active:
            continue
        if re.search(r"^\s*<!--\s*covers", line):
            match = re.fullmatch(r"<!-- covers: (.*?) -->[ \t]*", line)
            if expected is None or i != expected or not match:
                raise ValueError("misplaced or malformed covers line")
            globs = match.group(1).split()
            if not globs or any(g.startswith((":", "-", "/")) or ".." in g for g in globs):
                raise ValueError("invalid covers glob")
            return globs
    return None


def threshold_from_env(environ) -> int:
    try:
        value = int(environ.get("K3DM_HERMES_DOCS_DRIFT_THRESHOLD", DEFAULT_THRESHOLD))
        return value if value >= 0 else DEFAULT_THRESHOLD
    except (TypeError, ValueError):
        return DEFAULT_THRESHOLD


def drift_report(git, docs: list[str], read_text) -> list[dict]:
    rows = []
    for doc in docs:
        globs = parse_covers(read_text(doc))
        if globs is None:
            continue
        last = git(["log", "-1", "--format=%H %cs", "--", doc]).strip()
        if not last:
            continue
        parts = last.split(maxsplit=1)
        if len(parts) != 2:
            raise ValueError("malformed last-edited git output")
        sha, date = parts
        log = git(["log", "--no-merges", "--format=%h %s", f"{sha}..HEAD", "--", *globs])
        subjects = log.splitlines()
        rows.append({"doc": doc, "last_edited": date, "commits": len(subjects),
                     "subjects": subjects[:SUBJECTS_SHOWN]})
    return rows


def _safe(value):
    from hermes.e2e_triage import redact
    return redact(value).replace("&", "&amp;").replace("<", "&lt;").replace(">", "&gt;")


def render_digest(report: list[dict], threshold: int, week: str) -> str | None:
    rows = sorted((row for row in report if row["commits"] >= threshold),
                  key=lambda row: (-row["commits"], row["doc"]))
    if not rows:
        return None
    lines = [f"Hermes docs drift ({week}) — {len(rows)} docs behind their code"]
    for row in rows:
        lines.append(f"• {_safe(row['doc'])} — {row['commits']} commits to covered paths since {row['last_edited']}")
        lines.extend(f"    {_safe(subject)}" for subject in row["subjects"][:SUBJECTS_SHOWN])
    return "\n".join(lines)


def weekly_docs_drift_advisory(git, read_text, list_docs, state, week, environ, post) -> str:
    if environ.get("K3DM_HERMES_DOCS_DRIFT_ENABLED", "1") == "0":
        return "disabled"
    if post is None:
        return "no_relay"
    if state.get("last_docs_drift_week") == week:
        return "already"
    try:
        report = drift_report(git, list_docs(), read_text)
        digest = render_digest(report, threshold_from_env(environ), week)
    except Exception as exc:
        state["docs_drift_warning"] = type(exc).__name__
        return "error"
    if digest is None:
        state["last_docs_drift_week"] = week
        state.pop("docs_drift_warning", None)
        return "quiet"
    try:
        posted = post(digest)
    except Exception:
        posted = False
    if not posted:
        return "post_failed"
    state["last_docs_drift_week"] = week
    state.pop("docs_drift_warning", None)
    return "posted"


def iso_week(now: datetime) -> str:
    year, week, _ = now.isocalendar()
    return f"{year}-W{week:02d}"
