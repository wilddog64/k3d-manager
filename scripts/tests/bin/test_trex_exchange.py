import json
import os
import shutil
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT / "scripts/lib"))
from trex_exchange import exchanges, opening, read_exchange


def fixture_run(tmp_path, slug="task", agent="codex"):
    root = tmp_path / "worktrees"
    folder = root / "v1" / f"{slug}.run"
    folder.mkdir(parents=True)
    (folder / "spec.md").write_text("# Useful task title\n")
    (folder / "spec").write_text("docs/plans/fallback.md\n")
    (folder / "prompt.md").write_text("You are a standing dispatcher helper. NEVER DISPLAY THIS LINE.\n")
    (folder / "last-message.md").write_text("Implemented the safe collector.\n")
    return root, folder, agent


def rows_by_round(result):
    return [(row["round"], row["who"]) for row in result]


def test_rounds_of_a_codex_dispatch(tmp_path):
    root, folder, _ = fixture_run(tmp_path)
    one = read_exchange(root, "v1", "task", "codex", False)
    assert rows_by_round(one) == [(1, "claude"), (1, "agent")]
    assert one[0]["text"] == "Useful task title"
    assert "NEVER DISPLAY" not in json.dumps(one)
    for count in (3, 5):
        for n in range(2, count + 1):
            (folder / f"prompt-{n}.md").write_text(f"Correction round {n}: do this.\n")
            (folder / f"last-message-{n}.md").write_text(f"Agent answer {n}.\n")
        got = read_exchange(root, "v1", "task", "codex", False)
        selected = list(range(max(1, count - 2), count + 1))
        assert [n for n, _ in rows_by_round(got)] == [n for n in selected for _ in (0, 1)]
    for n in (8, 9, 10, 11):
        (folder / f"prompt-{n}.md").write_text(f"Round {n} request.\n")
        (folder / f"last-message-{n}.md").write_text(f"Round {n} answer.\n")
    got = read_exchange(root, "v1", "task", "codex", False)
    assert [got[i]["round"] for i in range(0, len(got), 2)] == [9, 10, 11]
    assert [got[i]["round"] for i in range(1, len(got), 2)] == [9, 10, 11]
    (folder / "spec.md").write_text("# " + "X" * 260 + "\n")
    assert len(read_exchange(root, "v1", "task", "codex", False)[0]["text"]) <= 240
    clean_root, clean_folder, _ = fixture_run(tmp_path / "title-cases")
    spec_dir = clean_root / "v1/task/docs/plans"
    spec_dir.mkdir(parents=True)
    (spec_dir / "fallback.md").write_text("No title here either.\n")
    (clean_folder / "spec.md").write_text("No markdown title here.\n")
    assert read_exchange(clean_root, "v1", "task", "codex", False)[0]["text"] == "fallback"
    (clean_folder / "spec.md").write_text("# preferred run spec\n")
    assert read_exchange(clean_root, "v1", "task", "codex", False)[0]["text"] == "preferred run spec"
    (clean_folder / "spec.md").write_text("# unknown\n")
    unknown_title = read_exchange(clean_root, "v1", "task", "codex", False)[0]
    assert (unknown_title["state"], unknown_title["text"], unknown_title["ts"] is None) == ("ok", "unknown", False)
    (folder / "prompt-02.md").write_text("bad zero padded round")
    (folder / "prompt-x.md").write_text("bad non-number round")
    (folder / "last-message-7.md").write_text("answer without prompt")
    assert 7 not in [n for n, _ in rows_by_round(read_exchange(root, "v1", "task", "codex", False))]


