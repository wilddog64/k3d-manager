#!/usr/bin/env python3
"""Regenerate code-owned Markdown blocks; checks read the working tree, so an unstaged
regeneration passes pre-commit and CI catches it.
"""
from __future__ import annotations

import argparse
import ast
import os
import re
import subprocess
import sys
from pathlib import Path
from typing import Callable

MARKER = re.compile(r"^<!-- (/?generated:([a-z0-9-]+)) -->[ \t]*$")
FENCE = re.compile(r"^ {0,3}(`{3,}|~{3,})")
COVERS = re.compile(r"^<!-- covers: (.*?) -->[ \t]*$")
COVERS_CANDIDATE = re.compile(r"^\s*<!--\s*covers")

def parse_covers(text: str) -> tuple[list[tuple[int, list[str]]], list[tuple[int, str]]]:
    lines = text.replace("\r\n", "\n").splitlines()
    un_fenced = []
    fence = None
    for i, line in enumerate(lines):
        fm = FENCE.match(line)
        if fence:
            if fm and fm.group(1)[0] == fence[0] and len(fm.group(1)) >= len(fence):
                fence = None
            continue
        if fm:
            fence = fm.group(1)
            continue
        un_fenced.append(i)
    h1 = next((i for i in un_fenced if re.match(r"^# .+", lines[i])), None)
    expected = None
    if h1 is not None:
        expected = next((i for i in range(h1 + 1, len(lines)) if lines[i].strip()), None)
    valid, errors = [], []
    for i, line in enumerate(lines):
        if i not in un_fenced:
            continue
        if COVERS_CANDIDATE.search(line):
            match = COVERS.fullmatch(line)
            if i != expected or not match:
                errors.append((i + 1, "misplaced or malformed covers line"))
            else:
                valid.append((i + 1, match.group(1).split()))
    return valid, errors

def check_covers(root: Path, rel: str, text: str) -> None:
    valid, errors = parse_covers(text)
    if errors:
        fail(rel, *errors[0])
    for line, globs in valid:
        if not globs:
            fail(rel, line, "invalid covers glob <empty>")
        for glob in globs:
            if glob.startswith((":", "-", "/")) or ".." in glob:
                fail(rel, line, f"invalid covers glob {glob}")
            env = dict(os.environ)
            env.pop("GIT_LITERAL_PATHSPECS", None)
            env.pop("GIT_GLOB_PATHSPECS", None)
            try:
                result = subprocess.run(["git", "-C", str(root), "ls-files", "-z", "--", glob],
                                        capture_output=True, check=True, env=env)
            except (OSError, subprocess.CalledProcessError) as exc:
                raise ValueError(f"git ls-files failed: {exc}") from None
            if not result.stdout:
                fail(rel, line, f"covers glob {glob} matches no tracked file")

def fail(path: str, line: int, problem: str) -> None:
    raise ValueError(f"{path}:{line}: {problem}")

def tracked_docs(root: Path) -> list[Path]:
    try:
        result = subprocess.run(["git", "-C", str(root), "ls-files", "-z", "--", "docs/*.md", "docs/**/*.md"], check=True, capture_output=True)
    except (OSError, subprocess.CalledProcessError) as exc:
        raise ValueError(f"git ls-files failed: {exc}") from None
    return [root / p.decode() for p in result.stdout.split(b"\0") if p and (root / p.decode()).is_file()]

def parse_blocks(path: Path, rel: str, text: str) -> list[tuple[str, int, int, int]]:
    lines = text.splitlines(keepends=True)
    blocks = []
    names = set()
    opened = None
    fence = None
    for idx, line in enumerate(lines):
        bare = line.rstrip("\r\n")
        fm = FENCE.match(bare)
        if fence:
            if fm and fm.group(1)[0] == fence[0] and len(fm.group(1)) >= len(fence):
                fence = None
            continue
        if fm:
            fence = fm.group(1)
            continue
        marker = MARKER.fullmatch(bare)
        if not marker:
            continue
        token, name = marker.groups()
        if token.startswith("/"):
            if opened is None:
                fail(rel, idx + 1, "closing marker without opening marker")
            if opened[0] != name:
                fail(rel, idx + 1, f"mismatched closing marker for {name}; expected {opened[0]}")
            blocks.append((name, opened[1], opened[2], idx))
            opened = None
        else:
            if opened is not None:
                fail(rel, idx + 1, "nested generated marker")
            if name in names:
                fail(rel, idx + 1, f"generated block {name} used twice")
            names.add(name)
            opened = (name, idx, idx + 1)
    if opened:
        fail(rel, opened[1] + 1, f"unclosed generated marker {opened[0]}")
    return blocks

def literal_assignment(root: Path, rel: str, assignment: str):
    path = root / rel
    try:
        tree = ast.parse(path.read_text(encoding="utf-8"), filename=rel)
    except (OSError, SyntaxError, UnicodeError) as exc:
        raise ValueError(f"{rel}:1: cannot parse source: {exc}") from None
    for node in tree.body:
        if isinstance(node, (ast.Assign, ast.AnnAssign)):
            targets = node.targets if isinstance(node, ast.Assign) else [node.target]
            if any(isinstance(t, ast.Name) and t.id == assignment for t in targets):
                try:
                    value = ast.literal_eval(node.value)
                except (ValueError, TypeError, SyntaxError, MemoryError, RecursionError):
                    raise ValueError(f"{rel}:{node.lineno}: {assignment} is not a literal") from None
                if not isinstance(value, dict):
                    raise ValueError(f"{rel}:{node.lineno}: {assignment} is not a dict literal")
                return value
    raise ValueError(f"{rel}:1: missing {assignment} assignment")

