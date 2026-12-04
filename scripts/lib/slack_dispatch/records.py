"""Locked, file-backed records for Slack agent dispatch."""

import hashlib
import json
import os
import re
import secrets
import threading
from datetime import datetime, timedelta, timezone
from pathlib import Path

from webhook.config import JOB_DIR

S_ID_RE = re.compile(r"^s[0-9]+-[0-9a-f]{8}$")
RECORD_LOCK = threading.Lock()
ROOT = Path(JOB_DIR) / "slack-dispatch"
RECORDS = ROOT / "records"
EVENTS = ROOT / "events"
ACTIVE = {"pending", "approved", "taken", "started"}
TERMINAL = {"denied", "refused", "exited", "expired"}
TRANSITIONS = {
    "pending": {"approved", "denied", "expired"},
    "approved": {"taken", "expired"},
    "taken": {"started", "refused", "expired"},
    "started": {"exited", "expired"},
}


class TransitionError(ValueError):
    """Raised when a record state transition is not permitted."""


class CapError(ValueError):
    """Raised when active or hourly record limits are reached."""


class NoteCapError(ValueError):
    """Raised when a record already has six notes."""


def _stamp(value):
    if isinstance(value, datetime):
        return value.astimezone(timezone.utc).isoformat()
    return str(value)


def _time(value):
    if isinstance(value, datetime):
        return value.astimezone(timezone.utc)
    return datetime.fromisoformat(str(value).replace("Z", "+00:00")).astimezone(timezone.utc)


def _ensure_dirs():
    for directory in (ROOT, RECORDS, EVENTS):
        directory.mkdir(mode=0o700, parents=True, exist_ok=True)
        os.chmod(directory, 0o700)


def _valid_id(record_id):
    if not isinstance(record_id, str) or not S_ID_RE.fullmatch(record_id):
        raise ValueError("invalid dispatch record id")
    return record_id


def _record_path(record_id):
    return RECORDS / f"{_valid_id(record_id)}.json"


def _read_path(path):
    try:
        return json.loads(path.read_text(encoding="utf-8"))
    except FileNotFoundError:
        return None


def _write(record):
    _ensure_dirs()
    path = _record_path(record["id"])
    temp = RECORDS / f".{record['id']}.{secrets.token_hex(4)}.tmp"
    fd = os.open(temp, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600)
    try:
        with os.fdopen(fd, "w", encoding="utf-8") as handle:
            json.dump(record, handle, separators=(",", ":"), ensure_ascii=False)
            handle.flush()
            os.fsync(handle.fileno())
        os.replace(temp, path)
        os.chmod(path, 0o600)
    finally:
        try:
            temp.unlink()
        except FileNotFoundError:
            pass


def _records():
    _ensure_dirs()
    result = []
    for path in RECORDS.glob("s*.json"):
        if S_ID_RE.fullmatch(path.stem):
            value = _read_path(path)
            if value is not None:
                result.append(value)
    return result


def create(fields, now, max_active=5, max_cards_per_hour=10):
    with RECORD_LOCK:
        kind = fields.get("kind")
        if kind not in {"dispatch", "review"}:
            raise ValueError("invalid dispatch record kind")
        if fields.get("agent") not in {"codex", "agy"}:
            raise ValueError("invalid dispatch record agent")
        role = fields.get("role")
        if role not in {"build", "review"}:
            raise ValueError("invalid dispatch record role")
        current = _time(now)
        rows = _records()
        if sum(row.get("state") in ACTIVE for row in rows) >= max_active:
            raise CapError("active")
        if sum(_time(row["created_at"]) >= current - timedelta(hours=1) for row in rows) >= max_cards_per_hour:
            raise CapError("hourly")
        record_id = ""
        while not record_id or _record_path(record_id).exists():
            record_id = f"s1-{secrets.token_hex(4)}"
        record = {key: fields.get(key, "") for key in (
            "requester", "channel", "thread_ts", "event_id", "kind", "agent", "model",
            "path", "rel", "commit_sha", "spec_blob_sha", "slug", "parent", "role")}
        if kind == "dispatch":
            record["parent"] = ""
        record.update({"id": record_id, "nonce": secrets.token_hex(8), "state": "pending",
                       "notes": 0, "created_at": _stamp(now), "updated_at": _stamp(now), "lease_until": ""})
        _write(record)
        return record.copy()


