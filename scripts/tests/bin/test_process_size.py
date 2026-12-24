import datetime as dt
import json
import os
import plistlib
import subprocess
import sys
import time
from pathlib import Path
from zoneinfo import ZoneInfo

import pytest

ROOT = Path(__file__).resolve().parents[3]
TOOL = ROOT / "bin/k3dm-process-size"
sys.path.insert(0, str(ROOT / "scripts/lib"))
import process_size as ps


@pytest.fixture(autouse=True)
def los_angeles_tz(monkeypatch):
    monkeypatch.setenv("TZ", "America/Los_Angeles")
    time.tzset()
    yield
    monkeypatch.undo()
    time.tzset()


def scratch(tmp_path):
    repo = tmp_path / "repo"
    repo.mkdir()
    (repo / "docs/process").mkdir(parents=True)
    (repo / "docs/plans").mkdir(parents=True)
    (repo / "docs/bugs").mkdir(parents=True)
    (repo / "docs/process/rules.md").write_text("## One\n")
    subprocess.run(["git", "init", "-q", str(repo)], check=True)
    subprocess.run(["git", "-C", str(repo), "add", "docs"], check=True)
    commit(repo, "2026-10-01T12:00:00-0700", "seed")
    ledger = tmp_path / "ledger.jsonl"
    ledger.write_text("")
    home = tmp_path / "home"
    home.mkdir()
    assert repo.is_relative_to(tmp_path)
    assert ledger.is_relative_to(tmp_path)
    assert home.is_relative_to(tmp_path)
    return repo, ledger, home


def commit(repo, stamp, message):
    env = dict(os.environ, GIT_AUTHOR_DATE=stamp, GIT_COMMITTER_DATE=stamp)
    subprocess.run(["git", "-C", str(repo), "add", "docs"], check=True)
    subprocess.run(["git", "-C", str(repo), "-c", "user.name=test", "-c", "user.email=test@example.invalid", "commit", "-qm", message], check=True, env=env)


def cli(repo, ledger, home, *args, env=None):
    child_env = dict(os.environ, HOME=str(home), **(env or {}))
    return subprocess.run([str(TOOL), "--repo", str(repo), "--ledger", str(ledger), "--out", str(repo / "out"), *args], text=True, capture_output=True, env=child_env)


def test_T1_approvals(tmp_path):
    repo, ledger, home = scratch(tmp_path)
    docs = {
        "a.md": "**Intent approved:** operator, 2026-11-02\n",
        "b.md": "**Scope addition:** operator, 2026-11-03\n",
        "c.md": "**Approval:** operator, 2026-10-30 and operator, 2026-11-30\n",
        "d.md": "**Approval:** operator, 2026-11-04 and operator, 2026-11-20\n",
        "e.md": "**Intent approval words:** operator, 2026-11-05\n",
        "review-x.md": "**Approval:** operator, 2026-11-06\n",
        "release-x-review.md": "**Approval:** operator, 2026-11-07\n",
        "x-review-fixes.md": "**Approval:** operator, 2026-11-08\n",
        "preview-only.md": "**Approval:** operator, 2026-11-09\n",
        "upper.md": "**Approval:** OPERATOR, 2026-11-11\n",
        "mid.md": "Text **Approval:** operator, 2026-11-12\n",
        "old.md": "**Approval:** older, undated\n",
    }
    for name, body in docs.items():
        (repo / "docs/plans" / name).write_text(body)
    (repo / "docs/reviews").mkdir()
    (repo / "docs/reviews/outside.md").write_text("**Approval:** operator, 2026-11-10\n")
    commit(repo, "2026-11-30T23:59:00-0800", "approval headers")
    assert ps.approvals(repo, "2026-10") == (0, 0)
    assert ps.approvals(repo, "2026-11") == (7, 1)
    report = cli(repo, ledger, home, "--month", "2026-11", "--no-github")
    assert "Undated approval lines: 1" in report.stdout


