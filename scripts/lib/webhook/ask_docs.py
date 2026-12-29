"""Read-only Slack Q&A over a bounded, redacted documentation corpus."""

import logging
import os
import re
import subprocess
from urllib.parse import quote
from pathlib import Path

from hermes import prior_art
from webhook import agent
from webhook.redact import scrub_credentials
from webhook import bug_count

LOGGER = logging.getLogger(__name__)
REPO_ROOT = prior_art.REPO_ROOT
RETURNABLE_DIRS = ("docs/bugs/", "docs/issues/", "docs/plans/", "docs/retro/")
ASK_DOCS_MIN_SCORE = float(os.environ.get("K3DM_ASK_DOCS_MIN_SCORE", "0.60"))
RECENT_POOL = 50
MAX_EXCERPT_CHARS = 600
MAX_REPLY_CHARS = 3000
COUNT_SOURCES = "Sources: the bug docs linked above"
TRUNCATION_MARKER = "…(truncated; name a release to see the full list)"
MAX_FAILURE_METADATA_CHARS = 1200
_LINK_REF_CACHE = None
_IP_RE = re.compile(r"\b(?:\d{1,3}\.){3}\d{1,3}\b")
_PHONE_RE = re.compile(
    r"(?<!\w)(?!\d{4}-\d{2}-\d{2}\b)(?:\+?\d[\d .()\-]{7,}\d)(?!\w)"
)
_DOC_DATE_RE = re.compile(r"^(\d{4}-\d{2}-\d{2})-")
_FILED_DATE_RE = re.compile(r"\*\*Filed:\*\*\s+(\d{4}-\d{2}-\d{2})")
_KIND_DIRS = (
    (re.compile(r"\bbugs?\b", re.IGNORECASE), "docs/bugs/"),
    (re.compile(r"\bissues?\b", re.IGNORECASE), "docs/issues/"),
    (re.compile(r"\b(?:plans?|specs?)\b", re.IGNORECASE), "docs/plans/"),
    (re.compile(r"\b(?:retros?|retrospectives?)\b", re.IGNORECASE), "docs/retro/"),
)
_DONE_INTENT_RE = re.compile(r"\b(?:fixed|resolved|closed|verified|done)\b", re.IGNORECASE)
_STATUS_RE = re.compile(r"^\*\*Status:\*\*\s*(.*)$")
_DONE_STATUS_RE = re.compile(
    r"^(?:FIXED|VERIFIED|LIVE-VERIFIED|RESOLVED|CLOSED|DONE)\b", re.IGNORECASE
)
_RECENT_INTENT_RE = re.compile(
    r"\b(?:recent|recently|latest|newest|last week|this week|today|yesterday|lately|new)\b",
    re.IGNORECASE,
)


class AskDocsResult(str):
    """String-compatible answer carrying a safe terminal outcome."""

    def __new__(cls, text, *, status="success", metadata=None):
        result = super().__new__(cls, text)
        result.status = status
        result.metadata = metadata or {}
        return result


def _scrub(text):
    text = scrub_credentials(text)
    text = _IP_RE.sub("[REDACTED IP]", text)
    return _PHONE_RE.sub("[REDACTED PHONE]", text)


def _allowed_path(path):
    normalized = str(path).replace("\\", "/")
    if not any(normalized.startswith(directory) for directory in RETURNABLE_DIRS):
        return False
    candidate = (REPO_ROOT / normalized).resolve()
    return any(candidate.is_relative_to((REPO_ROOT / directory).resolve()) for directory in RETURNABLE_DIRS)


def _link_ref():
    override = os.environ.get("K3DM_ASK_DOCS_LINK_REF")
    if override:
        return override
    global _LINK_REF_CACHE
    if _LINK_REF_CACHE is None:
        try:
            result = subprocess.run(
                ["git", "-C", str(REPO_ROOT), "rev-parse", "--abbrev-ref", "HEAD"],
                capture_output=True,
                text=True,
                timeout=5,
                check=False,
            )
            ref = result.stdout.strip()
        except (OSError, subprocess.SubprocessError):
            ref = ""
        _LINK_REF_CACHE = ref if ref and ref != "HEAD" else "main"
    return _LINK_REF_CACHE


def _doc_link(path):
    path = str(path)
    if any(character in path for character in ("<", ">", "|", "\n")):
        return path
    repo_url = os.environ.get(
        "K3DM_ASK_DOCS_REPO_URL", "https://github.com/wilddog64/k3d-manager"
    ).rstrip("/")
    return f"<{repo_url}/blob/{quote(_link_ref(), safe='/')}/{quote(path, safe='/')}|{path}>"


