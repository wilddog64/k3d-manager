from __future__ import annotations

import os
import re
import shutil
import subprocess
import tempfile
import unicodedata
from dataclasses import dataclass
from pathlib import Path

from .errors import Refused
from .orders import check_leave_out


@dataclass(frozen=True)
class CopyResult:
    files: tuple[str, ...]
    submodules: tuple[str, ...]
    has_diff: bool


def is_left_out(path: str, leave_out: list[str] | tuple[str, ...]) -> bool:
    folded = path.casefold()
    return any(folded == item.casefold() or folded.startswith(item.casefold() + "/") for item in leave_out)


def _git(repo: Path, args: list[str], git_dir: Path, objects: Path, input_data: bytes | None = None) -> bytes:
    home = tempfile.mkdtemp(prefix="fable-git-home-")
    env = {"PATH": os.environ.get("PATH", "/usr/bin:/bin"), "HOME": home,
           "GIT_CONFIG_NOSYSTEM": "1", "GIT_CONFIG_GLOBAL": "/dev/null",
           "GIT_NO_REPLACE_OBJECTS": "1", "GIT_NO_LAZY_FETCH": "1", "GIT_TERMINAL_PROMPT": "0",
           "GIT_DIR": str(git_dir), "GIT_ALTERNATE_OBJECT_DIRECTORIES": str(objects)}
    try:
        command = ["git", "--no-optional-locks", *args]
        result = subprocess.run(
            command,
            env=env,
            input=input_data,
            stdin=None if input_data is not None else subprocess.DEVNULL,
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            timeout=60,
            check=False,
        )
        if result.returncode:
            raise Refused("git could not read the requested commit")
        return result.stdout
    except (OSError, subprocess.TimeoutExpired):
        raise Refused("git operation failed") from None
    finally:
        shutil.rmtree(home, ignore_errors=True)


def _tree(repo: Path, commit: str, git_dir: Path, objects: Path) -> tuple[list[tuple[str, str, str]], list[str]]:
    raw = _git(repo, ["ls-tree", "-r", "-z", "--full-tree", commit], git_dir, objects)
    entries: list[tuple[str, str, str]] = []
    subs: list[str] = []
    for record in raw.split(b"\0"):
        if not record:
            continue
        header, name_b = record.split(b"\t", 1)
        mode, kind, oid = header.decode("ascii").split()
        name = os.fsdecode(name_b)
        if name.startswith("/") or any(p in ("", ".", "..") for p in name.split("/")) or "\x00" in name:
            raise Refused("commit contains an unsafe path")
        if kind == "commit":
            subs.append(name)
        elif kind == "blob":
            entries.append((name, mode, oid))
    return entries, subs


def _blob_data(repo: Path, entries: list[tuple[str, str, str]], git_dir: Path, objects: Path) -> dict[str, bytes]:
    if not entries:
        return {}
    payload = b"".join(oid.encode("ascii") + b"\n" for _, _, oid in entries)
    output = _git(repo, ["cat-file", "--batch"], git_dir, objects, payload)
    result_map: dict[str, bytes] = {}
    offset = 0
    for name, _, oid in entries:
        newline = output.index(b"\n", offset)
        head = output[offset:newline].split()
        if len(head) != 3 or head[0] != oid.encode("ascii") or head[1] != b"blob":
            raise Refused("git returned an invalid file")
        size = int(head[2])
        start, end = newline + 1, newline + 1 + size
        if end >= len(output) or output[end:end + 1] != b"\n":
            raise Refused("git returned a truncated file")
        result_map[name] = output[start:end]
        offset = end + 1
    return result_map


def _safe_target(link: str, target: str) -> str | None:
    if target.startswith("/"):
        return None
    pieces = link.split("/")[:-1]
    for part in target.split("/"):
        if part in ("", "."):
            continue
        if part == "..":
            if not pieces:
                return None
            pieces.pop()
        else:
            pieces.append(part)
    return "/".join(pieces) or None


def _check_collisions(paths: list[str]) -> None:
    names: dict[str, str] = {}
    for path in paths:
        parts = path.split("/")
        for i in range(1, len(parts) + 1):
            original = "/".join(parts[:i])
            key = unicodedata.normalize("NFD", original).casefold()
            if key in names and names[key] != original:
                raise Refused("commit has names that collide on this filesystem")
            names[key] = original


