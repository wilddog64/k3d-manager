"""Contract tests for the generated Markdown block tool."""
from __future__ import annotations

import ast
import shutil
import subprocess
import sys
from pathlib import Path

import pytest

REPO = Path(__file__).resolve().parents[3]
SCRIPT = REPO / "scripts/docs-regen.py"


def fixture(tmp_path: Path) -> Path:
    root = tmp_path / "repo"
    (root / "scripts/lib/webhook").mkdir(parents=True)
    (root / "docs").mkdir()
    (root / "bin").mkdir()
    shutil.copy2(SCRIPT, root / "scripts/docs-regen.py")
    (root / "scripts/lib/webhook/a.py").write_text('"""Alpha responsibility."""\nfrom . import b\n')
    (root / "scripts/lib/webhook/b.py").write_text("x = 1\n")
    (root / "scripts/lib/webhook/__init__.py").write_text("\n")
    (root / "scripts/lib/webhook/make_targets.py").write_text("MAKE_TARGETS = {'z': {'confirm': True, 'min_role': 'admin'}, 'a': {'confirm': False}}\n")
    (root / "bin/k3dm-webhook").write_text("_POST_ROUTES = {'/z|x': {'min_role': 'reader'}, '/a': {'min_role': 'operator', 'dynamic': 'dynamic'}}\n_GET_ROUTES = {'/health': {'min_role': 'reader'}}\n")
    (root / "docs/a.md").write_text("before\n<!-- generated:webhook-modules -->\nold\n<!-- /generated:webhook-modules -->\nafter\n")
    subprocess.run(["git", "init", "-q", str(root)], check=True)
    subprocess.run(["git", "-C", str(root), "add", "."], check=True)
    return root


def run(root: Path, *args: str) -> subprocess.CompletedProcess[str]:
    return subprocess.run([sys.executable, str(root / "scripts/docs-regen.py"), "--root", str(root), *args], text=True, capture_output=True)


def test_check_passes_when_current_and_fails_when_stale(tmp_path: Path) -> None:
    root = fixture(tmp_path)
    assert run(root).returncode == 0
    check = run(root, "--check")
    assert (check.returncode, check.stdout) == (0, "")
    doc = root / "docs/a.md"
    doc.write_text(doc.read_text().replace("Alpha responsibility", "hand edited"))
    before = doc.read_bytes()
    check = run(root, "--check")
    assert check.returncode == 1 and "docs/a.md: block webhook-modules is stale" in check.stdout
    assert doc.read_bytes() == before


def test_write_mode_rewrites_only_stale_blocks(tmp_path: Path) -> None:
    root = fixture(tmp_path)
    doc = root / "docs/a.md"
    doc.write_text('p\n```md\n<!-- generated:fake -->\n<!-- /generated:fake -->\n```\n<!-- generated:webhook-modules -->\nx\n<!-- /generated:webhook-modules -->\nq\n')
    assert run(root).returncode == 0
    text = doc.read_text()
    assert '```md\n<!-- generated:fake -->\n<!-- /generated:fake -->\n```' in text
    assert text.startswith('p\n') and text.endswith('q\n')
    assert run(root).stdout == ""
    (root / "docs/a.md").unlink()
    assert run(root, "--check").returncode == 0


@pytest.mark.parametrize("body", [
    "<!-- generated:unknown -->\nx\n<!-- /generated:unknown -->\n",
    "<!-- generated:webhook-modules -->\nx\n",
    "<!-- /generated:webhook-modules -->\n",
    "<!-- generated:webhook-modules -->\n<!-- generated:webhook-modules -->\n<!-- /generated:webhook-modules -->\n",
    "<!-- generated:webhook-modules -->\n<!-- /generated:webhook-routes -->\n",
    "<!-- generated:webhook-modules -->\nx\n<!-- /generated:webhook-modules -->\n<!-- generated:webhook-modules -->\nx\n<!-- /generated:webhook-modules -->\n",
])
def test_marker_errors_exit_2(tmp_path: Path, body: str) -> None:
    root = fixture(tmp_path)
    stale = root / "docs/a.md"
    stale.write_text("<!-- generated:webhook-modules -->\nstale\n<!-- /generated:webhook-modules -->\n")
    (root / "docs/z.md").write_text(body)
    subprocess.run(["git", "-C", str(root), "add", "."], check=True)
    before = stale.read_bytes()
    result = run(root)
    assert result.returncode == 2 and "docs/z.md:" in result.stderr
    assert stale.read_bytes() == before
    result = run(root, "--check")
    assert result.returncode == 2 and "docs/z.md:" in result.stderr


def test_real_repo_is_current() -> None:
    result = subprocess.run([sys.executable, str(SCRIPT), "--check"], cwd=REPO, text=True, capture_output=True)
    assert result.returncode == 0, result.stdout + result.stderr


