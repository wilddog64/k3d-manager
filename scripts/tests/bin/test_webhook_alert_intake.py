"""Offline tests for alert episode tracking and private bug drafts."""

import fcntl
import hashlib
import json
import os
import re
import socket
import subprocess
import sys
import time
from datetime import datetime, timedelta, timezone
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT / "scripts/lib"))
from webhook import alert_intake as intake
import bugdraft

NOW = datetime(2026, 12, 12, 10, tzinfo=timezone.utc)
CAPTURE = ROOT / "scripts/tests/fixtures/webhook/alertmanager-analyze-batch.json"


def ts(minutes_ago, now=NOW):
    return (now - timedelta(minutes=minutes_ago)).strftime("%Y-%m-%dT%H:%M:%S.117Z")


def alert(minutes_ago=0, fingerprint="0123456789abcdef", now=NOW):
    # Captured Alertmanager payload from the hub, read-only on 2026-11-06.
    with CAPTURE.open(encoding="utf-8") as handle:
        value = json.load(handle)["alerts"][0].copy()
    value["labels"] = dict(value["labels"])
    value["labels"].pop("tier", None)
    value["startsAt"] = ts(minutes_ago, now)
    value["fingerprint"] = fingerprint
    return value


def state_paths(tmp_path):
    intake_dir = tmp_path / "intake"
    repo = tmp_path / "fake-repo"
    (repo / "docs/bugs").mkdir(parents=True)
    assert intake_dir.is_relative_to(tmp_path)
    assert not intake_dir.is_relative_to(repo)
    assert not (repo / "scripts").exists()
    assert not intake_dir.exists()
    return intake_dir, repo


@pytest.fixture(autouse=True)
def scratch_home(monkeypatch, tmp_path):
    home = tmp_path / "scratch-home"
    home.mkdir()
    monkeypatch.setenv("HOME", str(home))
    yield home
    assert not (home / ".local/share/k3d-manager/intake").exists()


def run_alert(a, intake_dir, repo, now=NOW, *, env=None, extra_redact=None,
              diagnostics="pods ok", diagnosis="analysis ok", **kwargs):
    assert intake_dir.is_relative_to(intake_dir.parent)
    return intake.intake_alert(a, diagnostics, diagnosis, intake_dir=intake_dir,
                               repo_root=repo, now=now, env={} if env is None else env,
                               extra_redact=extra_redact, **kwargs)


def episode_data(path):
    return json.loads(path.read_text(encoding="utf-8"))


