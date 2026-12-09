"""Offline tests for the introducing change review evidence helper."""
import json
import os
import subprocess
import sys
import time
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parents[3]
SCRIPT = ROOT / "bin" / "k3dm-bug-review-fill"
FIXTURES = ROOT / "scripts" / "tests" / "fixtures" / "bug-review-fill"


def git(repo, *args):
    return subprocess.check_output(["git", "-C", str(repo), *args], text=True).strip()


@pytest.fixture
def scratch(tmp_path, monkeypatch):
    repo = tmp_path / "repo"
    repo.mkdir()
    subprocess.run(["git", "init", "-q", str(repo)], check=True)
    subprocess.run(["git", "-C", str(repo), "config", "user.email", "test@example.invalid"], check=True)
    subprocess.run(["git", "-C", str(repo), "config", "user.name", "Test"], check=True)
    env = os.environ.copy()
    for key in list(env):
        if key.startswith("GIT_"):
            env.pop(key)
            monkeypatch.delenv(key, raising=False)
    env.update({"GIT_CONFIG_NOSYSTEM": "1", "GIT_CONFIG_GLOBAL": "/dev/null"})
    hashes = {}
    for name in "ABCD":
        file = repo / f"{name}.txt"
        file.write_text(name)
        subprocess.run(["git", "-C", str(repo), "add", "--", file.name], check=True, env=env)
        subprocess.run(["git", "-C", str(repo), "commit", "-qm", name], check=True, env=env)
        hashes[name] = git(repo, "rev-parse", "HEAD")
    bugs = repo / "docs" / "bugs"
    bugs.mkdir(parents=True)
    ledger = tmp_path / "ledger.jsonl"
    ledger.write_text("")
    home = tmp_path / "home"
    home.mkdir()
    monkeypatch.setenv("HOME", str(home))
    monkeypatch.setenv("GIT_CONFIG_NOSYSTEM", "1")
    monkeypatch.setenv("GIT_CONFIG_GLOBAL", "/dev/null")
    assert repo.resolve() != ROOT.resolve()
    assert Path(git(repo, "rev-parse", "--show-toplevel")).resolve() == repo.resolve()
    assert bugs.is_relative_to(tmp_path) and ledger.is_relative_to(tmp_path)

    def event(event_type, slug, ts, **kwargs):
        return {"event": event_type, "version": "v1.49.0", "slug": slug, "ts": ts,
                "repo": "scratch", **kwargs}

    def land(commit, slug, ts):
        return event("land", slug, ts, commit=commit)

    def start(slug, parent, role="review", ts=1, model="gemini-4-neon-medium", version="v1.49.0"):
        return {"event": "start", "version": version, "slug": slug, "ts": ts, "repo": "scratch",
                "parent": parent, "role": role, "model": model}

    def write_ledger(*rows):
        ledger.write_text("".join(json.dumps(row) + "\n" for row in rows))

    def doc(name, introduced=None, reviewed=None, body="## What happened\nbody\n"):
        target = bugs / name
        target.parent.mkdir(parents=True, exist_ok=True)
        text = "**Status:** OPEN\n**Priority:** P3\n"
        if introduced is not None:
            text += f"**Introduced by:** {introduced}\n"
        if reviewed is not None:
            text += f"**Introducing change reviewed:** {reviewed}\n"
        target.write_text(text + body)
        return target

    def run(*args, target=bugs):
        return subprocess.run([sys.executable, str(SCRIPT), "--repo", str(repo), "--bugs-dir", str(target),
                               "--ledger", str(ledger), *map(str, args)], cwd=repo, capture_output=True, text=True)

    return locals()


def rows(result):
    return {row["doc"].rsplit("/", 1)[-1]: row for row in json.loads(result.stdout)}


