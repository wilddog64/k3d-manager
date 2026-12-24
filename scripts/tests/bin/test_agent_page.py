"""Behavior tests for the agent page checker and release commands."""
import functools
import hashlib
import http.server
import json
import os
import re
import shutil
import subprocess
import threading
import urllib.request
import time
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parents[3]
TOOL = ROOT / "bin/k3dm-agent-page"
PAGES = ("index.html", "zh-tw.html")
PAGE_DIR = Path("docs/artifacts/agent-line")


def scratch(tmp_path):
    target = tmp_path / "repo"
    target.mkdir(parents=True)
    shutil.copytree(ROOT / PAGE_DIR, target / PAGE_DIR)
    shutil.copytree(ROOT / "scripts/etc/argocd/platform-ops", target / "scripts/etc/argocd/platform-ops")
    (target / "docs/process").mkdir(parents=True)
    shutil.copy(ROOT / "docs/process/verification-and-review.md", target / "docs/process/verification-and-review.md")
    shutil.copy(ROOT / "CHANGELOG.md", target / "CHANGELOG.md")
    (target / "bin").mkdir()
    shutil.copy2(TOOL, target / "bin/k3dm-agent-page")
    if target.resolve() == ROOT.resolve():
        raise AssertionError("fixture aliases repository")
    return target


def invoke(root, *args, env=None, timeout=30):
    merged = os.environ.copy()
    merged["K3DM_AGENT_PAGE_ROOT"] = str(root)
    if env:
        merged.update(env)
    if env and env.get("PATH_MODE") == "no-node":
        merged["PATH"] = "/usr/bin:/bin"
        merged.pop("PATH_MODE")
    return subprocess.run([str(TOOL), *args], cwd=ROOT, env=merged, text=True,
                          capture_output=True, timeout=timeout)


def git(root, *args, check=True):
    return subprocess.run(["git", "-C", str(root), *args], check=check,
                          text=True, stdout=subprocess.PIPE, stderr=subprocess.PIPE)


def page_bytes(root, names=PAGES):
    return [(root / PAGE_DIR / name).read_bytes() for name in names]


def pages_hash(contents):
    return hashlib.sha256(b"index.html\0" + contents[0] + b"\0zh-tw.html\0" + contents[1]).hexdigest()


def set_version(root, version, heading=None):
    changelog = root / "CHANGELOG.md"
    changelog.write_text(f"## {heading or f'[Unreleased] — v{version}'}\n")
    for name in PAGES:
        path = root / PAGE_DIR / name
        content = path.read_text()
        if name == "index.html":
            content = re.sub(r"as of \d{4}-\d{2}-\d{2} \(v\d+\.\d+\.\d+\)",
                             f"as of 2026-12-15 (v{version})", content)
        else:
            content = re.sub(r"截至 \d{4}-\d{2}-\d{2}（v\d+\.\d+\.\d+）",
                             f"截至 2026-12-15（v{version}）", content)
        path.write_text(content)


def local_release_remote(root, version="1.51.0"):
    """Build an isolated client and bare origin with release and gh-pages history."""
    old_pages = page_bytes(root)
    set_version(root, version)
    bare = root.parent / "origin.git"
    subprocess.run(["git", "init", "--bare", "-q", str(bare)], check=True)
    subprocess.run(["git", "--git-dir", str(bare), "config", "core.hooksPath", str(bare / "hooks")], check=True)
    git(root, "init", "-q")
    git(root, "config", "user.name", "Fixture")
    git(root, "config", "user.email", "fixture@example.invalid")
    git(root, "add", ".")
    git(root, "commit", "-qm", "release files")
    git(root, "branch", "-M", "main")
    git(root, "remote", "add", "origin", str(bare))
    git(root, "push", "-q", "-u", "origin", "main")
    git(root, "tag", "-a", f"v{version}", "-m", "release")
    git(root, "push", "-q", "origin", f"refs/tags/v{version}")
    (root / "index.html").write_bytes(old_pages[0])
    (root / "zh-tw.html").write_bytes(old_pages[1])
    (root / ".nojekyll").write_text("")
    git(root, "checkout", "--orphan", "gh-pages")
    git(root, "rm", "-rf", ".")
    (root / "index.html").write_bytes(old_pages[0])
    (root / "zh-tw.html").write_bytes(old_pages[1])
    (root / ".nojekyll").write_text("")
    git(root, "add", "index.html", "zh-tw.html", ".nojekyll")
    git(root, "commit", "-qm", "initial pages")
    git(root, "push", "-q", "origin", "HEAD:refs/heads/gh-pages")
    git(root, "checkout", "-q", "main")
    assert_origin(root, bare)
    return bare


def assert_origin(root, bare):
    actual = git(root, "remote", "get-url", "origin").stdout.strip()
    assert actual == str(bare.resolve())


def remote_tip(bare, branch="gh-pages"):
    result = subprocess.run(["git", "--git-dir", str(bare), "rev-parse", f"refs/heads/{branch}"],
                            check=True, text=True, capture_output=True)
    return result.stdout.strip()


