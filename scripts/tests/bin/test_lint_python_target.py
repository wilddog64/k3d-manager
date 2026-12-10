import os
import subprocess
from pathlib import Path

import pytest

REPO = Path(__file__).resolve().parents[3]


def _git(root, env, *args):
    return subprocess.run(
        ["git", "-C", str(root), *args],
        check=True,
        capture_output=True,
        text=True,
        env=env,
        timeout=30,
    )


@pytest.fixture
def scratch(tmp_path):
    root = tmp_path / "repo"
    root.mkdir()
    stub_dir = tmp_path / "stub"
    stub_dir.mkdir()
    home = tmp_path / "home"
    home.mkdir()
    assert home.resolve() != Path.home().resolve()
    shutil_makefile = REPO / "Makefile"
    (root / "Makefile").write_bytes(shutil_makefile.read_bytes())
    stub = stub_dir / "ruff-stub"
    stub.write_text(
        "#!/bin/bash\nprintf '%s\\n' \"$@\" > \"$RUFF_ARGS_OUT\"\nexit 0\n"
    )
    stub.chmod(0o755)
    assert root.resolve() != REPO.resolve()
    assert stub.resolve().is_relative_to(tmp_path.resolve())

    env = {
        key: value
        for key, value in os.environ.items()
        if not key.startswith("GIT_") and key != "MAKEFLAGS"
    }
    env.update(
        {
            "HOME": str(home),
            "GIT_CONFIG_NOSYSTEM": "1",
            "GIT_CONFIG_GLOBAL": "/dev/null",
        }
    )
    _git(root, env, "init", "-q")
    _git(root, env, "config", "user.email", "test@example.invalid")
    _git(root, env, "config", "user.name", "Scratch Test")

    (root / "tracked.py").write_text("#!/usr/bin/env python3\nimport os\n")
    (root / "bin").mkdir()
    (root / "bin/tracked-tool").write_text("#!/usr/bin/env python3\n")
    (root / "bin/symlink-target").write_text("pass\n")
    (root / "bin/broken-link").symlink_to("symlink-target")
    foundation = root / "scripts/lib/foundation"
    foundation.mkdir(parents=True)
    (foundation / "tracked_f.py").write_text("import os\n")
    (root / "docs").mkdir()
    (root / "docs/readme.md").write_text("readme\n")
    (root / ".gitignore").write_text("ignored/\n__pycache__/\n")
    _git(root, env, "add", "--", ".")
    _git(root, env, "commit", "-qm", "baseline")
    assert Path(_git(root, env, "rev-parse", "--show-toplevel").stdout.strip()).resolve() == root.resolve()
    return root, stub, tmp_path / "ruff-args", env


def run_lint(root, stub, out, env, *, ruff=None):
    run_env = env.copy()
    run_env["RUFF_ARGS_OUT"] = str(out)
    command = ["make", "-s", "-C", str(root), "lint-python"]
    if ruff is None:
        ruff = str(stub)
    command.append(f"RUFF={ruff}")
    result = subprocess.run(
        command, capture_output=True, text=True, env=run_env, timeout=60
    )
    argv = out.read_text().splitlines() if out.exists() else []
    if result.returncode == 0:
        assert argv[:2] == ["check", "--"]
    return result, argv[2:]


def write(root, relative, content):
    path = root / relative
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(content)


def test_untracked_py_file_is_linted(scratch):
    root, stub, out, env = scratch
    write(root, "new.py", "import os\n")
    write(root, "pkg/new_mod.py", "import sys\n")
    result, argv = run_lint(root, stub, out, env)
    assert result.returncode == 0, result.stderr
    assert "new.py" in argv
    assert "pkg/new_mod.py" in argv


def test_untracked_python_shebang_script_is_linted(scratch):
    root, stub, out, env = scratch
    write(root, "bin/new-tool", "#!/usr/bin/env python3\n")
    write(root, "bin/direct-tool", "#!/usr/bin/python3\n")
    result, argv = run_lint(root, stub, out, env)
    assert result.returncode == 0, result.stderr
    assert "bin/new-tool" in argv
    assert "bin/direct-tool" in argv


