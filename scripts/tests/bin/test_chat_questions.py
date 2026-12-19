import json
import fcntl
import multiprocessing
import os
import re
import subprocess
import sys
import time
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parents[3]
CLI = ROOT / "bin/k3dm-question"
sys.path.insert(0, str(ROOT / "scripts/lib"))


@pytest.fixture
def env(tmp_path, monkeypatch):
    home, state = tmp_path / "home", tmp_path / "state"
    home.mkdir()
    store = state / "k3d-manager/waiting/questions.json"
    assert store.is_relative_to(tmp_path)
    monkeypatch.setenv("HOME", str(home))
    monkeypatch.setenv("XDG_STATE_HOME", str(state))
    return {**os.environ, "HOME": str(home), "XDG_STATE_HOME": str(state)}, store


def call(env, *args):
    return subprocess.run([str(CLI), *args], env=env, text=True, capture_output=True, check=False)


def test_add_list_close_round_trip(env):
    variables, store = env
    added = call(variables, "add", "--project", "repo", "--title", "Need a choice")
    assert added.returncode == 0 and re.fullmatch(r"[0-9a-f]{12}\n", added.stdout)
    question_id = added.stdout.strip()
    listed = call(variables, "list", "--json")
    rows = json.loads(listed.stdout)
    assert set(rows[0]) == {"id", "project", "title", "suggest", "why", "since_ts"}
    assert call(variables, "close", question_id).returncode == 0
    assert json.loads(call(variables, "list", "--json").stdout) == []
    assert call(variables, "close", question_id).returncode == 1
    bad = call(variables, "close", "x;y")
    assert bad.returncode == 2 and "x;y" not in bad.stderr


def test_same_question_keeps_id_and_since(env, monkeypatch):
    import chat_questions
    variables, _ = env
    monkeypatch.setenv("HOME", variables["HOME"])
    monkeypatch.setenv("XDG_STATE_HOME", variables["XDG_STATE_HOME"])
    one = chat_questions.add("repo", "Same   title", now=10)
    two = chat_questions.add("repo", "Same title", suggest="Try A", now=20)
    other = chat_questions.add("other", "Same title", now=20)
    rows = chat_questions.load()
    assert one == two and len(rows) == 2 and rows[0]["since_ts"] == 10 and rows[0]["suggest"] == "Try A"
    assert other != one


def test_text_is_cleaned_and_scrubbed(env):
    from webhook.redact import scrub_credentials
    from chat_questions import clean
    variables, store = env
    token = "s." + "a" * 30
    token_prefix = token[:10]
    why_cut = "ordinary " + "w" * 280 + " " + token
    assert scrub_credentials(why_cut[:300])[-10:] == token_prefix
    assert call(variables, "add", "--project", "repo", "--title", "choice\x1b\n\u202e token=canary123", "--why", why_cut).returncode == 0
    first = store.read_text()
    outputs = call(variables, "list").stdout + call(variables, "list", "--json").stdout
    assert token_prefix not in first + outputs
    assert "choice" in first
    assert "\x1b" not in first and "\n" not in json.loads(first.splitlines()[0])["questions"][0]["title"]
    assert "\u202e" not in first

    three_lines = "ordinary-first\nclient-key-data: canary456\nordinary-last"
    assert call(variables, "add", "--project", "repo", "--title", "second", "--why", three_lines).returncode == 0
    token_value = "ghp_" + "x" * 36
    split_token = token_value[:20] + "\u200b" + token_value[20:]
    assert call(variables, "add", "--project", "repo", "--title", "third", "--why", split_token).returncode == 0
    raw = store.read_text()
    outputs = call(variables, "list").stdout + call(variables, "list", "--json").stdout
    assert "canary456" not in raw + outputs and "ordinary-first" in raw + outputs
    assert token_value[:20] not in raw + outputs and token_value[20:] not in raw + outputs
    assert "ordinary" in clean("ordinary words", 100)


def test_rejects_bad_input(env):
    variables, store = env
    assert call(variables, "add", "--project", "repo", "--title", "valid").returncode == 0
    before = store.read_bytes()
    for project, title in [("", "x"), ("../x", "x"), ("a b", "x"), ("a" * 61, "x"), ("repo", ""), ("repo", "\x01")]:
        result = call(variables, "add", "--project", project, "--title", title)
        assert result.returncode == 2 and "Traceback" not in result.stderr
        assert store.read_bytes() == before
    for index in range(49):
        assert call(variables, "add", "--project", "repo", "--title", f"q{index}").returncode == 0
    before = store.read_bytes()
    assert call(variables, "add", "--project", "repo", "--title", "overflow").returncode == 2
    assert store.read_bytes() == before


