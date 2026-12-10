"""Installed Claude skill names and invocation modes."""
import re
from pathlib import Path

NAME_RE = re.compile(r"^[a-z0-9][a-z0-9-]{0,63}$")


def installed(skills_dir):
    result = {}
    for path in Path(skills_dir).glob("*/SKILL.md"):
        name = path.parent.name
        if not NAME_RE.fullmatch(name):
            continue
        try:
            text = path.read_text(encoding="utf-8")
        except (OSError, UnicodeError):
            continue
        result[name] = "user-only" if re.search(
            r"(?m)^disable-model-invocation:\s*true\s*$", text) else "model"
    return result
