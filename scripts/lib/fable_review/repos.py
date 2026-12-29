from __future__ import annotations

import os
import re
import stat
from pathlib import Path

from .errors import Refused

_NAME = re.compile(r"[A-Za-z0-9][A-Za-z0-9._-]{0,63}\Z")


def _open_regular(path: Path) -> int:
    try:
        fd = os.open(path, os.O_RDONLY | os.O_NONBLOCK | getattr(os, "O_NOFOLLOW", 0))
        info = os.fstat(fd)
        if not stat.S_ISREG(info.st_mode) or info.st_uid != os.getuid() or info.st_mode & 0o077:
            os.close(fd)
            raise Refused("repository list is not a private regular file")
        return fd
    except Refused:
        raise
    except OSError:
        raise Refused("repository list cannot be opened") from None


def load_repos(path: Path) -> dict[str, Path]:
    path = Path(path)
    fd = _open_regular(path)
    try:
        with os.fdopen(fd, "r", encoding="utf-8") as stream:
            text = stream.read(256 * 1024 + 1)
        if len(text.encode("utf-8")) > 256 * 1024:
            raise Refused("repository list is too large")
    except (UnicodeError, OSError):
        raise Refused("repository list cannot be read") from None
    result: dict[str, Path] = {}
    for line in text.splitlines():
        stripped = line.strip()
        if not stripped or stripped.startswith("#"):
            continue
        fields = stripped.split()
        if len(fields) != 2 or not _NAME.fullmatch(fields[0]) or not os.path.isabs(fields[1]):
            raise Refused("invalid repository list line")
        if fields[0] in result:
            raise Refused("duplicate repository name")
        result[fields[0]] = Path(fields[1])
    return result
