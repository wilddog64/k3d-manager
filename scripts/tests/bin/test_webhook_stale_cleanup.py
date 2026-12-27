import importlib.util
import os
import shutil
import sys
import pytest
from importlib.machinery import SourceFileLoader
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT / "scripts" / "lib"))
SOURCE = ROOT / "bin" / "k3dm-webhook"
SPEC = importlib.util.spec_from_file_location(
    "k3dm_webhook_test_module", SOURCE,
    loader=SourceFileLoader("k3dm_webhook_test_module", str(SOURCE)),
)
webhook = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(webhook)


@pytest.mark.parametrize("scrubbed", ["CONFIRM", "ACG_KUBE_CONTEXT", "ARGOCD_APP_CLUSTER_NAME"])
def test_cleanup_spawn_has_explicit_preview_and_scrubbed_environment(monkeypatch, tmp_path, scrubbed):
    captured = {}
    monkeypatch.setenv(scrubbed, "ambient-value")
    monkeypatch.setenv("PATH", "/test/path")
    monkeypatch.setenv("HOME", "/test/home")
    monkeypatch.setenv("KUBECONFIG", "/test/kubeconfig")
    monkeypatch.setenv("CLUSTER_PROVIDER", "k3s-gcp")
    monkeypatch.setattr(webhook, "JOB_DIR", tmp_path)
    monkeypatch.setattr(webhook, "_notify_job", lambda *_args: None)
    monkeypatch.setattr(webhook, "_audit_slack_attempt", lambda *args, **kwargs: None)
    monkeypatch.setattr(webhook, "_redact_secrets", lambda value: value)

    def spawn(cmd, env=None, timeout=None):
        captured.update(cmd=cmd, env=env, timeout=timeout)
        return 0, "preview", False

    monkeypatch.setattr(webhook, "_spawn_capture_text", spawn)
    webhook._run_stale_sandbox_cleanup("job", confirm=False)

    assert captured["cmd"][-1:] == ["--dry-run"]
    assert captured["env"] is not None
    assert scrubbed not in captured["env"]
    assert {key: captured["env"][key] for key in ("PATH", "HOME", "KUBECONFIG", "CLUSTER_PROVIDER")} == {
        "PATH": "/test/path", "HOME": "/test/home", "KUBECONFIG": "/test/kubeconfig", "CLUSTER_PROVIDER": "k3s-gcp"
    }


def test_cleanup_confirm_spawn_uses_explicit_flag_and_scrubbed_environment(monkeypatch, tmp_path):
    captured = {}
    for key in ("CONFIRM", "ACG_KUBE_CONTEXT", "ARGOCD_APP_CLUSTER_NAME"):
        monkeypatch.setenv(key, "ambient-value")
    monkeypatch.setattr(webhook, "JOB_DIR", tmp_path)
    monkeypatch.setattr(webhook, "_notify_job", lambda *_args: None)
    monkeypatch.setattr(webhook, "_redact_secrets", lambda value: value)
    monkeypatch.setattr(webhook, "_spawn_capture_text", lambda cmd, env=None, timeout=None: captured.update(cmd=cmd, env=env) or (0, "", False))
    webhook._run_stale_sandbox_cleanup("job", confirm=True)
    assert captured["cmd"][-1:] == ["--confirm"]
    assert captured["env"] is not None
    assert not {"CONFIRM", "ACG_KUBE_CONTEXT", "ARGOCD_APP_CLUSTER_NAME"}.intersection(captured["env"])


