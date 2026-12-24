"""Scrub credential-shaped values from untrusted command output."""

import os
import re


SENSITIVE_KEY_WORDS = frozenset((
    "password", "passwd", "secret", "token", "api_key", "api-key", "credential",
))
_MARKER = "***REDACTED***"
_KEY_VALUE_RE = re.compile(
    r"(?i)\b([\w.-]*(?:password|passwd|secret|token|api[_-]?key|credential)s?)"
    r"(\"?)(\s*[:=]\s*)(?:\"([^\"]*)\"|'([^']*)'|((Bearer\s+)?\S+))"
)
_BEARER_RE = re.compile(r"(?i)\b(Bearer\s+)\S+")
_BASIC_RE = re.compile(r"(?i)\b(Basic\s+)\S+")
_JWT_RE = re.compile(r"\beyJ[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\b")
_URL_USERINFO_RE = re.compile(r"([A-Za-z][A-Za-z0-9+.-]*://[^/\s:@]*:)([^@\s]+)(@)")
_VAULT_RE = re.compile(r"\bhvs\.[A-Za-z0-9_-]+|\bs\.[A-Za-z0-9]{24,}")
_GITHUB_RE = re.compile(r"\bgh[pousr]_[A-Za-z0-9_]+|\bgithub_pat_[A-Za-z0-9_]+")
_STRIPE_RE = re.compile(r"\b(?:sk_(?:live|test)|rk_(?:live|test))_[A-Za-z0-9_]+")
_WEBHOOK_SECRET_RE = re.compile(r"\bwhsec_[A-Za-z0-9_]+")
_AWS_ACCESS_KEY_RE = re.compile(r"\b(?:AKIA|ASIA)[0-9A-Z]{16}\b")
_AWS_CREDENTIAL_RE = re.compile(
    r"(?i)(\baws_(?:secret_access_key|session_token)\s*[:=]\s*)(?:\"([^\"]*)\"|'([^']*)'|(\S+))"
)
_KUBECONFIG_DATA_RE = re.compile(r"(?im)^(\s*(?:client-key-data|client-certificate-data):\s*)\S+")
_SLACK_TOKEN_RE = re.compile(r"(?:xox[a-z](?:\.xox[a-z])?-|xapp-\d+-)[A-Za-z0-9%-]{6,}")
_SLACK_WEBHOOK_RE = re.compile(r"(?i)(hooks\.slack(?:-gov)?\.com(?::\d+)?(?:\\?/|%2F)+)(?:\\/|[^\s\"'<>|)\\])+")
_PEM_PRIVATE_KEY_RE = re.compile(r"-----BEGIN [A-Z ]*PRIVATE KEY-----.*?-----END [A-Z ]*PRIVATE KEY-----", re.S)
_ENV_HEADER_RE = re.compile(r"^(\s*)Environment:")
_ENV_ENTRY_RE = re.compile(r"^(\s*)([A-Za-z_][A-Za-z0-9_.-]*)(:\s*)(.*)$")
_SENSITIVE_ENV_NAME_RE = re.compile(r"(?i)(password|passwd|secret|token|api[_-]?key|credential|dsn|_url$)")

_JOINED_LEFT = r"((?<!\\)\\[nrt]|\x1b\[[0-9;]*m|%[0-9A-Fa-f]{2})"
_JOINED_VALUE = r"""((?:\\*["'])?)(?!/>|-->)(?:[A-Za-z0-9._~+/-]|\\/)(?:[^\s"'\\<>]|\\/)*"""
_JOINED_TOKEN_RE = re.compile(
    _JOINED_LEFT + r"(?:eyJ[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+|hvs\.[A-Za-z0-9_-]+|s\.[A-Za-z0-9]{24,}"
    r"|gh[pousr]_[A-Za-z0-9_]+|github_pat_[A-Za-z0-9_]+|(?:sk|rk)_(?:live|test)_[A-Za-z0-9_]+|whsec_[A-Za-z0-9_]+"
    r"|(?:AKIA|ASIA)[0-9A-Z]{16}\b)"
)
_JOINED_NAMED_RE = re.compile(
    _JOINED_LEFT + r"((?i:Bearer|Basic)(?:[ \t]+|%20)|(?i:aws_(?:secret_access_key|session_token))[ \t]*[:=][ \t]*"
    r"|(?i:client-key-data|client-certificate-data):[ \t]*)" + _JOINED_VALUE
)


