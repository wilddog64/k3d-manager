"""Read-only operator waiting queue for CI, dispatches, and release PRs."""

import json
import os
import re
import subprocess
import tempfile
from pathlib import Path

from hermes import pr_checks


REPO_RE = re.compile(r"^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$")
SHA_RE = re.compile(r"^[0-9a-f]{40}$")
BRANCH_RE = re.compile(r"^k3d-manager-v[0-9]+\.[0-9]+\.[0-9]+$")
RELEASE_HEAD_RE = re.compile(r"^(?:k3d-manager-v|v[0-9])[A-Za-z0-9._/-]*$")


def clean(value):
    """Escape and bound untrusted terminal/Slack text."""
    value = "".join(char for char in str(value) if ord(char) >= 32 and ord(char) != 127)
    value = value.replace("&", "&amp;").replace("<", "&lt;").replace(">", "&gt;")
    value = re.sub(r"\s+", " ", value).strip()
    return value[:99] + "…" if len(value) > 100 else value


def _run(args, *, input_text=None):
    return subprocess.run(args, input=input_text, text=True, capture_output=True,
                          shell=False, timeout=30, check=True)


def _repo_root():
    return Path(__file__).resolve().parents[2]


def release_head(branch=None):
    repo_root = str(_repo_root())
    if branch is not None:
        if not BRANCH_RE.fullmatch(branch):
            raise ValueError("invalid branch")
        result = _run(["git", "-C", repo_root, "ls-remote", "--heads", "origin", branch])
        rows = result.stdout.splitlines()
        for row in rows:
            fields = row.split()
            if len(fields) == 2 and fields[1] == f"refs/heads/{branch}" and SHA_RE.fullmatch(fields[0]):
                return branch, fields[0]
        raise LookupError("release branch not found")
    result = _run(["git", "-C", repo_root, "ls-remote", "--heads", "origin", "k3d-manager-v*"])
    candidates = []
    for row in result.stdout.splitlines():
        fields = row.split()
        if len(fields) != 2:
            continue
        sha, ref = fields
        name = ref.removeprefix("refs/heads/")
        if BRANCH_RE.fullmatch(name) and SHA_RE.fullmatch(sha):
            numbers = tuple(int(part) for part in name.removeprefix("k3d-manager-v").split("."))
            candidates.append((numbers, name, sha))
    if not candidates:
        raise LookupError("release branch not found")
    _, name, sha = max(candidates)
    return name, sha


def ci(branch=None):
    branch, sha = release_head(branch)
    repo = os.environ.get("K3DM_WAITING_REPO", "wilddog64/k3d-manager")
    if not REPO_RE.fullmatch(repo) or not SHA_RE.fullmatch(sha):
        raise ValueError("invalid repo or sha")
    payload = _run(["gh", "api", "--paginate", "--slurp",
                    f"repos/{repo}/commits/{sha}/check-runs?per_page=100"])
    pages = _parse_check_pages(payload.stdout)
    newest = {}
    for page in pages:
        for item in page:
            name = str(item["name"])
            if name not in newest or int(item["id"]) > int(newest[name]["id"]):
                newest[name] = item
    checks = [{"name": clean(run.get("name", "")),
               "state": run.get("conclusion") if run.get("status") == "completed" else run.get("status")}
              for run in newest.values()]
    # Keep the helper's shared state semantics as a parity boundary.
    overall = pr_checks.overall(checks)
    if overall != "failure":
        return [{"source": "ci", "status": "ok", "branch": branch, "sha": sha, "checks": checks}]
    failed = [check["name"] for check in checks if check.get("state") in pr_checks.FAILED]
    urls = [run.get("html_url", "") for name, run in newest.items()
            if clean(name) in failed and str(run.get("html_url", "")).startswith("https://github.com/")]
    return [{"source": "ci", "status": "waiting", "branch": clean(branch), "sha": sha,
             "checks": failed, "url": urls[0] if urls else "",
             "action": f"fix red CI on {clean(branch)} @{sha[:8]}: {', '.join(failed)}"}]


def _parse_check_pages(output):
    """Read gh --slurp output and concatenated objects from captured paginated output."""
    try:
        data = json.loads(output)
    except json.JSONDecodeError:
        decoder = json.JSONDecoder()
        data = []
        offset = 0
        while offset < len(output):
            while offset < len(output) and output[offset].isspace():
                offset += 1
            if offset == len(output):
                break
            page, offset = decoder.raw_decode(output, offset)
            data.append(page)
    if isinstance(data, dict):
        data = [data]
    if not isinstance(data, list) or not data:
        raise ValueError("invalid check-runs response")
    pages = []
    for page in data:
        if not isinstance(page, dict) or not isinstance(page.get("check_runs"), list):
            raise ValueError("invalid check-runs response")
        pages.append(page["check_runs"])
    return pages


def dispatches():
    root = Path(os.environ.get("K3DM_WORKTREE_ROOT", Path.home() / ".local/share/k3d-manager/worktrees"))
    tasks = {}
    ledger = root / "ledger.jsonl"
    if not ledger.exists():
        raise FileNotFoundError("ledger unavailable")
    with ledger.open(encoding="utf-8") as stream:
        for line in stream:
            try:
                event = json.loads(line)
            except (ValueError, TypeError):
                continue
            if not isinstance(event, dict) or not event.get("version") or not event.get("slug"):
                continue
            key = (str(event["version"]), str(event["slug"]))
            tasks.setdefault(key, []).append(event)
    result = []
    for (version, slug), events in sorted(tasks.items()):
        if not any(event.get("event") == "start" for event in events):
            continue
        if any(event.get("event") in ("land", "abandon") for event in events):
            continue
        life = [event.get("event") for event in events
                if event.get("event") in ("start", "resume", "codex_exit", "agent_exit")]
        roles = [event.get("role") for event in events if event.get("event") in ("start", "link") and event.get("role")]
        if not life or life[-1] not in ("codex_exit", "agent_exit") or (roles and roles[-1] in ("review", "verify")):
            continue
        safe_slug, safe_version = clean(slug), clean(version)
        result.append({"source": "dispatches", "status": "waiting", "slug": safe_slug,
                       "version": safe_version, "action": f"land or abandon {safe_slug} ({safe_version})"})
    return result