def remote_page(bare, name):
    return subprocess.run(["git", "--git-dir", str(bare), "show", f"refs/heads/gh-pages:{name}"],
                          check=True, stdout=subprocess.PIPE).stdout


def push_release(root, version, *, changelog_version=None, stale_page=None):
    changelog_version = changelog_version or version
    set_version(root, changelog_version)
    if stale_page == "index.html":
        path = root / PAGE_DIR / stale_page
        path.write_text(re.sub(r"as of \d{4}-\d{2}-\d{2} \(v\d+\.\d+\.\d+\)",
                               "as of 2026-12-13 (v1.49.0)", path.read_text(), count=1))
    elif stale_page == "zh-tw.html":
        path = root / PAGE_DIR / stale_page
        path.write_text(re.sub(r"截至 \d{4}-\d{2}-\d{2}（v\d+\.\d+\.\d+）",
                               "截至 2026-12-13（v1.49.0）", path.read_text(), count=1))
    git(root, "add", "CHANGELOG.md", str(PAGE_DIR))
    git(root, "commit", "-qm", f"release {version}")
    git(root, "tag", "-a", f"v{version}", "-m", "release")
    git(root, "push", "-q", "origin", "main", f"refs/tags/v{version}")


class SiteHandler(http.server.SimpleHTTPRequestHandler):
    directory = "."
    delay = 0
    sync_bare = None

    def do_GET(self):
        if self.delay:
            time.sleep(self.delay)
        if self.sync_bare and self.path.lstrip("/") in PAGES:
            name = self.path.lstrip("/")
            body = remote_page(self.sync_bare, name)
            (Path(self.directory) / name).write_bytes(body)
        return super().do_GET()

    def log_message(self, *args):
        pass


class LocalSite:
    def __init__(self, tmp_path, *, bare=None, delay=0):
        self.directory = tmp_path / "site"
        self.directory.mkdir(parents=True, exist_ok=True)
        self.bare = bare
        self.delay = delay
        self.server = None
        self.thread = None

    def __enter__(self):
        handler = type("BoundSiteHandler", (SiteHandler,), {
            "sync_bare": self.bare, "delay": self.delay,
        })
        handler_factory = functools.partial(handler, directory=str(self.directory))
        self.server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), handler_factory)
        self.thread = threading.Thread(target=self.server.serve_forever, daemon=True)
        self.thread.start()
        return f"http://127.0.0.1:{self.server.server_port}/"

    def __exit__(self, *_):
        self.server.shutdown()
        self.server.server_close()
        self.thread.join(timeout=2)


def test_local_site_serves_the_fixture_directory(tmp_path):
    site = LocalSite(tmp_path / "fixture-site")
    assert site.directory == tmp_path / "fixture-site" / "site"
    expected = b"fixture body"
    (site.directory / "index.html").write_bytes(expected)
    with site as url:
        with urllib.request.urlopen(url + "index.html", timeout=2) as response:
            assert response.read() == expected


def site_env(url):
    return {"K3DM_AGENT_PAGE_URL": url, "K3DM_AGENT_PAGE_WAIT": "2"}


def refused_site_env():
    return {"K3DM_AGENT_PAGE_URL": "http://127.0.0.1:9/", "K3DM_AGENT_PAGE_WAIT": "1"}


def publish(root, contents, url, tag="v1.51.0", approved=None, timeout=40):
    return invoke(root, "publish", "--tag", tag, "--approved", approved or pages_hash(contents),
                  env=site_env(url), timeout=timeout)


def test_the_real_pages_match_the_real_repository():
    assert invoke(ROOT, "check").returncode == 0


def test_a_changed_setting_makes_the_check_fail_and_names_the_fact(tmp_path):
    root = scratch(tmp_path); p = root / "scripts/etc/argocd/platform-ops/app-cve-scan-cronjob.yaml"
    p.write_text(p.read_text().replace('value: "1"', 'value: "0"', 1))
    result = invoke(root, "check", "--only", "cve-signature-check")
    assert result.returncode and "cve-signature-check" in result.stderr


def test_a_sentence_missing_in_only_the_chinese_page_fails(tmp_path):
    root = scratch(tmp_path); p = root / PAGE_DIR / "zh-tw.html"
    p.write_text(p.read_text().replace("這項工作會先驗證我們的 cosign 簽章，才把映像檔推上去。", ""))
    result = invoke(root, "check", "--only", "cve-signature-check")
    assert result.returncode and "zh-tw.html" in result.stderr


def test_a_pattern_that_matches_nothing_fails(tmp_path):
    root = scratch(tmp_path); f = root / PAGE_DIR / "facts.json"
    data = json.loads(f.read_text()); data["facts"][0]["source"]["pattern"] = "NO_MATCH"
    f.write_text(json.dumps(data)); result = invoke(root, "check", "--only", "cve-signature-check")
    assert result.returncode and "matched 0" in result.stderr