def _install_cleanup_stubs(monkeypatch, tmp_path):
    real_home = Path.home().resolve()
    stubs = tmp_path / "stubs"
    stubs.mkdir()
    log = tmp_path / "stub.log"
    launchctl = stubs / "launchctl"
    launchctl.write_text('#!/bin/sh\nprintf "%s %s\\n" "$0" "$*" >> "$CLEANUP_STUB_LOG"\nexit 0\n')
    kubectl = stubs / "kubectl"
    kubectl.write_text('''#!/bin/sh
printf "%s %s\\n" "$0" "$*" >> "$CLEANUP_STUB_LOG"
# shape of kubectl config get-contexts -o name, m4-air 2026-12-01
if [ "$*" = "config get-contexts -o name" ]; then printf 'ubuntu-k3s\\nk3d-k3d-cluster\\n'; exit 0; fi
exit 0
''')
    for stub in (launchctl, kubectl):
        stub.chmod(0o700)
    monkeypatch.setenv("PATH", f"{stubs}:/opt/homebrew/bin:{os.environ.get('PATH', '/usr/bin:/bin')}")
    monkeypatch.setenv("HOME", str(tmp_path / "home"))
    monkeypatch.setenv("CLEANUP_STUB_LOG", str(log))
    (tmp_path / "home" / "Library" / "LaunchAgents").mkdir(parents=True)
    assert shutil.which("launchctl") == str(launchctl)
    assert shutil.which("kubectl") == str(kubectl)
    assert Path(os.environ["HOME"]).resolve() != real_home
    return log


@pytest.mark.parametrize("ambient", ["CONFIRM"])
def test_cleanup_webhook_preview_is_safe_with_real_script(monkeypatch, tmp_path, ambient):
    log = _install_cleanup_stubs(monkeypatch, tmp_path)
    monkeypatch.setenv(ambient, "1")
    monkeypatch.setattr(webhook, "JOB_DIR", tmp_path / "jobs")
    monkeypatch.setattr(webhook, "_notify_job", lambda *_args: None)
    monkeypatch.setattr(webhook, "_redact_secrets", lambda value: value)
    webhook._run_stale_sandbox_cleanup("job", confirm=False)
    content = log.read_text() if log.exists() else ""
    assert " bootout" not in content
    assert "config delete-context" not in content


def test_cleanup_webhook_confirm_uses_default_sandbox_context(monkeypatch, tmp_path):
    log = _install_cleanup_stubs(monkeypatch, tmp_path)
    monkeypatch.setenv("ACG_KUBE_CONTEXT", "k3d-k3d-cluster")
    monkeypatch.setattr(webhook, "JOB_DIR", tmp_path / "jobs")
    monkeypatch.setattr(webhook, "_notify_job", lambda *_args: None)
    monkeypatch.setattr(webhook, "_redact_secrets", lambda value: value)
    webhook._run_stale_sandbox_cleanup("job", confirm=True)
    output = (tmp_path / "jobs" / "job" / "output").read_text()
    content = log.read_text()
    assert "context=ubuntu-k3s" in output
    assert "config delete-context ubuntu-k3s" in content
    assert "config delete-context k3d-k3d-cluster" not in content
    assert content.count(" bootout ") == 3


def _run(monkeypatch, tmp_path, rc, output, confirm=False, timed_out=False, channel_id=""):
    job_id = "a1b2c3f0"
    job_dir = tmp_path / job_id
    job_dir.mkdir()
    notifications = []
    monkeypatch.setattr(webhook, "JOB_DIR", tmp_path)
    monkeypatch.setattr(webhook, "_notify_job", lambda job, text: notifications.append((job, text)))
    monkeypatch.setattr(webhook, "_redact_secrets", lambda text: text)
    monkeypatch.setattr(webhook, "_spawn_capture_text", lambda *_args, **_kwargs: (rc, output, timed_out))
    monkeypatch.setattr(webhook, "_start_bot_thread", lambda *_args, **_kwargs: "1700000000.000099")
    webhook._run_stale_sandbox_cleanup(job_id, confirm=confirm, channel_id=channel_id)
    return job_dir, notifications


def test_stale_cleanup_persists_success_and_output(monkeypatch, tmp_path):
    job_dir, notifications = _run(monkeypatch, tmp_path, 0, "already absent\n")
    assert (job_dir / "status").read_text() == "success"
    assert (job_dir / "exit_code").read_text() == "0"
    assert (job_dir / "output").read_text() == "already absent\n"
    assert "cleanup complete" in notifications[0][1].lower()