def test_T2_rules_at_month_end_and_january(tmp_path):
    repo, _, _ = scratch(tmp_path)
    (repo / "docs/process/rules.md").unlink()
    commit(repo, "2026-10-02T00:00:00-0700", "remove rules file")
    before = "\n".join(["## A", "### B", "#### C", "```", "## hidden", "```", "line", "extra", "last", "tail"]) + "\n"
    assert len(before.splitlines()) == 10
    (repo / "docs/process/rules.md").write_text(before)
    commit(repo, "2026-11-30T23:59:59-0800", "last second of November")
    (repo / "docs/process/rules.md").write_text("\n".join(["### heading", *[f"line-{i}" for i in range(13)]]) + "\n")
    commit(repo, "2026-12-01T00:00:00-0800", "first second of December")
    assert ps.rules(repo, "2026-11") == (10, 2)
    assert ps.rules(repo, "2026-10") is None
    (repo / "docs/process/rules.md").write_text("\n".join(["## dec", *[f"line-{i}" for i in range(9)]]) + "\n")
    commit(repo, "2026-12-31T23:59:59-0800", "last second of year")
    (repo / "docs/process/rules.md").write_text("\n".join(["### jan", *[f"line-{i}" for i in range(13)]]) + "\n")
    commit(repo, "2027-01-01T00:00:00-0800", "first second of year")
    assert ps.rules(repo, "2026-12")[0] == 10
    assert ps.rules(repo, "2027-01")[0] == 14


def test_T3_dispatch(tmp_path):
    local = ZoneInfo("America/Los_Angeles")
    nov = int(dt.datetime(2026, 11, 10, tzinfo=local).timestamp())
    octo = int(dt.datetime(2026, 10, 10, tzinfo=local).timestamp())
    events = []
    for slug, count in (("a", 0), ("b", 1), ("c", 5)):
        events.extend([{"version": "v1", "slug": slug, "event": "start", "ts": nov}])
        events.extend({"version": "v1", "slug": slug, "event": "resume", "ts": nov + i + 1} for i in range(count))
        events.extend([{"version": "v1", "slug": slug, "event": "land", "ts": nov + 20}, {"version": "v1", "slug": slug, "event": "resume", "ts": nov + 21}])
    events.extend([
        {"version": "v2", "slug": "a", "event": "resume", "ts": nov + 1},
        {"version": "v2", "slug": "a", "event": "resume", "ts": nov + 2},
        {"version": "v2", "slug": "a", "event": "resume", "ts": nov + 3},
        {"version": "v2", "slug": "a", "event": "start", "ts": nov},
        {"version": "v1", "slug": "double-land", "event": "resume", "ts": nov + 1},
        {"version": "v1", "slug": "double-land", "event": "land", "ts": nov + 2},
        {"version": "v1", "slug": "double-land", "event": "land", "ts": nov + 3},
        {"version": "v1", "slug": "prior-land", "event": "resume", "ts": octo + 1},
        {"version": "v1", "slug": "prior-land", "event": "resume", "ts": octo + 2},
        {"version": "v1", "slug": "prior-land", "event": "land", "ts": octo + 3},
        {"version": "v1", "slug": "prior-land", "event": "resume", "ts": nov + 1},
        {"version": "v1", "slug": "prior-land", "event": "land", "ts": nov + 2},
        {"version": "v1", "slug": "review-name", "event": "start", "ts": nov},
        {"version": "v1", "slug": "role-review", "event": "start", "role": "verify", "ts": nov},
        {"version": "v1", "slug": "unicode", "text": "hidden\u2028separator", "event": "start", "ts": nov},
        {"version": "v1", "slug": "bad-ts", "event": "land", "ts": True},
    ])
    ledger = tmp_path / "ledger.jsonl"
    ledger.write_text("\n".join(json.dumps(row, ensure_ascii=False) for row in events) + "\n\nnot json\n")
    result, bad = ps.dispatch(ledger, ["2026-11"])
    landed, total, median, mean, reviews = result["2026-11"]
    assert (landed, total, median, mean, reviews) == (5, 8, 1, 1.6, 2)
    assert bad == 2
    missing, _ = ps.dispatch(tmp_path / "missing.jsonl", ["2026-11", "2026-10"])
    assert missing is None
    empty = tmp_path / "empty.jsonl"
    empty.write_text("\n")
    nothing, _ = ps.dispatch(empty, ["2026-11"])
    assert nothing["2026-11"][2:4] == (None, None)
    cli_root = tmp_path / "cli"
    cli_root.mkdir()
    repo, _, home = scratch(cli_root)
    missing_report = cli(repo, tmp_path / "missing-ledger", home, "--month", "2026-11", "--no-github")
    assert "Landed tasks | not read | not read" in missing_report.stdout
    no_lands_ledger = tmp_path / "no-lands.jsonl"
    no_lands_ledger.write_text(json.dumps({"ts": nov, "version": "v1", "slug": "open-task", "event": "start"}) + "\n")
    no_lands = cli(repo, no_lands_ledger, home, "--month", "2026-11", "--no-github")
    assert "Median corrections | n/a | n/a" in no_lands.stdout