def cell(value: object) -> str:
    return str(value).replace("|", r"\|")

def modules(root: Path) -> str:
    rows = []
    for path in sorted((root / "scripts/lib/webhook").glob("*.py")):
        if path.name == "__init__.py":
            continue
        try:
            source = path.read_text(encoding="utf-8")
            tree = ast.parse(source, filename=str(path))
        except (OSError, SyntaxError, UnicodeError) as exc:
            raise ValueError(f"scripts/lib/webhook/{path.name}:1: cannot parse source: {exc}") from None
        imports = set()
        for node in ast.walk(tree):
            if isinstance(node, ast.Import):
                imports.update(a.name.split(".")[1] for a in node.names if a.name.startswith("webhook.") and len(a.name.split(".")) > 1)
            elif isinstance(node, ast.ImportFrom):
                if node.level == 1 and node.module:
                    imports.add(node.module.split(".")[0])
                elif node.level == 0 and node.module and node.module.startswith("webhook."):
                    imports.add(node.module.split(".")[1])
                elif node.level == 1 and node.module is None:
                    imports.update(a.name for a in node.names if a.name != "*")
                elif node.level == 0 and node.module == "webhook":
                    imports.update(a.name for a in node.names if a.name != "*")
        imports.discard("__init__")
        imports.discard(path.stem)
        doc = ast.get_docstring(tree)
        responsibility = doc.splitlines()[0] if doc else "-"
        deps = ", ".join(f"`{x}`" for x in sorted(imports)) or "-"
        rows.append(f"| `{cell('webhook/' + path.name)}` | {len(source.splitlines())} | {cell(responsibility)} | {deps} |")
    return "| Module | Lines | Responsibility | Intra-package imports |\n|--------|------:|----------------|-----------------------|\n" + "\n".join(rows) + "\n"

def routes(root: Path) -> str:
    data = literal_assignment(root, "bin/k3dm-webhook", "_POST_ROUTES"), literal_assignment(root, "bin/k3dm-webhook", "_GET_ROUTES")
    rows = []
    for method, mapping in zip(("POST", "GET"), data):
        for route, entry in sorted(mapping.items()):
            if not isinstance(entry, dict) or "min_role" not in entry:
                raise ValueError(f"bin/k3dm-webhook:1: {method} route {route} lacks min_role")
            role = str(entry["min_role"])
            if entry.get("dynamic"):
                role += "; " + str(entry["dynamic"])
            rows.append(f"| {method} | `{cell(route)}` | {cell(role)} |")
    return "| Method | Route key | Minimum role |\n|--------|-----------|--------------|\n" + "\n".join(rows) + "\n"

def confirm_targets(root: Path) -> str:
    targets = literal_assignment(root, "scripts/lib/webhook/make_targets.py", "MAKE_TARGETS")
    rows = []
    for name, entry in sorted(targets.items()):
        if isinstance(entry, dict) and entry.get("confirm") is True:
            rows.append(f"| `{cell(name)}` | `{cell(entry.get('min_role', entry.get('role', '-')))}` |")
    return "| Target | Minimum role |\n|--------|--------------|\n" + "\n".join(rows) + "\n"

def monolith_size(root: Path) -> str:
    path = root / "bin/k3dm-webhook"
    try:
        count = len(path.read_text(encoding="utf-8").splitlines())
    except (OSError, UnicodeError) as exc:
        raise ValueError(f"bin/k3dm-webhook:1: cannot read source: {exc}") from None
    return f"`bin/k3dm-webhook` is {count} lines.\n"

GENERATORS: dict[str, Callable[[Path], str]] = {
    "webhook-modules": modules,
    "webhook-routes": routes,
    "webhook-confirm-targets": confirm_targets,
    "webhook-monolith-size": monolith_size,
}

def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--check", action="store_true")
    parser.add_argument("--root", type=Path, default=Path(__file__).resolve().parents[1])
    args = parser.parse_args()
    root = args.root.resolve()
    try:
        changes = []
        pending: list[tuple[Path, str]] = []
        for path in tracked_docs(root):
            rel = path.relative_to(root).as_posix()
            original = path.read_text(encoding="utf-8")
            check_covers(root, rel, original)
            blocks = parse_blocks(path, rel, original)
            lines = original.splitlines(keepends=True)
            replacements = []
            for name, opening, body_start, closing in blocks:
                if name not in GENERATORS:
                    fail(rel, opening + 1, f"unknown generated block {name}")
                try:
                    body = GENERATORS[name](root)
                except ValueError as exc:
                    raise ValueError(f"{rel}:{opening + 1}: {exc}") from None
                if not body.endswith("\n"):
                    body += "\n"
                current = "".join(lines[body_start:closing])
                if current != body:
                    start_offset = sum(len(x) for x in lines[:body_start])
                    end_offset = sum(len(x) for x in lines[:closing])
                    replacements.append((start_offset, end_offset, body))
                    changes.append((rel, name))
            rendered = original
            for start_offset, end_offset, body in reversed(replacements):
                rendered = rendered[:start_offset] + body + rendered[end_offset:]
            if rendered != original:
                pending.append((path, rendered))
        if args.check:
            for rel, name in changes:
                print(f"{rel}: block {name} is stale")
            return 1 if changes else 0
        for path, rendered in pending:
            path.write_text(rendered, encoding="utf-8", newline="")
        for rel, name in changes:
            print(f"{rel}: block {name} regenerated")
        return 0
    except ValueError as exc:
        print(str(exc), file=sys.stderr)
        return 2

if __name__ == "__main__":
    raise SystemExit(main())
