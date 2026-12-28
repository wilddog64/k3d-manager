"""Validate and execute one sealed remote test bundle."""
import gzip
import hashlib
import importlib.util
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



def _load_faults():
    """faults.py lies beside this file in the image and in scripts/lib in the repository; -I hides both."""
    here = Path(__file__).resolve()
    path = here.with_name("faults.py")
    if not path.exists():
        path = here.parents[2] / "lib/remote_test/faults.py"
    spec = importlib.util.spec_from_file_location("remote_test_faults", path)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


fault_runner = _load_faults()
FILE_PATTERN = re.compile(r"scripts/tests/([a-z0-9_]+/)*test_[a-z0-9_]+\.py")
BATS_PATTERN = re.compile(r"scripts/tests/([a-z0-9_]+/)*[a-z0-9_]+\.bats")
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
            if set(names) - {"job.json", "src.tar", "patch.diff", "faults.json"}:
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
    if type(job.get("version")) is not int or job["version"] not in (1, 2, 3):
        raise EntryError("job")
    pattern = FILE_PATTERN if job["version"] == 1 else BATS_PATTERN if job["version"] == 2 else None
    if job["version"] == 3:
        if all(isinstance(path, str) and FILE_PATTERN.fullmatch(path) for path in files):
            pattern = FILE_PATTERN
        elif all(isinstance(path, str) and BATS_PATTERN.fullmatch(path) for path in files):
            pattern = BATS_PATTERN
        else:
            raise EntryError("job")
    if any(not isinstance(path, str) or not pattern.fullmatch(path) for path in files):
        raise EntryError("job")
    if not isinstance(job.get("commit"), str) or not COMMIT_PATTERN.fullmatch(job["commit"]):
        raise EntryError("job")
    try:
        uuid.UUID(job.get("id"))
    except (ValueError, TypeError, AttributeError):
        raise EntryError("job")
    patch_hash = job.get("patch_sha256")
    if patch_hash is not None and (not isinstance(patch_hash, str) or not HASH_PATTERN.fullmatch(patch_hash)):
        raise EntryError("job")
    if job["version"] == 3:
        if not isinstance(job.get("faults_sha256"), str) or not HASH_PATTERN.fullmatch(job["faults_sha256"]):
            raise EntryError("faults")
    elif "faults_sha256" in job:
        raise EntryError("faults")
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
        if (job["version"] == 3) != ("faults.json" in members):
            raise EntryError("faults")
        if job["version"] == 3:
            if hashlib.sha256(members["faults.json"]).hexdigest() != job["faults_sha256"]:
                raise EntryError("faults")
            fault_runner.load(members["faults.json"])
        patch_hash = job.get("patch_sha256")
        if ("patch.diff" in members) != (patch_hash is not None):
            raise EntryError("patch")
        if patch_hash is not None and hashlib.sha256(members["patch.diff"]).hexdigest() != patch_hash:
            raise EntryError("patch")
        if job["version"] == 3:
            work.mkdir(parents=True, exist_ok=True)
            def command(tree, run_home, run_tmp, files):
                if job["files"][0].endswith(".bats"):
                    return ["bats", "--formatter", "tap"] + files
                return [sys.executable, "-m", "pytest", "-p", "no:cacheprovider", "-q", "-rfE", "--tb=no"] + files
            try:
                return fault_runner.run(members["src.tar"], members.get("patch.diff"), members["faults.json"],
                                        job["files"], "bats" if job["files"][0].endswith(".bats") else "python",
                                        _extract_source, command, parent=work)[1]
            except fault_runner.SourceError:
                raise EntryError("source")
            except fault_runner.PatchError:
                raise EntryError("patch")
            except ValueError:
                raise EntryError("faults")
        source_dir = work / "src"
        _extract_source(members["src.tar"], source_dir)
        if patch_hash is not None:
            patch = members["patch.diff"]
            applied = subprocess.run(["git", "apply", "-"], cwd=source_dir, input=patch, capture_output=True,
                                     env={**os.environ, "GIT_CEILING_DIRECTORIES": os.path.realpath(work)})
            if applied.returncode:
                raise EntryError("patch")
        env = dict(os.environ)
        env["HOME"] = str(home)
        env["PYTHONDONTWRITEBYTECODE"] = "1"
        if job["version"] == 2:
            command = ["bats", "--formatter", "tap"] + job["files"]
            return subprocess.run(command, cwd=source_dir, env=env, stdin=subprocess.DEVNULL).returncode
        command = [sys.executable, "-m", "pytest", "-p", "no:cacheprovider", "-q", "--"] + job["files"]
        return subprocess.run(command, cwd=source_dir, env=env).returncode
    except EntryError as exc:
        print("entry: " + str(exc))
        return 64


def as_first_process(work):
    """Run `work` in a child and collect every process that ends, as process 1 of a container has to.

    Without it an orphan that ended stays visible, and a test that waits until it is gone fails.
    """
    child = os.fork()
    if child == 0:
        return work()
    while True:
        pid, status = os.wait()
        if pid == child:
            code = os.waitstatus_to_exitcode(status)
            return code if code >= 0 else 128 - code


if __name__ == "__main__":
    raise SystemExit(as_first_process(main) if os.getpid() == 1 else main())
