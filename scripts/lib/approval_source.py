#!/usr/bin/env python3
"""Bind dispatch approval to a precise set of checks and a human answer."""

from __future__ import annotations

import datetime as dt
import hashlib
import json
import re
from dataclasses import dataclass
from pathlib import Path
from typing import Any

CODE_RE = re.compile(r"checks-[0-9a-f]{10}(?![0-9a-f])")
LOG_DAYS = 60
YES_RE = re.compile(
    r"(?:yes(?:\s+(?:please|to all))?|approve(?:d| all| both)?|go ahead|可以|同意)[.!]?",
    re.IGNORECASE,
)


@dataclass(frozen=True)
class Answer:
    day: str
    time: str
    kind: str
    session_id: str
    question: str
    answer: str


def _fold(value: Any) -> str:
    return " ".join(str(value).split())


def approval_code(name: str, items: list[dict[str, Any]], must: list[str],
                  must_not: list[str], files: list[str]) -> str:
    payload = [name]
    for item in items:
        payload.append([_fold(item.get("id", "")), _fold(item.get("kind", "")),
                        _fold(item.get("intent", ""))])
    payload.extend(_fold(line) for line in must)
    payload.extend(_fold(line) for line in must_not)
    payload.extend(sorted(_fold(path) for path in files))
    raw = json.dumps(payload, ensure_ascii=False, separators=(",", ":"))
    return "checks-" + hashlib.sha256(raw.encode("utf-8")).hexdigest()[:10]


def _dict(value: Any) -> dict[str, Any]:
    return value if isinstance(value, dict) else {}


def _text(body: Any) -> str:
    if isinstance(body, str):
        return body
    if isinstance(body, list):
        return "\n".join(str(part.get("text", "")) for part in body
                         if isinstance(part, dict) and part.get("type") == "text")
    return ""


def _operator_text(row: dict[str, Any]) -> str | None:
    """Return what the operator wrote in this row, or None when the row is not a message of the operator."""
    if row.get("isSidechain") or row.get("isMeta") or row.get("entrypoint") != "cli":
        return None
    if row.get("type") == "user":
        if _dict(row.get("origin")).get("kind") == "human" and row.get("promptSource") in {"typed", "queued"}:
            return _text(_dict(row.get("message")).get("content"))
        return None
    note = _dict(row.get("attachment"))
    if (row.get("type") == "attachment" and note.get("type") == "queued_command"
            and _dict(note.get("origin")).get("kind") == "human" and note.get("humanTurn") is True
            and not note.get("isMeta")):
        return _text(note.get("prompt"))
    return None


def _plain_yes(value: str) -> bool:
    return YES_RE.fullmatch(value.strip()) is not None


def _questions(call_input: Any) -> list[dict[str, Any]]:
    questions = _dict(call_input).get("questions")
    return [q for q in questions if isinstance(q, dict)] if isinstance(questions, list) else []


def _window_yes(row: dict[str, Any], call: tuple[str, Any], code: str) -> tuple[str, str] | None:
    """Return question and answer when the window's question about this code alone got an offered yes."""
    call_uuid, call_input = call
    if not call_uuid or row.get("sourceToolAssistantUUID") != call_uuid or row.get("entrypoint") != "cli":
        return None
    if row.get("isSidechain") or row.get("isMeta"):
        return None
    asked = [q for q in _questions(call_input) if code in str(q.get("question", ""))]
    if len(asked) != 1 or asked[0].get("multiSelect"):
        return None
    question = str(asked[0]["question"])
    if set(CODE_RE.findall(question)) != {code}:
        return None
    answer = _dict(_dict(row.get("toolUseResult")).get("answers")).get(question)
    options = asked[0].get("options")
    offered = [o.get("label") for o in options if isinstance(o, dict)] if isinstance(options, list) else []
    if not isinstance(answer, str) or answer not in offered or not re.match(r"(?i)(approve|yes)\b", answer):
        return None
    return question, answer


def _answer(row: dict[str, Any], kind: str, question: str, answer: str) -> Answer | None:
    try:
        when = dt.datetime.fromisoformat(str(row.get("timestamp", "")).replace("Z", "+00:00")).astimezone()
    except ValueError:
        return None
    return Answer(when.strftime("%Y-%m-%d"), when.strftime("%H:%M:%S"), kind,
                  str(row.get("sessionId", "")), question, answer)


def _read_rows(path: Path) -> list[dict[str, Any]]:
    rows = []
    for line in path.read_text(encoding="utf-8", errors="replace").splitlines():
        try:
            row = json.loads(line)
        except (ValueError, RecursionError):
            continue
        if isinstance(row, dict):
            rows.append(row)
    return rows


def _decide(rows: list[dict[str, Any]], code: str) -> tuple[str, Answer | None] | None:
    """Return the time of the newest question with the code, and its yes if it got one."""
    asked_at: str | None = None
    yes: Answer | None = None
    codes: set[str] = set()
    question = ""
    calls: dict[str, tuple[str, Any]] = {}
    for row in rows:
        content = _dict(row.get("message")).get("content")
        blocks = [b for b in content if isinstance(b, dict)] if isinstance(content, list) else []
        if row.get("type") == "assistant":
            if row.get("isSidechain") or row.get("isMeta"):
                continue
            text = _text(content)
            found = set(CODE_RE.findall(text))
            codes |= found
            asked = code in found
            if asked:
                question = text
            for block in blocks:
                if block.get("type") == "tool_use" and block.get("name") == "AskUserQuestion":
                    calls[str(block.get("id", ""))] = (str(row.get("uuid", "")), block.get("input"))
                    asked = asked or any(code in str(q.get("question", "")) for q in _questions(block.get("input")))
            if asked:
                asked_at, yes = str(row.get("timestamp", "")), None
            continue
        results = [b for b in blocks if b.get("type") == "tool_result"]
        call = calls.get(str(results[0].get("tool_use_id", ""))) if row.get("type") == "user" and len(results) == 1 else None
        if call:
            window = _window_yes(row, call, code)
            if window:
                yes = _answer(row, "window", *window)
            codes.clear()
            continue
        words = _operator_text(row)
        if words is None:
            continue
        if codes == {code}:
            yes = _answer(row, "chat", question, words) if _plain_yes(words) else None
        codes.clear()
    return None if asked_at is None else (asked_at, yes)


def find(code: str, projects_dir: str | Path) -> Answer | None:
    """Return the operator's plain yes to the newest question that shows this code, or None."""
    if not CODE_RE.fullmatch(code):
        return None
    oldest = dt.datetime.now().timestamp() - LOG_DAYS * 86400
    newest: tuple[str, Answer | None] | None = None
    for path in Path(projects_dir).glob("**/*.jsonl"):
        try:
            if path.stat().st_mtime < oldest or code.encode() not in path.read_bytes():
                continue
            decision = _decide(_read_rows(path), code)
        except OSError:
            continue
        if decision is None:
            continue
        if newest is None or decision[0] > newest[0] or (decision[0] == newest[0] and decision[1] is None):
            newest = decision
    return newest[1] if newest else None
