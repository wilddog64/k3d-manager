#!/usr/bin/env python3
"""Refuse a secret variable in a program argument, unless the list names the place."""
from __future__ import annotations

import argparse
import re
import subprocess
import sys
from collections import Counter
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT / "scripts" / "lib"))
from secret_argv import RULES, scan_text  # noqa: E402

LIST = "scripts/etc/agent/secret-argv-allowlist"
SKIP_PREFIX = ("docs/", "memory-bank/", "scripts/tests/", "scripts/lib/foundation/")
SKIP_FOLDER = {"test", "tests", "__tests__", "node_modules"}
SKIP_END = (".md", ".bats", ".json", ".lock", ".html", ".css")
HELP = "send it on stdin or with -H @<(...); examples: scripts/lib/keychain_write.sh, bin/cluster-status"


class CannotRun(Exception):
    pass


def git(*args: str, stdin: bytes | None = None) -> bytes:
    done = subprocess.run(["git", *args], cwd=ROOT, input=stdin, capture_output=True, check=False)
    if done.returncode != 0:
        raise CannotRun(f"git {args[0]} failed: {done.stderr.decode('utf-8', 'replace').strip()}")
    return done.stdout


def index() -> dict[str, str]:
    """Path to blob id of each regular file in the index."""
    files = {}
    for row in git("ls-files", "-s", "-z").decode("utf-8", "surrogateescape").split("\0"):
        if row:
            meta, path = row.split("\t", 1)
            mode, blob, _stage = meta.split()
            if mode.startswith("100"):
                files[path] = blob
    return files


def blobs(files: dict[str, str]) -> dict[str, bytes]:
    data = git("cat-file", "--batch", stdin="".join(f"{blob}\n" for blob in files.values()).encode())
    found, at = {}, 0
    for path in files:
        end = data.index(b"\n", at)
        header = data[at:end].split()
        if len(header) != 3:
            raise CannotRun(f"git has no content for {path}")
        size = int(header[2])
        found[path] = data[end + 1 : end + 1 + size]
        at = end + 1 + size + 1
    return found


def scanned(path: str) -> bool:
    return not (
        path.startswith(SKIP_PREFIX) or path.endswith(SKIP_END) or SKIP_FOLDER & set(path.split("/")[:-1])
    )


def read_list(raw: bytes, exists) -> list[tuple[str, str, str]]:
    entries = []
    for number, line in enumerate(raw.decode("utf-8", "replace").splitlines(), 1):
        fields = line.split("\t")
        if len(fields) != 4 or not re.fullmatch(r"[0-9a-f]{12}", fields[0]) or not fields[1]:
            raise CannotRun(f"{LIST}:{number}: needs fingerprint, path, rule and reason, separated by tabs")
        if fields[2] not in RULES:
            raise CannotRun(f"{LIST}:{number}: unknown rule")
        reason = fields[3]
        if re.fullmatch(r"docs/bugs/[^/\s]+\.md", reason):
            if not exists(reason):
                raise CannotRun(f"{LIST}:{number}: the bug file does not exist")
        elif not re.fullmatch(r"safe: \S.*", reason):
            raise CannotRun(f"{LIST}:{number}: the reason must be docs/bugs/<file>.md or safe: <why>")
        entries.append((fields[0], fields[1], fields[2]))
    return entries


def run(staged: bool, show: bool) -> int:
    files = index()
    wanted = {path: blob for path, blob in files.items() if scanned(path) or path == LIST}
    if staged:
        texts = blobs(wanted)
    else:
        texts = {path: (ROOT / path).read_bytes() for path in wanted if (ROOT / path).is_file()}
    raw_list = texts.pop(LIST, None)
    findings = [
        finding
        for path, raw in texts.items()
        if b"\0" not in raw
        for finding in scan_text(path, raw.decode("utf-8", "replace"))
    ]
    if show:
        for f in findings:
            print(f"{f.fingerprint}\t{f.path}\t{f.rule}\t")
        return 0
    if raw_list is None:
        raise CannotRun(f"{LIST} is missing")
    exists = files.__contains__ if staged else lambda path: (ROOT / path).is_file()
    left = Counter(read_list(raw_list, exists))
    new = []
    for f in findings:
        key = (f.fingerprint, f.path, f.rule)
        if left[key]:
            left[key] -= 1
        else:
            new.append(f)
    for f in new:
        print(f"{f.path}:{f.line}: {f.rule}: a secret in a program argument; {HELP}", file=sys.stderr)
    stale = list(left.elements())
    for mark, path, rule in stale:
        print(f"{LIST}: {mark} {path} {rule}: no such place now; remove this line", file=sys.stderr)
    return 1 if new or stale else 0


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--staged", action="store_true", help="read the files in the index")
    parser.add_argument("--print", dest="show", action="store_true", help="print a list line for each place")
    args = parser.parse_args()
    try:
        return run(args.staged, args.show)
    except (CannotRun, OSError, ValueError) as error:
        print(f"check-secret-argv could not run: {error}", file=sys.stderr)
        return 2


if __name__ == "__main__":
    raise SystemExit(main())
