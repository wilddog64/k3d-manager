import ast
import datetime
import fcntl
import importlib.util
import inspect
import json
import os
import random
import stat
import string
import sys
import time
import unicodedata
from importlib.machinery import SourceFileLoader
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT / "scripts" / "lib"))
import papercut_notes as notes
import papercut
_cmd_spec = importlib.util.spec_from_file_location("papercut_command", ROOT / "bin" / "k3dm-papercut", loader=SourceFileLoader("papercut_command", str(ROOT / "bin" / "k3dm-papercut")))
papercut_command = importlib.util.module_from_spec(_cmd_spec)
_cmd_spec.loader.exec_module(papercut_command)


def test_clean_note_rules(monkeypatch):
    assert notes.clean_note("fix the land refusal") == "fix the land refusal"
    mention = "<" + "@U123|name" + ">"
    channel = "<" + "#C123|room" + ">"
    link = "<" + "https://example.invalid?q=x" + ">"
    assert notes.clean_note("hi " + mention + " " + channel + " " + link) == "hi <user> <channel> <link>"
    assert notes.clean_note(None) == ""
    assert notes.clean_note(4) == ""
    assert len(notes.clean_note("a" * 400)) == 300
    private_use = next(chr(codepoint) for codepoint in range(0xE000, 0xF900) if unicodedata.category(chr(codepoint)) == "Co")
    for char in (unicodedata.lookup("ZERO WIDTH SPACE"), private_use):
        assert notes.clean_note("wo" + char + "rd") == "word"
    line_sep = unicodedata.lookup("LINE SEPARATOR")
    assert notes.clean_note("a" + line_sep + "b\tc") == "a b c"
    gh_shape = "gh" + "p_" + "madeupword123456789"
    slack_shape = "xox" + "b-" + "madeupword123456789"
    for shape in (gh_shape, slack_shape):
        cleaned = notes.clean_note(shape)
        assert shape not in cleaned and cleaned
    boundaries = (
        "a" * 299 + " b",
        "a" * 298 + "  b",
        "a" * 150 + " " + "b" * 150 + " " + "c" * 150 + " ",
        "a" * 295 + " <@U123|name>",
        "a" * 295 + " " + gh_shape,
        "a" * 299 + line_sep + "b",
    )
    for value in boundaries:
        cleaned = notes.clean_note(value)
        assert notes.clean_note(cleaned) == cleaned
    assert not notes.clean_note(boundaries[0]).endswith(" ")
    # Truncation must leave a result that a second pass cannot change.
    unstable = "a" * 285 + ' password="sample"'
    assert notes._clean_once(unstable) != notes._clean_once(notes._clean_once(unstable))
    tails = (
        ' password="sample"', " password='sample'", " Bearer " + "madeupword123456789",
        " <@U123|mention>word", " <#C123|channel>", " <https://example.invalid/?q=canary>",
    )
    for size in range(270, 300):
        for tail in tails:
            cleaned = notes.clean_note("a" * size + tail)
            assert cleaned and notes.clean_note(cleaned) == cleaned
    hidden = (unicodedata.lookup("ZERO WIDTH SPACE"), private_use, unicodedata.lookup("LINE SEPARATOR"), "\t", " <@U123|name>", " <#C123|room>", " <!here>", " <https://example.invalid/?q=x>", " " + gh_shape, " " + slack_shape, ' password="sample"', " password='sample'", " Bearer madeupword123456789")
    rng = random.Random(150)
    alphabet = string.ascii_letters + " "
    for _ in range(1500):
        value = "".join(rng.choice(alphabet) for _ in range(rng.randrange(0, 420)))
        for _ in range(rng.randrange(0, 4)):
            at = rng.randrange(len(value) + 1)
            value = value[:at] + rng.choice(hidden) + value[at:]
        cleaned = notes.clean_note(value)
        assert notes.clean_note(cleaned) == cleaned
    with monkeypatch.context() as scoped:
        scoped.setattr(notes, "_clean_once", lambda value: str(value) + "x")
        assert notes.clean_note("keeps changing") == ""


def _row(note_id, ts, text):
    return {"v": 1, "id": note_id, "ts": ts, "text": text}


def _file_rows(path):
    return [json.loads(line) for line in path.read_text().splitlines()]


