"""Private durable state for cloud promote requests."""
import json
import math
import os
import re
import tempfile
from pathlib import Path

ID_RE = re.compile(r"[0-9]{8}T[0-9]{6}Z-[a-z0-9][a-z0-9-]{0,63}")
APPROVAL_RE = re.compile(r"p[0-9]+-[0-9a-f]{8}")
SHA_RE = re.compile(r"[0-9a-f]{40}")
BRANCH_RE = re.compile(r"k3d-manager-v[0-9]+\.[0-9]+\.[0-9]+")
KEYS = {"request_id", "approval_id", "sha", "branch", "expires", "card", "notice_published"}

class PromoteStateError(Exception):
    """Private promote state is invalid or unavailable."""


def _validate(state):
    if not isinstance(state, dict) or set(state) != {"v", "last_accepted", "entries"}:
        raise ValueError("invalid state keys")
    if type(state["v"]) is not int or state["v"] != 1:
        raise ValueError("invalid state version")
    last = state["last_accepted"]
    if last is not None and (isinstance(last, bool) or not isinstance(last, (int, float)) or not math.isfinite(last)):
        raise ValueError("invalid limit timestamp")
    entries = state["entries"]
    if not isinstance(entries, list) or len(entries) > 20:
        raise ValueError("invalid entries")
    for entry in entries:
        if not isinstance(entry, dict) or set(entry) != KEYS:
            raise ValueError("invalid entry keys")
        if (not isinstance(entry["request_id"], str) or not ID_RE.fullmatch(entry["request_id"])
                or not isinstance(entry["approval_id"], str) or not APPROVAL_RE.fullmatch(entry["approval_id"])
                or not isinstance(entry["sha"], str) or not SHA_RE.fullmatch(entry["sha"])
                or not isinstance(entry["branch"], str) or not BRANCH_RE.fullmatch(entry["branch"])
                or type(entry["expires"]) is not int or entry["card"] not in ("unposted", "posted")
                or not isinstance(entry["notice_published"], bool)):
            raise ValueError("invalid entry")


def load(path):
    path = Path(path)
    if not path.exists():
        return {"v": 1, "last_accepted": None, "entries": []}
    try:
        state = json.loads(path.read_text(encoding="utf-8"))
        _validate(state)
        return state
    except (OSError, ValueError, TypeError, json.JSONDecodeError) as exc:
        raise PromoteStateError("invalid promote state") from exc


def save(path, state):
    path = Path(path)
    try:
        _validate(state)
        path.parent.mkdir(mode=0o700, parents=True, exist_ok=True)
        fd, temporary = tempfile.mkstemp(prefix=f".{path.name}.", dir=path.parent)
        try:
            os.fchmod(fd, 0o600)
            with os.fdopen(fd, "w", encoding="utf-8") as stream:
                json.dump(state, stream, allow_nan=False, sort_keys=True)
                stream.flush()
                os.fsync(stream.fileno())
            os.replace(temporary, path)
        except Exception:
            try:
                os.close(fd)
            except OSError:
                pass
            Path(temporary).unlink(missing_ok=True)
            raise
    except (OSError, ValueError, TypeError) as exc:
        raise PromoteStateError("could not save promote state") from exc


def check_limit(state, now, interval):
    last = state["last_accepted"]
    if last is None:
        return None
    allowed = last + interval
    return allowed if now < last or now - last < interval else None
