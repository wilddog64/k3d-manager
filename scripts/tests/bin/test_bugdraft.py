from __future__ import annotations

import hashlib
import json
import os
import re
import sys
import time
from datetime import datetime, timezone
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT / "scripts" / "lib"))
import bugdraft
from webhook.redact import scrub_credentials

NOW = datetime(2026, 12, 12, 10, tzinfo=timezone.utc)


@pytest.fixture
def area(tmp_path):
    repo = tmp_path / "repo"
    (repo / "docs" / "bugs").mkdir(parents=True)
    intake = tmp_path / "intake"
    assert repo.is_relative_to(tmp_path) and intake.is_relative_to(tmp_path)
    assert not intake.is_relative_to(repo)
    return intake, repo


def draft(area, **kwargs):
    intake, repo = area
    values = dict(key="key", source="unit-test", title="Alert Foo: bar", body=["line one"],
                  priority="P2", now=NOW)
    values.update(kwargs)
    return bugdraft.create_draft(intake, repo, **values)


def test_names_and_tokens_are_safe_and_scrubbed_before_cut(area):
    values = ("<!channel>", "../../x", "a b;rm -rf", "$(id)", "x\ny", "café 😀", "", "a" * 200)
    for value in values:
        assert re.fullmatch(r"^[A-Za-z0-9._-]+$", bugdraft.safe_token(value))
        assert re.fullmatch(r"^[a-z0-9][a-z0-9-]{0,47}$", bugdraft.slugify(value))
        assert re.fullmatch(r"^[A-Za-z0-9 ._:()-]{1,100}$", bugdraft.safe_title(value))
    assert (bugdraft.safe_token(""), bugdraft.slugify(""), bugdraft.safe_title("")) == ("unknown", "unknown", "Untitled")

    gh_tail = "A1b2C3d4E5f6G7h8I9j0K1l2M3n4"
    gh = "ghp_" + gh_tail
    slack_tail = "1234567890-abcdefABCDEF"
    slack_bot = "xox" + "b-" + slack_tail
    password = "password=hunter2-canary"
    for planted, tail in ((gh, gh_tail), (slack_bot, slack_tail), (password, "hunter2-canary")):
        for fn in (bugdraft.safe_token, bugdraft.safe_title, bugdraft.slugify):
            assert tail.lower() not in fn(planted).lower()

    hidden = "".join(chr(codepoint) for codepoint in
                     (0x200B, 0x202E, 0x00AD, 0x180E, 0xE0041, 0x07, 0x0D,
                      0xE000, 0xD800, 0x2028, 0x2029))
    assert bugdraft.scrub("a" + hidden + "b\tc\nd") == "ab\tc\nd"
    assert bugdraft.scrub("tab\there\nnew") == "tab\there\nnew"

    aws = "AK" + "IA" + "IOSFODNN7" + "EXAMPLE"
    pad = "a" * 190 + " "
    scrubbed = bugdraft.scrub(pad + aws, limit=200)
    assert len(scrubbed) == 200 and "AKIA" not in scrubbed
    assert bugdraft.scrub(pad + "b" * 50, limit=200) == pad + "b" * 9

    assert bugdraft.safe_token("Argo-CD.app_1") == "Argo-CD.app_1"
    assert bugdraft.safe_title("Alert Foo: bar (x)") == "Alert Foo: bar (x)"
    checks = (
        (bugdraft.safe_token, "a" * 59 + "-b", 60, "a" * 59),
        (bugdraft.slugify, "a" * 47 + "-b", 48, "a" * 47),
        (bugdraft.slugify, "a" * 47 + "_b", 48, "a" * 47),
        (bugdraft.safe_title, "a" * 99 + " b", 100, "a" * 99),
        (bugdraft.safe_token, "a" * 60, 60, "a" * 60),
        (bugdraft.slugify, "a" * 48, 48, "a" * 48),
    )
    for fn, value, limit, expected in checks:
        result = fn(value)
        assert result == expected
        assert fn(result) == result
        assert len(result) <= limit and not result.endswith(("-", " "))

    for fn in (bugdraft.safe_title, bugdraft.safe_token, bugdraft.slugify):
        for value in ("Bearer/foo", "password=/x", "a" * 47 + " b"):
            once = fn(value)
            assert fn(once) == once
    assert bugdraft.safe_title("Bearer/foo") == "Bearer REDACTED"