def test_a_pattern_that_matches_twice_fails(tmp_path):
    root = scratch(tmp_path); f = root / PAGE_DIR / "facts.json"
    data = json.loads(f.read_text()); data["facts"][1]["source"]["pattern"] = "schedule:"
    f.write_text(json.dumps(data)); result = invoke(root, "check", "--only", "cve-nightly-schedule")
    assert result.returncode and "matched 2" in result.stderr


@pytest.mark.parametrize("kind", ["stations", "loops", "start", "seq", "rules", "roles", "br", "order", "M", "T"])
def test_a_structure_difference_in_one_language_fails(tmp_path, kind):
    root = scratch(tmp_path); p = root / PAGE_DIR / "zh-tw.html"; s = p.read_text()
    mutations = {
        "stations": (" {n:'點子'", ""), "loops": ("[2,1,'審查輪次']", "[2,2,'審查輪次']"),
        "start": ("start:5", "start:4"), "seq": ("[0,'一個點子", "[1,'一個點子"),
        "rules": ("rules:[['先驗證", "rules:[['額外規則','內容'],['先驗證"),
        "roles": ("roles:{g:", "roles:{x:'新角色',g:"), "br": ("br:{at:6", "br:{at:5"),
        "order": ("agents:{h:", "dispatch:{h:"), "M": ("const M=[", "const M=[['x','x',1],"),
        "T": ("const T=[", "const T=[['x','x',1],"),
    }
    old, new = mutations[kind]
    assert old in s
    p.write_text(s.replace(old, new, 1))
    result = invoke(root, "check")
    assert result.returncode and "zh-tw.html" in result.stderr


def test_a_tab_or_list_item_difference_fails(tmp_path):
    root = scratch(tmp_path); p = root / PAGE_DIR / "index.html"
    p.write_text(p.read_text().replace('data-f="agents"', 'data-f="missing"', 1))
    assert invoke(root, "check").returncode
    (tmp_path / "again").mkdir(); root = scratch(tmp_path / "again"); p = root / PAGE_DIR / "index.html"
    p.write_text(p.read_text().replace('<div class="wrap run">', '<div class="wrap run"><li>added</li>', 1))
    assert invoke(root, "check").returncode
    assert invoke(ROOT, "check").returncode == 0


def test_an_unreadable_data_block_is_an_error_not_a_pass(tmp_path):
    root = scratch(tmp_path); p = root / PAGE_DIR / "index.html"
    p.write_text(p.read_text().replace("const F={", "const F = {", 1))
    result = invoke(root, "check")
    assert result.returncode and "index.html" in result.stderr
    assert "unreadable or missing const F data block" in result.stderr


def test_a_forbidden_old_sentence_fails(tmp_path):
    root = scratch(tmp_path); p = root / PAGE_DIR / "index.html"
    p.write_text(p.read_text() + " Job signature check is off")
    assert "cve-signature-check" in invoke(root, "check").stderr
    p = root / PAGE_DIR / "zh-tw.html"; p.write_text(p.read_text() + " 工作裡的簽章檢查是關的")
    assert "cve-signature-check" in invoke(root, "check").stderr


def test_every_problem_is_printed(tmp_path):
    root = scratch(tmp_path); p = root / PAGE_DIR / "index.html"
    p.write_text(p.read_text().replace("Worker: Luna", "").replace("Blind reviewers: Fable, Neon, Astra, Copilot", "").replace("Luna builds every task; Neon (Google), Astra (OpenAI) and Fable (Anthropic) review", ""))
    result = invoke(root, "check")
    assert result.returncode and "worker" in result.stderr and "reviewers" in result.stderr


@pytest.mark.parametrize("kind", ["parent", "absolute", "link"])
def test_a_source_outside_the_repository_is_refused_and_not_shown(tmp_path, kind):
    root = scratch(tmp_path); f = root / PAGE_DIR / "facts.json"
    outside = tmp_path / "outside.txt"; outside.write_text("value: PRIVATE-MARKER\n")
    if kind == "link":
        (root / "docs/linked.txt").symlink_to(outside)
    data = json.loads(f.read_text())
    data["facts"][0]["source"].update(
        file={"parent": "../outside.txt", "absolute": str(outside), "link": "docs/linked.txt"}[kind],
        pattern="^value: (.*)$")
    f.write_text(json.dumps(data)); result = invoke(root, "check", "--only", data["facts"][0]["id"])
    assert result.returncode and "outside the repository" in result.stderr
    assert "PRIVATE-MARKER" not in result.stdout + result.stderr


def test_a_missing_source_page_or_facts_file_is_an_error(tmp_path):
    root = scratch(tmp_path); (root / "scripts/etc/argocd/platform-ops/app-cve-scan-cronjob.yaml").unlink()
    assert "cve-signature-check" in invoke(root, "check").stderr
    (tmp_path / "page").mkdir(); root = scratch(tmp_path / "page"); (root / PAGE_DIR / "index.html").unlink()
    assert "index.html" in invoke(root, "check").stderr
    (tmp_path / "facts").mkdir(); root = scratch(tmp_path / "facts"); (root / PAGE_DIR / "facts.json").unlink()
    assert "facts.json" in invoke(root, "check").stderr


