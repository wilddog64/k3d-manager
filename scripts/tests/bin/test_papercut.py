import ast
import hashlib
import importlib.util
import json
import multiprocessing
import os
import re
import stat
import subprocess
import sys
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]
SPEC = importlib.util.spec_from_file_location("papercut", ROOT / "scripts/lib/papercut.py")
papercut = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(papercut)


def _fixture(tmp_path):
    store = tmp_path / "store"
    home = tmp_path / "home"
    store.mkdir()
    home.mkdir()
    assert store.is_dir() and home.is_dir()
    return store, home


def _timed(call):
    start = time.monotonic()
    call()
    assert time.monotonic() - start < 0.05


def test_normalize_pins_and_bounded_time():
    expect = "[codex-dispatch] error: task changes are out of scope: <file>"
    assert papercut.normalize_line("[codex-dispatch] ERROR: task changes are out of scope: foo.sh") == expect
    assert papercut.normalize_line("[codex-dispatch] ERROR: task changes are out of scope: bar.py") == expect
    assert papercut.normalize_line("see ~/docs/a.md") == "see <path>"
    assert papercut.normalize_line("see /docs/a.md") == "see <path>"
    assert papercut.normalize_line("docs/plans/b.md") == "<path>"
    assert papercut.normalize_line("run v1.50.0-foo-bar is not a review run") == "run <slug> is not a review run"
    assert papercut.normalize_line("run v1.50.0-foo-baz is not a review run") == "run <slug> is not a review run"
    assert papercut.normalize_line("fix ABCDEF1234 broke") == "fix <hex> broke"
    assert papercut.normalize_line("fix abcdef1 broke") == "fix <hex> broke"
    assert papercut.normalize_line("sha abcdefabcdef x") == "sha <hex> x"
    assert papercut.normalize_line("fix abcdefa broke") == "fix abcdefa broke"
    assert papercut.normalize_line("the defaced page") == "the defaced page"
    assert papercut.normalize_line("failed 12 times on 2026-12-12") == "failed <n> times on <date>"
    for value in ("x" * 65536, "a/" * 30000, "a." * 30000, "segment/" * 19999 + "tail", "0" * 65536, "word " * 30000 + "q"):
        _timed(lambda value=value: papercut.normalize_line(value))
    _timed(lambda: papercut.classify(";" * 4096))
    _timed(lambda: papercut.classify("a=b " * 1100))
    _timed(lambda: papercut.decide(1, "x" * 65536 + "\nNo such file or directory"))
    _timed(lambda: papercut.normalize_line("z" * 65536))


def test_signature_is_keyed_and_stable():
    key_k, key_j = b"k" * 32, b"j" * 32
    assert papercut.signature("error 12 in a/b.py", key_k) == papercut.signature("error 99 in c/d.py", key_k)
    assert re.fullmatch(r"[0-9a-f]{16}", papercut.signature("error 12 in a/b.py", key_k))
    assert papercut.signature("error one", key_k) != papercut.signature("error two", key_k)
    assert papercut.signature("yes", key_j) != papercut.signature("yes", key_k)
    assert papercut.signature("yes", key_j) != hashlib.sha256(b"yes").hexdigest()[:16]


def test_classify_command_without_a_shell_parser():
    positives = {
        "bin/k3dm-codex-dispatch land --slug x": ("k3dm-codex-dispatch", "land"),
        "cd /x && FOO=1 bin/k3dm-codex-dispatch land": ("k3dm-codex-dispatch", "land"),
        "make codex-land": ("make", ""),
        "git -C /p commit -m x": ("git", "commit"),
        "git add x && git commit -m y": ("git", "commit"),
        'git commit -m "a; privateword here"': ("git", "commit"),
        "bin/k3dm-unlisted-tool go": ("other", ""),
        "bin/k3dm-codex-dispatch secret-word": ("k3dm-codex-dispatch", ""),
        'git commit -m "fix bats test"': ("git", "commit"),
        "make x 2>&1 | tail": ("make", ""),
        "make build | grep test": ("make", ""),
        "make build; echo test": ("make", ""),
    }
    for command, expected in positives.items():
        assert papercut.classify(command) == expected, command
    negatives = (
        "privateword x", 'echo "hello; privateword"', "ls nope", "git status",
        "bin/k3dm-papercut list && make x", "bin/k3dm-bugdraft show x", "make test-pytest",
        "bats f.bats", "pytest x", "git commit\nmake test-pytest", "git commit\n  make test-pytest",
        "\tbats f.bats", "make test; echo ok", "make test-pytest|tail", "git commit -m x; bats f.bats",
    )
    for command in negatives:
        assert papercut.classify(command) is None, command


