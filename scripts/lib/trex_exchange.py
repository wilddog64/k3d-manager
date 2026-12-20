"""Read short, scrubbed exchanges from a dispatch run folder."""
import json
import os
import re
import stat
import time

from chat_questions import clean
from trex_error_lines import _plain_part, clean_log

_MAX_FILE = 1024 * 1024
_PROMPT = re.compile(r"^prompt-([1-9][0-9]{0,2})\.md$")
_FENCE = re.compile(r"^\s*(`{3,}|~{3,})")


def _open_file(directory, name):
    fd = os.open(name, os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK, dir_fd=directory)
    try:
        info = os.fstat(fd)
        if not stat.S_ISREG(info.st_mode) or info.st_size > _MAX_FILE:
            raise ValueError("unreadable")
        chunks = []
        size = 0
        while True:
            chunk = os.read(fd, min(65536, _MAX_FILE + 1 - size))
            if not chunk:
                break
            chunks.append(chunk)
            size += len(chunk)
            if size > _MAX_FILE:
                raise ValueError("unreadable")
        return b"".join(chunks).decode("utf-8", errors="replace"), int(info.st_mtime)
    finally:
        os.close(fd)


def _spec_title(root, version, slug, version_fd, run_fd):
    try:
        text, _ = _open_file(run_fd, "spec.md")
        title = _title(text)
        if title:
            return title, False
    except FileNotFoundError:
        pass
    except (OSError, ValueError):
        return "unknown", True
    try:
        spec, _ = _open_file(run_fd, "spec")
        path = spec.strip()
        parts = path.split("/")
        if (path.startswith("/") or ".." in parts or len(parts) != 3 or
                parts[0] != "docs" or parts[1] not in ("plans", "bugs") or not _plain_part(parts[2])):
            return "unknown", True
        base = os.open(slug, os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW, dir_fd=version_fd)
        try:
            docs = os.open("docs", os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW, dir_fd=base)
            try:
                section = os.open(parts[1], os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW, dir_fd=docs)
                try:
                    body, _ = _open_file(section, parts[2])
                finally:
                    os.close(section)
            finally:
                os.close(docs)
        finally:
            os.close(base)
        title = _title(body)
        fallback = parts[2][:-3] if parts[2].endswith(".md") else parts[2]
        return title or fallback, False
    except (OSError, ValueError, TypeError):
        return "unknown", True


def _title(text):
    return next((line[2:].strip() for line in text.splitlines() if line.startswith("# ") and line[2:].strip()), None)


def opening(text, cap=240):
    text = clean_log(text)
    lines = text.splitlines()
    kept, first_heading, first_bold, fence = [], None, None, None
    for line in lines:
        stripped = line.strip()
        if fence:
            if stripped.startswith(fence[0] * fence[1]) and not stripped.lstrip(fence[0]).strip():
                fence = None
            continue
        marker = _FENCE.match(line)
        if marker:
            fence = (marker.group(1)[0], len(marker.group(1)))
            kept.append(None)
            continue
        if line.startswith("#"):
            if first_heading is None:
                first_heading = re.sub(r"^#+\s*", "", line).strip()
            kept.append(None)
            continue
        if re.fullmatch(r"\s*(?:[-=*]|_){3,}\s*", line):
            kept.append(None)
            continue
        bold = re.fullmatch(r"\s*\*\*(.+)\*\*:?\s*", line)
        if bold:
            if first_bold is None:
                first_bold = bold.group(1).strip()
            kept.append(None)
            continue
        kept.append(line)
    paragraph = []
    started = False
    for line in kept:
        if line is None or not line.strip():
            if started:
                break
            continue
        started = True
        paragraph.append(line)
    value = " ".join(paragraph).strip() or (first_heading or first_bold or "")
    value = re.sub(r"\[([^\]]+)\]\((?:[^()]|\([^()]*\))*\)", r"\1", value)
    value = re.sub(r"\*\*|`", "", value)
    value = re.sub(r"^\s*(?:[-*+]\s+|\d+[.)]\s+)", "", value)
    value = clean_log(value)
    value = clean(value, None)
    if len(value) <= cap:
        return value
    cut = value.rfind(" ", 0, cap)
    return (value[:cut] if cut > 0 else value[:cap - 1]) + "…"


