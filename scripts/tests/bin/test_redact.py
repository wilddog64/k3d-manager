import os
import sys
from pathlib import Path

import pytest


ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT / "scripts" / "lib"))

from webhook import redact, status
from webhook import job_output, lifecycle


_XOX = "xo" + "x"
_XAPP = "xa" + "pp"
_HOOKS = "hooks." + "slack.com"
_PATH = "T00000000/B00000000/EXAMPLE" + "example1234"
_BOT = _XOX + "b-123-456-EXAMPLE" + "abc"
_HOOK_URL = "https://" + _HOOKS + "/services/" + _PATH
_MARKER = "***REDACTED***"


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
    ("bot " + _BOT, "bot " + _MARKER),
    ("user " + _XOX + "p-12-34-EXAMPLE" + "abc", "user " + _MARKER),
    ("refresh " + _XOX + "e-1-EXAMPLE" + "abcdef", "refresh " + _MARKER),
    ("rotating " + _XOX + "e." + _XOX + "p-1-EXAMPLE" + "abc", "rotating " + _MARKER),
    ("app " + _XAPP + "-1-A0EXAMPLE-1234-abcdef", "app " + _MARKER),
    ('appjson "line1\\n' + _XAPP + '-1-A0EXAMPLE-1234-abcdef"', 'appjson "line1\\n' + _MARKER + '"'),
    ("appansi \x1b[31m" + _XAPP + "-1-A0EXAMPLE-1234-abcdef\x1b[0m", "appansi \x1b[31m" + _MARKER + "\x1b[0m"),
    ("cookie " + _XOX + "d-abc%2BSECRETTAIL" + "SECRETTAIL", "cookie " + _MARKER),
    ("floor " + _XOX + "b-abcdef", "floor " + _MARKER),
    ("text=hello%20" + _BOT, "text=hello%20" + _MARKER),
    ('json "line1\\n' + _BOT + '"', 'json "line1\\n' + _MARKER + '"'),
    ("SLACK_" + _BOT, "SLACK_" + _MARKER),
    ("ansi \x1b[31m" + _BOT + "\x1b[0m", "ansi \x1b[31m" + _MARKER + "\x1b[0m"),
    ("post " + _HOOK_URL + " failed", "post https://" + _HOOKS + "/" + _MARKER + " failed"),
    ("wf https://" + _HOOKS + "/workflows/T0/A0/1/EXAMPLE" + "x", "wf https://" + _HOOKS + "/" + _MARKER),
    ("trig https://" + _HOOKS + "/triggers/T0/1/EXAMPLE" + "x", "trig https://" + _HOOKS + "/" + _MARKER),
    ("cmd https://" + _HOOKS + "/commands/T0/123/EXAMPLE" + "x", "cmd https://" + _HOOKS + "/" + _MARKER),
    ("act https://" + _HOOKS + "/actions/T0/123/EXAMPLE" + "x", "act https://" + _HOOKS + "/" + _MARKER),
    ("app https://" + _HOOKS + "/app/T0/123/EXAMPLE" + "x", "app https://" + _HOOKS + "/" + _MARKER),
    ("upper https://" + _HOOKS.upper() + "/services/" + _PATH, "upper https://" + _HOOKS.upper() + "/" + _MARKER),
    ("angle <" + _HOOK_URL + "> down", "angle <https://" + _HOOKS + "/" + _MARKER + "> down"),
    ("quote sh '" + _HOOK_URL + "' failed", "quote sh 'https://" + _HOOKS + "/" + _MARKER + "' failed"),
    ("port https://" + _HOOKS + ":443/services/" + _PATH, "port https://" + _HOOKS + ":443/" + _MARKER),
    ("gov https://hooks.slack-gov.com/services/" + _PATH, "gov https://hooks.slack-gov.com/" + _MARKER),
    ("jsonesc https:\\/\\/" + _HOOKS + "\\/services\\/T0\\/B0\\/EXAMPLE" + "x",
     "jsonesc https:\\/\\/" + _HOOKS + "\\/" + _MARKER),
    ("urlenc https%3A%2F%2F" + _HOOKS + "%2Fservices%2FT0%2FB0%2FEXAMPLE" + "x",
     "urlenc https%3A%2F%2F" + _HOOKS + "%2F" + _MARKER),
    ('{"url":"' + _HOOK_URL + '","ok":true}', '{"url":"https://' + _HOOKS + "/" + _MARKER + '","ok":true}'),
    ("(see " + _HOOK_URL + ").", "(see https://" + _HOOKS + "/" + _MARKER + ")."),
    ("<" + _HOOK_URL + "|relay> down", "<https://" + _HOOKS + "/" + _MARKER + "|relay> down"),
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
    _XOX + "o-hugs",
    _XOX + "o-hello",
    "the " + _XAPP + "-launcher binary",
    _XAPP + "-store-release",
    "see https://api.slack.com/messaging/webhooks",
    _HOOKS + " is the relay host",
    "https://" + _HOOKS + "/ is up",
])
def test_non_credentials_are_unchanged(line):
    assert redact.scrub_credentials(line) == line


