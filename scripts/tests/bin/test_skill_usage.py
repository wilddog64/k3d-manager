"""Synthetic transcript tests; record shapes were captured on m4, 2026-12-05, read-only."""
import json
import re
import shutil
import sys
from pathlib import Path

import pytest

ROOT = Path(__file__).parents[3]
sys.path.insert(0, str(ROOT / "scripts/lib"))
from skill_usage import collect
from skill_usage.render import render
from skill_usage.scan import scan_file
from skill_usage.skills import installed
from skill_usage.store import refresh
import skill_usage.store as store

FIXTURE = Path(__file__).parents[1] / "fixtures/skill-usage"
NOW = 1796472120
INSTALLED = {"bugfix": "model", "verify-dispatch": "model", "spec-review": "model", "unused": "model"}


def _record(content, kind="assistant", ts="2026-12-05T12:00:00Z"):
    return {"type": kind, "timestamp": ts, "message": {"content": content}}


def _tool(name, inp, call_id="call"):
    return {"type": "tool_use", "id": call_id, "name": name, "input": inp}


def _write_records(path, records):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text("\n".join(json.dumps(row) for row in records) + "\n")
    assert path.is_file()


def _metric(output, metric, labels):
    labels = ",".join(f'{key}="{value}"' for key, value in sorted(labels.items()))
    return next(line for line in output.splitlines() if line.startswith(f"{metric}{{{labels}}} "))


def _scan_bash(tmp_path, command):
    path = tmp_path / "one.jsonl"
    _write_records(path, [_record([_tool("Bash", {"command": command})])])
    return scan_file(path)


def test_fixture_shape_and_counts(tmp_path):
    assert FIXTURE.is_dir() and (FIXTURE / "parent.jsonl").is_file()
    assert (FIXTURE / "subagents/child.jsonl").is_file()
    scan = scan_file(FIXTURE / "parent.jsonl")
    assert len(scan["skill_calls"]["bugfix"]) == 1
    assert scan["user_commands"]["verify-dispatch"]
    assert scan["triggers"]["verify-dispatch"] == 1
    skills = tmp_path / "skills"
    (skills / "bugfix").mkdir(parents=True)
    (skills / "bugfix/SKILL.md").write_text("---\nname: bugfix\n---\n")
    (skills / "verify-dispatch").mkdir()
    (skills / "verify-dispatch/SKILL.md").write_text("---\ndisable-model-invocation: true\n---\n")
    cache = refresh(FIXTURE, tmp_path / "cache/sessions.json")
    metrics = render(cache, installed(skills), NOW)
    assert 'skill="bugfix",window="all"' in metrics
    assert _metric(metrics, "k3dm_skill_opportunity_sessions", {"skill": "verify-dispatch", "window": "all"}).endswith(" 1")
    assert _metric(metrics, "k3dm_skill_missed_sessions", {"skill": "verify-dispatch", "window": "all"}).endswith(" 0")
    assert "PROMPT-SECRET-MARKER" not in metrics and "ARG-SECRET-MARKER" not in metrics


@pytest.mark.parametrize("command,rule", [
    ("make codex-land", "verify-dispatch"),
    ("codex-dispatch start --spec=docs/plans/x.md", "spec-review"),
    ("codex-dispatch start --spec /r/docs/bugs/x.md", "spec-review"),
    ("tee docs/bugs/x.md", "bugfix"),
    ("echo x > docs/bugs/x.md", "bugfix"),
    ("echo x >> docs/bugs/x.md", "bugfix"),
])
def test_each_bash_rule_positive_control_alone(tmp_path, command, rule):
    assert FIXTURE.is_dir() and (FIXTURE / "parent.jsonl").is_file()
    assert _scan_bash(tmp_path, command)["triggers"] == {rule: 1}


@pytest.mark.parametrize("command", [
    "grep 'codex-dispatch land' x",
    "echo codex-dispatch land",
    "cat <<EOF\ncodex-dispatch land\nEOF",
    'git commit -m "codex-dispatch land"',
    "codex-dispatch land --help",
    "bin/k3dm-codex-dispatch land --help",
    "codex-dispatch start --spec docs/plans/x.md --role review",
    "codex-dispatch start --spec docs/plans/review-x.md",
    "bin/k3dm-codex-dispatch start --role review --spec docs/plans/x.md",
])
def test_each_bash_near_miss_has_no_trigger(tmp_path, command):
    assert FIXTURE.is_dir() and (FIXTURE / "parent.jsonl").is_file()
    assert _scan_bash(tmp_path, command)["triggers"] == {}