def gh_stub(scratch, tmp_path):
    s = scratch
    log = tmp_path / "gh-argv.log"
    # Captured with read-only gh api on m4-air, 2026-12-07; scratch SHA mappings are synthetic.
    stub = tmp_path / "gh"
    fixture_dir = FIXTURES
    stub.write_text(f'''#!/bin/bash
printf '%s\\n' "$*" >> {log}
case "$2" in
  repos/example/scratch/commits/{s['hashes']['A']}/pulls) cat {fixture_dir / 'gh-commit-pulls-merged.json'} ;;
  repos/example/scratch/commits/{s['hashes']['B']}/pulls|repos/example/scratch/commits/{s['hashes']['D']}/pulls) cat {fixture_dir / 'gh-commit-pulls-merged-160.json'} ;;
  repos/example/scratch/commits/{s['hashes']['C']}/pulls) cat {fixture_dir / 'gh-commit-pulls-empty.json'} ;;
  repos/example/scratch/pulls/165/reviews) cat {fixture_dir / 'gh-reviews-empty.json'} ;;
  repos/example/scratch/pulls/160/reviews) cat {fixture_dir / 'gh-reviews-bot.json'} ;;
  *) echo unstubbed >&2; exit 1 ;;
esac
''')
    stub.chmod(0o755)
    return stub, log


def test_review_child_before_land_proposes_yes_with_reviewer_name(scratch):
    s = scratch
    slug = "build-a"
    s["write_ledger"](s["land"](s["hashes"]["A"], slug, 20), s["start"]("review-a", slug, ts=10))
    s["doc"]("a.md", s["hashes"]["A"])
    result = s["run"]("--json")
    assert rows(result)["a.md"]["proposed"] == "yes (Neon)"
    assert rows(result)["a.md"]["reviews_before"] == ["review-a"]


def test_two_distinct_reviewers_propose_yes_joined(scratch):
    s = scratch
    slug = "build-a"
    s["write_ledger"](s["land"](s["hashes"]["A"], slug, 20),
                      s["start"]("n", slug, ts=5), s["start"]("a", slug, ts=6, model="gpt-6.2-astra"))
    s["doc"]("a.md", s["hashes"]["A"])
    assert rows(s["run"]("--json"))["a.md"]["proposed"] == "yes (Astra+Neon)"


def test_unmapped_model_name_is_reported_raw(scratch):
    s = scratch
    s["write_ledger"](s["land"](s["hashes"]["A"], "b", 20), s["start"]("r", "b", ts=5, model="some-other-model"))
    s["doc"]("a.md", s["hashes"]["A"])
    assert rows(s["run"]("--json"))["a.md"]["proposed"] == "yes (some-other-model)"


def test_land_without_review_child_proposes_no(scratch):
    s = scratch
    s["write_ledger"](s["land"](s["hashes"]["B"], "build-b", 20))
    s["doc"]("b.md", s["hashes"]["B"])
    row = rows(s["run"]("--json"))["b.md"]
    assert row["proposed"] == "no" and row["basis"] == "ledger: no review child for build-b"


def test_review_after_land_does_not_count_as_before(scratch):
    s = scratch
    s["write_ledger"](s["land"](s["hashes"]["A"], "build", 20),
                      s["start"]("late", "build", ts=21), s["start"]("equal", "build", ts=20),
                      s["start"]("early", "build", ts=19))
    s["doc"]("a.md", s["hashes"]["A"])
    row = rows(s["run"]("--json"))["a.md"]
    assert row["proposed"] == "yes (Neon)" and row["reviews_before"] == ["early"]
    assert set(row["reviews_after"]) == {"late", "equal"}


def test_review_child_of_another_parent_is_ignored(scratch):
    s = scratch
    s["write_ledger"](s["land"](s["hashes"]["B"], "build", 20),
                      s["start"]("other", "other", ts=5), s["start"]("build-role", "build", role="build", ts=5))
    s["doc"]("b.md", s["hashes"]["B"])
    assert rows(s["run"]("--json"))["b.md"]["proposed"] == "no"


def test_link_event_review_resolves_reviewer_from_its_start_event(scratch):
    s = scratch
    start = s["start"]("review", None, ts=5, model="gpt-6.2-astra")
    link = s["event"]("link", "review", 30, parent="build", role="review")
    s["write_ledger"](s["land"](s["hashes"]["A"], "build", 20), start, link)
    s["doc"]("a.md", s["hashes"]["A"])
    assert rows(s["run"]("--json"))["a.md"]["proposed"] == "yes (Astra)"