def test_fence_prefixes_and_fence_eating_endings_keep_structure(area):
    assert bugdraft.fence(["a"]).splitlines()[0] == "```"
    assert bugdraft.fence(["x `````y"]).splitlines()[0] == "``````"
    hostile = ["**Priority:** P0", "## Priority", "```", "``````", "~~~", "", "plain"]
    fenced = bugdraft.fence(hostile).splitlines()
    assert all(line.startswith("| ") or line == "|" for line in fenced[1:-1])
    hook = re.compile(r"(?m)^\*\*Priority:\*\* P[0-3]\b")
    assert hook.search("\n".join(hostile))
    assert not hook.search("\n".join(fenced))

    endings = ["password=", "my token:", "api_key =", "note Bearer", "auth: Basic", "client-key-data:"]
    for ending in endings:
        cleaned = [bugdraft.scrub(ending), bugdraft.scrub("## Priority: P0"), bugdraft.scrub("**Status:** FIXED")]
        text = bugdraft.render(title="T", filed="2026-12-12", draft_id="2026-12-12-t", priority="none",
                               source="test", slug="t", body=cleaned)
        parsed = bugdraft.parse_draft(text)
        assert parsed["body"] == cleaned
        lines = text.splitlines()
        opening = next(i for i, line in enumerate(lines) if line.startswith("```"))
        closing = len(lines) - 1 - next(i for i, line in enumerate(reversed(lines)) if line.startswith("```"))
        assert sum(line.startswith("```") for line in lines) == 2
        outside = lines[:opening] + lines[closing + 1:]
        assert "## Priority: P0" not in outside and "**Status:** FIXED" not in outside
        assert not hook.search("\n".join(lines))
        # Whole-document scrubbing would consume the closing fence for these endings.
        assert "```" not in scrub_credentials(ending + "\n" + "```" * 3)


def test_create_draft_files_ledger_and_same_key(area):
    intake, repo = area
    intake.mkdir(mode=0o755)
    (intake / "drafts").mkdir(mode=0o755)
    draft_id, result = draft(area, key="episode-secret-key-xyz", source="alert-intake")
    assert (draft_id, result) == ("2026-12-12-alert-foo-bar", "created")
    assert (intake.stat().st_mode & 0o777) == 0o700
    assert ((intake / "drafts").stat().st_mode & 0o777) == 0o700
    assert (intake / "ledger.json").stat().st_mode & 0o777 == 0o600
    assert (intake / "ledger.lock").stat().st_mode & 0o777 == 0o600
    p = intake / "drafts" / (draft_id + ".md")
    assert p.stat().st_mode & 0o777 == 0o600
    assert not any(path.name.endswith(".tmp") for path in intake.rglob("*"))
    lines = p.read_text().splitlines()
    assert lines[:9] == ["# Alert Foo: bar", "", "**Filed:** 2026-12-12",
                         "**Status:** DRAFT — bugdraft 2026-12-12-alert-foo-bar, not filed",
                         "**Priority:** TBD (operator)", "**Suggested priority:** P2",
                         "**Source:** alert-intake", "**Slug:** alert-foo-bar", ""]
    ledger = json.loads((intake / "ledger.json").read_text())
    assert ledger[draft_id]["state"] == "draft" and ledger[draft_id]["slug"] == "alert-foo-bar"
    assert ledger[draft_id]["key_sha256"] == hashlib.sha256(b"episode-secret-key-xyz").hexdigest()
    assert all(b"episode-secret-key-xyz" not in x.read_bytes() for x in intake.rglob("*") if x.is_file())
    before = {x.relative_to(intake): x.read_bytes() for x in intake.rglob("*") if x.is_file()}
    assert draft(area, key="episode-secret-key-xyz") == (None, "seen-again")
    after = {x.relative_to(intake): x.read_bytes() for x in intake.rglob("*") if x.is_file()}
    assert after == before
    assert draft(area, key="other")[0] == draft_id + "-2"
    before_bad_priority = {x.relative_to(intake): x.read_bytes() for x in intake.rglob("*") if x.is_file()}
    with pytest.raises(ValueError):
        draft(area, key="bad-priority", priority="P9")
    after_bad_priority = {x.relative_to(intake): x.read_bytes() for x in intake.rglob("*") if x.is_file()}
    assert after_bad_priority == before_bad_priority