def gh_stub(tmp_path, responses, mode="map"):
    tmp_path.mkdir(parents=True, exist_ok=True)
    bindir = tmp_path / "gh-bin"
    bindir.mkdir(exist_ok=True)
    response_file = tmp_path / "gh-responses.json"
    response_file.write_text(json.dumps(responses))
    calls = tmp_path / "gh-calls.jsonl"
    stub = bindir / "gh"
    stub.write_text(
        "#!/usr/bin/env python3\nimport json,os,sys\n"
        f"calls={str(calls)!r}; data={str(response_file)!r}\n"
        "args=sys.argv[1:]; open(calls,'a').write(json.dumps(args)+'\\n')\n"
        "print('gh harmless hint on stderr', file=sys.stderr)\n"
        "if os.getenv('GH_MODE')=='fail': sys.exit(1)\n"
        "key=args[1] if len(args)>1 else ''\n"
        "mapping=json.load(open(data))\n"
        "if key not in mapping: sys.exit(1)\n"
        "print(json.dumps(mapping[key]))\n"
    )
    stub.chmod(0o755)
    return bindir, calls


def test_T4_pull_requests(tmp_path, monkeypatch, capsys):
    repo, ledger, home = scratch(tmp_path)
    repos = ps.REPOS
    pr_oct = {"number": 1, "created_at": "2026-11-01T00:00:00Z", "updated_at": "2026-11-30T23:59:59Z", "merged_at": "2026-12-01T07:59:59Z", "head": {"sha": "abc"}, "user": {"login": "author"}}
    pr_nov = {"number": 2, "created_at": "2026-12-01T08:00:00Z", "updated_at": "2026-12-01T08:00:00Z", "merged_at": "2026-12-01T08:00:00Z", "head": {"sha": "def"}, "user": {"login": "author"}}
    filler = [{"number": 1000 + i, "created_at": "2026-11-01T00:00:00Z", "updated_at": "2026-11-30T12:00:00Z", "merged_at": None, "user": {"login": "author"}} for i in range(100)]
    pulls_page_1 = "repos/wilddog64/k3d-manager/pulls?state=closed&sort=updated&direction=desc&per_page=100&page=1"
    pulls_page_2 = pulls_page_1[:-1] + "2"
    commits_1 = "repos/wilddog64/k3d-manager/commits?sha=abc&since=2026-11-01T00%3A00%3A00Z&per_page=100&page=1"
    commits_2 = commits_1[:-1] + "2"
    commits_b = "repos/wilddog64/k3d-manager/commits?sha=def&since=2026-12-01T08%3A00%3A00Z&per_page=100&page=1"
    reviews_1 = "repos/wilddog64/k3d-manager/pulls/1/reviews?per_page=100&page=1"
    reviews_2 = "repos/wilddog64/k3d-manager/pulls/2/reviews?per_page=100&page=1"
    responses = {
        "rate_limit": {"resources": {"core": {"remaining": 4000}}},
        pulls_page_1: filler,
        pulls_page_2: [pr_oct, pr_nov],
        commits_1: [{"sha": f"x{i}"} for i in range(100)], commits_2: [{"sha": "x100"}], commits_b: [{"sha": "b"}],
        reviews_1: [{"state": "APPROVED", "user": {"login": "author"}}, {"state": "PENDING", "user": {"login": "someone"}}, {"state": "COMMENTED", "user": {"login": "github-advanced-security[bot]"}}, {"state": "COMMENTED", "user": {"login": "copilot"}}, {"state": "COMMENTED", "user": None}],
        reviews_2: [{"state": "APPROVED", "user": {"login": "author"}}, {"state": "APPROVED", "user": {"login": "reviewer"}}],
        "repos/wilddog64/lib-foundation/pulls?state=closed&sort=updated&direction=desc&per_page=100&page=1": [{**pr_oct, "number": 3, "updated_at": "2026-11-30T23:00:00Z"}],
    }
    bindir, calls_path = gh_stub(tmp_path, responses)
    monkeypatch.setenv("PATH", f"{bindir}:{os.environ['PATH']}")
    # Single successful repo; other fixed-list repos intentionally fail and are excluded.
    data, unread = ps.pull_requests(["2026-11", "2026-12"])
    assert len(data["2026-11"]) == 1, unread  # failed lib-foundation PR is transactionally excluded
    assert data["2026-11"][0][1:] == (101, 2)
    assert len(data["2026-12"]) == 1
    assert data["2026-12"][0][1:] == (1, 1)
    assert ps.statistics.median(item[0] for month in data.values() for item in month) == pytest.approx(363.99986)
    assert ps.statistics.median(item[1] for month in data.values() for item in month) == 51
    assert ps.statistics.median(item[2] for month in data.values() for item in month) == 1.5
    assert unread == list(repos[1:])
    assert capsys.readouterr().err == ""
    report = cli(repo, ledger, home, "--month", "2026-12")
    assert report.returncode == 0 and "gh harmless hint on stderr" not in report.stderr
    assert "| Merged PRs | 1 | 1 | 0% |" in report.stdout
    assert "| Median reviews per PR | 2 | 1 | -50% |" in report.stdout
    calls = [json.loads(line) for line in calls_path.read_text().splitlines()]
    assert all(call[0] == "api" and len(call) == 2 for call in calls)
    assert not any(any(arg in ("-X", "--method", "-f", "-F", "graphql") for arg in call) for call in calls)
    assert any("page=2" in call[1] for call in calls)
    assert any("commits?" in call[1] and "page=2" in call[1] for call in calls)
    invalid_cases = [
        {**responses, pulls_page_2: {"wrong": "shape"}},
        {**responses, pulls_page_2: [pr_oct, "not an object"]},
        {**responses, pulls_page_2: [{**pr_oct, "user": "not an object"}, pr_nov]},
        {**responses, pulls_page_2: [{key: value for key, value in pr_oct.items() if key != "created_at"}, pr_nov]},
        {**responses, reviews_1: [{"state": "COMMENTED", "user": "not an object"}]},
        {**responses, reviews_1: ["not an object"]},
    ]
    for index, invalid in enumerate(invalid_cases):
        bad_dir, _ = gh_stub(tmp_path / f"bad-{index}", invalid)
        monkeypatch.setenv("PATH", f"{bad_dir}:{os.environ['PATH']}")
        bad_data, bad_repos = ps.pull_requests(["2026-11", "2026-12"])
        assert bad_data["2026-11"] == [] and bad_data["2026-12"] == []
        assert bad_repos == list(repos)
    monkeypatch.setenv("GH_MODE", "fail")
    all_data, all_repos = ps.pull_requests(["2026-11", "2026-12"])
    assert all_data == {"2026-11": [], "2026-12": []} and all_repos == list(repos)
    allfail_dir, _ = gh_stub(tmp_path / "all-fail", {"rate_limit": {"resources": {"core": {"remaining": 4000}}}})
    monkeypatch.setenv("PATH", f"{allfail_dir}:{os.environ['PATH']}")
    monkeypatch.delenv("GH_MODE")
    failed_report = cli(repo, ledger, home, "--month", "2026-12")
    assert "| Merged PRs | not read | not read | n/a |" in failed_report.stdout
    assert "| Merged PRs | 0 |" not in failed_report.stdout


