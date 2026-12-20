"""Collect privacy-limited token and rate-limit facts for the t-rex source."""
import datetime
import json
import math
import os
import re
import stat
import time
from pathlib import Path

MODEL = re.compile(r"[A-Za-z0-9._\[\]-]{1,60}\Z")
MAX_LINE = 20 * 1024 * 1024
MAX_BYTES = 1024 * 1024 * 1024


def _model(value):
    return value if isinstance(value, str) and MODEL.fullmatch(value) else "other"


def _int(value):
    return type(value) is int and value >= 0


def _safe_open(path):
    fd = os.open(path, os.O_RDONLY | getattr(os, "O_NOFOLLOW", 0) | getattr(os, "O_NONBLOCK", 0))
    if not stat.S_ISREG(os.fstat(fd).st_mode):
        os.close(fd)
        raise OSError("not regular")
    return fd


def local_midnight(now):
    local = time.localtime(now)
    return int(time.mktime((local.tm_year, local.tm_mon, local.tm_mday, 0, 0, 0, 0, 0, -1)))


def read_limits(path, now, uid=None):
    base = {"kind": "limits", "read_ts": None}
    empty = {"state": "no_data", "used": None, "resets_ts": None}
    fd = None
    try:
        fd = _safe_open(path)
        info = os.fstat(fd)
        if uid is None:
            uid = os.getuid()
        if info.st_uid != uid or info.st_size > 256 * 1024 or info.st_mtime > now + 60:
            raise OSError("refused")
        base["read_ts"] = int(info.st_mtime)
        stream = os.fdopen(fd, "r", encoding="utf-8")
        fd = None
        with stream:
            data = json.load(stream)
    except Exception:
        return {**base, "five_hour": dict(empty), "seven_day": dict(empty)}
    finally:
        if fd is not None:
            os.close(fd)
    for key in ("five_hour", "seven_day"):
        value = data.get(key) if isinstance(data, dict) else None
        if not isinstance(value, dict):
            base[key] = dict(empty)
            continue
        used = value.get("utilization")
        reset = value.get("resets_at")
        try:
            if type(used) not in (int, float) or not math.isfinite(used) or not 0 <= used <= 1000:
                raise ValueError
            parsed = datetime.datetime.fromisoformat(reset)
            if parsed.tzinfo is None or parsed.utcoffset() is None:
                raise ValueError
            resets_ts = int(parsed.timestamp())
        except (TypeError, ValueError, OverflowError):
            base[key] = dict(empty)
            continue
        if resets_ts <= now:
            row = {"state": "reset", "used": None, "resets_ts": resets_ts}
        elif now - base["read_ts"] > 600:
            row = {"state": "old", "used": round(used), "resets_ts": resets_ts}
        else:
            row = {"state": "ok", "used": round(used), "resets_ts": resets_ts}
        base[key] = row
    return base


def collect_coordinator(sessions, now, size_limit=MAX_BYTES, time_limit=4):
    since = local_midnight(now)
    try:
        files = []
        for project in Path(sessions).iterdir():
            if project.is_symlink() or not project.is_dir():
                continue
            for path in project.iterdir():
                if path.name.endswith(".jsonl"):
                    info = path.stat(follow_symlinks=False)
                    if stat.S_ISREG(info.st_mode) and info.st_mtime >= since:
                        files.append(path)
        files.sort(key=str)
        answers = {}
        total = 0
        started = time.monotonic()
        for path in files:
            fd = _safe_open(path)
            with os.fdopen(fd, "rb") as stream:
                while True:
                    line = stream.readline(MAX_LINE + 1)
                    if not line:
                        break
                    total += len(line)
                    if total > size_limit or time.monotonic() - started > time_limit:
                        raise OSError("limit")
                    if len(line) > MAX_LINE:
                        while line and not line.endswith(b"\n"):
                            line = stream.readline(MAX_LINE + 1)
                            total += len(line)
                            if total > size_limit or time.monotonic() - started > time_limit:
                                raise OSError("limit")
                        continue
                    if not line.endswith(b"\n"):
                        continue
                    try:
                        row = json.loads(line)
                        message = row.get("message", {})
                        usage = message.get("usage", {})
                        stamp = datetime.datetime.fromisoformat(row["timestamp"].replace("Z", "+00:00")).timestamp()
                        mid = message.get("id")
                        if row.get("type") != "assistant" or stamp < since or not isinstance(mid, str) or not mid:
                            continue
                        inp, out = usage.get("input_tokens"), usage.get("output_tokens")
                        cache = usage.get("cache_creation_input_tokens", 0)
                        if not all(_int(v) for v in (inp, out, cache)):
                            continue
                        entry = answers.get(mid)
                        model = _model(message.get("model"))
                        if entry is None:
                            answers[mid] = [inp, cache, out, model]
                        else:
                            entry[0] = max(entry[0], inp)
                            entry[1] = max(entry[1], cache)
                            entry[2] = max(entry[2], out)
                    except (ValueError, TypeError, KeyError, AttributeError, OverflowError):
                        continue
        totals = {}
        for inp, cache, out, model in answers.values():
            pair = totals.setdefault(model, [0, 0])
            pair[0] += inp + cache
            pair[1] += out
        ranked = sorted(totals.items(), key=lambda item: (-sum(item[1]), item[0]))[:5]
        return [{"kind": "coordinator", "state": "ok", "model": model, "new_input": inp, "output": out, "since_ts": since}
                for model, (inp, out) in ranked or [(None, (0, 0))]]
    except Exception:
        return [{"kind": "coordinator", "state": "no_data", "model": None,
                 "new_input": None, "output": None, "since_ts": since}]


