#!/usr/bin/env python3
"""Validate operator intent approval for recently filed dispatch specs."""

from __future__ import annotations

import argparse
import datetime as dt
import difflib
import os
import re
import shlex
import sys
from pathlib import Path
sys.path.insert(0, str(Path(__file__).resolve().parent))

try:
    from .approval_source import Answer, approval_code, find
except ImportError:  # direct script execution
    from approval_source import Answer, approval_code, find

# The intent rule was cut on 2026-11-07; 2026-11-08 is its first day in force.
INTENT_RULE_DATE = dt.date(2026, 11, 8)
SOURCE_RULE_DATE = dt.date(2026, 12, 31)
REPO_ROOT = Path(__file__).resolve().parents[2]
STANDING_LIST = REPO_ROOT / "scripts/etc/agents/standing-approval.list"
SAVED_TEXT = ".local/share/k3d-manager/approval-text"
HOME_PROJECT = "k3d-manager"
FOLDER_ENTRIES = {"docs/": {".md"}, "scripts/tests/fixtures/": {".txt", ".log", ".json", ".md"}}
STANDING_POINTS = (("one commit",), ("live system",), ("access", "secret"), ("recorded bug", "approved plan"))

Parts = tuple[str, list[dict[str, str]], list[str], list[str], list[str]]


def _flow_fields(text: str) -> dict[str, str] | None:
    start = text.find("{")
    if start == -1:
        return None
    depth = 0
    in_quote: str | None = None
    chunks: list[str] = []
    current: list[str] = []
    escaped = False
    closed = False

    for ch in text[start:]:
        if in_quote == '"':
            if escaped:
                current.append(ch)
                escaped = False
            elif ch == "\\":
                current.append(ch)
                escaped = True
            elif ch == '"':
                current.append(ch)
                in_quote = None
            else:
                current.append(ch)
        elif in_quote == "'":
            current.append(ch)
            if ch == "'":
                in_quote = None
        else:
            if ch == '"':
                in_quote = '"'
                current.append(ch)
            elif ch == "'":
                in_quote = "'"
                current.append(ch)
            elif ch in "{[":
                depth += 1
                if depth > 1:
                    current.append(ch)
            elif ch in "}]":
                depth -= 1
                if depth == 0:
                    closed = True
                    chunk = "".join(current).strip()
                    if chunk:
                        chunks.append(chunk)
                    break
                elif depth > 0:
                    current.append(ch)
                else:
                    return None
            elif ch == "," and depth == 1:
                chunk = "".join(current).strip()
                if chunk:
                    chunks.append(chunk)
                current = []
            else:
                current.append(ch)

    if not closed or in_quote is not None:
        return None

    fields: dict[str, str] = {}
    for chunk in chunks:
        if ":" not in chunk:
            return None
        k, v = chunk.split(":", 1)
        k = k.strip().strip("'\"")
        if not k:
            return None
        fields[k] = v.strip()
    return fields


def _block_has_intent(item: str) -> bool:
    intent = re.search(r"(?m)^([ \t]+)intent[ \t]*:[ \t]*(.*)$", item)
    has_intent = False
    if intent:
        indent = len(intent.group(1).expandtabs(8))
        value = intent.group(2).strip()
        if value in {">", ">-", ">+", "|", "|-", "|+"}:
            for line in item[intent.end() :].splitlines():
                if not line.strip():
                    continue
                line_indent = len(line) - len(line.lstrip(" \t"))
                if line_indent <= indent and re.match(r"\s*[A-Za-z_][A-Za-z0-9_]*\s*:", line):
                    break
                if line_indent > indent:
                    has_intent = True
                    break
        else:
            has_intent = value not in {"", "''", '""'}
    return has_intent


