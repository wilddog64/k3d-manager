"""Pure validation and wire-format helpers for the M4 remote test client."""
import gzip
import hashlib
import io
import json
import re
import subprocess
import tarfile
import uuid
from pathlib import Path

from remote_test import faults as fault_module


MAX_INPUT = 64 * 1024 * 1024
FILE_RE = re.compile(r"scripts/tests/([a-z0-9_]+/)*test_[a-z0-9_]+\.py\Z")
BATS_RE = re.compile(r"scripts/tests/([a-z0-9_]+/)*[a-z0-9_]+\.bats\Z")
HOST_RE = re.compile(r"[A-Za-z0-9][A-Za-z0-9._-]*\Z")
PREFIX = "K3DM-REMOTE-TEST "
# The reasons of each status, as serve.py writes them.
REASONS = {
    "passed": {"ok"},
    "failed": {"exit_nonzero", "entry_rejected"},
    "timeout": {"timeout"},
    "truncated": {"output_truncated"},
    "error": {"input_too_large", "docker_failed", "stopped"},
    "refused": {"off", "battery", "memory", "e2e_busy", "busy", "no_image", "docker_down", "image_mismatch"},
}


def settings(path):
    """Read the M4 allowlisted KEY=value settings without evaluating values."""
    values = {"REMOTE_TEST_KEY": "~/.ssh/k3dm_remote_test", "REMOTE_TEST_HOST": "m2jump",
              "REMOTE_TEST_ACCEPT_SECS": "10", "REMOTE_TEST_TIMEOUT": "900"}
    allowed = set(values)
    try:
        lines = Path(path).read_text().splitlines()
    except FileNotFoundError:
        lines = []
    except OSError as exc:
        raise ValueError("cannot read remote-test settings") from exc
    for line in lines:
        if not line or line.startswith("#"):
            continue
        key, sep, value = line.partition("=")
        if sep and key in allowed:
            values[key] = value
    if not HOST_RE.fullmatch(values["REMOTE_TEST_HOST"]):
        raise ValueError("invalid REMOTE_TEST_HOST")
    for key, low, high in (("REMOTE_TEST_ACCEPT_SECS", 1, 60), ("REMOTE_TEST_TIMEOUT", 1, 900)):
        if not re.fullmatch(r"[0-9]+", values[key]) or not low <= int(values[key]) <= high:
            raise ValueError("invalid " + key)
        values[key] = int(values[key])
    return values


def kind(files):
    """Return the one supported test language for a nonempty file list."""
    files = list(files)
    if files and all(isinstance(path, str) and FILE_RE.fullmatch(path) for path in files):
        return "python"
    if files and all(isinstance(path, str) and BATS_RE.fullmatch(path) for path in files):
        return "bats"
    raise ValueError("files must all be eligible Python or bats test paths")


def eligible(files, local_only=False, local_only_path=None, bats_remote_path=None):
    """Validate requested paths and return the subset that must run locally."""
    files = list(files)
    if not files or len(files) > 50:
        raise ValueError("files must be 1 to 50 eligible test paths")
    file_kind = kind(files)
    if local_only:
        return files
    if file_kind == "bats":
        if bats_remote_path is None:
            bats_remote_path = Path(__file__).resolve().parents[2] / "etc/remote-test/bats-remote.list"
        try:
            entries = Path(bats_remote_path).read_text().splitlines()
        except OSError:
            return files
        proven = {line.strip() for line in entries if line.strip() and not line.lstrip().startswith("#")}
        return [path for path in files if path not in proven]
    if local_only_path is None:
        local_only_path = Path(__file__).resolve().parents[2] / "etc/remote-test/local-only.list"
    try:
        entries = Path(local_only_path).read_text().splitlines()
    except FileNotFoundError:
        entries = []
    blocked = {line.strip() for line in entries if line.strip() and not line.lstrip().startswith("#")}
    return [path for path in files if path in blocked]


