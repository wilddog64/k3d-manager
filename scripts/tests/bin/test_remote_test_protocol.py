"""Offline contract tests for the remote test wire protocol and package."""
import gzip
import hashlib
import importlib.util
import io
import json
import os
import re
import subprocess
import sys
import tarfile
from types import SimpleNamespace
from pathlib import Path

import pytest


ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT / "scripts/lib"))
PROTOCOL = ROOT / "scripts/lib/remote_test/protocol.py"
SERVE = ROOT / "scripts/lib/remote_test/serve.py"
spec = importlib.util.spec_from_file_location("remote_test_protocol", PROTOCOL)
protocol = importlib.util.module_from_spec(spec)
spec.loader.exec_module(protocol)
serve_spec = importlib.util.spec_from_file_location("remote_test_serve", SERVE)
serve = importlib.util.module_from_spec(serve_spec)
serve_spec.loader.exec_module(serve)


def test_eligible(tmp_path):
    good = "scripts/tests/bin/test_good.py"
    bats = "scripts/tests/bin/good.bats"
    assert protocol.eligible([good]) == []
    assert protocol.eligible([good], local_only=True) == [good]
    assert protocol.eligible([good], local_only_path=ROOT / "scripts/etc/remote-test/local-only.list") == []
    for bad in ("scripts/tests/a/test_x.sh", "scripts/tests/../test_x.py", "/scripts/tests/a/test_x.py",
                "scripts/tests/a/test_x.py\n", "scripts/tests/test_x.py::case"):
        with pytest.raises(ValueError):
            protocol.eligible([bad])
    for bad_files in ([], [good] * 51):
        with pytest.raises(ValueError):
            protocol.eligible(bad_files)
    local = tmp_path / "local-only.list"
    local.write_text("# comment\n" + good + "\n")
    assert protocol.eligible([good], local_only_path=local) == [good]
    remote = tmp_path / "bats-remote.list"
    remote.write_text(bats + "\n")
    assert protocol.kind([good]) == "python" and protocol.kind([bats]) == "bats"
    assert protocol.eligible([bats], bats_remote_path=remote) == []
    other = "scripts/tests/bin/other.bats"
    assert protocol.eligible([other], bats_remote_path=remote) == [other]
    assert protocol.eligible([bats]) == [bats]
    assert protocol.eligible([bats], bats_remote_path=tmp_path / "missing") == [bats]
    for bad_files in ([good, bats], ["scripts/tests/../x.bats"], ["/scripts/tests/a.bats"],
                      ["scripts/tests/x.bats\n"], ["scripts/tests/x.sh"], [good] * 51):
        with pytest.raises(ValueError):
            protocol.eligible(bad_files)