def test_git_options_before_subcommand():
    cases = {
        "git -C /p commit": ("git", "commit"),
        "git -c a=b push": ("git", "push"),
        "git -C a -C b rebase -i": ("git", "rebase"),
        "git -C /p status": None,
        "git -C": None,
        "git -Cx commit": None,
        "git -C /p": None,
        "git\t-C\t/p\tcommit": ("git", "commit"),
    }
    for command, expected in cases.items():
        assert papercut.classify(command) == expected, command


def test_git_pattern_has_no_nested_repeat():
    source = (ROOT / "scripts/lib/papercut.py").read_text()
    assert r"(?:\s+-[Cc]\s+\S+)*" not in source


def test_classify_crafted_long_input_is_fast():
    """This bounded-time invariant is green on the pre-fix classifier too."""
    commands = (
        ("git" + "\t-C" + "\tx22!\t-C" * 1000)[:4096],
        ("git" + "\t-C\t" + "!x22-Cx22" * 1000)[:4096],
    )
    for command in commands:
        assert papercut.classify(command) is None
    started = time.monotonic()
    for _ in range(200):
        for command in commands:
            assert papercut.classify(command) is None
    assert time.monotonic() - started < 1


def test_decide_category_exact_rules():
    positives = (
        ("[codex-dispatch] ERROR: x", "refused-by-tool"),
        ("Pre-commit hook: bad", "pre-commit-refusal"),
        ("remote: error: GH013: Repository rule violations", "push-protection"),
        (" ! [remote rejected] x", "remote-rejected"),
    )
    for line, category in positives:
        assert papercut.decide(0, line) == (category, line)
    for line in (" create mode 100644 docs/bugs/x-out-of-scope.md", "x-refused-y.md | 3 +", "0 blocked, 3 passed", "2026-12-12 k3dm-codex-dispatch exit=1 [codex-dispatch] ERROR: x", "No rule to make target"):
        assert papercut.decide(0, line) is None
    assert papercut.decide(2, "make: *** No rule to make target 'x'.  Stop.")[0] == "no-such-target"
    assert papercut.decide(1, "boom\nlast line") == ("other-failure", "last line")
    assert papercut.decide(None, "No rule to make target") == ("no-such-target", "No rule to make target")
    assert papercut.decide(None, "boom") is None
    assert papercut.decide(0, "x" * 60000 + "\n[codex-dispatch] ERROR: x")[0] == "refused-by-tool"
    assert papercut.decide(0, "x" * 65536 + "\n[codex-dispatch] ERROR: x") is None


def _git(env, *args):
    return subprocess.run(["git", *args], env=env, check=True, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)


def _repo(path, env):
    path.mkdir(parents=True)
    _git(env, "init", str(path))
    _git(env, "-C", str(path), "config", "maintenance.auto", "false")
    (path / "seed").write_text("seed")
    _git(env, "-C", str(path), "-c", "user.name=Fixture", "-c", "user.email=fixture@example.invalid", "add", "seed")
    _git(env, "-C", str(path), "-c", "user.name=Fixture", "-c", "user.email=fixture@example.invalid", "commit", "-m", "seed")