def _agent_text(run_fd, agent, number):
    suffix = "" if number == 1 else f"-{number}"
    name = "last-message" + suffix + ".md" if agent == "codex" else "agy" + suffix + ".log"
    try:
        raw, ts = _open_file(run_fd, name)
    except FileNotFoundError:
        return None, None, False
    except (OSError, ValueError):
        return None, None, True
    if agent == "agy":
        try:
            parsed = json.loads(raw)
        except (ValueError, TypeError):
            parsed = None
            for line in reversed(raw.splitlines()):
                try:
                    parsed = json.loads(line)
                    break
                except (ValueError, TypeError):
                    continue
        if not isinstance(parsed, dict) or not isinstance(parsed.get("response"), str):
            return None, None, False
        raw = parsed["response"]
    value = opening(raw)
    return (value or None), ts, False


def read_exchange(worktree_root, version, slug, agent, exited):
    if not _plain_part(version) or not _plain_part(slug) or agent not in ("codex", "agy"):
        return None
    root_fd = version_fd = run_fd = None
    try:
        flags = os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW
        root_fd = os.open(os.fspath(worktree_root), flags)
        version_fd = os.open(version, flags, dir_fd=root_fd)
        run_fd = os.open(slug + ".run", flags, dir_fd=version_fd)
        prompts = {}
        try:
            _, ts = _open_file(run_fd, "prompt.md")
            prompts[1] = (ts, False)
        except FileNotFoundError:
            pass
        except (OSError, ValueError):
            prompts[1] = (None, True)
        for name in os.listdir(run_fd):
            match = _PROMPT.fullmatch(name)
            if match:
                number = int(match.group(1))
                if number < 2:
                    continue
                try:
                    _, ts = _open_file(run_fd, name)
                    prompts[number] = (ts, False)
                except (OSError, ValueError):
                    prompts[number] = (None, True)
        if not prompts:
            return None
        result = []
        selected = sorted(prompts)[-3:]
        for number in selected:
            title = None
            if prompts[number][1]:
                claude_text, refused = None, True
            elif number == 1:
                title, refused = _spec_title(worktree_root, version, slug, version_fd, run_fd)
                claude_text = None if refused else opening(title)
            else:
                raw, _ = _open_file(run_fd, f"prompt-{number}.md")
                claude_text, refused = opening(raw), False
            claude_state = "unknown" if refused else "ok" if claude_text else "none"
            prompt_ts = prompts[number][0]
            result.append({"round": number, "who": "claude", "state": claude_state,
                           "text": claude_text or None, "ts": prompt_ts if claude_text else None})
            answer, answer_ts, refused = _agent_text(run_fd, agent, number)
            state = "ok" if answer else "unknown" if refused else "working" if number == max(selected) and not exited else "none"
            result.append({"round": number, "who": "agent", "state": state, "text": answer if state == "ok" else None,
                           "ts": answer_ts if state == "ok" else None})
        return result
    except (OSError, ValueError, TypeError):
        return None
    finally:
        for fd in (run_fd, version_fd, root_fd):
            if fd is not None:
                try:
                    os.close(fd)
                except OSError:
                    pass


def exchanges(rows, worktree_root, limit=2.0, now=time.monotonic):
    started = now()
    result = []
    for row in rows:
        if now() - started >= limit:
            result.append(None)
            continue
        try:
            result.append(read_exchange(worktree_root, row.get("version"), row.get("slug"), row.get("agent"),
                                        row.get("exited") is True or row.get("last_event") == "land_refused"))
        except Exception:
            result.append(None)
    return result
