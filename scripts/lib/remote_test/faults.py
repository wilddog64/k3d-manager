"""Validation and isolated execution of planted test faults (Python 3.9+)."""
import json
import os
import re
import shutil
import signal
import stat
import subprocess
import tempfile
import time
from pathlib import Path

MAX_BYTES = 1024 * 1024
MAX_RUN = 300


class SourceError(ValueError):
    """The source archive could not be unpacked."""


class PatchError(ValueError):
    """The supplied patch could not be applied."""


def load(data):
    """Validate fault JSON bytes and return its fault list."""
    if not isinstance(data, bytes) or len(data) > MAX_BYTES:
        raise ValueError("invalid faults size")
    try:
        faults = json.loads(data.decode("utf-8"))
    except (UnicodeDecodeError, json.JSONDecodeError, RecursionError):
        raise ValueError("invalid faults JSON")
    if not isinstance(faults, list) or not 1 <= len(faults) <= 60:
        raise ValueError("faults must be a list of 1 to 60 items")
    names = set()
    for fault in faults:
        if not isinstance(fault, dict) or set(fault) != {"name", "edits", "expect"}:
            raise ValueError("invalid fault fields")
        name = fault["name"]
        if (not isinstance(name, str) or not 1 <= len(name) <= 80 or
                any(ord(char) < 32 or ord(char) > 126 for char in name) or not name.strip() or name in names):
            raise ValueError("invalid fault name")
        names.add(name)
        edits = fault["edits"]
        expect = fault["expect"]
        if not isinstance(edits, list) or not 1 <= len(edits) <= 10:
            raise ValueError("invalid edits")
        if not isinstance(expect, list) or len(expect) > 10 or any(not isinstance(item, str) or not item for item in expect):
            raise ValueError("invalid expect")
        for edit in edits:
            if not isinstance(edit, dict) or set(edit) != {"file", "old", "new"}:
                raise ValueError("invalid edit fields")
            path, old, new = edit["file"], edit["old"], edit["new"]
            if (not isinstance(path, str) or not path or "\0" in path or Path(path).is_absolute() or
                    ".." in path.split("/") or not isinstance(old, str) or not old or
                    not isinstance(new, str) or old == new):
                raise ValueError("invalid edit")
            try:
                (path + old + new).encode()
            except UnicodeEncodeError:
                raise ValueError("invalid edit")
    return faults


def _target(tree, relative):
    current = Path(tree)
    for part in relative.split("/"):
        if part in ("", "."):
            continue
        current = current / part
        try:
            mode = current.lstat().st_mode
        except OSError:
            return None
        if stat.S_ISLNK(mode):
            return None
    try:
        return current if stat.S_ISREG(current.lstat().st_mode) else None
    except OSError:
        return None


def _safe_remove(path):
    """Restore write/search permissions before removing a test-controlled tree."""
    path = Path(path)
    if not path.exists() and not path.is_symlink():
        return
    def restore(directory):
        try:
            os.chmod(str(directory), 0o700)
        except OSError:
            pass
        try:
            children = list(directory.iterdir())
        except OSError:
            return
        for item in children:
            try:
                mode = item.lstat().st_mode
            except OSError:
                continue
            if stat.S_ISDIR(mode):
                restore(item)
    if path.is_dir() and not path.is_symlink():
        restore(path)
    if path.is_symlink() or path.is_file():
        path.unlink(missing_ok=True)
    else:
        shutil.rmtree(str(path), ignore_errors=True)


def _red_names(output, kind, control_names):
    text = output.decode("utf-8", "replace")
    names = []
    if kind == "bats":
        for line in text.splitlines():
            match = re.match(r"not ok [0-9]+ (.*)", line)
            # bats reports a file that it cannot read as one failed "test" of this name.
            if match and "# TODO" not in line and match.group(1) != "bats-gather-tests":
                names.append(match.group(1))
        plans = [int(match.group(1)) for line in text.splitlines()
                 if (match := re.match(r"1\.\.([0-9]+)\s*$", line))]
        seen = {int(match.group(1)) for line in text.splitlines()
                if (match := re.match(r"(?:ok|not ok) ([0-9]+) ", line))}
        for count in plans:
            for number in range(1, count + 1):
                if number not in seen and number <= len(control_names):
                    names.append(control_names[number - 1] + " (no result line)")
    else:
        for line in text.splitlines():
            match = re.match(r"(?:FAILED|ERROR) (.+?)(?: - .*)?$", line)
            if match and "::" in match.group(1):
                names.append(match.group(1))
    return names


def _control_names(output):
    return [match.group(1) for line in output.decode("utf-8", "replace").splitlines()
            if (match := re.match(r"(?:ok|not ok) [0-9]+ (.*)", line))]