def test_time_identity_and_exclusion_rules(tmp_path):
    d, repo = state_paths(tmp_path)
    assert intake.parse_time("2026-10-30T22:42:54.117Z") == datetime(2026, 10, 30, 22, 42, 54, 117000, timezone.utc)
    assert intake.parse_time("2026-10-30T22:42:54Z") == datetime(2026, 10, 30, 22, 42, 54, tzinfo=timezone.utc)
    assert intake.parse_time("2026-10-31T00:42:54+02:00") == datetime(2026, 10, 30, 22, 42, 54, tzinfo=timezone.utc)
    assert intake.parse_time("2026-10-30T20:42:54-02:00") == datetime(2026, 10, 30, 22, 42, 54, tzinfo=timezone.utc)
    assert intake.parse_time("1999-12-31T23:59:59Z") is None
    assert intake.parse_time("2000-01-01T00:00:00Z") == datetime(2000, 1, 1, tzinfo=timezone.utc)
    expected = "2026-10-30T22:42:54.117000Z"
    assert intake.canon(intake.parse_time("2026-10-30T22:42:54.117Z")) == expected
    assert intake.canon(intake.parse_time("2026-10-31T00:42:54.117+02:00")) == expected
    for value in ("0001-01-01T00:00:00Z", "", None, 12345, "yesterday", "2026-12-12T10:06:00Z"):
        assert intake.parse_time(value, NOW) is None
    assert intake.parse_time("2026-12-12T10:04:00Z", NOW) == NOW + timedelta(minutes=4)
    assert intake.parse_time("2026-12-12T10:05:00Z", NOW) == NOW + timedelta(minutes=5)
    base = alert(60)
    ident = intake.identity(base)
    assert ident == hashlib.sha256(b"alert-identity:0123456789abcdef").hexdigest()
    assert re.fullmatch(r"[0-9a-f]{64}", ident)
    assert "0123456789abcdef" not in ident
    no_fingerprint = dict(base)
    no_fingerprint.pop("fingerprint")
    reordered = dict(no_fingerprint, labels=dict(reversed(list(no_fingerprint["labels"].items()))))
    assert intake.identity(no_fingerprint) == intake.identity(reordered)
    different = dict(no_fingerprint, labels={**no_fingerprint["labels"], "other": "label"})
    assert intake.identity(no_fingerprint) != intake.identity(different)
    invalid_fingerprint = dict(no_fingerprint, fingerprint="../x")
    assert intake.identity(invalid_fingerprint) == intake.identity(no_fingerprint)
    assert intake.identity(dict(no_fingerprint, labels="no")) is None
    assert intake.identity(dict(no_fingerprint, labels={})) is None

    assert intake.excluded(base) is None
    exclusions = (
        ("tier", "upstream"), ("remediation", "cve-auto-patch"),
        ("alertname", "Watchdog"), ("alertname", "InfoInhibitor"),
        ("severity", "none"), ("severity", "info"),
    )
    for key, value in exclusions:
        candidate = dict(base, labels=dict(base["labels"]))
        candidate["labels"][key] = value
        assert intake.excluded(candidate) is not None
        assert intake.excluded(base) is None
    resolved = dict(base, status="resolved")
    assert intake.excluded(resolved) is not None and intake.excluded(base) is None
    non_dict_labels = dict(base, labels="no")
    assert intake.excluded(non_dict_labels) is not None and intake.excluded(base) is None
    remediation_none = dict(base, labels={**base["labels"], "remediation": "none"})
    missing_remediation = dict(base, labels={k: v for k, v in base["labels"].items() if k != "remediation"})
    assert intake.excluded(remediation_none) is None
    assert intake.excluded(missing_remediation) is None
    assert not d.exists()

    assert intake.canon(intake.parse_time("2026-10-30T22:42:54.1234567Z")) == intake.canon(intake.parse_time("2026-10-30T22:42:54.1234569Z"))
    assert intake.canon(intake.parse_time("2026-10-30T22:42:54.123456Z")) != intake.canon(intake.parse_time("2026-10-30T22:42:54.123457Z"))
    assert intake.canon(intake.parse_time("2026-10-30T22:42:54.117Z")) != intake.canon(intake.parse_time("2026-10-30T22:42:54.118Z"))


def test_settings_bounds_and_eligibility_rules():
    assert intake.settings({}) == (False, 30, 3)
    for value in ("abc", "", "0", "-5", "1.5"):
        assert intake.settings({"K3DM_INTAKE_MIN_FIRING_MINUTES": value}) == (False, 30, 3)
    assert intake.settings({"K3DM_INTAKE_MIN_FIRING_MINUTES": "60"}) == (False, 60, 3)
    for value in ("1", "21", "x"):
        assert intake.settings({"K3DM_INTAKE_REPEAT_EPISODES": value}) == (False, 30, 3)
    assert intake.settings({"K3DM_INTAKE_REPEAT_EPISODES": "2"}) == (False, 30, 2)
    assert intake.settings({"K3DM_INTAKE_REPEAT_EPISODES": "20"}) == (False, 30, 20)
    assert intake.settings({"K3DM_INTAKE_DISABLED": "1"}) == (True, 30, 3)
    for value in ("0", "", "true"):
        assert intake.settings({"K3DM_INTAKE_DISABLED": value}) == (False, 30, 3)
    assert intake.eligible(NOW - timedelta(minutes=30), 1, NOW, 30, 3) == (True, "firing-long")
    assert intake.eligible(NOW - timedelta(minutes=29, seconds=59), 1, NOW, 30, 3) == (False, "not-yet")
    assert intake.eligible(NOW - timedelta(minutes=30, seconds=1), 1, NOW, 30, 3) == (True, "firing-long")
    assert intake.eligible(NOW, 2, NOW, 30, 3) == (False, "not-yet")
    assert intake.eligible(NOW, 3, NOW, 30, 3) == (True, "recurring")
    assert intake.eligible(NOW, 2, NOW, 30, 2) == (True, "recurring")


