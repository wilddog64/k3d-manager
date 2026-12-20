"""Shared parser and validator for release plan membership in docs/roadmap.md."""
import re
from pathlib import PurePosixPath

VERSION_RE = re.compile(r"\bv(\d+)\.(\d+)(?:\.(\d+|x))?\b")
PLAN_NAME_RE = re.compile(r"^v\d+\.\d+(?:\.\d+)?-[a-z0-9][a-z0-9-]*\.md$")
LINK_RE = re.compile(r"\]\(plans/([^)#]+)(?:#[^)]*)?\)")


def normalize_version(value):
    match = VERSION_RE.fullmatch(value)
    if not match:
        return None
    major, minor, patch = match.groups()
    return f"v{major}.{minor}.{0 if patch in (None, 'x') else patch}"


def version_key(value):
    return tuple(int(part) for part in value[1:].split("."))


def release_sections(roadmap):
    sections, heading, body = [], None, []
    for line in roadmap.splitlines():
        if line.startswith("## ") or line.startswith("### "):
            if heading is not None:
                sections.append((heading, body))
            heading, body = (line[4:] if line.startswith("### ") else ""), []
        elif heading is not None:
            body.append(line)
    if heading is not None:
        sections.append((heading, body))
    result = {}
    for heading, body in sections:
        prefix = heading.split(":", 1)[0]
        if prefix.startswith(("Candidate theme", "Post-")):
            continue
        for major, minor, patch in VERSION_RE.findall(prefix):
            version = normalize_version(f"v{major}.{minor}" + (f".{patch}" if patch else ""))
            if version is None:
                continue
            result.setdefault(version, []).append((heading, body))
    return result


def _header(text):
    return re.split(r"(?m)^##\s+", text, maxsplit=1)[0]


def _field(text, names):
    for name in names:
        match = re.search(r"(?mi)^\*\*" + re.escape(name) + r":\*\*\s*(.+)$", _header(text))
        if match:
            return match.group(1).strip()
    return ""


def _parent_path(value):
    link = re.search(r"\]\(([^)#]+\.md)(?:#[^)]*)?\)", value)
    filename = link.group(1).rsplit("/", 1)[-1] if link else ""
    if not filename:
        match = re.search(r"\b([A-Za-z0-9._-]+\.md)\b", value)
        filename = match.group(1) if match else ""
    return "docs/plans/" + filename if filename else ""


def _own_version(path):
    match = re.match(r"^v(\d+)\.(\d+)(?:\.(\d+|x))?-", PurePosixPath(path).name)
    if not match:
        return None
    return normalize_version(f"v{match.group(1)}.{match.group(2)}" +
                             (f".{match.group(3)}" if match.group(3) else ""))


def _fixes_valid(text, bug_paths):
    value = _field(text, ("Fixes",))
    entries = [part.strip() for part in value.split(",")] if value else []
    return bool(entries) and all(re.fullmatch(r"docs/bugs/[A-Za-z0-9._-]+\.md", item) and
                                 item in bug_paths for item in entries)


