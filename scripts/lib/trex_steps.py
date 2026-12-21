"""Pure local projection of dispatch ledger tasks into eight waiting-page steps."""
import re
from pathlib import Path

from chat_questions import clean
from trex_error_lines import clean_log, pick, read_land_log

STEPS = ("plan", "review", "approve", "code", "build", "promote", "deploy", "live")
PLAN = re.compile(r"^docs/(?:plans|bugs)/[A-Za-z0-9._-]+\.md$")
BRIEF_PLAN = re.compile(r"(?<![A-Za-z0-9_./-])docs/(?:plans|bugs)/[A-Za-z0-9._-]+?\.md(?![A-Za-z0-9_-]|\.[A-Za-z0-9])")
SHA = re.compile(r"^[0-9a-f]{40}$")
LIFE = {"start", "resume", "codex_exit", "agent_exit", "land_refused", "land", "state_mark"}


def _read(path, root, cache=None):
    if cache is not None and path in cache:
        return cache[path]
    try:
        candidate = root / path
        resolved_root = root.resolve(strict=True)
        resolved = candidate.resolve(strict=True)
        if not resolved.is_relative_to(resolved_root) or not resolved.is_file() or resolved.stat().st_size > 1024 * 1024:
            result = None
        else:
            result = resolved.read_text(encoding="utf-8")
    except (OSError, UnicodeError, ValueError, RuntimeError):
        result = None
    if cache is not None:
        cache[path] = result
    return result


def _valid_ts(value, now):
    return value if type(value) is int and value <= now else None


def _since(row, now):
    return _valid_ts(row.get("ts"), now) if row else None


def _header(text):
    lines = []
    for line in text.splitlines():
        if line.startswith("## "):
            break
        lines.append(line)
    return lines


def _approved(text):
    header = "\n".join(_header(text))
    return bool(re.search(r"(?m)^\*\*Intent approved:\*\*\s*[^,\n]+,\s*\d{4}-\d{2}-\d{2}\s*$", header))


def _waiting_operator(text):
    return any(line.startswith("**Waiting on:** operator decision") for line in _header(text))


def _events(events, now):
    groups = {}
    for row in events:
        if type(row.get("ts")) is int and _valid_ts(row.get("ts"), now) is None:
            continue
        groups.setdefault((row.get("version"), row.get("slug")), []).append(row)
    return groups


def _last(rows, names):
    return next((row for row in reversed(rows) if row.get("event") in names), None)


def _task(events, root, project_name, now):
    read_cache = {}
    groups = _events(events, now)
    builds, reviews = [], []
    for (version, slug), rows in groups.items():
        starts = [r for r in rows if r.get("event") == "start"]
        if not starts or not isinstance(slug, str) or not slug:
            continue
        project = next((r.get("project") for r in reversed(rows) if r.get("project")), "k3d-manager")
        if project != project_name:
            continue
        role = next((r.get("role") for r in reversed(rows) if r.get("event") in ("start", "link") and r.get("role")), None)
        abandoned = any(r.get("event") == "abandon" for r in rows)
        land_index = next((i for i in range(len(rows) - 1, -1, -1) if rows[i].get("event") == "land"), None)
        landed = rows[land_index] if land_index is not None else None
        if landed and any(row.get("event") in ("start", "resume") for row in rows[land_index + 1:]):
            landed = None
        if role == "review":
            start_ts = _valid_ts(starts[0].get("ts"), now)
            if abandoned or (start_ts is not None and now - start_ts > 30 * 86400):
                continue
            brief = starts[-1].get("spec")
            if not isinstance(brief, str) or not (PLAN.fullmatch(brief) or re.fullmatch(r"docs/reviews/[A-Za-z0-9._-]+\.md", brief)):
                continue
            text = _read(brief, root, read_cache)
            plan = None
            if text:
                for match in BRIEF_PLAN.finditer(text):
                    name = match.group()
                    if Path(name).name.startswith("review-"):
                        continue
                    if _read(name, root, read_cache) is not None:
                        plan = name
                        break
            parent = next((r.get("parent") for r in reversed(rows) if r.get("event") in ("start", "link") and r.get("parent")), None)
            state_row = _last(rows, {"start", "resume", "codex_exit", "agent_exit"})
            reviews.append(dict(project=project, version=version, slug=slug, rows=rows, plan_path=plan,
                                parent=parent, state_row=state_row))
        elif role not in ("verify",):
            dropped = abandoned or (any(r.get("event") == "close" for r in rows) and not landed)
            spec = starts[-1].get("spec")
            text = _read(spec, root, read_cache) if isinstance(spec, str) and PLAN.fullmatch(spec) else None
            moved_values = [_valid_ts(r.get("ts"), now) for r in rows if r.get("event") in LIFE]
            moved_ts = max((v for v in moved_values if v is not None), default=None)
            builds.append(dict(project=project, version=version, slug=slug, rows=rows, dropped=dropped,
                               plan_path=spec if text is not None else None, plan_text=text, landed=landed,
                               moved_ts=moved_ts))
    for review in reviews:
        if review["plan_path"] or not review["parent"]:
            continue
        parent_builds = [b for b in builds if b["slug"] == review["parent"] and not b["dropped"] and b["plan_path"]]
        if parent_builds:
            parent_builds.sort(key=lambda b: (b["moved_ts"] is not None, b["moved_ts"] or 0, b["slug"]))
            review["plan_path"] = parent_builds[-1]["plan_path"]
    def review_move(review):
        values = [_valid_ts(row.get("ts"), now) for row in review["rows"] if row.get("event") in LIFE]
        return max((value for value in values if value is not None), default=None)
    reviews.sort(key=lambda r: (review_move(r) is not None, review_move(r) or 0, r["slug"]))
    tasks = []
    for b in builds:
        if b["dropped"]:
            continue
        attached = [r for r in reviews if r["project"] == b["project"] and r["plan_path"] == b["plan_path"] and b["plan_path"]]
        tasks.append(_make_task(b, attached, b["plan_path"], b["plan_text"]))
    plans_with_build = {(b["project"], b["plan_path"]) for b in builds if b["plan_path"]}
    for project, plan in {(r["project"], r["plan_path"]) for r in reviews if r["plan_path"]} - plans_with_build:
        rs = [r for r in reviews if r["project"] == project and r["plan_path"] == plan]
        tasks.append(_make_task(None, rs, plan, _read(plan, root, read_cache)))
    return tasks


