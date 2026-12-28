from __future__ import annotations

import json
import os
import subprocess
import time
from pathlib import Path
import sys

import pytest

ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT / "scripts/lib"))

from fable_review.errors import Refused  # noqa: E402
from fable_review.orders import check_leave_out, new_order, read_order, write_order  # noqa: E402
from fable_review.repos import load_repos  # noqa: E402
from fable_review.tree_copy import make_copy  # noqa: E402


@pytest.fixture(autouse=True)
def _scratch_home(tmp_path: Path, monkeypatch: pytest.MonkeyPatch) -> None:
    home = tmp_path / "home"
    home.mkdir()
    assert home.parent == tmp_path and home.resolve() != Path.home().resolve()
    monkeypatch.setenv("HOME", str(home))


def _git(repo: Path, *args: str) -> str:
    return subprocess.check_output(["git", "-C", str(repo), *args], text=True).strip()


def _repo(tmp_path: Path) -> tuple[Path, str, str]:
    assert tmp_path.resolve() != ROOT.resolve(), "fixture must use a scratch directory"
    repo = tmp_path / "repo"
    repo.mkdir()
    assert repo.resolve() != ROOT.resolve(), "fixture must use a fake repository root"
    _git(repo, "init", "-q")
    _git(repo, "config", "user.name", "Test")
    _git(repo, "config", "user.email", "test@example.invalid")
    (repo / "public").write_text("public\n")
    (repo / "secret").mkdir()
    (repo / "secret" / "data").write_text("secret marker\n")
    (repo / "secret2").write_text("safe prefix\n")
    _git(repo, "add", ".")
    _git(repo, "commit", "-qm", "fixture")
    commit = _git(repo, "rev-parse", "HEAD")
    (repo / "public").write_text("working tree changed\n")
    (repo / "new").write_text("uncommitted\n")
    _git(repo, "add", "new")
    return repo, commit, "0" * 40


def test_copy_commit_scope_leave_out_and_diff(tmp_path: Path) -> None:
    repo, commit, _ = _repo(tmp_path)
    dest = tmp_path / "copy"
    old_umask = os.umask(0o022)
    try:
        result = make_copy(repo, commit, None, ["secret"], dest)
    finally:
        os.umask(old_umask)
    assert (dest / "tree/public").read_text() == "public\n"
    assert not (dest / "tree/secret/data").exists()
    assert (dest / "tree/secret2").exists()
    assert "secret/data" not in result.files
    assert result.files == ("public", "secret2")
    assert (dest / "tree").stat().st_mode & 0o777 == 0o700


def test_nested_tree_directories_are_private_with_umask_022(tmp_path: Path) -> None:
    repo, _, _ = _repo(tmp_path)
    (repo / "one" / "two").mkdir(parents=True)
    (repo / "one" / "two" / "file").write_text("nested\n")
    _git(repo, "add", "one")
    _git(repo, "commit", "-qm", "nested")
    commit = _git(repo, "rev-parse", "HEAD")
    old_umask = os.umask(0o022)
    try:
        dest = tmp_path / "nested-copy"
        make_copy(repo, commit, None, [], dest)
    finally:
        os.umask(old_umask)
    for folder in (dest, dest / "tree", dest / "tree/one", dest / "tree/one/two"):
        assert folder.stat().st_mode & 0o777 == 0o700


def test_leave_out_matching_base_and_miss(tmp_path: Path) -> None:
    repo, commit, _ = _repo(tmp_path)
    _git(repo, "checkout", "-q", "-b", "base")
    (repo / "secret" / "base-only").write_text("hidden in base\n")
    (repo / "public").write_text("base public\n")
    _git(repo, "add", "secret/base-only", "public")
    _git(repo, "commit", "-qm", "base content")
    base = _git(repo, "rev-parse", "HEAD")
    (repo / "old").write_text("base-only\n")
    _git(repo, "add", "old")
    _git(repo, "commit", "-qm", "base")
    base = _git(repo, "rev-parse", "HEAD")
    (repo / "old").unlink()
    _git(repo, "add", "-u")
    _git(repo, "commit", "-qm", "remove")
    commit = _git(repo, "rev-parse", "HEAD")
    dest = tmp_path / "copy"
    make_copy(repo, commit, base, ["old"], dest)
    assert "old" not in (dest / "review.diff").read_text()
    with pytest.raises(Refused):
        make_copy(repo, commit, base, ["not-here"], tmp_path / "bad")