def test_package(tmp_path, monkeypatch):
    repo = tmp_path / "repo"
    repo.mkdir()
    subprocess.run(["git", "init", "-q", str(repo)], check=True)
    subprocess.run(["git", "-C", str(repo), "-c", "user.name=Test", "-c", "user.email=test@example.invalid",
                    "commit", "--allow-empty", "-qm", "fixture"], check=True)
    (repo / "scripts/tests/bin").mkdir(parents=True)
    source = repo / "scripts/tests/bin/test_fixture.py"
    source.write_text("def test_ok():\n    assert True\n")
    subprocess.run(["git", "-C", str(repo), "add", "--", "scripts/tests/bin/test_fixture.py"], check=True)
    subprocess.run(["git", "-C", str(repo), "-c", "user.name=Test", "-c", "user.email=test@example.invalid",
                    "commit", "-qm", "test"], check=True)
    patch = tmp_path / "change.diff"
    patch.write_text("--- a/scripts/tests/bin/test_fixture.py\n+++ b/scripts/tests/bin/test_fixture.py\n@@ -1,2 +1,2 @@\n def test_ok():\n-    assert True\n+    assert 1 == 1\n")
    files = ["scripts/tests/bin/test_fixture.py"]
    data, digest, commit, patch_hash = protocol.build(repo, "HEAD", patch, files)
    assert digest == hashlib.sha256(data).hexdigest()
    assert len(data) <= protocol.MAX_INPUT
    with tarfile.open(fileobj=io.BytesIO(gzip.decompress(data)), mode="r:") as package:
        assert package.getnames() == ["job.json", "src.tar", "patch.diff"]
        job = json.load(package.extractfile("job.json"))
        assert job == {"version": 1, "id": job["id"], "commit": commit,
                       "patch_sha256": patch_hash, "files": files}
        assert len(job["id"]) == 36
        with tarfile.open(fileobj=package.extractfile("src.tar"), mode="r:") as src:
            assert "scripts/tests/bin/test_fixture.py" in src.getnames()
        assert package.extractfile("patch.diff").read() == patch.read_bytes()
    bats = "scripts/tests/bin/test_fixture.bats"
    python_data, _, commit, _ = protocol.build(repo, "HEAD", None, ["scripts/tests/bin/test_fixture.py"])
    with tarfile.open(fileobj=io.BytesIO(gzip.decompress(python_data)), mode="r:") as package:
        python_job = json.load(package.extractfile("job.json"))
        assert list(python_job) == ["version", "id", "commit", "patch_sha256", "files"]
        assert python_job["version"] == 1 and python_job["commit"] == commit
    bats_data, _, _, _ = protocol.build(repo, "HEAD", None, [bats])
    with tarfile.open(fileobj=io.BytesIO(gzip.decompress(bats_data)), mode="r:") as package:
        job = json.load(package.extractfile("job.json"))
        assert {**job, "id": None} == {**python_job, "id": None, "version": 2, "files": [bats]}
    fault_path = tmp_path / "faults.json"
    fault_path.write_text(json.dumps([{"name": "break it", "edits": [
        {"file": "scripts/tests/bin/test_fixture.py", "old": "assert True", "new": "assert False"}], "expect": []}]))
    fault_data, _, _, _ = protocol.build(repo, "HEAD", None, ["scripts/tests/bin/test_fixture.py"], fault_path)
    with tarfile.open(fileobj=io.BytesIO(gzip.decompress(fault_data)), mode="r:") as package:
        fault_job = json.load(package.extractfile("job.json"))
        fault_bytes = package.extractfile("faults.json").read()
        assert package.getnames() == ["job.json", "src.tar", "faults.json"]
        assert fault_job["version"] == 3
        assert fault_job["faults_sha256"] == hashlib.sha256(fault_bytes).hexdigest()
    entry_spec = importlib.util.spec_from_file_location("remote_test_entry_for_protocol",
                                                         ROOT / "scripts/etc/remote-test/entry.py")
    entry = importlib.util.module_from_spec(entry_spec)
    entry_spec.loader.exec_module(entry)
    calls = []

    def fake_run(command, **kwargs):
        calls.append((command, kwargs))
        return SimpleNamespace(returncode=0)

    monkeypatch.setattr(entry.subprocess, "run", fake_run)
    assert entry.main(tmp_path / "work", tmp_path / "home", io.BytesIO(data)) == 0
    assert calls[0][0] == ["git", "apply", "-"]
    assert calls[1][0][-2:] == ["--", files[0]]
    assert calls[1][1]["cwd"] == tmp_path / "work/src"
    monkeypatch.undo()
    monkeypatch.setattr(protocol, "MAX_INPUT", 10)
    with pytest.raises(ValueError, match="64 MiB"):
        protocol.build(repo, "HEAD", None, files)
    with pytest.raises(ValueError):
        protocol.build(repo, "missing-ref", None, files)
    with pytest.raises(ValueError):
        protocol.build(repo, "HEAD", tmp_path / "missing-patch", files)


def status_line(status="passed", rc=0, reason="ok", nonce="a" * 32, digest="b" * 64,
                count=7, image="sha256:" + "c" * 64):
    return (f"K3DM-REMOTE-TEST status={status} rc={rc} reason={reason} nonce={nonce} "
            f"input_sha256={digest} input_bytes={count} image={image} host=m2 secs=1\n")


