import importlib.util
import json
import os
import subprocess
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]
SPEC = importlib.util.spec_from_file_location("papercut", ROOT / "scripts/lib/papercut.py")
papercut = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(papercut)
CLI = ROOT / "bin/k3dm-papercut"


def fixture(tmp_path):
    store, home = tmp_path / "store", tmp_path / "home"
    store.mkdir(); home.mkdir()
    assert store == tmp_path / "store" and home == tmp_path / "home"
    return store, home


def invoke(env, *args):
    return subprocess.run([str(CLI), *args], env=env, capture_output=True, text=True)


def test_count_papercuts(tmp_path):
    assert tmp_path.is_dir()
    assert papercut.count_papercuts("a\nPapercuts:\n- a\n- b\n\nmore") == 2
    assert papercut.count_papercuts("Papercuts: none") == 0
    assert papercut.count_papercuts("no heading") == 0
    assert papercut.count_papercuts("papercuts:\n" + "- x\n" * 7) == 5
    assert papercut.count_papercuts("Papercuts:\n- a\n\nPapercuts:\n- b\n- c\n") == 2
    assert papercut.count_papercuts("Papercuts: none\n\nPapercuts:\n- a") == 1
    assert papercut.count_papercuts("Papercuts:\n- a\n\nPapercuts: none") == 0
    assert papercut.count_papercuts("Papercuts:\n\n- a") == 0


def own_run(tmp_path, name="some-slug", version="v1.50.0"):
    run = tmp_path / version / (name + ".run")
    run.mkdir(parents=True)
    (run / "repo").write_text(str(ROOT) + "\n")
    return run


def test_harvest_reads_the_end_of_a_long_report(tmp_path):
    assert tmp_path.is_dir()
    store, home = fixture(tmp_path)
    run = own_run(tmp_path)
    (run / "last-message.md").write_bytes(b"x" * (5 * 1024 * 1024) + b"\nPapercuts:\n- x\n")
    assert papercut.harvest(str(run), 1, str(store), now="2026-12-14T12:00:00Z", own_root=str(ROOT)) == 1
    assert papercut.read_records(store)[0][0]["n"] == 1
    (run / "last-message.md").write_text("Papercuts:\n- x\n" + "x" * (5 * 1024 * 1024))
    assert papercut.harvest(str(run), 1, str(store), now="2026-12-14T12:00:00Z", own_root=str(ROOT)) == 0
    assert len(papercut.read_tail(run / "last-message.md")) <= 80000
    original_fdopen = papercut.os.fdopen
    reads = []

    class Reader:
        def __init__(self, wrapped):
            self.wrapped = wrapped
        def __enter__(self):
            self.wrapped.__enter__()
            return self
        def __exit__(self, *args):
            return self.wrapped.__exit__(*args)
        def fileno(self):
            return self.wrapped.fileno()
        def seek(self, *args):
            return self.wrapped.seek(*args)
        def read(self, size=-1):
            result = self.wrapped.read(size)
            reads.append(len(result))
            return result

    papercut.os.fdopen = lambda *args, **kwargs: Reader(original_fdopen(*args, **kwargs))
    try:
        papercut.read_tail(run / "last-message.md")
    finally:
        papercut.os.fdopen = original_fdopen
    assert sum(reads) <= 80001
    boundary_run = own_run(tmp_path, "boundary-slug")
    boundary = boundary_run / "last-message.md"
    boundary.write_bytes(b"x" * 79980 + b"Papercuts:\n- a")
    assert papercut.count_papercuts(papercut.read_tail(boundary)) == 0
    boundary.write_bytes(b"x" * 79980 + b"\nPapercuts:\n- a")
    assert papercut.count_papercuts(papercut.read_tail(boundary)) == 1
    boundary.write_bytes(b"\xff" * 100 + b"\nPapercuts:\n- a")
    assert papercut.harvest(str(boundary_run), 1, str(store), now="2026-12-14T12:00:00Z", own_root=str(ROOT)) == 0
    boundary.write_bytes("é".encode() * 100 + b"\nPapercuts:\n- a")
    assert papercut.harvest(str(boundary_run), 1, str(store), now="2026-12-14T12:00:00Z", own_root=str(ROOT)) == 1


