"""Locally store open questions asked in chat."""
import fcntl
import json
import os
import re
import secrets
import tempfile
import time
import unicodedata
from pathlib import Path

from webhook.redact import scrub_credentials

BAD_STORE = "invalid questions store"
ID_RE = re.compile(r"^[0-9a-f]{12}$")
PROJECT_RE = re.compile(r"^[A-Za-z0-9][A-Za-z0-9._-]{0,59}$")
KEYS = {"id", "project", "title", "suggest", "why", "since_ts"}


def _path():
    base = os.environ.get("XDG_STATE_HOME") or str(Path.home() / ".local/state")
    return Path(base) / "k3d-manager/waiting/questions.json"


def clean(text, cap):
    value = scrub_credentials(str(text))
    chars = []
    for char in value:
        category = unicodedata.category(char)
        if category in ("Cf", "Cs", "Co"):
            continue
        if category in ("Cc", "Zl", "Zp"):
            chars.append(" ")
        else:
            chars.append(char)
    value = re.sub(r"\s+", " ", "".join(chars)).strip()
    value = scrub_credentials(value)
    value = re.sub(r"\*\*\*REDACTED\*\*\*[A-Za-z0-9_]+", "***REDACTED***", value)
    return value[:cap].strip()


def _load(path):
    if not path.exists():
        return []
    try:
        data = json.loads(path.read_text(encoding="utf-8"))
        if type(data) is not dict or set(data) != {"v", "questions"} or type(data["v"]) is not int or data["v"] != 1 or type(data["questions"]) is not list:
            raise ValueError
        seen = set()
        for row in data["questions"]:
            if type(row) is not dict or set(row) != KEYS or not isinstance(row["id"], str) or not ID_RE.fullmatch(row["id"]) or row["id"] in seen:
                raise ValueError
            seen.add(row["id"])
            if not isinstance(row["project"], str) or not isinstance(row["title"], str) or type(row["since_ts"]) is not int:
                raise ValueError
            if row["suggest"] is not None and not isinstance(row["suggest"], str):
                raise ValueError
            if row["why"] is not None and not isinstance(row["why"], str):
                raise ValueError
        return data["questions"]
    except (OSError, UnicodeError, ValueError, TypeError, KeyError):
        raise ValueError(BAD_STORE) from None


def load():
    return _load(_path())


def _write(path, questions):
    path.parent.mkdir(mode=0o700, parents=True, exist_ok=True)
    os.chmod(path.parent, 0o700)
    descriptor, temporary = tempfile.mkstemp(prefix=".questions-", dir=path.parent)
    try:
        os.fchmod(descriptor, 0o600)
        with os.fdopen(descriptor, "w", encoding="utf-8") as stream:
            json.dump({"v": 1, "questions": questions}, stream, ensure_ascii=True)
            stream.write("\n")
            stream.flush()
            os.fsync(stream.fileno())
        os.replace(temporary, path)
    finally:
        if os.path.exists(temporary):
            os.unlink(temporary)


def add(project, title, suggest=None, why=None, now=None):
    title = clean(title, 200)
    suggest = clean(suggest, 300) if suggest is not None else ""
    why = clean(why, 300) if why is not None else ""
    if not isinstance(project, str) or not PROJECT_RE.fullmatch(project) or not title:
        raise ValueError("invalid question")
    path = _path()
    path.parent.mkdir(mode=0o700, parents=True, exist_ok=True)
    os.chmod(path.parent, 0o700)
    lock_path = path.with_name("questions.lock")
    descriptor = os.open(lock_path, os.O_CREAT | os.O_RDWR, 0o600)
    os.fchmod(descriptor, 0o600)
    with os.fdopen(descriptor, "r+") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        questions = _load(path)
        for row in questions:
            if row["project"] == project and row["title"] == title:
                row.update(suggest=suggest or None, why=why or None)
                _write(path, questions)
                return row["id"]
        if len(questions) >= 50:
            raise ValueError("too many open questions")
        identifier = secrets.token_hex(6)
        while any(row["id"] == identifier for row in questions):
            identifier = secrets.token_hex(6)
        questions.append({"id": identifier, "project": project, "title": title,
                          "suggest": suggest or None, "why": why or None,
                          "since_ts": int(time.time()) if now is None else int(now)})
        _write(path, questions)
        return identifier


def close(question_id):
    path = _path()
    if not path.exists():
        return False
    path.parent.mkdir(mode=0o700, parents=True, exist_ok=True)
    descriptor = os.open(path.with_name("questions.lock"), os.O_CREAT | os.O_RDWR, 0o600)
    os.fchmod(descriptor, 0o600)
    with os.fdopen(descriptor, "r+") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        questions = _load(path)
        kept = [row for row in questions if row["id"] != question_id]
        if len(kept) == len(questions):
            return False
        _write(path, kept)
        return True