def test_parse():
    accepted = "K3DM-REMOTE-TEST accepted nonce=" + "a" * 32 + "\n"
    for final in (status_line(), status_line("failed", 1, "exit_nonzero"),
                  status_line("timeout", 124, "timeout"), status_line("truncated", 137, "output_truncated"),
                  status_line("error", 70, "docker_failed")):
        nonce, parsed, malformed, other = protocol.parse(["ordinary output\n", accepted, final])
        assert nonce == "a" * 32 and parsed is not None and not malformed
        assert other == ["ordinary output\n"]
    nonce, refused, malformed, _ = protocol.parse([status_line("refused", 75, "busy", "-", "-", 0, "-")])
    assert nonce is None and refused["status"] == "refused" and not malformed
    for invalid in (status_line().replace(" reason=ok", ""), status_line().replace("input_sha256=" + "b" * 64, "input_sha256=nope"),
                    "K3DM-REMOTE-TEST mystery\n", status_line(rc=1), status_line(reason="exit_nonzero"), status_line(image="-"),
                    status_line("failed", 0, "exit_nonzero"), status_line("error", 70, "battery"), status_line("refused", 75, "busy", "-", "-", 0, "-")):
        assert protocol.parse([accepted, invalid])[2]
    second = accepted.replace("a" * 32, "d" * 32)
    assert protocol.parse([accepted, second])[::2] == ("a" * 32, True)
    assert protocol.parse([status_line(), accepted])[2]
    assert protocol.parse([accepted, status_line(), status_line("failed", 1, "exit_nonzero")])[2]
    nonce, final, malformed, other = protocol.parse([accepted, status_line()[:-1], "interleaved\n"])
    assert nonce == "a" * 32 and final is None and not malformed
    assert other == [status_line()[:-1], "interleaved\n"]


N, D, IMAGE = "a" * 32, "b" * 64, "sha256:" + "c" * 64


# As `finish`, `_serve` and the last `except` of `serve` call `_final`.
@pytest.mark.parametrize("accepted,final,answer", [
    (True, ("passed", 0, "ok", N, D, 7, IMAGE), ("passed", "ok", False)),
    (True, ("failed", 1, "exit_nonzero", N, D, 7, IMAGE), ("failed", "exit_nonzero", False)),
    (True, ("failed", 64, "entry_rejected", N, D, 7, IMAGE), ("failed", "entry_rejected", False)),
    (True, ("timeout", 124, "timeout", N, D, 7, IMAGE), ("timeout", "timeout", False)),
    (True, ("truncated", 137, "output_truncated", N, D, 7, IMAGE), ("truncated", "output_truncated", False)),
    (True, ("error", 70, "input_too_large", N, "e" * 64, 3, IMAGE), ("error", "input_too_large", False)),
    (True, ("error", 70, "docker_failed", N, "e" * 64, 3, IMAGE), ("error", "m2_docker_failed", True)),
    (True, ("error", 70, "docker_failed", N, "-", 0, IMAGE), ("error", "m2_docker_failed", True)),
    (True, ("error", 70, "stopped", N, "e" * 64, 3, IMAGE), ("error", "lost", True)),
    (False, ("error", 70, "stopped", "-", "-", 0, IMAGE), ("error", "m2_error", True)),
    (False, ("error", 70, "docker_failed", "-", "-", 0, "-"), ("error", "m2_error", True)),
] + [(False, ("refused", 75, reason, "-", "-", 0, IMAGE if reason in ("busy", "docker_down", "image_mismatch") else "-"),
      ("error", "refused_" + reason, True)) for reason in sorted(protocol.REASONS["refused"])])
def test_parser_and_server_agree(accepted, final, answer):
    read_fd, write_fd = os.pipe()
    config = serve.Config(stderr_fd=write_fd)
    if accepted:
        serve._status(config, "accepted nonce=" + N)
    serve._final(config, *final)
    os.close(write_fd)
    with os.fdopen(read_fd, "r") as stream:
        nonce, parsed, malformed, other = protocol.parse(stream.readlines())
    assert not malformed and not other
    codes = {"passed": 0, "timeout": 124, "error": 70, "refused": 75}
    sent = {"sha256": D, "bytes": 7}
    assert protocol.decide(nonce, parsed, malformed, sent, codes.get(final[0], 1), False) == answer


def test_the_client_knows_each_refusal_of_the_server():
    text = SERVE.read_text()
    refusals = text[text.index("def _refusals("):text.index("def _lock(")]
    assert set(re.findall(r'return "([a-z0-9_]+)"', refusals)) | {"busy"} == protocol.REASONS["refused"]


def test_bats_remote_list_matches_the_captured_set():
    listed = (ROOT / "scripts/etc/remote-test/bats-remote.list").read_text().splitlines()
    assert listed == sorted(set(listed))
    assert all(protocol.BATS_RE.fullmatch(path) for path in listed)
    assert (ROOT / "scripts/etc/remote-test/bats-remote.list").read_bytes() == \
        (ROOT / "docs/assets/2026-12-27-bats-remote.list").read_bytes()