def test_rounds_of_an_agy_dispatch(tmp_path):
    root, folder, _ = fixture_run(tmp_path, agent="agy")
    response = "Done after checking the changes."
    (folder / "agy.log").write_text(json.dumps({"response": response, "canary": "foreign secret"}) + "\n")
    (folder / "prompt-2.md").write_text("Second request.\n")
    (folder / "agy-2.log").write_text(json.dumps({"response": "Second answer."}) + "\n")
    assert read_exchange(root, "v1", "task", "agy", False)[1]["text"] == response
    assert read_exchange(root, "v1", "task", "agy", False)[3]["text"] == "Second answer."
    assert "foreign secret" not in json.dumps(read_exchange(root, "v1", "task", "agy", False))
    (folder / "agy-2.log").write_text("warning before response\n" + json.dumps({"response": "Warning did not hide this."}) + "\n")
    assert read_exchange(root, "v1", "task", "agy", False)[3]["text"] == "Warning did not hide this."
    for content in ('{"response":', '[{"response":"x"}]', '{"response":42}'):
        (folder / "agy-2.log").write_text(content)
        newest = read_exchange(root, "v1", "task", "agy", False)[3]
        finished = read_exchange(root, "v1", "task", "agy", True)[3]
        assert (newest["state"], newest["text"], newest["ts"]) == ("working", None, None)
        assert (finished["state"], finished["text"], finished["ts"]) == ("none", None, None)
    assert read_exchange(root, "v1", "task", "unknown-agent", False) is None


def test_working_none_and_unknown(tmp_path):
    root, folder, _ = fixture_run(tmp_path)
    (folder / "last-message.md").write_text("")
    item = read_exchange(root, "v1", "task", "codex", False)[1]
    assert (item["state"], item["text"], item["ts"]) == ("working", None, None)
    item = read_exchange(root, "v1", "task", "codex", True)[1]
    assert (item["state"], item["text"], item["ts"]) == ("none", None, None)
    (folder / "last-message.md").write_text("Round one answer.\n")
    (folder / "prompt.md").unlink()
    (folder / "prompt.md").symlink_to(folder / "spec.md")
    first = read_exchange(root, "v1", "task", "codex", False)
    assert first[0] == {"round": 1, "who": "claude", "state": "unknown", "text": None, "ts": None}
    assert first[1]["text"] == "Round one answer."
    (folder / "prompt.md").unlink()
    (folder / "prompt.md").write_text("standing prompt\n")
    (folder / "prompt-2.md").write_text("older prompt\n")
    (folder / "last-message-2.md").write_text("")
    (folder / "prompt-3.md").write_text("newest prompt\n")
    (folder / "last-message-3.md").write_text("newest answer\n")
    assert read_exchange(root, "v1", "task", "codex", False)[3]["state"] == "none"
    cases = ("link", "folder", "pipe", "large", "no-permission")
    for case in cases:
        name = folder / "last-message-2.md"
        if name.is_dir() and not name.is_symlink():
            name.rmdir()
        elif name.exists() or name.is_symlink():
            name.unlink()
        external = folder.parent / f"outside-{case}"
        if case == "link":
            external.write_text("outside canary")
            name.symlink_to(external)
        elif case == "folder":
            name.mkdir()
        elif case == "pipe":
            os.mkfifo(name)
        elif case == "large":
            name.write_bytes(b"x" * (1024 * 1024 + 1))
        else:
            name.write_text("cannot read")
            name.chmod(0)
            if os.geteuid() == 0:
                name.chmod(0o600)
                continue
        result = read_exchange(root, "v1", "task", "codex", False)
        answer = result[3]
        assert (answer["state"], answer["text"], answer["ts"]) == ("unknown", None, None)
        if case == "no-permission":
            name.chmod(0o600)
    for case in cases:
        name = folder / "prompt-2.md"
        if name.is_dir() and not name.is_symlink():
            name.rmdir()
        elif name.exists() or name.is_symlink():
            name.unlink()
        external = folder.parent / f"prompt-outside-{case}"
        if case == "link":
            external.write_text("prompt canary")
            name.symlink_to(external)
        elif case == "folder":
            name.mkdir()
        elif case == "pipe":
            os.mkfifo(name)
        elif case == "large":
            name.write_bytes(b"x" * (1024 * 1024 + 1))
        else:
            name.write_text("cannot read")
            name.chmod(0)
            if os.geteuid() == 0:
                name.chmod(0o600)
                continue
        (folder / "last-message-2.md").write_text("Still readable.\n")
        result = read_exchange(root, "v1", "task", "codex", False)
        claude = next(row for row in result if row["round"] == 2 and row["who"] == "claude")
        agent = next(row for row in result if row["round"] == 2 and row["who"] == "agent")
        assert claude == {"round": 2, "who": "claude", "state": "unknown", "text": None, "ts": None}
        assert agent["text"] == "Still readable."
        if case == "no-permission":
            name.chmod(0o600)