def test_episode_store_holds_digests_orders_by_touch_and_survives_bad_input(tmp_path, monkeypatch):
    d, repo = state_paths(tmp_path)
    fingerprint = "deadbeefdeadbeef"
    ident = intake.identity(alert(5, fingerprint))
    start = NOW - timedelta(minutes=5)
    assert intake.record_start(d, repo, ident, start, NOW) == 1
    first = episode_data(d / "episodes.json")
    assert first == {ident: {"touched": intake.canon(NOW), "starts": [intake.canon(start)]}}
    assert intake.record_start(d, repo, ident, start, NOW) == 1
    assert intake.record_start(d, repo, ident, start + timedelta(milliseconds=500), NOW) == 2
    assert intake.record_start(d, repo, ident, start + timedelta(seconds=1), NOW) == 3
    contents = (d / "episodes.json").read_bytes()
    assert (d / "episodes.json").stat().st_mode & 0o777 == 0o600
    assert d.stat().st_mode & 0o777 == 0o700
    assert fingerprint.encode() not in contents and ident.encode() in contents
    assert not list(d.glob("*.tmp"))

    old_start = NOW - timedelta(days=8)
    before_old = episode_data(d / "episodes.json")
    assert intake.record_start(d, repo, ident, old_start, NOW) == 3
    after_old = episode_data(d / "episodes.json")
    assert after_old == before_old

    edge_dir = d / "edge"
    edge = "edge-id"
    first_start = NOW - timedelta(minutes=5)
    assert intake.record_start(edge_dir, repo, edge, first_start, NOW) == 1
    edge_now = NOW + timedelta(days=7) - timedelta(minutes=5)
    second_start = NOW - timedelta(minutes=4)
    assert intake.record_start(edge_dir, repo, edge, second_start, edge_now) == 2
    assert intake.record_start(edge_dir, repo, edge, second_start, edge_now + timedelta(seconds=1)) == 1
    assert episode_data(edge_dir / "episodes.json")[edge]["starts"] == [intake.canon(second_start)]

    cap_dir = d / "cap"
    monkeypatch.setattr(intake, "MAX_STARTS", 3)
    starts = [NOW - timedelta(minutes=n) for n in (5, 4, 3, 2, 1)]
    for index, value in enumerate(starts):
        count = intake.record_start(cap_dir, repo, "capped", value, NOW + timedelta(seconds=index))
    cap_values = episode_data(cap_dir / "episodes.json")["capped"]["starts"]
    assert count == 3
    assert cap_values == [intake.canon(value) for value in starts[-3:]]

    monkeypatch.setattr(intake, "MAX_STARTS", 20)
    newest_dir = d / "newest-20"
    many_starts = [NOW - timedelta(minutes=n) for n in range(30, 8, -1)]
    for index, value in enumerate(many_starts):
        newest_count = intake.record_start(newest_dir, repo, "newest", value, NOW + timedelta(seconds=index))
    newest_values = episode_data(newest_dir / "episodes.json")["newest"]["starts"]
    assert newest_count == 20
    assert newest_values == [intake.canon(value) for value in many_starts[-20:]]

    monkeypatch.setattr(intake, "MAX_IDENTITIES", 2)
    id_dir = d / "identities"
    for index, key in enumerate(("a", "b", "a", "c")):
        intake.record_start(id_dir, repo, key, NOW - timedelta(minutes=1), NOW + timedelta(seconds=index))
    assert episode_data(id_dir / "episodes.json").keys() == {"a", "c"}

    bad_dir = d / "bad"
    assert intake.record_start(bad_dir, repo, "bad", start, NOW) == 1
    bad_file = bad_dir / "episodes.json"
    bad_file.write_text("{bad")
    before_bad = bad_file.read_bytes()
    with pytest.raises(ValueError):
        intake.record_start(bad_dir, repo, "bad", start, NOW)
    assert bad_file.read_bytes() == before_bad

    inside_repo = repo / "intake"
    with pytest.raises(ValueError):
        intake.record_start(inside_repo, repo, "unsafe", start, NOW)
    assert not inside_repo.exists()

    for target_name in ("episodes.json", "episodes.lock"):
        link_dir = d / ("link-" + target_name)
        link_dir.mkdir()
        target = tmp_path / ("target-" + target_name)
        target.write_text("{}")
        (link_dir / target_name).symlink_to(target)
        before_target = target.read_bytes()
        with pytest.raises(ValueError):
            intake.record_start(link_dir, repo, "link", start, NOW)
        assert target.read_bytes() == before_target
        if target_name == "episodes.json":
            assert before_target == b"{}"
            (link_dir / target_name).unlink()
            assert intake.record_start(link_dir, repo, "link", start, NOW) == 1
        else:
            (link_dir / target_name).unlink()
            assert intake.record_start(link_dir, repo, "link", start, NOW) == 1

    open_dir = d / "open-folder"
    open_dir.mkdir()
    open_dir.chmod(0o755)
    (open_dir / "episodes.lock").symlink_to(tmp_path / "elsewhere")
    with pytest.raises(ValueError):
        intake.record_start(open_dir, repo, "open", start, NOW)
    assert open_dir.stat().st_mode & 0o777 == 0o755, "a refused folder is left as it was"
    assert not (tmp_path / "elsewhere").exists()
    (open_dir / "episodes.lock").unlink()
    assert intake.record_start(open_dir, repo, "open", start, NOW) == 1
    assert open_dir.stat().st_mode & 0o777 == 0o700

    real_chmod = os.chmod
    for target_name in ("episodes.json", "episodes.lock"):
        late_dir = d / ("late-" + target_name)

        def chmod_then_link(path, mode, _dir=late_dir, _name=target_name):
            real_chmod(path, mode)
            (_dir / _name).symlink_to(tmp_path / ("late-target-" + _name))

        with monkeypatch.context() as patch:
            patch.setattr(intake.os, "chmod", chmod_then_link)
            with pytest.raises(ValueError, match="symlinked episode state"):
                intake.record_start(late_dir, repo, "late", start, NOW)
        assert (late_dir / target_name).is_symlink()
        assert not (tmp_path / ("late-target-" + target_name)).exists()

    lock_dir = d / "locked"
    assert intake.record_start(lock_dir, repo, "locked", start, NOW) == 1
    lock_file = lock_dir / "episodes.lock"
    state_file = lock_dir / "episodes.json"
    before_lock_timeout = state_file.read_bytes()
    fd = os.open(lock_file, os.O_RDWR)
    fcntl.flock(fd, fcntl.LOCK_EX | fcntl.LOCK_NB)
    try:
        began = time.monotonic()
        with pytest.raises(TimeoutError):
            intake.record_start(lock_dir, repo, "locked", start + timedelta(seconds=1), NOW,
                                lock_timeout=0.3)
        assert time.monotonic() - began < 2
        assert state_file.read_bytes() == before_lock_timeout
    finally:
        fcntl.flock(fd, fcntl.LOCK_UN)
        os.close(fd)