def test_repo_identity_by_git_common_dir(tmp_path):
    scratch = tmp_path / "scratch"
    scratch.mkdir()
    env = {**os.environ, "HOME": str(tmp_path / "home"), "GIT_CONFIG_GLOBAL": "/dev/null", "GIT_CONFIG_SYSTEM": "/dev/null"}
    Path(env["HOME"]).mkdir()
    main = scratch / "mine"
    _repo(main, env)
    deep = scratch / "wt/v1.50.0/mine/sub/deep"
    deep.parent.mkdir(parents=True)
    _git(env, "-C", str(main), "worktree", "add", "-b", "linked", str(deep))
    foreign = scratch / "foreign"
    _repo(foreign, env)
    foreign_wt = scratch / "wt/v1.50.0/foreign/sub/deep"
    foreign_wt.parent.mkdir(parents=True)
    _git(env, "-C", str(foreign), "worktree", "add", "-b", "foreign-linked", str(foreign_wt))
    mine_run = scratch / "mine.run/state"
    mine_run.mkdir(parents=True)
    plain = scratch / "plain"
    plain.mkdir()
    fake = scratch / "missing-common"
    fake.mkdir()
    fake_admin = scratch / "fake-admin"
    fake_admin.mkdir()
    (fake / ".git").write_text("gitdir: ../fake-admin\n")
    fifo = scratch / "fifo-repo"
    fifo.mkdir()
    os.mkfifo(fifo / ".git")
    huge = scratch / "huge-repo"
    huge.mkdir()
    (huge / ".git").write_text("x" * 100000)
    assert papercut.is_ours(main, main)
    assert papercut.is_ours(deep, main)
    for path in (foreign, foreign_wt, mine_run, plain, fake, fifo, scratch / "missing"):
        started = time.monotonic()
        assert not papercut.is_ours(path, main)
        assert time.monotonic() - started < 1
    assert not papercut.is_ours(huge, main)
    assert len(papercut._read_small(huge / ".git")) <= 4096
    assert papercut.is_ours(main, deep)


def _record(**overrides):
    fields = dict(v=1, ts="2026-12-14T12:00:00Z", source="hook", repo="k3d-manager", tool="make", sub="", cat="other-failure", exit=1, n=1, sig="a" * 16, session="", call="", run="")
    fields.update(overrides)
    return fields


def _mut_record(change):
    bad = _record()
    if change is not None:
        bad.update(change)
    return bad


def test_record_schema_is_strict():
    record = _record()
    assert papercut.validate(record) == record
    assert papercut.build_record(**record) == record
    assert json.loads(papercut.dumps(record)) == record
    bad_cases = [
        (None, {"extra": 1}), (None, {"missing": None}), ({"exit": True}, None), ({"exit": "1"}, None),
        ({"n": 0}, None), ({"n": 6}, None), ({"tool": "x $(id)"}, None), ({"sub": "wat"}, None),
        ({"cat": "a b"}, None), ({"sig": "a" * 15}, None), ({"sig": "a" * 17}, None),
        ({"sig": "A" * 16}, None), ({"session": "x" * 7}, None), ({"session": "bad\nid123"}, None),
        ({"run": "v1.2.3/../x"}, None), ({"run": "v1.2.3/" + "x" * 201}, None),
        ({"ts": "2026-13-01T00:00:00Z"}, None),
        ({"source": "report", "cat": "no-such-target", "run": "v1.50.0/x", "sig": ""}, None),
        ({"source": "hook", "cat": papercut.SKILL_CATS[0]}, None),
    ]
    for override, _unused in bad_cases:
        bad = _mut_record(override)
        if override is None:
            if _unused == {"extra": 1}:
                bad["extra"] = 1
            else:
                bad.pop("exit")
        assert papercut.validate(bad) is None, bad
    assert papercut.validate(_record(run="v1.2.3/" + "x" * 200)) is not None
    report = _record(source="report", cat="reported", run="v1.50.0/abc", sig="")
    assert papercut.validate(report) == report
    skill = _record(source="skill", cat="unexpected-effect", sig="")
    assert papercut.validate(skill) == skill
    assert papercut.validate(_record(source="report", cat="reported", run="", sig="")) is None
    assert papercut.validate(_record(source="skill", cat="reported", sig="")) is None
    encoded = papercut.dumps(record)
    assert re.search(r'(?<!\\)\s', encoded) is None


