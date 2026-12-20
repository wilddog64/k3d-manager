"""Read-only per-repository facts for the t-rex waiting source."""
import concurrent.futures
import datetime
import fcntl
import json
import os
import re
import signal
import subprocess
import threading
import tempfile
import time
from pathlib import Path

from chat_questions import clean
from trex_error_lines import clean_log, pick
from hermes import pr_checks
import trex_steps
import trex_bugs

SHA = re.compile(r"^[0-9a-f]{40}$")
REPO = re.compile(r"^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$")
PASSED = ("success", "skipped", "neutral")


def _run(args, timeout, *, env=None, input_text=None):
    """Run argv in an isolated process group, killing descendants at timeout."""
    if timeout <= 0:
        raise TimeoutError
    proc = subprocess.Popen(args, stdin=subprocess.PIPE if input_text is not None else subprocess.DEVNULL,
                            stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, text=True, shell=False,
                            start_new_session=True, env=env)
    try:
        out, _ = proc.communicate(input_text, timeout=timeout)
    except subprocess.TimeoutExpired:
        try:
            os.killpg(proc.pid, signal.SIGKILL)
        except ProcessLookupError:
            pass
        proc.communicate()
        raise TimeoutError from None
    if proc.returncode:
        raise RuntimeError("command failed")
    return out


def _limited_runner(runner, deadline, maximum):
    def call(args, timeout=None, **kwargs):
        remaining = deadline - time.monotonic()
        if remaining <= 0:
            raise TimeoutError
        limit = min(maximum, remaining, timeout if timeout is not None else maximum)
        if limit <= 0:
            raise TimeoutError
        return runner(args, limit, **kwargs)
    return call


def _env(repo_path=None, runner=None):
    env = os.environ.copy()
    env.update({"GIT_TERMINAL_PROMPT": "0", "GIT_OPTIONAL_LOCKS": "0", "SSH_ASKPASS_REQUIRE": "never"})
    if not env.get("GIT_SSH_COMMAND"):
        configured = False
        if repo_path is not None and runner is not None:
            try:
                runner(["git", "-C", str(repo_path), "config", "--get", "core.sshCommand"], 1, env=env)
                configured = True
            except Exception:
                pass
        if not configured:
            env["GIT_SSH_COMMAND"] = "ssh -o BatchMode=yes -o ConnectTimeout=10"
    return env


def _projects(path):
    result = []
    for line in Path(path).read_text(encoding="utf-8").splitlines():
        if not line or line.startswith("#"):
            continue
        fields = [value.strip() for value in line.split("|")]
        if len(fields) != 5 or fields[3] not in ("branch", "tag") or not fields[0] or not fields[4]:
            raise ValueError("invalid project list")
        path_value = Path(fields[1]).expanduser()
        if not path_value.is_absolute():
            path_value = Path(__file__).resolve().parents[2] / path_value
        result.append({"name": fields[0], "path": path_value, "repo": fields[2],
                       "scheme": fields[3], "default": fields[4]})
    return result


def _origin(repo, runner, timeout):
    value = runner(["git", "-C", str(repo["path"]), "remote", "get-url", "origin"], timeout,
                   env=_env(repo["path"], runner)).strip()
    pattern = r"(?:https://github\.com/|git@github\.com:|ssh://git@github\.com/)([A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+?)(?:\.git)?"
    match = re.fullmatch(pattern, value)
    if not match or not REPO.fullmatch(match.group(1)):
        raise ValueError("unknown origin")
    return match.group(1)