def test_the_opening_is_the_first_real_paragraph():
    cases = [
        ("# Heading\n\nText here.", "Text here."),
        ("**Defects**\n\nText here.", "Text here."),
        ("# Only heading", "Only heading"),
        ("```\ncode\n```\nReal paragraph.", "Real paragraph."),
        ("- first item\n- second item", "first item - second item"),
        ("one\ntwo\nthree\nfour", "one two three four"),
        ("First paragraph.\nline two.\n\nSecond paragraph.", "First paragraph. line two."),
        ("First\n```\nignored\n```\nSecond", "First"),
        ("First\n---\nSecond", "First"),
        ("First\n# Heading\nSecond", "First"),
        ("~~~\nnever closed\nsecret", ""),
        ("~~~lang\nhide\n~~~\nShow this", "Show this"),
        ("[visible words](/private/path)", "visible words"),
        ("[visible](path/(nested))", "visible"),
        ("a" * 240, "a" * 240),
        ("a" * 239 + " b", "a" * 239 + "…"),
        ("word " * 60, "word " * 47 + "word…"),
        ("z" * 300, "z" * 239 + "…"),
        ("**Defects**", "Defects"),
    ]
    for source, expected in cases:
        assert opening(source) == expected


def test_no_secret_in_the_text():
    token = "ghp" + "_" + "abc123def456xyz789"
    fixed_key = "AKIA" + "1234567890ABCDEF"
    pem = "-----BEGIN " + "PRIVATE KEY-----\n" + "private-data\n"
    home = str(Path.home()) + "/private/file"
    cases = [
        ("Before token=" + token + " after", "Before", "after"),
        ("x" * 234 + " " + fixed_key + " tail", "x" * 234, ""),
        ("safe -----BEGIN " + "\x1b[31m" + "PRIVATE KEY-----\nprivate-data\n", "safe", ""),
        ("safe " + pem + " safe end", "safe", ""),
        ("# -----BEGIN " + "PRIVATE KEY-----\nprivate-data\n", "", ""),
        ("```\n-----BEGIN " + "PRIVATE KEY-----\n```\nprivate-data\n", "", ""),
        ("safe " + "AKIA" + "1234567890" + "**ABCDEF**" + " safe", "safe", "safe"),
        ("safe [AKIA1234567890](ignored)ABCDEF safe", "safe", "safe"),
        ("safe -----BEGIN [PRIVATE](ignored)\x1b[31m KEY-----\nprivate-data\n", "safe", ""),
        ("left" + chr(0x202e) + "right", "left", "right"),
        ("open " + home + " done", "open", "done"),
    ]
    for source, before, after in cases:
        out = opening(source)
        assert before in out and after in out
        for secret in (token, fixed_key, "private-data", home):
            assert secret not in out
    cut = opening("x" * 235 + fixed_key + " tail")
    assert len(cut) <= 240 and fixed_key not in cut
    boundary = opening("x" * 234 + " " + fixed_key + " tail")
    assert "AKIA" not in boundary