def test_stale_cleanup_persists_failure_and_exit_code(monkeypatch, tmp_path):
    job_dir, notifications = _run(monkeypatch, tmp_path, 1, "permission denied\n", confirm=True)
    assert (job_dir / "status").read_text() == "failed"
    assert (job_dir / "exit_code").read_text() == "1"
    assert (job_dir / "output").read_text() == "permission denied\n"
    assert "incomplete" in notifications[0][1].lower()


def test_notify_job_falls_back_to_response_url_in_same_thread(monkeypatch, tmp_path):
    job_dir = tmp_path / "deadbeef"
    job_dir.mkdir()
    (job_dir / "thread_ts").write_text("1700000000.000001")
    (job_dir / "response_url").write_text("https://hooks.slack.com/commands/test")
    calls = []
    monkeypatch.setattr(webhook, "JOB_DIR", tmp_path)
    monkeypatch.setattr(webhook, "SLACK_BOT_TOKEN", "bot-token")
    monkeypatch.setattr(webhook, "SLACK_CHANNEL_ID", "configured-channel")
    monkeypatch.setattr(webhook, "_post_slack_bot", lambda *_args, **_kwargs: "")
    monkeypatch.setattr(webhook, "_slack_post", lambda *args, **kwargs: calls.append((args, kwargs)))

    webhook._notify_job("deadbeef", "cleanup failed")

    assert calls == [(("https://hooks.slack.com/commands/test", "cleanup failed"),
                      {"thread_ts": "1700000000.000001"})]


def test_notify_job_prefers_response_url_over_configured_bot_channel(monkeypatch, tmp_path):
    job_dir = tmp_path / "deadbeef"
    job_dir.mkdir()
    (job_dir / "thread_ts").write_text("1700000000.000001")
    (job_dir / "response_url").write_text("https://hooks.slack.com/commands/test")
    calls = []
    monkeypatch.setattr(webhook, "JOB_DIR", tmp_path)
    monkeypatch.setattr(webhook, "SLACK_BOT_TOKEN", "bot-token")
    monkeypatch.setattr(webhook, "SLACK_CHANNEL_ID", "wrong-channel")
    monkeypatch.setattr(webhook, "_post_slack_bot", lambda *_args, **_kwargs: calls.append("bot") or "bot-ts")
    monkeypatch.setattr(webhook, "_slack_post", lambda *args, **kwargs: calls.append((args, kwargs)) or True)

    webhook._notify_job("deadbeef", "cleanup complete")

    assert calls == [(('https://hooks.slack.com/commands/test', 'cleanup complete'),
                      {'thread_ts': '1700000000.000001'})]


def test_top_level_cleanup_starts_a_thread(monkeypatch, tmp_path):
    job_dir, _ = _run(monkeypatch, tmp_path, 0, "preview\n", channel_id="C123")
    assert (job_dir / "thread_ts").read_text() == "1700000000.000099"
    assert (job_dir / "thread_source").read_text() == "bot"


def test_notify_job_uses_bot_for_a_new_thread(monkeypatch, tmp_path):
    job_dir = tmp_path / "deadbeef"
    job_dir.mkdir()
    (job_dir / "thread_ts").write_text("1700000000.000001")
    (job_dir / "thread_source").write_text("bot")
    (job_dir / "channel_id").write_text("C123")
    (job_dir / "response_url").write_text("https://hooks.slack.com/commands/test")
    calls = []
    monkeypatch.setattr(webhook, "JOB_DIR", tmp_path)
    monkeypatch.setattr(webhook, "SLACK_BOT_TOKEN", "bot-token")
    monkeypatch.setattr(webhook, "SLACK_CHANNEL_ID", "wrong-channel")
    monkeypatch.setattr(webhook, "_post_slack_bot", lambda *args, **kwargs: calls.append((args, kwargs)) or "bot-ts")
    monkeypatch.setattr(webhook, "_slack_post", lambda *args, **kwargs: calls.append((args, kwargs)) or True)

    webhook._notify_job("deadbeef", "cleanup complete")

    assert calls == [(('cleanup complete',), {'thread_ts': '1700000000.000001', 'channel_id': 'C123'})]


