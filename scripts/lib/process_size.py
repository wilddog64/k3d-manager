"""Read-only monthly process-size report sources."""
from __future__ import annotations

import datetime as dt
import json
import math
import re
import statistics
import subprocess
from pathlib import Path
from urllib.parse import quote

REPOS = ("k3d-manager", "lib-foundation", "t-rex", "adversary-checks", "ai-communication", "tw-stock-demo")
OWNER = "wilddog64"


def months(value: str):
    if not re.fullmatch(r"\d{4}-(0[1-9]|1[0-2])", value):
        raise ValueError("month must be YYYY-MM")
    year, month = map(int, value.split("-"))
    previous = (year - 1, 12) if month == 1 else (year, month - 1)
    return [f"{previous[0]:04d}-{previous[1]:02d}", value]


def _bounds(month):
    year, mon = map(int, month.split("-"))
    start = dt.datetime(year, mon, 1).astimezone().replace(microsecond=0)
    end = (dt.datetime(year + (mon == 12), mon % 12 + 1, 1).astimezone().replace(microsecond=0)
           - dt.timedelta(seconds=1))
    return start, end


def _git(repo, *args):
    return subprocess.run(["git", *args], cwd=repo, text=True, encoding="utf-8", errors="replace", stdout=subprocess.PIPE, stderr=subprocess.PIPE)


def rules(repo, month):
    commit = rules_commit(repo, month)
    if not commit:
        return None
    show = _git(repo, "show", f"{commit}:docs/process/rules.md")
    if show.returncode:
        return None
    text = show.stdout
    fenced = False
    headings = 0
    for line in text.split("\n"):
        if re.match(r"^\s*(```|~~~)", line):
            fenced = not fenced
        elif not fenced and re.match(r"^#{2,3} ", line):
            headings += 1
    return len(text.split("\n")) - (1 if text.endswith("\n") else 0), headings


def approvals(repo, month):
    commit = rules_commit(repo, month)
    if not commit:
        return None, 0
    result = _git(repo, "grep", "-n", "-E", r"^\*\*(Intent approved|Scope addition|Approval):\*\*", commit, "--", "docs/plans", "docs/bugs")
    if result.returncode == 1:
        return 0, 0
    if result.returncode:
        return "not read", 0
    count = undated = 0
    for line in result.stdout.splitlines():
        parts = line.split(":", 3)
        if len(parts) != 4:
            continue
        path, content = parts[1], parts[3]
        name = Path(path).name
        if path.startswith("docs/plans/") and (re.match(r"^review-", name) or re.search(r"-review(-[a-z])?\.md$", name)):
            continue
        dates = re.findall(r"operator,\s*(\d{4}-\d{2})-\d{2}", content, re.I)
        if not dates:
            undated += 1
        count += month in set(dates)
    return count, undated


def rules_commit(repo, month):
    _, end = _bounds(month)
    result = _git(repo, "rev-list", "-1", f"--before={end.strftime('%Y-%m-%dT%H:%M:%S%z')}", "HEAD")
    return result.stdout.strip() if result.returncode == 0 and result.stdout.strip() else None


def dispatch(ledger, wanted):
    try:
        lines = Path(ledger).read_text(encoding="utf-8").split("\n")
    except (OSError, UnicodeError):
        return None, 0
    events, bad = {}, 0
    for line in lines:
        if not line:
            continue
        try:
            item = json.loads(line)
            if not isinstance(item, dict) or not isinstance(item.get("ts"), (int, float)) or isinstance(item["ts"], bool) or not math.isfinite(item["ts"]):
                raise ValueError
        except (ValueError, TypeError):
            bad += 1
            continue
        slug = item.get("slug")
        if isinstance(slug, str):
            version = item.get("version")
            if version is None or isinstance(version, str):
                events.setdefault((version, slug), []).append(item)
    result = {}
    for month in wanted:
        start, end = _bounds(month)
        a, b = start.timestamp(), (end + dt.timedelta(seconds=1)).timestamp()
        landed, reviews, per_task = 0, 0, []
        for (_, slug), rows in events.items():
            rows.sort(key=lambda x: x["ts"])
            is_review = slug.startswith("review-") or any(x.get("role") in ("review", "verify") for x in rows)
            lands = [x["ts"] for x in rows if x.get("event") == "land"]
            if is_review:
                reviews += sum(x.get("event") == "start" and a <= x["ts"] < b for x in rows)
            else:
                month_lands = [x for x in lands if a <= x < b]
                if month_lands:
                    landed += 1
                    prior = max((x for x in lands if x < a), default=-math.inf)
                    per_task.append(sum(x.get("event") == "resume" and prior < x["ts"] <= month_lands[-1] for x in rows))
        result[month] = (landed, sum(per_task), statistics.median(per_task) if per_task else None, statistics.mean(per_task) if per_task else None, reviews)
    return result, bad