def test_harvest_writes_count_and_pointer_only(tmp_path):
    assert tmp_path.is_dir()
    store, home = fixture(tmp_path)
    env = {**os.environ, "HOME": str(home), "K3DM_PAPERCUT_DIR": str(store)}
    run = own_run(tmp_path)
    (run / "last-message.md").write_text("Papercuts:\n- canaryitemword\n- canarypassword9\n- third\n")
    one = invoke(env, "harvest", "--run", str(run), "--n", "1")
    assert one.stdout.strip() == "harvested 1" and one.returncode == 0
    lines = (store / "papercuts.jsonl").read_text().splitlines()
    rec = papercut.validate(json.loads(lines[0]))
    assert rec["source"] == "report" and rec["tool"] == "other" and rec["cat"] == "reported" and rec["n"] == 3
    assert rec["run"] == "v1.50.0/some-slug" and rec["call"] == "lastmessage-1" and rec["sig"] == rec["session"] == ""
    assert "canary" not in "".join(p.read_text(errors="ignore") for p in store.iterdir() if p.is_file())
    assert invoke(env, "harvest", "--run", str(run), "--n", "1").stdout.strip() == "harvested 0"
    (run / "last-message-2.md").write_text("Papercuts:\n- second\n")
    assert invoke(env, "harvest", "--run", str(run), "--n", "2").stdout.strip() == "harvested 1"
    (run / "last-message.md").write_text("Papercuts: none\n")
    assert invoke(env, "harvest", "--run", str(run), "--n", "1").stdout.strip() == "harvested 0"


def test_harvest_refuses_other_repos_and_never_fails(tmp_path):
    assert tmp_path.is_dir()
    store, home = fixture(tmp_path)
    env = {**os.environ, "HOME": str(home), "K3DM_PAPERCUT_DIR": str(store)}
    run = own_run(tmp_path)
    (run / "last-message.md").write_text("Papercuts:\n- x\n")
    assert invoke(env, "harvest", "--run", str(run), "--n", "1").stdout.strip() == "harvested 1"
    foreign = tmp_path / "foreign"
    foreign.mkdir()
    git_env = {**env, "GIT_CONFIG_GLOBAL": "/dev/null", "GIT_CONFIG_SYSTEM": "/dev/null"}
    subprocess.run(["git", "init", str(foreign)], env=git_env, check=True, capture_output=True)
    (foreign / "seed").write_text("seed")
    subprocess.run(["git", "-C", str(foreign), "-c", "user.name=Fixture", "-c", "user.email=fixture@example.invalid", "add", "seed"], env=git_env, check=True, capture_output=True)
    subprocess.run(["git", "-C", str(foreign), "-c", "user.name=Fixture", "-c", "user.email=fixture@example.invalid", "commit", "-m", "seed"], env=git_env, check=True, capture_output=True)
    for foreign_path in (foreign,):
        foreign_run = own_run(tmp_path, "foreign-run")
        (foreign_run / "repo").write_text(str(foreign_path) + "\n")
        (foreign_run / "last-message.md").write_text("Papercuts:\n- foreign\n")
        result = invoke(env, "harvest", "--run", str(foreign_run), "--n", "1")
        assert result.stdout.strip() == "harvested 0" and result.returncode == 0 and not result.stderr
        import shutil
        shutil.rmtree(foreign_run)
    linked = tmp_path / "foreign-worktree"
    subprocess.run(["git", "-C", str(foreign), "worktree", "add", "-b", "linked", str(linked)], env=git_env, check=True, capture_output=True)
    linked_run = own_run(tmp_path, "linked-run")
    (linked_run / "repo").write_text(str(linked) + "\n")
    (linked_run / "last-message.md").write_text("Papercuts:\n- foreign\n")
    assert invoke(env, "harvest", "--run", str(linked_run), "--n", "1").stdout.strip() == "harvested 0"
    for marker in ("project", "spec.md"):
        metadata_run = own_run(tmp_path, "metadata-" + marker.replace(".", "-"))
        (metadata_run / "last-message.md").write_text("Papercuts:\n- metadata\n")
        (metadata_run / marker).touch()
        result = invoke(env, "harvest", "--run", str(metadata_run), "--n", "1")
        assert result.stdout.strip() == "harvested 0" and result.returncode == 0 and not result.stderr
    for bad in (tmp_path / "not-run", tmp_path / "v1.x" / "x.run", tmp_path / "v1.2.3" / "..bad.run", tmp_path / "v1.2.3" / ("x" * 201 + ".run")):
        bad.mkdir(parents=True)
        result = invoke(env, "harvest", "--run", str(bad), "--n", "1")
        assert result.stdout.strip() == "harvested 0" and result.returncode == 0 and not result.stderr
    long_slug = own_run(tmp_path, "s" * 150)
    (long_slug / "last-message.md").write_text("Papercuts:\n- x\n")
    assert invoke(env, "harvest", "--run", str(long_slug), "--n", "1").stdout.strip() == "harvested 1"
    resume_run = own_run(tmp_path, "resume-slug")
    (resume_run / "last-message-150.md").write_text("Papercuts:\n- x\n")
    assert invoke(env, "harvest", "--run", str(resume_run), "--n", "150").stdout.strip() == "harvested 1"
    missing = own_run(tmp_path, "missing-report")
    result = invoke(env, "harvest", "--run", str(missing), "--n", "1")
    assert result.stdout.strip() == "harvested 0" and result.returncode == 0 and not result.stderr
    report_dir = own_run(tmp_path, "directory-report")
    (report_dir / "last-message.md").mkdir()
    result = invoke(env, "harvest", "--run", str(report_dir), "--n", "1")
    assert result.stdout.strip() == "harvested 0" and result.returncode == 0 and not result.stderr
    binary = own_run(tmp_path, "binary-report")
    (binary / "last-message.md").write_bytes(b"\xff\xff\nPapercuts:\n- x\n")
    result = invoke(env, "harvest", "--run", str(binary), "--n", "1")
    assert result.stdout.strip() == "harvested 0" and result.returncode == 0 and not result.stderr
    blocked_store = tmp_path / "blocked-store"
    blocked_store.write_text("not a directory")
    blocked_env = {**env, "K3DM_PAPERCUT_DIR": str(blocked_store)}
    result = invoke(blocked_env, "harvest", "--run", str(run), "--n", "1")
    assert result.stdout.strip() == "harvested 0" and result.returncode == 0 and not result.stderr
    assert invoke(env, "harvest", "--run", str(run), "--n", "missing").stdout.strip() == "harvested 0"
    assert invoke(env, "harvest").returncode == 2