def _evidence_items(section: str) -> list[tuple[str, str]] | None:
    lines = [line for line in section.splitlines() if line.strip()]
    dash_indents: list[int] = []
    for line in lines:
        m = re.match(r"^(\s*)-\s", line)
        if m:
            dash_indents.append(len(m.group(1).expandtabs(8)))
    if not dash_indents:
        return None
    item_indent = min(dash_indents)
    items_raw: list[list[str]] = []
    current_item: list[str] = []
    for line in lines:
        m = re.match(r"^(\s*)-\s", line)
        if m and len(m.group(1).expandtabs(8)) == item_indent:
            if current_item:
                items_raw.append(current_item)
            current_item = [line]
        elif current_item:
            current_item.append(line)
    if current_item:
        items_raw.append(current_item)
    if not items_raw:
        return None

    result: list[tuple[str, str]] = []
    for index, item_lines in enumerate(items_raw, 1):
        first_token_char = ""
        for line in item_lines:
            stripped = re.sub(r"^\s*-\s*", "", line).strip() if line == item_lines[0] else line.strip()
            if stripped:
                first_token_char = stripped[0]
                break

        stripped_first = re.sub(r"^\s*-\s*", "", item_lines[0]).strip()
        m_keyed = re.match(r"^([A-Za-z][A-Za-z0-9_-]*)\s*:\s*(.*)$", stripped_first)
        is_keyed_flow = False
        if m_keyed:
            rest = m_keyed.group(2).strip()
            if rest.startswith("{"):
                is_keyed_flow = True
            elif not rest:
                for line in item_lines[1:]:
                    if line.strip():
                        if line.strip().startswith("{"):
                            is_keyed_flow = True
                        break

        if is_keyed_flow and m_keyed:
            item_id = m_keyed.group(1)
            joined = "\n".join(item_lines)
            fields = _flow_fields(joined)
            if fields is None:
                result.append((item_id, "unreadable"))
            else:
                if "intent" in fields:
                    val = fields["intent"].strip("'\"\t ")
                    if val and val not in {"null", "~"}:
                        result.append((item_id, "intent"))
                    else:
                        result.append((item_id, "missing"))
                else:
                    result.append((item_id, "missing"))
        elif first_token_char == "{":
            joined = "\n".join(item_lines)
            fields = _flow_fields(joined)
            if fields is None:
                m_id = re.search(r"[{,\s]id\s*:\s*([^,\s}]+)", joined)
                item_id = m_id.group(1).strip("'\"\t ") if m_id else str(index)
                result.append((item_id, "unreadable"))
            else:
                item_id = fields.get("id", "").strip("'\"\t ") or str(index)
                if "intent" in fields:
                    val = fields["intent"].strip("'\"\t ")
                    if val and val not in {"null", "~"}:
                        result.append((item_id, "intent"))
                    else:
                        result.append((item_id, "missing"))
                else:
                    result.append((item_id, "missing"))
        else:
            first_line = re.sub(r"^(\s*)-[ \t]?", r"\1  ", item_lines[0], count=1)
            item_text = "\n".join([first_line] + item_lines[1:])
            is_mapping = bool(re.search(r"(?m)^[ \t]*[A-Za-z_][A-Za-z0-9_]*\s*:", item_text))
            m_id = re.search(r"(?m)^[ \t]*id\s*:\s*(.*)$", item_text)
            item_id = m_id.group(1).splitlines()[0].strip().strip("'\"\t ") if m_id else str(index)
            if not is_mapping:
                result.append((item_id, "unreadable"))
            else:
                if _block_has_intent(item_text):
                    result.append((item_id, "intent"))
                else:
                    result.append((item_id, "missing"))

    return result


def _unquote(value: str) -> str:
    value = " ".join(value.split())
    return value[1:-1] if len(value) > 1 and value[0] == value[-1] and value[0] in "'\"" else value


def _list_items(lines: list[str]) -> tuple[list[list[str]], list[str]]:
    """Split a YAML list into its items; also return the lines that belong to no item."""
    items: list[list[str]] = []
    stray: list[str] = []
    indent = -1
    for line in lines:
        if not line.strip() or line.lstrip().startswith("#"):
            continue
        depth = len(line) - len(line.lstrip())
        dash = re.match(r"\s*-(\s|$)", line)
        if dash and (indent < 0 or depth == indent):
            indent = depth
            items.append([line])
        elif items and depth > indent:
            items[-1].append(line)
        else:
            stray.append(line)
    return items, stray


