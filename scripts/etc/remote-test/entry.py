"""Validate and execute one sealed remote test bundle."""
import gzip
import hashlib
import io
import json
import os
import re
import subprocess
import sys
import tarfile
import uuid
import zlib
from pathlib import Path

FILE_PATTERN = re.compile(r"scripts/tests/([a-z0-9_]+/)*test_[a-z0-9_]+\.py")
HASH_PATTERN = re.compile(r"[0-9a-f]{64}")
COMMIT_PATTERN = re.compile(r"[0-9a-f]{40}")


class EntryError(Exception):
    """A rejected bundle with a safe reason token."""


def _read_bundle(stream):
    data = stream.read()
    try:
        unpacked = gzip.decompress(data)
    except (OSError, EOFError, zlib.error):
        raise EntryError("members")
    try:
        with tarfile.open(fileobj=io.BytesIO(unpacked), mode="r:") as archive:
            members = archive.getmembers()
            names = [member.name for member in members]
            if len(names) != len(set(names)):
                raise EntryError("members")
            if set(names) - {"job.json", "src.tar", "patch.diff"}:
                raise EntryError("members")
            if not {"job.json", "src.tar"}.issubset(names):
                raise EntryError("members")
            if any(not member.isfile() for member in members):
                raise EntryError("members")
            return {member.name: archive.extractfile(member).read() for member in members}
    except (tarfile.TarError, OSError, AttributeError):
        raise EntryError("members")


def _validate_job(raw):
    try:
        job = json.loads(raw.decode("utf-8"))
    except (UnicodeDecodeError, json.JSONDecodeError):
        raise EntryError("job")
    if not isinstance(job, dict):
        raise EntryError("job")
    files = job.get("files")
    if not isinstance(files, list) or not 1 <= len(files) <= 50:
        raise EntryError("job")
    if any(not isinstance(path, str) or not FILE_PATTERN.fullmatch(path) for path in files):
        raise EntryError("job")
    if not isinstance(job.get("commit"), str) or not COMMIT_PATTERN.fullmatch(job["commit"]):
        raise EntryError("job")
    if type(job.get("version")) is not int or job["version"] != 1:
        raise EntryError("job")
    try:
        uuid.UUID(job.get("id"))
    except (ValueError, TypeError, AttributeError):
        raise EntryError("job")
    patch_hash = job.get("patch_sha256")
    if patch_hash is not None and (not isinstance(patch_hash, str) or not HASH_PATTERN.fullmatch(patch_hash)):
        raise EntryError("job")
    return job


def _extract_source(data, source_dir):
    source_dir.mkdir(parents=True, exist_ok=True)
    try:
        with tarfile.open(fileobj=io.BytesIO(data), mode="r:") as archive:
            archive.extractall(source_dir, filter="data")
    except (tarfile.TarError, OSError):
        raise EntryError("source")


def main(work=Path("/work"), home=Path("/tmp/home"), stream=None):
    work = Path(work)
    home = Path(home)
    stream = stream or sys.stdin.buffer
    home.mkdir(parents=True, exist_ok=True)
    try:
        members = _read_bundle(stream)
        job = _validate_job(members["job.json"])
        patch_hash = job.get("patch_sha256")
        if ("patch.diff" in members) != (patch_hash is not None):
            raise EntryError("patch")
        source_dir = work / "src"
        _extract_source(members["src.tar"], source_dir)
        if patch_hash is not None:
            patch = members["patch.diff"]
            if hashlib.sha256(patch).hexdigest() != patch_hash:
                raise EntryError("patch")
            applied = subprocess.run(["git", "apply", "-"], cwd=source_dir, input=patch, capture_output=True)
            if applied.returncode:
                raise EntryError("patch")
        env = dict(os.environ)
        env["HOME"] = str(home)
        env["PYTHONDONTWRITEBYTECODE"] = "1"
        command = [sys.executable, "-m", "pytest", "-p", "no:cacheprovider", "-q", "--"] + job["files"]
        return subprocess.run(command, cwd=source_dir, env=env).returncode
    except EntryError as exc:
        print("entry: " + str(exc))
        return 64


if __name__ == "__main__":
    raise SystemExit(main())