def test_left_out_folder_is_absent_from_diff_and_prefix_control_stays(tmp_path: Path) -> None:
    repo, _, _ = _repo(tmp_path)
    (repo / "secret" / "base-only").write_text("hidden base text\n")
    _git(repo, "add", "secret/base-only")
    _git(repo, "commit", "-qm", "base")
    base = _git(repo, "rev-parse", "HEAD")
    (repo / "secret" / "data").unlink()
    (repo / "secret" / "base-only").unlink()
    (repo / "public").write_text("visible changed\n")
    _git(repo, "add", "-A")
    _git(repo, "commit", "-qm", "commit")
    commit = _git(repo, "rev-parse", "HEAD")
    dest = tmp_path / "copy"
    result = make_copy(repo, commit, base, ["secret"], dest)
    diff = (dest / "review.diff").read_text()
    assert "secret" not in diff
    assert "visible changed" in diff
    assert "secret2" in result.files


def test_reject_leave_out_and_collision(tmp_path: Path) -> None:
    with pytest.raises(Refused):
        check_leave_out("../secret")
    repo, commit, _ = _repo(tmp_path)
    clean_copy = tmp_path / "clean-copy"
    make_copy(repo, commit, None, [], clean_copy)
    assert (clean_copy / "tree/public").read_text() == "public\n"
    one = subprocess.check_output(["git", "-C", str(repo), "hash-object", "-w", "--stdin"], input=b"a\n").decode().strip()
    two = subprocess.check_output(["git", "-C", str(repo), "hash-object", "-w", "--stdin"], input=b"b\n").decode().strip()
    _git(repo, "update-index", "--add", "--cacheinfo", "100644," + one + ",\u00c9")
    _git(repo, "update-index", "--add", "--cacheinfo", "100644," + two + ",e\u0301")
    _git(repo, "update-index", "--add", "--cacheinfo", "100644," + one + ",Readme")
    _git(repo, "update-index", "--add", "--cacheinfo", "100644," + two + ",README")
    _git(repo, "commit", "-qm", "collision")
    with pytest.raises(Refused, match="collide"):
        make_copy(repo, _git(repo, "rev-parse", "HEAD"), None, [], tmp_path / "collision-copy")
    assert not (tmp_path / "collision-copy").exists()


def test_orders_and_repo_list_validation(tmp_path: Path) -> None:
    repo, commit, _ = _repo(tmp_path)
    listing = tmp_path / "repos.list"
    listing.write_text("sample " + str(repo) + "\n")
    listing.chmod(0o600)
    repos = load_repos(listing)
    order = new_order("sample", commit, brief="review", leave_out=["secret"])
    orders = tmp_path / "orders"
    saved = write_order(order, tmp_path / "waiting", orders)
    assert saved.stat().st_mode & 0o777 == 0o600
    assert read_order(saved, repos) == order
    value = json.loads(saved.read_text())
    value["surprise"] = True
    saved.write_text(json.dumps(value))
    with pytest.raises(Refused):
        read_order(saved, repos)
    link = tmp_path / "linked.list"
    link.symlink_to(listing)
    with pytest.raises(Refused):
        load_repos(link)
    listing.write_text("sample " + str(repo) + "\nsample " + str(repo) + "\n")
    listing.chmod(0o600)
    with pytest.raises(Refused):
        load_repos(listing)


def test_symlink_targets_are_not_written(tmp_path: Path) -> None:
    repo, _, _ = _repo(tmp_path)
    (repo / "target").write_text("hidden marker")
    (repo / "jump").symlink_to("target")
    (repo / "escape").symlink_to("../target")
    _git(repo, "add", ".")
    _git(repo, "commit", "-qm", "links")
    dest = tmp_path / "copy"
    make_copy(repo, _git(repo, "rev-parse", "HEAD"), None, ["target"], dest)
    assert (dest / "tree/jump").read_text() == "link, target not shown"
    assert (dest / "tree/escape").read_text() == "link, target not shown"
    normal = tmp_path / "normal-copy"
    make_copy(repo, _git(repo, "rev-parse", "HEAD"), None, [], normal)
    assert (normal / "tree/jump").read_text() == "link to target"