def _refs(repo, runner, timeout):
    origin = _origin(repo, runner, timeout)
    output = runner(["git", "-C", str(repo["path"]), "ls-remote", "--heads", "--tags", "origin"], timeout,
                    env=_env(repo["path"], runner))
    branches, tags = [], []
    branch_pattern = (r"^refs/heads/k3d-manager-v(\d+)\.(\d+)\.(\d+)$"
                      if repo["scheme"] == "branch" else r"^refs/heads/v(\d+)\.(\d+)\.(\d+)$")
    raw_refs = []
    for line in output.splitlines():
        fields = line.split()
        if len(fields) != 2 or not SHA.fullmatch(fields[0]):
            continue
        sha, ref = fields
        raw_refs.append((sha, ref))
        match = re.fullmatch(branch_pattern, ref)
        if match:
            branches.append((tuple(map(int, match.groups())), "v" + ".".join(match.groups()), sha))
        match = re.fullmatch(r"^refs/tags/v(\d+)\.(\d+)\.(\d+)$", ref)
        if match:
            tags.append((tuple(map(int, match.groups())), "v" + ".".join(match.groups()), sha))
    tag = max(tags, default=None)
    branch = max(branches, default=None)
    selected = branch if branch and (not tag or branch[0] > tag[0]) else tag
    default_head = next((sha for sha, ref in raw_refs if ref == f"refs/heads/{repo['default']}"), None)
    hub = next((sha for sha, ref in raw_refs if ref == "refs/heads/deploy/hub"), None)
    head = branch[2] if branch is not None and selected is branch else default_head
    return {"origin": origin, "version": selected[1] if selected else None,
            "released": tag[1] if tag else None, "head": head, "hub": hub}


def _ci(repo, commit, origin, runner, timeout):
    if not commit or not SHA.fullmatch(commit) or not origin:
        return {"commit": commit if isinstance(commit, str) and SHA.fullmatch(commit) else None,
                "state": "unknown", "passed": None, "failed": None, "total": None}
    try:
        response = runner(["gh", "api", "--paginate", "--slurp",
                           f"repos/{origin}/commits/{commit}/check-runs?per_page=100"], timeout)
        data = json.loads(response)
        pages = data if isinstance(data, list) else [data]
        newest = {}
        for page in pages:
            if not isinstance(page, dict) or not isinstance(page.get("check_runs"), list):
                raise ValueError
            for row in page["check_runs"]:
                if not isinstance(row, dict) or not isinstance(row.get("name"), str):
                    raise ValueError
                name = row["name"]
                row_id = row.get("id") if type(row.get("id")) is int else 0
                old_row = newest.get(name)
                old_id = old_row.get("id") if isinstance(old_row, dict) and type(old_row.get("id")) is int else 0
                newer = row_id > old_id if old_row is not None else True
                if name not in newest or newer:
                    newest[name] = row
        states = [row.get("conclusion") if row.get("status") == "completed" else row.get("status")
                  for row in newest.values()]
        failed = any(state not in PASSED and state not in pr_checks.RUNNING for state in states)
        running = any(state in pr_checks.RUNNING for state in states)
        state = "failed" if failed else "running" if running else "passed" if states else "none"
        failed_jobs = []
        for row in newest.values():
            completed = row.get("completed_at")
            outcome = row.get("conclusion") if row.get("status") == "completed" else row.get("status")
            if outcome in PASSED or outcome in pr_checks.RUNNING:
                continue
            if not isinstance(row.get("app"), dict) or row["app"].get("slug") != "github-actions":
                continue
            if type(row.get("id")) is not int or row["id"] <= 0:
                continue
            try:
                stamp = int(datetime.datetime.fromisoformat(completed.replace("Z", "+00:00")).timestamp())
            except (AttributeError, TypeError, ValueError, OverflowError):
                stamp = None
            failed_jobs.append({"id": row["id"], "name": clean(row["name"], 160), "completed_at": stamp})
        failed_jobs.sort(key=lambda item: item["completed_at"] or 0, reverse=True)
        return {"commit": commit, "state": state, "passed": sum(value in PASSED for value in states),
                "failed": sum(value not in PASSED and value not in pr_checks.RUNNING for value in states),
                "total": len(states), "failed_jobs": failed_jobs[:2], "read_ok": True}
    except Exception:
        return {"commit": commit, "state": "unknown", "passed": None, "failed": None, "total": None,
                "read_ok": False}