@pytest.mark.parametrize("path,tool", [
    ("docs/bugs/README.md", "Write"),
    ("docs/bugs/x.md", "Edit"),
])
def test_non_write_bug_paths_have_no_trigger(tmp_path, path, tool):
    assert FIXTURE.is_dir() and (FIXTURE / "parent.jsonl").is_file()
    transcript = tmp_path / "record.jsonl"
    _write_records(transcript, [_record([_tool(tool, {"file_path": path, "content": "ignored"})])])
    assert scan_file(transcript)["triggers"] == {}


def test_write_bug_doc_fires_alone(tmp_path):
    assert FIXTURE.is_dir() and (FIXTURE / "parent.jsonl").is_file()
    transcript = tmp_path / "write.jsonl"
    _write_records(transcript, [_record([_tool("Write", {"file_path": "docs/bugs/x.md", "content": ""})])])
    assert scan_file(transcript)["triggers"] == {"bugfix": 1}


@pytest.mark.parametrize("command,rule", [
    ("bin/k3dm-codex-dispatch land --slug x", "verify-dispatch"),
    ("/r/bin/k3dm-codex-dispatch land --slug x", "verify-dispatch"),
    ("bin/k3dm-codex-dispatch start --spec docs/plans/x.md", "spec-review"),
])
def test_k3dm_dispatch_executable_alias_fires_alone(tmp_path, command, rule):
    assert FIXTURE.is_dir() and (FIXTURE / "parent.jsonl").is_file()
    assert _scan_bash(tmp_path, command)["triggers"] == {rule: 1}


@pytest.mark.parametrize("content,expected", [
    ("<command-name>/handoff</command-name>", "handoff"),
    ([{"type": "text", "text": "<command-name>/handoff</command-name>"}], "handoff"),
])
def test_slash_command_string_and_list_content_count(tmp_path, content, expected):
    assert FIXTURE.is_dir() and (FIXTURE / "parent.jsonl").is_file()
    path = tmp_path / "slash.jsonl"
    _write_records(path, [_record(content, kind="user")])
    assert scan_file(path)["user_commands"] == {expected: [1796472000]}


def test_user_tool_result_command_name_is_ignored(tmp_path):
    assert FIXTURE.is_dir() and (FIXTURE / "parent.jsonl").is_file()
    path = tmp_path / "tool-result.jsonl"
    _write_records(path, [_record([{"type": "tool_result", "content": "<command-name>/handoff</command-name>"}], kind="user")])
    assert scan_file(path)["user_commands"] == {}


def _scenario(tmp_path, parent_records=(), child_records=()):
    projects = tmp_path / "projects"
    _write_records(projects / "uuid.jsonl", parent_records)
    if child_records:
        _write_records(projects / "uuid/subagents/agent.jsonl", child_records)
    cache = refresh(projects, tmp_path / "cache/sessions.json")
    return render(cache, INSTALLED, NOW)


def _skill(name="bugfix", call_id="skill"):
    return _record([_tool("Skill", {"skill": name}, call_id)])


def _bug_trigger(call_id="write"):
    return _record([_tool("Write", {"file_path": "docs/bugs/x.md", "content": ""}, call_id)])


def _assert_missed(output, opportunity, missed):
    labels = {"skill": "bugfix", "window": "all"}
    assert _metric(output, "k3dm_skill_opportunity_sessions", labels).endswith(f" {opportunity}")
    assert _metric(output, "k3dm_skill_missed_sessions", labels).endswith(f" {missed}")


def test_missed_rule_same_file_and_parent_child_directions(tmp_path):
    assert FIXTURE.is_dir() and (FIXTURE / "parent.jsonl").is_file() and (FIXTURE / "subagents/child.jsonl").is_file()
    output = _scenario(tmp_path / "same", [_bug_trigger(), _skill()])
    _assert_missed(output, 1, 0)
    output = _scenario(tmp_path / "parent-trigger", [_bug_trigger()], [_skill()])
    _assert_missed(output, 1, 0)
    output = _scenario(tmp_path / "child-trigger", [_skill()], [_bug_trigger()])
    _assert_missed(output, 1, 0)


