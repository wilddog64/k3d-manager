#!/usr/bin/env python3
"""Keep private-project documents in their own repositories."""

import re
import subprocess
import sys
from pathlib import Path


ROOT = Path(__file__).resolve().parent.parent
LIST = ROOT / "scripts" / "etc" / "projects-private.list"
DOC_PATHS = ("docs/plans/", "docs/bugs/", "docs/issues/")


def _projects(path=LIST):
    try:
        lines = path.read_text(encoding="utf-8").splitlines()
    except OSError:
        return None
    projects = []
    for line in lines:
        value = line.strip()
        if not value or value.startswith("#"):
            continue
        fields = value.split("|", 1)
        project = fields[0].strip()
        aliases = [alias.strip() for alias in fields[1].split(",") if alias.strip()] if len(fields) == 2 else []
        if project:
            projects.append((project, [project, *aliases]))
    return projects or None


def _matches(text, projects):
    matches = []
    for project, names in projects:
        if any(re.search(r"(?<!\w)" + re.escape(name) + r"(?!\w)", text, re.IGNORECASE) for name in names):
            matches.append(project)
    return matches


def _staged_names(root):
    result = subprocess.run(
        ["git", "-C", str(root), "diff", "--cached", "--name-only", "-z", "-M", "--diff-filter=A", "--"],
        capture_output=True, text=True, check=True,
    )
    return [name for name in result.stdout.split("\0") if name]


def _staged_text(root, relative):
    result = subprocess.run(["git", "-C", str(root), "show", f":{relative}"], capture_output=True, check=True)
    return result.stdout.decode("utf-8", errors="replace")


def _row_title(row):
    match = re.search(r"\*\*(.*?)\*\*", row)
    return match.group(1) if match else ""


def _new_idea_rows(root):
    result = subprocess.run(
        ["git", "-C", str(root), "diff", "--cached", "--unified=0", "--", "docs/ideas.md"],
        capture_output=True, text=True, check=True,
    )
    lines = result.stdout.splitlines()
    old = {_row_title(line) for line in lines if line.startswith("-") and not line.startswith("---")}
    new = [line[1:] for line in lines if line.startswith("+") and not line.startswith("+++")]
    return [row for row in new if _row_title(row) not in old]


def _header_title(text):
    for line in text.splitlines():
        if re.match(r"^#{1,6}\s+", line):
            return re.sub(r"^#{1,6}\s+", "", line)
    return ""


def _belongs_here(text):
    for line in text.splitlines():
        match = re.search(
            r"\*\*Belongs here:\*\*\s*([^|]*?)(?:\s*\||\s*$)",
            line,
            re.IGNORECASE,
        )
        if match:
            return len(re.findall(r"\b[\w'-]+\b", match.group(1))) >= 3
    return False


def check(root, projects, added, idea_rows):
    errors = []
    for relative in added:
        if not relative.startswith(DOC_PATHS):
            continue
        text = _staged_text(root, relative)
        title = _header_title(text)
        for project in _matches(Path(relative).name, projects) + _matches(title, projects):
            if not _belongs_here(text):
                errors.append((relative, project))
                break

    for row in idea_rows:
        for project in _matches(_row_title(row), projects):
            if not _belongs_here(row):
                errors.append(("docs/ideas.md", project))
                break
    return errors


def main():
    root_result = subprocess.run(
        ["git", "rev-parse", "--show-toplevel"], capture_output=True, text=True, check=False
    )
    if root_result.returncode:
        print("private-project check: cannot find the repository root", file=sys.stderr)
        return 1
    root = Path(root_result.stdout.strip())
    projects = _projects(root / "scripts/etc/projects-private.list")
    if projects is None:
        print("private-project check: scripts/etc/projects-private.list is missing or empty", file=sys.stderr)
        return 1
    try:
        added = _staged_names(root)
        idea_rows = _new_idea_rows(root)
        errors = check(root, projects, added, idea_rows)
    except subprocess.CalledProcessError as exc:
        print(f"private-project check: git check failed: {exc}", file=sys.stderr)
        return 1
    for path, project in errors:
        print(
            f"{path}: {project} belongs in the {project} repository; "
            "add **Belongs here:** with a reason of at least three words if it belongs here",
            file=sys.stderr,
        )
    return 1 if errors else 0


if __name__ == "__main__":
    raise SystemExit(main())