def _make_task(build, reviews, plan_path, text):
    rows = (build["rows"] if build else []) + [x for review in reviews for x in review["rows"]]
    move = [r.get("ts") for r in rows if r.get("event") in LIFE and type(r.get("ts")) is int]
    title = next((line[2:].strip() for line in (text or "").splitlines() if line.startswith("# ")), None)
    slug = build["slug"] if build else max(reviews, key=lambda r: max((x.get("ts", 0) for x in r["rows"] if type(x.get("ts")) is int), default=0))["slug"]
    return {"slug": clean(slug, 160), "title": clean(title or slug, 160), "needs_operator": False,
            "moved_ts": max(move) if move else None, "current": None, "steps": [],
            "_build": build, "_reviews": reviews, "_plan_path": plan_path, "_plan_text": text,
            "_raw_slug": slug, "_raw_version": build["version"] if build else reviews[0]["version"]}


def _step(state, detail=None, since=None):
    row = {"state": state, "detail": clean(detail, 120) if detail else None, "since_ts": since}
    return row


def _review_state(reviews, started, now):
    if not reviews:
        return _step("unknown" if started else "pending", "no record" if started else None)
    states = []
    for r in reviews:
        tail = r["state_row"]
        if not tail:
            continue
        if tail.get("event") in ("codex_exit", "agent_exit"):
            code = tail.get("exit")
            states.append(("done" if type(code) is int and code == 0 else "failed",
                           f"{sum(1 for x in reviews if x['state_row'] and x['state_row'].get('event') in ('codex_exit','agent_exit') and type(x['state_row'].get('exit')) is int and x['state_row'].get('exit') == 0)} reviews finished" if type(code) is int and code == 0 else f"review stopped, code {code if type(code) is int else '?'}", _since(tail, now)))
        else:
            states.append(("running", "review running", _since(tail, now)))
    if not started:
        running = [s for s in states if s[0] == "running"]
        if running:
            return _step("running", "review running", running[-1][2])
        return _step(*states[-1]) if states else _step("unknown", "no record")
    done = [s for s in states if s[0] == "done"]
    return _step("done", done[-1][1], done[-1][2]) if done else _step("unknown")


