"""Pure helpers for enforcing one open build dispatch per declared file."""
from __future__ import annotations

import fnmatch
import re


TOKEN = re.compile(r"^[A-Za-z0-9._/*{},-]+$")
BRACES = re.compile(r"\{[A-Za-z0-9._-]+(?:,[A-Za-z0-9._-]+)+\}")


def _expand(token: str) -> list[str]:
    match = BRACES.search(token)
    if not match:
        return [token]
    choices = match.group()[1:-1].split(",")
    return [part for choice in choices for part in _expand(token[:match.start()] + choice + token[match.end():])]


def _before_annotation(text: str) -> str:
    in_code = False
    for index, char in enumerate(text):
        if char == "`":
            in_code = not in_code
        elif not in_code and char in (":", "—", "("):
            return text[:index]
    return text


def spec_paths(text: str, tracked: set[str] | list[str]) -> set[str]:
    tracked = set(tracked)
    lines = text.splitlines()
    try:
        start = next(i for i, line in enumerate(lines) if re.fullmatch(r"## Files\s*", line)) + 1
    except StopIteration:
        return set()
    result: set[str] = set()
    for line in lines[start:]:
        if line.startswith("## "):
            break
        if line.lstrip().startswith("|"):
            cells = [cell.strip() for cell in line.strip().strip("|").split("|")]
            if len(cells) < 2 or re.fullmatch(r":?-+:?", cells[0]):
                continue
            idx = 1 if re.fullmatch(r"\d+[a-z]?", cells[0]) else 0
            change = cells[1] if idx == 0 else (cells[2] if len(cells) > 2 else "")
            if re.match(r"(?i)^\s*read[- ]only\b", change):
                continue
            segment = cells[idx]
        elif re.match(r"^\s*[-*]\s+", line):
            segment = re.sub(r"^\s*[-*]\s+", "", line, count=1)
            if re.match(r"(?i)^read only:", segment) or re.search(r"(?i)\(read[- ]only\)\s*$", segment):
                continue
            if re.match(r"(?i)^(Not touched|Do not|No other file|Nothing under)\b", segment):
                continue
            segment = _before_annotation(segment)
        else:
            continue
        for token in re.findall(r"`([^`]+)`", segment):
            if not TOKEN.fullmatch(token) or token.startswith("/") or ("/" not in token and token not in tracked):
                continue
            if "*" in token and "/" not in token:
                continue
            result.update(_expand(token))
    return result


def open_build_tasks(ledger_rows: list[dict]) -> list[dict]:
    grouped: dict[tuple[str, str], list[dict]] = {}
    for row in ledger_rows:
        if row.get("version") and row.get("slug"):
            grouped.setdefault((row["version"], row["slug"]), []).append(row)
    opened = []
    for (version, slug), rows in grouped.items():
        starts = [i for i, row in enumerate(rows) if row.get("event") == "start"]
        if not starts:
            continue
        events = rows[starts[-1]:]
        if any(row.get("event") in ("land", "abandon") for row in events[1:]):
            continue
        role = ""
        for row in events:
            if row.get("event") in ("start", "link") and row.get("role"):
                role = row["role"]
        if role in ("review", "verify"):
            continue
        last = events[0]
        opened.append({"version": version, "slug": slug, "pool": last.get("project") or last.get("repo") or "k3d-manager", "role": role})
    return opened


def conflicts(new_paths: set[str], tasks: list[dict]) -> list[tuple[str, str, str]]:
    found = set()
    for task in tasks:
        for old in task.get("paths", []):
            for path in new_paths:
                overlap = old == path or ("*" in old and fnmatch.fnmatchcase(path, old)) or ("*" in path and fnmatch.fnmatchcase(old, path)) or old.endswith("/") and path.startswith(old) or path.endswith("/") and old.startswith(path)
                if overlap:
                    concrete = path if old.endswith("/") or "*" in old else old if path.endswith("/") or "*" in path else min(old, path)
                    found.add((concrete, task["version"], task["slug"]))
    return sorted(found)