def test_paths_stay_inside(tmp_path):
    root, folder, _ = fixture_run(tmp_path)
    target = "Foreign canary that must never escape."
    for version, slug in (("..", "task"), ("/", "task"), ("", "task"), (".", "task"),
                          ("v1", ".."), ("v1", "/"), ("v1", ""), ("v1", ".")):
        assert read_exchange(root, version, slug, "codex", False) is None
    (folder / "spec.md").unlink()
    work = root / "v1" / "task"
    work.mkdir()
    (work / "docs/plans").mkdir(parents=True)
    (work / "docs/plans/fallback.md").write_text("# Inside control content")
    (work / "docs/private").mkdir(parents=True)
    (work / "docs/private/x.md").write_text("# " + target)
    (work / "x.md").write_text("# " + target)
    outside = work / "outside.md"
    outside.write_text("# " + target)
    (folder / "spec").write_text("docs/plans/fallback.md")
    assert read_exchange(root, "v1", "task", "codex", False)[0]["text"] == "Inside control content"

    def assert_refused(path):
        (folder / "spec").write_text(path)
        result = read_exchange(root, "v1", "task", "codex", False)
        assert result[0] == {"round": 1, "who": "claude", "state": "unknown", "text": None, "ts": None}
        assert result[1]["who"] == "agent" and result[1]["text"] == "Implemented the safe collector."
        assert target not in json.dumps(result)

    for path in ("docs/../outside.md", "/tmp/outside.md", "memory-bank/private.md",
                 "docs/private/x.md", "docs/plans/../../x.md"):
        assert_refused(path)

    foreign_docs = tmp_path / "foreign-docs"
    (foreign_docs / "plans").mkdir(parents=True)
    (foreign_docs / "plans/fallback.md").write_text("# " + target)
    (work / "docs").rename(work / "docs-real")
    (work / "docs").symlink_to(foreign_docs, target_is_directory=True)
    assert_refused("docs/plans/fallback.md")
    (work / "docs").unlink()
    (work / "docs-real").rename(work / "docs")

    (work / "docs/plans").rename(work / "docs/plans-real")
    (work / "docs/plans").symlink_to(foreign_docs / "plans", target_is_directory=True)
    assert_refused("docs/plans/fallback.md")
    (work / "docs/plans").unlink()
    (work / "docs/plans-real").rename(work / "docs/plans")
    (work / "docs/plans/fallback.md").write_text("# " + target)
    assert target in json.dumps(read_exchange(root, "v1", "task", "codex", False))

    foreign_worktree = tmp_path / "foreign-task"
    (foreign_worktree / "docs/plans").mkdir(parents=True)
    (foreign_worktree / "docs/plans/fallback.md").write_text("# " + target)
    work.rename(root / "v1/task-real")
    work.symlink_to(foreign_worktree, target_is_directory=True)
    assert_refused("docs/plans/fallback.md")
    work.unlink()
    (root / "v1/task-real").rename(work)

    (folder / "spec").unlink()
    (folder / "spec").symlink_to(outside)
    assert_refused("docs/plans/fallback.md")
    for kind in ("pipe", "large"):
        (folder / "spec").unlink()
        if kind == "pipe":
            os.mkfifo(folder / "spec")
        else:
            (folder / "spec").write_bytes(b"x" * (1024 * 1024 + 1))
        row = read_exchange(root, "v1", "task", "codex", False)[0]
        assert (row["state"], row["text"], row["ts"]) == ("unknown", None, None)
    root_link = tmp_path / "linked-worktrees"
    root_link.mkdir()
    (root_link / "v1").symlink_to(root / "v1", target_is_directory=True)
    assert read_exchange(root_link, "v1", "task", "codex", False) is None
    (root / "v1/task.run").rename(root / "v1/task-real.run")
    (root / "v1/task.run").symlink_to(root / "v1/task-real.run", target_is_directory=True)
    assert read_exchange(root, "v1", "task", "codex", False) is None