def make_copy(repo: Path, commit: str, base: str | None, leave_out: list[str], dest: Path) -> CopyResult:
    repo, dest = Path(repo), Path(dest)
    if not isinstance(leave_out, (list, tuple)) or len(leave_out) > 200:
        raise Refused("invalid leave-out list")
    leave_out = [check_leave_out(item) for item in leave_out]
    if not isinstance(commit, str) or not re.fullmatch(r"[0-9a-f]{40}", commit):
        raise Refused("invalid commit")
    if base is not None and (not isinstance(base, str) or not re.fullmatch(r"[0-9a-f]{40}", base)):
        raise Refused("invalid base commit")
    if dest.exists() or dest.is_symlink():
        raise Refused("copy destination already exists")
    temp_root = None
    path_home = tempfile.mkdtemp(prefix="fable-path-home-")
    try:
        object_path = subprocess.run(
            ["git", "-C", str(repo), "rev-parse", "--path-format=absolute", "--git-path", "objects"],
            env={"PATH": os.environ.get("PATH", "/usr/bin:/bin"), "HOME": path_home},
            stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, timeout=60, check=True,
        ).stdout.decode("utf-8").strip()
        if not object_path or any(char in object_path for char in (":", "\n", "\r")):
            raise Refused("repository object path is invalid")
        objects = Path(object_path)
        if not objects.is_dir():
            raise Refused("repository object folder is unavailable")
        temp_root = Path(tempfile.mkdtemp(prefix="fable-copy-git-"))
        git_dir = temp_root / "repo.git"
        subprocess.run(["git", "init", "--bare", "--template=", str(git_dir)],
                       env={"PATH": os.environ.get("PATH", "/usr/bin:/bin"), "HOME": str(temp_root)},
                       stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
                       timeout=60, check=True)
        for revision in (commit, base):
            if revision is not None and _git(repo, ["cat-file", "-t", revision], git_dir, objects).strip() != b"commit":
                raise Refused("requested revision is not a commit")
        entries, submodules = _tree(repo, commit, git_dir, objects)
        base_entries, base_submodules = _tree(repo, base, git_dir, objects) if base else ([], [])
        commit_names = [name for name, _, _ in entries] + submodules
        all_names = commit_names + [n for n, _, _ in base_entries] + base_submodules
        _check_collisions(commit_names)
        if any(not any(is_left_out(name, [item]) for name in all_names) for item in leave_out):
            raise Refused("leave-out path matches no commit path")
        kept = [(n, m, o) for n, m, o in entries if not is_left_out(n, leave_out)]
        kept_submodules = [n for n in submodules if not is_left_out(n, leave_out)]
        files = _blob_data(repo, kept, git_dir, objects)
    except Refused:
        if temp_root is not None:
            shutil.rmtree(temp_root, ignore_errors=True)
        raise
    except (OSError, subprocess.SubprocessError, UnicodeError, ValueError):
        if temp_root is not None:
            shutil.rmtree(temp_root, ignore_errors=True)
        raise Refused("repository copy could not be prepared") from None
    finally:
        shutil.rmtree(path_home, ignore_errors=True)
    try:
        dest.mkdir(mode=0o700)
        os.chmod(dest, 0o700)
        tree_dir = dest / "tree"
        tree_dir.mkdir(mode=0o700)
        os.chmod(tree_dir, 0o700)
        for name, mode, _ in kept:
            target = tree_dir / name
            parent = target.parent
            missing = []
            while not parent.exists():
                missing.append(parent)
                parent = parent.parent
            for folder in reversed(missing):
                folder.mkdir(mode=0o700)
                os.chmod(folder, 0o700)
            data = files[name]
            if mode == "120000":
                link_target = os.fsdecode(data)
                resolved = _safe_target(name, link_target)
                if resolved is None or is_left_out(resolved, leave_out):
                    data = b"link, target not shown"
                else:
                    data = ("link to " + link_target).encode("utf-8", "surrogateescape")
            fd = os.open(target, os.O_WRONLY | os.O_CREAT | os.O_EXCL | getattr(os, "O_NOFOLLOW", 0), 0o600)
            with os.fdopen(fd, "wb") as stream:
                stream.write(data)
        if base:
            args = ["diff", "--no-renames", "--no-ext-diff", "--no-textconv", "--no-color", base, commit,
                    "--"]
            for item in leave_out:
                args.append(":(exclude,top,literal)" + item)
            diff = _git(repo, args, git_dir, objects)
            names = _git(repo, ["diff", "--no-renames", "--no-ext-diff", "--no-textconv", "--no-color",
                                "--name-only", "-z", base, commit, "--", *[":(exclude,top,literal)" + x for x in leave_out]], git_dir, objects)
            if any(is_left_out(os.fsdecode(name), leave_out) for name in names.split(b"\0") if name):
                raise Refused("diff contains a left-out path")
            diff_path = dest / "review.diff"
            fd = os.open(diff_path, os.O_WRONLY | os.O_CREAT | os.O_EXCL | getattr(os, "O_NOFOLLOW", 0), 0o600)
            with os.fdopen(fd, "wb") as stream:
                stream.write(diff)
        return CopyResult(tuple(n for n, _, _ in kept), tuple(kept_submodules), bool(base))
    except OSError:
        shutil.rmtree(dest, ignore_errors=True)
        raise Refused("copy could not be written") from None
    except BaseException:
        shutil.rmtree(dest, ignore_errors=True)
        raise
    finally:
        if temp_root is not None:
            shutil.rmtree(temp_root, ignore_errors=True)