def _append(line, directory, wait=0.05, dup_of=None):
    return papercut.append(line, directory, wait=wait, dup_of=dup_of)


def _hold_lock(lock_path, ready):
    import fcntl
    fd = os.open(lock_path, os.O_WRONLY | os.O_CREAT, 0o600)
    fcntl.flock(fd, fcntl.LOCK_EX)
    ready.set()
    time.sleep(2)
    os.close(fd)


def test_append_refuses_unsafe_files_and_never_hangs(tmp_path):
    store, home = _fixture(tmp_path)
    assert home.is_dir()
    line = papercut.dumps(_record())
    cases = []
    fifo_dir = tmp_path / "fifo-data"
    fifo_dir.mkdir()
    os.mkfifo(fifo_dir / papercut.DATA_NAME)
    cases.append(fifo_dir)
    hard_dir = tmp_path / "hard-data"
    hard_dir.mkdir()
    target = tmp_path / "linked-target"
    target.write_text("other")
    os.link(target, hard_dir / papercut.DATA_NAME)
    cases.append(hard_dir)
    symlink_dir = tmp_path / "symlink-data"
    symlink_dir.mkdir()
    (symlink_dir / papercut.DATA_NAME).symlink_to(target)
    cases.append(symlink_dir)
    lock_link_dir = tmp_path / "symlink-lock"
    lock_link_dir.mkdir()
    (lock_link_dir / "papercuts.lock").symlink_to(target)
    cases.append(lock_link_dir)
    for directory in cases:
        started = time.monotonic()
        assert papercut.append(line, directory) == "failed"
        assert time.monotonic() - started < 1
        assert target.read_text() == "other"
    held = tmp_path / "held"
    held.mkdir()
    ready = multiprocessing.Event()
    process = multiprocessing.Process(target=_hold_lock, args=(str(held / "papercuts.lock"), ready))
    process.start()
    assert ready.wait(1)
    started = time.monotonic()
    assert papercut.append(line, held, wait=0.05) == "failed"
    assert time.monotonic() - started < 1
    process.terminate()
    process.join(1)
    assert not (held / papercut.DATA_NAME).exists()
    plain = tmp_path / "plain-store"
    old_umask = os.umask(0)
    try:
        assert papercut.store_dir({"HOME": str(home), "K3DM_PAPERCUT_DIR": str(plain)}, create=True, own_root=ROOT) == str(plain)
        assert papercut.append(line, plain) == "written"
    finally:
        os.umask(old_umask)
    assert stat.S_IMODE(plain.stat().st_mode) == 0o700
    assert stat.S_IMODE((plain / papercut.DATA_NAME).stat().st_mode) == 0o600


def _dup_worker(directory, line, dup, ready, go):
    ready.put(True)
    go.wait(2)
    papercut.append(line, directory, dup_of=dup)