def test_T5_signal_table(tmp_path):
    scratch(tmp_path)
    def rows(old, new):
        return [dict(approvals=old[0], rules=old[1], landed=old[2], correction_total=old[3]), dict(approvals=new[0], rules=new[1], landed=new[2], correction_total=new[3])]
    cases = [
        ((10, 10, 5, 5), (13, 10, 5, 5), "process grows faster than output (approvals)"),
        ((10, 10, 5, 5), (13, 10, 7, 5), "no signal"),
        ((10, 10, 5, 5), (12, 10, 5, 5), "no signal"),
        ((10, 10, 5, 0), (10, 10, 5, 4), "no signal — not compared: mean corrections"),
        ((10, 10, 5, 5), (10, 10, 5, 6), "no signal"),
        ((10, 10, 5, 5), (10, 10, 4, 7), "process grows faster than output (mean corrections)"),
        ((0, "n/a", 5, 5), (1, 4, 5, 5), "no signal — not compared: approvals, rules lines"),
    ]
    for before, now, expected in cases:
        assert ps.signal_for(rows(before, now)) == "Signal: " + expected
    assert ps.signal_for([{"landed": "not read"}, {"landed": "not read"}], False) == "Signal: not computed (ledger not read)"


def test_T6_post_contract(tmp_path):
    repo, ledger, home = scratch(tmp_path)
    now = int(dt.datetime(2026, 11, 10, tzinfo=ZoneInfo("America/Los_Angeles")).timestamp())
    tasks = []
    for index in range(8):
        tasks.append({"version": "v1", "slug": f"task-{index}", "event": "start", "ts": now})
        if index >= 3:
            tasks.append({"version": "v1", "slug": f"task-{index}", "event": "resume", "ts": now + 1})
        tasks.append({"version": "v1", "slug": f"task-{index}", "event": "land", "ts": now + 2})
    ledger.write_text("\n".join(json.dumps(item) for item in tasks) + "\n")
    notifier = tmp_path / "notifier"
    captured = tmp_path / "stdin.txt"
    notifier.write_text(f"#!/bin/sh\ncat > '{captured}'\n")
    notifier.chmod(0o755)
    result = cli(repo, ledger, home, "--month", "2026-11", "--no-github", "--post", env={"K3DM_SLACK_NOTIFY_BIN": str(notifier)})
    assert result.returncode == 0
    lines = captured.read_text().splitlines()
    assert len(lines) <= 8 and any(line.startswith("Signal:") for line in lines)
    assert "out/2026-11.md" in "\n".join(lines)
    assert "5 / 0.62" in "\n".join(lines)
    assert "| Mean corrections | n/a | 0.62 |" in result.stdout
    assert "GitHub not read (--no-github)" in result.stdout
    captured.unlink()
    no_post = cli(repo, ledger, home, "--month", "2026-11", "--no-github", env={"K3DM_SLACK_NOTIFY_BIN": str(notifier)})
    assert no_post.returncode == 0 and not captured.exists() and (repo / "out/2026-11.md").exists()
    dry_post = cli(repo, ledger, home, "--month", "2026-11", "--no-github", "--dry-run", "--post", env={"K3DM_SLACK_NOTIFY_BIN": str(notifier)})
    assert dry_post.returncode == 2 and not captured.exists()
    outside = tmp_path / "outside"
    outside.mkdir()
    notifier.write_text(f"#!/bin/sh\ncat > '{captured}'\n")
    result = subprocess.run([str(TOOL), "--repo", str(repo), "--ledger", str(ledger), "--out", str(outside), "--month", "2026-11", "--no-github", "--post"], env=dict(os.environ, HOME=str(home), K3DM_SLACK_NOTIFY_BIN=str(notifier)), text=True, capture_output=True)
    assert result.returncode == 0 and str(outside / "2026-11.md") in captured.read_text()
    notifier.write_text("#!/bin/sh\nexit 4\n")
    result = cli(repo, ledger, home, "--month", "2026-11", "--no-github", "--post", env={"K3DM_SLACK_NOTIFY_BIN": str(notifier)})
    assert result.returncode == 4 and (repo / "out/2026-11.md").exists()
    result = cli(repo, ledger, home, "--month", "2026-11", "--no-github", "--post", env={"K3DM_SLACK_NOTIFY_BIN": str(tmp_path / "missing")})
    assert result.returncode == 4 and "Slack notifier failed" in result.stderr
    non_executable = tmp_path / "not-executable"
    non_executable.write_text("#!/bin/sh\nexit 0\n")
    result = cli(repo, ledger, home, "--month", "2026-11", "--no-github", "--post", env={"K3DM_SLACK_NOTIFY_BIN": str(non_executable)})
    assert result.returncode == 4 and "Slack notifier failed" in result.stderr