def test_an_old_version_stamp_passes_on_a_push_and_fails_for_a_release(tmp_path):
    root = scratch(tmp_path)
    set_version(root, "1.51.0", "[Unreleased] — v1.51.0")
    assert invoke(root, "check").returncode == 0
    assert invoke(root, "check", "--release").returncode == 0
    p = root / PAGE_DIR / "index.html"; p.write_text(re.sub(r"as of .*?\(v1\.51\.0\)", "as of 2026-12-13 (v1.49.0)", p.read_text(), count=1))
    result = invoke(root, "check", "--release")
    assert result.returncode and "index.html" in result.stderr
    p = root / PAGE_DIR / "index.html"; p.write_text(re.sub(r"as of .*?\(v1\.49\.0\)", "as of 2026-12-15 (v1.51.0)", p.read_text(), count=1))
    p = root / PAGE_DIR / "zh-tw.html"; p.write_text(re.sub(r"截至 .*?（v1\.51\.0）", "截至 2026-12-13（v1.49.0）", p.read_text(), count=1))
    result = invoke(root, "check", "--release")
    assert result.returncode and "zh-tw.html" in result.stderr
    p = root / PAGE_DIR / "zh-tw.html"; p.write_text(re.sub(r"截至 .*?（v1\.49\.0）", "截至 2026-12-15（v1.51.0）", p.read_text(), count=1))
    assert invoke(root, "check", "--release").returncode == 0
    set_version(root, "1.51.0", "[1.51.0] - 2026-12-15")
    assert invoke(root, "check", "--release").returncode == 0
    set_version(root, "1.51.0", "[Unreleased]")
    result = invoke(root, "check", "--release")
    assert result.returncode and "no version" in result.stderr


def test_an_empty_or_missing_facts_list_is_an_error(tmp_path):
    root = scratch(tmp_path); f = root / PAGE_DIR / "facts.json"; f.write_text('{"facts":[]}')
    assert "non-empty" in invoke(root, "check").stderr


def test_an_unknown_only_id_is_an_error(tmp_path):
    result = invoke(ROOT, "check", "--only", "no-such-id")
    assert result.returncode and "unknown fact" in result.stderr


def test_a_fact_missing_a_page_key_or_with_empty_says_is_an_error(tmp_path):
    root = scratch(tmp_path); f = root / PAGE_DIR / "facts.json"; d = json.loads(f.read_text())
    del d["facts"][0]["pages"]["zh-tw.html"]; f.write_text(json.dumps(d))
    assert invoke(root, "check").returncode
    (tmp_path / "empty").mkdir(); root = scratch(tmp_path / "empty"); f = root / PAGE_DIR / "facts.json"; d = json.loads(f.read_text())
    d["facts"][0]["pages"]["index.html"]["says"] = []; f.write_text(json.dumps(d))
    assert invoke(root, "check").returncode


def test_a_zh_only_section_that_matches_nothing_or_exists_in_english_is_an_error(tmp_path):
    root = scratch(tmp_path); f = root / PAGE_DIR / "facts.json"; d = json.loads(f.read_text())
    d["structure"]["zh_only_sections"].append("nothing"); f.write_text(json.dumps(d))
    assert invoke(root, "check").returncode
    root = scratch(tmp_path / "english"); f = root / PAGE_DIR / "facts.json"; d = json.loads(f.read_text())
    d["structure"]["zh_only_sections"].append("band intro"); f.write_text(json.dumps(d))
    p = root / PAGE_DIR / "index.html"; p.write_text(p.read_text().replace("<section class=", '<section class="band intro"><h2>extra</h2></section>\n<section class=', 1))
    result = invoke(root, "check")
    assert result.returncode and "index.html" in result.stderr


def test_a_missing_section_line_tab_list_or_section_item_is_an_error(tmp_path):
    mutations = {
        "zero data sections": lambda s: re.sub(r"(?<=const F=\{).*?(?=\n\};)", "", s, count=1, flags=re.S),
        "zero html sections": lambda s: re.sub(r"</?section\b", lambda m: "</div" if m.group().startswith("</") else "<div", s),
        "tabs nav": lambda s: re.sub(r'<nav class="tabs".*?</nav>', "", s, count=1, flags=re.S),
        "loops": lambda s: s.replace(" loops:", " loops-missing:", 1),
        "start": lambda s: s.replace("start:5", "begin:5", 1),
        "seq": lambda s: s.replace(" seq:", " sequence:", 1),
        "rules": lambda s: s.replace(" rules:[", " rule-list:[", 1),
        "roles": lambda s: s.replace(" roles:{", " role-map:{", 1),
        "br": lambda s: s.replace("br:{at:", "break:{at:", 1),
        "stations": lambda s: s.replace(" {n:", " {station:"),
    }
    for label, mutate in mutations.items():
        root = scratch(tmp_path / re.sub(r"\W+", "-", label).strip("-")); p = root / PAGE_DIR / "index.html"
        p.write_text(mutate(p.read_text()))
        result = invoke(root, "check")
        expected = {
            "zero data sections": "no sections in data block",
            "zero html sections": "no HTML sections found",
            "tabs nav": "tabs not found",
            "loops": "expected one loops, found 0",
            "start": "expected one start, found 0",
            "seq": "expected one seq, found 0",
            "rules": "expected one rules, found 0",
            "roles": "expected one roles, found 0",
            "br": "expected one br.at, found 0",
            "stations": "missing stations",
        }[label]
        assert result.returncode and "index.html" in result.stderr, label
        assert expected in result.stderr, label