def test_tokens_after_escapes_colour_and_url_codes_are_scrubbed():
    token_values = [
        "ghp_" + "A" * 36,
        "github_pat_" + "A" * 36,
        "hvs." + "B" * 24,
        "s." + "C" * 24,
        "sk_live_" + "D" * 24,
        "rk_test_" + "E" * 24,
        "whsec_" + "F" * 24,
        "AKIA" + "1" * 16,
        "eyJabc.eyJdef.sig",
    ]
    names = [
        "Bearer ", "Basic ", "aws_secret_access_key=", "aws_session_token: ", "client-key-data: ",
        "client-certificate-data: ",
    ]
    prefixes = [r"\n", r"\r", r"\t", "\x1b[31m", "%20", "%0A"]
    for prefix in prefixes:
        for value in token_values:
            cleaned = redact.scrub_credentials(prefix + value)
            assert cleaned == prefix + _MARKER
        for name in names:
            for left, right in (("", ""), ('"', '"'), ("'", "'"), ('\\"', '\\"')):
                for value in ("QQfirstZZlast", r"QQfirst\/ZZlast", "-QQfirstZZlast"):
                    cleaned = redact.scrub_credentials(prefix + name + left + value + right)
                    assert cleaned.startswith(prefix + name), (prefix, name, left, value, cleaned)
                    assert _MARKER in cleaned
                    assert "QQ" not in cleaned and "ZZ" not in cleaned, (prefix, name, left, value, cleaned)


def test_identifiers_with_token_prefixes_unchanged():
    lines = [
        "task_test_runner", "work_test_dir", "network_test_suite", "disk_test_1", "highs_lows",
        "boroughs_list", "test_github_pat_with_underscore_matched", "test_hvs.py", "libhvs.so",
        "https://authvs.example.com/api", "test_whsec_redaction", "EURASIA20261221PROD0001",
        "items.abcdefghijklmnopqrstuvwxyz0123", "unBearer secret", "xeyJabc.eyJdef.sig", "AKIA1",
        "ASIA2026", "AKIA1234567890ABCDEF999", "myaws_secret_access_key=x", "xclient-key-data: x",
        r"foo\xghp_abcdef", "foo%ZZghp_abcdef", r"C:\\nhvs.py", r"foo\Nhvs.py",
        r"\ntask_test_runner", "%20highs_lows", r"\nAKIA1234567890ABCDEF999", "a" * 64,
    ]
    for line in lines:
        assert redact.scrub_credentials(line) == line


def test_values_hidden_before_stay_hidden():
    lines = [
        "password=abc@SECRET!b#c", "token=abc,SECRET", '{"msg":"password=\\"SECRET\\""}',
        '{"m":"Bearer \\"SECRET\\""}', '{"m":"aws_secret_access_key=\\"\\/SECRET\\""}',
        "aws_secret_access_key='a SECRET'", "Bearer <SECRET>", "Bearer abc,SECRET",
        "Bearer  SECRET", "Bearer   SECRET", "Bearer\tSECRET", r"path\\ghp_SECRET1234567890",
        '"Authorization: Bearer ""SECRET"""',
    ]
    for line in lines:
        assert "SECRET" not in redact.scrub_credentials(line)