def test_notify_job_records_correlated_failure_without_secrets(monkeypatch, tmp_path, caplog):
    job_dir = tmp_path / "deadbeef"
    job_dir.mkdir()
    (job_dir / "thread_ts").write_text("1700000000.000001")
    (job_dir / "channel_id").write_text("C123")
    (job_dir / "event_id").write_text("Ev-help-1")
    monkeypatch.setattr(webhook, "JOB_DIR", tmp_path)
    monkeypatch.setattr(webhook, "SLACK_BOT_TOKEN", "secret-token")
    monkeypatch.setattr(webhook, "SLACK_CHANNEL_ID", "")
    monkeypatch.setattr(webhook, "SLACK_WEBHOOK_URL", "")
    monkeypatch.setattr(webhook, "_post_slack_bot", lambda *_args, **_kwargs: "")

    assert webhook._notify_job("deadbeef", "help") is False

    record = (job_dir / "delivery.jsonl").read_text()
    assert '"event_id": "Ev-help-1"' in record
    assert '"delivered": false' in record
    assert '"channel_id": "C123"' in record
    assert "secret-token" not in record
    assert "channel=C123" in caplog.text


def test_notify_job_does_not_send_thread_reply_to_default_channel(monkeypatch, tmp_path):
    job_dir = tmp_path / "deadbeef"
    job_dir.mkdir()
    (job_dir / "thread_ts").write_text("1700000000.000001")
    monkeypatch.setattr(webhook, "JOB_DIR", tmp_path)
    monkeypatch.setattr(webhook, "SLACK_BOT_TOKEN", "secret-token")
    monkeypatch.setattr(webhook, "SLACK_CHANNEL_ID", "configured-channel")
    monkeypatch.setattr(webhook, "SLACK_WEBHOOK_URL", "")
    calls = []
    monkeypatch.setattr(webhook, "_post_slack_bot", lambda *args, **kwargs: calls.append((args, kwargs)) or "")

    assert webhook._notify_job("deadbeef", "help") is False
    assert calls == []


def test_notify_help_splits_large_output_and_stops_on_delivery_failure(monkeypatch):
    calls = []
    monkeypatch.setattr(webhook, "_notify_job", lambda job, text: calls.append((job, text)) or len(calls) == 1)

    assert webhook._notify_help("deadbeef", "x" * 80001) is False
    assert len(calls) == 2
    assert all(len(text) <= 39000 for _, text in calls)


def test_notify_help_delivers_help_that_fits_one_message(monkeypatch):
    calls = []
    monkeypatch.setattr(webhook, "_notify_job", lambda job, text: calls.append((job, text)) or True)

    assert webhook._notify_help("deadbeef", "targets") is True
    assert calls == [("deadbeef", "targets")]


def test_thread_command_exception_is_correlated_and_persisted(monkeypatch, tmp_path, caplog):
    job_dir = tmp_path / "deadbeef"
    job_dir.mkdir()
    (job_dir / "thread_ts").write_text("1700000000.000001")
    (job_dir / "channel_id").write_text("C123")
    (job_dir / "event_id").write_text("Ev-help-2")
    monkeypatch.setattr(webhook, "JOB_DIR", tmp_path)

    def fail(*_args, **_kwargs):
        raise RuntimeError("boom")

    monkeypatch.setattr(webhook, "_handle_thread_command", fail)
    webhook._run_thread_command_guarded("deadbeef", "cluster-status", "admin", "C123", "U1")

    record = (job_dir / "delivery.jsonl").read_text()
    assert '"event_id": "Ev-help-2"' in record
    assert '"route": "handler"' in record
    assert '"reason": "handler_RuntimeError"' in record
    assert "job=deadbeef" in caplog.text