def _doc_date(path):
    try:
        if not _allowed_path(path):
            return None
        name = Path(path).name
        match = _DOC_DATE_RE.match(name)
        if match:
            return match.group(1)
        file_path = REPO_ROOT / path
        if not file_path.is_file():
            return None
        for line in file_path.read_text(errors="replace").splitlines()[:40]:
            match = _FILED_DATE_RE.search(line)
            if match:
                return match.group(1)
    except (OSError, TypeError, ValueError):
        return None
    return None


def _wants_recent(question):
    return bool(_RECENT_INTENT_RE.search(question or ""))


def _recent_docs(question, limit):
    directories = [directory for pattern, directory in _KIND_DIRS if pattern.search(question or "")]
    if not directories:
        return []
    done_intent = _DONE_INTENT_RE.search(question or "")
    candidates = []
    for directory in directories:
        try:
            files = (REPO_ROOT / directory).glob("*.md")
            for file_path in files:
                path = file_path.relative_to(REPO_ROOT).as_posix()
                date = _doc_date(path)
                if not _allowed_path(path) or date is None:
                    continue
                try:
                    lines = file_path.read_text(errors="replace").splitlines()
                except OSError:
                    continue
                if done_intent:
                    status = next((_STATUS_RE.match(line) for line in lines[:40] if _STATUS_RE.match(line)), None)
                    if status is None or not _DONE_STATUS_RE.match(status.group(1)):
                        continue
                title = next((line[2:].strip() for line in lines if line.startswith("# ")), None)
                if title is None:
                    title = file_path.stem
                if title.startswith("Bug: "):
                    title = title[5:]
                candidates.append((date, path, title))
        except OSError:
            continue
    candidates.sort(key=lambda candidate: (candidate[0], candidate[1]), reverse=True)
    return [(None, path, title) for _date, path, title in candidates[:limit]]


def _excerpt(path, title, metadata=None):
    file_path = REPO_ROOT / path
    if not file_path.is_file():
        return None
    try:
        text = file_path.read_text(errors="replace")[:MAX_EXCERPT_CHARS]
    except OSError:
        return None
    date = _doc_date(path)
    date_line = f"\nDate: {date}" if date else ""
    meta_line = ""
    if str(path).startswith("docs/bugs/") and metadata:
        priority, state = metadata
        meta_line = f"\nPriority: {priority} · State: {state}"
    return f"Title: {_scrub(title)}{date_line}{meta_line}\n{_scrub(text)}"


def _sources(results):
    source_meta = {}
    kept = []
    excerpts = []
    candidates = [(score, path, title) for score, path, title in results
                  if (score is None or score >= ASK_DOCS_MIN_SCORE) and _allowed_path(path)]
    bug_paths = [path for _score, path, _title in candidates if str(path).startswith("docs/bugs/")]
    metadata_by_path = {}
    if bug_paths:
        try:
            metadata_by_path = prior_art.fetch_doc_meta(bug_paths)
        except Exception:
            metadata_by_path = {}
    for _score, path, title in candidates:
        metadata = metadata_by_path.get(path, {})
        excerpt = _excerpt(path, title, metadata)
        if excerpt is None:
            continue
        kept.append(path)
        if metadata:
            source_meta[path] = metadata
        excerpts.append(excerpt)
    return kept, excerpts, source_meta


def _reply(prose, paths, *, scrub_prose=True, status="success", metadata=None, source_meta=None,
           truncation_marker=TRUNCATION_MARKER, intent_line=None, count_sources=False):
    def source_line(path):
        suffix = ""
        if str(path).startswith("docs/bugs/") and source_meta and path in source_meta:
            priority, state = source_meta[path]
            suffix = f" [{priority} · {state}]"
        return _doc_link(path) + suffix
    source_lines = "Sources: none" if not paths else "Sources:\n" + "\n".join(source_line(path) for path in paths)
    if not prose:
        prose = "Could not summarise — read the sources directly."
    if scrub_prose:
        prose = _scrub(prose)
        prose = re.sub(r"\*\*(\S(?:.*?\S)?)\*\*", r"*\1*", prose)
    if intent_line:
        prose = intent_line + "\n\n" + prose
    available = MAX_REPLY_CHARS - len(COUNT_SOURCES if count_sources else source_lines) - 2
    if available < 0:
        available = 0
    if len(prose) > available:
        prefix = f"{intent_line}\n\n" if intent_line else ""
        body = prose[len(prefix):] if prefix else prose
        content_limit = max(0, available - len(prefix) - len(truncation_marker) - 1)
        newline = body.rfind("\n", 0, content_limit + 1)
        if newline >= 0:
            body = body[:newline].rstrip()
        else:
            in_link = False
            boundary = -1
            for index, character in enumerate(body[:content_limit + 1]):
                if character == "<":
                    in_link = True
                elif character == ">":
                    in_link = False
                elif character.isspace() and not in_link:
                    boundary = index
            body = body[:boundary].rstrip() if boundary >= 0 else ""
        prose = prefix + (f"{body}\n{truncation_marker}" if body else truncation_marker)
    if count_sources:
        source_lines = COUNT_SOURCES if re.search(r"<[^<>|\s]+\|docs/bugs/[^<>|]+>", prose) else "Sources: none"
    return AskDocsResult(
        prose + "\n\n" + source_lines,
        status=status,
        metadata=metadata,
    )


