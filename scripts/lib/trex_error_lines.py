"""Extract a small, scrubbed failure hint from CI output."""
import os
import re
import stat
import unicodedata
from collections import Counter

from chat_questions import clean
from webhook.redact import scrub_credentials, tildify_home

_TIME = re.compile(r"^\d{4}-\d\d-\d\dT\d\d:\d\d:\d\d(?:\.\d+)?Z ?")
_CSI = re.compile(r"(?:\x1b\[|\x9b)[0-?]*[ -/]*[@-~]")
_OSC = re.compile(r"\x1b\][^\n\x07\x1b]*(?:\x07|\x1b\\)?")
_ESC = re.compile(r"\x1b(?:[ -/]*[@-~])?")
_KEY_BEGIN = re.compile(r"-----BEGIN [A-Z ]*PRIVATE KEY-----.*?(?:-----END [A-Z ]*PRIVATE KEY-----|\Z)", re.S)


def clean_log(text):
    text = str(text).replace("\ufeff", "")
    text = _OSC.sub("", text)
    text = _CSI.sub("", text)
    text = _ESC.sub("", text)
    chars = []
    for char in text:
        category = unicodedata.category(char)
        if category in ("Cc", "Cf", "Cs", "Co") and char not in "\n\t":
            continue
        chars.append("\n" if category in ("Zl", "Zp") else char)
    text = "".join(chars)
    text = "\n".join(_TIME.sub("", line) for line in text.split("\n"))
    text = _KEY_BEGIN.sub("***REDACTED***", text)
    return tildify_home(scrub_credentials(text))


_PLAIN_PART = re.compile(r"^[A-Za-z0-9._-]+$")
_MAX_LOG = 5 * 1024 * 1024


def _plain_part(value):
    return (isinstance(value, str) and _PLAIN_PART.fullmatch(value) is not None and
            value not in (".", ".."))


def read_land_log(worktree_root, version, slug, reason, validation):
    """Read a bounded landing log using only no-follow directory-relative opens."""
    if not _plain_part(version) or not _plain_part(slug):
        return None
    if reason == "fast-gate":
        name = "land-fast-gate.log"
    elif reason == "tests":
        folder = os.path.join(os.fspath(worktree_root), version, slug + ".run")
        prefix = folder + "/"
        if not isinstance(validation, str) or not validation.startswith(prefix):
            return None
        name = validation[len(prefix):]
        if not _plain_part(name) or validation != prefix + name:
            return None
    else:
        return None

    directory_flags = os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW
    root_fd = version_fd = run_fd = file_fd = None
    try:
        root_fd = os.open(os.fspath(worktree_root), directory_flags)
        version_fd = os.open(version, directory_flags, dir_fd=root_fd)
        run_fd = os.open(slug + ".run", directory_flags, dir_fd=version_fd)
        file_fd = os.open(name, os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK, dir_fd=run_fd)
        metadata = os.fstat(file_fd)
        if not stat.S_ISREG(metadata.st_mode) or metadata.st_size > _MAX_LOG:
            return None
        chunks = []
        remaining = _MAX_LOG + 1
        while remaining:
            chunk = os.read(file_fd, min(65536, remaining))
            if not chunk:
                break
            chunks.append(chunk)
            remaining -= len(chunk)
        content = b"".join(chunks)
        if len(content) > _MAX_LOG:
            return None
        return content.decode("utf-8", errors="replace")
    except (OSError, ValueError, TypeError):
        return None
    finally:
        for descriptor in (file_fd, run_fd, version_fd, root_fd):
            if descriptor is not None:
                try:
                    os.close(descriptor)
                except OSError:
                    pass


def _grouped(groups, limit, recognised):
    groups = [[clean(line, 160) for line in group] for group in groups]
    flat = [line for group in groups for line in group]
    if limit <= 0:
        return {"lines": [], "recognised": recognised}
    if len(flat) <= limit:
        return {"lines": flat, "recognised": recognised}
    prefix = flat[:limit]
    heads = Counter(group[0] for group in groups)
    prefix_heads = Counter(line for line in prefix if line in heads)
    if all(prefix_heads[head] >= count for head, count in heads.items()):
        return {"lines": prefix, "recognised": recognised}
    visible = flat[:max(0, limit - 1)]
    visible_heads = Counter(line for line in visible if line in heads)
    missing = sum(max(0, count - visible_heads[head]) for head, count in heads.items())
    return {"lines": visible + [f"and {missing} more failures"], "recognised": recognised}


def pick(text, limit=6):
    lines = text.splitlines()
    failures = []
    index = 0
    while index < len(lines):
        line = lines[index]
        if re.match(r"^not ok(?:\s|$)", line):
            group = [line]
            for following in lines[index + 1:index + 3]:
                if not following.startswith("# "):
                    break
                group.append(following)
            failures.append(group)
        index += 1
    if failures:
        return _grouped(failures, limit, True)
    failed = [[line] for line in lines if line.startswith("FAILED ")]
    if failed:
        return _grouped(failed, limit, True)
    errors = [[line] for line in lines if line.startswith("E   ")]
    if errors:
        return _grouped(errors, limit, True)
    end = next((i for i, line in enumerate(lines) if line.startswith("##[error]")), len(lines))
    tail = [line for line in lines[:end] if line.strip()]
    return {"lines": [clean(line, 160) for line in tail[-limit:]] if limit > 0 else [], "recognised": False}