def _scrub_joined(text):
    text = _JOINED_NAMED_RE.sub(lambda m: m.group(1) + m.group(2) + m.group(3) + _MARKER, text)
    return _JOINED_TOKEN_RE.sub(lambda m: m.group(1) + _MARKER, text)


def tildify_home(text):
    """Replace standalone references to the current home directory with ``~``."""
    if not isinstance(text, str) or not text:
        return text
    home = os.environ.get("HOME", "")
    if home.endswith("/"):
        home = home[:-1]
    if not home or home == "/":
        return text
    pattern = re.compile(
        r"(?<![A-Za-z0-9_./-])" + re.escape(home) + r"(?=/|$|[^A-Za-z0-9_.-])"
    )
    return pattern.sub("~", text)


def scrub_credentials(text):
    """Replace credential-shaped values while preserving useful prefixes."""
    if not isinstance(text, str) or not text:
        return text
    def _replace_key_value(match):
        key, closing_quote, delimiter, double_value, single_value, bare_value, bearer = match.groups()
        if double_value is not None:
            value = f'"{_MARKER}"'
        elif single_value is not None:
            value = f"'{_MARKER}'"
        elif bearer is not None:
            value = f"{bearer}{_MARKER}"
        else:
            value = _MARKER
        return key + closing_quote + delimiter + value

    text = _KEY_VALUE_RE.sub(_replace_key_value, text)
    text = _BEARER_RE.sub(lambda match: match.group(1) + _MARKER, text)
    text = _BASIC_RE.sub(lambda match: match.group(1) + _MARKER, text)
    text = _URL_USERINFO_RE.sub(r"\1" + _MARKER + r"\3", text)
    text = _AWS_CREDENTIAL_RE.sub(
        lambda match: match.group(1) + ('"' + _MARKER + '"' if match.group(2) is not None else
                                       "'" + _MARKER + "'" if match.group(3) is not None else _MARKER),
        text,
    )
    patterns = (
        _JWT_RE, _VAULT_RE, _STRIPE_RE, _WEBHOOK_SECRET_RE, _GITHUB_RE,
        _AWS_ACCESS_KEY_RE, _KUBECONFIG_DATA_RE, _PEM_PRIVATE_KEY_RE,
        _SLACK_TOKEN_RE, _SLACK_WEBHOOK_RE,
    )
    for pattern in patterns:
        replacement = (lambda match: match.group(1) + _MARKER) if pattern in (_KUBECONFIG_DATA_RE, _SLACK_WEBHOOK_RE) else _MARKER
        text = pattern.sub(replacement, text)
    return _scrub_joined(text)


def mask_env_values(text):
    """Mask literal values of sensitive variables inside `kubectl describe` Environment: blocks."""
    if not isinstance(text, str) or not text:
        return text
    out = []
    block_indent = None
    entry_indent = None
    masking = False
    for line in text.split("\n"):
        indent = len(line) - len(line.lstrip())
        header = _ENV_HEADER_RE.match(line)
        if header:
            block_indent, entry_indent, masking = len(header.group(1)), None, False
            out.append(line)
            continue
        if block_indent is None or not line.strip() or indent <= block_indent:
            if line.strip() and block_indent is not None and indent <= block_indent:
                block_indent, entry_indent, masking = None, None, False
            out.append(line)
            continue
        entry = _ENV_ENTRY_RE.match(line)
        if entry and (entry_indent is None or indent <= entry_indent):
            entry_indent = indent
            lead, name, delimiter, value = entry.groups()
            masking = bool(_SENSITIVE_ENV_NAME_RE.search(name)) and not value.startswith("<set to the key")
            out.append(f"{lead}{name}{delimiter}{_MARKER}" if masking and value else line)
            continue
        out.append(" " * indent + _MARKER if masking else line)
    return "\n".join(out)