def _evidence_item(lines: list[str]) -> dict[str, str] | None:
    joined = "\n".join(lines)
    body = re.sub(r"^\s*-\s*", "", joined, count=1)
    keyed = re.match(r"([A-Za-z][A-Za-z0-9_-]*)\s*:\s*\{", body)
    if body.startswith("{") or keyed:
        fields = _flow_fields(body)
        if fields is None:
            return None
        item = {key: _unquote(value) for key, value in fields.items()}
        if keyed:
            item.setdefault("id", keyed.group(1))
        return item
    first = re.sub(r"^(\s*)-", r"\1 ", lines[0], count=1)
    rows = [row for row in [first, *lines[1:]] if row.strip()]
    if not rows:
        return None
    indent = len(rows[0]) - len(rows[0].lstrip())
    raw: dict[str, list[str]] = {}
    key = ""
    for row in rows:
        depth = len(row) - len(row.lstrip())
        field = re.match(r"\s*([A-Za-z_][A-Za-z0-9_]*)\s*:(?:\s+(.*))?$", row)
        if field and depth == indent:
            key = field.group(1)
            if key in raw:
                return None
            raw[key] = [field.group(2) or ""]
        elif key and depth > indent:
            raw[key].append(row.strip())
        else:
            return None
    item = {}
    for name, value in raw.items():
        if re.fullmatch(r"[>|][+-]?", value[0].strip()):
            value = value[1:]
        item[name] = _unquote(" ".join(value))
    return item


def _acceptance(text: str) -> tuple[list[dict[str, str]], list[str], list[str], list[str]]:
    """Return evidence, must, must_not, and what the reader could not bind to the code."""
    problems: list[str] = []
    headings = re.findall(r"(?m)^## Acceptance\b.*$", text)
    match = re.search(r"(?ms)^## Acceptance\s*\n```ya?ml\s*\n(.*?)^```", text)
    if headings and (not match or len(headings) != 1):
        problems.append("the Acceptance block cannot be read")
    sections: dict[str, list[str]] = {}
    name = ""
    for line in (match.group(1) if match else "").splitlines():
        head = re.match(r"([A-Za-z_][A-Za-z0-9_]*)\s*:\s*(.*)$", line)
        if head:
            name = head.group(1)
            if name in {"must", "must_not", "evidence"} and (name in sections or head.group(2).split("#")[0].strip() not in {"", "[]"}):
                problems.append(f"{name} is not one plain list")
            sections.setdefault(name, [])
        elif name:
            sections[name].append(line)
        elif line.strip() and not line.startswith("#"):
            problems.append("text before the first key of Acceptance")
    bound: dict[str, list[str]] = {}
    for name in ("must", "must_not"):
        items, stray = _list_items(sections.get(name, []))
        if stray:
            problems.append(f"{name} has a line that belongs to no item")
        bound[name] = [_unquote(re.sub(r"^\s*-\s*", "", " ".join(item), count=1)) for item in items]
    groups, stray = _list_items(sections.get("evidence", []))
    evidence: list[dict[str, str]] = []
    if stray:
        problems.append("evidence has a line that belongs to no item")
    for number, group in enumerate(groups, 1):
        item = _evidence_item(group)
        if item is None:
            problems.append(f"evidence item {number} cannot be read")
        else:
            evidence.append({key: item.get(key, "") for key in ("id", "kind", "intent")})
    return evidence, bound["must"], bound["must_not"], problems


def _files(text: str) -> tuple[list[str], list[str]]:
    """Return every path in backticks of the Files section, and table rows without one in the first column.

    The dispatcher lets the worker change each path in backticks of that section, so the code covers the same.
    """
    section = re.search(r"(?ms)^## Files\s*\n(.*?)(?=^## |\Z)", text)
    lines = section.group(1).splitlines() if section else []
    paths = [path for line in lines for path in re.findall(r"`([^`]+)`", line)]
    rows = [line for line in lines if line.startswith("|")][1:]
    unreadable = [row for row in rows if not re.fullmatch(r"[|\s:-]+", row) and "`" not in row.split("|")[1]]
    return paths, unreadable


def _name(path: str | Path, name: str | None) -> str:
    if name:
        return name
    raw = Path(os.path.normpath(path))
    if raw.is_absolute():
        try:
            return raw.relative_to(REPO_ROOT).as_posix()
        except ValueError:
            return raw.as_posix()
    return raw.as_posix()


def _split(value: str, project: str = HOME_PROJECT) -> tuple[str, str]:
    """Split project:path; a path without a project belongs to the given one."""
    head, mark, rest = value.partition(":")
    return (head, rest) if mark else (project, value)