def _places(path, names):
    rows = {}
    try:
        for line in Path(path).read_text(encoding="utf-8").splitlines():
            if not line or line.startswith("#"):
                continue
            fields = line.split("|")
            if len(fields) != 3 or fields[2] not in ("hub-ref", "demo-host") or fields[0] not in names or fields[0] in rows:
                raise ValueError
            if not re.fullmatch(r"[A-Za-z0-9][A-Za-z0-9._-]*", fields[1]):
                raise ValueError
            rows[fields[0]] = (fields[1], fields[2])
        return rows, True
    except (OSError, UnicodeError, ValueError):
        return {}, False


def _cache_path():
    base = os.environ.get("XDG_STATE_HOME") or Path.home() / ".local/state"
    return Path(base) / "k3d-manager/trex/projects.json"


def _read_cache(path):
    try:
        value = json.loads(path.read_text(encoding="utf-8"))
        return value if isinstance(value, dict) else {}
    except (OSError, UnicodeError, ValueError, TypeError):
        return {}


def _write_cache(path, data):
    path.parent.mkdir(mode=0o700, parents=True, exist_ok=True)
    os.chmod(path.parent, 0o700)
    descriptor, temporary = tempfile.mkstemp(prefix=".projects-", dir=path.parent)
    try:
        os.fchmod(descriptor, 0o600)
        with os.fdopen(descriptor, "w", encoding="utf-8") as stream:
            json.dump(data, stream, separators=(",", ":"))
            stream.write("\n")
            stream.flush()
            os.fsync(stream.fileno())
        os.replace(temporary, path)
    finally:
        if os.path.exists(temporary):
            os.unlink(temporary)


def _cached(entry, key, now, limit):
    row = entry.get(key) if isinstance(entry, dict) else None
    if not isinstance(row, dict) or type(row.get("time")) not in (int, float):
        return None
    age = now - row["time"]
    if age < 0:
        return None
    value = row.get("value")
    failed = value is None or (key == "ci" and isinstance(value, dict) and value.get("state") == "unknown")
    age_limit = limit if key == "place" or not failed else min(limit, 60)
    return row if age <= age_limit else None


def _log_entry_valid(value, now):
    if not isinstance(value, dict) or value.get("read") not in ("ok", "unknown"):
        return False
    if set(value) != {"time", "read", "one", "two"}:
        return False
    stamp = value.get("time")
    if type(stamp) not in (int, float) or not 0 <= now - stamp:
        return False
    if value.get("read") == "ok":
        return all(isinstance(item, dict) and isinstance(item.get("lines"), list) and
                                    type(item.get("recognised")) is bool and
                                    all(isinstance(line, str) for line in item["lines"])
                   for item in (value.get("one"), value.get("two")))
    if value.get("one") is not None or value.get("two") is not None:
        return False
    return now - stamp < 600


def _fetch_log(repo, job, runner, deadline, now, origin_cache, origin_lock):
    bounded = _limited_runner(runner, deadline, 5)
    with origin_lock:
        if repo["name"] not in origin_cache:
            try:
                origin_cache[repo["name"]] = _origin(repo, bounded, 5)
            except Exception:
                origin_cache[repo["name"]] = None
        origin = origin_cache[repo["name"]]
        if not origin:
            raise ValueError("unknown origin")
    text = bounded(["gh", "api", "--allow-escape-sequences",
                    f"repos/{origin}/actions/jobs/{job['id']}/logs"], 5)
    if len(text.encode("utf-8")) > 5 * 1024 * 1024:
        raise ValueError("log too large")
    cleaned = clean_log(text)
    return {"time": now, "read": "ok", "one": pick(cleaned, 6), "two": pick(cleaned, 3)}


