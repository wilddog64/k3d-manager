import json
import os
import subprocess
import time
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parents[3]
HOOK = ROOT / ".claude/hooks/board-session.sh"
SESSION = "12345678-1234-4234-8234-123456789abc"
# Forms from `ps -axo pid=,ppid=,command=` on the m4, 2026-12-29; numbers and folders are invented.
PYTHON = "/x/.pyenv/versions/3.13.6/bin/python3"
WAIT = "/x/.local/share/agent-board/board-wait"
SHELL = "/bin/zsh -c source /x/.claude/shell-snapshots/snapshot-zsh-a.sh 2>/dev/null || true && eval"


def own_claude(rows=""):
    return f"900 1 claude --model m --resume x\n{os.getpid()} 900 pytest\n{rows}"


def context(result):
    assert result.returncode == 0
    output = json.loads(result.stdout)["hookSpecificOutput"]
    assert output["hookEventName"] == "SessionStart"
    return output["additionalContext"]


class World:
    def __init__(self, tmp_path, monkeypatch, ps_rows=""):
        self.home = tmp_path / "home"
        self.home.mkdir()
        self.waiter = self.home / ".local/share/agent-board/board-wait"
        self.waiter.parent.mkdir(parents=True)
        self.started = tmp_path / "started"
        self.waiter.write_text(f"#!/bin/sh\ntouch '{self.started}'\n")
        self.waiter.chmod(0o755)
        self.names = self.home / ".local/share/k3d-manager/claude-session-names.json"
        bindir = tmp_path / "bin"
        bindir.mkdir()
        ps = bindir / "ps"
        ps.write_text("#!/bin/sh\nprintf '%s\\n' \"$BOARD_TEST_PS\"\n")
        ps.chmod(0o755)
        self.env = dict(os.environ, HOME=str(self.home), PATH=f"{bindir}:{os.environ['PATH']}",
                        BOARD_TEST_PS=ps_rows, CLAUDE_PROJECT_DIR=str(ROOT))
        self.monkeypatch = monkeypatch
        assert Path.home() != self.home

    def run(self, payload=None, name=None):
        env = dict(self.env)
        if name is not None:
            env["K3DM_AGENT"] = name
        result = subprocess.run([str(HOOK)], input=json.dumps(payload) if payload is not None else "{bad",
                                text=True, capture_output=True, env=env, timeout=5, check=False)
        time.sleep(0.1)
        assert not self.started.exists()
        return result

    def mapping(self):
        return json.loads(self.names.read_text())


def test_clear_records_session_and_preserves_existing(tmp_path, monkeypatch):
    world = World(tmp_path, monkeypatch)
    world.names.parent.mkdir(parents=True, exist_ok=True)
    world.names.write_text(json.dumps({"old-session": "seccheck"}))
    result = world.run({"session_id": SESSION, "source": "clear"})
    assert result.returncode == 0
    assert world.mapping() == {"old-session": "seccheck", SESSION: "k3dm"}


def test_without_the_board_program_nothing_is_said_or_written(tmp_path, monkeypatch):
    world = World(tmp_path, monkeypatch)
    world.waiter.unlink()
    result = world.run({"session_id": SESSION})
    assert result.returncode == 0 and result.stdout == ""
    assert not world.names.exists()


def test_no_waiter_gives_the_start_text(tmp_path, monkeypatch):
    world = World(tmp_path, monkeypatch, own_claude())
    text = context(world.run({"session_id": SESSION}))
    assert "No board watcher runs for k3dm in this session" in text
    assert "~/.local/share/agent-board/board-wait --for k3dm" in text
    assert "seccheck" in context(world.run({"session_id": SESSION}, "seccheck"))


@pytest.mark.parametrize("rows", [
    f"901 900 {PYTHON} {WAIT} --for k3dm",
    f"901 900 {WAIT} --for k3dm",
    f"901 900 {SHELL} '{WAIT} --for k3dm'\n902 901 {PYTHON} {WAIT} --for k3dm",
])
def test_waiter_below_same_claude_is_control(tmp_path, monkeypatch, rows):
    world = World(tmp_path, monkeypatch, own_claude(rows))
    result = world.run({"session_id": SESSION})
    assert result.returncode == 0 and result.stdout == ""