def test_thread_cleanup_confirm_passes_channel_to_worker(monkeypatch, tmp_path):
    monkeypatch.setattr(webhook, "JOB_DIR", tmp_path)
    monkeypatch.setattr(webhook, "_notify_job", lambda *_args: None)
    monkeypatch.setattr(webhook, "_audit_slack_attempt", lambda *args, **kwargs: None)
    started = []

    class _Thread:
        def __init__(self, *, target, args=(), kwargs=None, daemon=None):
            started.append((target, args, kwargs))

        def start(self):
            return None

    monkeypatch.setattr(webhook.threading, "Thread", _Thread)
    (tmp_path / "parent").mkdir()
    (tmp_path / "parent" / "thread_ts").write_text("1700000000.000001")

    webhook._handle_thread_command(
        "parent", "cleanup-stale-sandbox confirm", role="admin", channel_id="C123"
    )

    assert started[0][0] is webhook._run_stale_sandbox_cleanup
    # agent-audit: allow assert-removed the cleanup runs under a job id of its own, bug 2026-12-02 thread cleanup
    child_id, confirm, channel = started[0][1]
    assert child_id != "parent"
    assert (confirm, channel) == (True, "C123")
    assert (tmp_path / child_id / "status").read_text() == "queued"


def test_thread_cleanup_apply_is_rejected_without_starting_worker(monkeypatch, tmp_path):
    monkeypatch.setattr(webhook, "JOB_DIR", tmp_path)
    notifications = []
    monkeypatch.setattr(webhook, "_notify_job", lambda job, text: notifications.append((job, text)))
    started = []

    class _Thread:
        def __init__(self, *, target, args=(), kwargs=None, daemon=None):
            started.append((target, args, kwargs))

        def start(self):
            return None

    monkeypatch.setattr(webhook.threading, "Thread", _Thread)
    (tmp_path / "parent").mkdir()
    (tmp_path / "parent" / "thread_ts").write_text("1700000000.000001")

    webhook._handle_thread_command(
        "parent", "cleanup-stale-sandbox apply", role="admin", channel_id="C123"
    )

    assert started == []
    assert notifications == [
        ("parent", "❌ `apply` is no longer accepted — use `cleanup-stale-sandbox confirm`.")
    ]


def test_thread_cleanup_labels_are_preview_and_confirm(monkeypatch, tmp_path):
    monkeypatch.setattr(webhook, "JOB_DIR", tmp_path)
    notifications = []
    monkeypatch.setattr(webhook, "_notify_job", lambda job, text: notifications.append(text))
    monkeypatch.setattr(webhook, "_audit_slack_attempt", lambda *args, **kwargs: None)
    started = []

    class _Thread:
        def __init__(self, *, target, args=(), kwargs=None, daemon=None):
            started.append(args)

        def start(self):
            return None

    monkeypatch.setattr(webhook.threading, "Thread", _Thread)
    parent = tmp_path / "parent"
    parent.mkdir()
    (parent / "status").write_text("success")
    (parent / "action").write_text("up")
    (parent / "output").write_text("parent output")
    for command in ("cleanup-stale-sandbox", "cleanup-stale-sandbox preview", "cleanup-stale-sandbox confirm"):
        webhook._handle_thread_command("parent", command, role="admin", channel_id="C123")

    assert [args[1] for args in started] == [False, False, True]
    child_ids = [args[0] for args in started]
    assert len(set(child_ids)) == 3
    assert all((tmp_path / child_id / "status").read_text() == "queued" for child_id in child_ids)
    assert all(f"queued — job `{child_id}`" in text for child_id, text in zip(child_ids, notifications))
    assert (parent / "status").read_text() == "success"
    assert (parent / "action").read_text() == "up"
    assert (parent / "output").read_text() == "parent output"