def _steps(task, root, head, ci, place, places_ok, promote, contains, now, ci_why=None,
           worktree_root=None):
    b, rs = task["_build"], task["_reviews"]
    started = b is not None
    text = task["_plan_text"]
    header = _header(text or "")
    plan = _step("unknown") if text is None else _step("done", "spec found") if any(x.startswith("**Status:**") for x in header) else _step("unknown")
    review = _review_state(rs, started, now)
    approved = bool(text and _approved(text))
    waiting = bool(text and _waiting_operator(text))
    approve = (_step("unknown") if text is None else _step("done") if approved else
               _step("unknown", "no record") if started else _step("waiting") if waiting else _step("pending"))
    rows = b["rows"] if b else []
    land = b["landed"] if b else None
    last_code = _last(rows, {"start", "resume", "codex_exit", "agent_exit", "land_refused"})
    if not started: code = _step("pending")
    elif land:
        commit = land.get("commit")
        code = _step("done", "landed " + commit[:8] if isinstance(commit, str) and SHA.fullmatch(commit) else "landed", _since(land, now))
    elif last_code and last_code.get("event") == "land_refused": code = _step("failed", "landing refused", _since(last_code, now))
    elif last_code and last_code.get("event") in ("codex_exit", "agent_exit"):
        n = last_code.get("exit")
        if type(n) is int and n == 0:
            code = _step("running", "finished, being checked", _since(last_code, now))
        else:
            code = _step("failed", f"worker stopped, code {n if type(n) is int else '?'}", _since(last_code, now))
    else: code = _step("running", "worker running" if not last_code or last_code.get("event") in ("start", "resume") else "finished, being checked", _since(last_code, now))
    commit = land.get("commit") if land else None
    if not land: build = _step("pending")
    elif not SHA.fullmatch(commit or "") or not SHA.fullmatch(head or ""): build = _step("unknown")
    else:
        relation = contains(head, commit)
        state = ci.get("state") if relation == "yes" else "unknown"
        build = _step({"passed":"done", "running":"running", "failed":"failed", "none":"not_used"}.get(state, "unknown"), "no CI" if state == "none" else None)
    if not places_ok: promote_step = _step("unknown")
    elif not place: promote_step = _step("not_used")
    elif not land: promote_step = _step("pending")
    elif not isinstance(place["commit"], str) or not SHA.fullmatch(place["commit"]) or not SHA.fullmatch(head or ""): promote_step = _step("unknown")
    else:
        relation = contains(place["commit"], commit) if SHA.fullmatch(commit or "") else "unknown"
        if relation == "yes": promote_step = _step("done")
        elif relation == "unknown" or contains(head, commit) != "yes": promote_step = _step("unknown")
        elif promote.get("state") == "ready": promote_step = _step("waiting", since=_since(land, now))
        elif promote.get("state") == "not_ready":
            fail = next((x.get("detail") for x in promote.get("checks", []) if x.get("result") == "fail"), None)
            promote_step = _step("pending", fail)
        else: promote_step = _step("unknown")
    land_pos = max((i for i, row in enumerate(rows) if row.get("event") == "land"), default=-1)
    if not places_ok: deploy = _step("unknown")
    elif not place: deploy = _step("not_used")
    elif land and any(i > land_pos and x.get("event") == "state_mark" and x.get("state") == "deployed"
                      for i, x in enumerate(rows)):
        mark = next(x for i, x in reversed(list(enumerate(rows))) if i > land_pos and
                    x.get("event") == "state_mark" and x.get("state") == "deployed")
        deploy = _step("done", since=_since(mark, now))
    elif promote_step["state"] == "done": deploy = _step("done" if place.get("kind") == "demo-host" else "unknown", None if place.get("kind") == "demo-host" else "ArgoCD cannot be read from here")
    elif promote_step["state"] == "unknown": deploy = _step("unknown")
    else: deploy = _step("pending")
    mark = next((x for i, x in reversed(list(enumerate(rows))) if land and i > land_pos and
                 x.get("event") == "state_mark" and x.get("state") == "live_verified" and _since(x, now) is not None), None)
    live = _step("done", since=_since(mark, now)) if mark else _step("pending" if not land or deploy["state"] == "pending" else "unknown", "not recorded" if land and deploy["state"] != "pending" else None)
    if build["state"] == "failed":
        jobs = ci.get("failed_jobs", [])
        jobs = [job for job in jobs[:2] if isinstance(job, dict)] if isinstance(jobs, list) else []
        if not jobs:
            build["why"] = {"what": "CI", "ts": None, "text": "No details recorded.",
                            "lines": [], "recognised": False, "read": "none"}
        else:
            def valid_hint(job):
                item = ci_why.get(str(job.get("id"))) if isinstance(ci_why, dict) else None
                if not isinstance(item, dict) or item.get("read") != "ok":
                    return None
                return item
            hints = [valid_hint(job) for job in jobs]
            pick_key = "one" if len(jobs) == 1 else "two"
            selected = []
            for hint in hints:
                result = hint.get(pick_key) if isinstance(hint, dict) else None
                if (isinstance(result, dict) and isinstance(result.get("lines"), list) and
                        type(result.get("recognised")) is bool and
                        all(isinstance(line, str) for line in result["lines"])):
                    selected.append({"lines": [clean(line, 160) for line in result["lines"]],
                                     "recognised": result["recognised"]})
            complete = len(selected) == len(jobs)
            names = ", ".join(clean(job.get("name") if isinstance(job.get("name"), str) else "CI", 160)
                               for job in jobs)
            build["why"] = {"what": clean(names, 160),
                            "ts": jobs[0].get("completed_at") if type(jobs[0].get("completed_at")) is int else None,
                            "text": None,
                            "lines": [line for item in selected for line in item["lines"]][:6],
                            "recognised": bool(complete and all(item["recognised"] for item in selected)),
                            "read": "ok" if selected else "unknown"}
    if code["state"] == "failed":
        if last_code and last_code.get("event") == "land_refused":
            reason = last_code.get("reason")
            ts = last_code.get("ts") if type(last_code.get("ts")) is int else None
            if reason in ("tests", "fast-gate"):
                file_text = read_land_log(worktree_root, task.get("_raw_version"), task.get("_raw_slug"),
                                          reason, last_code.get("validation"))
                picked = pick(clean_log(file_text), 6) if file_text is not None else None
                code["why"] = {"what": clean("landing refused: fast gate" if reason == "fast-gate"
                                              else "landing refused: tests", 160),
                               "ts": ts, "text": None,
                               "lines": picked["lines"] if picked else [],
                               "recognised": picked["recognised"] if picked else False,
                               "read": "ok" if picked else "unknown"}
            else:
                sentences = {
                    "scope": "It changed files that are not in its plan.",
                    "rebase": "It no longer fits on the branch.",
                    "target_diverged": "The branch changed meanwhile.",
                    "target_rewritten": "The branch changed meanwhile.",
                    "target_moved_during_land": "The branch changed meanwhile.",
                    "hidden_text": "It holds hidden characters.",
                    "test-lock-timeout": "Another test run used the computer too long.",
                }
                sentence = sentences.get(reason, "No details recorded.") if isinstance(reason, str) else "No details recorded."
                code["why"] = {"what": "landing refused", "ts": ts,
                               "text": clean(sentence, 160), "lines": [], "recognised": False,
                               "read": "none"}
        elif last_code and last_code.get("event") in ("codex_exit", "agent_exit"):
            exit_code = last_code.get("exit")
            shown = str(exit_code) if type(exit_code) is int else "?"
            code["why"] = {"what": "worker", "ts": last_code.get("ts") if type(last_code.get("ts")) is int else None,
                           "text": f"The worker stopped with code {shown}.", "lines": [],
                           "recognised": False, "read": "none"}
    if review["state"] == "failed":
        failed_review = next((item for item in reversed(rs)
                              if item.get("state_row") and
                              item["state_row"].get("event") in ("codex_exit", "agent_exit") and
                              (type(item["state_row"].get("exit")) is not int or
                               item["state_row"].get("exit") != 0)), None)
        row = failed_review["state_row"] if failed_review else None
        exit_code = row.get("exit") if row else None
        shown = str(exit_code) if type(exit_code) is int else "?"
        review["why"] = {"what": "review", "ts": row.get("ts") if row and type(row.get("ts")) is int else None,
                          "text": f"The review stopped with code {shown}.", "lines": [],
                          "recognised": False, "read": "none"}
    return [plan, review, approve, code, build, promote_step, deploy, live]


