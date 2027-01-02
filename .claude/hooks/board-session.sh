#!/usr/bin/env bash
set +e

# SessionStart must remain non-blocking even when the board or local state is broken.
board_session_input="$(cat)"
export board_session_input
python3 - "$PPID" <<'PY'
import json
import os
import re
import subprocess
import sys
import tempfile
from pathlib import Path

def finish():
    raise SystemExit(0)

def is_waiter(command, name):
    # A shell line or a prompt can hold the same words: only the program itself counts.
    args = command.split()
    if args and re.fullmatch(r"[Pp]ython[0-9.]*", os.path.basename(args[0])):
        args = args[1:]
    return bool(args) and os.path.basename(args[0]) == "board-wait" and args[1:3] == ["--for", name]

try:
    event = json.loads(os.environ.get("board_session_input", ""))
    session_id = event.get("session_id")
    if not isinstance(session_id, str) or not re.fullmatch(
        r"[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}", session_id
    ):
        finish()
    name = os.environ.get("K3DM_AGENT") or "k3dm"
    if name not in {"k3dm", "seccheck"}:
        finish()
    home = Path.home()
    waiter = home / ".local/share/agent-board/board-wait"
    names = home / ".local/share/k3d-manager/claude-session-names.json"

    if not waiter.is_file():
        finish()

    try:
        names.parent.mkdir(parents=True, exist_ok=True)
        try:
            current = json.loads(names.read_text(encoding="utf-8"))
            if not isinstance(current, dict):
                current = {}
        except (OSError, ValueError):
            current = {}
        current.pop(session_id, None)
        current[session_id] = name
        current = dict(list(current.items())[-200:])
        fd, temp_name = tempfile.mkstemp(prefix=".claude-session-names.", dir=names.parent)
        try:
            with os.fdopen(fd, "w", encoding="utf-8") as stream:
                json.dump(current, stream, separators=(",", ":"))
                stream.write("\n")
            os.replace(temp_name, names)
        finally:
            try:
                os.unlink(temp_name)
            except OSError:
                pass
    except OSError:
        pass

    result = subprocess.run(
        ["ps", "-axo", "pid=,ppid=,command="], capture_output=True, text=True, timeout=2, check=True
    )
    processes = {}
    for line in result.stdout.splitlines():
        fields = line.strip().split(None, 2)
        if len(fields) == 3 and fields[0].isdigit() and fields[1].isdigit():
            processes[int(fields[0])] = (int(fields[1]), fields[2])
    # Find the nearest Claude ancestor of this hook's parent.
    cursor = int(sys.argv[1])
    seen = set()
    claude_pid = None
    while cursor > 1 and cursor not in seen:
        seen.add(cursor)
        item = processes.get(cursor)
        if item is None:
            break
        parent, command = item
        if os.path.basename(command.split()[0]) == "claude":
            claude_pid = cursor
            break
        cursor = parent
    if claude_pid is not None:
        for pid, (parent, command) in processes.items():
            if not is_waiter(command, name):
                continue
            ancestor = parent
            chain_seen = set()
            while ancestor > 1 and ancestor not in chain_seen:
                if ancestor == claude_pid:
                    finish()
                chain_seen.add(ancestor)
                item = processes.get(ancestor)
                if item is None:
                    break
                ancestor = item[0]

    message = f"No board watcher runs for {name} in this session. Start it once, in the background: ~/.local/share/agent-board/board-wait --for {name}. Start it again after each message."
    print(json.dumps({"hookSpecificOutput": {"hookEventName": "SessionStart", "additionalContext": message}}))
except Exception:
    pass
PY
exit 0