def prepare_release_fixture(tmp_path, version="1.51.0"):
    root = scratch(tmp_path)
    bare = local_release_remote(root, version)
    assert_origin(root, bare)
    return root, bare


def test_publish_refuses_pages_whose_hash_was_not_approved(tmp_path):
    root, bare = prepare_release_fixture(tmp_path); before = remote_tip(bare); assert_origin(root, bare)
    result = invoke(root, "publish", "--tag", "v1.51.0", "--approved", "0" * 64, env=refused_site_env())
    assert result.returncode and "hash differs" in result.stderr
    assert remote_tip(bare) == before


def tagged_page_bytes(root, tag):
    return [subprocess.run(["git", "-C", str(root), "show", f"{tag}:{PAGE_DIR / name}"],
                           check=True, stdout=subprocess.PIPE).stdout for name in PAGES]


def test_publish_refuses_a_missing_older_or_non_release_tag(tmp_path):
    root, bare = prepare_release_fixture(tmp_path); before = remote_tip(bare); assert_origin(root, bare)
    bad = invoke(root, "publish", "--tag", "bad", "--approved", "x", env=refused_site_env())
    assert bad.returncode and "invalid release tag" in bad.stderr
    assert remote_tip(bare) == before

    push_release(root, "1.50.0")
    old_150 = invoke(root, "publish", "--tag", "v1.50.0", "--approved", pages_hash(tagged_page_bytes(root, "v1.50.0")), env=refused_site_env())
    assert old_150.returncode and "tag is not the highest release tag on origin" in old_150.stderr
    assert remote_tip(bare) == before
    # Restore the current release stamp on main while keeping the valid older tag.
    set_version(root, "1.51.0")
    git(root, "add", "CHANGELOG.md", str(PAGE_DIR)); git(root, "commit", "-qm", "restore current release stamp")
    git(root, "push", "-q", "origin", "main")

    git(root, "tag", "acg-pr-1"); git(root, "tag", "0.5.0")
    git(root, "push", "-q", "origin", "refs/tags/acg-pr-1", "refs/tags/0.5.0")
    push_release(root, "1.52.0")
    old_151 = invoke(root, "publish", "--tag", "v1.51.0", "--approved", pages_hash(tagged_page_bytes(root, "v1.51.0")), env=refused_site_env())
    assert old_151.returncode and "tag is not the highest release tag on origin" in old_151.stderr
    old_150 = invoke(root, "publish", "--tag", "v1.50.0", "--approved", pages_hash(tagged_page_bytes(root, "v1.50.0")), env=refused_site_env())
    assert old_150.returncode and "tag is not the highest release tag on origin" in old_150.stderr
    assert remote_tip(bare) == before


def test_publish_refuses_a_tag_that_is_not_on_origin_or_differs_from_it_or_is_not_on_main(tmp_path):
    # Local-only tag.
    root, bare = prepare_release_fixture(tmp_path / "local-only"); assert_origin(root, bare); before = remote_tip(bare)
    git(root, "tag", "-a", "v1.52.0", "-m", "local only")
    assert invoke(root, "publish", "--tag", "v1.52.0", "--approved", "x", env=refused_site_env()).returncode
    assert remote_tip(bare) == before

    # Local tag name differs from origin's annotated tag; origin bytes remain authoritative.
    root, bare = prepare_release_fixture(tmp_path / "different"); assert_origin(root, bare); before = remote_tip(bare)
    p = root / PAGE_DIR / "index.html"; p.write_text(p.read_text() + " local tag mutation")
    git(root, "add", str(PAGE_DIR / "index.html")); git(root, "commit", "-qm", "local tag target")
    git(root, "tag", "-d", "v1.51.0"); git(root, "tag", "-a", "v1.51.0", "-m", "different local target")
    result = invoke(root, "publish", "--tag", "v1.51.0", "--approved", pages_hash(page_bytes(root)), env=refused_site_env())
    assert result.returncode and "hash differs" in result.stderr
    assert remote_tip(bare) == before

    # Highest origin tag points at a commit outside origin/main.
    root, bare = prepare_release_fixture(tmp_path / "not-main"); assert_origin(root, bare); before = remote_tip(bare)
    tree = git(root, "rev-parse", "HEAD^{tree}").stdout.strip()
    side = subprocess.run(["git", "-C", str(root), "commit-tree", tree, "-m", "off-main"], check=True, text=True, capture_output=True).stdout.strip()
    git(root, "tag", "-a", "v1.52.0", side, "-m", "off main")
    git(root, "push", "-q", "origin", "refs/tags/v1.52.0")
    result = invoke(root, "publish", "--tag", "v1.52.0", "--approved", "x", env=refused_site_env())
    assert result.returncode and "origin/main" in result.stderr
    assert remote_tip(bare) == before

    # ls-remote failure is a refusal.
    root, bare = prepare_release_fixture(tmp_path / "missing-origin"); assert_origin(root, bare); before = remote_tip(bare)
    git(root, "remote", "set-url", "origin", str(root.parent / "missing.git"))
    assert invoke(root, "publish", "--tag", "v1.51.0", "--approved", "x", env=refused_site_env()).returncode
    assert remote_tip(bare) == before