def test_remote_image_has_only_the_named_tools_and_checked_pins():
    dockerfile = (ROOT / "scripts/etc/remote-test/Dockerfile").read_text()
    assert "USER 10001:10001" in dockerfile and "ENTRYPOINT" in dockerfile
    assert "ubuntu:24.04@sha256:" in dockerfile
    assert dockerfile.count("sha256sum -c -") == 2
    for forbidden in ("kubectl", "helm", "docker", "openssh", "nodejs"):
        assert forbidden not in dockerfile
    for required in ("shellcheck", "ripgrep", "gettext-base", "openssl", "curl", "zsh", "procps", "file",
                     "v1.14.0.tar.gz", "v4.55.1/yq_linux_arm64"):
        assert required in dockerfile


def test_decide():
    sent = {"sha256": "b" * 64, "bytes": 7}
    n = "a" * 32
    passed = {"status": "passed", "rc": 0, "reason": "ok", "nonce": n,
              "input_sha256": sent["sha256"], "input_bytes": sent["bytes"], "image": "sha256:" + "c" * 64}
    def answer(change=None, nonce=n, malformed=False, ssh_rc=0, timed_out=False, final=True):
        fields = {**passed, **(change or {})} if final else None
        return protocol.decide(nonce, fields, malformed, sent, ssh_rc, timed_out)

    assert answer() == ("passed", "ok", False)
    # Before `accepted`: never the verdict of the M2, always a local run.
    assert answer(nonce=None) == ("error", "m2_error", True)
    assert answer(nonce=None, final=False, ssh_rc=255) == ("error", "unreachable", True)
    assert answer(nonce=None, final=False, ssh_rc=1, timed_out=True) == ("error", "unreachable", True)
    assert answer(nonce=None, final=False, ssh_rc=1) == ("error", "m2_error", True)
    assert answer(nonce=None, final=False, malformed=True, ssh_rc=255) == ("error", "m2_error", True)
    # After it.
    assert answer(final=False, ssh_rc=255) == ("error", "lost", True)
    assert answer(final=False, timed_out=True) == ("error", "lost", True)
    assert answer(malformed=True) == ("error", "bad_result", False)
    for status, reason in (("timeout", "timeout"), ("truncated", "output_truncated")):
        partial = {"status": status, "rc": 1, "reason": reason, "input_sha256": "e" * 64, "input_bytes": 3}
        assert answer(partial, ssh_rc=1) == (status, reason, False)
    failed = {"status": "failed", "rc": 1, "reason": "exit_nonzero"}
    assert answer({**failed, "input_bytes": 3}, ssh_rc=1) == ("error", "input_mismatch", False)
    for change in (failed, {"status": "timeout", "reason": "timeout"}, {"status": "error", "reason": "stopped"}):
        assert answer({**change, "nonce": "d" * 32}, ssh_rc=1) == ("error", "nonce_mismatch", False)
    for key, value, reason in (("rc", 1, "bad_result"), ("reason", "bad", "bad_result"),
                               ("nonce", "d" * 32, "nonce_mismatch"), ("input_sha256", "d" * 64, "input_mismatch"),
                               ("input_bytes", 8, "input_mismatch"), ("image", "-", "bad_result")):
        assert protocol.decide(n, {**passed, key: value}, False, sent, 0, False) == ("error", reason, False)
    assert answer(ssh_rc=1) == ("error", "bad_result", False)


def test_settings(tmp_path):
    marker = tmp_path / "executed"
    config = tmp_path / "remote-test.env"
    config.write_text("REMOTE_TEST_HOST=m2jump\nUNKNOWN=$(touch " + str(marker) + ")\n")
    values = protocol.settings(config)
    assert values["REMOTE_TEST_KEY"] == "~/.ssh/k3dm_remote_test"
    assert set(values) == {"REMOTE_TEST_KEY", "REMOTE_TEST_HOST", "REMOTE_TEST_ACCEPT_SECS", "REMOTE_TEST_TIMEOUT"}
    assert values["REMOTE_TEST_HOST"] == "m2jump" and not marker.exists()
    for key, value in (("REMOTE_TEST_HOST", "bad host"), ("REMOTE_TEST_HOST", "-m2jump"), ("REMOTE_TEST_ACCEPT_SECS", "61"),
                       ("REMOTE_TEST_TIMEOUT", "0"), ("REMOTE_TEST_ACCEPT_SECS", "0"),
                       ("REMOTE_TEST_ACCEPT_SECS", "$(touch " + str(marker) + ")"),
                       ("REMOTE_TEST_TIMEOUT", "901")):
        config.write_text(key + "=" + value + "\n")
        with pytest.raises(ValueError):
            protocol.settings(config)
    assert not marker.exists()