def test_damaged_store_is_never_overwritten(env):
    import chat_questions
    import pytest
    variables, store = env
    assert call(variables, "add", "--project", "repo", "--title", "valid").returncode == 0
    valid = json.loads(store.read_text())
    store.parent.mkdir(parents=True, exist_ok=True)
    bads = []
    bads.append(b"{")
    data = dict(valid); data["v"] = 2; bads.append(json.dumps(data).encode())
    data = dict(valid); data["questions"] = [dict(valid["questions"][0])]; del data["questions"][0]["why"]; bads.append(json.dumps(data).encode())
    data = dict(valid); data["extra"] = 1; bads.append(json.dumps(data).encode())
    data = dict(valid); data["questions"] = [dict(valid["questions"][0], extra="x")]; bads.append(json.dumps(data).encode())
    data = dict(valid); data["questions"] = [dict(valid["questions"][0], since_ts=True)]; bads.append(json.dumps(data).encode())
    data = dict(valid); data["v"] = True; bads.append(json.dumps(data).encode())
    data = dict(valid); data["questions"] = [valid["questions"][0], dict(valid["questions"][0])]; bads.append(json.dumps(data).encode())
    for contents in bads:
        store.write_bytes(contents)
        before = store.read_bytes()
        with pytest.raises(ValueError):
            chat_questions.load()
        with pytest.raises(ValueError):
            chat_questions.add("repo", "x")
        with pytest.raises(ValueError):
            chat_questions.close(valid["questions"][0]["id"])
        assert call(variables, "add", "--project", "repo", "--title", "x").returncode == 2
        assert store.read_bytes() == before
    store.write_text(json.dumps(valid), encoding="utf-8")
    assert chat_questions.load() == valid["questions"]
    assert call(variables, "add", "--project", "repo", "--title", "works").returncode == 0
    assert chat_questions.close(valid["questions"][0]["id"]) is True


def test_modes_and_lock(env, tmp_path):
    import chat_questions
    variables, store = env
    added = call(variables, "add", "--project", "repo", "--title", "mode")
    assert added.returncode == 0
    assert store.stat().st_mode & 0o777 == 0o600
    assert store.parent.stat().st_mode & 0o777 == 0o700
    assert (store.parent / "questions.lock").stat().st_mode & 0o777 == 0o600
    lock_path = store.with_name("questions.lock")
    with lock_path.open("r+") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        before = store.read_bytes()
        child = subprocess.Popen([str(CLI), "add", "--project", "repo", "--title", "lock-wait"],
                                 env=variables, text=True, stdout=subprocess.PIPE, stderr=subprocess.PIPE)
        time.sleep(1)
        assert child.poll() is None and store.read_bytes() == before
        fcntl.flock(lock, fcntl.LOCK_UN)
        stdout, stderr = child.communicate(timeout=10)
    assert child.returncode == 0, stderr
    assert "lock-wait" in store.read_text()

    ctx = multiprocessing.get_context("fork")
    barrier = ctx.Barrier(8)
    def worker(worker_id):
        barrier.wait()
        for index in range(5):
            chat_questions.add("parallel", f"worker-{worker_id}-{index}")
    processes = [ctx.Process(target=worker, args=(worker_id,)) for worker_id in range(8)]
    for process in processes: process.start()
    for process in processes: process.join(20)
    assert all(process.exitcode == 0 for process in processes)
    assert len([row for row in chat_questions.load() if row["project"] == "parallel"]) == 40
    assert not list(store.parent.glob(".questions-*"))

    missing = tmp_path / "missing"
    missing_store = missing / "k3d-manager/waiting/questions.json"
    assert missing_store.is_relative_to(tmp_path)
    missing_env = {**variables, "XDG_STATE_HOME": str(missing)}
    assert call(missing_env, "close", "abcdef123456").returncode == 1
    assert not missing.exists()

    empty_xdg = {**variables, "XDG_STATE_HOME": ""}
    fallback_store = Path(variables["HOME"]) / ".local/state/k3d-manager/waiting/questions.json"
    assert fallback_store.is_relative_to(Path(variables["HOME"]).parent)
    assert call(empty_xdg, "add", "--project", "repo", "--title", "fallback").returncode == 0
    assert fallback_store.exists()