def test_publish_takes_the_pages_from_the_tag_not_the_working_tree(tmp_path):
    root, bare = prepare_release_fixture(tmp_path); assert_origin(root, bare)
    tagged = [subprocess.run(["git", "-C", str(root), "show", f"v1.51.0:{PAGE_DIR / name}"], check=True, stdout=subprocess.PIPE).stdout for name in PAGES]
    p = root / PAGE_DIR / "index.html"; p.write_text(p.read_text() + " working tree edit")
    with LocalSite(tmp_path / "site-server", bare=bare) as url:
        result = publish(root, tagged, url)
    assert result.returncode == 0, result.stderr
    assert [remote_page(bare, n) for n in PAGES] == tagged


def test_publish_refuses_when_the_release_check_fails_at_the_tag(tmp_path):
    root, bare = prepare_release_fixture(tmp_path); assert_origin(root, bare); before = remote_tip(bare)
    push_release(root, "1.52.0", stale_page="index.html")
    tagged = [subprocess.run(["git", "-C", str(root), "show", f"v1.52.0:{PAGE_DIR / name}"], check=True, stdout=subprocess.PIPE).stdout for name in PAGES]
    # The caller's checkout passes the stamp check; only the tag worktree is stale.
    set_version(root, "1.52.0")
    result = invoke(root, "publish", "--tag", "v1.52.0", "--approved", pages_hash(tagged), env=refused_site_env())
    assert result.returncode and "release check failed at v1.52.0" in result.stderr and "index.html" in result.stderr
    assert remote_tip(bare) == before

    root, bare = prepare_release_fixture(tmp_path / "changelog"); assert_origin(root, bare); before = remote_tip(bare)
    push_release(root, "1.53.0", changelog_version="1.52.0")
    tagged = [subprocess.run(["git", "-C", str(root), "show", f"v1.53.0:{PAGE_DIR / name}"], check=True, stdout=subprocess.PIPE).stdout for name in PAGES]
    result = invoke(root, "publish", "--tag", "v1.53.0", "--approved", pages_hash(tagged), env=refused_site_env())
    assert result.returncode and "CHANGELOG version does not match tag" in result.stderr
    assert remote_tip(bare) == before


def test_publish_changes_exactly_the_two_pages_and_keeps_history(tmp_path):
    root, bare = prepare_release_fixture(tmp_path); assert_origin(root, bare)
    before_tip = remote_tip(bare); before = {n: remote_page(bare, n) for n in PAGES}
    tagged = page_bytes(root)
    with LocalSite(tmp_path / "site-server", bare=bare) as url:
        result = publish(root, tagged, url)
        assert result.returncode == 0, result.stderr
        assert {n: remote_page(bare, n) for n in PAGES} == dict(zip(PAGES, tagged))
        changed = [n for n in PAGES if before[n] != remote_page(bare, n)]
        assert changed == list(PAGES)
        names = subprocess.run(["git", "--git-dir", str(bare), "diff-tree", "--no-commit-id", "--name-only", "-r", before_tip, remote_tip(bare)], check=True, text=True, capture_output=True).stdout.splitlines()
        assert sorted(names) == sorted(PAGES)
        assert subprocess.run(["git", "--git-dir", str(bare), "cat-file", "-e", "refs/heads/gh-pages:.nojekyll"], check=False).returncode == 0
        subprocess.run(["git", "--git-dir", str(bare), "merge-base", "--is-ancestor", before_tip, "refs/heads/gh-pages"], check=True)

    # A one-time bare pre-receive rejection models another update winning the push race.
    push_release(root, "1.52.0")
    new_pages = page_bytes(root)
    marker = bare / "reject-next-push"
    hook = bare / "hooks/pre-receive"
    hook.write_text(f'''#!/bin/sh\nif [ -f "{marker}" ]; then rm -f "{marker}"; echo "simulated concurrent update" >&2; exit 1; fi\nexit 0\n''')
    hook.chmod(0o755); marker.write_text("reject")
    before_tip = remote_tip(bare)
    result = invoke(root, "publish", "--tag", "v1.52.0", "--approved", pages_hash(new_pages), env=refused_site_env())
    assert result.returncode and remote_tip(bare) == before_tip
    assert not marker.exists()


