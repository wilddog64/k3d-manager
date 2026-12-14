"""Group validated paper-cut records and create bounded draft evidence."""

from __future__ import annotations

import hashlib
import json
import os
import tempfile
from datetime import datetime, timezone

import papercut

WINDOW_DAYS = 14
MIN_COUNT = 3
MIN_SESSIONS = 2


def _date(ts):
    return datetime.strptime(ts, "%Y-%m-%dT%H:%M:%SZ").replace(tzinfo=timezone.utc)


def group_key(rec):
    return (rec["tool"], rec["sub"], rec["cat"], rec["exit"], rec["sig"])


def group(records, now, *, window_days=WINDOW_DAYS):
    buckets = {}
    for rec in records:
        if rec["source"] == "report":
            continue
        age = (now.astimezone(timezone.utc) - _date(rec["ts"])).total_seconds()
        if age < 0 or age > window_days * 86400:
            continue
        buckets.setdefault(group_key(rec), {})[(rec["session"], rec["call"], rec["ts"])] = rec
    result = []
    for key, unique in buckets.items():
        recs = list(unique.values())
        tool, sub, cat, exit_code, sig = key
        digest = hashlib.sha256("|".join([tool, sub, cat, str(exit_code), sig]).encode()).hexdigest()[:12]
        ordered = sorted(recs, key=lambda r: (r["ts"], r["session"], r["call"]))
        pointers = []
        for rec in ordered:
            pair = (rec["session"], rec["call"])
            if any(pair) and pair not in pointers:
                pointers.append(pair)
                if len(pointers) == 3:
                    break
        result.append({"id": digest, "tool": tool, "sub": sub, "cat": cat, "exit": exit_code, "sig": sig,
                       "count": len(recs), "sessions": len({r["session"] for r in recs if r["session"]}),
                       "first": ordered[0]["ts"], "last": ordered[-1]["ts"],
                       "sources": sorted({r["source"] for r in recs}), "pointers": pointers})
    return sorted(result, key=lambda g: (-g["count"], g["id"]))


def qualifies(g, min_count=MIN_COUNT, min_sessions=MIN_SESSIONS):
    return g["count"] >= min_count and g["sessions"] >= min_sessions


def reports(records, now, *, window_days=WINDOW_DAYS):
    kept = [r for r in records if r["source"] == "report" and 0 <= (now.astimezone(timezone.utc) - _date(r["ts"])).total_seconds() <= window_days * 86400]
    rows = []
    for rec in sorted(kept, key=lambda r: r["ts"], reverse=True)[:10]:
        rows.append({"run": rec["run"], "call": rec["call"], 
                     "n": rec["n"], "ts": rec["ts"]})
    return {"reports": len(kept), "runs": len({r["run"] for r in kept}), "rows": rows}


def _parse(line):
    try:
        return papercut.validate(json.loads(line))
    except (ValueError, TypeError, UnicodeDecodeError):
        return None


def prune(directory, now, *, keep_days=90, wait=5.0):
    if not os.path.isdir(directory):
        return 0, 0
    removed = unreadable = 0
    with papercut.store_lock(directory, wait=wait):
        for name in (papercut.DATA_NAME + ".1", papercut.DATA_NAME):
            path = os.path.join(str(directory), name)
            try:
                fd = os.open(path, os.O_RDONLY | getattr(os, "O_NOFOLLOW", 0) | getattr(os, "O_NONBLOCK", 0))
            except FileNotFoundError:
                continue
            try:
                if not papercut._regular_owned(fd):
                    raise OSError("unsafe data")
                chunks = []
                while True:
                    chunk = os.read(fd, 65536)
                    if not chunk:
                        break
                    chunks.append(chunk)
                data = b"".join(chunks)
            finally:
                os.close(fd)
            out = []
            dropped = 0
            for line in data.splitlines(keepends=True):
                try:
                    rec = _parse(line.decode("utf-8"))
                except UnicodeDecodeError:
                    rec = None
                if rec is None:
                    unreadable += 1
                    out.append(line)
                    continue
                age = (now.astimezone(timezone.utc) - _date(rec["ts"])).total_seconds()
                if age > keep_days * 86400:
                    dropped += 1
                else:
                    out.append(line)
            if not dropped:
                continue
            removed += dropped
            fd, temp = tempfile.mkstemp(dir=directory)
            try:
                os.fchmod(fd, 0o600)
                with os.fdopen(fd, "wb") as handle:
                    handle.write(b"".join(out))
                os.replace(temp, path)
            except BaseException:
                try:
                    os.unlink(temp)
                except OSError:
                    pass
                raise
    return removed, unreadable


def _evidence(g):
    lines = ["tool: " + g["tool"], "subcommand: " + (g["sub"] or "none"), "category: " + g["cat"],
             "exit: " + (str(g["exit"]) if g["exit"] is not None else "none"), "signature: " + (g["sig"] or "none"),
             "count: " + str(g["count"]), "sessions: " + str(g["sessions"]),
             "first: " + g["first"][:10], "last: " + g["last"][:10], "sources: " + ", ".join(g["sources"])]
    lines.extend("pointer: session {} call {}".format(session or "-", call or "-") for session, call in g["pointers"][:3])
    return lines


def draft_group(g, *, intake_dir, repo_root, now, create_draft):
    evidence = _evidence(g)
    title = "papercut-%s-%s-%s-%s" % (g["id"][:6], g["tool"], g["sub"] or "none", g["cat"])
    return create_draft(intake_dir, repo_root, key="papercut:" + g["id"], source="papercut", title=title, body=evidence, priority=None, now=now)