def _read_logs(repos, entries, now, runner, deadline, offline=False):
    if offline:
        return False
    futures = {}
    origin_cache = {}
    origin_locks = {repo["name"]: threading.Lock() for repo in repos}
    executor = concurrent.futures.ThreadPoolExecutor(max_workers=max(1, len(repos) * 2))
    changed = False
    for repo in repos:
        entry = entries[repo["name"]]
        ci_row = _cached(entry, "ci", now, 300)
        ci = ci_row.get("value", {}) if ci_row else {}
        jobs = ci.get("failed_jobs", []) if isinstance(ci, dict) else []
        jobs = [job for job in jobs if isinstance(job, dict) and type(job.get("id")) is int and job["id"] > 0]
        ids = {str(job["id"]) for job in jobs}
        old = entry.get("ci_why")
        why = old if isinstance(old, dict) else {}
        if why is not old:
            entry["ci_why"] = why
            changed = True
        for key in list(why):
            if key not in ids:
                del why[key]
                changed = True
        for job in jobs:
            key = str(job["id"])
            if _log_entry_valid(why.get(key), now):
                continue
            if time.monotonic() >= deadline:
                why[key] = {"time": now, "read": "unknown", "one": None, "two": None}
                changed = True
                continue
            futures[(repo["name"], key)] = executor.submit(_fetch_log, repo, job, runner, deadline, now,
                                                             origin_cache, origin_locks[repo["name"]])
    if futures:
        concurrent.futures.wait(futures.values(), timeout=max(0, deadline - time.monotonic()))
        for (name, key), future in futures.items():
            entry = entries[name]
            if future.done():
                try:
                    entry["ci_why"][key] = future.result()
                except Exception:
                    entry["ci_why"][key] = {"time": now, "read": "unknown", "one": None, "two": None}
            else:
                entry["ci_why"][key] = {"time": now, "read": "unknown", "one": None, "two": None}
            changed = True
        executor.shutdown(wait=False, cancel_futures=True)
    else:
        executor.shutdown(wait=False, cancel_futures=True)
    return changed


def _read_repo(repo, runner, deadline, read_refs, read_ci, cached_refs, cached_ci, now):
    bounded = _limited_runner(runner, deadline, 12)
    result = {}
    network_read = False
    refs = cached_refs
    if read_refs:
        try:
            value = _refs(repo, bounded, 12)
            refs = {key: value[key] for key in ("version", "released", "head", "hub")}
            result["refs"] = {"time": now, "value": refs}
            network_read = True
        except Exception:
            refs = None
            result["refs"] = {"time": now, "value": None}
    head = refs.get("head") if isinstance(refs, dict) else None
    should_read_ci = read_ci or (read_refs and (not isinstance(cached_ci, dict) or cached_ci.get("commit") != head))
    if should_read_ci:
        if not head or not SHA.fullmatch(head):
            ci = {"commit": None, "state": "unknown", "passed": None, "failed": None, "total": None}
        else:
            try:
                origin = _origin(repo, bounded, 12)
                ci = _ci(repo, head, origin, bounded, 12)
            except Exception:
                ci = {"commit": head, "state": "unknown", "passed": None, "failed": None,
                      "total": None, "read_ok": False}
        network_read = network_read or ci.pop("read_ok", False)
        result["ci"] = {"time": now, "value": ci}
    result["_network_read"] = network_read
    return result


def _read_place(place, runner, deadline):
    bounded = _limited_runner(runner, deadline, 14)
    output = bounded(["ssh", "-o", "BatchMode=yes", "-o", "ConnectTimeout=10", place,
                      "KUBECONFIG=$HOME/.kube/config kubectl -n stock-demo get configmap demo-host-deploys -o jsonpath={.data.current}"],
                     14).strip()
    return output if SHA.fullmatch(output) else None


