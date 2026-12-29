"""Validation and isolation tests for planted faults."""
import importlib.util
import io
import json
import shutil
import site
import subprocess
import sys
import tarfile
import time
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parents[3]
SPEC = importlib.util.spec_from_file_location("remote_test_faults", ROOT / "scripts/lib/remote_test/faults.py")
faults = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(faults)


@pytest.fixture(autouse=True)
def same_packages(monkeypatch):
    """Each run gets another HOME; a pytest in the person's own library must still be found."""
    monkeypatch.setenv("PYTHONUSERBASE", site.getuserbase())


def valid():
    return [{"name": "plant one", "edits": [{"file": "test_x.py", "old": "assert True", "new": "assert False"}], "expect": ["test_x"]}]


@pytest.mark.parametrize("bad", [
    b"{}", b"[]", b"null", b"not json",
    json.dumps([{**valid()[0], "extra": 1}]).encode(),
    json.dumps([{**valid()[0], "name": ""}]).encode(),
    json.dumps([valid()[0], valid()[0]]).encode(),
    json.dumps([{**valid()[0], "edits": []}]).encode(),
    json.dumps([{**valid()[0], "expect": [""]}]).encode(),
    json.dumps([{**valid()[0], "edits": [{"file": "../x", "old": "a", "new": "b"}]}]).encode(),
    json.dumps([{**valid()[0], "edits": [{"file": "x\u0000y", "old": "a", "new": "b"}]}]).encode(),
    json.dumps([{**valid()[0], "edits": [{"file": "x", "old": "", "new": "b"}]}]).encode(),
    json.dumps([{**valid()[0], "edits": [{"file": "x", "old": "a", "new": "a"}]}]).encode(),
])
def test_load_rejects_invalid_cases(bad):
    with pytest.raises(ValueError):
        faults.load(bad)


def test_load_accepts_valid_and_rejects_oversize():
    encoded = json.dumps(valid()).encode()
    assert faults.load(encoded) == valid()
    with pytest.raises(ValueError):
        faults.load(b" " * (faults.MAX_BYTES + 1))


def source_tar(tmp_path, text="def test_ok():\n    assert True\n"):
    root = tmp_path / "source"
    root.mkdir(exist_ok=True)
    (root / "test_x.py").write_text(text)
    buffer = io.BytesIO()
    with tarfile.open(fileobj=buffer, mode="w") as archive:
        archive.add(root / "test_x.py", arcname="test_x.py")
    return buffer.getvalue()


def unpack(data, target):
    target.mkdir(parents=True, exist_ok=True)
    with tarfile.open(fileobj=io.BytesIO(data), mode="r:") as archive:
        for member in archive.getmembers():
            assert not Path(member.name).is_absolute() and ".." not in Path(member.name).parts
            destination = target / member.name
            if member.isdir():
                destination.mkdir(parents=True, exist_ok=True)
            else:
                destination.parent.mkdir(parents=True, exist_ok=True)
                with archive.extractfile(member) as source, destination.open("wb") as output:
                    output.write(source.read())


def pytest_command(tree, home, tmp, files):
    return [sys.executable, "-m", "pytest", "-p", "no:cacheprovider", "-q", "-rfE", "--tb=no"] + files


def run_fixture(tmp_path, fault_list, source=None):
    return faults.run(source or source_tar(tmp_path), None, json.dumps(fault_list).encode(), ["test_x.py"],
                      "python", unpack, pytest_command, parent=str(tmp_path))


def test_fault_is_caught_only_by_a_red_named_test_and_next_tree_is_clean(tmp_path):
    lines, code = run_fixture(tmp_path, valid())
    assert code == 0
    assert lines == ["caught: plant one: test_x.py::test_ok", "faults: 1 of 1 caught"]


def test_not_applied_and_bad_path_do_not_run_a_fault(tmp_path, monkeypatch):
    faults_list = [
        {"name": "missing old", "edits": [{"file": "test_x.py", "old": "absent", "new": "x"}], "expect": []},
        {"name": "missing file", "edits": [{"file": "missing.py", "old": "a", "new": "b"}], "expect": []},
    ]
    lines, code = run_fixture(tmp_path, faults_list)
    assert code == 1
    assert lines == ["NOT APPLIED: missing old: edit 1, 0 places", "BAD PATH: missing file: edit 1", "faults: 0 of 2 caught"]


