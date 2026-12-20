#!/usr/bin/env python3
"""Fork-safe subprocess primitive for k3dm-webhook.

In-repo modularization (see docs/plans/v1.13.0-webhook-modularization.md):
the posix_spawn-based capture helper extracted verbatim from bin/k3dm-webhook
so the auth slice and future slices can share it without importing the
entrypoint. No command behavior changes.
"""

import os
import signal
import time
from pathlib import Path

_KILL_GRACE_SECONDS = 2


def _spawn_capture_text(cmd, cwd=None, env=None, timeout=15):
    """Run cmd via os.posix_spawn and return (rc, output, timed_out).

    This avoids fork()/atfork crashes on macOS after NEF/urllib/ssl load."""
    import tempfile as _tmp
    import shlex as _shlex, shutil as _shutil

    _env = dict(os.environ) if env is None else dict(env)
    with _tmp.NamedTemporaryFile(delete=False) as _out:
        _out_path = _out.name
    try:
        _file_actions = [
            (os.POSIX_SPAWN_OPEN, 1, _out_path,
             os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600),
            (os.POSIX_SPAWN_DUP2, 1, 2),
        ]
        if cwd:
            cmd_str = " ".join(_shlex.quote(str(c)) for c in cmd)
            cmd = ["/bin/bash", "-c", f"cd {_shlex.quote(str(cwd))} && {cmd_str}"]
        exe = cmd[0]
        if not os.path.isabs(exe):
            exe = _shutil.which(exe) or exe
        # codeql[py/command-line-injection,py/path-injection] -- exe is never
        # request-derived: every caller passes a literal cmd[0] ("make", "aws") or an
        # absolute path, and the cwd branch above pins it to /bin/bash. Request-derived
        # argv values are constrained by anchored metacharacter-free fullmatch patterns in
        # parse_make_request and shlex.quote'd. See
        # docs/issues/2026-09-24-codeql-pr131-spawn-injection-false-positives.md
        def _spawn(**kwargs):
            return os.posix_spawn(exe, cmd, _env, file_actions=_file_actions, **kwargs)

        try:
            child_pid = _spawn(setsid=True)
        except NotImplementedError:
            child_pid = _spawn(setpgroup=0)
        deadline = time.monotonic() + timeout
        status = None
        timed_out = False
        while time.monotonic() < deadline:
            try:
                waited_pid, status = os.waitpid(child_pid, os.WNOHANG)
                if waited_pid == child_pid:
                    break
            except ChildProcessError:
                status = 0
                break
            time.sleep(0.1)
        else:
            timed_out = True
            status = None
            try:
                os.killpg(child_pid, signal.SIGTERM)
            except (ProcessLookupError, OSError):
                pass

            def _reap_for_grace():
                grace_deadline = time.monotonic() + _KILL_GRACE_SECONDS
                while time.monotonic() < grace_deadline:
                    try:
                        waited_pid, child_status = os.waitpid(child_pid, os.WNOHANG)
                        if waited_pid == child_pid:
                            return child_status
                    except ChildProcessError:
                        return 0
                    time.sleep(0.1)
                return None

            status = _reap_for_grace()
            try:
                os.killpg(child_pid, signal.SIGKILL)
            except (ProcessLookupError, OSError):
                pass
            if status is None:
                status = _reap_for_grace()
            if status is None:
                import sys as _sys
                print(f"warning: timed-out child {child_pid} was not reaped", file=_sys.stderr)
        try:
            output = Path(_out_path).read_text(errors="replace")
        except OSError:
            output = ""
        if timed_out:
            rc = 124
        elif status is None:
            rc = 1
        elif os.WIFEXITED(status):
            rc = os.WEXITSTATUS(status)
        elif os.WIFSIGNALED(status):
            rc = -os.WTERMSIG(status)
        else:
            rc = 1
        return rc, output, timed_out
    finally:
        try:
            os.unlink(_out_path)
        except OSError:
            pass