def run(source, patch, fault_data, files, kind, unpack, command, check=lambda: None, parent=None, extra_env=None):
    """Run control and faults one after the other, print each line at once; return (lines, exit code)."""
    faults = load(fault_data)
    lines = []

    def say(line):
        lines.append(line)
        print(line, flush=True)

    base = tempfile.mkdtemp(prefix="k3dm-faults-", dir=parent)
    try:
        control, control_rc, control_timeout = _one(base, source, patch, unpack, command, files, check, extra_env)
        if control_timeout or control_rc != 0:
            tail = control[-65536:].decode("utf-8", "replace")
            say("control: not green (exit {})".format("timeout" if control_timeout else control_rc))
            say(tail)
            return lines, 1
        control_names = _control_names(control)
        caught = 0
        for fault in faults:
            check()
            outcome, output, rc = _fault_run(base, source, patch, unpack, command, files, check, fault, extra_env)
            if outcome == "not_applied":
                line = "NOT APPLIED: {}: edit {}, {} places".format(fault["name"], rc[0], rc[1])
            elif outcome == "bad_path":
                line = "BAD PATH: {}: edit {}".format(fault["name"], rc)
            elif outcome == "timeout":
                line = "TIMEOUT: {}".format(fault["name"])
            elif rc == 0:
                line = "NOT CAUGHT: {}".format(fault["name"])
            elif rc == 1:
                red = _red_names(output, kind, control_names)
                if not red:
                    line = "BROKEN RUN: {}: exit 1".format(fault["name"])
                else:
                    rendered = ", ".join(re.sub(r"[^ -~]", "?", name)[:120] for name in red[:5])
                    matched = not fault["expect"] or any(any(token in name for token in fault["expect"]) for name in red)
                    line = "{}: {}: {}".format("caught" if matched else "WRONG TEST", fault["name"], rendered)
                    caught += bool(matched)
            else:
                line = "BROKEN RUN: {}: exit {}".format(fault["name"], rc)
            say(line)
        say("faults: {} of {} caught".format(caught, len(faults)))
        return lines, 0 if caught == len(faults) else 1
    finally:
        _safe_remove(base)


def _prepare(base, source, patch, unpack):
    run_dir = tempfile.mkdtemp(prefix="run-", dir=base)
    tree = Path(run_dir) / "src"
    try:
        try:
            unpack(source, tree)
        except Exception as exc:
            raise SourceError("source") from exc
        if patch is not None:
            applied = subprocess.run(["git", "apply", "-"], cwd=str(tree), input=patch,
                                     stdout=subprocess.PIPE, stderr=subprocess.PIPE, check=False,
                                     env={**os.environ, "GIT_CEILING_DIRECTORIES": os.path.realpath(run_dir)})
            if applied.returncode:
                raise PatchError("patch")
        return run_dir, tree
    except Exception:
        _safe_remove(run_dir)
        raise


def _execute(run_dir, tree, command, files, check, extra_env):
    home, tmp = Path(run_dir) / "home", Path(run_dir) / "tmp"
    home.mkdir(); tmp.mkdir()
    env = {**os.environ, **(extra_env or {}), "HOME": str(home), "TMPDIR": str(tmp), "PYTHONDONTWRITEBYTECODE": "1"}
    output_file = tempfile.TemporaryFile()
    try:
        process = subprocess.Popen(command(tree, home, tmp, files), cwd=str(tree), env=env,
                                   stdin=subprocess.DEVNULL, stdout=output_file, stderr=subprocess.STDOUT,
                                   start_new_session=True)
    except OSError as exc:
        output_file.close()
        return str(exc).encode("utf-8", "replace"), 127, False
    start = time.monotonic()
    try:
        while process.poll() is None:
            check()
            if time.monotonic() - start > MAX_RUN:
                try:
                    os.killpg(process.pid, signal.SIGTERM)
                except OSError:
                    pass
                try:
                    process.wait(1)
                except subprocess.TimeoutExpired:
                    pass
                try:
                    os.killpg(process.pid, signal.SIGKILL)
                except OSError:
                    pass
                process.wait()
                output_file.seek(0)
                return output_file.read(), process.returncode, True
            time.sleep(0.02)
        output_file.seek(0)
        output = output_file.read()
        try:
            os.killpg(process.pid, signal.SIGKILL)
        except OSError:
            pass
        return output, process.returncode, False
    finally:
        if process.poll() is None:
            try:
                os.killpg(process.pid, signal.SIGKILL)
            except OSError:
                pass
            process.wait()
        output_file.close()


def _one(base, source, patch, unpack, command, files, check, extra_env):
    run_dir, tree = _prepare(base, source, patch, unpack)
    try:
        return _execute(run_dir, tree, command, files, check, extra_env)
    finally:
        _safe_remove(run_dir)


def _fault_run(base, source, patch, unpack, command, files, check, fault, extra_env):
    run_dir, tree = _prepare(base, source, patch, unpack)
    try:
        staged = {}
        for index, edit in enumerate(fault["edits"], 1):
            target = _target(tree, edit["file"])
            if target is None:
                return "bad_path", b"", index
            if target not in staged:
                staged[target] = target.read_bytes()
            text = staged[target]
            old, new = edit["old"].encode(), edit["new"].encode()
            count = text.count(old)
            if count != 1:
                return "not_applied", b"", (index, count)
            staged[target] = text.replace(old, new, 1)
        for target, text in staged.items():
            target.write_bytes(text)
        output, rc, timed_out = _execute(run_dir, tree, command, files, check, extra_env)
        return ("timeout" if timed_out else "ran"), output, rc
    finally:
        _safe_remove(run_dir)