def test_later_edit_not_matching_keeps_all_writes_in_memory(tmp_path):
    fault_list = [{"name": "second edit misses", "edits": [
        {"file": "test_x.py", "old": "assert True", "new": "assert False"},
        {"file": "test_x.py", "old": "absent", "new": "present"}], "expect": []}]
    lines, code = run_fixture(tmp_path, fault_list)
    assert code == 1
    assert lines == ["NOT APPLIED: second edit misses: edit 2, 0 places", "faults: 0 of 1 caught"]


def test_failed_control_stops_before_fault_runs(tmp_path):
    source = source_tar(tmp_path, "def test_bad():\n    assert False\n")
    lines, code = run_fixture(tmp_path, valid(), source)
    assert code == 1
    assert lines[0] == "control: not green (exit 1)"
    assert "faults:" not in "\n".join(lines)


def test_expect_checks_test_name_not_failure_message(tmp_path):
    fault = [{"name": "wrong", "edits": [{"file": "test_x.py", "old": "assert True", "new": "assert False # test_x"}], "expect": ["message-only"]}]
    lines, code = run_fixture(tmp_path, fault)
    assert code == 1
    assert lines[0].startswith("WRONG TEST: wrong: test_x.py::test_ok")


@pytest.mark.parametrize("kind", ["python", "bats"])
def test_exit_zero_is_not_caught_even_when_output_looks_red(tmp_path, kind):
    def command(tree, home, tmp, files):
        return ["sh", "-c", "echo 1..1; echo ok 1 a; echo not ok 1 a; echo 'FAILED x.py::a - b'; exit $(cat test_x.py)"]
    lines, code = play(tmp_path, tar_of(("test_x.py", b"0")), fault("looks red", edit("0", "00")), fault("is red", edit("0", "1")),
                       kind=kind, command=command)
    assert lines == ["NOT CAUGHT: looks red", "caught: is red: " + ("a" if kind == "bats" else "x.py::a"),
                     "faults: 1 of 2 caught"] and code == 1


def test_bats_missing_result_line_uses_control_name(tmp_path, monkeypatch):
    def bats_command(tree, home, tmp, files):
        body = "import pathlib,sys\ns=pathlib.Path('test_x.py').read_text()\n"
        body += "print('1..2\\nok 1 alpha')\n"
        body += "if 'BROKEN' in s: sys.exit(1)\nprint('ok 2 beta')\n"
        return [sys.executable, "-c", body]
    fault = [{"name": "missing tap line", "edits": [
        {"file": "test_x.py", "old": "CONTROL", "new": "BROKEN"}], "expect": ["beta"]}]
    lines, code = faults.run(source_tar(tmp_path, "CONTROL"), None, json.dumps(fault).encode(),
                             ["test_x.py"], "bats", unpack, bats_command, parent=str(tmp_path))
    assert code == 0
    assert lines[0] == "caught: missing tap line: beta (no result line)"


def test_timeout_and_non_test_exit_are_broken_runs(tmp_path, monkeypatch):
    monkeypatch.setattr(faults, "MAX_RUN", 0.15)
    def command(tree, home, tmp, files):
        body = "import pathlib,sys,time\ns=pathlib.Path('test_x.py').read_text()\n"
        body += "time.sleep(2) if 'HANG' in s else sys.exit(2) if 'EXIT2' in s else sys.exit(0)\n"
        return [sys.executable, "-c", body]
    fault = [{"name": "timeout me", "edits": [
        {"file": "test_x.py", "old": "CONTROL", "new": "HANG"}], "expect": []}]
    lines, code = faults.run(source_tar(tmp_path, "CONTROL"), None, json.dumps(fault).encode(),
                             ["test_x.py"], "python", unpack, command, parent=str(tmp_path))
    assert code == 1 and lines[0] == "TIMEOUT: timeout me"
    fault[0]["edits"][0]["new"] = "EXIT2"
    lines, code = faults.run(source_tar(tmp_path, "CONTROL"), None, json.dumps(fault).encode(),
                             ["test_x.py"], "python", unpack, command, parent=str(tmp_path))
    assert code == 1 and lines[0] == "BROKEN RUN: timeout me: exit 2"