def test_one_draft_per_alert_across_duration_and_recurrence(tmp_path):
    d, repo = state_paths(tmp_path)
    first = alert(29)
    assert run_alert(first, d, repo) == intake.IntakeResult("", "not-yet")
    assert sorted(p.name for p in d.iterdir()) == ["episodes.json", "episodes.lock"]
    assert not (d / "drafts").exists()
    now = NOW + timedelta(minutes=2)
    created = run_alert(first, d, repo, now)
    assert created.reason == "created"
    created_body = bugdraft.parse_draft(next((d / "drafts").glob("*.md")).read_text(encoding="utf-8"))["body"]
    assert "minutes firing: 30" in created_body and "distinct starts in 7 days: 1" in created_body
    assert re.fullmatch(r"📝 bug draft [0-9]{4}-[0-9]{2}-[0-9]{2}-[a-z0-9-]+ — bin/k3dm-bugdraft show [0-9a-z-]+", created.note)
    assert run_alert(first, d, repo, now + timedelta(minutes=30)) == intake.IntakeResult("", "seen-again")
    fp1 = first["fingerprint"]
    for minutes in (40, 41, 42):
        recurring = alert(minutes, fp1, now=NOW + timedelta(minutes=62))
        assert run_alert(recurring, d, repo, NOW + timedelta(minutes=62)).reason == "seen-again"
    assert len(list((d / "drafts").glob("*.md"))) == 1

    recurring_fp = "aaaaaaaaaaaaaaaa"
    reasons = []
    recurring_created = None
    for offset in (3, 2, 1):
        candidate = alert(offset, recurring_fp)
        outcome = run_alert(candidate, d, repo)
        reasons.append(outcome.reason)
        if offset == 1:
            recurring_created = outcome
    assert reasons == ["not-yet", "not-yet", "created"]
    recurring_id = recurring_created.note.split()[3]
    recurring_draft = bugdraft.parse_draft((d / "drafts" / f"{recurring_id}.md").read_text())
    assert "reason: recurring" in recurring_draft["body"]
    later = alert(1, recurring_fp, now=NOW + timedelta(minutes=1))
    assert run_alert(later, d, repo, NOW + timedelta(minutes=1)) == intake.IntakeResult("", "seen-again")
    recurring_first = alert(1, recurring_fp, now=NOW)
    assert run_alert(recurring_first, d, repo, NOW + timedelta(minutes=45)) == intake.IntakeResult("", "seen-again")
    assert run_alert(recurring_first, d, repo, NOW + timedelta(minutes=31)) == intake.IntakeResult("", "seen-again")
    assert len(list((d / "drafts").glob("*.md"))) == 2

    third = alert(120, "bbbbbbbbbbbbbbbb")
    assert run_alert(third, d, repo).reason == "created"
    assert len(list((d / "drafts").glob("*.md"))) == 3