def answer(question, *, retrieve=prior_art.search, model=agent._call_gemini, k=5, summarise=True):
    """Answer from retrieved documentation, always retaining a verifiable source list."""
    question = agent._sanitize_question(question or "")
    if not question:
        return _reply("Question rejected — too long or contains disallowed patterns.", [])
    resolved = bug_count.resolve(question, model=model if summarise else None)
    if resolved is not None:
        query, source = resolved
        marker = TRUNCATION_MARKER
        if query.release != "*":
            marker = '…(truncated; add a priority, e.g. "P2 bugs in v1.43.5", to narrow it)'
        prose = bug_count.reply(query)
        if source == "model":
            prose = f"{bug_count.interpretation(query)}\n\n{prose}"
        return _reply(prose, [], scrub_prose=False, truncation_marker=marker, count_sources=True)
    intent_line = _unreadable_bug_count_line(question)
    recent = _wants_recent(question)
    try:
        results = _recent_docs(question, k) if recent else []
        date_selected = bool(results)
        if not date_selected:
            results = retrieve(question, k=RECENT_POOL if recent else k)
    except Exception as exc:
        LOGGER.warning("ask-docs retrieval unavailable: %s", type(exc).__name__)
        return _reply("No matching documents — document search is unavailable right now.", [], intent_line=intent_line)
    if recent and not date_selected:
        kept = [result for result in results
                if result[0] >= ASK_DOCS_MIN_SCORE and _allowed_path(result[1])]
        dated = [result for result in kept if _doc_date(result[1])]
        undated = [result for result in kept if not _doc_date(result[1])]
        dated.sort(key=lambda result: _doc_date(result[1]), reverse=True)
        undated.sort(key=lambda result: result[0], reverse=True)
        results = (dated + undated)[:k]
    paths, excerpts, source_meta = _sources(results)
    if not excerpts:
        return _reply("No matching documents for that question.", [], intent_line=intent_line)
    if not summarise:
        lines = ["Top matching documents:"]
        lines.extend(f"{_doc_date(path) if score is None else f'{score:.2f}'}  {_doc_date(path) or '-'}  {_doc_link(path)} — {_scrub(title)}" for score, path, title in results
                     if (score is None or score >= ASK_DOCS_MIN_SCORE) and _allowed_path(path)
                     and path in paths)
        return _reply("\n".join(lines), paths, scrub_prose=False, source_meta=source_meta, intent_line=intent_line)
    recent_note = (
        "The user asked for recent items; these are the newest matching documents, newest first. "
        "List each with its date and one-line summary. Do not say there are no newer items — only "
        "these were provided.\n\n" if date_selected else
        "The user asked for recent items; excerpts are ordered newest first — lead with the newest "
        "and state each item's date.\n\n" if recent else ""
    )
    prompt = (
        "Answer the question only from the documentation excerpts below. If they do not contain "
        "the answer, say so plainly. Do not invent facts or use tools.\n\n"
        f"{recent_note}Question: {question}\n\n" + "\n\n---\n\n".join(excerpts)
    )
    try:
        prose = model(prompt)
    except Exception as exc:
        LOGGER.warning("ask-docs model unavailable: %s", type(exc).__name__)
        return _reply(
            f"Could not summarise — model error: {type(exc).__name__}",
            paths,
            status="failed",
            source_meta=source_meta,
            intent_line=intent_line,
            metadata={
                "status": "failed",
                "failure_class": "summary_model_exception",
                "error_category": type(exc).__name__,
            },
        )
    metadata = getattr(prose, "metadata", {})
    if not prose:
        return _reply(
            "Could not summarise — model returned no output",
            paths,
            status="failed",
            source_meta=source_meta,
            intent_line=intent_line,
            metadata={
                "status": "failed",
                "failure_class": "summary_model_empty",
            },
        )
    if isinstance(prose, str) and prose.startswith("AI analysis unavailable"):
        return _reply(
            prose,
            paths,
            status="failed",
            source_meta=source_meta,
            intent_line=intent_line,
            metadata=metadata,
        )
    return _reply(prose, paths, metadata=metadata, source_meta=source_meta, intent_line=intent_line)


def _unreadable_bug_count_line(question):
    question = question or ""
    if bug_count.match(question) is not None:
        return None
    return bug_count._COUNT_INTENT_LINE if bug_count.asks_for_number(question) else None
