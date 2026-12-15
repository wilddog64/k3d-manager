#!/usr/bin/env python3
"""Reject hidden or undecodable text in added repository content."""

from __future__ import annotations

import argparse
import os
import re
import subprocess
import sys
import tarfile
import io
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from lib.hidden_text import Finding, classify, scan_text


DIFF_FLAGS = ["--text", "--no-ext-diff", "--no-textconv", "--no-color", "--no-renames", "-U0"]


def git(repo: str, args: list[str], *, binary: bool = False) -> bytes:
    result = subprocess.run(["git", "-C", repo, *args], stdout=subprocess.PIPE, stderr=subprocess.PIPE)
    if result.returncode:
        raise RuntimeError(result.stderr.decode("utf-8", "replace").strip() or "git command failed")
    return result.stdout if binary else result.stdout


def parse_added(diff: bytes) -> dict[str, set[int]]:
    result: dict[str, set[int]] = {}
    path = ""
    line_no = 0
    for raw in diff.decode("utf-8", "replace").splitlines():
        if raw.startswith("+++ b/"):
            path = raw[6:]
            result.setdefault(path, set())
        elif raw.startswith("@@"):
            match = re.search(r"\+(\d+)(?:,(\d+))?", raw)
            if match:
                line_no = int(match.group(1))
        elif raw.startswith("+") and not raw.startswith("+++"):
            if path:
                result.setdefault(path, set()).add(line_no)
            line_no += 1
        elif raw.startswith(" "):
            line_no += 1
    return result


def tree_files(repo: str, rev: str) -> list[str]:
    return [p.decode("utf-8", "surrogateescape") for p in git(repo, ["ls-tree", "-r", "--name-only", "-z", rev]).split(b"\0") if p]


def blob(repo: str, rev: str, path: str) -> bytes:
    return git(repo, ["show", f"{rev}:{path}"], binary=True)


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--repo", default=os.getcwd())
    modes = parser.add_mutually_exclusive_group(required=True)
    modes.add_argument("--staged", action="store_true")
    modes.add_argument("--range")
    modes.add_argument("--all", action="store_true")
    args = parser.parse_args()
    repo = os.path.abspath(args.repo)
    try:
        if args.all:
            archive = git(repo, ["archive", "--format=tar", "HEAD"])
            members = {}
            with tarfile.open(fileobj=io.BytesIO(archive), mode="r:") as tar:
                for member in tar:
                    if member.isfile():
                        stream = tar.extractfile(member)
                        if stream is not None:
                            members[member.name] = stream.read()
                    elif member.issym():
                        members[member.name] = member.linkname.encode("utf-8")
            changed = {p: set() for p in members}
            rev = "HEAD"
        elif args.staged:
            changed = parse_added(git(repo, ["diff", *DIFF_FLAGS, "--cached"]))
            rev = None
        else:
            if ".." not in args.range:
                raise RuntimeError("range must be A..B")
            a, b = args.range.split("..", 1)
            if not a or not b:
                raise RuntimeError("range must be A..B")
            changed = parse_added(git(repo, ["diff", *DIFF_FLAGS, a, b]))
            rev = b
        findings: list[Finding] = []
        hidden_count = 0
        for path, added in changed.items():
            if not args.all and not added:
                continue
            if args.all:
                raw = members[path]
            elif args.staged:
                raw = git(repo, ["show", f":{path}"], binary=True)
            else:
                raw = blob(repo, rev or "HEAD", path)
            text, error = classify(path, raw)
            if error:
                findings.append(Finding(path, 1, "H3", error))
            elif text is not None:
                path_findings = scan_text(path, text, None if args.all else added)
                if args.all:
                    findings.extend(item for item in path_findings if item.rule != "H2")
                else:
                    findings.extend(path_findings)
                if args.all:
                    hidden_count += sum(1 for item in path_findings if item.rule == "H2")
        for finding in findings:
            rendered = "".join(f"<U+{ord(c):04X}>" if ord(c) < 32 or ord(c) == 127 or __import__("unicodedata").category(c) in {"Cf", "Co", "Cn", "Mn"} or 0xE0000 <= ord(c) <= 0xE007F else c for c in finding.text)
            print(f"{finding.path}:{finding.line}: {finding.rule}: {rendered[:200]}", file=sys.stderr)
        if args.all:
            print(f"check-hidden-text: {hidden_count} non-marker hidden regions")
        return 1 if findings else 0
    except (RuntimeError, OSError) as exc:
        print(f"check-hidden-text: {exc}", file=sys.stderr)
        return 2


if __name__ == "__main__":
    raise SystemExit(main())
