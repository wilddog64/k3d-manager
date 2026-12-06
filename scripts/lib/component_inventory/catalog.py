"""Catalog loading and source-controlled pin parsing."""
import csv
import re
from pathlib import Path

FIELDS = ("id", "role", "desired_kind", "desired_file", "desired_anchor", "installed_kind",
          "installed_ref", "running_kind", "running_ref")
VERSION_TOKEN = re.compile(r"^[A-Za-z0-9._+-]{1,64}$")


class CatalogError(ValueError):
    """Invalid catalog row or missing pin anchor."""


def load_catalog(path):
    with Path(path).open(newline="", encoding="utf-8") as stream:
        lines = (line for line in stream if not line.startswith("#"))
        rows = list(csv.DictReader(lines, delimiter="\t"))
    if not rows or tuple(rows[0]) != FIELDS:
        raise CatalogError("catalog header is invalid")
    ids = set()
    for row in rows:
        if not row["id"] or row["id"] in ids or row["role"] not in ("hub", "hub-cluster"):
            raise CatalogError(f"{row.get('id') or 'catalog'}: invalid row")
        ids.add(row["id"])
        for key in FIELDS:
            if row[key] == "-":
                row[key] = ""
    return rows


def desired_value(row, repo_root):
    kind = row["desired_kind"]
    if kind in ("none", "unpinned"):
        return None, kind
    path = Path(repo_root) / row["desired_file"]
    try:
        content = path.read_text(encoding="utf-8")
    except OSError as exc:
        raise CatalogError(f"{row['id']}: pin source unavailable") from exc
    anchor = row["desired_anchor"]
    match = None
    if kind == "shell-var":
        pattern = rf"(?m)^\s*(?:export\s+)?{re.escape(anchor)}=(?:\"([^\"]*)\"|'([^']*)'|\$\{{{re.escape(anchor)}:-([^}}]*)\}})"
        match = re.search(pattern, content)
        value = next((item for item in match.groups() if item is not None), "") if match else None
        if value is not None:
            default = re.fullmatch(r"\$\{[A-Za-z_][A-Za-z0-9_]*:-([^}]*)\}", value)
            if default:
                value = default.group(1)
    elif kind == "yaml-chart":
        lines = content.splitlines()
        for index, line in enumerate(lines):
            if re.match(rf"^\s*chart:\s*{re.escape(anchor)}\s*(?:#.*)?$", line):
                indent = len(line) - len(line.lstrip())
                for later in lines[index + 1:]:
                    current = len(later) - len(later.lstrip())
                    if later.strip() and current < indent:
                        break
                    target = re.match(r"^\s*targetRevision:\s*['\"]?([^\s'\"]*)", later)
                    if target:
                        match = target.group(1)
                        break
                if match is not None:
                    break
        value = match
    elif kind == "yaml-image":
        match = re.search(rf"(?m)^\s*image:\s*{re.escape(anchor)}:([^\s#]+)", content)
        value = match.group(1) if match else None
    else:
        raise CatalogError(f"{row['id']}: unsupported desired kind")
    if value is None:
        raise CatalogError(f"{row['id']}: desired anchor not found")
    if value and not VERSION_TOKEN.fullmatch(value):
        return None, "unavailable"
    return (value or None), ("unpinned" if not value else kind)
