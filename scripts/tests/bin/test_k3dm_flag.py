"""Offline tests for the flag editor."""
import ast
import copy
import hashlib
import json
import os
from pathlib import Path
import shlex
import shutil
import subprocess
import sys

import pytest

ROOT = Path(__file__).resolve().parents[3]
CLI = ROOT / "bin/k3dm-flag"
FLAG_FILE = "scripts/etc/feature-flags/flags.flagd.json"
sys.path.insert(0, str(ROOT / "scripts/lib"))


@pytest.fixture(scope="session", autouse=True)
def real_file_unchanged():
    before = hashlib.sha256((ROOT / FLAG_FILE).read_bytes()).digest()
    yield
    assert hashlib.sha256((ROOT / FLAG_FILE).read_bytes()).digest() == before


@pytest.fixture
def scratch(tmp_path, monkeypatch):
    root = tmp_path / "repo"
    target = root / FLAG_FILE
    target.parent.mkdir(parents=True)
    shutil.copy2(ROOT / FLAG_FILE, target)
    assert not root.is_relative_to(ROOT)
    assert target.read_bytes() == (ROOT / FLAG_FILE).read_bytes()
    monkeypatch.setenv("HOME", str(tmp_path / "home"))
    monkeypatch.setenv("XDG_CONFIG_HOME", str(tmp_path / "xdg"))
    stubs = tmp_path / "stubs"
    stubs.mkdir()
    monkeypatch.setenv("PATH", str(stubs))
    return root


def run_cli(root, *args):
    result = subprocess.run([sys.executable, str(CLI), "set", "--repo-root", str(root), *args],
                            capture_output=True, text=True, check=False)
    return result.returncode, result.stdout, result.stderr


def test_k01_fixture_targets_scratch_copy_not_repo(scratch):
    before = (scratch / FLAG_FILE).read_bytes()
    assert run_cli(scratch, "no-such-flag", "on", "--reason", "x")[0] == 3
    assert (scratch / FLAG_FILE).read_bytes() == before


def test_k02_set_on_changes_only_default_variant(scratch):
    path = scratch / FLAG_FILE
    before = path.read_text()
    mode = path.stat().st_mode
    rc, out, err = run_cli(scratch, "basket-cart-summary", "on", "--reason", "enable for sandbox")
    assert (rc, err) == (0, "")
    expected = json.loads(before)
    expected["flags"]["basket-cart-summary"]["defaultVariant"] = "on"
    assert json.loads(path.read_text()) == expected
    assert sum(a != b for a, b in zip(before.splitlines(True), path.read_text().splitlines(True))) == 1
    assert '"variants": { "on": true, "off": false },' in path.read_text()
    assert path.read_text().endswith("\n") and path.stat().st_mode == mode
    assert out.startswith("basket-cart-summary: off -> on (")


def test_k03_printed_commit_carries_exactly_the_four_trailers(scratch):
    rc, out, _ = run_cli(scratch, "basket-cart-summary", "on", "--reason", "enable for sandbox")
    assert rc == 0
    command = out[out.index("git commit "):]
    args = shlex.split(command)
    assert out.splitlines()[0] == f"basket-cart-summary: off -> on ({FLAG_FILE})"
    assert args == ["git", "commit", "-m", "flags: set basket-cart-summary to on", "-m",
                    "Flag: basket-cart-summary\nOld-Variant: off\nNew-Variant: on\nReason: enable for sandbox"]
    repo = scratch.parent / "git-repo"
    repo.mkdir()
    assert repo.is_relative_to(scratch.parent) and not repo.is_relative_to(ROOT)
    git = shutil.which("git", path=os.defpath)
    assert git
    def git_run(*arguments, input_text=None):
        return subprocess.run([git, *arguments], cwd=repo, input=input_text, text=True,
                              capture_output=True, check=True).stdout
    git_run("init")
    git_run("config", "user.name", "Scratch Test")
    git_run("config", "user.email", "scratch@example.invalid")
    git_run("commit", "--allow-empty", *args[2:])
    message = git_run("log", "-1", "--format=%B")
    assert git_run("interpret-trailers", "--parse", input_text=message) == args[-1] + "\n"