def test_T7_transcripts_never_opened(tmp_path):
    repo, ledger, home = scratch(tmp_path)
    project = home / ".claude/projects"
    project.mkdir(parents=True)
    (project / "x.jsonl").write_text("**Intent approved:** operator, 2026-11-30\n")
    audit, hookdir = tmp_path / "audit.log", tmp_path / "hook"
    hookdir.mkdir()
    (hookdir / "sitecustomize.py").write_text("import sys,builtins\n" + f"log=builtins.open({str(audit)!r},'a')\n" + "guard=False\ndef audit(e,a):\n global guard\n if guard:return\n guard=True\n try: log.write(repr((e,a))+'\\n');log.flush()\n finally:guard=False\nsys.addaudithook(audit)\n")
    env = dict(os.environ, HOME=str(home), PYTHONPATH=str(hookdir))
    result = cli(repo, ledger, home, "--month", "2026-11", "--no-github", "--dry-run", env={"PYTHONPATH": str(hookdir)})
    logged = audit.read_text()
    assert result.returncode == 0 and logged
    assert "subprocess.Popen" in logged and "git" in logged and str(ledger) in logged
    assert str(project) not in logged
    positive = subprocess.run(["python3", "-c", f"import os; os.listdir({str(project)!r})"], env=env, capture_output=True)
    assert positive.returncode == 0 and str(project) in audit.read_text()


