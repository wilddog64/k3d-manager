"""Aggregate Claude Code usage by heuristic activity, without exposing transcript data."""

from __future__ import annotations

import argparse
import datetime as dt
import json
import re
import shlex
import subprocess
import sys
from collections import defaultdict
from pathlib import Path
from zoneinfo import ZoneInfo

ACTIVITIES = ("bug", "review", "spec", "verify_land", "dispatch", "release", "memory")
PATH_RULES = (
    ("bug", re.compile(r"(?:^|/)docs/bugs/|(?:^|/)docs/[^/]+/bugs/")),
    ("review", re.compile(r"(?:^|/)docs/plans/review-")),
    ("spec", re.compile(r"(?:^|/)docs/plans/(?!review-)")),
    ("memory", re.compile(r"(?:^|/)memory-bank/|/\.claude/projects/[^/]+/memory/")),
)


def _tokens(command):
    try:
        return shlex.split(command)
    except ValueError:
        return []


_CONTROL_WORDS = {"!", "do", "then", "else", "if", "while", "until", "time",
                  "builtin", "command", "exec", "nohup"}


def _strip_heredocs(command):
    lines = command.splitlines(keepends=True)
    kept = []
    skipping = False
    delimiter = ""
    for line in lines:
        if skipping:
            if line.strip() == delimiter:
                skipping = False
            continue
        kept.append(line)
        match = re.search(r"<<(-?)[ \t]*(?:'([^']+)'|\"([^\"]+)\"|([A-Za-z_][A-Za-z0-9_]*))", line)
        if match:
            delimiter = next(value for value in match.groups()[1:] if value is not None)
            skipping = True
    return "".join(kept)


def _lex(command):
    try:
        lexer = shlex.shlex(_strip_heredocs(command), posix=True, punctuation_chars="();<>|&\n")
        lexer.whitespace = " \t\r"
        lexer.whitespace_split = True
        return list(lexer)
    except ValueError:
        return []


def _segments(tokens):
    result, current = [], []
    for token in tokens:
        if token and all(char in ";&|\n" for char in token):
            if current:
                result.append(current)
                current = []
        else:
            current.append(token)
    if current:
        result.append(current)
    return result


def _basename(word):
    return word.rsplit("/", 1)[-1]


def _normalise(tokens):
    words = list(tokens)
    while True:
        before = words[:]
        out = []
        index = 0
        while index < len(words):
            word = words[index]
            index += 1
            if word in ("(", ")", "{", "}") or word in _CONTROL_WORDS or re.match(r"^[A-Za-z_][A-Za-z0-9_]*=", word):
                continue
            base = _basename(word)
            if base == "env":
                while index < len(words):
                    arg = words[index]
                    if re.match(r"^[A-Za-z_][A-Za-z0-9_]*=", arg):
                        index += 1
                    elif arg in ("-u", "-C", "-S"):
                        index += 2
                    elif arg.startswith("-"):
                        index += 1
                    else:
                        break
                continue
            if base == "timeout":
                while index < len(words) and words[index].startswith("-"):
                    option = words[index]
                    index += 1
                    if option in ("-k", "-s") and index < len(words):
                        index += 1
                if index < len(words):
                    index += 1  # duration
                continue
            out.append(word)
        words = out
        if words == before:
            return words


def _command_segments(command):
    segments = _segments(_lex(command))
    result = []
    for segment in segments:
        words = _normalise(segment)
        shell_index = next((i for i, word in enumerate(words)
                            if _basename(word) in ("bash", "sh", "zsh")), None)
        if shell_index is not None:
            for i in range(shell_index + 1, len(words) - 1):
                flag = words[i]
                if flag.startswith("-") and not flag.startswith("--") and "c" in flag[1:]:
                    result.extend(_command_segments(words[i + 1]))
                    break
            else:
                result.append(words)
        else:
            result.append(words)
    return result