def test_add_note_stores_only_ts_id_text(tmp_path):
    store = tmp_path / "store"
    store.mkdir()
    assert store.is_dir()
    stamp = 1800000000
    assert "uid" not in inspect.signature(notes.add_note).parameters
    assert notes.add_note("hello", store, stamp)
    path = store / "notes.jsonl"
    rows = _file_rows(path)
    assert len(rows) == 1 and set(rows[0]) == {"v", "id", "ts", "text"}
    assert len(rows[0]["id"]) == 16 and all(char in "0123456789abcdef" for char in rows[0]["id"])
    base = datetime.datetime.fromtimestamp(stamp, datetime.timezone.utc)
    many = [_row("{:016x}".format(i + 1), (base - datetime.timedelta(minutes=200 - i)).strftime("%Y-%m-%dT%H:%M:%SZ"), "n{}".format(i)) for i in range(201)]
    assert notes.store_notes(store, many, stamp) == 201
    rows = _file_rows(path)
    assert len(rows) == 200
    assert rows[0]["id"] == "0000000000000003" and rows[-1]["id"] == "00000000000000c9"

    old = _row("1111111111111111", (base - datetime.timedelta(days=31)).strftime("%Y-%m-%dT%H:%M:%SZ"), "old")
    recent = _row("2222222222222222", (base - datetime.timedelta(days=30)).strftime("%Y-%m-%dT%H:%M:%SZ"), "recent")

    age_read_store = tmp_path / "age-read-store"
    age_read_store.mkdir()
    assert age_read_store.is_dir()
    age_read_path = age_read_store / "notes.jsonl"
    age_read_path.write_text(json.dumps(old) + "\n" + json.dumps(recent) + "\n")
    age_read_bytes = age_read_path.read_bytes()
    assert notes.read_notes(age_read_store, stamp) == [recent]
    assert age_read_path.read_bytes() == age_read_bytes

    path.write_text("")
    path.write_text(json.dumps(old) + "\n" + json.dumps(recent) + "\n")
    assert notes.add_note("new store", store, stamp)
    rows = _file_rows(path)
    ids = {row["id"] for row in rows}
    assert old["id"] not in ids and recent["id"] in ids
    assert old["id"] not in {row["id"] for row in notes.read_notes(store, stamp)}
    assert notes.store_notes(store, [recent], stamp) == 0
    assert sum(row["id"] == recent["id"] for row in _file_rows(path)) == 1
    assert path.stat().st_mode & 0o777 == 0o600

    fake_repo = tmp_path / "main-repo"
    (fake_repo / ".git").mkdir(parents=True)
    assert fake_repo.is_dir()
    repo_store = fake_repo / "notes"
    assert repo_store.parent == fake_repo
    refused = papercut.store_dir({"HOME": str(tmp_path), "K3DM_PAPERCUT_DIR": str(repo_store)}, create=True, own_root=fake_repo)
    assert refused is None and notes.add_note("refused", refused, stamp) is False
    target = tmp_path / "symlink-target"
    target.mkdir()
    assert target.is_dir()
    link = tmp_path / "linked-store"
    link.symlink_to(target, target_is_directory=True)
    refused_link = papercut.store_dir({"HOME": str(tmp_path), "K3DM_PAPERCUT_DIR": str(link)}, create=True, own_root=fake_repo)
    assert refused_link is None and notes.add_note("refused", refused_link, stamp) is False

    fd = os.open(store / "papercuts.lock", os.O_CREAT | os.O_RDWR, 0o600)
    try:
        fcntl.flock(fd, fcntl.LOCK_EX | fcntl.LOCK_NB)
        started = time.monotonic()
        assert notes.add_note("busy", store, stamp) is False
        assert time.monotonic() - started < 1.5
    finally:
        fcntl.flock(fd, fcntl.LOCK_UN)
        os.close(fd)

    plain = tmp_path / "plain"
    old_umask = os.umask(0)
    try:
        assert papercut.store_dir({"HOME": str(tmp_path), "K3DM_PAPERCUT_DIR": str(plain)}, create=True) == str(plain)
        assert notes.add_note("mode control", plain, stamp)
    finally:
        os.umask(old_umask)
    assert stat.S_IMODE(plain.stat().st_mode) == 0o700
    assert stat.S_IMODE((plain / "notes.jsonl").stat().st_mode) == 0o600