def _read_ledger(path, names, events=None):
    try:
        grouped = {}
        if events is None:
            events = []
            for line in path.read_text(encoding="utf-8").splitlines():
                event = json.loads(line)
                if not isinstance(event, dict):
                    raise ValueError
                events.append(event)
        for event in events:
            key = (event.get("version"), event.get("slug"))
            grouped.setdefault(key, []).append(event)
        statuses = {name: {"fail": False, "running": 0} for name in names}
        for events in grouped.values():
            starts = [event for event in events if event.get("event") == "start"]
            if not starts or any(event.get("event") in ("land", "abandon", "close") for event in events):
                continue
            project = next((event.get("project") for event in events if event.get("project")), "k3d-manager")
            if project not in statuses:
                continue
            roles = [event.get("role") for event in events if event.get("event") in ("start", "link") and event.get("role")]
            if roles and roles[-1] in ("review", "verify"):
                continue
            life = [event.get("event") for event in events
                    if event.get("event") in ("start", "resume", "codex_exit", "agent_exit")]
            if not life:
                raise ValueError
            if life[-1] in ("codex_exit", "agent_exit"):
                statuses[project]["fail"] = True
            else:
                statuses[project]["running"] += 1
        return statuses, True
    except (OSError, UnicodeError, ValueError, TypeError):
        return {name: {"fail": False, "running": 0} for name in names}, False


def _repo_word_pattern(name):
    return re.compile(r"(?<![A-Za-z0-9_-])" + re.escape(name) + r"(?![A-Za-z0-9_-])", re.IGNORECASE)


def _bug_owners(file_name, lines, names):
    header_lines = [line for line in lines
                    if re.match(r"^\*\*(?:Repo(?:s|sitory)?|Project)(?:\b|[: (/-])", line)]
    named = {name for name in names if any(_repo_word_pattern(name).search(line) for line in header_lines)}
    if named:
        return named
    stem = re.sub(r"^\d{4}-\d{2}-\d{2}-", "", file_name)
    owners = set()
    for name in names:
        prefixes = [name]
        if name == "tw-stock-demo":
            prefixes.append("tw-stock")
        if name == "t-rex":
            prefixes.append("trex")
        if any(stem == prefix or stem.startswith(prefix + "-") for prefix in prefixes):
            owners.add(name)
    return owners or ({"k3d-manager"} if "k3d-manager" in names else set())


def _read_bugs(directory, names):
    try:
        files = sorted(path for path in directory.glob("*.md") if path.is_file())
        if not files:
            raise ValueError
        failed = {name: False for name in names}
        for file in files:
            lines = file.read_text(encoding="utf-8").splitlines()
            owners = _bug_owners(file.name, lines, names)
            status = next((line.removeprefix("**Status:**").strip() for line in lines
                           if line.startswith("**Status:**")), None)
            if status is None:
                date = re.match(r"(\d{4}-\d{2}-\d{2})", file.name)
                is_open = not date or date.group(1) >= "2026-11-01"
            else:
                is_open = status.startswith(("OPEN", "REOPENED"))
            if not is_open:
                continue
            priority = next((re.match(r"^\*\*Priority:\*\*\s*\**(P[0-3])\b", line)
                             for line in lines if line.startswith("**Priority:**")), None)
            if not priority or priority.group(1) in ("P0", "P1"):
                for owner in owners:
                    failed[owner] = True
        return failed, True
    except (OSError, UnicodeError, ValueError, TypeError):
        return {name: False for name in names}, False


