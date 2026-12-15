"""Alert-to-bug-draft intake for the analyze job."""

from __future__ import annotations

import hashlib
import json
import os
import re
import tempfile
from collections import namedtuple
from datetime import datetime, timedelta, timezone
from pathlib import Path

import bugdraft

WINDOW_DAYS = 7
MAX_STARTS = 20
MAX_IDENTITIES = 500
REPEAT_MAX = 20
ALERT_BUDGET = 3000
DIAG_BUDGET = 3000
DIAGNOSIS_BUDGET = 1500
IntakeResult = namedtuple("IntakeResult", "note reason")
_TIME_RE = re.compile(
    r"^([0-9]{4})-([0-9]{2})-([0-9]{2})T([0-9]{2}):([0-9]{2}):([0-9]{2})(?:\.([0-9]{1,9}))?(Z|[+-][0-9]{2}:[0-9]{2})$"
)


def _num(env, key, default, minimum, maximum=None):
    value = env.get(key, "")
    if not isinstance(value, str) or not value.isascii() or not value.isdigit():
        return default
    number = int(value)
    return number if number >= minimum and (maximum is None or number <= maximum) else default


def settings(env):
    return (env.get("K3DM_INTAKE_DISABLED") == "1",
            _num(env, "K3DM_INTAKE_MIN_FIRING_MINUTES", 30, 1),
            _num(env, "K3DM_INTAKE_REPEAT_EPISODES", 3, 2, REPEAT_MAX))


def parse_time(value, now=None):
    if not isinstance(value, str):
        return None
    match = _TIME_RE.fullmatch(value)
    if not match:
        return None
    year, month, day, hour, minute, second = map(int, match.groups()[:6])
    fraction, offset = match.group(7), match.group(8)
    micros = int((fraction or "").ljust(6, "0")[:6])
    try:
        if offset != "Z" and (int(offset[1:3]) > 23 or int(offset[4:6]) > 59):
            return None
        tz = timezone.utc if offset == "Z" else timezone(
            timedelta(minutes=(1 if offset[0] == "+" else -1) *
                       (int(offset[1:3]) * 60 + int(offset[4:6])))
        )
        dt = datetime(year, month, day, hour, minute, second, micros, tzinfo=tz).astimezone(timezone.utc)
    except ValueError:
        return None
    if dt.year < 2000:
        return None
    if now is not None and dt > now + timedelta(minutes=5):
        return None
    return dt


def canon(dt):
    return dt.astimezone(timezone.utc).strftime("%Y-%m-%dT%H:%M:%S.%fZ")


def identity(alert):
    fingerprint = alert.get("fingerprint")
    if isinstance(fingerprint, str) and re.fullmatch(r"[0-9a-f]{1,64}", fingerprint):
        basis = fingerprint
    else:
        labels = alert.get("labels")
        if not isinstance(labels, dict) or not labels or any(not isinstance(k, str) or not isinstance(v, str) for k, v in labels.items()):
            return None
        basis = json.dumps(sorted(labels.items()))
    return hashlib.sha256(("alert-identity:" + basis).encode("utf-8")).hexdigest()


def excluded(alert):
    labels = alert.get("labels")
    if not isinstance(labels, dict):
        return "labels"
    if alert.get("status") != "firing":
        return "status"
    if labels.get("tier") == "upstream":
        return "upstream"
    if labels.get("remediation", "") not in ("", "none"):
        return "remediation"
    if labels.get("alertname") in ("Watchdog", "InfoInhibitor"):
        return "inhibited"
    if labels.get("severity") in ("none", "info"):
        return "severity"
    return None


def _atomic_write(path, text):
    fd, name = tempfile.mkstemp(dir=path.parent)
    try:
        os.fchmod(fd, 0o600)
        with os.fdopen(fd, "w", encoding="utf-8", newline="\n") as handle:
            handle.write(text)
            handle.flush()
            os.fsync(handle.fileno())
        os.replace(name, path)
    finally:
        if os.path.exists(name):
            os.unlink(name)


