"""Scheduled component inventory push for Hermes."""

import math
import os
import re
import signal
import subprocess
import time


def configured_interval(environ=None):
    environ = os.environ if environ is None else environ
    if environ.get("K3DM_HERMES_INVENTORY_ENABLED") == "0":
        return None, False
    raw = environ.get("K3DM_HERMES_INVENTORY_INTERVAL_MIN", "360")
    if re.fullmatch(r"[0-9]+", raw) is None:
        return None, True
    minutes = int(raw)
    if minutes < 60:
        return None, True
    return minutes * 60, False


def due(state, now, interval):
    if interval is None or interval <= 0:
        return False
    if "inventory_last_attempt" not in state:
        return True
    last = state["inventory_last_attempt"]
    if isinstance(last, bool):
        return True
    try:
        timestamp = float(last)
    except (TypeError, ValueError):
        return True
    if not math.isfinite(timestamp):
        return True
    return now - timestamp >= interval


def _spawn(argv, cwd, timeout):
    proc = subprocess.Popen(argv, cwd=cwd, stdin=subprocess.DEVNULL,
                            stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
                            start_new_session=True)
    try:
        return proc.wait(timeout=timeout)
    except subprocess.TimeoutExpired:
        try:
            os.killpg(proc.pid, signal.SIGKILL)
        except ProcessLookupError:
            try:
                proc.kill()
            except ProcessLookupError:
                pass
        proc.wait()
        raise


def run(repo_root, interval_seconds, runner=None, timeout=120, clock=None):
    runner = _spawn if runner is None else runner
    clock = time.monotonic if clock is None else clock
    argv = [str(repo_root / "bin/k3dm-component-inventory"), "--push",
            "--max-age", str(interval_seconds)]
    started = clock()
    try:
        rc = runner(argv, cwd=repo_root, timeout=timeout)
        outcome = "ok" if rc == 0 else "failed"
    except subprocess.TimeoutExpired:
        rc, outcome = None, "timeout"
    except Exception:
        rc, outcome = None, "error"
    return {"rc": rc, "duration_seconds": max(0.0, clock() - started), "outcome": outcome}