def _all_state_text(root, note):
    paths = list(root.rglob("*"))
    names = "\n".join(path.name for path in paths)
    contents = "\n".join(path.read_bytes().decode("utf-8", "replace") for path in paths if path.is_file())
    return names, contents, note, paths


def _assert_canaries_absent(root, note, canaries):
    names, contents, note, paths = _all_state_text(root, note)
    combined = names + contents + note
    for value in canaries:
        assert value not in combined
        assert value.lower() not in combined.lower()
    assert all(re.fullmatch(r"[A-Za-z0-9._-]+", path.name) for path in paths)
    return contents


def test_hostile_and_canary_text_never_reach_state_or_note(tmp_path):
    d, repo = state_paths(tmp_path)
    bot_token = "xox" + "b-123-456-" + "AbCdEfGhIjKlMnOp"
    slack_url = "https://hooks." + "slack.com/services/T000/B000/" + "AbCdEfGhIjKlMnOp"
    app_token = "xapp-" + "1-2-" + "1234567890-" + "AbCdEfGhIjKlMnOp"
    github_token = "ghp_" + "AbCdEfGhIjKlMnOpQrStUvWxYz0123456789abcd"
    bearer_tail = "canary-bearer-9"
    password_tail = "canary-pw-7"
    runtime_secret = "registered-runtime-secret"
    fingerprint = "deadbeefcafe0123"
    extra_redact = lambda value: value.replace(runtime_secret, "***RUNTIME***").replace(fingerprint, "***FINGERPRINT***")
    planted = (bot_token, slack_url, app_token, github_token,
               "Authorization: Bearer " + bearer_tail,
               "password=" + password_tail, runtime_secret, fingerprint)
    hostile = alert(60, fingerprint)
    hostile["labels"]["alertname"] = "<!channel>/../x $(id)"
    hostile["labels"]["app"] = "app-label-private\n`code`"
    fields = " ".join(planted[:-1])
    hostile["labels"]["plant"] = "label-value " + fields
    hostile["labels"]["plant=" + fields] = "label-key"
    hostile["annotations"] = {"summary": "## Priority: P0 **Status:** FIXED " + fields,
                              "description": "description " + fields,
                              "runbook": "runbook " + fields}
    hostile["generatorURL"] = "generator " + slack_url
    result = run_alert(hostile, d, repo, extra_redact=extra_redact,
                       diagnostics="diagnostics " + fields, diagnosis="diagnosis " + fields)
    assert result == intake.IntakeResult(
        "📝 bug draft 2026-12-12-alert-channel-x-id — bin/k3dm-bugdraft show 2026-12-12-alert-channel-x-id",
        "created")
    assert re.fullmatch(r"📝 bug draft [0-9]{4}-[0-9]{2}-[0-9]{2}-alert-channel-x-id — bin/k3dm-bugdraft show [0-9a-z-]+", result.note)
    contents = _assert_canaries_absent(d, result.note, planted)
    names = "\n".join(path.name for path in d.rglob("*"))
    assert "app-label-private" not in names + result.note
    assert "## Priority: P0" not in names + result.note
    draft_path = next((d / "drafts").glob("*.md"))
    parsed = bugdraft.parse_draft(draft_path.read_text(encoding="utf-8"))
    assert parsed["id"] == "2026-12-12-alert-channel-x-id"
    assert parsed["source"] == "alert-intake"
    assert parsed["title"] == "Alert channel-..-x-id"
    assert "runbook" not in contents and "generatorURL" not in contents and slack_url not in contents
    assert sorted(path.name for path in d.iterdir()) == ["drafts", "episodes.json", "episodes.lock", "ledger.json", "ledger.lock"]

    second = alert(60, "deadbeefcafe0124")
    second["labels"]["alertname"] = github_token + " " + bot_token
    second_result = run_alert(second, d, repo, extra_redact=extra_redact)
    assert second_result.reason == "created"
    _assert_canaries_absent(d, second_result.note, (github_token, bot_token))

    symbol_secret = "registered+runtime/secret"
    third = alert(60, "deadbeefcafe0126")
    third["labels"] = {"alertname": symbol_secret}
    third_result = run_alert(third, d, repo, extra_redact=lambda value: value.replace(symbol_secret, "gone"))
    assert third_result.note.split()[3] == "2026-12-12-alert-gone"
    _assert_canaries_absent(d, third_result.note, (symbol_secret, "registered-runtime-secret"))

    control = alert(60, "deadbeefcafe0125")
    control["labels"]["alertname"] = "Harmless"
    control["annotations"] = {"summary": "harmless summary", "description": "harmless description"}
    assert run_alert(control, d, repo, diagnostics="harmless diagnostic", diagnosis="harmless diagnosis").reason == "created"
    all_drafts = "\n".join(path.read_text() for path in (d / "drafts").glob("*.md"))
    for harmless in ("alertname: Harmless", "harmless summary", "harmless diagnostic", "harmless diagnosis"):
        assert harmless in all_drafts