@pytest.mark.parametrize("rows", [
    f"800 1 claude --resume x\n901 800 {PYTHON} {WAIT} --for k3dm",
    f"901 1 {PYTHON} {WAIT} --for k3dm",
    f"901 900 {PYTHON} {WAIT} --for seccheck",
    f"901 900 {SHELL} 'grep x {WAIT} --for k3dm ; true'",
    f"901 900 claude --resume y Start it again: {WAIT} --for k3dm",
], ids=["other-claude", "orphan", "other-name", "shell-line", "prompt-text"])
def test_other_waiters_do_not_count(tmp_path, monkeypatch, rows):
    world = World(tmp_path, monkeypatch, own_claude(rows))
    assert "No board watcher runs for k3dm" in context(world.run({"session_id": SESSION}))


def test_a_shell_that_names_claude_is_not_the_session(tmp_path, monkeypatch):
    rows = (f"900 1 claude --resume x\n890 900 /bin/zsh -c /opt/bin/claude --version\n"
            f"{os.getpid()} 890 pytest\n901 900 {PYTHON} {WAIT} --for k3dm")
    world = World(tmp_path, monkeypatch, rows)
    assert world.run({"session_id": SESSION}).stdout == ""


def test_names_file_that_cannot_be_written_still_gives_the_text(tmp_path, monkeypatch):
    world = World(tmp_path, monkeypatch, own_claude())
    world.names.parent.mkdir(parents=True)
    world.names.parent.chmod(0o555)
    try:
        result = world.run({"session_id": SESSION})
    finally:
        world.names.parent.chmod(0o755)
    assert result.returncode == 0 and not world.names.exists()
    assert "No board watcher runs for k3dm" in context(result)


def test_names_and_invalid_name(tmp_path, monkeypatch):
    world = World(tmp_path, monkeypatch)
    result = world.run({"session_id": SESSION}, "seccheck")
    assert result.returncode == 0 and world.mapping()[SESSION] == "seccheck"
    world.names.unlink()
    result = world.run({"session_id": SESSION}, "x")
    assert result.returncode == 0 and not world.names.exists() and result.stdout == ""


@pytest.mark.parametrize("number", ["not-a-uuid", SESSION + "x", "../" + SESSION, 7, None])
def test_a_number_that_is_no_uuid_is_not_written(tmp_path, monkeypatch, number):
    world = World(tmp_path, monkeypatch)
    result = world.run({"session_id": number})
    assert result.returncode == 0 and not world.names.exists()


def test_failures_are_quiet_and_nonblocking(tmp_path, monkeypatch):
    world = World(tmp_path, monkeypatch)
    for payload in (None, {"session_id": "not-a-uuid"}, {"session_id": SESSION}):
        if payload == {"session_id": SESSION}:
            world.names.parent.mkdir(parents=True, exist_ok=True)
            world.names.write_text("not-json")
        result = world.run(payload)
        assert result.returncode == 0
    assert world.mapping()[SESSION] == "k3dm"
    world.names.unlink()
    world.names.parent.chmod(0o555)
    result = world.run({"session_id": SESSION})
    world.names.parent.chmod(0o755)
    assert result.returncode == 0
    world.env["BOARD_TEST_PS"] = ""
    ps = Path(world.env["PATH"].split(":", 1)[0]) / "ps"
    ps.write_text("#!/bin/sh\nexit 9\n")
    ps.chmod(0o755)
    result = world.run({"session_id": SESSION})
    assert result.returncode == 0


def test_keeps_newest_200_entries(tmp_path, monkeypatch):
    world = World(tmp_path, monkeypatch)
    world.names.parent.mkdir(parents=True, exist_ok=True)
    rows = {f"{number:08x}-0000-4000-8000-000000000000": "k3dm" for number in range(200)}
    world.names.write_text(json.dumps(rows))
    result = world.run({"session_id": SESSION})
    assert result.returncode == 0
    got = world.mapping()
    assert len(got) == 200 and SESSION in got
    assert "00000000-0000-4000-8000-000000000000" not in got


def test_hook_is_registered_for_every_start():
    config = json.loads((ROOT / ".claude/settings.json").read_text())
    assert any("board-session.sh" in hook.get("command", "")
               for group in config["hooks"]["SessionStart"] if "matcher" not in group
               for hook in group["hooks"])
    assert os.access(HOOK, os.X_OK)
