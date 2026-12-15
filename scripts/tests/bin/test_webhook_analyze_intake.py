"""Webhook analyze integration coverage for optional alert intake."""

import copy
import importlib.util
import json
import os
import re
import shutil
import sys
from datetime import datetime, timedelta, timezone
from importlib.machinery import SourceFileLoader
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT / "scripts/lib"))

_path = Path(os.environ.get("K3DM_TEST_WEBHOOK_FILE", ROOT / "bin/k3dm-webhook"))
_spec = importlib.util.spec_from_file_location(
    "webhook_intake_test", _path,
    loader=SourceFileLoader("webhook_intake_test", str(_path)),
)
wh = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(wh)
CAPTURE = ROOT / "scripts/tests/fixtures/webhook/alertmanager-analyze-batch.json"


def captured_first():
    with CAPTURE.open(encoding="utf-8") as handle:
        return json.load(handle)["alerts"][0]


@pytest.fixture
def setup(monkeypatch, tmp_path):
    home = tmp_path / "scratch-home"
    home.mkdir()
    repo = tmp_path / "fake-repo"
    (repo / "docs/bugs").mkdir(parents=True)
    intake_dir = tmp_path / "intake"
    job_root = tmp_path / "jobs"
    job_root.mkdir()
    assert intake_dir.is_relative_to(tmp_path) and not intake_dir.is_relative_to(repo)
    assert not (repo / "scripts").exists()
    assert not intake_dir.exists()
    monkeypatch.setenv("HOME", str(home))
    monkeypatch.setenv("K3DM_BUGDRAFT_DIR", str(intake_dir))
    monkeypatch.setattr(wh, "JOB_DIR", job_root)
    monkeypatch.setattr(wh, "REPO_ROOT", str(repo))
    monkeypatch.setattr(wh, "SLACK_BOT_TOKEN", "test-token")
    monkeypatch.setattr(wh, "STATUS_CHANNEL_ID", "C-STATUS")
    monkeypatch.setattr(wh, "SLACK_WEBHOOK_URL", "https://hooks.invalid/test")
    monkeypatch.setattr(wh, "_posix_spawn_capture", lambda *a, **k: ("diagnostic output", False))
    monkeypatch.setattr(wh, "_call_gemini", lambda prompt: "test analysis")
    posted_bot = []
    posted_webhook = []
    monkeypatch.setattr(wh, "_post_slack_bot", lambda message, **k: posted_bot.append(message) or "123.45")
    monkeypatch.setattr(wh, "_slack_post", lambda *args: posted_webhook.append(args) or True)
    return {"home": home, "repo": repo, "intake": intake_dir, "jobs": job_root,
            "bot": posted_bot, "webhook": posted_webhook}


def sample(fingerprint="0123456789abcdef", minutes=120):
    # Start from the captured hub alert; only remove the excluding tier and set per-test identity/time.
    value = copy.deepcopy(captured_first())
    value["labels"].pop("tier", None)
    value["startsAt"] = (datetime.now(timezone.utc) - timedelta(minutes=minutes)).strftime("%Y-%m-%dT%H:%M:%S.117Z")
    value["fingerprint"] = fingerprint
    return value


def expected_base(alert_value, analysis="test analysis"):
    labels = alert_value["labels"]
    name = labels.get("alertname", "unknown")
    display = labels.get("name") or labels.get("app") or labels.get("image_repository", "") or "unknown"
    return f"🔍 *{name}* — `{display}`\n{analysis}"


def job_status(env, job_id="job"):
    status_path = env["jobs"] / job_id / "status"
    assert status_path.is_file()
    return status_path.read_text(encoding="utf-8").strip()


def all_intake_files(env):
    paths = list(env["intake"].rglob("*")) if env["intake"].exists() else []
    assert all(path.is_relative_to(env["intake"]) for path in paths)
    return paths


def note_line(message):
    return message.rsplit("\n", 1)[-1] if "\n📝 bug draft " in message else ""