def test_add_accepts_enum_words_only(tmp_path):
    assert tmp_path.is_dir()
    store, home = fixture(tmp_path)
    env = {**os.environ, "HOME": str(home), "K3DM_PAPERCUT_DIR": str(store), "CLAUDE_CODE_SESSION_ID": "abcdefgh"}
    good = invoke(env, "add", "--tool", "make", "--cat", "unexpected-effect")
    assert good.stdout.strip() == "papercut recorded"
    assert json.loads((store / "papercuts.jsonl").read_text().splitlines()[0])["session"] == "abcdefgh"
    assert invoke(env, "add", "--tool", "git", "--sub", "commit", "--cat", "workaround-needed").returncode == 0
    invalid_session_env = {**env, "CLAUDE_CODE_SESSION_ID": "session with space"}
    assert invoke(invalid_session_env, "add", "--tool", "make", "--cat", "unexpected-effect").returncode == 0
    assert json.loads((store / "papercuts.jsonl").read_text().splitlines()[-1])["session"] == ""
    for argv in (("--tool", "x $(touch pwned)", "--cat", "unexpected-effect"), ("--tool", "make", "--sub", "commit", "--cat", "unexpected-effect"), ("--tool", "make", "--cat", "made-up"), ("--tool", "make", "--cat", "a b")):
        result = invoke(env, "add", *argv)
        assert result.returncode == 2 and result.stdout.strip() == "invalid value"
    assert not (home / "pwned").exists()


def test_skill_block_is_installable(tmp_path):
    assert tmp_path.is_dir()
    doc = (ROOT / "docs/howto/papercut-loop.md").read_text()
    block = doc.split("```markdown\n", 1)[1].split("\n```\n", 1)[0]
    assert "name: log-papercut" in block and "description:" in block
    assert block.index("## What NOT to do") < block.index("## Steps")
    assert sum('bin/k3dm-papercut" add --tool' in line for line in block.splitlines()) == 1
    tools = ("k3d-manager", "k3dm-codex-dispatch", "k3dm-hub-deploy", "k3dm-hub-promote", "k3dm-repo-sync", "k3dm-cloud-request", "make", "git", "other")
    cats = papercut.CATS + papercut.SKILL_CATS
    assert all(word in block for word in tools + cats)
    store, home = fixture(tmp_path)
    env = {**os.environ, "HOME": str(home), "K3DM_PAPERCUT_DIR": str(store)}
    for tool in tools:
        result = invoke(env, "add", "--tool", tool, "--cat", "unexpected-effect")
        assert result.returncode == 0 and result.stdout.strip() == "papercut recorded"
    for category in cats:
        result = invoke(env, "add", "--tool", "other", "--cat", category)
        assert result.returncode == 0 and result.stdout.strip() == "papercut recorded"