def test_k04_set_never_commits_pushes_or_touches_a_cluster(scratch):
    before = {p.relative_to(scratch): p.read_bytes() for p in scratch.rglob("*") if p.is_file()}
    assert run_cli(scratch, "basket-cart-summary", "on", "--reason", "x")[0] == 0
    after = {p.relative_to(scratch): p.read_bytes() for p in scratch.rglob("*") if p.is_file()}
    assert [p for p in after if after[p] != before.get(p)] == [Path(FLAG_FILE)]


def test_k05_source_has_no_process_network_or_ledger_calls():
    files = list((ROOT / "scripts/lib/flag_set").glob("*.py")) + [CLI]
    assert len(files) >= 3
    for path in files:
        source = path.read_text()
        assert "ledger" not in source.lower()
        tree = ast.parse(source)
        for node in ast.walk(tree):
            if isinstance(node, ast.Import):
                assert all(n.name.split(".")[0] not in {"subprocess", "socket", "urllib", "http", "ssl", "requests"} for n in node.names)
            if isinstance(node, ast.ImportFrom):
                assert (node.module or "").split(".")[0] not in {"subprocess", "socket", "urllib", "http", "ssl", "requests"}
            if isinstance(node, ast.Attribute) and isinstance(node.value, ast.Name):
                assert not (node.value.id == "os" and (node.attr in {"system", "popen"} or node.attr.startswith(("exec", "spawn"))))
                assert not (node.value.id == "shutil" and node.attr == "which")


def assert_refused_unchanged(scratch, args, code, message):
    path = scratch / FLAG_FILE
    before = path.read_bytes()
    rc, out, err = run_cli(scratch, *args)
    assert rc == code and out == "" and message in err
    assert path.read_bytes() == before


def test_k06_unknown_flag_is_refused_and_file_unchanged(scratch):
    assert_refused_unchanged(scratch, ("no-such-flag", "on", "--reason", "x"), 3, "unknown flag")


def test_k07_unknown_variant_is_refused_and_file_unchanged(scratch):
    assert_refused_unchanged(scratch, ("basket-cart-summary", "maybe", "--reason", "x"), 3, "unknown variant")


@pytest.mark.parametrize("args,code", [
    (("basket-cart-summary", "on"), 2),
    (("basket-cart-summary", "on", "--reason", ""), 3),
    (("basket-cart-summary", "on", "--reason", "   "), 3),
])
def test_k08_missing_empty_or_whitespace_reason_is_refused(scratch, args, code):
    assert_refused_unchanged(scratch, args, code, "reason")
    for bad in (("--reason", "SENTINEL_REASON"), ("--reason", "SENTINEL_REASON", "--bogus")):
        path = scratch / FLAG_FILE
        before = path.read_bytes()
        rc, out, err = run_cli(scratch, *bad)
        assert rc == 2 and not out and "SENTINEL_REASON" not in err
        assert path.read_bytes() == before
    rc, out, err = run_cli(scratch, "basket-cart-summary", "on", "--reason", "SENTINEL_REASON")
    assert rc == 0 and not err and "SENTINEL_REASON" in out


@pytest.mark.parametrize("reason", ["ok\nFlag: other", "ok\rFlag: other", "tab\there", "bell\x07",
                                     "ok\n", "\tok", "a\u2028b", "a\u0085b", "a" * 201])
def test_k09_multiline_or_control_character_reason_is_refused(scratch, reason):
    assert_refused_unchanged(scratch, ("basket-cart-summary", "on", "--reason", reason), 3, "reason")
    assert run_cli(scratch, "basket-cart-summary", "on", "--reason", "a" * 200)[0] == 0


def test_k10_setting_the_current_variant_is_refused(scratch):
    assert_refused_unchanged(scratch, ("basket-cart-summary", "off", "--reason", "x"), 3, "already set")
    assert run_cli(scratch, "basket-cart-summary", "on", "--reason", "x")[0] == 0
    assert_refused_unchanged(scratch, ("basket-cart-summary", "on", "--reason", "x"), 3, "already set")