def _match_words(words):
    if words and _basename(words[0]) == "k3dm-codex-dispatch":
        words = ["codex-dispatch", *words[1:]]
    if "find-similar-docs" in words:
        return "bug"
    if (words[:2] == ["codex-dispatch", "start"] and "--role" in words
            and "review" in words) or ("make" in words and "codex-dispatch" in words
                                        and "ROLE=review" in words):
        return "review"
    if words[:2] == ["codex-dispatch", "start"]:
        return "dispatch"
    if words[:2] == ["codex-dispatch", "status"] or "gate-status" in words:
        return "dispatch"
    if words[:2] in (["codex-dispatch", "land"], ["codex-dispatch", "mark"]):
        return "verify_land"
    if words[:2] in (["make", "codex-land"], ["make", "test"], ["make", "test-all"]):
        return "verify_land"
    if words and (_basename(words[0]) in ("bats", "pytest") or words[:3] == ["python3", "-m", "pytest"]):
        return "verify_land"
    if words[:2] in (["make", "codex-dispatch"], ["make", "codex-status"]):
        return "dispatch"
    if words[:2] in (["gh", "pr"], ["gh", "release"]) or any(
        x in words for x in ("hub-deploy", "hub-promote")
    ):
        return "release"
    return None


def _matches(tool, inp):
    name = tool.get("name")
    inp = inp if isinstance(inp, dict) else {}
    path = inp.get("file_path", "")
    if name in ("Write", "Edit") and isinstance(path, str):
        for activity, pattern in PATH_RULES:
            if pattern.search(path):
                return activity
    if name == "Skill" and inp.get("skill") == "bugfix":
        return "bug"
    if name == "Skill" and inp.get("skill") == "spec-review":
        return "spec"
    if name == "Skill" and inp.get("skill") == "verify-dispatch":
        return "verify_land"
    if name == "Agent":
        return "review"
    if name != "Bash":
        return None
    command = inp.get("command", "")
    if not isinstance(command, str):
        return None
    matches = []
    for segment in _segments(_lex(command)):
        original = _tokens(shlex.join(segment))
        normalised = _normalise(segment)
        if "make" in normalised and "codex-dispatch" in normalised and "ROLE=review" in original:
            matches.append("review")
        activity = _match_words(_tokens(shlex.join(normalised)))
        if activity:
            matches.append(activity)
        for nested in _command_segments(shlex.join(segment)):
            activity = _match_words(_tokens(shlex.join(nested)))
            if activity:
                matches.append(activity)
    return min(matches, key=ACTIVITIES.index) if matches else None


def _default_project_dir():
    common = subprocess.run(["git", "rev-parse", "--git-common-dir"], check=True,
                            capture_output=True, text=True).stdout.strip()
    repo = (Path.cwd() / common).resolve().parent
    return Path.home() / ".claude" / "projects" / str(repo).replace("/", "-")


def _usage(message):
    usage = message.get("usage") or {}
    creation = usage.get("cache_creation") or {}
    return {
        "input": usage.get("input_tokens", 0),
        "output": usage.get("output_tokens", 0),
        "cache_creation": creation.get("ephemeral_5m_input_tokens",
                                        usage.get("cache_creation_input_tokens", 0))
        + creation.get("ephemeral_1h_input_tokens", 0),
        "cache_read": usage.get("cache_read_input_tokens", 0),
    }


