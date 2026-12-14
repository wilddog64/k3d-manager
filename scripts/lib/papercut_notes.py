"""Phone notes for the paper-cut loop."""

import datetime
import json
import os
import re
import stat
import tempfile
import time
import unicodedata

import papercut
from webhook.redact import scrub_credentials

NOTE_CAP = 300
NOTE_KEEP_DAYS = 30
NOTE_MAX = 200
MAX_PASSES = 4
_ID = re.compile(r"[0-9a-f]{16}")
_TS = re.compile(r"\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}Z")
_ENTITY = re.compile(r"<(@|#|!|https?://)[^<>]{0,500}>")


def _clean_once(text):
    if not isinstance(text, str):
        return ""
    text = text[:2000]
    chars = []
    for char in text:
        category = unicodedata.category(char)
        if category in ("Cf", "Co", "Cs"):
            continue
        chars.append(" " if category in ("Cc", "Zl", "Zp") else char)
    text = "".join(chars)
    def entity(match):
        prefix = match.group(1)
        return "<user>" if prefix == "@" else "<channel>" if prefix == "#" else "<special>" if prefix == "!" else "<link>"
    text = _ENTITY.sub(entity, text)
    text = scrub_credentials(text)
    text = " ".join(text.split())
    return text[:NOTE_CAP]


def clean_note(text):
    cleaned = _clean_once(text)
    for _ in range(MAX_PASSES):
        again = _clean_once(cleaned)
        if again == cleaned:
            return cleaned
        cleaned = again
    return ""


def hub_dir(environ, *, create=False):
    env = dict(environ or {})
    home = env.get("HOME", os.path.expanduser("~"))
    target = env.get("K3DM_PAPERCUT_HUB_DIR") or os.path.join(home, ".local", "share", "k3d-manager", "papercuts-hub")
    if target == "~":
        target = home
    elif target.startswith("~/"):
        target = os.path.join(home, target[2:])
    return papercut.store_dir({"K3DM_PAPERCUT_DIR": target, "HOME": home}, create=create)


def validate_note(obj):
    if not isinstance(obj, dict) or set(obj) != {"v", "id", "ts", "text"}:
        return None
    if type(obj["v"]) is not int or obj["v"] != 1 or not isinstance(obj["id"], str) or not _ID.fullmatch(obj["id"]):
        return None
    ts = obj["ts"]
    try:
        if not isinstance(ts, str) or not _TS.fullmatch(ts):
            return None
        time.strptime(ts, "%Y-%m-%dT%H:%M:%SZ")
    except ValueError:
        return None
    text = obj["text"]
    if not isinstance(text, str) or len(text) > NOTE_CAP or any(unicodedata.category(c) in ("Cc", "Cs") for c in text):
        return None
    return {"v": 1, "id": obj["id"], "ts": ts, "text": text}


def _read_file(path):
    fd = None
    try:
        fd = os.open(path, os.O_RDONLY | getattr(os, "O_NOFOLLOW", 0) | getattr(os, "O_NONBLOCK", 0))
        info = os.fstat(fd)
        if not stat.S_ISREG(info.st_mode) or info.st_uid != os.getuid() or info.st_nlink != 1:
            return None
        raw = os.read(fd, 4 * 1024 * 1024)
        result = []
        for line in raw.decode("utf-8").splitlines():
            try:
                note = validate_note(json.loads(line))
            except (ValueError, UnicodeDecodeError):
                note = None
            if note:
                result.append(note)
        return result
    except FileNotFoundError:
        return []
    except (OSError, UnicodeDecodeError):
        return None
    finally:
        if fd is not None:
            os.close(fd)


def _stamp(now):
    return datetime.datetime.fromtimestamp(now, datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")


def _age(ts, now):
    then = datetime.datetime.strptime(ts, "%Y-%m-%dT%H:%M:%SZ").replace(tzinfo=datetime.timezone.utc).timestamp()
    return now - then


def store_notes(directory, notes, now, *, wait=0.5):
    try:
        with papercut.store_lock(directory, wait=wait):
            path = os.path.join(str(directory), "notes.jsonl")
            existing = _read_file(path)
            if existing is None:
                return 0
            current = [n for n in existing if _age(n["ts"], now) <= NOTE_KEEP_DAYS * 86400]
            seen = {n["id"] for n in current}
            added = 0
            for raw in notes:
                note = validate_note(raw)
                if not note or _age(note["ts"], now) > NOTE_KEEP_DAYS * 86400:
                    continue
                if note["id"] in seen:
                    continue
                current.append(note)
                seen.add(note["id"])
                added += 1
            current = sorted(current, key=lambda n: n["ts"])[-NOTE_MAX:]
            fd, tmp = tempfile.mkstemp(prefix=".notes-", dir=directory)
            try:
                os.fchmod(fd, 0o600)
                with os.fdopen(fd, "w", encoding="utf-8") as stream:
                    for note in current:
                        stream.write(json.dumps(note, separators=(",", ":"), ensure_ascii=True) + "\n")
                os.replace(tmp, path)
            finally:
                try:
                    os.unlink(tmp)
                except FileNotFoundError:
                    pass
            return added
    except (TimeoutError, OSError, ValueError):
        return 0


def add_note(text, directory, now, *, wait=0.5):
    cleaned = clean_note(text)
    if not cleaned:
        return False
    note = {"v": 1, "id": os.urandom(8).hex(), "ts": _stamp(now), "text": cleaned}
    return store_notes(directory, [note], now, wait=wait) == 1


def read_notes(directory, now):
    if not os.path.isdir(directory):
        return []
    rows = _read_file(os.path.join(str(directory), "notes.jsonl")) or []
    return sorted([n for n in rows if _age(n["ts"], now) <= NOTE_KEEP_DAYS * 86400], key=lambda n: n["ts"])[-NOTE_MAX:]


def handle_phone(text, *, uid, allowlisted, role, directory, now):
    if not (allowlisted and role == "admin" and uid):
        return 403, {"error": "forbidden"}
    if not isinstance(text, str):
        return 200, {"recorded": False}
    try:
        ok = add_note(text, directory, now, wait=0.5)
        return 200, {"recorded": bool(ok)}
    except Exception:
        return 200, {"recorded": False}