def test_source_adds_the_exchange_to_dispatch_items_only(tmp_path):
    worktrees = tmp_path / "isolated-worktrees"
    valid, run1, _ = fixture_run(worktrees)
    (run1 / "last-message.md").write_text("First answer.\n")
    (valid / "v1" / "other.run").mkdir()
    (valid / "v1" / "other.run/prompt.md").write_text("Ask other.\n")
    (valid / "v1" / "other.run/last-message.md").write_text("Other answer.\n")
    repo = tmp_path / "repo"
    (repo / "bin").mkdir(parents=True)
    (repo / "scripts/lib/webhook").mkdir(parents=True)
    shutil.copyfile(ROOT / "bin/k3dm-trex-source", repo / "bin/k3dm-trex-source")
    (repo / "bin/k3dm-trex-source").chmod(0o755)
    for name in ("trex_exchange.py", "trex_error_lines.py", "chat_questions.py"):
        shutil.copyfile(ROOT / "scripts/lib" / name, repo / "scripts/lib" / name)
    shutil.copyfile(ROOT / "scripts/lib/webhook/redact.py", repo / "scripts/lib/webhook/redact.py")
    (repo / "scripts/lib/webhook/__init__.py").write_text("")
    commands = {
        "k3dm-codex-dispatch": [{"version": "v1", "slug": "task", "agent": "codex", "role": "", "exited": False, "last_event": "start"},
                                {"version": "v1", "slug": "other", "agent": "codex", "role": "", "exited": True, "last_event": "codex_exit"}],
        "k3dm-waiting": [{"source": "ci", "status": "waiting", "branch": "red", "action": "fix CI"},
                         {"source": "dispatches", "status": "waiting", "version": "v9", "slug": "not-open", "action": "wait"}],
        "k3dm-papercut": [], "k3dm-trex-projects": [], "k3dm-trex-usage": [],
    }
    for command, payload in commands.items():
        path = repo / "bin" / command
        path.write_text("#!/usr/bin/env python3\nimport json\nprint(json.dumps(" + repr(payload) + "))\n")
        path.chmod(0o755)
    result = subprocess.run([str(repo / "bin/k3dm-trex-source")], text=True, capture_output=True,
                            env={**os.environ, "K3DM_WORKTREE_ROOT": str(valid)}, check=False, timeout=8)
    assert result.returncode == 0, result.stderr
    items = json.loads(result.stdout)["items"]
    dispatch = [row for row in items if row["id"].startswith("dispatch/")]
    assert [row["exchange"][1]["text"] for row in dispatch] == ["First answer.", "Other answer."]
    assert all("exchange" not in row for row in items if not row["id"].startswith("dispatch/"))
    empty_worktrees = tmp_path / "empty-worktrees"
    empty_worktrees.mkdir()
    baseline = subprocess.run([str(repo / "bin/k3dm-trex-source")], text=True, capture_output=True,
                              env={**os.environ, "K3DM_WORKTREE_ROOT": str(empty_worktrees)}, check=False, timeout=8)
    baseline_dispatch = [row for row in json.loads(baseline.stdout)["items"] if row["id"].startswith("dispatch/")]
    assert [{k: v for k, v in row.items() if k != "exchange"} for row in dispatch] == [
        {k: v for k, v in row.items() if k != "exchange"} for row in baseline_dispatch
    ]
    clock = iter((0.0, 0.0, 3.0, 3.0))
    delayed = exchanges(commands["k3dm-codex-dispatch"], valid, limit=2.0, now=lambda: next(clock))
    assert delayed[0] is not None and delayed[1] is None
    newest_folder = valid / "v1/task.run"
    (newest_folder / "prompt-2.md").write_text("newest fix request\n")
    (newest_folder / "last-message-2.md").write_text("")
    refused = exchanges([{"version": "v1", "slug": "task", "agent": "codex", "exited": False,
                          "last_event": "land_refused"}], valid)[0]
    running = exchanges([{"version": "v1", "slug": "task", "agent": "codex", "exited": False,
                          "last_event": "start"}], valid)[0]
    assert refused[-1] == {"round": 2, "who": "agent", "state": "none", "text": None, "ts": None}
    assert running[-1] == {"round": 2, "who": "agent", "state": "working", "text": None, "ts": None}
    # An exception in one row is isolated by exchanges; later rows still resolve.
    class BrokenRow(dict):
        def get(self, key, default=None):
            if key == "version":
                raise RuntimeError("fixture exception")
            return super().get(key, default)
    isolated = exchanges([BrokenRow(slug="task"), commands["k3dm-codex-dispatch"][0]], valid)
    assert isolated[0] is None and isolated[1] is not None