def _is_core(project: str, path: str) -> bool:
    p = path.lower()
    exact = {"makefile", "claude.md", "agents.md", "gemini.md",
             "scripts/lib/spec_intent.py", "scripts/lib/approval_source.py", "scripts/lib/secret_argv.py",
             "scripts/etc/agents/standing-approval.list"}
    return project.lower() == "security-checks" or p in exact or p.startswith((
        "bin/", "scripts/plugins/", ".githooks/", ".github/", ".claude/",
        "scripts/check-", "docs/process/", "docs/security/"))


def _allowed(project: str, path: str, entries: list[str]) -> bool:
    if path.startswith("/") or "\\" in path or ".." in path.split("/") or os.path.normpath(path) != path:
        return False
    for entry in entries:
        listed_project, listed_path = _split(entry)
        if project != listed_project:
            continue
        if listed_path in FOLDER_ENTRIES:
            if path.startswith(listed_path) and Path(path).suffix in FOLDER_ENTRIES[listed_path]:
                return True
        elif path == listed_path:
            return True
    return False


def _standing_gaps(text: str, spec_name: str, paths: list[str], unreadable: list[str]) -> list[str]:
    gaps: list[str] = []
    spec_project, spec_path = _split(spec_name)
    words = re.search(r"(?m)^\*\*Intent approval words:\*\*\s*(.+)$", text)
    said = words.group(1).lower() if words else ""
    if not all(any(term in said for term in terms) for terms in STANDING_POINTS):
        gaps.append("standing approval needs Intent approval words naming the four points")
    if not spec_path.startswith("docs/bugs/") and not re.search(r"docs/plans/[^\s`)]+\.md", text):
        gaps.append("standing approval must repair a docs/bugs spec or name its approved plan")
    if not paths:
        gaps.append("standing approval needs a Files section with paths")
    gaps.extend(f"standing approval cannot read a path in this row of the Files table: {row}" for row in unreadable)
    try:
        lines = STANDING_LIST.read_text(encoding="utf-8").splitlines()
    except (OSError, UnicodeError):
        lines = []
    entries = [line.strip() for line in lines if line.strip() and not line.lstrip().startswith("#")]
    bad = [entry for entry in entries if ":" not in entry or _is_core(*_split(entry))]
    if bad or not entries:
        gaps.append("the list for standing approval is " +
                    (f"invalid because of {', '.join(bad)}" if bad else "missing or empty") + "; nothing passes")
        entries = []
    for value in paths:
        project, path = _split(value, spec_project)
        if _is_core(spec_project, path) or _is_core(project, path):
            gaps.append(f"standing approval cannot touch the fixed core: {value}")
        elif not _allowed(project, path, entries):
            gaps.append(f"standing approval path is not on the list: {value}")
        else:
            steps = [REPO_ROOT.joinpath(*Path(path).parts[:n]) for n in range(1, len(Path(path).parts) + 1)]
            if any(step.is_symlink() for step in steps):
                gaps.append(f"standing approval path contains a symbolic link: {value}")
    return [f"{gap}; ask the operator" for gap in gaps]


def _source_gaps(spec_path: Path, spec: Parts, problems: list[str], logs_dir: Path) -> list[str]:
    if problems:
        return [f"the code cannot cover all checks: {problem}" for problem in problems]
    code = approval_code(*spec)
    if find(code, logs_dir):
        return []
    older: tuple[Answer, str, Parts | None] | None = None
    try:
        saved_files = sorted((Path.home() / SAVED_TEXT).glob("checks-*.txt"))
    except OSError:
        saved_files = []
    for saved_file in saved_files:
        saved = _saved_parts(saved_file)
        if saved is None or saved[0] != spec[0] or saved_file.stem == code:
            continue
        answer = find(saved_file.stem, logs_dir)
        if answer and (older is None or (answer.day, answer.time) > (older[0].day, older[0].time)):
            older = (answer, saved_file.stem, saved if approval_code(*saved) == saved_file.stem else None)
    ask = f"no plain yes of the operator found for {code}; ask again and show this code"
    if older is None:
        return [f"{ask} (no saved text of an older approval, so what changed is not known)"]
    answer, old_code, saved = older
    if saved is None:
        return [ask, f"an older version was approved on {answer.day}; what changed is not known"]
    return [ask, f"an older version was approved on {answer.day}; what changed: {', '.join(_changed_parts(saved, spec))}",
            "full diff: python3 scripts/lib/spec_intent.py diff "
            f"{shlex.quote(str(spec_path))} --name {shlex.quote(spec[0])} --old-code {old_code}"]


