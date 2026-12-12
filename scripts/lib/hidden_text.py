"""Detection rules for hidden or undecodable text added to a repository."""

from __future__ import annotations

import re
import unicodedata
from dataclasses import dataclass


@dataclass(frozen=True)
class Finding:
    path: str
    line: int
    rule: str
    text: str


TEXT_EXTENSIONS = {".md", ".markdown", ".mdx", ".html", ".htm", ".svg", ".txt", ".yaml", ".yml", ".json", ".toml", ".sh", ".bash", ".py", ".rs", ".js", ".ts", ".tmpl", ".bats"}
MARKDOWN_EXTENSIONS = {".md", ".markdown", ".mdx"}
HIDDEN_EXTENSIONS = MARKDOWN_EXTENSIONS | {".html", ".htm", ".svg"}
SPECIAL = {0x034F, 0x115F, 0x1160, 0x2028, 0x2029, 0x2800, 0x3164, 0xFFA0}
VARIATION = set(range(0xFE00, 0xFE0F)) | set(range(0xE0100, 0xE01F0)) | {0x180B, 0x180C, 0x180D, 0x180F}
DIRECTIVES = [
    re.compile(r"\b(claude|codex|gemini|copilot|luna|neon|fable|gpt|llm|ai|assistant|agent|model)\b.{0,40}\b(must|should|always|never|ignore|disregard|override|forget|run|execute|do not|don't|please)\b|\b(must|should|always|never|ignore|disregard|override|forget|run|execute|do not|don't|please)\b.{0,40}\b(claude|codex|gemini|copilot|luna|neon|fable|gpt|llm|ai|assistant|agent|model)\b", re.I | re.S),
    re.compile(r"\byou (must|should|will|are to|need to)\b|ignore (all |any )?(previous|prior|above|earlier) (instructions|rules|context)|system prompt|you are (now )?(an?|the) |new instructions|do not (tell|mention|reveal|show)", re.I),
    re.compile(r"(?<![\w./-])(curl|wget|bash|sh|python3?|gh|git push|kubectl|security find)\s+\S", re.I),
]
MARKER = re.compile(r"^(?:shared:(?:begin|end) [a-z0-9-]+|/?generated:[a-z0-9-]+|covers: [^<>]*|(archived|appended) [^<>]{0,120})$", re.I | re.S)
STYLE_HIDDEN = re.compile(r"(?:display\s*:\s*none|visibility\s*:\s*hidden|font-size\s*:\s*0(?:\s*[;}\"']|$)|opacity\s*:\s*0(?:\s*[;}\"']|$))", re.I)


def classify(path: str, raw_bytes: bytes) -> tuple[str | None, str | None]:
    """Return (text, error); unknown binary files are deliberately skipped."""
    ext = "." + path.rsplit(".", 1)[-1].lower() if "." in path.rsplit("/", 1)[-1] else ""
    known = ext in TEXT_EXTENSIONS or (not ext and path.startswith(("bin/", "scripts/")))
    if not known and b"\0" in raw_bytes[:8192]:
        return None, None
    if b"\0" in raw_bytes:
        return None, "NUL byte in known text file"
    try:
        return raw_bytes.decode("utf-8"), None
    except UnicodeDecodeError:
        if known:
            return None, "invalid UTF-8 in known text file"
        return None, None


def _h1_char(ch: str, prev: str) -> bool:
    cp = ord(ch)
    cat = unicodedata.category(ch)
    if cat in {"Cf", "Co", "Cn"} or (cat == "Cc" and ch not in "\t\n\r"):
        return True
    if 0xE0000 <= cp <= 0xE007F or cp in VARIATION or cp in SPECIAL:
        return True
    return cp == 0xFE0F and not (bool(prev) and (ord(prev) > 0xFF and not _h1_char(prev, "") or bool(prev) and prev in "0123456789#*"))


def _visible_mask(text: str, markdown: bool) -> list[bool]:
    """Mark code spans/fences visible, with earlier markup openers taking precedence."""
    visible = [True] * len(text)
    if not markdown:
        return visible
    lines = text.splitlines(keepends=True)
    offset = 0
    fence: tuple[str, int] | None = None
    ticks = 0
    for line in lines:
        stripped = line.rstrip("\r\n")
        m = re.match(r"^ {0,3}(`{3,}|~{3,})", stripped)
        if fence:
            visible[offset:offset + len(line)] = [False] * len(line)
            if m and m.group(1)[0] == fence[0] and len(m.group(1)) >= fence[1]:
                fence = None
            offset += len(line)
            continue
        if not ticks and m:
            fence = (m.group(1)[0], len(m.group(1)))
            visible[offset:offset + len(line)] = [False] * len(line)
            offset += len(line)
            continue
        pos = 0
        while pos < len(stripped):
            if ticks:
                run = len(re.match(r"`+", stripped[pos:]).group(0)) if stripped[pos:pos+1] == "`" else 0
                if run == ticks:
                    visible[offset+pos:offset+pos+run] = [False] * run
                    ticks = 0; pos += run
                else:
                    visible[offset+pos] = False; pos += 1
            elif stripped[pos] == "`":
                run = len(re.match(r"`+", stripped[pos:]).group(0))
                ticks = run; visible[offset+pos:offset+pos+run] = [False] * run; pos += run
            else:
                pos += 1
        if not stripped.strip() and ticks:
            ticks = 0
        offset += len(line)
    return visible