def _tree_snapshot(path):
    if not path.exists():
        return None
    result = {}
    for item in [path, *sorted(path.rglob("*"))]:
        info = item.lstat()
        result[str(item.relative_to(path.parent))] = (stat.S_IMODE(info.st_mode), info.st_mtime_ns, item.read_bytes() if item.is_file() and not item.is_symlink() else None, item.is_symlink())
    return result


def test_hub_reads_are_read_only(tmp_path, monkeypatch, capsys):
    now = int(time.time())
    home = tmp_path / "home"
    home.mkdir()
    assert home.is_dir()
    monkeypatch.setenv("HOME", str(home))
    missing = tmp_path / "absent"
    monkeypatch.setenv("K3DM_PAPERCUT_HUB_DIR", str(missing))
    before = _tree_snapshot(missing)
    assert notes.read_notes(missing, now) == []
    assert _tree_snapshot(missing) == before
    assert papercut_command.main(["note-export"]) == 0
    output = capsys.readouterr()
    assert output.out == "" and output.err == ""
    assert _tree_snapshot(missing) == before

    public = tmp_path / "public"
    public.mkdir(mode=0o755)
    os.chmod(public, 0o755)
    valid = _row("0123456789abcdef", datetime.datetime.fromtimestamp(now, datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"), "valid")
    bad_extra = dict(valid, extra="x")
    bad_text = dict(valid, id="1123456789abcdef", text="x" * 301)
    bad_id = dict(valid, id="bad-id")
    path = public / "notes.jsonl"
    path.write_text("".join(json.dumps(item) + "\n" for item in (valid, bad_extra, bad_text, bad_id)))
    os.chmod(path, 0o644)
    before = _tree_snapshot(public)
    assert stat.S_IMODE(public.stat().st_mode) == 0o755 and stat.S_IMODE(path.stat().st_mode) == 0o644
    assert notes.read_notes(public, now) == [valid]
    assert _tree_snapshot(public) == before
    monkeypatch.setenv("K3DM_PAPERCUT_HUB_DIR", str(public))
    assert papercut_command.main(["note-export"]) == 0
    output = capsys.readouterr()
    assert output.err == ""
    exported = [json.loads(line) for line in output.out.splitlines()]
    assert exported == [valid]
    assert _tree_snapshot(public) == before

    populated = tmp_path / "populated"
    populated.mkdir(mode=0o700)
    os.chmod(populated, 0o700)
    assert notes.add_note("positive control", populated, now)
    before = _tree_snapshot(populated)
    assert notes.read_notes(populated, now)
    assert _tree_snapshot(populated) == before
    monkeypatch.setenv("K3DM_PAPERCUT_HUB_DIR", str(populated))
    assert papercut_command.main(["note-export"]) == 0
    output = capsys.readouterr()
    assert output.err == "" and len(output.out.splitlines()) == 1
    assert _tree_snapshot(populated) == before

    with monkeypatch.context() as scoped:
        scoped.setattr(notes, "read_notes", lambda *_args: (_ for _ in ()).throw(OSError("unreadable")))
        assert papercut_command.main(["note-export"]) == 0
        output = capsys.readouterr()
        assert output.err == "" and output.out == ""


def test_handle_phone_rules(tmp_path, monkeypatch, capsys, caplog):
    store = tmp_path / "hub"
    store.mkdir()
    assert store.is_dir()
    now = 1800000000
    assert notes.handle_phone("note", uid="mapped", allowlisted=True, role="admin", directory=store, now=now) == (200, {"recorded": True})
    initial_output = capsys.readouterr()
    assert "note" not in initial_output.out + initial_output.err + caplog.text
    before = len(notes.read_notes(store, now))
    for allowlisted, role, uid in ((False, "admin", "mapped"), (True, "reader", "mapped"), (True, "operator", "mapped"), (True, "admin", "")):
        assert notes.handle_phone("denied", uid=uid, allowlisted=allowlisted, role=role, directory=store, now=now) == (403, {"error": "forbidden"})
    assert len(notes.read_notes(store, now)) == before
    assert notes.handle_phone(None, uid="mapped", allowlisted=True, role="admin", directory=store, now=now) == (200, {"recorded": False})
    assert notes.handle_phone(" \t ", uid="mapped", allowlisted=True, role="admin", directory=store, now=now) == (200, {"recorded": False})
    assert len(notes.read_notes(store, now)) == before
    caplog.clear()
    captured_before = capsys.readouterr()
    assert "note" not in captured_before.err

    with monkeypatch.context() as scoped:
        scoped.setattr(notes, "add_note", lambda *_args, **_kwargs: (_ for _ in ()).throw(RuntimeError("exception-canary")))
        assert notes.handle_phone("exception-canary", uid="mapped", allowlisted=True, role="admin", directory=store, now=now) == (200, {"recorded": False})
        out = capsys.readouterr()
        assert "exception-canary" not in out.out + out.err
        assert "exception-canary" not in caplog.text
    assert notes.handle_phone("stderr-canary", uid="mapped", allowlisted=True, role="admin", directory=store, now=now) == (200, {"recorded": True})
    output = capsys.readouterr()
    assert "stderr-canary" not in output.out + output.err + caplog.text
    settled_before = len(notes.read_notes(store, now))

    fake_repo = tmp_path / "other-repo"
    (fake_repo / ".git").mkdir(parents=True)
    refused = papercut.store_dir({"HOME": str(tmp_path), "K3DM_PAPERCUT_DIR": str(fake_repo / "notes")}, create=True, own_root=fake_repo)
    assert refused is None
    assert notes.handle_phone("refused", uid="mapped", allowlisted=True, role="admin", directory=refused, now=now) == (200, {"recorded": False})

    fd = os.open(store / "papercuts.lock", os.O_CREAT | os.O_RDWR, 0o600)
    try:
        fcntl.flock(fd, fcntl.LOCK_EX | fcntl.LOCK_NB)
        started = time.monotonic()
        assert notes.handle_phone("held", uid="mapped", allowlisted=True, role="admin", directory=store, now=now) == (200, {"recorded": False})
        assert time.monotonic() - started < 1.5
    finally:
        fcntl.flock(fd, fcntl.LOCK_UN)
        os.close(fd)
    with monkeypatch.context() as scoped:
        scoped.setattr(notes, "_clean_once", lambda value: str(value) + "x")
        assert notes.add_note("never settles", store, now) is False
        assert notes.handle_phone("never settles", uid="mapped", allowlisted=True, role="admin", directory=store, now=now) == (200, {"recorded": False})
        assert len(notes.read_notes(store, now)) == settled_before
    assert notes.handle_phone("control", uid="mapped", allowlisted=True, role="admin", directory=store, now=now) == (200, {"recorded": True})


def test_new_modules_make_no_outside_calls(tmp_path):
    forbidden = {"subprocess", "socket", "urllib", "http", "ssl", "shlex", "requests"}
    def has_forbidden_import(tree):
        for node in ast.walk(tree):
            if isinstance(node, ast.Import) and any(alias.name.split(".")[0] in forbidden for alias in node.names):
                return True
            if isinstance(node, ast.ImportFrom) and (node.module or "").split(".")[0] in forbidden:
                return True
        return False
    for relative in ("scripts/lib/papercut_notes.py", "scripts/lib/papercut_display.py", "scripts/lib/papercut.py", "bin/k3dm-papercut"):
        path = ROOT / relative
        assert path.is_file()
        tree = ast.parse(path.read_text(), feature_version=(3, 9))
        assert not has_forbidden_import(tree)
        for node in ast.walk(tree):
            if isinstance(node, ast.Call) and isinstance(node.func, ast.Name):
                assert node.func.id not in {"system", "popen", "eval", "exec"}
    pull_path = ROOT / "bin/k3dm-papercut-pull"
    pull_tree = ast.parse(pull_path.read_text(), feature_version=(3, 9))
    assert any(isinstance(node, ast.Import) and any(alias.name == "subprocess" for alias in node.names) for node in ast.walk(pull_tree))
    assert not any(node.arg == "shell" and isinstance(node.value, ast.Constant) and node.value.value is True for node in ast.walk(pull_tree) if isinstance(node, ast.keyword))
    assert has_forbidden_import(ast.parse("import socket"))
    assert "socket" in forbidden