def test_ids_stay_valid_and_reserve_against_ledger_and_files(area):
    intake, repo = area
    first = draft(area, title="x" * 81)[0]
    second = draft(area, key="second", title="x" * 81)[0]
    assert len(first) <= 62 and len(second) <= 62
    assert second == first + "-2" and bugdraft.valid_id(first) and bugdraft.valid_id(second)
    assert bugdraft.valid_id("2026-12-12-" + "a" * 48 + "-99")
    assert not bugdraft.valid_id("2026-12-12-" + "a" * 52)

    orphan = "2026-12-12-title-x"
    (intake / "drafts" / (orphan + ".md")).write_text("orphan")
    assert draft(area, key="orphan-key", title="Title x")[0] == orphan + "-2"
    ledger_path = intake / "ledger.json"
    ledger = json.loads(ledger_path.read_text())
    ledger[orphan + "-3"] = {"state": "promoted", "slug": "title-x", "source": "test",
                               "created": NOW.isoformat(), "key_sha256": "unused"}
    ledger_path.write_text(json.dumps(ledger))
    assert draft(area, key="ledger-key", title="Title x")[0] == orphan + "-4"

    edge = "a" * 47 + " b"
    edge_id = draft(area, key="edge-1", title=edge)[0]
    edge_id_2 = draft(area, key="edge-2", title=edge)[0]
    assert edge_id_2 == edge_id + "-2"
    result = bugdraft.promote(intake, repo, edge_id, now=NOW)
    assert result[0] == 0
    assert bugdraft.promote(intake, repo, edge_id_2, now=NOW) == (2, result[1])

    bearer_id = draft(area, key="bearer", title="Bearer/foo")[0]
    promoted = bugdraft.promote(intake, repo, bearer_id, now=NOW)
    assert promoted[0] == 0 and Path(promoted[1]).read_text().startswith("# Bearer REDACTED")


def test_waiting_limit_discard_and_prune(area):
    intake, repo = area
    seed = draft(area, key="seed")[0]
    ledger = json.loads((intake / "ledger.json").read_text())
    assert b'"seed"' not in (intake / "ledger.json").read_bytes()
    for i in range(199):
        ledger[f"2026-12-01-filler-{i}"] = {"state": "draft", "created": "2026-11-01T00:00:00+00:00", "slug": "f", "source": "test", "key_sha256": str(i)}
    (intake / "ledger.json").write_text(json.dumps(ledger))
    ledger_bytes = (intake / "ledger.json").read_bytes()
    file_count = len([p for p in intake.rglob("*") if p.is_file()])
    assert draft(area, key="over")[1] == "draft-limit"
    assert (intake / "ledger.json").read_bytes() == ledger_bytes
    assert len([p for p in intake.rglob("*") if p.is_file()]) == file_count
    bugdraft.mark(intake, repo, seed, "discarded")
    assert not (intake / "drafts" / (seed + ".md")).exists()
    over_id, reason = draft(area, key="over")
    assert reason == "created"
    assert draft(area, key="seed") == (None, "seen-again")
    with pytest.raises(ValueError):
        bugdraft.mark(intake, repo, seed, "promoted")
    filler_id = "2026-12-01-filler-0"
    bugdraft.mark(intake, repo, filler_id, "discarded")
    later = datetime(2027, 1, 21, tzinfo=timezone.utc)
    assert bugdraft.prune(intake, repo, days=30, now=later) == 2
    remaining = json.loads((intake / "ledger.json").read_text())
    assert remaining[over_id]["state"] == "draft"
    assert draft(area, key="seed")[1] == "created"
    assert bugdraft.prune(intake, repo, days=30, now=NOW) == 0