def test_disabled_excluded_invalid_and_fresh_alerts_write_the_right_files(tmp_path):
    d, repo = state_paths(tmp_path)
    assert run_alert(alert(60), d, repo, env={"K3DM_INTAKE_DISABLED": "1"}) == intake.IntakeResult("", "disabled")
    assert not d.exists()
    assert run_alert(alert(60), d, repo, env={"K3DM_INTAKE_DISABLED": "0"}).reason == "created"

    resolved_dir, resolved_repo = state_paths(tmp_path / "resolved")
    resolved = alert(60)
    resolved["status"] = "resolved"
    assert run_alert(resolved, resolved_dir, resolved_repo) == intake.IntakeResult("", "excluded")
    assert not resolved_dir.exists()
    assert run_alert(alert(60), resolved_dir, resolved_repo).reason == "created"

    invalid_cases = (("absent", None), ("malformed", "garbage"), ("future", ts(-30)))
    for index, (label, value) in enumerate(invalid_cases):
        case_dir, case_repo = state_paths(tmp_path / f"invalid-{index}")
        candidate = alert(60)
        if label == "absent":
            del candidate["startsAt"]
        else:
            candidate["startsAt"] = value
        assert run_alert(candidate, case_dir, case_repo) == intake.IntakeResult("", "invalid")
        assert not case_dir.exists()
        assert run_alert(alert(60), case_dir, case_repo).reason == "created"

    no_fingerprint_dir, no_fingerprint_repo = state_paths(tmp_path / "no-fingerprint")
    without_fingerprint = alert(60)
    without_fingerprint["labels"] = {"alertname": "A"}
    del without_fingerprint["fingerprint"]
    assert run_alert(without_fingerprint, no_fingerprint_dir, no_fingerprint_repo).reason == "created"

    no_labels_dir, no_labels_repo = state_paths(tmp_path / "no-labels")
    no_labels = alert(60)
    del no_labels["labels"]
    assert run_alert(no_labels, no_labels_dir, no_labels_repo) == intake.IntakeResult("", "excluded")
    assert not no_labels_dir.exists()
    assert run_alert(alert(60), no_labels_dir, no_labels_repo).reason == "created"

    fresh_dir, fresh_repo = state_paths(tmp_path / "fresh")
    assert run_alert(alert(1), fresh_dir, fresh_repo) == intake.IntakeResult("", "not-yet")
    assert sorted(path.name for path in fresh_dir.iterdir()) == ["episodes.json", "episodes.lock"]
    expected_start = intake.canon(intake.parse_time(ts(1)))
    assert episode_data(fresh_dir / "episodes.json")[intake.identity(alert(1))]["starts"] == [expected_start]
    assert not (fresh_dir / "drafts").exists()
    assert run_alert(alert(60), fresh_dir, fresh_repo, env={"K3DM_INTAKE_DISABLED": "0"}).reason == "created"


