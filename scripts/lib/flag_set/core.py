"""Validate and atomically edit a flag's default variant."""
import copy
import json
import os
from pathlib import Path
import re
import shlex
import shutil
import tempfile

FLAG_FILE = "scripts/etc/feature-flags/flags.flagd.json"


class FlagSetError(Exception):
    """A safe-to-display refusal."""


class Change:
    def __init__(self, flag, old, new, reason, path):
        self.flag, self.old, self.new, self.reason, self.path = flag, old, new, reason, path


def validate_reason(reason):
    if reason is None or any(not c.isprintable() for c in reason):
        raise FlagSetError("invalid reason")
    reason = reason.strip()
    if not reason or len(reason) > 200:
        raise FlagSetError("invalid reason")
    return reason


def validate_name(kind, value):
    if not isinstance(value, str) or not re.fullmatch(r"[A-Za-z0-9][A-Za-z0-9._-]*", value):
        raise FlagSetError(f"invalid {kind}")
    return value


def set_default_variant(repo_root, flag, variant, reason):
    flag = validate_name("flag", flag)
    variant = validate_name("variant", variant)
    reason = validate_reason(reason)
    path = Path(repo_root) / FLAG_FILE
    try:
        with path.open(encoding="utf-8", newline="") as handle:
            text = handle.read()
        doc = json.loads(text)
    except (OSError, UnicodeError, ValueError):
        raise FlagSetError("cannot read valid flag file") from None
    flags = doc.get("flags") if isinstance(doc, dict) else None
    if not isinstance(flags, dict):
        raise FlagSetError("invalid flags object")
    if flag not in flags:
        raise FlagSetError("unknown flag")
    entry = flags[flag]
    variants = entry.get("variants") if isinstance(entry, dict) else None
    if not isinstance(variants, dict) or variant not in variants:
        raise FlagSetError("unknown variant")
    old = entry.get("defaultVariant")
    if not isinstance(old, str):
        raise FlagSetError("invalid defaultVariant")
    if old == variant:
        raise FlagSetError("already set")
    matches = list(re.finditer(r'"' + re.escape(flag) + r'"\s*:\s*\{', text))
    if len(matches) != 1:
        raise FlagSetError("internal check failed; file unchanged")
    pattern = re.compile(r'("defaultVariant"\s*:\s*")' + re.escape(old) + r'(")')
    match = pattern.search(text, matches[0].end())
    if not match:
        raise FlagSetError("internal check failed; file unchanged")
    updated = text[:match.start()] + pattern.sub(
        lambda found: found.group(1) + variant + found.group(2),
        text[match.start():match.end()], count=1) + text[match.end():]
    expected = copy.deepcopy(doc)
    expected["flags"][flag]["defaultVariant"] = variant
    before, after = text.splitlines(keepends=True), updated.splitlines(keepends=True)
    try:
        valid = json.loads(updated) == expected
    except ValueError:
        valid = False
    if not valid or len(before) != len(after) or sum(a != b for a, b in zip(before, after)) != 1:
        raise FlagSetError("internal check failed; file unchanged")
    temp = None
    try:
        with tempfile.NamedTemporaryFile(mode="w", encoding="utf-8", newline="", dir=path.parent, delete=False) as handle:
            temp = handle.name
            handle.write(updated)
        shutil.copymode(path, temp)
        os.replace(temp, path)
    except OSError:
        raise FlagSetError("cannot write flag file") from None
    finally:
        if temp is not None and os.path.exists(temp):
            os.unlink(temp)
    return Change(flag, old, variant, reason, FLAG_FILE)


def render_commit(change):
    subject = f"flags: set {change.flag} to {change.new}"
    body = f"Flag: {change.flag}\nOld-Variant: {change.old}\nNew-Variant: {change.new}\nReason: {change.reason}"
    return ("Edited the file only. Review the diff, then run the commit below (nothing was committed or pushed):\n\n"
            f"git add {shlex.quote(str(change.path))}\n"
            f"git commit -m {shlex.quote(subject)} -m {shlex.quote(body)}")