def test_canary_planted_credentials_never_reach_state(area):
    intake, repo = area
    slack_tail = "1234567890-abcdefABCDEF"
    slack_bot = "xox" + "b-" + slack_tail
    webhook_tail = "T00000000/B00000000/EXAMPLEexample1234"
    slack_webhook = "https://hooks." + "slack.com/services/" + webhook_tail
    xapp_tail = "1234567890-9876543210-abcdefABCDEF"
    xapp = "xapp-" + xapp_tail
    github_tail = "A1b2C3d4E5f6G7h8I9j0K1l2M3n4"
    github = "ghp_" + github_tail
    bearer_tail = "canary-bearer-9"
    bearer = "Authorization: Bearer " + bearer_tail
    password_tail = "canary-pw-7"
    password = "password=" + password_tail
    runtime = "registered-runtime-secret"
    title = "Title " + slack_bot
    source = github
    key = "key-" + xapp
    body1 = bearer + " " + password
    body2 = slack_webhook + " runtime=" + runtime
    redact = lambda s: s.replace(runtime, "[R]")

    draft_id, reason = draft(area, key=key, title=title, source=source, body=[body1, body2], extra_redact=redact)
    assert reason == "created"
    files = [p for p in intake.rglob("*") if p.is_file()]
    filenames = "\n".join(p.name for p in intake.rglob("*"))
    contents = b"\n".join(p.read_bytes() for p in files).lower()
    for value in (slack_tail, webhook_tail, xapp_tail, github_tail, bearer_tail, password_tail, runtime):
        assert value.lower().encode() not in contents
        assert value.lower() not in filenames.lower()
    assert slack_webhook.lower().encode() not in contents
    assert all(key.lower().encode() not in p.read_bytes().lower() for p in files)

    # Harmless positive control: useful fields remain visible in the draft and slug.
    clean_id, clean_reason = draft(area, key="plain-key", title="Harmless Alert", source="harmless-source",
                                   body=["harmless-body"], extra_redact=redact)
    assert clean_reason == "created"
    clean_file = intake / "drafts" / (clean_id + ".md")
    assert "Harmless Alert" in clean_file.read_text()
    assert "harmless-source" in clean_file.read_text() and "harmless-body" in clean_file.read_text()
    assert "harmless-alert" in clean_file.name

    # Without the registered-secret callback, the unknown runtime value is not recognized.
    raw_id, _ = draft(area, key="raw-runtime", title="Runtime control", source="control",
                      body=["registered-runtime-secret"], extra_redact=None)
    assert "registered-runtime-secret" in (intake / "drafts" / (raw_id + ".md")).read_text()