def test_eligible_alert_posts_one_message_with_note_and_one_draft(setup, monkeypatch):
    env = setup
    alert_value = sample()
    untouched = captured_first()
    assert wh.alert_intake.excluded(untouched) == "upstream"
    old_message = expected_base(alert_value)
    wh._run_analyze("job", {"alerts": [alert_value]})
    assert job_status(env) == "success"
    assert len(env["bot"]) == 1 and env["webhook"] == []
    first_note = note_line(env["bot"][0])
    assert re.fullmatch(r"📝 bug draft [0-9]{4}-[0-9]{2}-[0-9]{2}-[a-z0-9-]+ — bin/k3dm-bugdraft show [0-9a-z-]+", first_note)
    assert env["bot"] == [old_message + "\n" + first_note]
    first_drafts = list((env["intake"] / "drafts").glob("*.md"))
    assert len(first_drafts) == 1
    assert "| diagnostic output" in first_drafts[0].read_text(encoding="utf-8")

    wh._run_analyze("job", {"alerts": [alert_value]})
    assert job_status(env) == "success"
    assert env["bot"] == [old_message + "\n" + first_note, old_message]
    assert len(list((env["intake"] / "drafts").glob("*.md"))) == 1

    sealed = sample("aaaaaaaaaaaaaaaa")
    monkeypatch.setattr(wh, "_vault_summary", lambda *a: ("Vault sealed", True, []))
    monkeypatch.setattr(wh, "_call_gemini", lambda prompt: pytest.fail("Gemini called for sealed Vault"))
    sealed_base = expected_base(sealed, "Vault is sealed right now (). This alert likely follows from it; check Vault first, not alpine/k8s.")
    wh._run_analyze("job", {"alerts": [sealed]})
    sealed_note = note_line(env["bot"][-1])
    assert re.fullmatch(r"📝 bug draft [0-9]{4}-[0-9]{2}-[0-9]{2}-[a-z0-9-]+ — bin/k3dm-bugdraft show [0-9a-z-]+", sealed_note)
    assert env["bot"][-1] == sealed_base + "\n" + sealed_note
    sealed_id = sealed_note.split()[3]
    sealed_draft = env["intake"] / "drafts" / f"{sealed_id}.md"
    sealed_text = sealed_draft.read_text(encoding="utf-8")
    assert "| none gathered" in sealed_text

    monkeypatch.setenv("K3DM_INTAKE_DISABLED", "1")
    disabled = sample("bbbbbbbbbbbbbbbb")
    disabled_base = expected_base(disabled, "Vault is sealed right now (). This alert likely follows from it; check Vault first, not alpine/k8s.")
    before_files = sorted(path.relative_to(env["intake"]).as_posix() for path in all_intake_files(env))
    wh._run_analyze("job", {"alerts": [disabled]})
    assert env["bot"][-1] == disabled_base
    assert sorted(path.relative_to(env["intake"]).as_posix() for path in all_intake_files(env)) == before_files
    assert env["bot"] == [old_message + "\n" + first_note, old_message,
                          sealed_base + "\n" + sealed_note, disabled_base]
    assert len(list((env["intake"] / "drafts").glob("*.md"))) == 2
    assert not (env["home"] / ".local/share/k3d-manager/intake").exists()


def test_fresh_and_startless_alerts_leave_the_message_unchanged(setup, monkeypatch):
    env = setup
    fresh = sample("1111111111111111", minutes=1)
    wh._run_analyze("job", {"alerts": [fresh]})
    assert job_status(env) == "success"
    assert env["bot"] == [expected_base(fresh)]
    assert sorted(path.name for path in env["intake"].iterdir()) == ["episodes.json", "episodes.lock"]
    episode = json.loads((env["intake"] / "episodes.json").read_text())
    assert list(episode) == [wh.alert_intake.identity(fresh)]
    assert len(episode[wh.alert_intake.identity(fresh)]["starts"]) == 1
    assert not (env["intake"] / "drafts").exists()

    shutil.rmtree(env["intake"])
    startless = sample("2222222222222222")
    del startless["startsAt"]
    wh._run_analyze("job", {"alerts": [startless]})
    assert job_status(env) == "success"
    assert env["bot"] == [expected_base(fresh), expected_base(startless)]
    assert not env["intake"].exists()
    control = sample("3333333333333333")
    wh._run_analyze("job", {"alerts": [control]})
    assert env["bot"][-1].startswith(expected_base(control) + "\n📝 bug draft ")
    assert len(list((env["intake"] / "drafts").glob("*.md"))) == 1
    assert not (env["home"] / ".local/share/k3d-manager/intake").exists()