def test_T8_make_dry_run_and_bad_month(tmp_path):
    repo, ledger, home = scratch(tmp_path)
    normal = subprocess.run(["make", "-n", "process-size"], cwd=ROOT, capture_output=True, text=True)
    posted = subprocess.run(["make", "-n", "process-size-post"], cwd=ROOT, capture_output=True, text=True)
    assert "k3dm-process-size" in normal.stdout and "--post" not in normal.stdout
    assert "--post" in posted.stdout
    ghdir, ghlog = gh_stub(tmp_path, {})
    bad = subprocess.run(["make", "process-size"], cwd=ROOT, env=dict(os.environ, HOME=str(home), MONTH="2026-13", PATH=f"{ghdir}:{os.environ['PATH']}"), capture_output=True, text=True)
    assert bad.returncode == 2 and not ghlog.exists()
    dry = cli(repo, ledger, home, "--month", "2026-11", "--no-github", "--dry-run")
    assert dry.returncode == 0 and not (repo / "out/2026-11.md").exists()
    write = cli(repo, ledger, home, "--month", "2026-11", "--no-github")
    assert write.returncode == 0 and (repo / "out/2026-11.md").exists()
    marker = tmp_path / "injected"
    injection = subprocess.run(["make", "process-size"], cwd=ROOT, env=dict(os.environ, HOME=str(home), MONTH=f"2026-11; touch {marker}"), capture_output=True, text=True)
    assert injection.returncode == 2 and not marker.exists()


