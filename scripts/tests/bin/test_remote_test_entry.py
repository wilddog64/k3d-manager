"""The program in the test container: real bundles, a temporary folder, a real pytest run."""
import gzip
import hashlib
import importlib.util
import io
import json
import site
import subprocess
import tarfile
from pathlib import Path

import pytest

ENTRY = Path(__file__).resolve().parents[3] / "scripts/etc/remote-test/entry.py"
TEST = "scripts/tests/demo/test_demo.py"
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
    {"version": 2}, {"version": True}, {"version": "1"}, {"id": "x"}, {"id": None}, {"patch_sha256": "a" * 63},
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