def test_each_run_uses_a_new_tree_and_removes_it(tmp_path):
    fault_list = [
        {"name": "first", "edits": [{"file": "test_x.py", "old": "assert True", "new": "assert False"}], "expect": ["test_ok"]},
        {"name": "second", "edits": [{"file": "test_x.py", "old": "assert True", "new": "assert False"}], "expect": ["test_ok"]},
    ]
    lines, code = run_fixture(tmp_path, fault_list)
    assert code == 0
    assert lines[-1] == "faults: 2 of 2 caught"
    assert not list(tmp_path.glob("k3dm-faults-*"))


def test_cleanup_restores_permissions_before_removing_the_tree(tmp_path):
    root = tmp_path / "no-access"
    child = root / "child"
    child.mkdir(parents=True)
    (child / "file").write_text("x")
    child.chmod(0)
    root.chmod(0)
    faults._safe_remove(root)
    assert not root.exists()


def edit(old, new, path="test_x.py"):
    return {"file": path, "old": old, "new": new}


def fault(name, *edits, expect=()):
    return {"name": name, "edits": list(edits), "expect": list(expect)}


def tar_of(*members):
    """(name, bytes) is a file, (name, "-> target") a link."""
    buffer = io.BytesIO()
    with tarfile.open(fileobj=buffer, mode="w") as archive:
        for name, data in members:
            info = tarfile.TarInfo(name)
            if isinstance(data, str):
                info.type, info.linkname = tarfile.SYMTYPE, data[3:]
                archive.addfile(info)
            else:
                info.size = len(data)
                archive.addfile(info, io.BytesIO(data))
    return buffer.getvalue()


def untar(data, target):
    target.mkdir(parents=True)
    subprocess.run(["tar", "-xf", "-", "-C", str(target)], input=data, check=True)


def play(tmp_path, source, *planted, kind="python", command=pytest_command, patch=None, files=("test_x.py",), **options):
    lines, code = faults.run(source, patch, json.dumps(planted).encode(), list(files), kind, untar, command,
                             parent=str(tmp_path), **options)
    assert not list(tmp_path.glob("k3dm-faults-*"))
    return lines, code


@pytest.mark.parametrize("change", [
    {"name": "x" * 81}, {"name": "   "}, {"name": "a\tb"}, {"name": "\u00e9"}, {"name": 1}, {"expect": "x"}, {"expect": ["x"] * 11},
    {"edits": [edit("a", "b")] * 11}, {"edits": [edit("a", "b", "/etc/x")]}, {"edits": [edit("a", "b", "")]},
    {"edits": [edit("a", 1)]}, {"edits": [{**edit("a", "b"), "more": 1}]}, {"edits": [edit("a", "\ud800")]},
])
def test_load_rejects_each_rule(change):
    with pytest.raises(ValueError):
        faults.load(json.dumps([{**valid()[0], **change}]).encode())


def test_load_limits_the_number():
    many = [{**valid()[0], "name": "n{}".format(number)} for number in range(61)]
    assert len(faults.load(json.dumps(many[:60]).encode())) == 60
    with pytest.raises(ValueError):
        faults.load(json.dumps(many).encode())
    with pytest.raises(ValueError):
        faults.load(b"[" * 100000)