def build(repo, ref, patch, files, faults=None):
    """Return (compressed package bytes, package SHA-256, commit, patch SHA-256)."""
    eligible(files)
    result = subprocess.run(["git", "-C", str(repo), "rev-parse", "--verify", "--end-of-options", ref + "^{commit}"],
                            check=False, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
    commit = result.stdout.strip()
    if result.returncode or not re.fullmatch(r"[0-9a-f]{40}", commit):
        raise ValueError("unknown ref")
    archive = subprocess.run(["git", "-C", str(repo), "archive", commit], check=False,
                             stdout=subprocess.PIPE, stderr=subprocess.PIPE)
    if archive.returncode:
        raise ValueError("cannot archive ref")
    patch_bytes = None
    patch_hash = None
    if patch is not None:
        try:
            patch_bytes = Path(patch).read_bytes()
        except OSError as exc:
            raise ValueError("cannot read patch") from exc
        patch_hash = hashlib.sha256(patch_bytes).hexdigest()
    fault_bytes = None
    if faults is not None:
        try:
            fault_bytes = Path(faults).read_bytes()
        except OSError as exc:
            raise ValueError("cannot read faults") from exc
        fault_module.load(fault_bytes)
    version = 3 if fault_bytes is not None else (1 if kind(files) == "python" else 2)
    job = {"version": version, "id": str(uuid.uuid4()), "commit": commit,
           "patch_sha256": patch_hash, "files": list(files)}
    if fault_bytes is not None:
        job["faults_sha256"] = hashlib.sha256(fault_bytes).hexdigest()
    raw = io.BytesIO()
    with tarfile.open(fileobj=raw, mode="w") as tar:
        for name, data in (("job.json", json.dumps(job, separators=(",", ":")).encode()),
                           ("src.tar", archive.stdout)) + ((("patch.diff", patch_bytes),) if patch_bytes is not None else ()) + ((("faults.json", fault_bytes),) if fault_bytes is not None else ()):
            info = tarfile.TarInfo(name)
            info.size = len(data)
            tar.addfile(info, io.BytesIO(data))
    package = gzip.compress(raw.getvalue(), compresslevel=1)
    if len(package) > MAX_INPUT:
        raise ValueError("package exceeds 64 MiB")
    return package, hashlib.sha256(package).hexdigest(), commit, patch_hash


def _parse_line(line):
    if line.startswith(PREFIX + "accepted "):
        match = re.fullmatch(r"K3DM-REMOTE-TEST accepted nonce=([0-9a-f]{32})\n", line)
        return ("accepted", {"nonce": match.group(1)}) if match else ("bad", {})
    if not line.startswith(PREFIX + "status="):
        return ("bad", {})
    match = re.fullmatch(
        r"K3DM-REMOTE-TEST status=(passed|failed|timeout|truncated|error|refused) rc=(-?[0-9]+) "
        r"reason=([a-z0-9_]+) nonce=([0-9a-f]{32}|-) input_sha256=([0-9a-f]{64}|-) "
        r"input_bytes=([0-9]+) image=(sha256:[0-9a-f]{64}|-) host=([A-Za-z0-9._-]+) secs=([0-9]+)\n", line)
    if not match:
        return ("bad", {})
    keys = ("status", "rc", "reason", "nonce", "input_sha256", "input_bytes", "image", "host", "secs")
    fields = dict(zip(keys, match.groups()))
    fields["rc"] = int(fields["rc"])
    fields["input_bytes"] = int(fields["input_bytes"])
    fields["secs"] = int(fields["secs"])
    unread = fields["input_sha256"] == "-" and fields["input_bytes"] == 0
    if fields["status"] == "refused":
        valid = fields["nonce"] == "-" and unread
    elif fields["status"] == "error":
        # The server can fail before it has read a byte, also after `accepted`.
        valid = unread or (fields["nonce"] != "-" and fields["input_sha256"] != "-")
    else:
        valid = "-" not in (fields["nonce"], fields["input_sha256"], fields["image"])
    valid = valid and fields["reason"] in REASONS[fields["status"]] and (fields["status"] == "passed") == (fields["rc"] == 0)
    return ("status", fields) if valid else ("bad", {})


def parse(lines):
    """Parse complete protocol lines; return nonce, last final, malformed, passthrough."""
    if isinstance(lines, (str, bytes)):
        lines = lines.splitlines(keepends=True)
    nonce = None
    final = None
    malformed = False
    passthrough = []
    for line in lines:
        if isinstance(line, bytes):
            line = line.decode("utf-8", "replace")
        # A line that the connection cut off is no answer.
        if not line.startswith(PREFIX) or not line.endswith("\n"):
            passthrough.append(line)
            continue
        kind, fields = _parse_line(line)
        if kind == "bad":
            malformed = True
        elif kind == "accepted":
            if nonce is not None or final is not None:
                malformed = True
            nonce = nonce or fields["nonce"]
        else:
            if final is not None or (fields["status"] == "refused" and nonce is not None):
                malformed = True
            final = fields
    return nonce, final, malformed, passthrough


def decide(nonce, final, malformed, sent, ssh_rc, timed_out):
    """Apply the result table and return (status, reason, rerun)."""
    if nonce is None:
        if malformed:
            return "error", "m2_error", True
        if final is None:
            return "error", "unreachable" if ssh_rc == 255 or timed_out else "m2_error", True
        if final["status"] == "refused":
            return "error", "refused_" + final["reason"], True
        return "error", "m2_error", True
    if malformed:
        return "error", "bad_result", False
    if final is None:
        return "error", "lost", True
    status, reason = final["status"], final["reason"]
    if final["nonce"] != nonce:
        return "error", "nonce_mismatch", False
    if status == "error":
        if reason == "docker_failed":
            return "error", "m2_docker_failed", True
        if reason == "stopped":
            return "error", "lost", True
        return "error", reason, False
    if status in ("timeout", "truncated"):
        # The server may have stopped to read before the end of the package.
        return status, reason, False
    if final["input_sha256"] != sent["sha256"] or final["input_bytes"] != sent["bytes"]:
        return "error", "input_mismatch", False
    if status == "failed":
        return "failed", reason, False
    if status == "passed" and final["rc"] == 0 and reason == "ok" and final["image"] != "-" and ssh_rc == 0:
        return "passed", "ok", False
    return "error", "bad_result", False