def test_append_rotation_short_write_and_duplicates(tmp_path, monkeypatch):
    store, home = _fixture(tmp_path)
    assert home.is_dir()
    line = papercut.dumps(_record())
    data = store / papercut.DATA_NAME
    data.write_bytes(b"x" * (papercut.MAX_STORE_BYTES - 5))
    assert papercut.append(line, store) == "written"
    assert (store / (papercut.DATA_NAME + ".1")).read_bytes() == b"x" * (papercut.MAX_STORE_BYTES - 5)
    data.write_bytes(b"y" * (papercut.MAX_STORE_BYTES - 5))
    assert papercut.append(line, store) == "written"
    assert (store / (papercut.DATA_NAME + ".1")).read_bytes() == b"y" * (papercut.MAX_STORE_BYTES - 5)
    below = tmp_path / "below"
    below.mkdir()
    (below / papercut.DATA_NAME).write_bytes(b"x" * (papercut.MAX_STORE_BYTES - len((line + "\n").encode()) - 1))
    assert papercut.append(line, below) == "written"
    assert not (below / (papercut.DATA_NAME + ".1")).exists()
    short = tmp_path / "short"
    short.mkdir()
    original_write = os.write
    monkeypatch.setattr(os, "write", lambda fd, data: original_write(fd, data[:5]))
    assert papercut.append(line, short) == "written"
    monkeypatch.setattr(os, "write", original_write)
    assert (short / papercut.DATA_NAME).read_text() == line + "\n"
    report = _record(source="report", cat="reported", run="v1.50.0/x", sig="")
    report_line = papercut.dumps(report)
    dup = {"source": "report", "run": "v1.50.0/x"}
    old = tmp_path / "old"
    old.mkdir()
    (old / (papercut.DATA_NAME + ".1")).write_text(report_line + "\n")
    assert papercut.append(report_line, old, dup_of=dup) == "duplicate"
    none = tmp_path / "none"
    none.mkdir()
    assert papercut.append(report_line, none, dup_of=dup) == "written"
    concurrent = tmp_path / "concurrent"
    concurrent.mkdir()
    ready = multiprocessing.Queue()
    go = multiprocessing.Event()
    processes = [multiprocessing.Process(target=_dup_worker, args=(str(concurrent), report_line, dup, ready, go)) for _ in range(8)]
    for process in processes:
        process.start()
    for _ in processes:
        ready.get(timeout=3)
    go.set()
    for process in processes:
        process.join(3)
        assert process.exitcode == 0
    assert len((concurrent / papercut.DATA_NAME).read_text().splitlines()) == 1
    before_rotate = tmp_path / "dup-no-rotate"
    before_rotate.mkdir()
    first = report_line + "\n"
    payload = first.encode() + b"z" * (papercut.MAX_STORE_BYTES - 3 - len(first.encode()))
    (before_rotate / papercut.DATA_NAME).write_bytes(payload)
    assert papercut.append(report_line, before_rotate, dup_of=dup) == "duplicate"
    assert (before_rotate / papercut.DATA_NAME).read_bytes() == payload
    assert not (before_rotate / (papercut.DATA_NAME + ".1")).exists()


def _snapshot(root):
    result = {}
    for path in sorted(root.rglob("*")):
        rel = str(path.relative_to(root))
        st = path.lstat()
        result[rel] = (stat.S_IMODE(st.st_mode), st.st_mtime_ns, path.read_bytes() if path.is_file() and not path.is_symlink() else None)
    return result