def validate(roadmap, plan_headers, plan_paths, bug_paths, tags):
    """Return (human-readable errors, path->release membership) for top-level files."""
    errors = []
    release_tags = [normalize_version(tag) for tag in tags
                    if re.fullmatch(r"v\d+\.\d+\.\d+", tag)]
    if not release_tags:
        return ["no release tags: fetch tags (fetch-depth 0)"], {}
    newest = max(map(version_key, release_tags))
    sections = release_sections(roadmap)
    open_versions = {version for version in sections if version_key(version) > newest}
    open_file_versions = {version for path in plan_headers
                          if (version := _own_version(path)) and version_key(version) > newest}
    for version in open_versions:
        if len(sections[version]) != 1:
            errors.append(f"{version}: must be named by exactly one roadmap section")

    listed, line_files = {}, {}
    for version in sorted(open_versions, key=version_key):
        if len(sections[version]) != 1:
            continue
        heading, body = sections[version][0]
        named_versions = {normalize_version("v" + a + "." + b + ("." + c if c else ""))
                          for a, b, c in VERSION_RE.findall(heading.split(":", 1)[0])}
        all_lines = [line.strip() for line in body if re.match(r"^\*\*Plans ", line.strip())]
        for candidate_line in all_lines:
            candidate_version = re.match(r"\*\*Plans (v\d+\.\d+\.\d+) ", candidate_line)
            if candidate_version and normalize_version(candidate_version.group(1)) not in named_versions:
                errors.append(f"{version}: Plans line version {candidate_version.group(1)} is not named by heading")
        lines = [line.strip() for line in body
                 if re.match(r"^\*\*Plans " + re.escape(version) + r" ", line.strip())]
        if version.endswith(".0"):
            if len(lines) != 1:
                errors.append(f"{version}: add exactly one **Plans {version} (N of 5):** line")
                continue
            line = lines[0]
            parsed = re.fullmatch(r"\*\*Plans (v\d+\.\d+\.\d+) \((\d+) of 5\):\*\* (.+)", line)
            if not parsed or normalize_version(parsed.group(1)) != version:
                errors.append(f"{version}: fix Plans line format and version")
                continue
            if version not in named_versions:
                errors.append(f"{version}: Plans line version is not named by heading")
            entries = parsed.group(3).split("; ")
            if entries == ["none"]:
                entries = []
            if int(parsed.group(2)) != len(entries) or len(entries) > 5:
                errors.append(f"{version}: Plans count must equal entries and be at most 5")
            if len(entries) != len(set(entries)):
                errors.append(f"{version}: duplicate Plans entry")
            filenames = []
            for entry in entries:
                link = re.fullmatch(r"\[[^]]+\]\(plans/([^)#]+)(?:#[^)]*)?\)", entry)
                if link:
                    filename = link.group(1)
                    filenames.append(filename)
                    listed.setdefault("docs/plans/" + filename, []).append(version)
                    if not PLAN_NAME_RE.fullmatch(filename):
                        errors.append(f"bad plan file name: {filename}")
                elif not re.fullmatch(r"\(unwritten\) [^;]+", entry):
                    errors.append(f"{version}: invalid Plans entry {entry}")
            line_files[version] = filenames

    for filename in LINK_RE.findall(roadmap):
        if "docs/plans/" + filename not in plan_paths:
            errors.append(f"missing roadmap plan link: {filename}")
    backlog_text = re.sub(r"~~[^~\n]*~~", "", roadmap)
    backlog_lines = backlog_text.splitlines()
    backlog_body, in_backlog = [], False
    for line in backlog_lines:
        if line.startswith("### Ordered backlog"):
            in_backlog = True
            continue
        if in_backlog and (line.startswith("## ") or line.startswith("### ")):
            break
        if in_backlog:
            backlog_body.append(line)
    backlog = {"docs/plans/" + name for name in LINK_RE.findall("\n".join(backlog_body))}
    for version in open_file_versions:
        if version.endswith(".0") and version not in sections and not any(
                path in backlog for path in plan_headers if _own_version(path) == version):
            errors.append(f"{version}: add a roadmap release section")

    parent_paths = {}
    for path, text in plan_headers.items():
        value = _field(text, ("Parent plan", "Parent", "Parents"))
        if not value:
            status = re.search(r"(?mi)^\*\*Status:\*\*.*?child of\s+(.+)$", _header(text))
            value = status.group(1) if status else ""
        parent_paths[path] = _parent_path(value)
    scope = set(listed) | backlog | {p for p in plan_headers
                                    if _own_version(p) in open_file_versions and p not in backlog}
    for _ in range(len(plan_headers) + 1):
        descendants = {p for p, parent in parent_paths.items() if parent in scope}
        new_scope = scope | descendants
        if new_scope == scope:
            break
        scope = new_scope
    for path in scope:
        name = PurePosixPath(path).name
        if ((_own_version(path) in open_file_versions or path in listed) and
                name.startswith("v") and not PLAN_NAME_RE.fullmatch(name)):
            errors.append(f"bad plan file name: {name}")
        own = _own_version(path)
        if own in open_file_versions and int(own.split(".")[-1]) > 0:
            if not _fixes_valid(plan_headers[path], bug_paths):
                errors.append(f"{path}: open patch release requires **Fixes:** to existing bug docs")
    membership, resolving = {}, set()

    def classify(path):
        if path in membership:
            return membership[path]
        if path in resolving:
            return "unplaced"
        resolving.add(path)
        text = plan_headers[path]
        own = _own_version(path)
        if path in listed:
            release = listed[path][0]
        elif path in backlog:
            release = "backlog"
        elif parent_paths.get(path) in scope:
            parent_path = parent_paths[path]
            release = classify(parent_path) if parent_path in plan_headers else "unplaced"
            if release not in ("backlog", "unplaced", "fix") and own and own != release:
                errors.append(f"stale prefix: git mv child {path} to {release}-…")
        else:
            legacy = re.search(r"(?mi)^\*\*Release:\*\*\s*(v\d+\.\d+(?:\.\d+)?)\s+plan\s+\d+\s+part\b", _header(text))
            fixes = _field(text, ("Fixes",))
            if fixes:
                if not _fixes_valid(text, bug_paths):
                    errors.append(f"{path}: **Fixes:** must name existing bug docs")
                release = "fix"
            elif legacy and own:
                release = own
            elif own and own in open_file_versions and int(own.split(".")[-1]) > 0:
                release = "unplaced"
            elif own and own not in open_file_versions:
                release = own
            elif own and own in open_file_versions:
                errors.append(f"orphan plan file: {path}")
                release = "unplaced"
            else:
                release = "unplaced"
        resolving.remove(path)
        membership[path] = release
        return release

    for path in scope:
        if path in plan_headers:
            release = classify(path)
            if release == "unplaced" and path not in listed and path not in backlog and not parent_paths.get(path):
                # classify already emitted the actionable orphan diagnostic.
                pass
    for path in listed:
        if len(listed[path]) > 1 or path in backlog:
            errors.append(f"plan listed more than once or also in backlog: {path}")
        if _own_version(path) != listed[path][0]:
            errors.append(f"stale prefix: git mv {path} to {listed[path][0]}-…")
    return errors, membership