def test_every_answer_in_one_job(tmp_path, capsys):
    long_name = "test_" + "long_" * 40
    source = tar_of(("test_x.py", "def test_ok():\n    assert True\n\n\ndef {}():\n    value = 1\n    assert value\n".format(long_name).encode()))
    lines, code = play(
        tmp_path, source,
        fault("caught", edit("assert True", "assert False"), expect=["test_ok"]),
        fault("caught, long name", edit("value = 1", "value = 0"), expect=["long_long"]),
        fault("message only", edit("assert True", "assert False, 'needle'"), expect=["needle"]),
        fault("no change", edit("assert True", "assert 1")),
        fault("syntax", edit("assert True", "assert (")),
        fault("no tests left", edit("def test_ok", "def ok"), edit("def " + long_name, "def other")),
        fault("killed", edit("assert True", "__import__('os').kill(__import__('os').getpid(), 9)")),
        fault("exit 1 without a name", edit("assert True", "__import__('os')._exit(1)")),
        fault("two places", edit("def ", "de ")),
    )
    assert code == 1
    assert lines[0] == "caught: caught: test_x.py::test_ok"
    assert lines[1].startswith("caught: caught, long name: test_x.py::test_long_") and len(lines[1].split(": ")[2]) == 120
    assert lines[2:] == [
        "WRONG TEST: message only: test_x.py::test_ok", "NOT CAUGHT: no change", "BROKEN RUN: syntax: exit 2",
        "BROKEN RUN: no tests left: exit 5", "BROKEN RUN: killed: exit -9", "BROKEN RUN: exit 1 without a name: exit 1",
        "NOT APPLIED: two places: edit 1, 2 places", "faults: 2 of 9 caught"]
    assert capsys.readouterr().out.splitlines() == lines


def test_lines_come_out_while_the_job_runs(tmp_path, capsys):
    seen = []
    source = tar_of(("test_x.py", b"def test_ok():\n    assert True\n"))
    play(tmp_path, source, *[fault(name, edit("assert True", "assert False")) for name in ("one", "two")],
         check=lambda: seen.append(capsys.readouterr().out))
    assert any(text.startswith("caught: one") for text in seen)


BATS = shutil.which("bats")


@pytest.mark.skipif(not BATS, reason="no bats")
def test_real_bats_with_a_replaced_exit_trap(tmp_path):
    def command(tree, home, tmp, files):
        return [BATS, "--formatter", "tap"] + files
    source = tar_of(("lib.sh", b"trap 'true' EXIT\nvalue=1\n"), ("x.bats", b"""@test "plain" { [ 1 = 1 ]; }
@test "sources a script" { source "$BATS_TEST_DIRNAME/lib.sh"; [ "$value" = 1 ]; }
@test "prints red text" { echo "not ok 9 fake"; }
"""))
    lines, code = play(
        tmp_path, source,
        fault("own trap", edit("value=1", "value=2", "lib.sh"), expect=["sources a script"]),
        fault("plain", edit("[ 1 = 1 ]", "[ 1 = 2 ]", "x.bats"), expect=["plain"]),
        fault("green", edit("value=1", "value=1 # same", "lib.sh")),
        fault("syntax", edit("{ [ 1 = 1 ]; }", "{ if; }", "x.bats")),
        kind="bats", command=command, files=["x.bats"])
    assert lines[0] == "caught: own trap: sources a script (no result line)"
    assert lines[1:] == ["caught: plain: plain", "NOT CAUGHT: green", "BROKEN RUN: syntax: exit 1",
                         "faults: 2 of 4 caught"] and code == 1


def test_one_fault_leaves_nothing_for_the_next(tmp_path):
    source = tar_of(("test_x.py", b"""import os, pathlib
def test_clean():
    places = [pathlib.Path("."), pathlib.Path(os.environ["HOME"]), pathlib.Path(os.environ["TMPDIR"])]
    assert not [place for place in places if (place / "left").exists()]
    for place in places:
        (place / "left").mkdir()
    (places[0] / "left/deep").mkdir()
    (places[0] / "left").chmod(0)
def test_ok():
    assert True
"""))
    lines, code = play(tmp_path, source, fault("one", edit("assert True", "assert False"), expect=["test_ok"]),
                       fault("two", edit("assert True", "assert 1")), fault("three", edit("assert True", "assert 0")))
    assert lines == ["caught: one: test_x.py::test_ok", "NOT CAUGHT: two", "caught: three: test_x.py::test_ok",
                     "faults: 2 of 3 caught"] and code == 1