@pytest.mark.parametrize("mutate", [
    lambda d: d.update(unknown=True),
    lambda d: d.pop("brief"),
    lambda d: d.update(commit="abc"),
    lambda d: d.update(brief=""),
    lambda d: d.update(max_usd=0),
    lambda d: d.update(max_usd=3.01),
    lambda d: d.update(max_usd=True),
    lambda d: d.update(max_usd=float("nan")),
    lambda d: d.update(repo="not-listed"),
    lambda d: d.update(number="20261227T120000Z-00000000"),
    lambda d: d.update(brief="x" * (64 * 1024 + 1)),
    lambda d: d.update(leave_out=["file" + str(i) for i in range(201)]),
])
def test_invalid_order_fields_are_refused(tmp_path: Path, mutate) -> None:
    repo, commit, _ = _repo(tmp_path)
    listing = tmp_path / "repos.list"
    listing.write_text("sample " + str(repo) + "\n")
    listing.chmod(0o600)
    order = new_order("sample", commit, brief="safe brief")
    saved = write_order(order, tmp_path / "waiting", tmp_path / "orders")
    repos = load_repos(listing)
    assert read_order(saved, repos) == order
    value = json.loads(saved.read_text())
    mutate(value)
    saved.write_text(json.dumps(value))
    with pytest.raises(Refused):
        read_order(saved, repos)


def test_order_link_and_repo_list_mode_and_relative_path_refused(tmp_path: Path) -> None:
    repo, commit, _ = _repo(tmp_path)
    listing = tmp_path / "repos.list"
    listing.write_text("sample " + str(repo) + "\n")
    listing.chmod(0o600)
    order = new_order("sample", commit, brief="safe")
    saved = write_order(order, tmp_path / "waiting", tmp_path / "orders")
    assert load_repos(listing) == {"sample": repo}
    assert read_order(saved, load_repos(listing)) == order
    linked = tmp_path / "other" / saved.name
    linked.parent.mkdir()
    linked.symlink_to(saved)
    with pytest.raises(Refused):
        read_order(linked, load_repos(listing))
    listing.write_text("sample relative\n")
    listing.chmod(0o600)
    with pytest.raises(Refused):
        load_repos(listing)
    listing.write_text("sample " + str(repo) + "\n")
    listing.chmod(0o644)
    with pytest.raises(Refused):
        load_repos(listing)


def test_order_and_repo_fifos_refuse_without_blocking(tmp_path: Path) -> None:
    repo, commit, _ = _repo(tmp_path)
    order = new_order("sample", commit, brief="fifo control")
    fifo = tmp_path / "order-fifo"
    os.mkfifo(fifo)
    started = time.monotonic()
    with pytest.raises(Refused):
        read_order(fifo, {"sample": repo})
    assert time.monotonic() - started < 1
    repo_fifo = tmp_path / "repos-fifo"
    os.mkfifo(repo_fifo)
    started = time.monotonic()
    with pytest.raises(Refused):
        load_repos(repo_fifo)
    assert time.monotonic() - started < 1
    valid = write_order(order, tmp_path / "waiting", tmp_path / "orders")
    assert read_order(valid, {"sample": repo}) == order


def test_links_become_text_and_destination_is_cleaned_on_error(tmp_path: Path) -> None:
    repo, _, _ = _repo(tmp_path)
    (repo / "target").write_text("target marker")
    (repo / "jump").symlink_to("target")
    _git(repo, "add", ".")
    _git(repo, "commit", "-qm", "link")
    commit = _git(repo, "rev-parse", "HEAD")
    dest = tmp_path / "copy"
    make_copy(repo, commit, None, [], dest)
    assert (dest / "tree/jump").read_text() == "link to target"
    with pytest.raises(Refused):
        make_copy(repo, commit, None, ["missing"], tmp_path / "failed")
    assert not (tmp_path / "failed").exists()


def test_reason_never_contains_brief(tmp_path: Path) -> None:
    repo, commit, _ = _repo(tmp_path)
    order = new_order("sample", commit, brief="private brief sentinel")
    saved = write_order(order, tmp_path / "waiting", tmp_path / "orders")
    assert read_order(saved, {"sample": repo}) == order
    value = json.loads(saved.read_text())
    value["unknown"] = "private file sentinel"
    saved.write_text(json.dumps(value))
    with pytest.raises(Refused) as caught:
        read_order(saved, {"sample": repo})
    assert "private brief sentinel" not in caught.value.reason
    assert "private file sentinel" not in caught.value.reason


def test_diff_disables_rename_detection_and_submodules_are_only_listed(tmp_path: Path) -> None:
    repo, _, _ = _repo(tmp_path)
    (repo / "old-name").write_text("renamed contents\n")
    _git(repo, "add", "old-name")
    _git(repo, "commit", "-qm", "base")
    base = _git(repo, "rev-parse", "HEAD")
    (repo / "old-name").unlink()
    (repo / "new-name").write_text("renamed contents\n")
    _git(repo, "add", "-A")
    sub_oid = _git(repo, "rev-parse", "HEAD")
    _git(repo, "update-index", "--add", "--cacheinfo", "160000," + sub_oid + ",vendor/module")
    _git(repo, "commit", "-qm", "rename and gitlink")
    commit = _git(repo, "rev-parse", "HEAD")
    dest = tmp_path / "copy"
    result = make_copy(repo, commit, base, [], dest)
    diff = (dest / "review.diff").read_text()
    assert "rename from" not in diff and "rename to" not in diff
    assert "a/old-name" in diff and "b/new-name" in diff
    assert "vendor/module" in result.submodules
    assert not (dest / "tree/vendor/module").exists()


