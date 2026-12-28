"""The program in the test container: real bundles, a temporary folder, a real pytest run."""
import gzip
import hashlib
import importlib.util
import io
import json
import site
import subprocess
import sys
import tarfile
from pathlib import Path

import pytest

ENTRY = Path(__file__).resolve().parents[3] / "scripts/etc/remote-test/entry.py"
TEST = "scripts/tests/demo/test_demo.py"
BATS = "scripts/tests/demo/demo.bats"
GOOD = b"import os\n\ndef test_home():\n    assert os.path.basename(os.environ['HOME']) == 'home'\n"
JOB = {"version": 1, "id": "7f0c1c5e-3f0b-4a8e-9d0e-1c2b3a4d5e6f", "commit": "a" * 40, "patch_sha256": None, "files": [TEST]}

spec = importlib.util.spec_from_file_location("remote_test_entry", ENTRY)
entry = importlib.util.module_from_spec(spec)
spec.loader.exec_module(entry)


def tar(members):
    """An uncompressed tar of (name, bytes) or of ready `TarInfo` members."""
    out = io.BytesIO()
    with tarfile.open(fileobj=out, mode="w") as archive:
        for member in members:
            if isinstance(member, tarfile.TarInfo):
                archive.addfile(member)
                continue
            info = tarfile.TarInfo(member[0])
            info.size = len(member[1])
            archive.addfile(info, io.BytesIO(member[1]))
    return out.getvalue()


def link(name, target, kind=tarfile.SYMTYPE):
    info = tarfile.TarInfo(name)
    info.type = kind
    info.linkname = target
    return info


def bundle(job=None, source=None, patch=None, extra=(), leave_out=()):
    members = [("job.json", json.dumps({**JOB, **(job or {})}).encode()),
               ("src.tar", tar(source or [(TEST, GOOD)]))]
    if patch is not None:
        members.append(("patch.diff", patch))
    members = [member for member in members if member[0] not in leave_out]
    return gzip.compress(tar(members + list(extra)))


class Box:
    def __init__(self, folder, capfd):
        self.folder = folder
        self.capfd = capfd

    def run(self, data):
        stream = io.BytesIO(data)
        code = entry.main(self.folder / "work", self.folder / "home", stream)
        assert stream.read() == b"", "stdin was not read to its end"
        out, err = self.capfd.readouterr()
        return code, out + err

    def rejected(self, data, reason):
        code, out = self.run(data)
        assert (code, out.splitlines()) == (64, ["entry: " + reason])
        assert not (self.folder / "x").exists()


@pytest.fixture
def box(tmp_path, capfd, monkeypatch):
    monkeypatch.setenv("PYTHONUSERBASE", site.getuserbase())
    return Box(tmp_path, capfd)


def changed(old, new, path=TEST):
    """A patch that git makes from two contents of one file."""
    lines = old.decode().splitlines(True), new.decode().splitlines(True)
    body = "".join("-" + line for line in lines[0]) + "".join("+" + line for line in lines[1])
    return f"--- a/{path}\n+++ b/{path}\n@@ -1,{len(lines[0])} +1,{len(lines[1])} @@\n{body}".encode()


def sha(data):
    return hashlib.sha256(data).hexdigest()


def test_good_job(box):
    code, out = box.run(bundle())
    assert code == 0 and "1 passed" in out
    assert (box.folder / "home").is_dir()


def test_failing_test(box):
    code, out = box.run(bundle(source=[(TEST, b"def test_no():\n    assert False\n")]))
    assert code == 1 and "1 failed" in out


def test_patch_is_applied(box):
    bad = b"def test_it():\n    assert False\n"
    patch = changed(bad, b"def test_it():\n    assert True\n")
    code, out = box.run(bundle({"patch_sha256": sha(patch)}, [(TEST, bad)], patch))
    assert code == 0 and "1 passed" in out


