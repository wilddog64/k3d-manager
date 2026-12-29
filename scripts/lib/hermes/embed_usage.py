"""Best-effort, local counters for Gemini embedding requests."""

import os
import sqlite3
import sys
import time
from datetime import datetime
from pathlib import Path
from zoneinfo import ZoneInfo

KINDS = (
    "sent", "ok", "minute_limit", "day_limit", "other_limit", "error", "no_answer", "cache_hit",
)
_DISABLED = {}
_REPORTED = set()


def _path():
    configured = os.environ.get("K3DM_EMBED_USAGE")
    if configured:
        return Path(configured).expanduser()
    return Path.home() / ".cache" / "k3dm" / "embedding-usage.sqlite"


def _day(now=None):
    stamp = time.time() if now is None else now
    return datetime.fromtimestamp(stamp, ZoneInfo("America/Los_Angeles")).date().isoformat()


def reset():
    """Clear process-local fault suppression (used by tests)."""
    _DISABLED.clear()
    _REPORTED.clear()


def _fault(path, exc):
    key = str(path)
    _DISABLED[key] = time.monotonic() + 300
    if key not in _REPORTED:
        try:
            print(f"embedding usage counter unavailable: {type(exc).__name__}", file=sys.stderr)
        except Exception:
            pass
        _REPORTED.add(key)


def record(kind, n=1, now=None):
    if kind not in KINDS or not isinstance(n, int) or n <= 0:
        return
    path = None
    try:
        path = _path()
        key = str(path)
        if _DISABLED.get(key, 0) > time.monotonic():
            return
        path.parent.mkdir(parents=True, exist_ok=True)
        with sqlite3.connect(path, timeout=0.5) as db:
            stamp = time.time() if now is None else now
            try:
                db.execute(
                    "INSERT INTO usage(day, kind, n, updated) VALUES (?, ?, ?, ?) "
                    "ON CONFLICT(day, kind) DO UPDATE SET n=n+excluded.n, updated=excluded.updated",
                    (_day(stamp), kind, n, stamp),
                )
            except sqlite3.OperationalError as exc:
                if "no such table" not in str(exc).lower():
                    raise
                db.execute(
                    "CREATE TABLE IF NOT EXISTS usage("
                    "day TEXT, kind TEXT, n INTEGER, updated REAL, PRIMARY KEY(day, kind))"
                )
                db.execute(
                    "INSERT INTO usage(day, kind, n, updated) VALUES (?, ?, ?, ?) "
                    "ON CONFLICT(day, kind) DO UPDATE SET n=n+excluded.n, updated=excluded.updated",
                    (_day(stamp), kind, n, stamp),
                )
    except Exception as exc:
        _fault(path or "default", exc)


def today(now=None):
    path = None
    try:
        path = _path()
        if _DISABLED.get(str(path), 0) > time.monotonic():
            return None
        if not path.is_file():
            return None
        uri = path.resolve().as_uri() + "?mode=ro"
        with sqlite3.connect(uri, uri=True, timeout=0.5) as db:
            rows = db.execute("SELECT kind, n FROM usage WHERE day = ?", (_day(now),)).fetchall()
            updated = db.execute("SELECT COALESCE(MAX(updated), 0) FROM usage").fetchone()[0]
        result = {kind: 0 for kind in KINDS}
        result.update({kind: count for kind, count in rows if kind in result})
        result["updated"] = updated or 0
        return result
    except Exception as exc:
        _fault(path or "default", exc)
        return None


def classify(code, quota):
    if code != 429:
        return "error"
    name = (quota or "").lower()
    if "perday" in name:
        return "day_limit"
    if "perminute" in name:
        return "minute_limit"
    return "other_limit"