def collect_workers(ledger, now):
    try:
        lines = Path(ledger).read_text(encoding="utf-8").splitlines()
    except Exception:
        return [{"kind": "worker", "version": None, "slug": None, "state": "no_data",
                 "model": None, "new_input": None, "output": None}]
    events = []
    for line in lines:
        try:
            row = json.loads(line)
            if isinstance(row, dict) and row.get("event") in ("start", "resume", "codex_exit", "agent_exit", "codex_usage", "agent_usage"):
                events.append(row)
        except (ValueError, TypeError):
            pass
    pairs = {}
    for index, row in enumerate(events):
        version, slug = row.get("version"), row.get("slug")
        if not isinstance(version, str) or not isinstance(slug, str):
            continue
        pair = (version, slug)
        if row["event"] == "start":
            pairs[pair] = []
        pairs.setdefault(pair, []).append((index, row))
    result = []
    for (version, slug), history in pairs.items():
        starts = [(i, row) for i, row in history if row["event"] in ("start", "resume")]
        if not starts:
            continue
        newest_start_i, newest_start = starts[-1]
        stamp = newest_start.get("ts", newest_start.get("time", 0))
        if type(stamp) not in (int, float) or now - stamp > 14 * 86400:
            continue
        relevant = [(i, row) for i, row in history if i >= newest_start_i]
        lifecycle = [(i, row) for i, row in relevant if row["event"] in
                     ("start", "resume", "codex_exit", "agent_exit")]
        last = lifecycle[-1][1]
        # A subsequent start/resume owns state; usage is joined by session/run.
        usage_events = [(i, row) for i, row in history if row["event"] in ("codex_usage", "agent_usage")]
        model = None
        for _, row in reversed(starts):
            candidate = row.get("model")
            if candidate in (None, "", "unknown"):
                identity = row.get("worker_identity")
                candidate = identity.get("model") if isinstance(identity, dict) else None
            if isinstance(candidate, str) and candidate not in ("", "unknown"):
                model = _model(candidate)
                break
        rows = []
        newest_codex_model = None
        for _, row in usage_events:
            if row["event"] == "codex_usage":
                value = row.get("model")
                newest_codex_model = _model(value) if isinstance(value, str) and value not in ("", "unknown") else None
                inp, cached, out, session = row.get("input"), row.get("cached_input"), row.get("output"), row.get("session")
                if _int(inp) and _int(cached) and cached <= inp and _int(out) and isinstance(session, str) and session:
                    rows.append(("codex", session, inp - cached, out, row))
            else:
                usage = row.get("usage")
                if isinstance(usage, dict) and _int(usage.get("input_tokens")) and _int(usage.get("output_tokens")) and _int(row.get("run")) and row["run"] >= 1:
                    rows.append(("agy", row["run"], usage["input_tokens"], usage["output_tokens"], row))
        latest_event = last.get("event")
        if latest_event in ("start", "resume"):
            state = "running"
        elif latest_event in ("codex_exit", "agent_exit"):
            run = last.get("run")
            has_usage = any((kind == "agy" and key == run) or (kind == "codex" and event_i > newest_start_i)
                            for event_i, row in usage_events
                            for kind, key, _, _, usage_row in rows if usage_row is row)
            state = "ok" if has_usage else "no_data"
        else:
            state = "running"
        if state == "no_data":
            new_input = output = None
        else:
            codex = {}
            agy = {}
            for kind, key, inp, out, row in rows:
                if kind == "codex":
                    old = codex.get(key, (0, 0))
                    codex[key] = (max(old[0], inp), max(old[1], out))
                else:
                    agy[key] = (inp, out)
            new_input = sum(a for a, _ in codex.values()) + sum(a for a, _ in agy.values())
            output = sum(b for _, b in codex.values()) + sum(b for _, b in agy.values())
            if model is None:
                model = newest_codex_model
            if state == "running" and not rows:
                new_input = output = None
        result.append({"kind": "worker", "version": version, "slug": slug, "state": state,
                       "model": model, "new_input": new_input, "output": output})
    return result


def collect(now, ledger, sessions, limits):
    limit_row = read_limits(limits, now)
    coordinators = collect_coordinator(sessions, now)
    workers = collect_workers(ledger, now)
    return [limit_row, *coordinators, *workers]