def collect(events, project, root, head, ci, place, places_ok, promote, contains, now, ci_why=None,
            worktree_root=None):
    """Return selected task, with fail-closed parsing and per-call supplied local checks."""
    if isinstance(events, Exception):
        raise events
    tasks = _task(events, Path(root), project, now)
    if not tasks:
        return None
    tasks = [t for t in tasks if t["moved_ts"] is None or t["moved_ts"] <= now]
    if not tasks:
        return None
    tasks.sort(key=lambda t: (t["moved_ts"] is not None, t["moved_ts"] or 0, t["slug"]))
    newest = tasks[-1]
    waiting = [t for t in tasks if t["_build"] is None and t["_plan_text"] and _waiting_operator(t["_plan_text"]) and
               not _approved(t["_plan_text"])]
    selected = waiting[-1] if waiting else newest
    candidate = next((t for t in reversed(tasks) if t["_build"] and t["_build"]["landed"]), None)

    def finish(task):
        task["steps"] = _steps(task, Path(root), head, ci or {}, place, places_ok, promote or {}, contains,
                               now, ci_why, worktree_root)
        for step, value in zip(STEPS, task["steps"]):
            value["step"] = step
        task["current"] = next((x["step"] for x in task["steps"] if x["state"] in ("running", "waiting", "failed", "pending")), None)
        task["needs_operator"] = any(x["state"] == "waiting" for x in task["steps"])
        return task

    if not waiting and candidate and (promote or {}).get("state") == "ready":
        candidate = finish(candidate)
        if candidate["steps"][5]["state"] == "waiting":
            selected = candidate
    if selected is not candidate or not selected["steps"]:
        selected = finish(selected)
    for key in ("_build", "_reviews", "_plan_path", "_plan_text", "_raw_slug", "_raw_version"):
        selected.pop(key)
    return selected
