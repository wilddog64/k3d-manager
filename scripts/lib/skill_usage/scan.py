"""Privacy-preserving structural scan of Claude transcript records."""
import json
import re
from datetime import datetime
from pathlib import Path

from coord_activity import _basename, _command_segments, _lex, _normalise, _segments
from .skills import NAME_RE

BUG_PATH = re.compile(r"(^|/)docs/([^/]+/)?bugs/[^/]+\.md$")
COMMAND_RE = re.compile(r"<command-name>([^<]+)</command-name>")
TIMESTAMP_BYTES_RE = re.compile(rb'"timestamp"\s*:\s*"([^\"]+)"')
PREFILTER = (b"Skill", b"command-name", b"Write", b"Bash")


def _timestamp(value):
    try:
        return int(datetime.fromisoformat(value.replace("Z", "+00:00")).timestamp())
    except (AttributeError, TypeError, ValueError, OverflowError):
        return None


def _normal_name(value, result):
    if not isinstance(value, str):
        return None
    raw_name = value.lstrip("/")
    if not NAME_RE.fullmatch(raw_name):
        result["invalid_names"] += 1
        return None
    return raw_name.lower()


def _bug_write(path):
    return isinstance(path, str) and BUG_PATH.search(path) and not path.endswith("/README.md") and path != "README.md"


def _target(words, flag):
    for index, word in enumerate(words):
        if word == flag and index + 1 < len(words):
            return words[index + 1]
        if word.startswith(flag + "="):
            return word[len(flag) + 1:]
    return None


def _rule(words):
    if not words:
        return None
    if _basename(words[0]) == "k3dm-codex-dispatch":
        words = ["codex-dispatch", *words[1:]]
    if words[:2] in (["codex-dispatch", "land"], ["make", "codex-land"]):
        return "verify-dispatch" if "--help" not in words and "-h" not in words else None
    if words[:2] == ["codex-dispatch", "start"]:
        spec = _target(words, "--spec")
        if (spec and Path(spec).name and not Path(spec).name.startswith("review-")
                and (spec.startswith("docs/plans/") or spec.startswith("docs/bugs/")
                     or "/docs/plans/" in spec or "/docs/bugs/" in spec)
                and not ("--role" in words and _target(words, "--role") == "review")):
            return "spec-review"
    if words[:2] == ["make", "codex-dispatch"]:
        spec = next((word.split("=", 1)[1] for word in words if word.startswith("SPEC=")), None)
        if (spec and ("docs/plans/" in spec or "docs/bugs/" in spec)
                and not any(word == "ROLE=review" for word in words)):
            return "spec-review"
    return None


def _bash_triggers(command, triggers):
    # Lexer helpers strip heredocs and split shell control operators, preventing substring matches.
    tokens = _lex(command)
    segments = _segments(tokens)
    for segment in segments:
        words = _normalise(segment)
        rule = _rule(words)
        if rule:
            triggers[rule] = 1
    for nested in _command_segments(command):
        rule = _rule(_normalise(nested))
        if rule:
            triggers[rule] = 1
    for segment in segments:
        for index, word in enumerate(segment[:-1]):
            if word in (">", ">>") and _bug_write(segment[index + 1]):
                triggers["bugfix"] = 1
        words = _normalise(segment)
        if words and words[0] == "tee" and any(_bug_write(path) for path in words[1:] if not path.startswith("-")):
            triggers["bugfix"] = 1


def scan_file(path):
    result = {"skill_calls": {}, "user_commands": {}, "triggers": {}, "last_ts": 0,
              "bad_lines": 0, "invalid_names": 0}
    seen = set()
    with Path(path).open("rb") as stream:
        for raw in stream:
            timestamp_match = TIMESTAMP_BYTES_RE.search(raw)
            if timestamp_match:
                try:
                    early_ts = _timestamp(timestamp_match.group(1).decode("ascii"))
                    if early_ts is not None:
                        result["last_ts"] = max(result["last_ts"], early_ts)
                except UnicodeError:
                    pass
            try:
                line = raw.decode("utf-8")
            except UnicodeError:
                result["bad_lines"] += 1
                continue
            if not any(marker in raw for marker in PREFILTER):
                continue
            try:
                record = json.loads(line)
            except json.JSONDecodeError:
                result["bad_lines"] += 1
                continue
            ts = _timestamp(record.get("timestamp")) if isinstance(record, dict) else None
            if ts is not None:
                result["last_ts"] = max(result["last_ts"], ts)
            if not isinstance(record, dict):
                continue
            message = record.get("message")
            if not isinstance(message, dict):
                continue
            content = message.get("content")
            blocks = content if isinstance(content, list) else []
            if record.get("type") == "assistant":
                for block in blocks:
                    if not isinstance(block, dict):
                        continue
                    name = block.get("name")
                    inp = block.get("input") if isinstance(block.get("input"), dict) else {}
                    if block.get("type") == "tool_use" and name == "Skill":
                        call_id = block.get("id")
                        if call_id and call_id in seen:
                            continue
                        if call_id:
                            seen.add(call_id)
                        skill = _normal_name(inp.get("skill"), result)
                        if skill and ts is not None:
                            result["skill_calls"].setdefault(skill, []).append(ts)
                    elif block.get("type") == "tool_use" and name == "Write" and _bug_write(inp.get("file_path")):
                        result["triggers"]["bugfix"] = 1
                    elif block.get("type") == "tool_use" and name == "Bash" and isinstance(inp.get("command"), str):
                        _bash_triggers(inp["command"], result["triggers"])
            elif record.get("type") == "user":
                texts = [content] if isinstance(content, str) else [b.get("text", "") for b in blocks if isinstance(b, dict) and b.get("type") == "text"]
                for text in texts:
                    for raw_name in COMMAND_RE.findall(text) if isinstance(text, str) else ():
                        skill = _normal_name(raw_name, result)
                        if skill and ts is not None:
                            result["user_commands"].setdefault(skill, []).append(ts)
    return result