def _check_rows(ci, dispatch, bugs):
    ci_state = ci.get("state", "unknown")
    if ci_state == "passed":
        passed = ci.get("passed")
        detail = "1 check passed" if passed == 1 else f"{passed} checks passed"
        ci_result = "pass"
    elif ci_state == "failed":
        failed = ci.get("failed") or 0
        detail = f"1 of {ci.get('total')} checks failed" if failed == 1 else f"{failed} of {ci.get('total')} checks failed"
        ci_result = "fail"
    elif ci_state == "none":
        ci_result, detail = "fail", "no CI"
    elif ci_state == "running":
        ci_result, detail = "fail", "still running"
    else:
        ci_result, detail = "unknown", "unknown"
    rows = [{"name": "ci", "result": ci_result, "detail": detail}]
    if not dispatch["known"]:
        rows.append({"name": "dispatches", "result": "unknown", "detail": "unknown"})
    elif dispatch["fail"]:
        rows.append({"name": "dispatches", "result": "fail", "detail": "build exited without landing"})
    else:
        running = dispatch["running"]
        detail = "1 task still running" if running == 1 else f"{running} tasks still running" if running else "no finished build awaiting land"
        rows.append({"name": "dispatches", "result": "pass", "detail": detail})
    if not bugs["known"]:
        rows.append({"name": "bugs", "result": "unknown", "detail": "unknown"})
    elif bugs["fail"]:
        rows.append({"name": "bugs", "result": "fail", "detail": "open P0/P1 bug"})
    else:
        rows.append({"name": "bugs", "result": "pass", "detail": "no open P0/P1 bugs"})
    return rows


def _promote(head, commit, ahead, places_ok, has_place, checks):
    if not places_ok or not head:
        return "unknown"
    if not has_place:
        return "not_used"
    if commit is None:
        return "unknown"
    if commit == head:
        return "nothing"
    if ahead is None or ahead == 0:
        return "unknown"
    if any(row["result"] == "fail" for row in checks):
        return "not_ready"
    if any(row["result"] == "unknown" for row in checks):
        return "unknown"
    return "ready"


