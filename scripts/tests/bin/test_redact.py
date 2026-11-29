import os
import sys
from pathlib import Path

import pytest


ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT / "scripts" / "lib"))

from webhook import redact, status
from webhook import job_output, lifecycle


def test_tildify_home_replaces_home_prefix(monkeypatch):
    monkeypatch.setenv("HOME", "/Users/k3dm-fake-home")
    assert os.environ["HOME"] == "/Users/k3dm-fake-home"
    text = (
        'File "/Users/k3dm-fake-home/src/x.py", line 4\n'
        'cd /Users/k3dm-fake-home\n'
        '/Users/k3dm-fake-home/a /Users/k3dm-fake-home/b'
    )
    expected = 'File "~/src/x.py", line 4\ncd ~\n~/a ~/b'
    assert redact.tildify_home(text) == expected

    monkeypatch.setenv("HOME", "/Users/k3dm-fake-home/")
    assert os.environ["HOME"] == "/Users/k3dm-fake-home/"
    assert redact.tildify_home(text) == expected


def test_tildify_home_keeps_other_paths(monkeypatch):
    monkeypatch.setenv("HOME", "/Users/k3dm-fake-home")
    assert os.environ["HOME"] == "/Users/k3dm-fake-home"
    text = (
        "/Users/k3dm-fake-homeother/x /tmp/Users/k3dm-fake-home/x "
        "x/Users/k3dm-fake-home/src /opt/homebrew/bin\nno path"
    )
    assert redact.tildify_home(text) == text
    monkeypatch.delenv("HOME")
    assert "HOME" not in os.environ
    assert redact.tildify_home("/Users/k3dm-fake-home/src") == "/Users/k3dm-fake-home/src"
    monkeypatch.setenv("HOME", "")
    assert os.environ["HOME"] == ""
    assert redact.tildify_home("/Users/k3dm-fake-home/src") == "/Users/k3dm-fake-home/src"
    monkeypatch.setenv("HOME", "/")
    assert os.environ["HOME"] == "/"
    assert redact.tildify_home("/Users/k3dm-fake-home/src") == "/Users/k3dm-fake-home/src"
    assert redact.tildify_home(None) is None


@pytest.mark.parametrize("line, expected", [
    ("Authorization: Bearer bearer-secret", "Authorization: Bearer ***REDACTED***"),
    ("jwt=eyJabc_DEF.eyJpayload-1.sig_2", "jwt=***REDACTED***"),
    ("postgres://alice:db-password@db.internal", "postgres://alice:***REDACTED***@db.internal"),
    ("DB_PASSWORD=hunter2", "DB_PASSWORD=***REDACTED***"),
    ("client_secret: secret-value", "client_secret: ***REDACTED***"),
    ("api-key=key-value", "api-key=***REDACTED***"),
    ('{"password":"hunter2"}', '{"password":"***REDACTED***"}'),
    ('{"access_token": "abc"}', '{"access_token": "***REDACTED***"}'),
    ("token: Bearer abc123", "token: Bearer ***REDACTED***"),
    ("redis://:pw@redis:6379", "redis://:***REDACTED***@redis:6379"),
    ("Authorization: Basic dXNlcjpwYXNz", "Authorization: Basic ***REDACTED***"),
    ('password = "two words"', 'password = "***REDACTED***"'),
    ("Vault hvs.abcdefghijklmnopqrstuvwx", "Vault ***REDACTED***"),
    ("Vault s.abcdefghijklmnopqrstuvwx", "Vault ***REDACTED***"),
    ("Stripe sk_live_livevalue", "Stripe ***REDACTED***"),
    ("Stripe sk_test_testvalue", "Stripe ***REDACTED***"),
    ("GitHub ghp_githubvalue", "GitHub ***REDACTED***"),
    ("GitHub github_pat_githubvalue", "GitHub ***REDACTED***"),
])
def test_credential_shapes_are_scrubbed(line, expected):
    assert redact.scrub_credentials(line) == expected