def test_version_three_runs_a_control_and_planted_faults(box):
    source = b"def test_one():\n    assert True\n"
    fault_data = json.dumps([{"name": "make it red", "edits": [
        {"file": TEST, "old": "assert True", "new": "assert False"}], "expect": ["test_one"]}]).encode()
    job = {"version": 3, "files": [TEST], "faults_sha256": sha(fault_data)}
    code, out = box.run(bundle(job, [(TEST, source)], extra=[("faults.json", fault_data)]))
    assert code == 0
    assert out.splitlines() == ["caught: make it red: {}::test_one".format(TEST), "faults: 1 of 1 caught"]


def test_the_image_finds_faults_beside_the_entry_point(tmp_path):
    # As in the Dockerfile: both files in one folder, started with -I, no repository around them.
    for path in (ENTRY, ENTRY.parents[2] / "lib/remote_test/faults.py"):
        (tmp_path / path.name).write_bytes(path.read_bytes())
    result = subprocess.run([sys.executable, "-I", str(tmp_path / "entry.py")], input=b"", capture_output=True)
    assert (result.returncode, result.stdout) == (64, b"entry: members\n"), result.stderr


def test_version_three_with_a_bad_patch_or_source(box):
    planted = json.dumps([{"name": "x", "edits": [{"file": TEST, "old": "a", "new": "b"}], "expect": []}]).encode()
    job = {"version": 3, "files": [TEST], "faults_sha256": sha(planted)}
    box.rejected(bundle({**job, "patch_sha256": sha(b"nonsense\n")}, extra=[("patch.diff", b"nonsense\n"), ("faults.json", planted)]), "patch")
    bad = tarfile.TarInfo("../out")
    box.rejected(bundle(job, [bad], extra=[("faults.json", planted)]), "source")


def test_version_three_fault_hash_and_member_mismatches_are_fault_errors(box):
    fault_data = json.dumps([{"name": "good", "edits": [
        {"file": TEST, "old": "old", "new": "new"}], "expect": []}]).encode()
    hashed = {"version": 3, "files": [TEST], "faults_sha256": sha(fault_data)}
    box.rejected(bundle(hashed, extra=[("faults.json", fault_data + b" ")]), "faults")
    box.rejected(bundle(hashed), "faults")
    box.rejected(bundle({"version": 1}, extra=[("faults.json", fault_data)]), "faults")


def test_link_in_the_source_is_kept(box):
    source = [(TEST, b"from pathlib import Path\n\ndef test_link():\n    assert Path('b').read_text() == 'a'\n"),
              ("a", b"a"), link("b", "a")]
    assert box.run(bundle(source=source))[0] == 0


@pytest.mark.parametrize("data", [
    b"", b"not gzip", gzip.compress(b"not a tar"), bundle()[:-20], bundle()[:40] + b"\xff" * 60 + bundle()[100:],
    bundle(extra=[("more", b"")]), bundle(extra=[("job.json", b"{}")]), bundle(extra=[("../x", b"")]),
    bundle(extra=[("/x", b"")]), bundle(leave_out=["job.json"]), bundle(leave_out=["src.tar"]),
    bundle(leave_out=["src.tar"], extra=[link("src.tar", "job.json")]),
    bundle(leave_out=["src.tar"], extra=[link("src.tar", "job.json", tarfile.LNKTYPE)]),
])
def test_bad_members(box, data):
    box.rejected(data, "members")


@pytest.mark.parametrize("job", [
    {"files": []}, {"files": [TEST] * 51}, {"files": TEST}, {"files": [7]}, {"files": ["-p"]},
    {"files": ["scripts/lib/test_x.py"]}, {"files": ["scripts/tests/../../test_x.py"]},
    {"files": [TEST + "\n"]}, {"files": ["scripts/tests/demo/test_demo.py::test_home"]},
    {"commit": "a" * 39}, {"commit": "A" * 40}, {"commit": None},
    {"version": 4}, {"version": True}, {"version": "1"}, {"version": 2, "files": [TEST]},
    {"version": 1, "files": [BATS]}, {"id": "x"}, {"id": None}, {"patch_sha256": "a" * 63},
])
def test_bad_job(box, job):
    box.rejected(bundle(job), "job")