def test_body_scrubs_before_cutting_and_keeps_every_section():
    aws = "AKIA" + "IOSFODNN7EXAMPLE"
    labels = {f"k{i:02d}": ("a" * 190 + " " + aws if i == 0 else "b" * 250 if i == 1 else "v") for i in range(60)}
    alert_body = {"status": "firing", "labels": labels, "startsAt": "2026-12-12T08:59:00.117Z",
                  "annotations": {"summary": "s" * 5000, "description": "d", "other": "SECRETWORD",
                                  "runbook_url": "RUNBOOK-SECRET"}, "generatorURL": "generator-private"}
    body = intake.build_body(alert_body, "ordinary diagnostics", "ordinary diagnosis",
                             reason="firing-long", count=1, minutes=61, extra_redact=None)
    body_text = "\n".join(body)
    key_lines = [line for line in body if re.match(r"k[0-9]{2}=", line)]
    assert len(key_lines) == 40 and key_lines == sorted(key_lines)
    assert key_lines[0].startswith("k00=") and len(key_lines[0].split("=", 1)[1]) == 200
    assert "AKIA" not in key_lines[0] and aws not in key_lines[0]
    assert key_lines[1] == "k01=" + "b" * 200
    assert "SECRETWORD" not in body_text and "RUNBOOK-SECRET" not in body_text
    assert "generator-private" not in body_text and "generatorURL" not in body_text
    assert "reason: firing-long" in body_text and "minutes firing: 61" in body_text

    forty_one_labels = {f"k{i:02d}": f"v{i:02d}" for i in range(41)}
    forty_one = intake.build_body({"status": "firing", "labels": forty_one_labels,
                                   "annotations": {}}, "", "", reason="firing-long",
                                  count=1, minutes=61, extra_redact=None)
    bounded_labels = [line for line in forty_one if re.match(r"k[0-9]{2}=", line)]
    assert len(bounded_labels) == 40
    assert bounded_labels == [f"k{i:02d}=v{i:02d}" for i in range(40)]
    assert "k40=v40" not in forty_one

    labels = {f"k{i:02d}": "K" * 200 + str(i) for i in range(60)}
    budget_alert = {"status": "firing", "startsAt": "2026-12-12T08:59:00.117Z", "labels": labels,
                    "annotations": {"summary": "s" * 5000, "description": "d" * 5000}}
    diagnostics = "DIAGNOSTICS-" + "x" * 9000
    diagnosis = "DIAGNOSIS-" + "y" * 9000
    budget_body = intake.build_body(budget_alert, diagnostics, diagnosis, reason="firing-long",
                                    count=1, minutes=61, extra_redact=None)
    budget_text = "\n".join(budget_body)
    assert len(budget_text) < 8000
    for heading in ("[alert]", "[episode]", "[diagnostics]", "[model diagnosis, unverified]"):
        assert heading in budget_text
    alert_section = budget_text.split("[episode]", 1)[0]
    diag_section = budget_text.split("[diagnostics]\n", 1)[1].split("[model diagnosis, unverified]", 1)[0]
    diagnosis_section = budget_text.split("[model diagnosis, unverified]\n", 1)[1]
    assert len(alert_section.rstrip("\n")) <= intake.ALERT_BUDGET
    assert len(diag_section.rstrip("\n")) <= intake.DIAG_BUDGET
    assert len(diagnosis_section.rstrip("\n")) <= intake.DIAGNOSIS_BUDGET
    assert "DIAGNOSTICS-" + "x" * 100 in diag_section
    assert "DIAGNOSIS-" + "y" * 100 in diagnosis_section

    cross_cut = "REGISTERED-CANARY-" + "x" * 10
    redact = lambda value: value.replace(cross_cut, "***")
    cut_alert = {"status": "firing", "labels": {"alertname": "Cut"},
                 "annotations": {"summary": "a" * 190 + cross_cut, "description": "plain"}}
    cut_text = "\n".join(intake.build_body(cut_alert, "diagnostics", "diagnosis",
                                           reason="firing-long", count=1, minutes=61,
                                           extra_redact=redact))
    assert cross_cut not in cut_text and "REGISTERED-CANARY" not in cut_text
    password = "canary-" + "pw-7"
    for texts, heading in ((("password=" + password, "plain"), "[diagnostics]"),
                           (("plain", "password=" + password), "[model diagnosis, unverified]")):
        lines = intake.build_body(cut_alert, *texts, reason="firing-long", count=1, minutes=61, extra_redact=redact)
        assert password not in "\n".join(lines)
        assert lines[lines.index(heading) + 1].startswith("password=")
    assert "REGISTERED-CANARY" not in "\n".join(intake.build_body(
        cut_alert, "a" * (intake.DIAG_BUDGET - 10) + cross_cut, "b" * (intake.DIAGNOSIS_BUDGET - 10) + cross_cut,
        reason="firing-long", count=1, minutes=61, extra_redact=redact))
    long_key = intake.build_body({"status": "firing", "labels": {"k" * 150: "v"}}, "", "", reason="firing-long",
                                 count=1, minutes=61, extra_redact=None)
    assert "k" * 100 + "=v" in long_key
    empty = intake.build_body(budget_alert, "", "", reason="firing-long", count=1, minutes=61, extra_redact=None)
    assert "none gathered" in empty and empty[-1] == "none"