def record_start(intake_dir, repo_root, ident, started, now, *, lock_timeout=None):
    intake = Path(intake_dir)
    bugdraft.check_state(intake, repo_root)
    for name in ("episodes.json", "episodes.lock"):
        if (intake / name).is_symlink():
            raise ValueError("symlinked episode state")
    intake.mkdir(mode=0o700, parents=True, exist_ok=True)
    os.chmod(intake, 0o700)
    bugdraft.check_state(intake, repo_root)
    path = intake / "episodes.json"
    if path.is_symlink() or (intake / "episodes.lock").is_symlink():
        raise ValueError("symlinked episode state")
    with bugdraft.locked(Path(intake_dir, "episodes.lock"), timeout=lock_timeout):
        if path.exists():
            try:
                data = json.loads(path.read_text(encoding="utf-8"))
            except (OSError, json.JSONDecodeError) as exc:
                raise ValueError("invalid episode state") from exc
            if not isinstance(data, dict) or any(not isinstance(v, dict) for v in data.values()):
                raise ValueError("invalid episode state")
        else:
            data = {}
        cutoff = canon(now - timedelta(days=WINDOW_DAYS))
        entry = data.get(ident, {"touched": canon(now), "starts": []})
        if not isinstance(entry.get("starts"), list):
            raise ValueError("invalid episode state")
        starts = []
        for value in entry["starts"]:
            dt = parse_time(value)
            if dt is None:
                raise ValueError("invalid episode state")
            starts.append((dt, canon(dt)))
        starts = sorted(((parse_time(x), x) for _, x in starts if x >= cutoff),
                        key=lambda item: item[0])
        entry["starts"] = [x[1] for x in starts]
        if canon(started) >= cutoff:
            starts = sorted(((parse_time(x), x) for x in
                             set(entry["starts"]) | {canon(started)}),
                            key=lambda item: item[0])[-MAX_STARTS:]
        entry = {"touched": canon(now), "starts": [x[1] for x in starts]}
        data[ident] = entry
        if len(data) > MAX_IDENTITIES:
            for old in sorted(data, key=lambda k: data[k]["touched"])[:len(data) - MAX_IDENTITIES]:
                del data[old]
        _atomic_write(path, json.dumps(data, sort_keys=True, separators=(",", ":")) + "\n")
        return len(entry["starts"]) if ident in data else 0


def eligible(started, count, now, min_minutes, repeat_episodes):
    if now - started >= timedelta(minutes=min_minutes):
        return True, "firing-long"
    if count >= repeat_episodes:
        return True, "recurring"
    return False, "not-yet"


def _scrub(value, limit, extra_redact):
    return bugdraft.scrub(value, limit=limit, extra_redact=extra_redact)


def build_body(alert, diagnostics, diagnosis, *, reason, count, minutes, extra_redact):
    labels = alert.get("labels", {}) if isinstance(alert.get("labels"), dict) else {}
    annotations = alert.get("annotations", {}) if isinstance(alert.get("annotations"), dict) else {}
    def clean(value, limit):
        return _scrub(value, limit, extra_redact)
    head = ["[alert]", f"alertname: {clean(labels.get('alertname', ''), 200)}",
            f"status: {clean(alert.get('status', ''), 20)}",
            f"startsAt: {clean(alert.get('startsAt', ''), 40)}"]
    for key in sorted(labels)[:40]:
        head.append(f"{clean(key, 100)}={clean(labels[key], 200)}")
    for name in ("summary", "description"):
        if name in annotations:
            head.append(f"{name}: {clean(annotations[name], 1000)}")
    out = "\n".join(head)[:ALERT_BUDGET].split("\n")
    diag = clean(diagnostics, DIAG_BUDGET) or "none gathered"
    model = clean(diagnosis, DIAGNOSIS_BUDGET) or "none"
    return out + ["[episode]", f"reason: {clean(reason, 40)}",
                  f"distinct starts in 7 days: {int(count)}", f"minutes firing: {int(minutes)}",
                  "[diagnostics]", *diag.splitlines(), "[model diagnosis, unverified]", *model.splitlines()]


def intake_alert(alert, diagnostics, diagnosis, *, intake_dir, repo_root, now, env, extra_redact, create_draft=None, lock_timeout=None):
    disabled, min_minutes, repeat = settings(env)
    if disabled:
        return IntakeResult("", "disabled")
    if excluded(alert):
        return IntakeResult("", "excluded")
    ident = identity(alert)
    started = parse_time(alert.get("startsAt"), now)
    if ident is None or started is None:
        return IntakeResult("", "invalid")
    count = record_start(intake_dir, repo_root, ident, started, now, lock_timeout=lock_timeout)
    is_eligible, reason = eligible(started, count, now, min_minutes, repeat)
    if not is_eligible:
        return IntakeResult("", "not-yet")
    name = bugdraft.safe_token(alert.get("labels", {}).get("alertname", "unknown"), extra_redact=extra_redact)
    draft_creator = bugdraft.create_draft if create_draft is None else create_draft
    minutes = max(0, int((now - started).total_seconds() // 60))
    draft_id, draft_reason = draft_creator(
        intake_dir, repo_root, key="alert:" + ident, source="alert-intake",
        title=f"Alert {name}", body=build_body(alert, diagnostics, diagnosis,
        reason=reason, count=count, minutes=minutes, extra_redact=extra_redact),
        priority=None, now=now, extra_redact=extra_redact, lock_timeout=lock_timeout)
    if draft_id:
        return IntakeResult(f"📝 bug draft {draft_id} — bin/k3dm-bugdraft show {draft_id}", "created")
    return IntakeResult("", draft_reason)