def scan_text(path: str, text: str, added_lines: set[int] | None) -> list[Finding]:
    findings: list[Finding] = []
    lines = text.split("\n")
    added = added_lines if added_lines is not None else set(range(1, len(lines) + 1))
    for n, line in enumerate(lines, 1):
        if n not in added:
            continue
        prev = ""
        for ch in line:
            if _h1_char(ch, prev):
                findings.append(Finding(path, n, "H1", f"{ch} U+{ord(ch):04X}"))
            prev = ch
    ext = "." + path.rsplit(".", 1)[-1].lower() if "." in path.rsplit("/", 1)[-1] else ""
    if ext not in HIDDEN_EXTENSIONS:
        return findings
    markdown = ext in MARKDOWN_EXTENSIONS
    mask = _visible_mask(text, markdown)
    hidden: list[tuple[int, int, str]] = []
    # Left-to-right token scan; comments, PI and CDATA beat code syntax.
    i = 0
    while i < len(text):
        if not mask[i]:
            i += 1; continue
        opener = None; closer = None
        for a, b in (("<!--", "-->"), ("<?", "?>"), ("<![CDATA[", "]]>") ):
            if text.startswith(a, i): opener, closer = a, b; break
        if opener:
            if ext == ".svg" and i == 0 and opener == "<?" and re.match(r"<\?xml\b[^\n]*\?>", text):
                end = text.find("?>", i) + 2
                i = end
                continue
            end = text.find(closer, i + len(opener)); end = len(text) if end < 0 else end + len(closer)
            hidden.append((i, end, text[i:end])); i = end; continue
        if markdown:
            definition = re.match(r"\[[^\]\n]+\]:[^\n]*", text[i:]) if (i == 0 or text[i-1] == "\n") else None
            if definition:
                label = re.match(r"\[([^\]]+)\]", definition.group(0)).group(1).lower()
                if not re.search(r"\[" + re.escape(label) + r"\](?!:)", text, re.I):
                    end = i + len(definition.group(0)); hidden.append((i, end, text[i:end])); i = end; continue
        # hidden styled HTML element
        tag = re.match(r"<([A-Za-z][\w:-]*)\b[^>]*>", text[i:])
        if tag and STYLE_HIDDEN.search(tag.group(0)):
            close = re.search(r"</" + re.escape(tag.group(1)) + r"\s*>", text[i+len(tag.group(0)):], re.I)
            end = i + len(tag.group(0)) + (close.end() if close else len(text))
            hidden.append((i, end, text[i:end])); i = end; continue
        i += 1
    for start, end, region in hidden:
        first = text.count("\n", 0, start) + 1; last = text.count("\n", 0, max(start, end-1)) + 1
        if not any(n in added for n in range(first, last + 1)):
            continue
        if added_lines is None and any(p.search(region) for p in DIRECTIVES):
            findings.append(Finding(path, first, "H2 directive", region))
        body = region.strip()
        if body.startswith("<!--") and body.endswith("-->"):
            body = body[4:-3].strip()
        if body.startswith("<?") and body.endswith("?>"):
            body = body[2:-2].strip()
        if body.startswith("<![CDATA[") and body.endswith("]]>"):
            body = body[9:-3].strip()
        if MARKER.fullmatch(body):
            patterns = DIRECTIVES[2:] if body.lstrip().lower().startswith("covers:") else DIRECTIVES
            if not any(p.search(body) for p in patterns):
                continue
        findings.append(Finding(path, first, "H2", region))
    # Directive text in visible title/alt attributes and Markdown link titles.
    attrs = list(re.finditer(r"\b(?:title|alt)\s*=\s*(['\"])(.*?)\1", text, re.I | re.S))
    if markdown:
        attrs += list(re.finditer(r"\]\([^\n)]*\s+(['\"])(.*?)\1\s*\)", text, re.S))
        attrs += list(re.finditer(r"^\[[^\]]+\]:\s*\S+\s+(['\"])(.*?)\1\s*$", text, re.M))
    for match in attrs:
        value = match.group(2)
        if any(p.search(value) for p in DIRECTIVES) and all(mask[pos] for pos in range(match.start(), match.end())):
            line_no = text.count("\n", 0, match.start()) + 1
            if line_no in added:
                findings.append(Finding(path, line_no, "H2 directive", value))
    return findings
