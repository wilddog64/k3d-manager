"""Rules that find a secret variable in a program argument. Text only: no git, no files."""
from __future__ import annotations

import hashlib
import re
from dataclasses import dataclass

_SAFE_END = (
    r"(?i:_path|(?<!api)(?<!access)(?<!private)(?<!signing)(?<!encryption)(?<!secret)_key|_name|_names|_ns|_namespace|_policy|_file|_count|_dir|_hash|_mount|tokens)"
)
_SECRET_WORD = r"(?i:pass|pw|secret|token|jwt|cred|bcrypt|api_key|private_key|signing_key|encryption_key)"
_NAME = (
    rf"(?!\w*{_SAFE_END}(?!\w))(?!(?i:old)?(?i:pwd)(?!\w))(?=[A-Za-z_])"
    rf"(?:\w*{_SECRET_WORD}\w*|\w*(?i:_sk|_pat)(?!\w))"
)
SECRET = rf"\$+[({{]?{_NAME}"

_OPEN = r'"(?:\\.|[^"\\])*?'
_CLOSED = r'"(?:\\.|[^"\\])*"|\'[^\']*\''
# One shell word up to a point inside it: quoted parts may touch each other, as in '{"p":"'"$pw"'"}'.
_WORD = rf'(?:\\"[^"]*?|(?:\\.|{_CLOSED}|[^\s"\'\\<>|;&])*?(?:{_OPEN})?)'
_SECRET_ARG = _WORD + SECRET
_NOT_A_FILE = r'(?!["\']?@)'

# An assignment before the one that matters: A=b, A="b c" or "A=b c".
_ASSIGN = rf'(?:"\w+=(?:\\.|[^"\\])*"|\'\w+=[^\']*\'|\w+=(?:\\.|{_CLOSED}|[^\s"\'\\])*)'


def _after(tool: str) -> str:
    """The tool and the text up to an argument; stops at the next use of the tool, so a long line stays fast."""
    return rf"{tool}(?:(?!{tool}).)*?"


_CURL = _after(r"curl\b")

RULES = {
    "curl-header": rf"(?:(?<![\w-])-[A-Za-z]*?H|--header)[ =]*{_NOT_A_FILE}{_SECRET_ARG}",
    "curl-user": rf"{_CURL}\s(?:-[A-Za-z]*?u|--user)[ =]*{_SECRET_ARG}",
    "curl-data": (
        rf"{_CURL}\s-[A-Za-z]*?d[ =]*{_NOT_A_FILE}{_SECRET_ARG}"
        rf"|\s--(?:json|data(?:-raw|-binary|-ascii)?)[ =]+{_NOT_A_FILE}{_SECRET_ARG}"
        rf"|\s--data-urlencode[ =]+(?![\"']?[\w.-]*@){_SECRET_ARG}"
    ),
    "keychain-write": _after(r"\bsecurity\s+add-[\w-]+-password\b") + rf"\s-w[ =]*{_WORD}\$",
    "option": (
        r"\s--?(?:password|passwd|token|secret|client-secret|api-key|bind-password)(?:=|\s+)"
        + _SECRET_ARG
    ),
    "literal": (
        rf"--from-literal[= ]+[\"']?(?=[^\s=]*=)(?:[\w.-]*[.-])?(?:{_NAME}|\$?\{{?key\}}?)(?:[.-][\w.-]*)?={_WORD}\$"
        rf"|--from-literal[= ]+{_SECRET_ARG}"
    ),
    "vault-put": _after(r"\bvault\s+(?:kv\s+(?:put|patch)|write|login)\b") + rf"(?<![<\s])\s+{_SECRET_ARG}",
    "vault-heredoc": r"<<-?\s*[\\\"']*\w+[\\\"']*\s*\|[^|]*?\bvault\s+(?:kv\s+(?:put|patch)|write)\b",
    "jq-arg": rf"--arg(?:json)?\s+(?:[\"']?{_NAME}[\"']?\s+{_WORD}\$|[\w\"'-]+\s+{_SECRET_ARG})",
    "slack-url": r"(?:curl\b(?:(?!curl\b).)*?\"\$\{?slack_url\}?\"|grep\b(?:(?!grep\b).)*?\"\$\{?slack_url\}?\")",
    "pagerduty-payload": r"\s-d[ =]+\"\$\{?_PD_PAYLOAD\}?\"",
    "ldap-password": (
        _after(r"\bldap(?:search|add|modify|passwd|whoami|delete)\b") + rf"\s-[ws]\s*{_SECRET_ARG}"
    ),
    "env-arg": (
        rf"(?:^|[\s;|&(])env\s+(?:-\S+\s+(?:\w+\s+)?|{_ASSIGN}\s+)*"
        rf"(?:\w+={_SECRET_ARG}|\"\w+=(?:\\.|[^\"\\])*?{SECRET})"
    ),
    "patch": rf"\bkubectl\b(?:(?!\bkubectl\b)[^|;&])*?\s(?:-p|--patch)[= ]+{_SECRET_ARG}",
    "sed": rf"\bsed\s(?:{_CLOSED}|(?!\bsed\s)[^|;\"'])*?{_OPEN}{SECRET}",
    "sql": _after(r"\bpsql\b") + rf"\s(?:-c|--command)[= ]*{_SECRET_ARG}",
    "shell-arg": (
        rf"(?:\b(?:ba|z)?sh\s+-l?c|\bpython3?\s+(?:-\w+\s+)*?-\w*c)\s+(?:{_CLOSED})"
        rf"(?:\s+(?!(?:ba|z)?sh\s+-|python3?\s+-)[^\s|;&<>]+)*?\s+[^\s|;&<>]*?{SECRET}"
    ),
}
_COMPILED = {rule: re.compile(pattern) for rule, pattern in RULES.items()}


@dataclass(frozen=True)
class Finding:
    path: str
    line: int
    rule: str
    fingerprint: str


def fingerprint(rule: str, path: str, command: str) -> str:
    text = re.sub(r"\s+", " ", command).strip()
    return hashlib.sha256(f"{rule}\0{path}\0{text}".encode()).hexdigest()[:12]


def _commands(text: str):
    """Yield (first line number, command); a backslash continues a line, but not a comment."""
    parts: list[str] = []
    start = 0
    for number, line in enumerate(text.split("\n"), 1):
        if not parts:
            if line.lstrip().startswith("#"):
                continue
            start = number
        if line.rstrip().endswith("\\"):
            parts.append(line.rstrip()[:-1])
            continue
        parts.append(line)
        yield start, " ".join(parts)
        parts = []
    if parts:
        yield start, " ".join(parts)


def scan_text(path: str, text: str) -> list[Finding]:
    return [
        Finding(path, number, rule, fingerprint(rule, path, command))
        for number, command in _commands(text)
        for rule, pattern in _COMPILED.items()
        for _ in pattern.finditer(command)
    ]