def test_missed_rule_user_slash_trigger_missing_and_skill_without_trigger(tmp_path):
    assert FIXTURE.is_dir() and (FIXTURE / "parent.jsonl").is_file()
    user_skill = _record("<command-name>/bugfix</command-name>", kind="user")
    output = _scenario(tmp_path / "slash", [_bug_trigger(), user_skill])
    _assert_missed(output, 1, 0)
    output = _scenario(tmp_path / "missed", [_bug_trigger()])
    _assert_missed(output, 1, 1)
    output = _scenario(tmp_path / "no-opportunity", [_skill()])
    _assert_missed(output, 0, 0)


def test_deleted_transcript_preserves_exact_invocation_count(tmp_path):
    assert FIXTURE.is_dir() and (FIXTURE / "parent.jsonl").is_file() and (FIXTURE / "subagents/child.jsonl").is_file()
    projects = tmp_path / "projects"
    _write_records(projects / "uuid.jsonl", [])
    _write_records(projects / "uuid/subagents/agent.jsonl", [_skill("verify-dispatch")])
    cache_path = tmp_path / "cache/sessions.json"
    before = refresh(projects, cache_path)
    before_line = _metric(render(before, INSTALLED, NOW), "k3dm_skill_invocations",
                          {"by": "skill_tool", "skill": "verify-dispatch", "window": "all"})
    (projects / "uuid/subagents/agent.jsonl").unlink()
    after = refresh(projects, cache_path)
    after_line = _metric(render(after, INSTALLED, NOW), "k3dm_skill_invocations",
                         {"by": "skill_tool", "skill": "verify-dispatch", "window": "all"})
    assert before_line.endswith(" 1") and after_line == before_line


def test_unchanged_transcript_is_not_reopened(tmp_path, monkeypatch):
    assert FIXTURE.is_dir() and (FIXTURE / "parent.jsonl").is_file()
    project = tmp_path / "projects"
    project.mkdir()
    transcript = project / "s.jsonl"
    transcript.write_text((FIXTURE / "parent.jsonl").read_text())
    calls = []
    original = store.scan_file
    monkeypatch.setattr(store, "scan_file", lambda path: (calls.append(Path(path)) or original(path)))
    cache = tmp_path / "cache/sessions.json"
    refresh(project, cache)
    refresh(project, cache)
    assert calls == [transcript]


def test_cache_permissions_come_from_creation_modes(tmp_path, monkeypatch):
    assert FIXTURE.is_dir() and (FIXTURE / "parent.jsonl").is_file()
    project = tmp_path / "projects"
    _write_records(project / "s.jsonl", [])
    monkeypatch.setattr(store.os, "chmod", lambda *args, **kwargs: (_ for _ in ()).throw(OSError("chmod")))
    cache_path = tmp_path / "private/sessions.json"
    refresh(project, cache_path)
    assert cache_path.parent.stat().st_mode & 0o777 == 0o700
    assert cache_path.stat().st_mode & 0o777 == 0o600


def test_failure_uses_cache_and_redacts_exception(tmp_path, capsys):
    assert FIXTURE.is_dir() and (FIXTURE / "parent.jsonl").is_file()
    skills = tmp_path / "skills"
    (skills / "bugfix").mkdir(parents=True)
    (skills / "bugfix/SKILL.md").write_text("---\n---\n")
    cache = tmp_path / "cache.json"
    cache.write_text(json.dumps({"files": {}}))
    output = collect(tmp_path / "missing", skills, cache, now=100)
    assert "k3dm_skill_scan_ok 0" in output
    assert "OSError" in capsys.readouterr().err


def test_scan_raising_keeps_cached_counts_and_redacts_exception(tmp_path, monkeypatch, capsys):
    assert FIXTURE.is_dir() and (FIXTURE / "parent.jsonl").is_file()
    projects = tmp_path / "projects"
    transcript = projects / "session.jsonl"
    _write_records(transcript, [_skill("verify-dispatch")])
    cache_path = tmp_path / "cache/sessions.json"
    refresh(projects, cache_path)
    _write_records(transcript, [_skill("bugfix")])
    monkeypatch.setattr(store, "scan_file", lambda path: (_ for _ in ()).throw(ValueError("ARG-SECRET-MARKER")))
    skills = tmp_path / "skills/verify-dispatch"
    skills.mkdir(parents=True)
    (skills / "SKILL.md").write_text("---\n---\n")
    output = collect(projects, skills.parent, cache_path, now=NOW)
    captured = capsys.readouterr()
    assert _metric(output, "k3dm_skill_invocations", {"by": "skill_tool", "skill": "verify-dispatch", "window": "all"}).endswith(" 1")
    assert "k3dm_skill_scan_ok 0" in output
    assert "ValueError" in captured.err and "ARG-SECRET-MARKER" not in captured.err