@pytest.mark.parametrize("glob", [":(exclude)x", "-x", "/abs", "a/../b"])
def test_covers_invalid_glob_exits_2(tmp_path: Path, glob: str) -> None:
    root = fixture(tmp_path)
    (root / "docs/a.md").write_text(f"# Title\n\n<!-- covers: {glob} -->\n")
    subprocess.run(["git", "-C", str(root), "add", "docs/a.md"], check=True)
    result = run(root, "--check")
    assert result.returncode == 2 and "invalid covers glob" in result.stderr


def test_covers_empty_glob_list_exits_2(tmp_path: Path) -> None:
    root = fixture(tmp_path)
    (root / "docs/a.md").write_text("# Title\n\n<!-- covers:  -->\n")
    subprocess.run(["git", "-C", str(root), "add", "docs/a.md"], check=True)
    result = run(root, "--check")
    assert result.returncode == 2 and "invalid covers glob" in result.stderr


def test_covers_glob_matching_nothing_exits_2(tmp_path: Path) -> None:
    root = fixture(tmp_path)
    (root / "docs/a.md").write_text("# Title\n\n<!-- covers: missing/** -->\n")
    subprocess.run(["git", "-C", str(root), "add", "docs/a.md"], check=True)
    for args in ((), ("--check",)):
        result = run(root, *args)
        assert result.returncode == 2 and "docs/a.md:3" in result.stderr
        assert "missing/**" in result.stderr


def test_covers_valid_globs_pass(tmp_path: Path) -> None:
    root = fixture(tmp_path)
    doc = root / "docs/a.md"
    doc.write_text("# Title\n\n<!-- covers: scripts/lib/webhook/a.py -->\n")
    subprocess.run(["git", "-C", str(root), "add", "docs/a.md"], check=True)
    assert run(root).returncode == 0
    result = run(root, "--check")
    assert result.returncode == 0 and result.stdout == ""


@pytest.mark.parametrize("line", ["<!-- covers:bin/x -->", "<!--covers: x -->", "text\n<!-- covers: x -->", "text\n\n<!-- covers: x -->"])
def test_misplaced_or_malformed_covers_line_exits_2(tmp_path: Path, line: str) -> None:
    root = fixture(tmp_path)
    (root / "docs/a.md").write_text("# Title\n\n" + line + "\n")
    subprocess.run(["git", "-C", str(root), "add", "docs/a.md"], check=True)
    result = run(root, "--check")
    assert result.returncode == 2 and "misplaced or malformed covers line" in result.stderr


def test_webhook_modules_generator(tmp_path: Path) -> None:
    root = fixture(tmp_path)
    module_dir = root / "scripts/lib/webhook"
    (module_dir / "a.py").write_text('"""A | responsibility."""\nfrom webhook.b import item\nfrom webhook import c\nimport webhook.d as d\nfrom .e import item\nfrom . import f\ndef local():\n    from webhook.g import item\nfrom ..ignored import h\nfrom webhook import *\n')
    for name in "gfedcb":
        (root / f"scripts/lib/webhook/{name}.py").write_text("value = 1\n")
    doc = root / "docs/a.md"
    doc.write_text("<!-- generated:webhook-modules -->\n<!-- /generated:webhook-modules -->\n")
    subprocess.run(["git", "-C", str(root), "add", "docs/a.md", "scripts/lib/webhook"], check=True)
    assert run(root).returncode == 0
    output = doc.read_text()
    expected = [
        "| Module | Lines | Responsibility | Intra-package imports |",
        "|--------|------:|----------------|-----------------------|",
        "| `webhook/a.py` | 10 | A \\| responsibility. | `b`, `c`, `d`, `e`, `f`, `g` |",
        *(f"| `webhook/{name}.py` | 1 | - | - |" for name in "bcdefg"),
        "| `webhook/make_targets.py` | 1 | - | - |",
    ]
    assert "\n".join(expected) + "\n" == "\n".join(line for line in output.splitlines() if line.startswith("|")) + "\n"
    assert "webhook/__init__.py" not in output


def test_webhook_routes_generator(tmp_path: Path) -> None:
    root = fixture(tmp_path)
    doc = root / "docs/a.md"
    doc.write_text("<!-- generated:webhook-routes -->\n<!-- /generated:webhook-routes -->\n")
    subprocess.run(["git", "-C", str(root), "add", "docs/a.md"], check=True)
    assert run(root).returncode == 0
    output = doc.read_text()
    assert output.index("| POST | `/a` | operator; dynamic |") < output.index("| POST | `/z\\|x` | reader |") < output.index("| GET |")
    source = root / "bin/k3dm-webhook"
    for body in ("_POST_ROUTES = {}\n", "_POST_ROUTES = build_routes()\n_GET_ROUTES = {}\n", "_POST_ROUTES = {}\n_GET_ROUTES = {\n"):
        source.write_text(body)
        result = run(root, "--check")
        assert result.returncode == 2 and "Traceback" not in result.stderr