def test_read_side_never_creates_or_chmods(tmp_path):
    store_absent = tmp_path / "absent"
    home = tmp_path / "home"
    home.mkdir()
    assert papercut.read_records(store_absent) == ([], 0)
    assert not store_absent.exists()
    cases = []
    store_755 = tmp_path / "store-755"
    store_755.mkdir(mode=0o755)
    os.chmod(store_755, 0o755)
    (store_755 / papercut.DATA_NAME).write_text("")
    os.chmod(store_755 / papercut.DATA_NAME, 0o644)
    cases.append(store_755)
    store_full = tmp_path / "store-full"
    store_full.mkdir(mode=0o700)
    os.chmod(store_full, 0o700)
    (store_full / papercut.DATA_NAME).write_text(papercut.dumps(_record()) + "\n")
    os.chmod(store_full / papercut.DATA_NAME, 0o600)
    cases.append(store_full)
    for store in cases:
        before = _snapshot(store)
        env = {**os.environ, "HOME": str(home), "K3DM_PAPERCUT_DIR": str(store)}
        papercut.read_records(store)
        papercut.store_dir(env, create=False, own_root=ROOT)
        proc = subprocess.run([sys.executable, str(ROOT / "bin/k3dm-papercut"), "list"], env=env, capture_output=True, text=True)
        assert proc.returncode == 0
        assert _snapshot(store) == before
    empty_env = {**os.environ, "HOME": str(home), "K3DM_PAPERCUT_DIR": str(store_absent)}
    proc = subprocess.run([sys.executable, str(ROOT / "bin/k3dm-papercut"), "list"], env=empty_env, capture_output=True, text=True)
    assert "no papercuts" in proc.stdout and not store_absent.exists()
    plain_store = tmp_path / "append-store"
    assert papercut.store_dir({"HOME": str(home), "K3DM_PAPERCUT_DIR": str(plain_store)}, create=True, own_root=ROOT) == str(plain_store)
    assert papercut.append(papercut.dumps(_record()), plain_store) == "written"
    assert stat.S_IMODE(plain_store.stat().st_mode) == 0o700
    assert stat.S_IMODE((plain_store / "papercuts.lock").stat().st_mode) == 0o600
    assert stat.S_IMODE((plain_store / papercut.DATA_NAME).stat().st_mode) == 0o600

    repo_parent = tmp_path / "repo-parent"
    repo_parent.mkdir()
    main = repo_parent / "main"
    env_git = {**os.environ, "HOME": str(home), "GIT_CONFIG_GLOBAL": "/dev/null", "GIT_CONFIG_SYSTEM": "/dev/null"}
    _repo(main, env_git)
    linked = repo_parent / "linked/deep/wt"
    linked.parent.mkdir(parents=True)
    _git(env_git, "-C", str(main), "worktree", "add", "-b", "w", str(linked))
    foreign_nested = main / "nested-foreign"
    _repo(foreign_nested, env_git)
    equal_home = home
    path_home_parent = home.parent
    dotted_home = home / "../home"
    symlink = tmp_path / "store-link"
    symlink.symlink_to(tmp_path / "not-created")
    for forbidden in (main / "inside", linked / "inside", foreign_nested / "inside", equal_home, path_home_parent, Path("/"), dotted_home, symlink):
        env = {"HOME": str(home), "K3DM_PAPERCUT_DIR": str(forbidden)}
        assert papercut.store_dir(env, create=False, own_root=main) is None, forbidden
    sibling = repo_parent / "outside-store"
    assert sibling.parent == main.parent
    assert papercut.store_dir({"HOME": str(home), "K3DM_PAPERCUT_DIR": str(sibling)}, create=False, own_root=main) == str(sibling)
    assert papercut.store_dir({"HOME": str(home), "K3DM_PAPERCUT_DIR": str(tmp_path / "plain-path")}, create=False, own_root=main)
    bound_repo = repo_parent / "bound"
    _repo(bound_repo, env_git)
    common = papercut.git_common_dir(bound_repo)
    worktrees = Path(common) / "worktrees"
    worktrees.mkdir(exist_ok=True)
    for i in range(200):
        (worktrees / ("entry-{}".format(i))).mkdir()
    far = tmp_path / "far-store"
    assert papercut.checkout_roots(bound_repo) is not None
    assert papercut.store_dir({"HOME": str(home), "K3DM_PAPERCUT_DIR": str(far)}, create=False, own_root=bound_repo) == str(far)
    (worktrees / "entry-200").mkdir()
    assert papercut.checkout_roots(bound_repo) is None
    assert papercut.store_dir({"HOME": str(home), "K3DM_PAPERCUT_DIR": str(far)}, create=False, own_root=bound_repo) is None


def test_modules_make_no_outside_calls_and_parse_py39(tmp_path):
    paths = (ROOT / "scripts/lib/papercut.py", ROOT / "bin/k3dm-papercut-hook", ROOT / "bin/k3dm-papercut")
    forbidden = {"subprocess", "socket", "urllib", "http", "ssl", "shlex", "requests"}

    def violations(source):
        tree = ast.parse(source, feature_version=(3, 9))
        found = []
        for node in ast.walk(tree):
            if isinstance(node, ast.Import):
                found.extend(alias.name.split(".")[0] for alias in node.names if alias.name.split(".")[0] in forbidden)
            if isinstance(node, ast.ImportFrom) and node.module and node.module.split(".")[0] in forbidden:
                found.append(node.module.split(".")[0])
            if isinstance(node, ast.Call):
                name = node.func.id if isinstance(node.func, ast.Name) else node.func.attr if isinstance(node.func, ast.Attribute) else ""
                if name in {"system", "popen", "eval", "exec"}:
                    found.append(name)
        return found

    for path in paths:
        source = path.read_text()
        assert violations(source) == [], path
    assert "from __future__ import annotations" in paths[0].read_text()
    control = tmp_path / "control.py"
    control.write_text("import socket\n")
    assert "socket" in violations(control.read_text())