def test_publish_fetches_gh_pages_before_using_it(tmp_path):
    root, bare = prepare_release_fixture(tmp_path); assert_origin(root, bare)
    git(root, "update-ref", "refs/remotes/origin/gh-pages", "HEAD")
    stale_ref = git(root, "rev-parse", "refs/remotes/origin/gh-pages").stdout.strip()
    assert stale_ref != remote_tip(bare)
    with LocalSite(tmp_path / "site-server", bare=bare) as url:
        result = publish(root, page_bytes(root), url)
    assert result.returncode == 0, result.stderr
    assert [remote_page(bare, n) for n in PAGES] == page_bytes(root)


def test_publish_fails_when_the_site_keeps_serving_the_old_page(tmp_path):
    root, bare = prepare_release_fixture(tmp_path); assert_origin(root, bare)
    old = [remote_page(bare, n) for n in PAGES]
    site_dir = tmp_path / "site-server" / "site"
    site_dir.mkdir(parents=True, exist_ok=True)
    for n, body in zip(PAGES, old): (site_dir / n).write_bytes(body)
    with LocalSite(tmp_path / "site-server") as url:
        result = publish(root, page_bytes(root), url)
    assert result.returncode and all(n in result.stderr and "stale body" in result.stderr for n in PAGES)

    # Each request must time out rather than hanging when the server stalls beyond the socket timeout.
    root, bare = prepare_release_fixture(tmp_path / "slow"); assert_origin(root, bare)
    with LocalSite(tmp_path / "slow-server", delay=16) as url:
        result = publish(root, page_bytes(root), url, timeout=40)
    assert result.returncode and "fetch error" in result.stderr and all(n in result.stderr for n in PAGES)


def test_publish_rerun_after_a_timeout_still_checks_the_site(tmp_path):
    root, bare = prepare_release_fixture(tmp_path); assert_origin(root, bare)
    tagged = page_bytes(root)
    site_dir = tmp_path / "site-server" / "site"; site_dir.mkdir(parents=True)
    for n in PAGES: (site_dir / n).write_bytes(b"old")
    with LocalSite(tmp_path / "site-server") as url:
        first = publish(root, tagged, url)
        assert first.returncode and [remote_page(bare, n) for n in PAGES] == tagged
        second = publish(root, tagged, url)
        assert second.returncode and all(n in second.stderr for n in PAGES)
        for n, body in zip(PAGES, tagged): (site_dir / n).write_bytes(body)
        third = publish(root, tagged, url)
        assert third.returncode == 0, third.stderr


def test_publish_with_unchanged_pages_pushes_nothing(tmp_path):
    root, bare = prepare_release_fixture(tmp_path); assert_origin(root, bare)
    tagged = page_bytes(root)
    git(root, "checkout", "gh-pages")
    for n, body in zip(PAGES, tagged): (root / n).write_bytes(body)
    git(root, "add", *PAGES); git(root, "commit", "-qm", "pages already current")
    git(root, "push", "-q", "origin", "HEAD:refs/heads/gh-pages"); git(root, "checkout", "-q", "main")
    before = remote_tip(bare)
    site_dir = tmp_path / "site-server" / "site"; site_dir.mkdir(parents=True)
    for n in PAGES: (site_dir / n).write_bytes(b"old")
    with LocalSite(tmp_path / "site-server") as url:
        result = publish(root, tagged, url)
    assert result.returncode and "pages unchanged; push skipped" in result.stdout and "stale body" in result.stderr
    assert remote_tip(bare) == before


