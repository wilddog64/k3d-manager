"""Status transitions and the privacy-preserving webhook command ledger."""

import ctypes
import datetime
import json
import os
import re
import threading
from pathlib import Path

from webhook.config import COMMAND_LEDGER
from webhook.log import get_logger

_LOCK = threading.Lock()
_LOG = get_logger("webhook.commands")
_ID = re.compile(r"^[0-9a-f]{8}$")
_ACTION = re.compile(r"^[a-z][a-z0-9-]{0,40}$")
_PROVIDERS = {"aws", "gcp", "az", "hostinger", "hub"}
_EVENTS = {"queued": "accepted", "running": "started", "detached": "detached", "success": "finished",
           "failed": "finished", "delivery_failed": "finished", "killed": "finished",
           "lost": "lost"}
_UNAVAILABLE_LOGGED = False


def _now():
    return datetime.datetime.now(datetime.timezone.utc).isoformat()


def _ledger_path():
    return COMMAND_LEDGER


def _append(event):
    path = _ledger_path()
    try:
        if not path.parent.exists():
            path.parent.mkdir(mode=0o700, parents=True, exist_ok=True)
        encoded = (json.dumps(event, separators=(",", ":"), sort_keys=True) + "\n").encode()
        with _LOCK:
            if path.exists() and path.stat().st_size > 5 * 1024 * 1024:
                backup = path.with_name(path.name + ".1")
                try:
                    backup.unlink()
                except FileNotFoundError:
                    pass
                os.replace(path, backup)
            fd = os.open(path, os.O_WRONLY | os.O_CREAT | os.O_APPEND | getattr(os, "O_NOFOLLOW", 0), 0o600)
            try:
                os.fchmod(fd, 0o600)
                os.write(fd, encoded)
            finally:
                os.close(fd)
    except Exception as exc:  # ledger failure must never fail a job
        _LOG.error("command ledger write failed: %s", type(exc).__name__)


def set_status(job_dir, status, **fields):
    """Write the status file and its enum-only event. Anchors are not jobs."""
    job_dir = Path(job_dir)
    job_dir.mkdir(mode=0o700, parents=True, exist_ok=True)
    if status in {"success", "failed", "delivery_failed"} and (job_dir / "kill_requested").is_file():
        status = "killed"
    (job_dir / "status").write_text(status)
    if status == "thread-anchor":
        return
    job_id = job_dir.name
    if not _ID.fullmatch(job_id):
        return
    event = _EVENTS.get(status)
    if event is None:
        return
    data = {"ts": _now(), "event": event, "job_id": job_id}
    if event == "accepted":
        action = fields.get("action")
        if action is None:
            try:
                action = (job_dir / "action").read_text().strip()
            except OSError:
                action = None
        data["action"] = action if isinstance(action, str) and _ACTION.fullmatch(action) else "other"
        provider = fields.get("provider")
        if provider is None:
            try:
                provider = (job_dir / "provider").read_text().strip()
            except OSError:
                provider = None
        data["provider"] = provider if provider in _PROVIDERS else None
        role = fields.get("submitter_role")
        data["submitter_role"] = role if isinstance(role, str) and _ACTION.fullmatch(role) else "other"
        if data["provider"]:
            (job_dir / "provider").write_text(data["provider"])
    elif event == "started":
        kind = fields.get("kind", "in_process")
        data["kind"] = kind if kind in {"child", "in_process"} else "in_process"
        if data["kind"] == "child" and isinstance(fields.get("pid"), int):
            data["pid"] = fields["pid"]
    elif event == "finished":
        data["status"] = status
    elif event in {"lost", "detached"}:
        data["reason"] = fields.get("reason") if fields.get("reason") in {
            "webhook_restart", "over_age", "detached_exit", "detached_timeout", "identity_unchecked"
        } else "webhook_restart"
        if isinstance(fields.get("pid"), int):
            data["pid"] = fields["pid"]
    _append(data)


def process_start_tv(pid):
    """Return tagged process identity without forking."""
    global _UNAVAILABLE_LOGGED
    if os.uname().sysname == "Darwin":
        try:
            class ProcBsdInfo(ctypes.Structure):
                _fields_ = [("prefix", ctypes.c_byte * 120), ("start_sec", ctypes.c_uint64),
                            ("start_usec", ctypes.c_uint64)]
            lib = ctypes.CDLL("/usr/lib/libproc.dylib", use_errno=True)
            info = ProcBsdInfo()
            size = lib.proc_pidinfo(int(pid), 3, 0, ctypes.byref(info), ctypes.sizeof(info))
            if size != ctypes.sizeof(info):
                return "gone", None
            return "ok", (int(info.start_sec), int(info.start_usec))
        except Exception:
            pass
    elif os.path.isdir("/proc"):
        try:
            stat = Path(f"/proc/{int(pid)}/stat").read_text()
            rest = stat[stat.rfind(")") + 2:].split()
            if rest[0] == "Z":
                return "gone", None
            return "ok", (int(rest[19]), 0)
        except (FileNotFoundError, ProcessLookupError):
            return "gone", None
        except Exception:
            return "gone", None
    if not _UNAVAILABLE_LOGGED:
        _LOG.error("process identity backend unavailable")
        _UNAVAILABLE_LOGGED = True
    return "unavailable", None


def record_pid(job_dir, pid):
    """Persist a child pid and identity; this function never raises."""
    job_dir = Path(job_dir)
    record = {"pid": int(pid), "started_ts": _now()}
    try:
        tag, value = process_start_tv(pid)
        if tag == "ok":
            record["start_tv"] = [int(value[0]), int(value[1])]
    except Exception:
        pass
    try:
        path = job_dir / "pid"
        path.write_text(json.dumps(record))
        path.chmod(0o600)
    except Exception as exc:
        _LOG.error("pid record failed: %s", type(exc).__name__)


def process_matches(job_dir):
    try:
        record = json.loads((Path(job_dir) / "pid").read_text())
        result, value = process_start_tv(record["pid"])
        if not isinstance(record.get("start_tv"), list):
            return ("unavailable" if result == "unavailable" else "gone"), record
        if result == "ok" and value == tuple(record["start_tv"]):
            return "ok", record
        return result if result == "unavailable" else "gone", record
    except Exception:
        return "gone", None


def leave_detached(job_dir, to, reason, overlap_lock):
    """Transition detached jobs under the webhook's global overlap lock."""
    path = Path(job_dir) / "status"
    try:
        with overlap_lock:
            if path.read_text().strip() != "detached":
                return False
            set_status(job_dir, to, reason=reason)
            return True
    except OSError:
        return False