def test_git_config_programs_do_not_run_and_replace_refs_are_ignored(tmp_path: Path) -> None:
    repo, original, _ = _repo(tmp_path)
    marker = tmp_path / "ran"
    marker.touch()
    helper = tmp_path / "helper.sh"
    helper.write_text("#!/bin/sh\nprintf ran >> '" + str(marker) + "'\ncat\n")
    helper.chmod(0o700)
    (repo / ".gitattributes").write_text("public filter=bad\npublic diff=bad\n")
    _git(repo, "add", ".gitattributes")
    _git(repo, "commit", "-qm", "attrs")
    (repo / "public").write_text("replacement object content\n")
    _git(repo, "add", "public")
    _git(repo, "commit", "-qm", "replacement")
    replacement = _git(repo, "rev-parse", "HEAD")
    changed = _git(repo, "rev-parse", "HEAD~1")
    for key in ("filter.bad.smudge", "diff.bad.textconv", "diff.external"):
        _git(repo, "config", key, str(helper))
    _git(repo, "config", "diff.orderFile", str(marker))
    _git(repo, "config", "diff.noprefix", "true")
    _git(repo, "replace", original, replacement)
    (repo / ".gitattributes").write_text("* -diff\n")
    info_attributes = repo / ".git" / "info" / "attributes"
    info_attributes.write_text("* -diff\n")
    dest = tmp_path / "copy"
    make_copy(repo, replacement, changed, [], dest)
    assert (dest / "tree/public").read_text() == "replacement object content\n"
    assert b"replacement object content" in (dest / "review.diff").read_bytes()
    original_copy = tmp_path / "original-copy"
    make_copy(repo, original, None, [], original_copy)
    assert (original_copy / "tree/public").read_text() == "public\n"
    assert marker.read_text() == ""
    (repo / ".gitattributes").write_text("public filter=bad\npublic diff=bad\n")
    info_attributes.unlink()
    subprocess.run(["git", "-C", str(repo), "diff", changed, replacement], check=True,
                   stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    assert marker.read_text().endswith("ran")
    marker.write_text("")
    subprocess.run(["git", "-C", str(repo), "diff", "--no-ext-diff", changed, replacement],
                   check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    assert marker.read_text().endswith("ran")
    marker.write_text("")
    (repo / "public").write_text("dirty worktree content\n")
    subprocess.run(["git", "-C", str(repo), "checkout", "--", "public"], check=True,
                   stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    assert marker.read_text().endswith("ran")


def test_copy_removes_destination_after_mid_write_error(tmp_path: Path, monkeypatch: pytest.MonkeyPatch) -> None:
    repo, commit, _ = _repo(tmp_path)
    normal = tmp_path / "successful-copy"
    make_copy(repo, commit, None, [], normal)
    assert (normal / "tree/public").exists()
    import fable_review.tree_copy as tree_copy

    original_open = tree_copy.os.open
    original_run = tree_copy.subprocess.run
    bare_paths = []

    def capture_bare(command, *args, **kwargs):
        if len(command) > 2 and command[1:3] == ["init", "--bare"]:
            bare_paths.append(Path(command[-1]))
        return original_run(command, *args, **kwargs)

    monkeypatch.setattr(tree_copy.subprocess, "run", capture_bare)

    def fail_target(path, flags, mode=0o777, **kwargs):
        if str(path).endswith("/tree/public"):
            raise OSError("injected write fault")
        return original_open(path, flags, mode, **kwargs)

    monkeypatch.setattr(tree_copy.os, "open", fail_target)
    dest = tmp_path / "failed-copy"
    with pytest.raises(Refused):
        make_copy(repo, commit, None, [], dest)
    assert not dest.exists()
    assert len(bare_paths) == 1 and not bare_paths[0].exists()


def test_case_change_between_base_and_commit_is_accepted(tmp_path: Path) -> None:
    repo, _, _ = _repo(tmp_path)
    (repo / "Readme").write_text("first\n")
    _git(repo, "add", "Readme")
    _git(repo, "commit", "-qm", "base readme")
    base = _git(repo, "rev-parse", "HEAD")
    blob = subprocess.check_output(["git", "-C", str(repo), "hash-object", "-w", "--stdin"],
                                   input=b"changed\n", text=False).decode().strip()
    _git(repo, "update-index", "--force-remove", "Readme")
    _git(repo, "update-index", "--add", "--cacheinfo", "100644," + blob + ",README")
    _git(repo, "commit", "-qm", "renamed readme")
    commit = _git(repo, "rev-parse", "HEAD")
    result = make_copy(repo, commit, base, [], tmp_path / "rename-copy")
    assert "README" in result.files


def test_write_order_publishes_only_with_rename(tmp_path: Path, monkeypatch: pytest.MonkeyPatch) -> None:
    import fable_review.orders as orders

    repo, commit, _ = _repo(tmp_path)
    order = new_order("sample", commit, brief="atomic")
    waiting, destination = tmp_path / "waiting", tmp_path / "orders"
    original_replace = orders.os.replace
    observed = []

    def inspect_replace(source, target):
        assert list(destination.iterdir()) == []
        assert json.loads(Path(source).read_text())["brief"] == "atomic"
        observed.append((Path(source).name, Path(target).name))
        original_replace(source, target)

    monkeypatch.setattr(orders.os, "replace", inspect_replace)
    written = write_order(order, waiting, destination)
    assert written.name == order.number + ".json"
    assert observed == [(order.number + ".tmp", order.number + ".json")]


@pytest.mark.parametrize("raw", [
    lambda valid: json.dumps({**valid, "max_usd": 10**400}),
    lambda valid: json.dumps({**valid, "placed_at": "yesterday"}),
    lambda valid: "[" * 200_000,
])
def test_order_overflow_depth_and_placed_at_are_refused(tmp_path: Path, raw) -> None:
    repo, commit, _ = _repo(tmp_path)
    order = new_order("sample", commit, brief="safe")
    saved = write_order(order, tmp_path / "waiting", tmp_path / "orders")
    valid = json.loads(saved.read_text())
    saved.write_text(raw(valid))
    with pytest.raises(Refused):
        read_order(saved, {"sample": repo})
    control = write_order(new_order("sample", commit, brief="control"), tmp_path / "waiting2", tmp_path / "orders2")
    assert read_order(control, {"sample": repo}).brief == "control"


def test_order_limits_accept_the_largest_allowed_values(tmp_path: Path) -> None:
    repo, commit, _ = _repo(tmp_path)
    order = new_order("sample", commit, brief="x" * (64 * 1024), max_usd=3,
                      leave_out=["file" + str(i) for i in range(200)])
    saved = write_order(order, tmp_path / "waiting", tmp_path / "orders")
    assert read_order(saved, {"sample": repo}) == order
    saved.write_bytes(saved.read_bytes() + b" " * (256 * 1024))
    with pytest.raises(Refused):
        read_order(saved, {"sample": repo})


def test_left_out_submodule_and_nested_link_target(tmp_path: Path) -> None:
    repo, commit, _ = _repo(tmp_path)
    (repo / "deep").mkdir()
    (repo / "deep" / "jump").symlink_to("../secret/data")
    (repo / "deep" / "near").symlink_to("secret/data")
    _git(repo, "add", "deep")
    for name in ("vendor/hidden", "vendor/shown"):
        _git(repo, "update-index", "--add", "--cacheinfo", "160000," + commit + "," + name)
    _git(repo, "commit", "-qm", "links and gitlinks")
    dest = tmp_path / "copy"
    result = make_copy(repo, _git(repo, "rev-parse", "HEAD"), None, ["secret", "vendor/hidden"], dest)
    assert result.submodules == ("vendor/shown",)
    assert (dest / "tree/deep/jump").read_text() == "link, target not shown"
    assert (dest / "tree/deep/near").read_text() == "link to secret/data"


def test_two_forms_of_one_accent_are_refused(tmp_path: Path) -> None:
    repo, _, _ = _repo(tmp_path)

    def commit_of(names: list[str]) -> str:
        # Through stdin: git on a Mac changes the form of an accent in its arguments.
        blob = subprocess.check_output(["git", "-C", str(repo), "hash-object", "-w", "--stdin"], input=b"x").decode().strip()
        rows = b"".join(b"100644 blob " + blob.encode() + b"\t" + name.encode() + b"\0" for name in names)
        tree = subprocess.check_output(["git", "-C", str(repo), "mktree", "-z"], input=rows).decode().strip()
        return _git(repo, "commit-tree", "-m", "accent", tree)

    make_copy(repo, commit_of(["e\u0301"]), None, [], tmp_path / "one-form")
    with pytest.raises(Refused, match="collide"):
        make_copy(repo, commit_of(["e\u0301", "\u00e9"]), None, [], tmp_path / "two-forms")