def test_rollback_restores_the_previous_pages_without_force(tmp_path):
    root, bare = prepare_release_fixture(tmp_path); assert_origin(root, bare)
    old = [remote_page(bare, n) for n in PAGES]
    git(root, "checkout", "gh-pages")
    changed = [body + b" newer public copy" for body in old]
    for n, body in zip(PAGES, changed): (root / n).write_bytes(body)
    git(root, "add", *PAGES); git(root, "commit", "-qm", "newer public copy")
    git(root, "push", "-q", "origin", "HEAD:refs/heads/gh-pages"); git(root, "checkout", "-q", "main")
    before = remote_tip(bare)
    assert invoke(root, "rollback", env=refused_site_env()).returncode and remote_tip(bare) == before
    site_dir = tmp_path / "site-server" / "site"; site_dir.mkdir(parents=True)
    for n, body in zip(PAGES, changed): (site_dir / n).write_bytes(body)
    with LocalSite(tmp_path / "site-server") as url:
        result = invoke(root, "rollback", "--yes", env=site_env(url))
        assert result.returncode and "rollback source commit:" in result.stdout
        assert f"content hash: {pages_hash(old)}" in result.stdout
        assert "stale body" in result.stderr and [remote_page(bare, n) for n in PAGES] == old
        restored_tip = remote_tip(bare)
        subprocess.run(["git", "--git-dir", str(bare), "merge-base", "--is-ancestor", before, restored_tip], check=True)
        # The next rollback restores the content withdrawn by the first; this time follow the remote dynamically.
        dynamic_dir = tmp_path / "dynamic-site"; dynamic_dir.mkdir()
        with LocalSite(tmp_path / "dynamic-site", bare=bare) as dynamic_url:
            second = invoke(root, "rollback", "--yes", env=site_env(dynamic_url))
        assert second.returncode == 0, second.stderr
        assert [remote_page(bare, n) for n in PAGES] == changed

    # Parent missing a language page is refused without pushing.
    root, bare = prepare_release_fixture(tmp_path / "missing-parent"); assert_origin(root, bare)
    git(root, "checkout", "gh-pages"); git(root, "rm", "zh-tw.html"); git(root, "commit", "-qm", "remove Chinese page")
    (root / "zh-tw.html").write_bytes(b"new zh"); git(root, "add", "zh-tw.html"); git(root, "commit", "-qm", "restore Chinese page")
    git(root, "push", "-q", "origin", "HEAD:refs/heads/gh-pages"); git(root, "checkout", "-q", "main")
    before = remote_tip(bare)
    result = invoke(root, "rollback", "--yes", env=refused_site_env())
    assert result.returncode and "zh-tw.html" in result.stderr and remote_tip(bare) == before


def test_preview_prints_the_hash_and_refuses_pages_that_differ_from_head(tmp_path):
    root = scratch(tmp_path); subprocess.run(["git", "init", "-q", str(root)], check=True)
    git(root, "config", "user.name", "Fixture"); git(root, "config", "user.email", "fixture@example.invalid")
    git(root, "add", "CHANGELOG.md", str(PAGE_DIR)); git(root, "commit", "-qm", "fixture")
    version = re.search(r"^## \[v?(\d[^\]]*)\]", (root / "CHANGELOG.md").read_text(), re.M).group(1)
    good = invoke(root, "preview"); assert good.returncode == 0
    assert re.fullmatch(r"[0-9a-f]{64} v" + re.escape(version), good.stdout.strip())
    page = root / PAGE_DIR / "index.html"; page.write_text(page.read_text() + " ")
    bad = invoke(root, "preview"); assert bad.returncode == 1 and "index.html differs from HEAD" in bad.stderr


def changelog_preview(tmp_path, text):
    root = scratch(tmp_path); (root / "CHANGELOG.md").write_text(text)
    assert (root / "CHANGELOG.md").read_text() == text and root.resolve() != ROOT.resolve()
    subprocess.run(["git", "init", "-q", str(root)], check=True)
    git(root, "config", "user.name", "Fixture"); git(root, "config", "user.email", "fixture@example.invalid")
    git(root, "add", "CHANGELOG.md", str(PAGE_DIR)); git(root, "commit", "-qm", "fixture")
    return invoke(root, "preview")


def test_preview_skips_a_bare_unreleased_heading(tmp_path):
    result = changelog_preview(tmp_path, "# Changelog\n\n## [Unreleased]\n\n### Added\n- x\n\n## [1.51.0] - 2026-12-20\n")
    assert result.returncode == 0 and re.search(r"[0-9a-f]{64} v1\.51\.0", result.stdout), result.stderr


def test_preview_still_reads_a_versioned_unreleased_heading(tmp_path):
    result = changelog_preview(tmp_path, "## [Unreleased] — v1.52.0\n\n## [1.51.0] - 2026-12-20\n")
    assert result.returncode == 0 and re.search(r"[0-9a-f]{64} v1\.52\.0", result.stdout), result.stderr


def test_preview_still_refuses_another_heading_without_a_version(tmp_path):
    result = changelog_preview(tmp_path, "## [Unreleased]\n\n## Notes\n\n## [1.51.0] - 2026-12-20\n")
    assert result.returncode == 1 and "first heading has no version" in result.stderr


def test_preview_refuses_a_changelog_with_only_unreleased(tmp_path):
    result = changelog_preview(tmp_path, "## [Unreleased]\n- x\n")
    assert result.returncode == 1 and "no version heading below [Unreleased]" in result.stderr


def test_ci_runs_the_release_check_only_for_pull_requests():
    text = (ROOT / ".github/workflows/ci.yml").read_text(); i = text.index("Agent page release check"); block = text[i:i+220]
    assert "github.event_name == 'pull_request'" in block and "check --release" in block


def test_the_check_needs_no_node():
    assert invoke(ROOT, "check", env={"PATH_MODE": "no-node"}).returncode == 0


def test_the_make_targets_exist_and_test_pytest_is_not_changed():
    text = (ROOT / "Makefile").read_text(); assert "check-agent-page agent-page-preview agent-page-publish" in text
    assert "test-pytest: check-agent-docs\ntest-pytest:" in text