def prs():
    path = Path(os.environ.get("K3DM_PROJECTS_LIST", Path(__file__).resolve().parents[1] / "etc/projects.list"))
    result = []
    for line in path.read_text(encoding="utf-8").splitlines():
        if not line or line.startswith("#"):
            continue
        fields = line.split("|")
        if len(fields) != 5:
            raise ValueError("invalid projects list")
        repo = fields[2].strip()
        if not REPO_RE.fullmatch(repo):
            raise ValueError("invalid repo")
        try:
            response = _run(["gh", "pr", "list", "-R", repo, "--state", "open", "--json",
                             "number,title,url,isDraft,headRefName"])
            pulls = json.loads(response.stdout)
            if not isinstance(pulls, list):
                raise ValueError("invalid PR response")
            for pull in pulls:
                head = str(pull.get("headRefName", ""))
                if pull.get("isDraft") or not RELEASE_HEAD_RE.fullmatch(head):
                    continue
                number = int(pull["number"])
                result.append({"source": "prs", "status": "waiting", "repo": clean(repo), "number": number,
                               "title": clean(pull.get("title", "")), "url": str(pull.get("url", "")),
                               "action": f"merge {clean(repo)}#{number}"})
        except (subprocess.SubprocessError, OSError, ValueError, TypeError, KeyError, AttributeError) as error:
            error_type = type(error).__name__
            result.append({"source": "prs", "status": "unknown", "repo": repo, "error": error_type,
                           "action": f"unknown prs for {repo}: {error_type}"})
    return result


def _state_path():
    base = Path(os.environ.get("XDG_STATE_HOME", Path.home() / ".local/state"))
    return base / "k3d-manager/waiting/ci-red.json"


def _read_state(path):
    if not path.exists():
        return set(), False
    try:
        data = json.loads(path.read_text(encoding="utf-8"))
        if not isinstance(data, dict) or not isinstance(data.get("sent"), list):
            raise ValueError("bad state")
        return {value for value in data["sent"] if isinstance(value, str) and SHA_RE.fullmatch(value)}, False
    except (ValueError, OSError, TypeError):
        print("unknown ci-red state: ValueError", file=__import__("sys").stderr)
        return set(), True


def _write_state(path, sent):
    path.parent.mkdir(mode=0o700, parents=True, exist_ok=True)
    os.chmod(path.parent, 0o700)
    descriptor, temporary = tempfile.mkstemp(prefix=".ci-red-", dir=path.parent)
    try:
        os.fchmod(descriptor, 0o600)
        with os.fdopen(descriptor, "w", encoding="utf-8") as stream:
            json.dump({"sent": sorted(sent)}, stream)
            stream.write("\n")
            stream.flush()
            os.fsync(stream.fileno())
        os.replace(temporary, path)
    finally:
        if os.path.exists(temporary):
            os.unlink(temporary)


def notify(branch=None, script_dir=None):
    items = ci(branch)
    item = items[0]
    if item["status"] != "waiting":
        return []
    path = _state_path()
    sent, _ = _read_state(path)
    sha = item["sha"]
    if sha in sent:
        return []
    checks = ", ".join(item["checks"])
    message = f"Red CI: wilddog64/k3d-manager {item['branch']} @{sha[:8]} — {checks}"
    if item.get("url"):
        message += f" {item['url']}"
    binary = os.environ.get("K3DM_WAITING_NOTIFY_BIN", str(Path(script_dir) / "k3dm-slack-notify"))
    _run([binary], input_text=message + "\n")
    sent.add(sha)
    _write_state(path, sent)
    return []


def collect(offline=False, branch=None):
    items = []
    sources = (("ci", lambda: ci(branch)), ("dispatches", dispatches), ("prs", prs), ("questions", questions))
    for name, source in sources:
        if offline and name in ("ci", "prs"):
            items.append({"source": name, "status": "skipped"})
            continue
        try:
            items.extend(source())
        except Exception as error:  # source failures are visible without leaking messages
            items.append({"source": name, "status": "unknown", "error": type(error).__name__,
                          "action": f"unknown {name}: {type(error).__name__}"})
    return items


def render(items):
    lines = []
    for name in ("ci", "dispatches", "prs"):
        lines.append(f"{name}:")
        group = [item for item in items if item["source"] == name]
        lines.extend(f"- {item.get('action', item['status'])}" for item in group)
    group = [item for item in items if item["source"] == "questions"]
    if group:
        lines.append("questions:")
        lines.extend(f"- {item.get('action', item['status'])}" for item in group)
    return "\n".join(lines)


def questions():
    import chat_questions
    return [{"source": "questions", "status": "waiting", "id": row["id"],
             "project": row["project"], "action": row["title"], "suggest": row["suggest"],
             "why": row["why"], "since_ts": row["since_ts"]}
            for row in sorted(chat_questions.load(), key=lambda row: row["since_ts"])]