def signal_for(rows, ledger_read=True):
    if not ledger_read or any(row["landed"] == "not read" for row in rows):
        return "Signal: not computed (ledger not read)"
    before, now = rows
    names, uncmp = [], []
    for name, key in (("approvals", "approvals"), ("rules lines", "rules")):
        old, new = before[key], now[key]
        if isinstance(old, int) and isinstance(new, int) and old > 0:
            if new * 5 > old * 6:
                names.append(name)
        else:
            uncmp.append(name)
    if (before["landed"] > 0 and now["landed"] > 0
            and before["correction_total"] > 0):
        if now["correction_total"] * before["landed"] * 5 > before["correction_total"] * now["landed"] * 6:
            names.append("mean corrections")
    else:
        uncmp.append("mean corrections")
    signal = "Signal: no signal"
    if now["landed"] <= before["landed"] and names:
        signal = "Signal: process grows faster than output (" + ", ".join(names) + ")"
    if uncmp:
        signal += " — not compared: " + ", ".join(uncmp)
    return signal


def github_floor():
    try:
        data = json.loads(subprocess.check_output(["gh", "api", "rate_limit"], text=True, stderr=subprocess.PIPE))
        remaining = data["resources"]["core"]["remaining"]
        if isinstance(remaining, bool) or not isinstance(remaining, int):
            raise ValueError
        reset = data["resources"]["core"].get("reset")
        when = dt.datetime.fromtimestamp(reset).astimezone().strftime("%Y-%m-%d %H:%M %Z") if isinstance(reset, (int, float)) and not isinstance(reset, bool) else "unknown"
        return remaining, when
    except (OSError, subprocess.CalledProcessError, ValueError, KeyError, TypeError):
        return None, "unknown"


def pull_requests(months):
    results = {m: [] for m in months}
    unread = []
    for repo in REPOS:
        staged = {m: [] for m in months}
        try:
            pulls, page = [], 1
            while True:
                data = json.loads(subprocess.check_output(["gh", "api", f"repos/{OWNER}/{repo}/pulls?state=closed&sort=updated&direction=desc&per_page=100&page={page}"], text=True, stderr=subprocess.PIPE))
                if not isinstance(data, list) or any(not isinstance(item, dict) for item in data): raise ValueError
                for item in data:
                    _parse_time(item["updated_at"])
                    _parse_time(item["created_at"])
                    if item.get("merged_at") is not None:
                        _parse_time(item["merged_at"])
                    if item.get("user") is not None and not isinstance(item["user"], dict):
                        raise ValueError("invalid pull request user")
                pulls.extend(data)
                last_updated = _parse_time(data[-1]["updated_at"]) if data else None
                if len(data) < 100 or (last_updated is not None and last_updated < _bounds(months[0])[0]): break
                page += 1
            for pr in pulls:
                merged = pr.get("merged_at")
                if not merged: continue
                when = _parse_time(merged).astimezone()
                month = when.strftime("%Y-%m")
                if month not in results: continue
                created = _parse_time(pr["created_at"])
                commits, page = 0, 1
                while True:
                    data = json.loads(subprocess.check_output(["gh", "api", f"repos/{OWNER}/{repo}/commits?sha={quote(pr['head']['sha'])}&since={quote(pr['created_at'])}&per_page=100&page={page}"], text=True, stderr=subprocess.PIPE))
                    if not isinstance(data, list) or any(not isinstance(item, dict) for item in data): raise ValueError
                    commits += len(data)
                    if len(data) < 100: break
                    page += 1
                reviews, page = 0, 1
                while True:
                    data = json.loads(subprocess.check_output(["gh", "api", f"repos/{OWNER}/{repo}/pulls/{pr['number']}/reviews?per_page=100&page={page}"], text=True, stderr=subprocess.PIPE))
                    if not isinstance(data, list) or any(not isinstance(item, dict) for item in data): raise ValueError
                    if any(not isinstance(x.get("state"), str) for x in data): raise ValueError("invalid review state")
                    author = pr.get("user")
                    if author is not None and not isinstance(author, dict): raise ValueError
                    if any(x.get("user") is not None and not isinstance(x.get("user"), dict) for x in data): raise ValueError
                    reviews += sum(x.get("state") != "PENDING" and (x.get("user") is None or (x["user"].get("login") != (author or {}).get("login") and x["user"].get("login") != "github-advanced-security[bot]")) for x in data)
                    if len(data) < 100: break
                    page += 1
                staged[month].append(((when - created.astimezone()).total_seconds() / 3600, commits, reviews))
            for month in months:
                results[month].extend(staged[month])
        except (OSError, subprocess.CalledProcessError, ValueError, KeyError, TypeError, AttributeError):
            unread.append(repo)
    return results, unread


def _parse_time(value):
    if not isinstance(value, str):
        raise ValueError("missing or invalid date")
    parsed = dt.datetime.fromisoformat(value.replace("Z", "+00:00"))
    if parsed.tzinfo is None:
        raise ValueError("date has no timezone")
    return parsed.astimezone()
