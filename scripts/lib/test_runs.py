"""Local storage for the latest offline test-all result."""

import json
import os
import stat
import tempfile
from datetime import datetime, timedelta, timezone
from pathlib import Path

from webhook.redact import scrub_credentials, tildify_home


TEST_RUNS_DIR = Path(os.environ.get(
    "K3DM_TEST_RUNS_DIR", Path.home() / ".local/share/k3d-manager/test-runs"
))
MAX_RECORD_BYTES = 256 * 1024
MAX_RESPONSE_BYTES = 16 * 1024


def redact_reason(text):
    return tildify_home(scrub_credentials(str(text or "")))[:200]


def build_record(parsed, exit_code, expected_stages=None, run_duration=None, now=None):
    expected = list(expected_stages or [])
    completed = sorted(parsed.get("completed_stages", set()))
    missing = [stage for stage in expected if stage not in completed]
    failures = []
    isolated = {}
    for failure in parsed.get("failures", []):
        suite = failure["suite"]
        isolated[suite] = isolated.get(suite, 0) + 1
        failures.append({"suite": suite, "case": failure["case"], "name": failure["name"],
                         "reason": redact_reason(failure.get("reason", ""))})
    for suite, counts in parsed.get("suites", {}).items():
        unavailable = counts["not_ok"] - isolated.get(suite, 0)
        if unavailable > 0:
            failures.append({"suite": suite, "diagnostic_unavailable": True, "failed": unavailable})
    failed = parsed["failed"]
    classification = ("failed" if failed else "incomplete" if missing else
                      "passed" if exit_code == 0 else "failed_untriaged")
    finished = datetime.fromtimestamp(now, timezone.utc) if now is not None else datetime.now(timezone.utc)
    duration = run_duration
    started = (finished - timedelta(seconds=duration)).isoformat().replace("+00:00", "Z") if duration is not None else None
    return {
        "schema_version": 1, "target": "test-all", "finished_at": finished.isoformat().replace("+00:00", "Z"),
        "started_at": started, "run_duration_seconds": duration, "exit_code": exit_code,
        "classification": classification, "run_complete": not missing, "expected_stages": expected,
        "completed_stages": completed, "missing_stages": missing, "cases_total": parsed["total"],
        "cases_failed": failed, "suites": parsed["suites"], "failures": failures[:20],
        "failures_total": len(failures), "truncated": len(failures) > 20, "source": "local-test-metrics",
    }


def write_latest(record):
    TEST_RUNS_DIR.mkdir(mode=0o700, parents=True, exist_ok=True)
    os.chmod(TEST_RUNS_DIR, 0o700)
    latest = TEST_RUNS_DIR / "latest.json"
    previous = TEST_RUNS_DIR / "previous.json"
    if latest.exists():
        os.replace(latest, previous)
    fd, temp_name = tempfile.mkstemp(prefix=".latest.", dir=TEST_RUNS_DIR)
    try:
        os.fchmod(fd, 0o600)
        with os.fdopen(fd, "w", encoding="utf-8") as stream:
            json.dump(record, stream, separators=(",", ":"))
            stream.flush()
            os.fsync(stream.fileno())
        os.replace(temp_name, latest)
    finally:
        try:
            os.unlink(temp_name)
        except FileNotFoundError:
            pass


def load_latest(now=None):
    path = TEST_RUNS_DIR / "latest.json"
    try:
        info = path.lstat()
        if (not stat.S_ISREG(info.st_mode) or info.st_uid != os.getuid() or info.st_mode & 0o077
                or info.st_size > MAX_RECORD_BYTES):
            return None
        fd = os.open(path, os.O_RDONLY | getattr(os, "O_NOFOLLOW", 0))
        with os.fdopen(fd, "r", encoding="utf-8") as stream:
            opened = os.fstat(stream.fileno())
            if (not stat.S_ISREG(opened.st_mode) or opened.st_uid != os.getuid()
                    or opened.st_mode & 0o077 or opened.st_size > MAX_RECORD_BYTES):
                return None
            record = json.load(stream)
        if not isinstance(record, dict) or record.get("schema_version") != 1:
            return None
        finished = datetime.fromisoformat(record["finished_at"].replace("Z", "+00:00"))
        return record, max(0, int(((datetime.now(timezone.utc) if now is None else
                                    datetime.fromtimestamp(now, timezone.utc)) - finished).total_seconds()))
    except (OSError, ValueError, KeyError, TypeError, json.JSONDecodeError):
        return None


def response_payload(loaded):
    if loaded is None:
        return {"record_status": "no_record"}
    record, age = loaded
    record = dict(record)
    record["failures"] = [dict(item, **({"reason": redact_reason(item["reason"])} if "reason" in item else {}))
                          for item in record.get("failures", [])]
    payload = {"record_status": "ok", "record": record, "age_seconds": age}
    while len(json.dumps(payload, separators=(",", ":")).encode()) > MAX_RESPONSE_BYTES and record["failures"]:
        record["failures"].pop()
        record["truncated"] = True
    return payload
