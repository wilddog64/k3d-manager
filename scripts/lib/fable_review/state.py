"""Fail-closed pause state for the Fable review service."""
from __future__ import annotations

import json
import os
import secrets
import stat
from datetime import datetime
from pathlib import Path


class State:
    def __init__(self, path):
        self.path = Path(path)

    def _read(self):
        try:
            fd = os.open(self.path, os.O_RDONLY | getattr(os, "O_NOFOLLOW", 0) | os.O_NONBLOCK)
        except FileNotFoundError:
            return None
        except OSError:
            return {"kind": "unreadable"}
        try:
            if not stat.S_ISREG(os.fstat(fd).st_mode):
                return {"kind": "unreadable"}
            data = b""
            while True:
                chunk = os.read(fd, 65536)
                if not chunk:
                    break
                data += chunk
            row = json.loads(data)
            if not isinstance(row, dict):
                return {"kind": "unreadable"}
            pauses = row.get("pauses")
            if not isinstance(pauses, dict) or set(pauses) - {"api-error", "key-found", "wall"}:
                return {"kind": "unreadable"}
            for kind, pause in pauses.items():
                if not isinstance(pause, dict):
                    return {"kind": "unreadable"}
                if kind == "api-error":
                    datetime.fromisoformat(pause["until"])
                if kind == "wall" and (not isinstance(pause.get("program"), str) or
                                         len(pause["program"]) != 64 or
                                         any(c not in "0123456789abcdef" for c in pause["program"])):
                    return {"kind": "unreadable"}
            return {"pauses": pauses}
        except Exception:
            return {"kind": "unreadable"}
        finally:
            os.close(fd)

    def _write(self, row):
        self.path.parent.mkdir(mode=0o700, parents=True, exist_ok=True)
        temp = self.path.with_name("." + self.path.name + "." + secrets.token_hex(8))
        fd = os.open(temp, os.O_WRONLY | os.O_CREAT | os.O_EXCL | getattr(os, "O_NOFOLLOW", 0), 0o600)
        try:
            try:
                data = json.dumps(row, separators=(",", ":"), allow_nan=False).encode() + b"\n"
                if os.write(fd, data) != len(data):
                    raise OSError("short state write")
                os.fsync(fd)
            finally:
                os.close(fd)
            os.replace(temp, self.path)
            os.chmod(self.path, 0o600)
        finally:
            try:
                os.unlink(temp)
            except FileNotFoundError:
                pass

    def pause(self, kind, reason, until):
        if kind == "api-error":
            if until is None:
                raise ValueError("api-error pause needs an expiry")
            row = {"kind": kind, "reason": str(reason), "until": until.isoformat()}
        elif kind == "key-found":
            row = {"kind": kind, "reason": str(reason)}
        elif kind == "wall":
            digest = reason
            if len(digest) != 64 or any(c not in "0123456789abcdef" for c in digest):
                raise ValueError("wall pause needs a program SHA-256")
            row = {"kind": kind, "program": digest}
        else:
            raise ValueError("unknown pause kind")
        current = self._read()
        if current is None:
            pauses = {}
        elif current.get("kind") == "unreadable":
            raise ValueError("state is unreadable")
        else:
            pauses = dict(current["pauses"])
        pauses[kind] = {key: value for key, value in row.items() if key != "kind"}
        self._write({"pauses": pauses})

    def blocked(self, now, program=None):
        row = self._read()
        if row is None:
            return None
        if row.get("kind") == "unreadable":
            return "state-unreadable"
        pauses = row["pauses"]
        if "api-error" in pauses:
            try:
                until = datetime.fromisoformat(pauses["api-error"]["until"])
                if now < until:
                    return "api-error"
            except Exception:
                return "state-unreadable"
            pauses.pop("api-error", None)
            self._write({"pauses": pauses})
        if "key-found" in pauses:
            return "key-found"
        wall = pauses.get("wall")
        if wall is not None and (program is None or wall["program"] == program):
            return "wall"
        if wall is not None:
            pauses.pop("wall", None)
            self._write({"pauses": pauses})
        return None

    def active(self, now):
        """The pauses that still count, without a change of the file."""
        row = self._read()
        if row is None:
            return []
        try:
            return [(kind, pause.get("reason", pause.get("program", ""))) for kind, pause in row["pauses"].items()
                    if kind != "api-error" or now < datetime.fromisoformat(pause["until"])]
        except (KeyError, TypeError, ValueError):
            return [("state-unreadable", "")]

    def resume(self):
        try:
            os.unlink(self.path)
        except FileNotFoundError:
            pass