def test_tracked_files_are_still_linted_exactly_once(scratch):
    root, stub, out, env = scratch
    write(root, "new.py", "pass\n")
    result, argv = run_lint(root, stub, out, env)
    assert result.returncode == 0, result.stderr
    assert argv.count("tracked.py") == 1
    assert "bin/tracked-tool" in argv
    assert len(argv) == len(set(argv))


def test_ignored_untracked_files_are_not_linted(scratch):
    root, stub, out, env = scratch
    write(root, "ignored/x.py", "pass\n")
    write(root, "ignored/tool", "#!/usr/bin/env python3\n")
    write(root, "__pycache__/y.py", "pass\n")
    write(root, "new.py", "pass\n")
    result, argv = run_lint(root, stub, out, env)
    assert result.returncode == 0, result.stderr
    assert "new.py" in argv
    assert not {"ignored/x.py", "ignored/tool", "__pycache__/y.py"} & set(argv)


def test_foundation_subtree_is_never_linted(scratch):
    root, stub, out, env = scratch
    write(root, "scripts/lib/foundation/new_f.py", "pass\n")
    write(root, "scripts/lib/foundation/tool", "#!/usr/bin/env python3\n")
    write(root, "new.py", "pass\n")
    result, argv = run_lint(root, stub, out, env)
    assert result.returncode == 0, result.stderr
    assert "new.py" in argv
    assert not any(path.startswith("scripts/lib/foundation/") for path in argv)


def test_non_python_untracked_files_are_not_linted(scratch):
    root, stub, out, env = scratch
    write(root, "notes.md", "notes\n")
    write(root, "run.sh", "echo hi\n")
    write(root, "bin/new-bash", "#!/bin/bash\n")
    write(root, "bin/new-env-sh", "#!/usr/bin/env bash\n")
    write(root, "new.py", "pass\n")
    result, argv = run_lint(root, stub, out, env)
    assert result.returncode == 0, result.stderr
    assert "new.py" in argv
    assert not {"notes.md", "run.sh", "bin/new-bash", "bin/new-env-sh"} & set(argv)


def test_untracked_nested_repo_directory_does_not_break_the_target(scratch):
    root, stub, out, env = scratch
    nested = root / "nested-repo"
    nested.mkdir()
    write(root, "nested-repo/inside.py", "pass\n")
    _git(nested, env, "init", "-q")
    write(root, "new.py", "pass\n")
    result, argv = run_lint(root, stub, out, env)
    assert result.returncode == 0, result.stderr
    assert "new.py" in argv
    assert not any(path.startswith("nested-repo") for path in argv)


def test_deleted_tracked_file_is_skipped(scratch):
    root, stub, out, env = scratch
    (root / "tracked.py").unlink()
    (root / "bin/tracked-tool").unlink()
    (root / "bin/symlink-target").unlink()
    write(root, "new.py", "pass\n")
    result, argv = run_lint(root, stub, out, env)
    assert result.returncode == 0, result.stderr
    assert "new.py" in argv
    assert "tracked.py" not in argv
    assert "bin/tracked-tool" not in argv
    assert "bin/broken-link" not in argv


def test_missing_ruff_still_exits_2(scratch):
    root, stub, out, env = scratch
    result, _ = run_lint(root, stub, out, env, ruff="definitely-not-installed-ruff")
    assert result.returncode == 2
    assert "Ruff not found" in result.stderr


def test_lint_python_wording_mentions_untracked():
    makefile = (REPO / "Makefile").read_text()
    makefile_docs = (REPO / "docs/howto/makefile.md").read_text()
    audit_docs = (REPO / "docs/howto/agent-audit.md").read_text()
    audit_line = " ".join(audit_docs.splitlines()[60:62])
    assert "untracked" in makefile.split("lint-python:", 1)[0].rsplit("## ", 1)[-1]
    assert "untracked" in next(line for line in makefile.splitlines() if "make lint-python   " in line)
    assert "untracked" in next(line for line in makefile_docs.splitlines() if "`make lint-python`" in line)
    assert "untracked" in audit_line
    assert "Lint tracked Python files" not in makefile