def test_joined_pass_keeps_json_and_xml_valid():
    import json
    import xml.etree.ElementTree as ET

    json_lines = [
        r'{"k":"l\nBearer abc"}', r'{"k":"l\nBearer "}', r'["l\nBearer ","x"]',
        r'{"l\nBearer ":"x"}', r'{"msg":"l\naws_secret_access_key=","next":"ok"}',
    ]
    for line in json_lines:
        cleaned = redact.scrub_credentials(line)
        json.loads(cleaned)
        if "abc" in line:
            assert "abc" not in cleaned

    xml_lines = [
        r'<f>x\nBearer abc</f>', r'<f>x\nBasic </f>', r'<f>x\nBearer <c>ok</c></f>',
        r'<f m="x\nBearer "/>', r'<f><![CDATA[x\nBearer ]]></f>', r'<a/>',
        r'<r><!-- x\nBearer --></r>',
    ]
    for line in xml_lines:
        cleaned = redact.scrub_credentials(line)
        ET.fromstring(cleaned)
    assert "abc" not in redact.scrub_credentials(xml_lines[0])


def test_glued_tokens_stay_a_known_limit():
    line = "X_ghp_" + "A" * 36
    assert redact.scrub_credentials(line) == line


@pytest.mark.parametrize("secret", [
    "rk_live_ABCDEFGHIJKLMNOP", "rk_test_ABCDEFGHIJKLMNOP", "whsec_ABCDEFGHIJKLMNOP",
    "hvs.a-b", "gho_ABCDEFGHIJKLMNOP", "AKIA1234567890ABCDEF",
    "ASIA1234567890ABCDEF", "aws_secret_access_key=abc123", "aws_session_token=abc123",
    "client-key-data: abc123", "client-certificate-data: abc123",
    "-----BEGIN RSA PRIVATE KEY-----\nabc123\n-----END RSA PRIVATE KEY-----",
    _BOT, _HOOK_URL,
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


@pytest.mark.parametrize("secret, tail", [
    (_BOT, "EXAMPLE" + "abc"),
    (_HOOK_URL, "EXAMPLE" + "example1234"),
    ("https://" + _HOOKS + "/commands/T0/123/EXAMPLE" + "tail99", "EXAMPLE" + "tail99"),
])
def test_slack_secret_tails_are_absent_from_output_surfaces(tmp_path, secret, tail):
    job_dir = tmp_path / "job"
    job_dir.mkdir()
    (job_dir / "target").write_text("e2e-sandbox")
    (job_dir / "make.log").write_text(secret)
    (job_dir / "status").write_text("success")

    from hermes.e2e_triage import redact as triage_redact

    for surface in (
        job_output.read_job_output(job_dir),
        lifecycle._sanitize_cluster_output(secret, lambda value: value),
        triage_redact(secret),
    ):
        assert tail not in surface
        assert secret not in surface


def test_slack_webhook_redaction_keeps_json_and_xml_parseable():
    import json
    import xml.dom.minidom

    payload = json.dumps({"url": _HOOK_URL, "ok": True, "next": "keepme"})
    assert _PATH in payload
    cleaned = redact.scrub_credentials(payload)
    assert _PATH not in cleaned
    assert json.loads(cleaned) == {"url": "https://" + _HOOKS + "/" + _MARKER, "ok": True, "next": "keepme"}

    nested = json.dumps({"log": payload, "next": "keepme"})
    cleaned = redact.scrub_credentials(nested)
    assert _PATH not in cleaned
    assert json.loads(json.loads(cleaned)["log"])["next"] == "keepme"

    document = (
        '<testsuite><testcase name="a"><failure message="POST ' + _HOOK_URL + '">POST ' + _HOOK_URL + '</failure></testcase>'
        '<testcase name="b"/></testsuite>'
    )
    assert _PATH in document
    cleaned = redact.scrub_credentials(document)
    assert _PATH not in cleaned
    parsed = xml.dom.minidom.parseString(cleaned)
    assert [node.getAttribute("name") for node in parsed.getElementsByTagName("testcase")] == ["a", "b"]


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