def collect(runner=_run, now=None, offline=False, deadline=None):
    now = time.time() if now is None else now
    deadline = time.monotonic() + 15 if deadline is None else deadline
    root = Path(__file__).resolve().parents[2]
    projects_path = Path(os.environ.get("K3DM_PROJECTS_LIST", root / "scripts/etc/projects.list"))
    repos = _projects(projects_path)
    names = [repo["name"] for repo in repos]
    places, places_ok = _places(os.environ.get("K3DM_PROJECT_PLACES_LIST", root / "scripts/etc/project-places.list"), set(names))
    cache_path = _cache_path()
    lock_path = cache_path.with_name("projects.lock")
    cache_path.parent.mkdir(mode=0o700, parents=True, exist_ok=True)
    os.chmod(cache_path.parent, 0o700)
    lock_fd = os.open(lock_path, os.O_CREAT | os.O_RDWR, 0o600)
    os.fchmod(lock_fd, 0o600)
    lock = os.fdopen(lock_fd, "r+")
    held = False
    try:
        try:
            fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
            held = True
        except BlockingIOError:
            pass
        cache = _read_cache(cache_path)
        entries = {name: dict(cache.get(name, {})) for name in names}
        plans = {}
        place_names = []
        if held and not offline:
            for repo in repos:
                name = repo["name"]
                entry = entries[name]
                refs_row = _cached(entry, "refs", now, 300)
                ci_row = _cached(entry, "ci", now, 300)
                refs = refs_row.get("value") if refs_row and isinstance(refs_row.get("value"), dict) else None
                head = refs.get("head") if refs else None
                refresh_refs = refs_row is None
                ci_value = ci_row.get("value") if ci_row else None
                refresh_ci = ci_row is None or (not refresh_refs and
                    (not isinstance(ci_value, dict) or ci_value.get("commit") != head))
                if refresh_refs or refresh_ci:
                    plans[name] = (refresh_refs, refresh_ci, refs, ci_row)
            for name, place in places.items():
                if place[1] != "demo-host":
                    continue
                if _cached(entries[name], "place", now, 600) is None:
                    entries[name]["place"] = {"time": now, "value": None}
                    place_names.append(name)
            if place_names:
                _write_cache(cache_path, entries)
        else:
            plans = {}
        futures = {}
        network_read = set()
        executor = None
        if held and not offline and (plans or place_names):
            executor = concurrent.futures.ThreadPoolExecutor(max_workers=max(1, len(plans) + len(place_names)))
            for repo in repos:
                if repo["name"] not in plans:
                    continue
                read_refs, read_ci, refs, ci_row = plans[repo["name"]]
                cached_ci = ci_row.get("value") if ci_row else None
                futures[repo["name"]] = executor.submit(_read_repo, repo, runner, deadline,
                                                        read_refs, read_ci, refs, cached_ci, now)
            for name in place_names:
                futures["place:" + name] = executor.submit(_read_place, places[name][0], runner, deadline)
        if futures:
            concurrent.futures.wait(futures.values(), timeout=max(0, deadline - time.monotonic()))
        for name, future in futures.items():
            if name.startswith("place:"):
                repo_name = name.removeprefix("place:")
                if future.done():
                    try:
                        entries[repo_name]["place"] = {"time": now, "value": future.result()}
                        network_read.add(repo_name)
                    except Exception:
                        entries[repo_name]["place"] = {"time": now, "value": None}
                continue
            read_refs, read_ci, _, ci_row = plans[name]
            if future.done():
                try:
                    result = future.result()
                except Exception:
                    result = {}
            else:
                result = {}
            if result.get("_network_read"):
                network_read.add(name)
            if read_refs:
                entries[name]["refs"] = result.get("refs", {"time": now, "value": None})
            refs_row = _cached(entries[name], "refs", now, 300)
            refs_value = refs_row.get("value") if refs_row and isinstance(refs_row.get("value"), dict) else None
            present_head = refs_value.get("head") if refs_value else None
            ci_value = ci_row.get("value") if ci_row else None
            should_read_ci = read_ci or (read_refs and
                (not isinstance(ci_value, dict) or ci_value.get("commit") != present_head))
            if should_read_ci:
                entries[name]["ci"] = result.get("ci", {"time": now,
                    "value": {"commit": present_head if isinstance(present_head, str) else None,
                              "state": "unknown", "passed": None, "failed": None, "total": None}})
        if executor:
            executor.shutdown(wait=False, cancel_futures=True)
        if held and not offline:
            _write_cache(cache_path, entries)
            log_deadline = deadline - min(3, max(0, deadline - time.monotonic()) / 2)
            if _read_logs(repos, entries, now, runner, log_deadline):
                _write_cache(cache_path, entries)

        worktree_root = Path(os.environ.get("K3DM_WORKTREE_ROOT", Path.home() / ".local/share/k3d-manager/worktrees"))
        ledger_path = worktree_root / "ledger.jsonl"
        try:
            ledger_events = []
            for line in ledger_path.read_text(encoding="utf-8").splitlines():
                event = json.loads(line)
                if not isinstance(event, dict):
                    raise ValueError
                ledger_events.append(event)
            ledger_read_ok = True
        except (OSError, UnicodeError, ValueError, TypeError):
            ledger_events, ledger_read_ok = [], False
        ledger, ledger_ok = _read_ledger(ledger_path, names, ledger_events) if ledger_read_ok else (
            {name: {"fail": False, "running": 0} for name in names}, False)
        bug_states, bugs_ok = _read_bugs(root / "docs/bugs", names)
        bug_facts, _ = trex_bugs.collect(root, names, ledger_events if ledger_read_ok else None,
                                         worktree_root, now)
        output = []
        for repo in repos:
            name = repo["name"]
            entry = entries[name]
            refs_row = _cached(entry, "refs", now, 300)
            refs = refs_row.get("value") if refs_row and isinstance(refs_row.get("value"), dict) else {}
            head = refs.get("head") if isinstance(refs.get("head"), str) and SHA.fullmatch(refs["head"]) else None
            ci_row = _cached(entry, "ci", now, 300)
            ci = ci_row.get("value") if ci_row and isinstance(ci_row.get("value"), dict) else {}
            if not head or ci.get("commit") != head:
                ci = {"state": "unknown", "passed": None, "total": None}
            spec = places.get(name)
            if spec and spec[1] == "demo-host":
                place_row = _cached(entry, "place", now, 600)
                commit = place_row.get("value") if place_row else None
                checked_place = place_row.get("time") if place_row else None
            elif spec and spec[1] == "hub-ref":
                commit = refs.get("hub")
                checked_place = refs_row.get("time") if refs_row else None
            else:
                commit = None
                checked_place = None
            allowed_fetch = held and not offline and name in network_read and time.monotonic() < deadline
            ahead = _ahead(repo, commit, head, _limited_runner(runner, deadline, 12), 12, allowed_fetch) if spec else None
            checks = _check_rows(ci, {**ledger.get(name, {"fail": False, "running": 0}), "known": ledger_ok},
                                 {"fail": bug_states.get(name, False), "known": bugs_ok})
            promote = _promote(head, commit, ahead, places_ok, spec is not None, checks)
            task = None
            task_read = "ok" if ledger_read_ok else "unknown"
            if ledger_read_ok:
                try:
                    local_runner = _limited_runner(runner, deadline, 12)
                    pair_cache = {}
                    def contains(base, candidate):
                        if not SHA.fullmatch(base or "") or not SHA.fullmatch(candidate or ""):
                            return "unknown"
                        key = (base, candidate)
                        if key in pair_cache:
                            return pair_cache[key]
                        if len(pair_cache) >= 4:
                            return "unknown"
                        try:
                            value = local_runner(["git", "-C", str(repo["path"]), "rev-list", "--count",
                                                 f"{base}..{candidate}"], 12,
                                                env=_env())
                            value = value.strip()
                            result = "yes" if value == "0" else "no" if re.fullmatch(r"[1-9][0-9]*", value) else "unknown"
                        except Exception:
                            result = "unknown"
                        pair_cache[key] = result
                        return result
                    place_info = ({"kind": spec[1], "commit": commit} if spec else None)
                    task = trex_steps.collect(ledger_events, name, root, head, ci, place_info, places_ok,
                                              {"state": promote, "checks": checks}, contains, now,
                                              entry.get("ci_why"), worktree_root)
                except Exception:
                    task, task_read = None, "unknown"
            place_rows = []
            if spec:
                place_rows.append({"place": clean(spec[0], 100),
                                   "commit": commit if isinstance(commit, str) and SHA.fullmatch(commit) else None,
                                   "ahead": ahead, "checked_ts": checked_place})
            output.append({"name": clean(name, 100),
                           "version": clean(refs.get("version"), 100) if refs.get("version") else None,
                           "released": clean(refs.get("released"), 100) if refs.get("released") else None,
                           "head": head, "ci": {"state": ci.get("state", "unknown"),
                                                   "passed": ci.get("passed"), "total": ci.get("total")},
                           "places": place_rows,
                           "promote": {"state": promote, "ahead": ahead, "checks": checks},
                           "checked_ts": refs_row.get("time") if refs_row else None,
                           "task": task, "task_read": task_read, "bugs": bug_facts[name]})
        return output
    finally:
        lock.close()


def _ahead(repo, commit, head, runner, timeout, allowed):
    if not commit or not head or not SHA.fullmatch(commit) or not SHA.fullmatch(head):
        return None
    if commit == head:
        return 0
    base = ["git", "-C", str(repo["path"])]
    env = _env(repo["path"], runner)
    for sha in (commit, head):
        try:
            runner(base + ["cat-file", "-e", sha + "^{commit}"], timeout, env=env)
        except Exception:
            if not allowed:
                return None
            try:
                runner(base + ["-c", "gc.auto=0", "-c", "maintenance.auto=0", "fetch", "--quiet", "--no-tags",
                               "--no-write-fetch-head", "--refmap=", "origin", sha], timeout, env=env)
            except Exception:
                return None
    try:
        count = int(runner(base + ["rev-list", "--count", f"{commit}..{head}"], timeout, env=env).strip())
        return count if count > 0 else None
    except Exception:
        return None