def test_k11_reason_with_shell_metacharacters_is_printed_inert(scratch, tmp_path):
    reason = 'fix "x" $(touch BOOM); `y` it\'s'
    original = (scratch / FLAG_FILE).read_bytes()
    for index, value in enumerate((reason, "plain reason")):
        (scratch / FLAG_FILE).write_bytes(original)
        rc, out, err = run_cli(scratch, "basket-cart-summary", "on", "--reason", value)
        assert rc == 0 and not err
        command = out[out.index("git commit "):]
        args = shlex.split(command)
        assert args[-1].endswith("Reason: " + value)
        cwd = tmp_path / f"shell-{index}"
        cwd.mkdir()
        assert cwd.is_relative_to(tmp_path) and not cwd.is_relative_to(ROOT)
        stubdir = cwd / "bin"
        stubdir.mkdir()
        log = cwd / "args"
        stub = stubdir / "git"
        stub.write_text('#!/bin/sh\nprintf "%s\\0" "$@" > "$ARG_LOG"\n')
        stub.chmod(0o755)
        env = dict(os.environ, PATH=str(stubdir), ARG_LOG=str(log))
        subprocess.run(["/bin/sh", "-c", command], cwd=cwd, env=env, check=True)
        assert log.read_bytes().split(b"\0") == [arg.encode() for arg in args[1:]] + [b""]
        assert not (cwd / "BOOM").exists() and not (Path.cwd() / "BOOM").exists()


@pytest.mark.parametrize("value", ["--x", "a b", "a;b", "../x", ""])
@pytest.mark.parametrize("position", ["flag", "variant"])
def test_k12_flag_name_and_variant_charset(scratch, value, position):
    flag, variant = (value, "on") if position == "flag" else ("basket-cart-summary", value)
    assert_refused_unchanged(scratch, ("--reason", "x", "--", flag, variant), 3, position)


def test_k13_malformed_or_odd_flag_files_are_refused_unchanged(scratch):
    path = scratch / FLAG_FILE
    original = path.read_text()
    for bad in ("not json", '{"flags": []}', '{"flags": {"other": {"variants": {"on": true}}}}',
                '{"flags": {"other": {"variants": {}, "defaultVariant": "off"}}}'):
        path.write_text(bad)
        assert_refused_unchanged(scratch, ("other", "on", "--reason", "x"), 3, "")
    obj = json.loads(original)
    obj["flags"]["other"] = copy.deepcopy(obj["flags"]["basket-cart-summary"])
    before = json.dumps(obj, indent=2) + "\n"
    path.write_text(before)
    assert run_cli(scratch, "other", "on", "--reason", "x")[0] == 0
    after = path.read_text()
    expected = copy.deepcopy(obj)
    expected["flags"]["other"]["defaultVariant"] = "on"
    assert json.loads(after) == expected
    assert sum(a != b for a, b in zip(before.splitlines(True), after.splitlines(True))) == 1
    assert before[:before.index('    "other"')] == after[:after.index('    "other"')]


def test_k14_logic_lives_in_the_lib_package(scratch):
    from flag_set.core import set_default_variant
    change = set_default_variant(scratch, "basket-cart-summary", "on", "r")
    assert (change.old, change.new) == ("off", "on")
    assert len(CLI.read_text().splitlines()) < 71
    assert os.stat(CLI).st_mode & 0o100
    assert CLI.read_text().startswith("#!/usr/bin/env python3\n")


def test_k15_default_repo_root_comes_from_the_script_location_not_cwd(tmp_path):
    real_hash = hashlib.sha256((ROOT / FLAG_FILE).read_bytes()).digest()
    for index in range(2):
        root = tmp_path / f"copy-{index}"
        cwd = tmp_path / f"elsewhere-{index}"
        assert not root.is_relative_to(ROOT) and root.is_relative_to(tmp_path)
        (root / "bin").mkdir(parents=True)
        (root / "scripts/lib").mkdir(parents=True)
        (root / FLAG_FILE).parent.mkdir(parents=True)
        cwd.mkdir()
        shutil.copy2(CLI, root / "bin/k3dm-flag")
        shutil.copytree(ROOT / "scripts/lib/flag_set", root / "scripts/lib/flag_set")
        shutil.copy2(ROOT / FLAG_FILE, root / FLAG_FILE)
        assert (root / FLAG_FILE).read_bytes() == (ROOT / FLAG_FILE).read_bytes()
        result = subprocess.run([sys.executable, str(root / "bin/k3dm-flag"), "set", "basket-cart-summary",
                                 "on", "--reason", "x"], cwd=cwd, capture_output=True, text=True, check=False)
        assert result.returncode == 0 and not result.stderr
        assert json.loads((root / FLAG_FILE).read_text())["flags"]["basket-cart-summary"]["defaultVariant"] == "on"
        assert hashlib.sha256((ROOT / FLAG_FILE).read_bytes()).digest() == real_hash
