"""Session-start summary of open urgent bug documents."""
import json
import re
import subprocess
from datetime import date
from pathlib import Path


_SAFE_NAME = re.compile(r"^[0-9A-Za-z._-]+\.md$")
_SAFE_PART = re.compile(r"^[A-Za-z0-9._-]+$")
_FIELD_RE = re.compile(
    r"\*\*(Bug|Bugs|Fixes|Parent):\*\*(.*?)(?=\*\*[^*\r\n]+:\*\*|\Z)",
    re.IGNORECASE | re.DOTALL,
)
_BUG_NAME_RE = re.compile(r"[0-9A-Za-z._-]+\.md")
_WAITING = {"dispatch", "fix running", "live check", "scheduled run", "investigation", "operator decision"}
_LIMIT = 9000


def _header(text):
    lines = []
    for line in text.splitlines():
        if line.startswith("## "):
            break
        lines.append(line)
    return "\n".join(lines)


def _bugs(root, today, prior_art):
    docs = []
    missing = []
    bug_dir = Path(root) / "docs" / "bugs"
    if not bug_dir.is_dir():
        raise OSError("docs/bugs is unavailable")
    for path in sorted(bug_dir.glob("*.md")):
        text = path.read_text(encoding="utf-8")
        header = _header(text)
        status = prior_art._status_value(text)
        if status and prior_art._CLOSED_RE.search(status):
            continue
        match = prior_art._PRIORITY_RE.search(header)
        priority = match.group(1).upper() if match else None
        if not priority:
            missing.append(path.name if _SAFE_NAME.fullmatch(path.name) else "<unsafe file name>")
            continue
        try:
            found = date.fromisoformat(path.name[:10])
            if found.isoformat() != path.name[:10]:
                raise ValueError("invalid date")
            days = max(0, (today - found).days)
            age = f"{days} day" if days == 1 else f"{days} days"
            date_sort = (1, found)
        except ValueError:
            age = "age unknown"
            date_sort = (0, date.min)
        waiting, _ = prior_art.doc_waiting_on(header)
        if waiting not in _WAITING:
            waiting = "not stated" if not any(line.startswith("**Waiting on:**") for line in header.splitlines()) else "invalid"
        docs.append({"name": path.name if _SAFE_NAME.fullmatch(path.name) else "<unsafe file name>",
                     "priority": priority, "age": age, "sort": date_sort, "waiting": waiting,
                     "path": path.relative_to(root).as_posix()})
    docs.sort(key=lambda item: (0 if item["priority"] == "P0" else 1, item["sort"]))
    return docs, missing


def _fix_states(root, rows, worktree_root, docs):
    states = {doc["path"]: [] for doc in docs}
    if rows is None:
        return {key: "fix state unknown" for key in states}
    if not isinstance(rows, list) or not all(isinstance(row, dict) for row in rows):
        return {key: "fix state unknown" for key in states}
    if any(not isinstance(row.get("exited"), bool) for row in rows):
        return {key: "fix state unknown" for key in states}
    for row in rows:
        if row.get("role", "") not in ("", "build"):
            continue
        version, slug = row.get("version"), row.get("slug")
        if not isinstance(version, str) or not isinstance(slug, str) or not _SAFE_PART.fullmatch(version) or not _SAFE_PART.fullmatch(slug) or version in (".", "..") or slug in (".", ".."):
            continue
        spec_pointer = Path(worktree_root) / version / f"{slug}.run" / "spec"
        try:
            spec_path = spec_pointer.read_text(encoding="utf-8").strip()
            spec = (Path(root) / spec_path).resolve()
            relative_spec = spec.relative_to(Path(root).resolve()).as_posix()
            content = spec.read_text(encoding="utf-8")
        except (OSError, ValueError):
            continue
        state = _build_state(row, slug)
        for doc in docs:
            if relative_spec == doc["path"]:
                states[doc["path"]].append((row["exited"] is False, state))
        header = _header(content)
        targets = {
            name
            for match in _FIELD_RE.finditer(header)
            for name in _BUG_NAME_RE.findall(match.group(2))
        }
        for doc in docs:
            if doc["name"] == "<unsafe file name>":
                continue
            if doc["name"] in targets:
                states[doc["path"]].append((row["exited"] is False, state))
    result = {}
    for key, matches in states.items():
        active = [state for running, state in matches if running]
        result[key] = active[0] if active else (matches[0][1] if matches else "no fix in progress")
    return result


def _build_state(row, slug):
    if row["exited"] is False:
        return f"build running ({slug})"
    return f"build finished, not landed ({slug})" if row.get("exit_rc") == 0 else f"build failed ({slug})"


def render_urgent_bugs(root, dispatch_rows, worktree_root, today):
    """Render hook context; dispatch_rows=None means dispatch data was unavailable."""
    try:
        from hermes import prior_art
        docs, missing = _bugs(root, today, prior_art)
        urgent = [doc for doc in docs if doc["priority"] in ("P0", "P1")]
        if not urgent and not missing:
            return ""
        states = _fix_states(root, dispatch_rows, worktree_root, urgent)
        p0_needs_operator = any(
            doc["priority"] == "P0" and not states[doc["path"]].startswith("build running (")
            for doc in urgent
        )
        for count in range(min(len(urgent), 30), -1, -1):
            lines = ["Open P0/P1 bugs (read from docs/bugs at session start):"]
            for doc in urgent[:count]:
                state = states[doc["path"]]
                if state == "no fix in progress" and doc["priority"] == "P0":
                    state = "NO FIX IN PROGRESS"
                lines.append(f"- {doc['priority']}, {doc['age']}: {doc['name']} — {state}, waiting on: {doc['waiting']}")
            if len(urgent) > count:
                lines.append(f"and {len(urgent) - count} more")
            if p0_needs_operator:
                lines.append("Rule: if a P0 has no running build, raise it with the operator before any other work, whatever the handoff says.")
            if missing:
                names = missing[:10]
                suffix = f"; and {len(missing) - 10} more" if len(missing) > 10 else ""
                lines.append(f"{len(missing)} open bug(s) without a valid priority: {', '.join(names)}{suffix}")
            context = "\n".join(lines)
            if len(context) <= _LIMIT:
                return context
        return "\n".join(lines)
    except Exception as exc:  # hook must fail visibly without blocking session start
        return f"Urgent-bug check could not run: {type(exc).__name__}. Check docs/bugs for open P0/P1 by hand."


def _dispatch_rows(root):
    try:
        result = subprocess.run([str(Path(root) / "bin/k3dm-codex-dispatch"), "open", "--json"],
                                cwd=root, capture_output=True, text=True, timeout=5, check=False)
        if result.returncode not in (0, 1):
            return None
        rows = json.loads(result.stdout)
        return rows if isinstance(rows, list) and all(isinstance(row, dict) for row in rows) else None
    except (OSError, subprocess.SubprocessError, ValueError):
        return None


def main():
    import os
    root = Path(os.environ.get("CLAUDE_PROJECT_DIR", Path(__file__).resolve().parents[2])).resolve()
    worktrees = Path(os.environ.get("K3DM_WORKTREE_ROOT", Path.home() / ".local/share/k3d-manager/worktrees"))
    context = render_urgent_bugs(root, _dispatch_rows(root), worktrees, date.today())
    if context:
        print(json.dumps({"hookSpecificOutput": {
            "hookEventName": "SessionStart",
            "additionalContext": context,
        }}))


if __name__ == "__main__":
    main()
