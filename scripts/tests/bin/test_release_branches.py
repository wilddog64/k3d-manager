"""Offline tests for current release branch selection."""

from pathlib import Path
import sys

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "lib"))
from release_branches import LS_REMOTE_ARGS, current_release_branch


def _line(commit, ref):
    return f"{commit:0<40} {ref}"


def _remote(branches=(), tags=()):
    rows = [_line(str(index + 1), f"refs/heads/k3d-manager-v{version}")
            for index, version in enumerate(branches)]
    rows += [_line(str(index + 20), f"refs/tags/v{version}")
             for index, version in enumerate(tags)]
    return "\n".join(rows)


def test_the_lowest_open_branch_wins():
    result = current_release_branch(_remote(
        ("1.51.2", "1.52.0"), ("1.51.1",)))
    assert result == ("k3d-manager-v1.51.2", "1" + "0" * 39, True)


def test_the_next_branch_follows_after_the_tag():
    result = current_release_branch(_remote(
        ("1.51.2", "1.52.0"), ("1.51.1", "1.51.2")))
    assert result == ("k3d-manager-v1.52.0", "2" + "0" * 39, True)


def test_an_old_branch_without_a_tag_is_not_chosen():
    result = current_release_branch(_remote(("1.50.1", "1.51.2"), ("1.51.1",)))
    assert result[0] == "k3d-manager-v1.51.2"


def test_no_open_branch_gives_the_highest():
    result = current_release_branch(_remote(("1.51.2", "1.52.0"), ("1.51.1", "1.52.0")))
    assert result[0] == "k3d-manager-v1.52.0" and not result[2]


def test_a_deleted_release_branch_does_not_bring_an_old_one_back():
    result = current_release_branch(_remote(("1.50.1", "1.51.0"), ("1.51.1",)))
    assert result is None


def test_no_tags_gives_the_highest():
    result = current_release_branch(_remote(("1.9.0", "1.10.0")))
    assert result[0] == "k3d-manager-v1.10.0" and not result[2]


def test_numbers_are_compared_as_numbers():
    result = current_release_branch(_remote(("1.9.0", "1.10.0", "1.48.0"), ("1.8.0",)))
    assert result[0] == "k3d-manager-v1.9.0"


def test_other_names_are_ignored():
    text = "\n".join((
        _line("a", "refs/heads/k3d-manager-v1.51.2-fix"),
        _line("b", "refs/heads/v0.0.2"),
        _line("c", "refs/heads/k3d-manager-v1.52.0-rc1"),
        _line("d", "refs/tags/v1.52.0^{}"),
    ))
    assert current_release_branch(text) is None
    real = _line("e", "refs/heads/k3d-manager-v1.51.0")
    assert current_release_branch(f"{text}\n{real}") == ("k3d-manager-v1.51.0", "e" + "0" * 39, False)
    assert LS_REMOTE_ARGS == ("--heads", "--tags", "origin", "k3d-manager-v*", "v*")


def test_a_line_without_a_full_commit_is_ignored():
    assert current_release_branch("abc refs/heads/k3d-manager-v1.52.0") is None


def test_nothing_gives_none():
    assert current_release_branch("") is None