def test_cleanup_thread_header_uses_confirm_label(monkeypatch, tmp_path):
    monkeypatch.setattr(webhook, "JOB_DIR", tmp_path)
    headers = []
    monkeypatch.setattr(webhook, "_start_bot_thread", lambda text, channel_id="": headers.append(text) or None)
    monkeypatch.setattr(webhook, "_spawn_capture_text", lambda cmd, env=None, timeout=None: (0, "", False))
    monkeypatch.setattr(webhook, "_notify_job", lambda *_args: None)
    webhook._run_stale_sandbox_cleanup("job1", confirm=True, channel_id="C123")
    assert headers == ["🧹 *cleanup-stale-sandbox* (confirm) queued"]


def test_notify_job_starts_and_replies_in_bot_thread(monkeypatch, tmp_path):
    import json

    job_dir = tmp_path / "deadbeef"
    job_dir.mkdir()
    (job_dir / "channel_id").write_text("C123")
    (job_dir / "response_url").write_text("https://example.test/response")
    calls = []
    monkeypatch.setattr(webhook, "JOB_DIR", tmp_path)
    monkeypatch.setattr(webhook, "SLACK_BOT_TOKEN", "bot-token")
    monkeypatch.setattr(webhook, "_post_slack_bot", lambda text, **kw: calls.append((text, kw)) or "123.456")
    monkeypatch.setattr(webhook, "_slack_post", lambda *a, **kw: calls.append((a, kw)))

    assert webhook._notify_job("deadbeef", "first")
    assert webhook._notify_job("deadbeef", "second")
    assert (job_dir / "thread_ts").read_text() == "123.456"
    assert calls == [("first", {"thread_ts": None, "channel_id": "C123"}),
                     ("second", {"thread_ts": "123.456", "channel_id": "C123"})]
    records = [json.loads(line) for line in (job_dir / "delivery.jsonl").read_text().splitlines()]
    assert [record["route"] for record in records] == ["bot_thread", "bot_thread"]
    assert all(record["delivered"] for record in records)


def test_notify_job_new_thread_rejection_falls_back(monkeypatch, tmp_path):
    import json

    job_dir = tmp_path / "deadbeef"
    job_dir.mkdir()
    (job_dir / "channel_id").write_text("C123")
    (job_dir / "response_url").write_text("https://example.test/response")
    calls = []
    monkeypatch.setattr(webhook, "JOB_DIR", tmp_path)
    monkeypatch.setattr(webhook, "SLACK_BOT_TOKEN", "bot-token")
    monkeypatch.setattr(webhook, "_post_slack_bot", lambda *a, **kw: calls.append("bot") or "")
    monkeypatch.setattr(webhook, "_slack_post", lambda *a, **kw: calls.append("response") or True)

    assert webhook._notify_job("deadbeef", "first")
    assert calls == ["bot", "response"]
    assert not (job_dir / "thread_ts").exists()
    assert json.loads((job_dir / "delivery.jsonl").read_text())["route"] == "response_url"


def test_notify_job_without_channel_uses_response_url_for_first_post(monkeypatch, tmp_path):
    job_dir = tmp_path / "deadbeef"
    job_dir.mkdir()
    (job_dir / "response_url").write_text("https://example.test/response")
    calls = []
    monkeypatch.setattr(webhook, "JOB_DIR", tmp_path)
    monkeypatch.setattr(webhook, "SLACK_BOT_TOKEN", "bot-token")
    monkeypatch.setattr(webhook, "SLACK_CHANNEL_ID", "wrong-channel")
    monkeypatch.setattr(webhook, "_post_slack_bot", lambda *a, **kw: calls.append("bot") or "ts")
    monkeypatch.setattr(webhook, "_slack_post", lambda *a, **kw: calls.append("response") or True)

    assert webhook._notify_job("deadbeef", "first")
    assert calls == ["response"]
    assert '"route": "response_url"' in (job_dir / "delivery.jsonl").read_text()