def test_commit_without_land_event_proposes_unknown_never_no(scratch):
    s = scratch
    s["doc"]("c.md", s["hashes"]["C"])
    row = rows(s["run"]("--json"))["c.md"]
    assert row["proposed"] == "unknown" and row["basis"] == "no ledger land event for commit"


def test_unresolvable_pre_existing_and_missing_commit_propose_unknown(scratch):
    s = scratch
    s["doc"]("a.md", "pre-existing")
    s["doc"]("b.md", "unknown")
    s["doc"]("c.md", "deadbe1")
    s["doc"]("d.md")
    got = rows(s["run"]("--json"))
    assert [got[f"{x}.md"]["proposed"] for x in "abcd"] == ["unknown"] * 4
    assert got["a.md"]["basis"] == "Introduced by is pre-existing"
    assert got["b.md"]["basis"] == "Introduced by is unknown"
    assert got["c.md"]["basis"] == "commit not found in repo"
    assert got["d.md"]["basis"] == "no Introduced by line"


def test_short_sha_resolves_to_the_full_commit(scratch):
    s = scratch
    s["write_ledger"](s["land"](s["hashes"]["A"], "build", 20), s["start"]("r", "build", ts=5))
    s["doc"]("a.md", f"`{s['hashes']['A'][:8]}` (v1.x, note)")
    assert rows(s["run"]("--json"))["a.md"]["proposed"] == "yes (Neon)"


def test_docs_with_a_decided_value_are_skipped(scratch):
    s = scratch
    for i, value in enumerate(("yes (Neon)", "no", "no (independent verifier)", "yes (Argon, missed)")):
        s["doc"](f"d{i}.md", s["hashes"]["A"], value)
    s["doc"]("control.md", s["hashes"]["A"], "unknown")
    result = s["run"]("--json", "--write")
    assert set(rows(result)) == {"control.md"}


def test_missing_field_doc_is_listed_with_current_missing(scratch):
    s = scratch
    s["doc"]("a.md", "unknown")
    assert rows(s["run"]("--json"))["a.md"]["current"] == "missing"


def test_default_run_never_writes(scratch):
    s = scratch
    s["write_ledger"](s["land"](s["hashes"]["A"], "build-a", 20),
                      s["start"]("review-a", "build-a", ts=10),
                      s["land"](s["hashes"]["B"], "build-b", 40))
    path_a = s["doc"]("a.md", s["hashes"]["A"], "unknown")
    path_b = s["doc"]("b.md", s["hashes"]["B"], "unknown")
    path_missing = s["doc"]("missing.md", s["hashes"]["A"])
    subprocess.run(["git", "-C", str(s["repo"]), "add", "--", "docs/bugs"], check=True)
    subprocess.run(["git", "-C", str(s["repo"]), "commit", "-qm", "seed bug docs"], check=True)
    paths = (path_a, path_b, path_missing)
    before = {path: (path.read_bytes(), path.stat().st_mtime_ns) for path in paths}
    result = s["run"]("--json")
    assert result.returncode == 0
    assert {row["proposed"] for row in rows(result).values()} == {"yes (Neon)", "no"}
    assert all((path.read_bytes(), path.stat().st_mtime_ns) == before[path] for path in paths)
    assert git(s["repo"], "status", "--porcelain") == ""
    control = s["run"]("--json", "--write")
    assert control.returncode == 0
    assert path_a.read_bytes() != before[path_a][0]
    assert b"**Introducing change reviewed:** yes (Neon)" in path_a.read_bytes()


def test_write_replaces_only_the_unknown_line(scratch):
    s = scratch
    s["write_ledger"](s["land"](s["hashes"]["A"], "build", 20), s["start"]("r", "build", ts=5))
    path = s["doc"]("a.md", s["hashes"]["A"], "unknown")
    before = path.read_bytes()
    s["run"]("--write")
    assert path.read_bytes() == before.replace(b"**Introducing change reviewed:** unknown", b"**Introducing change reviewed:** yes (Neon)")
    after = path.read_bytes()
    s["run"]("--write")
    assert path.read_bytes() == after