@pytest.mark.parametrize("raw", [b"[]", b"{", b"\xff"])
def test_job_that_is_not_an_object(box, raw):
    box.rejected(bundle(leave_out=["job.json"], extra=[("job.json", raw)]), "job")


@pytest.mark.parametrize("member", [("../x", b"x"), link("x2", "/etc/hosts"), link("x2", "../../x")])
def test_source_that_leaves_its_folder(box, member):
    box.rejected(bundle(source=[(TEST, GOOD), member]), "source")


PATCH = changed(GOOD, GOOD + b"# more\n")


@pytest.mark.parametrize("claimed, patch", [
    (sha(b"other"), PATCH),
    (sha(PATCH), None),
    (None, PATCH),
    (sha(changed(b"not there\n", b"new\n")), changed(b"not there\n", b"new\n")),
    (sha(b"no patch"), b"no patch"),
    (sha(changed(b"", b"x\n", "../x")), changed(b"", b"x\n", "../x")),
])
def test_bad_patch(box, claimed, patch):
    box.rejected(bundle({"patch_sha256": claimed}, patch=patch), "patch")


def test_pytest_gets_only_the_files(box, monkeypatch):
    seen = []
    real = subprocess.run

    def run(command, **options):
        seen.append(command)
        return real(command, **options)

    monkeypatch.setattr(entry.subprocess, "run", run)
    other = "scripts/tests/demo/test_other.py"
    assert box.run(bundle(source=[(TEST, GOOD), (other, b"def test_no():\n    assert False\n")]))[0] == 0
    assert [command[1:] for command in seen] == [["-m", "pytest", "-p", "no:cacheprovider", "-q", "--", TEST]]


@pytest.mark.parametrize("rc", [0, 1])
def test_bats_job_runs_exact_arguments_and_keeps_exit_code(box, monkeypatch, rc):
    calls = []
    monkeypatch.setattr(entry.subprocess, "run", lambda command, **options: calls.append((command, options)) or
                        type("Result", (), {"returncode": rc})())
    assert box.run(bundle({"version": 2, "files": [BATS]}))[0] == rc
    assert calls[0][0] == ["bats", "--formatter", "tap", BATS]
    assert calls[0][1]["stdin"] is entry.subprocess.DEVNULL
    assert calls[0][1]["cwd"] == box.folder / "work/src"


@pytest.mark.parametrize("work,expected", [
    ("lambda: 0", 0), ("lambda: 1", 1), ("lambda: 64", 64), ("lambda: os.kill(os.getpid(), 9)", 137),
])
def test_first_process_collects_all_and_keeps_the_exit_code(work, expected):
    # Another child ends first, with a code of its own; it must be collected and must not be the answer.
    code = """
import importlib.util, os, sys, time
spec = importlib.util.spec_from_file_location("entry", sys.argv[1])
entry = importlib.util.module_from_spec(spec)
spec.loader.exec_module(entry)
other = os.fork()
if other == 0:
    os._exit(7)
work = {}
result = entry.as_first_process(lambda: (time.sleep(0.5), work())[1])
if os.getpid() == int(os.environ["FIRST"]):
    try:
        os.waitpid(other, os.WNOHANG)
        raise SystemExit("the other child was not collected")
    except ChildProcessError:
        pass
raise SystemExit(result)
""".format(work)
    start = "import os, sys; os.environ['FIRST'] = str(os.getpid()); os.execv(sys.executable, [sys.executable] + sys.argv[1:])"
    result = subprocess.run([sys.executable, "-c", start, "-c", code, str(ENTRY)], capture_output=True, text=True)
    assert result.returncode == expected, result.stderr


def test_process_one_is_the_collector():
    assert "as_first_process(main) if os.getpid() == 1 else main()" in ENTRY.read_text()
