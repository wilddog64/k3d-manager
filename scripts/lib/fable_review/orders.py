from __future__ import annotations

import json
import math
import os
import re
import secrets
import stat
import time
from dataclasses import dataclass
from pathlib import Path

from .errors import Refused

_NUMBER = re.compile(r"\d{8}T\d{6}Z-[0-9a-f]{8}\Z")
_COMMIT = re.compile(r"[0-9a-f]{40}\Z")
_PLACED_AT = re.compile(r"\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}Z\Z")
_FIELDS = {"number", "repo", "commit", "base", "leave_out", "brief", "max_usd", "placed_at"}


@dataclass(frozen=True)
class Order:
    number: str
    repo: str
    commit: str
    base: str | None
    leave_out: tuple[str, ...]
    brief: str
    max_usd: float | None
    placed_at: str


def check_leave_out(path: str) -> str:
    if (not isinstance(path, str) or not path or "\x00" in path or path.endswith("/")
            or path.startswith("/") or any(part in ("", ".", "..") for part in path.split("/"))):
        raise Refused("invalid leave-out path")
    return path


def _validate_fields(repo: str, commit: str, base: str | None, leave_out: list[str], brief: str,
                     max_usd: float | None) -> None:
    if (not isinstance(repo, str) or not repo or not isinstance(commit, str)
            or not _COMMIT.fullmatch(commit)):
        raise Refused("invalid repository or commit")
    if base is not None and (not isinstance(base, str) or not _COMMIT.fullmatch(base)):
        raise Refused("invalid base commit")
    if not isinstance(leave_out, (list, tuple)) or len(leave_out) > 200:
        raise Refused("invalid leave-out list")
    for item in leave_out:
        check_leave_out(item)
    if not isinstance(brief, str) or not brief:
        raise Refused("invalid brief")
    try:
        if len(brief.encode("utf-8")) > 64 * 1024:
            raise Refused("invalid brief")
    except UnicodeError:
        raise Refused("invalid brief") from None
    if max_usd is not None:
        if isinstance(max_usd, bool) or not isinstance(max_usd, (int, float)):
            raise Refused("invalid spending limit")
        if isinstance(max_usd, int):
            if not 0 < max_usd <= 3:
                raise Refused("invalid spending limit")
        elif not math.isfinite(max_usd) or not 0 < max_usd <= 3:
            raise Refused("invalid spending limit")


def new_order(repo: str, commit: str, base: str | None = None, leave_out: list[str] | None = None,
              brief: str = "", max_usd: float | None = None) -> Order:
    leave_out = [] if leave_out is None else list(leave_out)
    _validate_fields(repo, commit, base, leave_out, brief, max_usd)
    stamp = time.strftime("%Y%m%dT%H%M%SZ", time.gmtime())
    return Order(f"{stamp}-{secrets.token_hex(4)}", repo, commit, base, tuple(leave_out), brief,
                 max_usd, time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()))


def write_order(order: Order, waiting_dir: Path, orders_dir: Path) -> Path:
    waiting_dir, orders_dir = Path(waiting_dir), Path(orders_dir)
    waiting_dir.mkdir(mode=0o700, parents=True, exist_ok=True)
    orders_dir.mkdir(mode=0o700, parents=True, exist_ok=True)
    temp = waiting_dir / (order.number + ".tmp")
    target = orders_dir / (order.number + ".json")
    value = {"number": order.number, "repo": order.repo, "commit": order.commit, "base": order.base,
             "leave_out": list(order.leave_out), "brief": order.brief, "max_usd": order.max_usd,
             "placed_at": order.placed_at}
    data = (json.dumps(value, ensure_ascii=False, separators=(",", ":")) + "\n").encode("utf-8")
    fd = os.open(temp, os.O_WRONLY | os.O_CREAT | os.O_EXCL | getattr(os, "O_NOFOLLOW", 0), 0o600)
    try:
        with os.fdopen(fd, "wb") as stream:
            stream.write(data)
            stream.flush()
            os.fsync(stream.fileno())
        os.replace(temp, target)
        dirfd = os.open(orders_dir, os.O_RDONLY)
        try:
            os.fsync(dirfd)
        finally:
            os.close(dirfd)
    except BaseException:
        try:
            temp.unlink()
        except OSError:
            pass
        raise
    return target


def read_order(path: Path, repos: dict[str, Path]) -> Order:
    path = Path(path)
    try:
        fd = os.open(path, os.O_RDONLY | os.O_NONBLOCK | getattr(os, "O_NOFOLLOW", 0))
        info = os.fstat(fd)
        if not stat.S_ISREG(info.st_mode) or info.st_uid != os.getuid() or info.st_size > 256 * 1024:
            os.close(fd)
            raise Refused("order is not a small regular file")
        with os.fdopen(fd, "rb") as stream:
            raw = stream.read(256 * 1024 + 1)
        if len(raw) > 256 * 1024:
            raise Refused("order is too large")
        data = json.loads(raw.decode("utf-8"))
    except Refused:
        raise
    except (OSError, UnicodeError, ValueError, TypeError, RecursionError, OverflowError):
        raise Refused("order cannot be read") from None
    if not isinstance(data, dict) or set(data) != _FIELDS:
        raise Refused("order fields are invalid")
    number, repo = data["number"], data["repo"]
    if not isinstance(number, str) or not _NUMBER.fullmatch(number) or path.name != number + ".json":
        raise Refused("order number is invalid")
    if not isinstance(repo, str) or repo not in repos:
        raise Refused("repository is not allowed")
    commit, base, leave_out = data["commit"], data["base"], data["leave_out"]
    brief, maximum, placed_at = data["brief"], data["max_usd"], data["placed_at"]
    if not isinstance(leave_out, list) or not all(isinstance(x, str) for x in leave_out):
        raise Refused("leave-out list is invalid")
    if not isinstance(placed_at, str) or not _PLACED_AT.fullmatch(placed_at):
        raise Refused("order time is invalid")
    _validate_fields(repo, commit, base, leave_out, brief, maximum)
    return Order(number, repo, commit, base, tuple(leave_out), brief, maximum, placed_at)