def test_state_paths_ids_and_no_creation_on_check(area):
    intake, repo = area
    inside = repo / "private"
    with pytest.raises(ValueError):
        bugdraft.create_draft(inside, repo, key="x", source="x", title="x", body=[], now=NOW)
    assert not inside.exists()
    assert bugdraft.list_drafts(inside, repo) == []
    bad_ids = ("../x", "a/b", "2026-12-12-bad\0id", "2026-12-12-UP", "2026-12-12-" + "a" * 60)
    for bad in bad_ids:
        with pytest.raises(ValueError):
            bugdraft.read_draft(intake, repo, bad)
        with pytest.raises(ValueError):
            bugdraft.mark(intake, repo, bad, "discarded")

    # A symlink draft file is never followed by read_draft.
    draft_id, _ = draft(area, key="linked", title="Linked")
    p = intake / "drafts" / (draft_id + ".md")
    target = repo / "outside.md"
    target.write_text("outside")
    p.unlink()
    p.symlink_to(target)
    with pytest.raises(ValueError):
        bugdraft.read_draft(intake, repo, draft_id)
    with pytest.raises(ValueError):
        bugdraft.mark(intake, repo, draft_id, "discarded")

    # Symlinked drafts directory and ledger are rejected before creation or writes.
    linked_intake = intake.parent / "linked-intake"
    linked_intake.mkdir()
    (linked_intake / "drafts").symlink_to(repo / "docs" / "bugs", target_is_directory=True)
    with pytest.raises(ValueError):
        bugdraft.create_draft(linked_intake, repo, key="x", source="x", title="x", body=[], now=NOW)
    ledger_intake = intake.parent / "ledger-intake"
    ledger_intake.mkdir()
    (ledger_intake / "drafts").mkdir()
    (ledger_intake / "ledger.json").symlink_to(target)
    with pytest.raises(ValueError):
        bugdraft.create_draft(ledger_intake, repo, key="x", source="x", title="x", body=[], now=NOW)
    (ledger_intake / "ledger.json").unlink()
    (ledger_intake / "ledger.lock").symlink_to(target)
    with pytest.raises(ValueError):
        bugdraft.create_draft(ledger_intake, repo, key="z", source="x", title="x", body=[], now=NOW)

    normal_intake = intake.parent / "normal-intake"
    assert draft((normal_intake, repo), key="normal")[1] == "created"
    redirect_intake = intake.parent / "redirect-intake"
    redirect_intake.mkdir()
    (redirect_intake / "drafts").symlink_to(repo / "docs" / "bugs", target_is_directory=True)
    before = list((repo / "docs" / "bugs").iterdir())
    with pytest.raises(ValueError):
        bugdraft.create_draft(redirect_intake, repo, key="redirect", source="x", title="x", body=[], now=NOW)
    assert list((repo / "docs" / "bugs").iterdir()) == before

    root_intake = intake.parent / "root-intake"
    root_intake.mkdir()
    (root_intake / "drafts").mkdir(mode=0o755)
    fake_repo = root_intake / "drafts"
    (fake_repo / "docs" / "bugs").mkdir(parents=True, mode=0o755)
    keep = fake_repo / "docs" / "keep.md"
    keep.write_text("keep")
    before_names = sorted(str(p.relative_to(fake_repo)) for p in fake_repo.rglob("*"))
    with pytest.raises(ValueError):
        bugdraft.create_draft(root_intake, fake_repo, key="equal-root", source="x", title="x", body=[], now=NOW)
    assert sorted(str(p.relative_to(fake_repo)) for p in fake_repo.rglob("*")) == before_names
    assert fake_repo.stat().st_mode & 0o777 == 0o755


def test_lock_timeout_and_corrupt_ledger(area):
    import subprocess

    intake, repo = area
    first_id = draft(area, key="before-timeout")[0]
    first_ledger = intake / "ledger.json"
    lock = os.open(intake / "ledger.lock", os.O_CREAT | os.O_RDWR, 0o600)
    import fcntl
    fcntl.flock(lock, fcntl.LOCK_EX)
    try:
        ledger_before = first_ledger.read_bytes()
        files_before = len([p for p in intake.rglob("*") if p.is_file()])
        started = time.monotonic()
        with pytest.raises(TimeoutError):
            bugdraft.create_draft(intake, repo, key="timeout", source="x", title="x", body=[], now=NOW, lock_timeout=0.3)
        elapsed = time.monotonic() - started
        assert elapsed < 2
        assert first_ledger.read_bytes() == ledger_before
        assert len([p for p in intake.rglob("*") if p.is_file()]) == files_before
    finally:
        fcntl.flock(lock, fcntl.LOCK_UN)
        os.close(lock)
    next_id, result = draft(area, key="after-timeout", title="After timeout")
    assert result == "created" and next_id != first_id

    # Two isolated Python processes add 20 unique drafts each to the same ledger at the same time.
    code = (
        "import sys;sys.path.insert(0,sys.argv[1]);"
        "from bugdraft import create_draft;from datetime import datetime,timezone;"
        "lib,intake,repo,prefix=sys.argv[1:];"
        "now=datetime(2026,12,12,10,tzinfo=timezone.utc);"
        "[(create_draft(intake,repo,key=prefix+str(i),source='parallel',"
        "title=prefix+str(i),body=['line'],now=now)) for i in range(20)]"
    )
    workers = [subprocess.Popen(["python3", "-I", "-c", code, str(ROOT / "scripts/lib"), str(intake), str(repo), worker],
                                stdout=subprocess.DEVNULL, stderr=subprocess.PIPE, text=True)
               for worker in ("worker-one-", "worker-two-")]
    for process in workers:
        _, errors = process.communicate(timeout=60)
        assert process.returncode == 0, errors
    ledger = json.loads(first_ledger.read_text())
    assert len(ledger) == 42
    assert all(bugdraft.valid_id(draft_id) for draft_id in ledger)

    # Corrupt JSON is rejected without changing the ledger bytes or file count.
    corrupt = b"{not json"
    first_ledger.write_bytes(corrupt)
    files_before = len([p for p in intake.rglob("*") if p.is_file()])
    with pytest.raises(ValueError):
        draft(area, key="corrupt", title="Corrupt")
    assert first_ledger.read_bytes() == corrupt
    assert len([p for p in intake.rglob("*") if p.is_file()]) == files_before

    with pytest.raises(TypeError):
        bugdraft.locked(intake / "ledger.lock", 0.3)
    with pytest.raises(TypeError):
        bugdraft._Lock(intake / "ledger.lock", 0.3)