def test_write_inserts_missing_field_after_introduced_by(scratch):
    s = scratch
    s["write_ledger"](s["land"](s["hashes"]["A"], "build", 20), s["start"]("r", "build", ts=5))
    path = s["doc"]("a.md", s["hashes"]["A"])
    s["run"]("--write")
    assert f"**Introduced by:** {s['hashes']['A']}\n**Introducing change reviewed:** yes (Neon)" in path.read_text()


def test_write_never_writes_an_unknown_proposal(scratch):
    s = scratch
    path = s["doc"]("a.md", s["hashes"]["C"])
    before = path.read_bytes()
    s["run"]("--write")
    assert path.read_bytes() == before


def test_write_refuses_a_path_outside_bugs_dir(scratch):
    s = scratch
    outside = s["repo"].parent / "outside.md"
    outside.write_text("outside")
    result = s["run"]("--write", outside)
    assert result.returncode == 2 and outside.read_text() == "outside"


def test_no_network_without_github_flag(scratch, monkeypatch, tmp_path):
    s = scratch
    log = tmp_path / "gh.log"
    stub = tmp_path / "gh"
    stub.write_text(f"#!/bin/sh\necho called >> {log}\n")
    stub.chmod(0o755)
    monkeypatch.setenv("K3DM_BUG_REVIEW_GH", str(stub))
    s["doc"]("a.md", s["hashes"]["A"])
    s["run"]()
    assert not log.exists()


def test_github_flag_queries_commit_pulls_and_reviews(scratch, monkeypatch, tmp_path):
    s = scratch
    stub, log = gh_stub(s, tmp_path)
    monkeypatch.setenv("K3DM_BUG_REVIEW_GH", str(stub))
    for name in "ABC":
        s["doc"](name.lower() + ".md", s["hashes"][name])
    result = s["run"]("--github", "--gh-repo", "example/scratch", "--json")
    assert result.returncode == 0
    got = rows(result)
    assert got["a.md"]["pr"] == "165" and got["a.md"]["pr_reviews"] == []
    assert got["b.md"]["pr"] == "160" and got["b.md"]["pr_reviews"][0]["user"] == "copilot-pull-request-reviewer[bot]"
    assert got["c.md"]["pr"] == "-"
    calls = log.read_text()
    assert "repos/example/scratch/commits/" + s["hashes"]["A"] + "/pulls --jq [.[]|{number,state,merged_at,base:.base.ref,head:.head.ref}]" in calls
    assert "repos/example/scratch/pulls/160/reviews --jq [.[]|{user:.user.login,type:.user.type,state,submitted_at}]" in calls


def test_pr_reviews_do_not_change_the_proposal(scratch, monkeypatch, tmp_path):
    s = scratch
    stub, _ = gh_stub(s, tmp_path)
    monkeypatch.setenv("K3DM_BUG_REVIEW_GH", str(stub))
    s["write_ledger"](s["land"](s["hashes"]["B"], "build-b", 20))
    for name in "BD":
        s["doc"](name.lower() + ".md", s["hashes"][name])
    got = rows(s["run"]("--github", "--gh-repo", "example/scratch", "--json"))
    assert got["b.md"]["proposed"] == "no" and got["d.md"]["proposed"] == "unknown"


def test_github_without_resolvable_repo_is_a_usage_error(scratch):
    s = scratch
    result = s["run"]("--github")
    assert result.returncode == 2