def analyze(project_dir, since=None, timezone="UTC"):
    zone = ZoneInfo(timezone)
    messages = {}
    skipped = no_usage = 0
    for file in sorted(Path(project_dir).rglob("*.jsonl")):
        subagent_file = "/subagents/" in str(file)
        try:
            lines = file.read_text(encoding="utf-8").splitlines()
        except (OSError, UnicodeError):
            continue
        for raw in lines:
            try:
                item = json.loads(raw)
            except (ValueError, TypeError):
                skipped += 1
                continue
            if not isinstance(item, dict) or item.get("type") != "assistant":
                continue
            message = item.get("message") or {}
            if not isinstance(message, dict):
                continue
            if not message.get("usage"):
                no_usage += 1
            mid, model = message.get("id"), message.get("model")
            if not message.get("usage") or not isinstance(mid, str) or model == "<synthetic>":
                continue
            request_id = item.get("requestId")
            key = (mid, request_id)
            entry = messages.setdefault(key, {"usage": _usage(message), "timestamp": item.get("timestamp"),
                                               "tools": [], "subagent": subagent_file or bool(item.get("isSidechain"))})
            content = message.get("content")
            for block in content if isinstance(content, list) else []:
                if isinstance(block, dict) and block.get("type") == "tool_use":
                    entry["tools"].append(block)
            entry["subagent"] = entry["subagent"] or subagent_file or bool(item.get("isSidechain"))

    spans = []
    current = []
    tools = []
    # Transcript records are handled file by file in stable order; prompt boundaries label each span.
    for file in sorted(Path(project_dir).rglob("*.jsonl")):
        try:
            lines = file.read_text(encoding="utf-8").splitlines()
        except (OSError, UnicodeError):
            continue
        for line in lines:
            try:
                item = json.loads(line)
            except (ValueError, TypeError):
                continue
            if not isinstance(item, dict):
                continue
            if item.get("type") == "user" and not item.get("isMeta") and not any(
                isinstance(b, dict) and b.get("type") == "tool_result"
                for b in ((item.get("message") or {}).get("content") or [])
            ):
                spans.append((current, tools))
                current, tools = [], []
            if item.get("type") == "assistant":
                message = item.get("message") or {}
                key = (message.get("id"), item.get("requestId"))
                if key in messages:
                    current.append(key)
                    tools.extend(messages[key]["tools"])
        spans.append((current, tools))
        current, tools = [], []
    labels = {}
    for keys, span_tools in spans:
        found = [_matches(block, block.get("input")) for block in span_tools]
        found = [x for x in found if x]
        label = min(found, key=ACTIVITIES.index) if found else ("other_tool" if span_tools else "conversation")
        for key in keys:
            labels[key] = "subagent" if messages[key]["subagent"] else label

    totals = defaultdict(lambda: defaultdict(lambda: {"messages": 0, "input": 0, "output": 0,
                                                       "cache_creation": 0, "cache_read": 0, "weighted_total": 0}))
    for key, data in messages.items():
        try:
            stamp = dt.datetime.fromisoformat(data["timestamp"].replace("Z", "+00:00"))
            stamp = stamp.astimezone(zone)
        except (AttributeError, TypeError, ValueError):
            continue
        if since and stamp.date() < since:
            continue
        iso = stamp.isocalendar()
        week = f"{iso.year}-W{iso.week:02d}"
        label = labels.get(key, "subagent" if data["subagent"] else "conversation")
        row = totals[week][label]
        row["messages"] += 1
        for field in ("input", "output", "cache_creation", "cache_read"):
            row[field] += data["usage"][field]
        row["weighted_total"] += data["usage"]["input"] + data["usage"]["output"] + data["usage"]["cache_creation"]
    result = {}
    for week, activities in sorted(totals.items()):
        week_total = sum(row["weighted_total"] for row in activities.values())
        unlabeled = sum(activities.get(label, {}).get("weighted_total", 0) for label in ("other_tool", "conversation"))
        result[week] = {"activities": dict(activities), "unlabelled_share": unlabeled / week_total if week_total else 0}
    return {"weeks": result, "skipped_lines": skipped, "no_usage": no_usage}


def main(argv=None):
    class QuietArgumentParser(argparse.ArgumentParser):
        def error(self, message):
            del message
            print("ArgumentError", file=sys.stderr)
            self.exit(0)

    parser = QuietArgumentParser()
    parser.add_argument("--json", action="store_true")
    parser.add_argument("--since", type=dt.date.fromisoformat)
    parser.add_argument("--tz", default="UTC")
    parser.add_argument("--project-dir", type=Path, default=None)
    args = parser.parse_args(argv)
    try:
        data = analyze(args.project_dir or _default_project_dir(), args.since, args.tz)
        if args.json:
            print(json.dumps(data, sort_keys=True))
        else:
            print("week activity messages input output cache_creation cache_read weighted_total unlabelled_share")
            for week, row in data["weeks"].items():
                for activity, counts in row["activities"].items():
                    print(week, activity, *(counts[k] for k in ("messages", "input", "output", "cache_creation", "cache_read", "weighted_total")), f"{row['unlabelled_share']:.3f}")
            print(f"skipped_lines={data['skipped_lines']} no_usage={data['no_usage']}")
        return 0
    except Exception as exc:  # output must not disclose paths or transcript content
        print(type(exc).__name__, file=sys.stderr)
        return 0


if __name__ == "__main__":
    raise SystemExit(main())