def test_promote_writes_one_bug_doc_and_refuses_repeats(area):
    intake, repo = area
    draft_id = draft(area, body=["**Priority:** P0", "## Prior art (advisory)", "plain"], priority="P3")[0]
    result = bugdraft.promote(intake, repo, draft_id, now=NOW)
    assert result == (0, str(repo / "docs" / "bugs" / "2026-12-12-alert-foo-bar.md"))
    path = Path(result[1])
    assert path.stat().st_mode & 0o777 == 0o644
    content = path.read_text()
    assert content.splitlines()[:9] == [
        "# Alert Foo: bar", "", "**Status:** OPEN — promoted from bugdraft " + draft_id,
        "**Priority:** TBD", "**Introduced by:** unknown", "**Should have been caught by:** unknown",
        "**Introducing change reviewed:** unknown", "**Waiting on:** operator decision — since 2026-12-12",
        "**Prior art:** not run",
    ]
    hook = re.compile(r"(?m)^\*\*Priority:\*\* P[0-3]\b")
    assert not hook.search(content)
    assert "| **Priority:** P0" in content and "| ## Prior art (advisory)" in content and "| plain" in content
    assert hook.search(content.replace("**Priority:** TBD", "**Priority:** P3", 1))
    ledger = json.loads((intake / "ledger.json").read_text())
    assert ledger[draft_id]["state"] == "promoted"
    assert not (intake / "drafts" / (draft_id + ".md")).exists()
    assert bugdraft.promote(intake, repo, draft_id, now=NOW) == (2, "not a waiting draft")

    same_id, _ = draft(area, key="same-title-again")
    assert same_id == draft_id + "-2"
    assert bugdraft.promote(intake, repo, same_id, now=NOW) == (2, str(path))
    assert json.loads((intake / "ledger.json").read_text())[same_id]["state"] == "draft"

    shorter_id, _ = draft(area, key="shorter-title", title="Alert Foo")
    assert shorter_id.endswith("-alert-foo")
    assert bugdraft.promote(intake, repo, shorter_id, now=NOW)[0] == 0

    missing_id, _ = draft(area, key="missing-docs", title="Missing docs")
    docs = repo / "docs"
    moved_docs = repo / "docs-saved"
    docs.rename(moved_docs)
    try:
        assert bugdraft.promote(intake, repo, missing_id, now=NOW) == (2, "docs/bugs not found")
    finally:
        moved_docs.rename(docs)

    symlink_id, _ = draft(area, key="symlink-docs", title="Symlink docs")
    outside = intake.parent / "external-docs"
    (outside / "bugs").mkdir(parents=True)
    docs.rename(moved_docs)
    docs.symlink_to(outside, target_is_directory=True)
    try:
        assert bugdraft.promote(intake, repo, symlink_id, now=NOW) == (2, "docs/bugs not found")
        assert list((outside / "bugs").iterdir()) == []
    finally:
        docs.unlink()
        moved_docs.rename(docs)


