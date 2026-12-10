import json
import os
import re
import subprocess

TOKEN = re.compile(r"\b(?=[0-9a-f]{7,40}\b)(?=[0-9a-f]*[0-9])[0-9a-f]{7,40}\b")
REVIEWER_NAMES = ("neon", "Neon"), ("argon", "Argon"), ("fable", "Fable"), ("astra", "Astra"), ("carbon", "Carbon")


def git(repo, args):
    return subprocess.run(["git", "-C", str(repo), *args], capture_output=True, text=True, check=False)


def resolve_commit(repo, value):
    if not value or not re.fullmatch(r"[0-9a-f]{7,40}", value):
        return None
    result = git(repo, ["rev-parse", "--verify", "--quiet", f"{value}^{{commit}}"])
    full = result.stdout.strip().lower()
    return full if result.returncode == 0 and re.fullmatch(r"[0-9a-f]{40}", full) else None


def introduced_commit(repo, value):
    if value is None:
        return None, "no Introduced by line"
    if re.match(r"(?i)^(pre-existing|unknown)\b", value):
        return None, "Introduced by is " + ("pre-existing" if value.lower().startswith("pre-existing") else "unknown")
    tokens = TOKEN.findall(value)
    if not tokens:
        return None, "no commit in Introduced by"
    commits = {full for token in tokens if (full := resolve_commit(repo, token))}
    if not commits:
        return None, "commit not found in repo"
    if len(commits) > 1:
        return None, "multiple commits in Introduced by"
    return commits.pop(), None


def read_ledger(path):
    try:
        rows = []
        with path.open("rb") as source:
            for raw_line in source:
                try:
                    item = json.loads(raw_line.decode("utf-8"))
                except (json.JSONDecodeError, UnicodeDecodeError):
                    continue
                if isinstance(item, dict):
                    rows.append(item)
        return rows, False
    except OSError:
        return [], True


def _reviewer(row):
    value = str(row.get("model") or row.get("agent") or "unknown reviewer")
    lower = value.lower()
    return next((name for key, name in REVIEWER_NAMES if key in lower), value)


def ledger_evidence(rows, commit):
    lands = [row for row in rows if row.get("event") == "land" and row.get("commit") == commit]
    if not lands:
        return None, []
    land = min(lands, key=lambda row: row.get("ts", float("inf")))
    grouped = {}
    for index, row in enumerate(rows):
        if row.get("event") in ("start", "link"):
            key = (row.get("version"), row.get("slug"))
            grouped.setdefault(key, []).append((index, row))
    found = []
    for (version, slug), events in grouped.items():
        events = [(i, row) for i, row in events
                  if not (row.get("repo") and land.get("repo") and row.get("repo") != land.get("repo"))]
        if version != land.get("version"):
            continue
        parent_role = [(i, row) for i, row in events if "parent" in row]
        if not parent_role:
            continue
        latest = parent_role[-1][1]
        starts = [row for _, row in events if row.get("event") == "start"]
        if not starts or latest.get("parent") != land.get("slug") or latest.get("role") != "review":
            continue
        start = min(starts, key=lambda row: row.get("ts", float("inf")))
        resumed = any(row.get("event") == "resume" and row.get("version") == version and row.get("slug") == slug
                      and not (row.get("repo") and land.get("repo") and row.get("repo") != land.get("repo"))
                      and row.get("ts", float("inf")) >= land.get("ts", float("inf")) for row in rows)
        is_before = start.get("ts", float("inf")) < land.get("ts", float("inf")) and not resumed
        found.append({"slug": slug, "reviewer": _reviewer(start), "before": is_before})
    return land, found


def github_data(repo, commit, gh_repo):
    executable = os.environ.get("K3DM_BUG_REVIEW_GH") or "gh"
    timeout = float(os.environ.get("K3DM_BUG_REVIEW_GH_TIMEOUT", "15"))
    def call(endpoint, jq):
        try:
            result = subprocess.run([executable, "api", endpoint, "--jq", jq], capture_output=True,
                                    text=True, timeout=timeout, check=False)
            if result.returncode:
                return None
            data = json.loads(result.stdout)
            return data if isinstance(data, list) and all(isinstance(item, dict) for item in data) else None
        except (OSError, subprocess.TimeoutExpired, ValueError):
            return None
    pulls = call(f"repos/{gh_repo}/commits/{commit}/pulls", "[.[]|{number,state,merged_at,base:.base.ref,head:.head.ref}]")
    if pulls is None:
        return "-", [], True
    numbers = [str(row["number"]) for row in pulls if isinstance(row.get("number"), int)]
    all_reviews = []
    failed = False
    for number in numbers:
        data = call(f"repos/{gh_repo}/pulls/{number}/reviews", "[.[]|{user:.user.login,type:.user.type,state,submitted_at}]")
        if data is None:
            failed = True
            continue
        all_reviews.extend({"user": x.get("user", "unknown"), "type": x.get("type", ""),
                            "state": x.get("state", ""), "submitted_at": x.get("submitted_at", "")} for x in data)
    return (", ".join(numbers) or "-"), all_reviews, failed


def github_repo(repo):
    result = git(repo, ["config", "--get", "remote.origin.url"])
    if result.returncode:
        return None
    match = re.search(r"github\.com[:/]([A-Za-z0-9._-]+/[A-Za-z0-9._-]+?)(?:\.git)?$", result.stdout.strip())
    return match.group(1) if match else None