def test_intake_failure_keeps_job_and_message_and_logs_class_only(monkeypatch, setup, caplog):
    env = setup
    caplog.set_level("WARNING")
    runtime_canary = "Runtime" + "Secret" + "Canary" + "123"
    positive = sample("3333333333333333")
    wh._run_analyze("job", {"alerts": [positive]})
    positive_note = note_line(env["bot"][-1])
    assert positive_note and env["bot"][-1] == expected_base(positive) + "\n" + positive_note
    assert len(list((env["intake"] / "drafts").glob("*.md"))) == 1

    def fail_with(exc_type):
        def fail(*args, **kwargs):
            raise exc_type("exception contains " + runtime_canary)
        return fail

    for exc_type in (RuntimeError, TimeoutError):
        alert_value = sample("4444444444444444" if exc_type is RuntimeError else "5555555555555555")
        before = len(env["bot"])
        caplog.clear()
        monkeypatch.setattr(wh.alert_intake, "intake_alert", fail_with(exc_type))
        wh._run_analyze("job", {"alerts": [alert_value]})
        assert job_status(env) == "success"
        assert env["bot"][-1] == expected_base(alert_value)
        assert len(env["bot"]) == before + 1
        assert f"intake skipped: {exc_type.__name__} job=job" in caplog.text
        assert [record.getMessage() for record in caplog.records if "intake" in record.getMessage()] == [
            f"intake skipped: {exc_type.__name__} job=job"]
        assert runtime_canary not in caplog.text
        assert expected_base(alert_value) not in caplog.text

    caplog.clear()
    monkeypatch.setattr(wh.alert_intake, "intake_alert",
                        lambda *a, **k: wh.alert_intake.IntakeResult("", "draft-limit"))
    limit_alert = sample("6666666666666666")
    wh._run_analyze("job", {"alerts": [limit_alert]})
    assert job_status(env) == "success"
    assert env["bot"][-1] == expected_base(limit_alert)
    intake_records = [record.getMessage() for record in caplog.records if "intake" in record.getMessage()]
    assert intake_records == ["intake draft-limit job=job"]

    caplog.clear()
    monkeypatch.setattr(wh.alert_intake, "intake_alert",
                        lambda *a, **k: wh.alert_intake.IntakeResult("", "seen-again"))
    seen_alert = sample("7777777777777777")
    wh._run_analyze("job", {"alerts": [seen_alert]})
    assert job_status(env) == "success"
    assert env["bot"][-1] == expected_base(seen_alert)
    assert not [record for record in caplog.records if "intake" in record.getMessage()]
    assert not (env["home"] / ".local/share/k3d-manager/intake").exists()


def test_registered_secret_token_shapes_and_cut_diagnostics_stay_out_of_the_draft(monkeypatch, setup):
    env = setup
    monkeypatch.setattr(wh, "_REDACT_VALUES", set())
    monkeypatch.setattr(wh, "_REDACT_PATTERN", None)
    runtime_secret = "runtime-secret-value-12345"
    assert wh._register_secret(runtime_secret) == runtime_secret
    assert wh._redact_secrets("probe " + runtime_secret) == "probe ***REDACTED***"
    bot_token = "xox" + "b-123-456-" + "AbCdEfGhIjKlMnOp"
    github_token = "ghp_" + "AbCdEfGhIjKlMnOpQrStUvWxYz0123456789abcd"
    password = "canary-pw-7"
    all_canaries = (runtime_secret, bot_token, github_token, "password=" + password)
    planted = " ".join(all_canaries)
    alert_value = sample("8888888888888888")
    alert_value["labels"]["plant"] = planted
    alert_value["annotations"] = {"summary": planted}
    monkeypatch.setattr(wh, "_posix_spawn_capture", lambda *a, **k: ("kubectl " + planted, False))
    monkeypatch.setattr(wh, "_call_gemini", lambda prompt: "model " + planted)
    wh._run_analyze("job", {"alerts": [alert_value]})
    assert job_status(env) == "success"
    message = env["bot"][-1]
    note = note_line(message)
    assert note and "\n" + note in message
    paths = all_intake_files(env)
    contents = "\n".join(path.read_bytes().decode("utf-8", "replace") for path in paths if path.is_file())
    names = "\n".join(path.name for path in paths)
    for value in all_canaries:
        assert value not in contents + names + note
        assert value.lower() not in contents.lower() + names.lower() + note.lower()

    safe = sample("9999999999999999")
    safe["labels"]["name"] = "argocd-test"
    safe["labels"]["alertname"] = "ArgoCutControl"
    tail = github_token
    describe_output = tail + "q" * 2980
    def capture(command, *args, **kwargs):
        if "describe" in command:
            return describe_output, False
        if "get" in command and "pods" in command and "-A" in command:
            return "Non-running pods:\npods-harmless-control", False
        return "diagnostic output", False
    monkeypatch.setattr(wh, "_posix_spawn_capture", capture)
    monkeypatch.setattr(wh, "_call_gemini", lambda prompt: "analysis control")
    wh._run_analyze("job", {"alerts": [safe]})
    assert job_status(env) == "success"
    cut_id = note_line(env["bot"][-1]).split()[3]
    cut_draft = env["intake"] / "drafts" / f"{cut_id}.md"
    cut_contents = cut_draft.read_bytes()
    token_tail = tail[20:]
    all_contents = b"\n".join(path.read_bytes() for path in all_intake_files(env) if path.is_file())
    assert token_tail.encode() not in all_contents
    assert ("q" * 50).encode() not in all_contents
    assert b"Non-running pods" in cut_contents and b"pods-harmless-control" in cut_contents

    control = sample("aaaaaaaaaaaaaaaa")
    monkeypatch.setattr(wh, "_posix_spawn_capture", lambda *a, **k: ("harmless kubectl control", False))
    wh._run_analyze("job", {"alerts": [control]})
    assert job_status(env) == "success"
    drafts = list((env["intake"] / "drafts").glob("*.md"))
    assert len(drafts) == 3
    assert any("harmless kubectl control" in path.read_text() for path in drafts)
    assert not (env["home"] / ".local/share/k3d-manager/intake").exists()