@pytest.mark.parametrize("failure", ["exit", "missing", "not-json", "object", "null", "timeout"])
def test_gh_failure_is_nonfatal(scratch, monkeypatch, tmp_path, failure):
    s = scratch
    s["doc"]("a.md", s["hashes"]["A"])
    baseline = rows(s["run"]("--json"))["a.md"]["proposed"]
    gh = tmp_path / "gh-failure"
    if failure == "missing":
        monkeypatch.setenv("K3DM_BUG_REVIEW_GH", str(tmp_path / "missing-gh"))
    else:
        command = {
            "exit": "exit 1\n",
            "not-json": "printf 'not json\\n'\n",
            "object": "printf '{}\\n'\n",
            "null": "printf 'null\\n'\n",
            "timeout": "sleep 5\n",
        }[failure]
        gh.write_text("#!/bin/bash\n" + command)
        gh.chmod(0o755)
        monkeypatch.setenv("K3DM_BUG_REVIEW_GH", str(gh))
    if failure == "timeout":
        monkeypatch.setenv("K3DM_BUG_REVIEW_GH_TIMEOUT", "0.5")
    started = time.monotonic()
    result = s["run"]("--github", "--gh-repo", "example/scratch", "--json")
    elapsed = time.monotonic() - started
    assert result.returncode == 0
    assert "Traceback" not in result.stderr
    row = rows(result)["a.md"]
    assert "gh unavailable" in row["basis"]
    assert row["proposed"] == baseline
    if failure == "timeout":
        assert elapsed < 4


def test_missing_ledger_is_nonfatal(scratch):
    s = scratch
    s["doc"]("a.md", s["hashes"]["A"])
    result = subprocess.run([sys.executable, str(SCRIPT), "--repo", str(s["repo"]), "--bugs-dir", str(s["bugs"]),
                             "--ledger", str(s["ledger"]) + ".missing", "--json"], capture_output=True, text=True)
    assert result.returncode == 0 and rows(result)["a.md"]["proposed"] == "unknown"


def test_malformed_ledger_lines_are_skipped(scratch):
    s = scratch
    s["ledger"].write_text("garbage\n[]\n" + json.dumps(s["land"](s["hashes"]["B"], "build", 20)) + "\n")
    s["doc"]("b.md", s["hashes"]["B"])
    assert rows(s["run"]("--json"))["b.md"]["proposed"] == "no"


def test_json_output_has_the_same_rows_as_text(scratch):
    s = scratch
    s["doc"]("a.md", "unknown")
    result = rows(s["run"]("--json"))["a.md"]
    assert set(result) == {"doc", "current", "commit", "slug", "pr", "reviews_before", "reviews_after", "pr_reviews", "proposed", "basis"}


def test_tool_is_executable_python_script():
    assert SCRIPT.stat().st_mode & 0o100
    assert SCRIPT.read_text().splitlines()[0] == "#!/usr/bin/env python3"


def test_review_linked_after_land_uses_start_ts(scratch):
    s = scratch
    start = s["start"]("before", None, ts=5)
    link = s["event"]("link", "before", 30, parent="build", role="review")
    s["write_ledger"](s["land"](s["hashes"]["A"], "build", 20), start, link)
    s["doc"]("a.md", s["hashes"]["A"])
    assert rows(s["run"]("--json"))["a.md"]["proposed"] == "yes (Neon)"


def test_relinked_child_is_not_a_review_of_the_land_slug(scratch):
    s = scratch
    first = s["start"]("r", "build", ts=5)
    relink = s["event"]("link", "r", 10, parent="elsewhere", role="review")
    s["write_ledger"](s["land"](s["hashes"]["A"], "build", 20), first, relink)
    s["doc"]("a.md", s["hashes"]["A"])
    assert rows(s["run"]("--json"))["a.md"]["proposed"] == "no"


def test_review_resumed_after_land_counts_as_after(scratch):
    s = scratch
    resume = s["event"]("resume", "r", 30)
    s["write_ledger"](s["land"](s["hashes"]["A"], "build", 20), s["start"]("r", "build", ts=5), resume)
    s["doc"]("a.md", s["hashes"]["A"])
    row = rows(s["run"]("--json"))["a.md"]
    assert row["proposed"] == "no" and row["reviews_after"] == ["r"]