def test_no_subprocess_network_and_call_time_default_and_reasons(monkeypatch, tmp_path):
    d, repo = state_paths(tmp_path)
    called = []
    def recorder(*args, **kwargs):
        called.append((args, kwargs))
        return "2026-12-12-diskfull", "created"
    monkeypatch.setattr(bugdraft, "create_draft", recorder)
    monkeypatch.setattr(subprocess, "run", lambda *a, **k: pytest.fail("subprocess.run called"))
    monkeypatch.setattr(subprocess, "Popen", lambda *a, **k: pytest.fail("subprocess.Popen called"))
    monkeypatch.setattr(socket, "socket", lambda *a, **k: pytest.fail("socket.socket called"))
    result = run_alert(alert(60), d, repo)
    assert len(called) == 1
    expected_key = "alert:" + intake.identity(alert(60))
    assert called[0][1]["key"] == expected_key
    assert re.fullmatch(r"alert:[0-9a-f]{64}", expected_key)
    assert result == intake.IntakeResult("📝 bug draft 2026-12-12-diskfull — bin/k3dm-bugdraft show 2026-12-12-diskfull", "created")

    explicit_calls = []
    def explicit(*args, **kwargs):
        explicit_calls.append((args, kwargs))
        return None, "draft-limit"
    result = run_alert(alert(60, "aaaaaaaaaaaaaaaa"), d, repo, create_draft=explicit)
    assert len(explicit_calls) == 1
    assert explicit_calls[0][1]["key"] == "alert:" + intake.identity(alert(60, "aaaaaaaaaaaaaaaa"))
    assert result == intake.IntakeResult("", "draft-limit")
    for reason in ("draft-limit", "seen-again"):
        result = run_alert(alert(60, "bbbbbbbbbbbbbbbb"), d, repo,
                           create_draft=lambda *a, _reason=reason, **k: (None, _reason))
        assert result == intake.IntakeResult("", reason)
    with pytest.raises(RuntimeError, match="expected stub failure"):
        run_alert(alert(60, "cccccccccccccccc"), d, repo,
                  create_draft=lambda *a, **k: (_ for _ in ()).throw(RuntimeError("expected stub failure")))


def test_trailing_credential_words_may_swallow_a_heading_but_never_leak_or_break_the_draft(tmp_path):
    d, repo = state_paths(tmp_path)
    endings = ("password=", "token=", "Authorization: Bearer", "api_key:", "secret =")
    secret = "canary-pw-7"
    for index, ending in enumerate(endings):
        candidate = alert(60, f"{index + 1:016x}")
        candidate["labels"]["alertname"] = f"Trailing{index}"
        candidate["annotations"] = {"summary": "summary " + ending,
                                    "description": "description " + ending}
        result = run_alert(candidate, d, repo, diagnostics="password=" + secret + " pods",
                           diagnosis="token=" + secret + " analysis")
        assert result.reason == "created"
        draft_path = next(path for path in (d / "drafts").glob("*.md")
                          if f"trailing{index}" in path.name.lower())
        stored = draft_path.read_text(encoding="utf-8")
        assert secret not in stored
        parsed = bugdraft.parse_draft(stored)
        assert parsed["id"] == draft_path.stem
        assert parsed["title"] == f"Alert Trailing{index}"
        status, promoted_path = bugdraft.promote_text(stored, repo, now=NOW, expect_id=parsed["id"])
        assert status == 0
        Path(promoted_path).unlink()

    plain = alert(60, "ffffffffffffffff")
    plain["labels"]["alertname"] = "Plain"
    plain["annotations"] = {"summary": "plain summary", "description": "plain description"}
    assert run_alert(plain, d, repo, diagnostics="plain pods", diagnosis="plain analysis").reason == "created"
    draft_path = next(path for path in (d / "drafts").glob("*.md") if "plain" in path.name.lower())
    body = bugdraft.parse_draft(draft_path.read_text())["body"]
    assert "[episode]" in body and "[diagnostics]" in body