def get(record_id):
    with RECORD_LOCK:
        return _read_path(_record_path(record_id))


def _move(record, to_state, now):
    if to_state not in TRANSITIONS.get(record["state"], set()):
        raise TransitionError(f"{record['state']} -> {to_state}")
    record["state"] = to_state
    record["updated_at"] = _stamp(now)
    if to_state == "taken":
        record["lease_until"] = _stamp(_time(now) + timedelta(minutes=10))
    _write(record)
    return record.copy()


def transition(record_id, to_state, now):
    with RECORD_LOCK:
        record = _read_path(_record_path(record_id))
        if record is None:
            raise KeyError(record_id)
        return _move(record, to_state, now)


def claim(now):
    with RECORD_LOCK:
        rows = sorted((r for r in _records() if r["state"] == "approved"), key=lambda r: r["created_at"])
        if not rows:
            return None
        return _move(rows[0], "taken", now)


def add_note(record_id, state, now):
    with RECORD_LOCK:
        record = _read_path(_record_path(record_id))
        if record is None:
            raise KeyError(record_id)
        if record.get("notes", 0) >= 6:
            raise NoteCapError(record_id)
        if state not in TRANSITIONS.get(record["state"], set()):
            raise TransitionError(f"{record['state']} -> {state}")
        record["notes"] += 1
        return _move(record, state, now)


def expire(now):
    with RECORD_LOCK:
        current = _time(now)
        changed = []
        for record in _records():
            state = record["state"]
            age = current - _time(record["updated_at"])
            due = ((state == "pending" and current - _time(record["created_at"]) >= timedelta(hours=1)) or
                   (state == "approved" and age >= timedelta(hours=24)) or
                   (state == "taken" and record.get("lease_until") and current >= _time(record["lease_until"])) or
                   (state == "started" and age >= timedelta(hours=24)))
            if due:
                changed.append((_move(record, "expired", now), state))
            elif state in TERMINAL and age >= timedelta(days=7):
                _record_path(record["id"]).unlink(missing_ok=True)
        _ensure_dirs()
        for marker in EVENTS.iterdir():
            if current.timestamp() - marker.stat().st_mtime >= 86400:
                marker.unlink(missing_ok=True)
        return changed


def pending_exists():
    with RECORD_LOCK:
        return any(row["state"] == "pending" for row in _records())


def seen_event(event_id):
    digest = hashlib.sha256(str(event_id).encode()).hexdigest()
    with RECORD_LOCK:
        return (EVENTS / digest).exists()


def mark_event(event_id, now):
    digest = hashlib.sha256(str(event_id).encode()).hexdigest()
    with RECORD_LOCK:
        _ensure_dirs()
        fd = os.open(EVENTS / digest, os.O_WRONLY | os.O_CREAT, 0o600)
        os.close(fd)
        timestamp = _time(now).timestamp()
        os.utime(EVENTS / digest, (timestamp, timestamp))


def claim_view(record):
    return {key: record[key] for key in ("id", "path", "agent", "model", "rel", "commit_sha", "spec_blob_sha", "slug", "parent", "role")}


def sanitize_note(text):
    text = str(text).replace("\r\n", "\n").replace("\r", "\n")
    text = "".join(ch for ch in text if ch == "\n" or (ord(ch) >= 32 and ord(ch) != 127 and ch != "`"))
    escaped = []
    for ch in text:
        escaped.append({"&": "&amp;", "<": "&lt;", ">": "&gt;"}.get(ch, ch))
    result = []
    size = 0
    for token in escaped:
        encoded = token.encode("utf-8")
        if size + len(encoded) > 2500:
            break
        result.append(token)
        size += len(encoded)
    return "".join(result)