@pytest.mark.parametrize("prefix,expected", [("pre-existing", "Introduced by is pre-existing"), ("unknown", "Introduced by is unknown")])
def test_pre_existing_or_unknown_with_a_parenthetical_sha_is_unknown(scratch, prefix, expected):
    s = scratch
    s["write_ledger"](s["land"](s["hashes"]["A"], "build", 20))
    s["doc"]("a.md", f"{prefix} (context {s['hashes']['A']})")
    row = rows(s["run"]("--json"))["a.md"]
    assert row["proposed"] == "unknown" and row["basis"] == expected


def test_multiple_commits_in_introduced_by_propose_unknown(scratch):
    s = scratch
    s["doc"]("a.md", f"{s['hashes']['A']} and {s['hashes']['B']}")
    assert rows(s["run"]("--json"))["a.md"]["basis"] == "multiple commits in Introduced by"


def test_hex_word_without_a_digit_is_not_a_candidate(scratch):
    s = scratch
    s["write_ledger"](s["land"](s["hashes"]["A"], "build", 20))
    s["doc"]("a.md", f"defaced {s['hashes']['A']}")
    assert rows(s["run"]("--json"))["a.md"]["commit"] == s["hashes"]["A"]


def test_write_edits_only_the_header_block(scratch):
    s = scratch
    s["write_ledger"](s["land"](s["hashes"]["A"], "build", 20), s["start"]("r", "build", ts=5))
    path = s["doc"]("a.md", s["hashes"]["A"], "unknown",
                    body="## Body\n**Introducing change reviewed:** unknown\n")
    subprocess.run(["git", "-C", str(s["repo"]), "add", "--", "docs/bugs/a.md"], check=True)
    subprocess.run(["git", "-C", str(s["repo"]), "commit", "-qm", "seed bug doc"], check=True)
    before = path.read_bytes()
    s["run"]("--write")
    after = path.read_bytes()
    assert b"**Introducing change reviewed:** yes (Neon)" in after.split(b"## Body", 1)[0]
    assert after.split(b"## Body\n", 1)[1].splitlines()[0] == b"**Introducing change reviewed:** unknown"
    assert after == before.replace(b"**Introducing change reviewed:** unknown\n## Body",
                                   b"**Introducing change reviewed:** yes (Neon)\n## Body")
    assert git(s["repo"], "diff", "--numstat", "--", "docs/bugs/a.md").startswith("1\t1\t")


def test_write_is_atomic_and_keeps_file_mode(scratch, monkeypatch):
    s = scratch
    s["write_ledger"](s["land"](s["hashes"]["A"], "build", 20), s["start"]("r", "build", ts=5))
    path = s["doc"]("a.md", s["hashes"]["A"])
    path.chmod(0o640)
    s["run"]("--write")
    assert path.stat().st_mode & 0o777 == 0o640
    assert list(s["bugs"].glob("tmp*")) == []
    monkeypatch.syspath_prepend(str(ROOT / "scripts" / "lib"))
    from bug_review import docs as bug_review_docs

    failure_path = s["doc"]("failure.md", s["hashes"]["A"], "unknown")
    original = failure_path.read_bytes()

    def fail_replace(source, destination):
        raise OSError("replacement failed")

    with pytest.MonkeyPatch.context() as patcher:
        patcher.setattr(bug_review_docs.os, "replace", fail_replace)
        with pytest.raises(OSError, match="replacement failed"):
            bug_review_docs.write_value(failure_path, "yes (Neon)")
    assert failure_path.read_bytes() == original
    assert list(s["bugs"].glob("tmp*")) == []


@pytest.mark.parametrize("value", ["../x/y", "-x/y", "a/b/c"])
def test_gh_repo_is_validated(scratch, value):
    result = scratch["run"]("--gh-repo", value)
    assert result.returncode == 2


def test_doc_path_falls_back_when_bugs_dir_is_outside_repo(scratch, tmp_path):
    s = scratch
    other = tmp_path / "other"
    other.mkdir()
    (other / "a.md").write_text("**Status:** OPEN\n**Priority:** P3\n")
    result = s["run"]("--json", target=other)
    assert json.loads(result.stdout)[0]["doc"] == "a.md"