def test_invalid_and_unknown_names_never_emit(tmp_path):
    assert FIXTURE.is_dir() and (FIXTURE / "parent.jsonl").is_file()
    path = tmp_path / "bad.jsonl"
    records = [_record([_tool("Skill", {"skill": name}, str(i)) for i, name in enumerate(
        ("clear", "../x", "UPPER", "a" * 65))])]
    _write_records(path, records)
    scan = scan_file(path)
    assert scan["invalid_names"] == 3
    metrics = render({"files": {"bad.jsonl": {"scan": scan}}}, {"bugfix": "model"}, NOW)
    assert 'skill="clear"' not in metrics


def test_sensitive_fields_never_reach_metrics_cache_or_streams(tmp_path, capsys):
    assert FIXTURE.is_dir() and (FIXTURE / "parent.jsonl").is_file()
    projects = tmp_path / "projects"
    skills = tmp_path / "skills"
    projects.mkdir()
    (skills / "bugfix").mkdir(parents=True)
    (skills / "bugfix/SKILL.md").write_text("---\n---\n")
    transcript = projects / "session.jsonl"
    assistant = _record([
        _tool("Skill", {"skill": "bugfix", "args": "ARG-SECRET-MARKER"}, "a"),
        _tool("Bash", {"command": "echo CMD-SECRET-MARKER"}, "b"),
        _tool("Write", {"file_path": "docs/bugs/PATH-SECRET-MARKER.md", "content": "PATH-CONTENT-SECRET"}, "c"),
    ])
    user = _record([
        {"type": "text", "text": "<command-name>/bugfix</command-name> PROMPT-SECRET-MARKER"},
        {"type": "tool_result", "content": "<command-name>/TOOLRESULT-SECRET-MARKER</command-name>"},
    ], kind="user")
    _write_records(transcript, [assistant, user])
    with transcript.open("ab") as stream:
        stream.write(b"\xff\xfe\n")
    cache_path = tmp_path / "cache/sessions.json"
    output = collect(projects, skills, cache_path, now=NOW)
    cache_bytes = cache_path.read_bytes()
    captured = capsys.readouterr()
    streams = captured.out + captured.err
    for marker in ("PROMPT-SECRET-MARKER", "ARG-SECRET-MARKER", "CMD-SECRET-MARKER",
                   "PATH-SECRET-MARKER", "PATH-CONTENT-SECRET", "TOOLRESULT-SECRET-MARKER"):
        assert marker not in output and marker.encode() not in cache_bytes and marker not in streams
    assert "k3dm_skill_bad_lines 1" in output


def test_payload_has_unique_series_valid_lines_and_trailing_newline(tmp_path):
    assert FIXTURE.is_dir() and (FIXTURE / "parent.jsonl").is_file()
    projects = tmp_path / "projects"
    _write_records(projects / "one.jsonl", [_skill("bugfix"), _bug_trigger()])
    _write_records(projects / "two.jsonl", [_skill("verify-dispatch"), _record("<command-name>/spec-review</command-name>", kind="user")])
    output = render(refresh(projects, tmp_path / "cache/sessions.json"), INSTALLED, NOW)
    pattern = re.compile(r'^k3dm_skill_[a-z_]+(\{[a-z]+="[a-z0-9:_-]+"(,[a-z]+="[a-z0-9:_-]+")*\})? -?[0-9.e+]+$')
    assert output.endswith("\n")
    assert all(pattern.fullmatch(line) for line in output.splitlines())
    keys = []
    for line in output.splitlines():
        metric, _, tail = line.partition("{")
        labels = tail.rsplit("}", 1)[0] if tail else ""
        keys.append((metric, tuple(sorted(re.findall(r'([a-z]+)="([^"]+)"', labels)))))
    assert len(keys) == len(set(keys))


def test_unused_skill_has_zero_counts_and_last_used(tmp_path):
    assert FIXTURE.is_dir() and (FIXTURE / "parent.jsonl").is_file()
    output = render({"files": {}}, {"unused": "model"}, NOW)
    for by in ("skill_tool", "slash_command"):
        for window in ("7d", "30d", "all"):
            assert _metric(output, "k3dm_skill_invocations", {"by": by, "skill": "unused", "window": window}).endswith(" 0")
    assert _metric(output, "k3dm_skill_last_used_timestamp_seconds", {"skill": "unused"}).endswith(" 0")