def test_confirm_targets_and_monolith_size(tmp_path: Path) -> None:
    root = fixture(tmp_path)
    target_file = root / "scripts/lib/webhook/make_targets.py"
    target_file.write_text("MAKE_TARGETS = {'z': {'confirm': True, 'min_role': 'admin'}, 'm': {'confirm': True, 'min_role': 'operator'}, 'a': {'confirm': True, 'min_role': 'reader'}, 'off': {'confirm': False}}\n")
    doc = root / "docs/a.md"
    doc.write_text("<!-- generated:webhook-confirm-targets -->\n<!-- /generated:webhook-confirm-targets -->\n<!-- generated:webhook-monolith-size -->\n<!-- /generated:webhook-monolith-size -->\n")
    subprocess.run(["git", "-C", str(root), "add", "docs/a.md"], check=True)
    assert run(root).returncode == 0
    output = doc.read_text()
    expected_rows = ["| `a` | `reader` |", "| `m` | `operator` |", "| `z` | `admin` |"]
    assert [line for line in output.splitlines() if line.startswith("| `")] == expected_rows
    assert f"`bin/k3dm-webhook` is {len((root / 'bin/k3dm-webhook').read_text().splitlines())} lines." in output
    target_file.write_text("OTHER = {}\n")
    result = run(root, "--check")
    assert result.returncode == 2 and "missing MAKE_TARGETS" in result.stderr
    target_file.write_text("MAKE_TARGETS = build_targets()\n")
    result = run(root, "--check")
    assert result.returncode == 2 and "not a literal" in result.stderr


def test_deterministic_and_no_imports(tmp_path: Path) -> None:
    root = fixture(tmp_path)
    module = root / "scripts/lib/webhook/a.py"
    module.write_text("raise RuntimeError('must not import')\n")
    doc = root / "docs/a.md"
    doc.write_text("<!-- generated:webhook-modules -->\n<!-- /generated:webhook-modules -->\n")
    subprocess.run(["git", "-C", str(root), "add", "docs/a.md", str(module)], check=True)
    assert run(root).returncode == 0
    first = doc.read_bytes()
    assert run(root).returncode == 0 and doc.read_bytes() == first
    source_path = root / "scripts/docs-regen.py"
    assert _safe_generator_ast(source_path.read_text())
    for planted in ("import webhook\n", 'subprocess.run(["make"])\n'):
        mutant = tmp_path / "mutant.py"
        mutant.write_text(source_path.read_text() + "\n" + planted)
        assert not _safe_generator_ast(mutant.read_text())


def _safe_generator_ast(source: str) -> bool:
    try:
        tree = ast.parse(source)
    except SyntaxError:
        return False
    subprocess_module_names = {"subprocess"}
    imported_subprocess_calls = set()
    for node in ast.walk(tree):
        if isinstance(node, ast.Import):
            if any(alias.name == "importlib" or alias.name == "webhook" or alias.name.startswith("webhook.") for alias in node.names):
                return False
            subprocess_module_names.update(alias.asname or alias.name.split(".")[0] for alias in node.names if alias.name == "subprocess")
        if isinstance(node, ast.ImportFrom) and node.module and (node.module == "importlib" or node.module == "webhook" or node.module.startswith("webhook.")):
            return False
        if isinstance(node, ast.ImportFrom) and node.module == "subprocess":
            imported_subprocess_calls.update(alias.asname or alias.name for alias in node.names)
        if not isinstance(node, ast.Call):
            continue
        func = node.func
        if isinstance(func, ast.Name) and func.id in {"__import__", "exec", "eval"}:
            return False
        if isinstance(func, ast.Name) and func.id in imported_subprocess_calls:
            if not _is_git_ls_files_argv(node):
                return False
        if isinstance(func, ast.Attribute) and isinstance(func.value, ast.Name) and func.value.id in subprocess_module_names:
            if not _is_git_ls_files_argv(node):
                return False
    return True


def _is_git_ls_files_argv(node: ast.Call) -> bool:
    if not node.args or not isinstance(node.args[0], ast.List):
        return False
    argv = node.args[0].elts
    constants = [arg.value for arg in argv if isinstance(arg, ast.Constant)]
    return bool(constants and constants[0] == "git" and "ls-files" in constants)


def test_ci_lint_job_runs_docs_check() -> None:
    import yaml

    workflow = yaml.safe_load((REPO / ".github/workflows/ci.yml").read_text())
    steps = workflow["jobs"]["lint"]["steps"]
    step = next(item for item in steps if item.get("name") == "Check generated doc blocks")
    assert step["run"] == "make docs-check"