@pytest.mark.parametrize("line", [
    "password is required",
    "token_count=42",
    "commit 0123456789abcdef0123456789abcdef01234567",
    "image sha256:0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef",
    "secretName: app-tls",
    "items.abcdefghijklmnopqrstuvwxyz0123",
])
def test_non_credentials_are_unchanged(line):
    assert redact.scrub_credentials(line) == line


@pytest.mark.parametrize("secret", [
    "rk_live_ABCDEFGHIJKLMNOP", "rk_test_ABCDEFGHIJKLMNOP", "whsec_ABCDEFGHIJKLMNOP",
    "hvs.a-b", "gho_ABCDEFGHIJKLMNOP", "AKIA1234567890ABCDEF",
    "ASIA1234567890ABCDEF", "aws_secret_access_key=abc123", "aws_session_token=abc123",
    "client-key-data: abc123", "client-certificate-data: abc123",
    "-----BEGIN RSA PRIVATE KEY-----\nabc123\n-----END RSA PRIVATE KEY-----",
])
def test_tier2_secrets_are_redacted_across_output_surfaces(tmp_path, secret):
    job_dir = tmp_path / "job"
    job_dir.mkdir()
    (job_dir / "target").write_text("e2e-sandbox")
    (job_dir / "make.log").write_text(secret)
    (job_dir / "status").write_text("success")

    external = job_output.read_job_output(job_dir)
    slack_tail = lifecycle._sanitize_cluster_output(secret, lambda value: value)
    from hermes.e2e_triage import redact as triage_redact

    assert secret not in external
    assert secret not in slack_tail
    assert secret not in triage_redact(secret)
    assert "password is required" == redact.scrub_credentials("password is required")
    assert lifecycle._sanitize_cluster_output("password is required", lambda value: value) == "password is required"
    assert triage_redact("password is required") == "password is required"
    assert (job_dir / "make.log").read_text() == secret


def test_sensitive_key_vocabulary_tracks_shell_sensitive_flags():
    assert "password" in redact.SENSITIVE_KEY_WORDS
    assert "token" in redact.SENSITIVE_KEY_WORDS


def test_diagnostics_output_scrubs_unregistered_bearer_token(tmp_path, monkeypatch):
    job_id = "diagnose-logs"
    job_dir = tmp_path / job_id
    job_dir.mkdir()
    token = "unregistered-bearer-token"
    captured = []
    monkeypatch.setattr(status, "JOB_DIR", tmp_path)
    monkeypatch.setattr(status, "_spawn_capture_text", lambda *args, **kwargs: (
        0, f"Authorization: Bearer {token}", False))
    monkeypatch.setattr(status, "_slack_post", lambda url, text: captured.append(text))
    monkeypatch.setattr(status, "_notify_job", lambda job, text: captured.append(text))
    monkeypatch.setattr(status, "_redact_secrets", lambda text: text)

    status._run_cluster_diagnostics(
        job_id,
        "https://example.test/response",
        request={
            "action": "logs",
            "context": "k3d-k3d-cluster",
            "namespace": "identity",
            "name": "keycloak-0",
        },
    )

    output = (job_dir / "output").read_text()
    assert token not in output
    assert captured and token not in captured[0]


def test_registered_secret_redaction_still_applies_in_diagnostics(tmp_path, monkeypatch):
    job_id = "diagnose-logs-registered"
    job_dir = tmp_path / job_id
    job_dir.mkdir()
    registered = "registered-secret"
    monkeypatch.setattr(status, "JOB_DIR", tmp_path)
    monkeypatch.setattr(status, "_spawn_capture_text", lambda *args, **kwargs: (
        0, registered, False))
    monkeypatch.setattr(status, "_redact_secrets", lambda text: text.replace(
        registered, "***REDACTED***"))
    monkeypatch.setattr(status, "_notify_job", lambda job, text: None)

    status._run_cluster_diagnostics(
        job_id,
        "",
        request={
            "action": "logs",
            "context": "k3d-k3d-cluster",
            "namespace": "identity",
            "name": "keycloak-0",
        },
    )

    output = (job_dir / "output").read_text()
    assert registered not in output
    assert "***REDACTED***" in output