def _save_text(code: str, content: str) -> Path:
    target = Path.home() / SAVED_TEXT / f"{code}.txt"
    target.parent.mkdir(mode=0o700, parents=True, exist_ok=True)
    fd = os.open(target, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
    with os.fdopen(fd, "w", encoding="utf-8") as stream:
        stream.write(content)
    target.chmod(0o600)
    return target


def _saved_parts(path: Path) -> Parts | None:
    try: lines = path.read_text(encoding="utf-8").splitlines()
    except (OSError, UnicodeError): return None
    name = lines[0][6:] if lines and lines[0].startswith("name: ") else ""
    section = ""; items: list[dict[str, str]] = []; current: dict[str, str] | None = None
    must: list[str] = []; must_not: list[str] = []; files: list[str] = []
    for line in lines[1:]:
        if line in {"evidence:", "must:", "must_not:", "files:"}:
            if current: items.append(current); current = None
            section = line[:-1]; continue
        field = re.match(r"^  (id|kind|intent):\s*(.*)$", line)
        bullet = re.match(r"^  - (.*)$", line)
        if section == "evidence" and field:
            if field.group(1) == "id":
                if current: items.append(current)
                current = {"id": field.group(2)}
            elif current: current[field.group(1)] = field.group(2)
        elif bullet:
            if section == "must": must.append(bullet.group(1))
            elif section == "must_not": must_not.append(bullet.group(1))
            elif section == "files": files.append(bullet.group(1))
    if current: items.append(current)
    if not name: return None
    return name, items, must, must_not, files


def _changed_parts(old: Parts,
                   new: Parts) -> list[str]:
    old_name, old_items, old_must, old_not, old_files = old
    new_name, new_items, new_must, new_not, new_files = new
    changes: list[str] = []
    if old_name != new_name: changes.append("spec name changed")
    for label, left, right in (("intent", [i.get("intent", "") for i in old_items], [i.get("intent", "") for i in new_items]),
                               ("kind", [i.get("kind", "") for i in old_items], [i.get("kind", "") for i in new_items]),
                               ("id", [i.get("id", "") for i in old_items], [i.get("id", "") for i in new_items])):
        for index in range(max(len(left), len(right))):
            if index >= len(left) or index >= len(right) or left[index] != right[index]: changes.append(f"evidence {label} {index + 1} changed")
    for label, left, right in (("must", old_must, new_must), ("must_not", old_not, new_not)):
        for index in range(max(len(left), len(right))):
            if index >= len(left) or index >= len(right) or left[index] != right[index]: changes.append(f"{label} {index + 1} changed")
    for item in sorted(set(new_files) - set(old_files)): changes.append(f"file added: {item}")
    for item in sorted(set(old_files) - set(new_files)): changes.append(f"file removed: {item}")
    return changes or ["checks changed"]


def _spec_text(name: str, items: list[dict[str, str]], must: list[str], must_not: list[str], files: list[str]) -> str:
    rows = [f"name: {name}", "evidence:"]
    for item in items:
        rows.extend(f"  {key}: {item.get(key, '')}" for key in ("id", "kind", "intent"))
    rows += ["must:"] + [f"  - {x}" for x in must] + ["must_not:"] + [f"  - {x}" for x in must_not]
    rows += ["files:"] + [f"  - {x}" for x in sorted(files)]
    return "\n".join(rows) + "\n"


def check(path: str | Path, *, name: str | None = None, start_date: dt.date | None = None,
          projects_dir: str | Path | None = None) -> list[str]:
    """Return missing approval gaps, or an empty list when dispatch is allowed."""
    spec_path = Path(path)
    text = spec_path.read_text(encoding="utf-8")
    date = start_date or dt.date.today()
    if date < INTENT_RULE_DATE:
        return []
    gaps: list[str] = []
    acceptance = re.search(r"(?ms)^## Acceptance\s*\n```ya?ml\s*\n(.*?)^```", text)
    body = acceptance.group(1) if acceptance else ""
    evidence = re.search(
        r"(?ms)^evidence:\s*\n(.*?)(?=^[A-Za-z_][A-Za-z0-9_]*:|\Z)", body
    )
    if evidence:
        items = _evidence_items(evidence.group(1))
        if items is None:
            gaps.append("evidence section has no list items the checker can read")
        for item_id, state in items or []:
            if state == "unreadable":
                gaps.append(f"evidence item {item_id} is not a mapping the checker can read")
            elif state != "intent":
                gaps.append(f"evidence item {item_id} is missing intent")
    if re.search(
        r"(?m)^\*\*Intent approved:\*\*.*\d{4}-\d{2}-\d{2}.+$", text
    ) and not re.search(
        r"(?m)^\*\*Intent approved:\*\*\s*[^,\n]+,\s*\d{4}-\d{2}-\d{2}\s*$", text
    ):
        gaps.append(
            "**Intent approved:** line must end at the date (operator, YYYY-MM-DD); put any note on another line"
        )
    elif not re.search(
        r"(?m)^\*\*Intent approved:\*\*\s*[^,\n]+,\s*\d{4}-\d{2}-\d{2}\s*$", text
    ):
        gaps.append("missing **Intent approved:** header")
    approval = re.search(r"(?m)^\*\*Intent approved:\*\*\s*([^,\n]+),\s*(\d{4}-\d{2}-\d{2})\s*$", text)
    approver = approval.group(1).strip().lower() if approval else ""
    if approval and approver not in {"operator", "standing approval"}:
        gaps.append("**Intent approved:** must name exactly operator or standing approval")
    items, must, must_not, problems = _acceptance(text)
    paths, unreadable = _files(text)
    spec = (_name(path, name), items, must, must_not, paths)
    if approver == "operator" and date >= SOURCE_RULE_DATE:
        logs_dir = Path(projects_dir) if projects_dir is not None else Path.home() / ".claude/projects"
        gaps.extend(_source_gaps(spec_path, spec, problems, logs_dir))
    if approver == "standing approval":
        gaps.extend(_standing_gaps(text, spec[0], paths, unreadable))
    return gaps


def main() -> int:
    command = "check"
    argv = sys.argv[1:]
    if argv and argv[0] in {"code", "find", "check", "diff"}:
        command, argv = argv[0], argv[1:]
    parser = argparse.ArgumentParser()
    parser.add_argument("spec")
    parser.add_argument("--name")
    parser.add_argument("--projects-dir")
    parser.add_argument("--old-code")
    args = parser.parse_args(argv)
    try:
        spec_text = Path(args.spec).read_text(encoding="utf-8")
        items, must, must_not, problems = _acceptance(spec_text)
        spec = (_name(args.spec, args.name), items, must, must_not, _files(spec_text)[0])
        code = approval_code(*spec)
        if command in {"code", "find"} and problems:
            print(f"spec-intent: the code cannot cover all checks: {'; '.join(problems)}", file=sys.stderr)
            return 1
        if command == "code":
            _save_text(code, _spec_text(*spec))
            print(code)
            return 0
        if command == "diff":
            old_path = Path.home() / SAVED_TEXT / f"{args.old_code}.txt"
            old = _saved_parts(old_path) if args.old_code else None
            if old is None:
                print("spec-intent: saved approval text is unavailable", file=sys.stderr)
                return 2
            before = old_path.read_text(encoding="utf-8").splitlines(keepends=True)
            after = _spec_text(*spec).splitlines(keepends=True)
            sys.stdout.writelines(difflib.unified_diff(before, after, fromfile=str(old_path), tofile=str(args.spec)))
            return 0
        if command == "find":
            answer = find(code, args.projects_dir or Path.home() / ".claude/projects")
            if answer:
                question_end = answer.question.find(code) + len(code) if code in answer.question else len(answer.question)
                print(f"{answer.day} {answer.time} {answer.kind} {answer.session_id} {answer.question[max(0, question_end - 300):question_end]} | {answer.answer}")
            return 0
        gaps = check(args.spec, name=args.name, projects_dir=args.projects_dir)
    except (OSError, ValueError) as exc:
        print(f"spec-intent: cannot read spec: {exc}", file=sys.stderr)
        return 2
    if gaps:
        for gap in gaps:
            print(f"spec-intent: {args.spec}: {gap}", file=sys.stderr)
        return 1
    print(f"spec-intent: OK: {args.spec}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