def test_T9_github_budget_floor(tmp_path):
    repo, ledger, home = scratch(tmp_path)
    notifier = tmp_path / "notifier"
    marker = tmp_path / "posted"
    notifier.write_text(f"#!/bin/sh\ntouch '{marker}'\n")
    notifier.chmod(0o755)
    cases = [
        ({"resources": {"core": {"remaining": 999, "reset": 1797897600}}}, 3, "GitHub budget low: 999 left"),
        ({"resources": {"core": {"remaining": 1000}}}, 0, None),
        ({"resources": {"core": {}}}, 3, "GitHub budget unknown"),
    ]
    for rate, rc, expected in cases:
        responses = {"rate_limit": rate}
        if rate["resources"]["core"].get("remaining") == 1000:
            for repo_name in ps.REPOS:
                responses[f"repos/wilddog64/{repo_name}/pulls?state=closed&sort=updated&direction=desc&per_page=100&page=1"] = []
        bindir, calls = gh_stub(tmp_path, responses)
        result = cli(repo, ledger, home, "--month", "2026-11", "--post", env={"PATH": f"{bindir}:{os.environ['PATH']}", "K3DM_SLACK_NOTIFY_BIN": str(notifier)})
        assert result.returncode == rc
        assert "gh harmless hint on stderr" not in result.stderr
        if expected:
            assert expected in result.stderr
        if rate["resources"]["core"].get("remaining") == 999:
            assert not marker.exists() and not (repo / "out/2026-11.md").exists()
            assert calls.read_text().splitlines() == ['["api", "rate_limit"]']
        if rate["resources"]["core"].get("remaining") == 1000:
            assert (repo / "out/2026-11.md").exists()
            assert "| Merged PRs | 0 | 0 | n/a |" in result.stdout
    fail_dir, fail_log = gh_stub(tmp_path / "rate-fail", {})
    (repo / "out/2026-11.md").unlink()
    failed = cli(repo, ledger, home, "--month", "2026-11", env={"PATH": f"{fail_dir}:{os.environ['PATH']}"})
    assert failed.returncode == 3 and "GitHub budget unknown" in failed.stderr
    assert not (repo / "out/2026-11.md").exists()
    no_call_dir, no_call_log = gh_stub(tmp_path / "no-call", {})
    no_github = cli(repo, ledger, home, "--month", "2026-11", "--no-github", env={"PATH": f"{no_call_dir}:{os.environ['PATH']}"})
    assert no_github.returncode == 0 and not no_call_log.exists()
    assert cli(repo, ledger, home, "--month", "2026-11", "--no-github").returncode == 0


def test_T10_install_plist(tmp_path):
    fixture_root = tmp_path / "fixture"
    fixture_root.mkdir()
    scratch(fixture_root)
    home = tmp_path / "home-install"
    home.mkdir()
    calls, bindir = tmp_path / "launchctl-calls", tmp_path / "bin"
    bindir.mkdir()
    launchctl = bindir / "launchctl"
    launchctl.write_text(f"#!/bin/sh\nprintf '%s\\n' \"$*\" >> '{calls}'\n")
    launchctl.chmod(0o755)
    env = dict(os.environ, HOME=str(home), PATH=f"{bindir}:{os.environ['PATH']}")
    env.setdefault("K3DM_AGENT_LOAD", "0")
    assert home.is_relative_to(tmp_path) and bindir.is_relative_to(tmp_path)
    assert subprocess.run(["make", "install-process-size"], cwd=ROOT, env=env, capture_output=True).returncode == 0
    path = home / "Library/LaunchAgents/com.k3d-manager.process-size.plist"
    with path.open("rb") as stream:
        plist = plistlib.load(stream)
    assert plist["StartCalendarInterval"] == {"Day": 1, "Hour": 9, "Minute": 0}
    assert plist["RunAtLoad"] is False and "/opt/homebrew/bin" in plist["EnvironmentVariables"]["PATH"]
    assert "K3DM_PUSHGATEWAY_URL" not in plist["EnvironmentVariables"]
    assert "{{" not in path.read_text() and not calls.exists()
    assert subprocess.run(["make", "uninstall-process-size"], cwd=ROOT, env=env, capture_output=True).returncode == 0
    assert not path.exists() and not calls.exists()