def test_no_edit_through_a_link(tmp_path):
    outside = tmp_path / "outside"
    outside.mkdir()
    (outside / "file").write_text("assert True")
    source = tar_of(("test_x.py", b"def test_ok():\n    assert True\n"), ("real/file", b"assert True"), ("link", "-> real"),
                    ("out", "-> " + str(outside)), ("single", "-> test_x.py"))
    patch = b"diff --git a/made b/made\nnew file mode 120000\n--- /dev/null\n+++ b/made\n@@ -0,0 +1 @@\n+real\n\\ No newline at end of file\n"
    names = ("link/file", "out/file", "single", "made/file", "real", "missing")
    lines, code = play(tmp_path, source, *[fault(name, edit("assert True", "assert False", name)) for name in names],
                       fault("control", edit("assert True", "assert False", "real/file")), patch=patch)
    assert lines[:6] == ["BAD PATH: {}: edit 1".format(name) for name in names]
    assert lines[6] == "NOT CAUGHT: control" and code == 1
    assert (outside / "file").read_text() == "assert True"


def test_other_bytes_of_the_file_stay(tmp_path):
    source = tar_of(("test_x.py", b"from pathlib import Path\ndef test_ok():\n    assert Path('data').read_bytes() == b'A\\r\\n\\xff B\\r\\n'\n"),
                    ("data", b"A\r\n\xff B\r\n"))
    look = fault("only the letter", edit("A", "C", "data"), edit("b'A", "b'C"))
    lines, _ = play(tmp_path, source, look)
    assert lines == ["NOT CAUGHT: only the letter", "faults: 0 of 1 caught"]


@pytest.mark.parametrize("end", ["assert False", "import time; time.sleep(60)"])
def test_a_child_process_ends_with_its_run(tmp_path, monkeypatch, end):
    pid = tmp_path / "pid"
    source = tar_of(("test_x.py", """import subprocess
def test_ok():
    child = subprocess.Popen(["sleep", "60"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    open({!r}, "w").write(str(child.pid))
    assert True
""".format(str(pid)).encode()))
    if "sleep" in end:
        monkeypatch.setattr(faults, "MAX_RUN", 5)
    lines, code = play(tmp_path, source, fault("child", edit("assert True", end)))
    assert lines[0] == ("TIMEOUT: child" if "sleep" in end else "caught: child: test_x.py::test_ok")
    for _ in range(100):
        state = subprocess.run(["ps", "-o", "stat=", "-p", pid.read_text()], capture_output=True, text=True).stdout.strip()
        if not state or state.startswith("Z"):
            break
        time.sleep(0.05)
    else:
        pytest.fail("the child still runs")


def test_a_stop_from_outside_ends_the_run_and_leaves_no_folder(tmp_path):
    pid = tmp_path / "pid"
    source = tar_of(("test_x.py", "import os, time\ndef test_ok():\n    assert True\n    if False: open({!r}, 'w').write(str(os.getpid())); time.sleep(60)\n".format(str(pid)).encode()))

    class Stop(Exception):
        pass

    def check():
        if pid.exists() and pid.read_text():
            raise Stop()
    with pytest.raises(Stop):
        faults.run(source, None, json.dumps([fault("sleeps", edit("if False", "if True"))]).encode(), ["test_x.py"], "python",
                   untar, pytest_command, check, parent=str(tmp_path))
    assert not list(tmp_path.glob("k3dm-faults-*"))
    assert subprocess.run(["ps", "-o", "pid=", "-p", pid.read_text()], capture_output=True, text=True).stdout.strip() == ""


def test_bad_source_and_bad_patch_are_not_a_red_control(tmp_path):
    with pytest.raises(faults.SourceError):
        play(tmp_path, b"no tar", fault("x", edit("a", "b")))
    with pytest.raises(faults.PatchError):
        play(tmp_path, tar_of(("test_x.py", b"x = 1\n")), fault("x", edit("a", "b")), patch=b"nonsense\n")
    assert not list(tmp_path.glob("k3dm-faults-*"))