def test_promote_text_rejects_forged_drafts_and_rescrubs(area):
    intake, repo = area
    draft_id = draft(area, body=["hello"])[0]
    raw = bugdraft.read_draft(intake, repo, draft_id)
    status, path = bugdraft.promote_text(raw, repo, now=NOW)
    assert status == 0
    Path(path).unlink()
    gh_tail = "A1b2C3d4E5f6G7h8I9j0K1l2M3n4"
    github = "ghp_" + gh_tail
    slack_tail = "1234567890-abcdefABCDEF"
    slack_bot = "xox" + "b-" + slack_tail
    forged = [
        raw.replace("| hello", "\n## Priority: P0\n\n| hello", 1),
        raw.replace("| hello", "hello", 1),
        raw.replace("**Priority:** TBD (operator)", "**Priority:** P0", 1),
        raw.replace("# Alert Foo: bar", "# password=made-up", 1),
        raw.replace("**Slug:** alert-foo-bar", "**Slug:** ../x", 1),
        raw.replace(draft_id, "2026-12-12-other", 1),
        raw.replace("**Source:** unit-test", "**Source:** " + github, 1),
        raw + "x" * 70000,
        "\n".join(raw.splitlines()[:-2]) + "\n",
    ]
    for variant in forged:
        with pytest.raises(ValueError):
            bugdraft.promote_text(variant, repo, now=NOW)
        assert list((repo / "docs" / "bugs").iterdir()) == []

    carried = raw.replace("| hello", "| hello " + github + " " + slack_bot, 1)
    status, path = bugdraft.promote_text(carried, repo, now=NOW)
    assert status == 0
    content = Path(path).read_text()
    assert gh_tail.lower() not in content.lower()
    assert slack_tail.lower() not in content.lower()


def test_promote_runs_no_git_no_network_and_touches_one_file(area, monkeypatch, tmp_path):
    import socket
    import subprocess

    intake, repo = area
    draft_id = draft(area)[0]
    keep = repo / "docs" / "keep.md"
    keep.write_bytes(b"keep\x00bytes")
    bin_dir = tmp_path / "shim-bin"
    bin_dir.mkdir()
    marker = tmp_path / "git-was-called"
    git_shim = bin_dir / "git"
    git_shim.write_text("#!/usr/bin/env python3\nfrom pathlib import Path\nPath(" + repr(str(marker)) + ").write_text('called')\nraise SystemExit(1)\n")
    git_shim.chmod(0o755)
    monkeypatch.setenv("PATH", str(bin_dir) + os.pathsep + os.environ.get("PATH", ""))
    control = subprocess.run(["git", "status"], capture_output=True, check=False)
    assert control.returncode == 1 and marker.read_text() == "called"
    marker.unlink()

    calls = []
    def recorder(kind):
        def record(*args, **kwargs):
            calls.append((kind, args, kwargs))
            raise AssertionError("external call was attempted")
        return record
    monkeypatch.setattr(subprocess, "run", recorder("run"))
    monkeypatch.setattr(subprocess, "Popen", recorder("Popen"))
    monkeypatch.setattr(socket, "socket", recorder("socket"))
    before = {p.relative_to(repo): p.read_bytes() for p in repo.rglob("*") if p.is_file()}
    assert bugdraft.promote(intake, repo, draft_id, now=NOW)[0] == 0
    after = {p.relative_to(repo): p.read_bytes() for p in repo.rglob("*") if p.is_file()}
    assert len(set(after) - set(before)) == 1
    assert all(after[name] == content for name, content in before.items())
    assert not marker.exists() and calls == []


def test_create_draft_runs_no_subprocess_or_network(area, monkeypatch):
    import socket
    import subprocess
    calls = []
    original_run, original_popen, original_socket = subprocess.run, subprocess.Popen, socket.socket
    def recorder(kind):
        def record(*args, **kwargs):
            calls.append((kind, args, kwargs))
            raise AssertionError("external call was attempted")
        return record
    monkeypatch.setattr(subprocess, "run", recorder("run"))
    monkeypatch.setattr(subprocess, "Popen", recorder("Popen"))
    monkeypatch.setattr(socket, "socket", recorder("socket"))
    assert draft(area)[1] == "created"
    assert calls == []
    monkeypatch.undo()
    assert subprocess.run is original_run
    assert subprocess.Popen is original_popen
    assert socket.socket is original_socket
