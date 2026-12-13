"""Offline tests: the pure Slack lifecycle policy and audit vocabulary modules."""

import ast
import importlib.util
import json
import os
import re
import subprocess
import sys
from importlib.machinery import SourceFileLoader
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT / "scripts" / "lib"))

from webhook import audit_vocab, console_only  # noqa: E402

_WEBHOOK = ROOT / "bin" / "k3dm-webhook"
_spec = importlib.util.spec_from_file_location(
    "k3dm_webhook_console_only", _WEBHOOK,
    loader=SourceFileLoader("k3dm_webhook_console_only", str(_WEBHOOK)),
)
wh = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(wh)

CANARY = "CANARY-lemon-42"
NBSP = chr(0xA0)
BOM = chr(0xFEFF)
TABLE = json.loads((ROOT / "workers" / "slack-relay" / "test" / "lifecycle-table.json").read_text(encoding="utf-8"))
for _row in TABLE["rows"]:
    _row["text"] = re.sub(r"<U\+([0-9A-F]{4})>", lambda m: chr(int(m.group(1), 16)), _row["text"])
SPAWNERS = (
    (wh, "_run_cluster"), (wh, "_posix_spawn_job"), (wh, "_spawn_capture_text"),
    (subprocess, "Popen"), (subprocess, "run"), (os, "posix_spawn"),
)


@pytest.fixture(autouse=True)
def spawner_guard(monkeypatch, tmp_path):
    hits = []

    def make(label):
        def recorder(*args, **kwargs):
            hits.append(label)
            raise AssertionError("unstubbed spawner reached")
        recorder.guard_name = label
        return recorder

    for obj, name in SPAWNERS:
        monkeypatch.setattr(obj, name, make(f"{obj.__name__}.{name}"))
    monkeypatch.setenv("HOME", str(tmp_path))
    monkeypatch.delenv("SSH_AUTH_SOCK", raising=False)
    for obj, name in SPAWNERS:
        assert getattr(getattr(obj, name), "guard_name") == f"{obj.__name__}.{name}"
    return hits


def test_spawner_guard_is_installed(spawner_guard):
    for obj, name in SPAWNERS:
        with pytest.raises(AssertionError, match="unstubbed spawner reached"):
            getattr(obj, name)()
    assert len(spawner_guard) == len(SPAWNERS)


@pytest.mark.parametrize(("tokens", "expected"), [
    ([], ("usage", None)), (["dry"], ("preview", None)), (["dry", "dryrun"], ("preview", None)),
    (["hostinger"], ("console", "hostinger")), (["k3s-hostinger"], ("console", "hostinger")),
    (["hub"], ("console", "hub")), (["k3d"], ("console", "hub")),
    (["aws"], ("ok", "aws")), (["aws", "dry"], ("preview", None)), (["gcp"], ("ok", "gcp")), (["az"], ("ok", "az")),
    (["aws", "hostinger"], ("console", "hostinger")),
    (["hostinger", "aws", "dry-run"], ("console", "hostinger")),
    (["hub", "gcp"], ("console", "hub")),
    (["AWS"], ("unavailable", None)), (["HOSTINGER"], ("unavailable", None)),
    (["aws", "gcp"], ("unavailable", None)), (["aws", "aws"], ("unavailable", None)),
    (["aws", CANARY], ("unavailable", None)), (None, ("unavailable", None)), (["trust-vault-ca", "aws"], ("unavailable", None)),
    (["k3s-oci"], ("unavailable", None)), (["k3s-aws"], ("unavailable", None)), ([CANARY], ("unavailable", None)),
])
def test_classify_down_table(tokens, expected):
    assert console_only.classify_down(tokens) == expected


@pytest.mark.parametrize(("tokens", "expected"), [
    ([], ("usage", None)), (["dry"], ("preview", None)), (["aws"], ("ok", "aws")), (["gcp", "dry-run"], ("preview", None)),
    (["--trust-vault-ca"], ("trust", None)), (["trust-vault-ca", "dry"], ("preview", None)), (None, ("usage", None)),
    (["hostinger"], ("console", "hostinger")), (["k3s-hostinger"], ("console", "hostinger")),
    (["aws", "hostinger"], ("console", "hostinger")), (["hostinger", "--trust-vault-ca"], ("console", "hostinger")),
    (["aws", "gcp"], ("usage", None)), (["aws", "dry_run"], ("usage", None)), (["aws", "--trust-vault-ca"], ("usage", None)),
    (["hub"], ("usage", None)), (["k3s-aws"], ("usage", None)), ([CANARY], ("usage", None)), (["AWS"], ("usage", None)),
])
def test_classify_up_table(tokens, expected):
    assert console_only.classify_up(tokens) == expected


def test_refusal_texts_are_exact_and_never_echo_input():
    for command in ("cluster-down", "/cluster-down"):
        for (kind, value), key in (((("usage", None)), "usage"), (("console", "hostinger"), "console:hostinger"),
                                   (("console", "hub"), "console:hub"), (("unavailable", None), "unavailable")):
            assert console_only.refusal_text(kind, value, command) == TABLE["texts"]["/cluster-down"][key].replace("/cluster-down", command)
    for command in ("cluster-up", "/cluster-up"):
        for (kind, value), key in ((("usage", None), "usage"), (("console", "hostinger"), "console:hostinger")):
            assert console_only.refusal_text(kind, value, command) == TABLE["texts"]["/cluster-up"][key].replace("/cluster-up", command)
        with pytest.raises(ValueError):
            console_only.refusal_text("unavailable", None, command)
    kind, value = console_only.classify_down([CANARY])
    assert CANARY not in console_only.refusal_text(kind, value, "cluster-down")
    with pytest.raises(ValueError):
        console_only.refusal_text("usage", None, CANARY)


def test_trust_tokens_match_the_webhook_and_the_webhook_keeps_no_preview_parser():
    assert not hasattr(wh, "_parse_cluster_args") and not hasattr(wh, "_DRY_RUN_TOKENS")
    assert console_only.DRY_RUN_TOKENS == frozenset({"dry", "dry-run", "--dry-run", "dryrun"})
    assert console_only.TRUST_TOKENS == frozenset(wh._TRUST_VAULT_CA_TOKENS)


def test_teardown_provider_set_is_pinned_and_everything_else_is_refused(monkeypatch):
    assert console_only.SLACK_TEARDOWN_PROVIDERS == frozenset({"aws", "gcp", "az"})
    outside = list(console_only.K3S_NAMES.values()) + list(console_only.CONSOLE_WORDS) + ["k3s-oci", CANARY]
    for name in outside:
        text = console_only.cluster_refusal("down", name)
        assert text is not None and "operator's laptop console" in text, name
    for name in console_only.SLACK_TEARDOWN_PROVIDERS:
        assert console_only.cluster_refusal("down", name) is None
    monkeypatch.setattr(console_only, "SLACK_TEARDOWN_PROVIDERS", frozenset({"aws"}))
    assert console_only.classify_down(["gcp"]) == ("unavailable", None)
    assert console_only.cluster_refusal("down", "gcp") is not None
    assert console_only.cluster_refusal("resume", "gcp") is not None
    with pytest.raises(ValueError):
        console_only.down_argv("gcp")
    assert console_only.down_argv("aws")[-1] == "CLUSTER_PROVIDER=k3s-aws"


def test_cluster_refusal_covers_down_up_resume_and_unknown_actions():
    assert "make up CLUSTER_PROVIDER=k3s-hostinger" in console_only.cluster_refusal("up", "hostinger")
    for name in ("aws", "gcp", "az", "", None, "k3s-aws", CANARY):
        assert console_only.cluster_refusal("up", name) is None
    assert console_only.cluster_refusal("up", "hostinger", True) == console_only.cluster_refusal("up", "hostinger")
    assert console_only.cluster_refusal("up", None, True) is None
    assert console_only.cluster_refusal("down", "hostinger", True) is not None
    assert console_only.cluster_refusal("down", "aws", True) is None
    for name in ("aws", "gcp", "az"):
        assert console_only.cluster_refusal("resume", name) is None
    for name in ("hostinger", "k3s-hostinger", "hub", "AWS", "", None, 5, ["aws"], CANARY):
        assert console_only.cluster_refusal("resume", name) == console_only.RESUME_TEXT
    assert console_only.cluster_refusal(CANARY, "aws") == "Unsupported cluster action; nothing ran."
    assert CANARY not in console_only.RESUME_TEXT


@pytest.mark.parametrize("provider", ["AWS", " aws", "aws ", "aws" + NBSP, "aws dry-run", "dry-run", "", None, 5, ["aws"],
                                       {"a": 1}, "k3s-aws", "hub", CANARY, "aws,gcp", "HOSTINGER"])
def test_api_refusal_takes_exact_values_only_for_down_and_up(provider):
    for action in ("down", "up"):
        reason, text = console_only.api_cluster_refusal(action, provider)
        assert reason == "invalid-request" if not (action == "down" and provider == "hub") else reason == "console-only"
        assert CANARY not in text


def test_api_refusal_exact_cases_and_the_trust_only_exemption():
    for action in ("down", "up"):
        for name in ("aws", "gcp", "az"):
            assert console_only.api_cluster_refusal(action, name) is None
    assert console_only.api_cluster_refusal("down", "hostinger") == ("console-only", console_only.refusal_text("console", "hostinger", "cluster-down"))
    assert console_only.api_cluster_refusal("down", "k3d") == ("console-only", console_only.refusal_text("console", "hub", "cluster-down"))
    assert console_only.api_cluster_refusal("up", "k3s-hostinger") == ("console-only", console_only.refusal_text("console", "hostinger", "cluster-up"))
    assert console_only.api_cluster_refusal("up", None, True) is None
    assert console_only.api_cluster_refusal("up", None, False)[0] == "invalid-request"
    assert console_only.api_cluster_refusal("up", "hostinger", True)[0] == "console-only"
    assert console_only.api_cluster_refusal("up", "--trust-vault-ca")[0] == "invalid-request"
    assert console_only.api_cluster_refusal("down", None)[1] == console_only.API_PROVIDER_TEXT


def test_down_argv_is_pinned_per_provider():
    assert console_only.down_argv("aws") == ["make", "down", "KEEP_LOCAL=1", "CLUSTER_PROVIDER=k3s-aws"]
    assert console_only.down_argv("gcp") == ["make", "down", "KEEP_LOCAL=1", "CLUSTER_PROVIDER=k3s-gcp"]
    assert console_only.down_argv("az") == ["make", "down", "KEEP_LOCAL=1", "CLUSTER_PROVIDER=k3s-az"]
    for bad in ("hostinger", "hub", "", None):
        with pytest.raises(ValueError):
            console_only.down_argv(bad)


def test_scrub_env_removes_every_listed_key_and_keeps_others():
    env = {key: CANARY for key in console_only.ENV_SCRUB}
    env.update({"DRY_RUN": "1", "PATH": "/usr/bin", "HOME": "/home/test"})
    before = dict(env)
    scrubbed = console_only.scrub_env(env)
    assert env == before
    assert sorted(scrubbed) == ["DRY_RUN", "HOME", "PATH"]
    assert sorted(console_only.ENV_SCRUB) == sorted([
        "CLUSTER_PROVIDER", "KEEP_LOCAL", "DELETE_HUB", "DISCARD_HUB_DATA", "CLEANUP_STALE", "CONFIRM",
        "MAKEFLAGS", "GNUMAKEFLAGS", "MAKEFILES", "MAKEOVERRIDES", "HUB_CLUSTER_NAME",
        "K3DM_ALLOW_GUI_SECURITY_AGENT", "BASH_ENV", "ENV"])


def test_worker_refusal_report_is_valid_only_for_the_fixed_vocabulary():
    good = {"command": "/cluster-down", "reason": "console-only", "provider": "hostinger", "channel_id": "C1TEST", "slack_user_id": "U1TEST"}
    assert console_only.worker_refusal_valid(good)
    for command in console_only.WORKER_COMMANDS:
        for reason in ("usage", "console-only", "not-from-slack"):
            for provider in ("", "hostinger", "hub"):
                assert console_only.worker_refusal_valid({**good, "command": command, "reason": reason, "provider": provider})
    for bad in ({}, {**good, "command": "/cluster-down hostinger"}, {**good, "command": CANARY}, {**good, "reason": CANARY},
                {**good, "reason": "job-running"}, {**good, "provider": CANARY}, {**good, "provider": "aws"},
                {**good, "command": ["/cluster-down"]}, {**good, "reason": {"a": 1}}, {**good, "provider": 5},
                {k: v for k, v in good.items() if k != "provider"}, {k: v for k, v in good.items() if k != "slack_user_id"},
                {k: v for k, v in good.items() if k != "channel_id"}, {**good, "extra": "x"}, {**good, "slack_user_id": ""},
                {**good, "slack_user_id": "u lower"}, {**good, "channel_id": 5}, {**good, "channel_id": "C" * 40}):
        assert not console_only.worker_refusal_valid(bad), bad


def test_console_only_and_audit_vocab_modules_are_pure():
    for module in (console_only, audit_vocab):
        tree = ast.parse(Path(module.__file__).read_text(encoding="utf-8"))
        imported = set()
        for node in ast.walk(tree):
            if isinstance(node, ast.Import):
                imported |= {alias.name.split(".")[0] for alias in node.names}
            elif isinstance(node, ast.ImportFrom):
                imported.add((node.module or "").split(".")[0])
        assert imported <= {"re", "__future__", "typing", "unicodedata"}, (module.__name__, imported)


def test_audit_vocab_maps_provider_action_and_source_command():
    for raw, label in [("aws", "aws"), ("k3s-aws", "aws"), ("gcp", "gcp"), ("k3s-gcp", "gcp"), ("az", "az"),
                       ("k3s-az", "az"), ("hostinger", "hostinger"), ("k3s-hostinger", "hostinger"),
                       ("hub", "hub"), ("k3d", "hub"), ("", ""), (None, ""), (CANARY, "other"), (5, "other")]:
        assert audit_vocab.provider_label(raw) == label
    for raw, label in [("up", "up"), ("down", "down"), ("kill", "kill"), ("trust-vault-ca", "trust-vault-ca"),
                       ("", ""), (CANARY, "other")]:
        assert audit_vocab.request_action_label(raw) == label
    for raw, label in [("/cluster-down", "/cluster-down"), ("direct-api", "direct-api"), ("unknown", "unknown"),
                       ("", ""), (CANARY, "other")]:
        assert audit_vocab.source_command_label(raw) == label
    for raw, label in [("U-TEST-ADMIN", "U-TEST-ADMIN"), ("", ""), (CANARY, "other"), ("U" * 40, "other")]:
        assert audit_vocab.slack_id_label(raw) == label
    assert audit_vocab.source_id_label("Ev-test-1") == "Ev-test-1"
    assert audit_vocab.source_id_label("a b") == "other" and audit_vocab.source_id_label("") == ""


def test_actor_and_action_labels_are_shape_checked():
    for raw, label in [("slack:john.doe:U-TEST-ADMIN", "slack:john.doe:U-TEST-ADMIN"), ("direct-token", "direct-token"),
                       ("slack-thread:U-TEST-ADMIN", "slack-thread:U-TEST-ADMIN"), ("", ""), (None, ""),
                       ("CANARY lemon 42 free text", "other"), ("a\nb", "other"), ("x" * 81, "other"), (5, "other")]:
        assert audit_vocab.actor_label(raw) == label
    for raw, label in [("cluster-down", "cluster-down"), ("thread-kill", "thread-kill"), ("make:fix-status", "make:fix-status"),
                       ("cluster-trust-vault-ca", "cluster-trust-vault-ca"), ("", ""), (None, ""),
                       ("make:CANARY-lemon-42", "other"), ("make:a b", "other"), ("x" * 65, "other"), (["a"], "other")]:
        assert audit_vocab.action_label(raw) == label


def test_provenance_is_presence_booleans():
    event = {"bot_id": "B-TESTBOT1", "app_id": "A-TESTAPP1", "client_msg_id": "M-TESTMSG1",
             "bot_profile": {"name": "B-TESTBOT1"}, "subtype": "thread_broadcast", "text": CANARY}
    result = audit_vocab.provenance_from_event(event)
    assert result == {"has_bot_id": True, "has_app_id": True, "has_client_msg_id": True,
                      "has_bot_profile": True, "subtype": "thread_broadcast"}
    assert audit_vocab.provenance_from_event({}) == {
        "has_bot_id": False, "has_app_id": False, "has_client_msg_id": False, "has_bot_profile": False,
        "subtype": ""}
    assert audit_vocab.provenance_from_event({"subtype": CANARY})["subtype"] == "other"
    flat = repr(result)
    for value in ("B-TESTBOT1", "A-TESTAPP1", "M-TESTMSG1", CANARY):
        assert value not in flat


def _python_outcome(command, text):
    tokens = console_only.command_args(command.lstrip("/") + " " + text)
    classify = console_only.classify_down if command == "/cluster-down" else console_only.classify_up
    kind, value = classify(tokens)
    if kind == "ok":
        return f"ok:{value}"
    if kind == "trust":
        return "trust"
    return f"refused:{console_only.REASONS[kind]}:{value or ''}"


DOCUMENTED_DIFFERENCES = [
    ("/cluster-down", "azure"), ("/cluster-up", "azure"), ("/cluster-up", "--trust-vault-ca"),
]


def test_the_shared_table_runs_against_the_python_module():
    assert len(TABLE["rows"]) >= 80
    seen = set()
    for row in TABLE["rows"]:
        assert _python_outcome(row["command"], row["text"]) == row["python"], row
        seen.add((row["command"], row["python"].split(":")[0]))
    assert seen >= {("/cluster-down", "ok"), ("/cluster-down", "refused"), ("/cluster-up", "ok"),
                    ("/cluster-up", "refused"), ("/cluster-up", "trust")}
    for command, texts in TABLE["texts"].items():
        for key, text in texts.items():
            kind, _, value = key.partition(":")
            assert console_only.refusal_text(kind, value or None, command) == text
    for command in ("cluster-down", "cluster-up", "/cluster-down", "/cluster-up"):
        assert console_only.refusal_text("preview", None, command) == TABLE["preview_text"]
    assert [(r["command"], r["text"]) for r in TABLE["rows"] if r["js"] != r["python"]] == DOCUMENTED_DIFFERENCES
    assert all(r.get("note") for r in TABLE["rows"] if r["js"] != r["python"])
    assert not [r for r in TABLE["rows"] if r.get("note") and r["js"] == r["python"]]


def test_every_dry_word_with_any_provider_is_refused_with_the_console_text():
    for word in sorted(console_only.DRY_RUN_TOKENS):
        for command, classify in (("cluster-down", console_only.classify_down), ("cluster-up", console_only.classify_up)):
            for tokens in ([word], ["aws", word], [word, "gcp"], ["az", "--trust-vault-ca", word]):
                kind, value = classify(tokens)
                assert kind == "preview" and value is None, (command, tokens)
                assert "dry-run word is not available from Slack" in console_only.refusal_text(kind, value, command)
    assert console_only.classify_down(["hostinger", "dry"]) == ("console", "hostinger")
    assert console_only.classify_up(["aws"]) == ("ok", "aws")


@pytest.mark.parametrize("char", [
    chr(0xfeff), chr(0x1f), chr(0x1c), chr(0x85), chr(0xa0), chr(0x2028), chr(0x2029), chr(0x200b), chr(0x2003),
    chr(0x1680), chr(0x3000), chr(0), chr(0x7f), chr(0x180e),
])
def test_command_text_with_any_non_ascii_space_or_control_character_is_refused_whole(char):
    text = "cluster-down aws" + char + "hostinger"
    assert console_only.command_args(text) is None
    assert console_only.classify_down(console_only.command_args(text)) == ("unavailable", None)
    assert console_only.classify_up(console_only.command_args("cluster-up aws" + char)) == ("usage", None)


def test_command_args_splits_on_ascii_whitespace_only_and_lowercases():
    assert console_only.command_args("  CLUSTER-DOWN \tAws\x0bgcp\x0c\n") == ["aws", "gcp"]
    assert console_only.command_args("cluster-down") == []
    assert console_only.command_args("") == []
    assert console_only.command_args(5) == []


@pytest.mark.parametrize(("text", "expected"), [
    ("cluster-resume aws", ("aws", "aws")), ("cluster-resume GCP", ("gcp", "gcp")), ("/cluster-resume az", ("az", "az")),
    ("cluster-resume aws hostinger", (None, "hostinger")), ("cluster-resume hostinger", (None, "hostinger")),
    ("cluster-resume hub aws", (None, "hub")), ("cluster-resume aws dry-run", (None, "")), ("cluster-resume aws aws", (None, "")),
    ("cluster-resume aws gcp", (None, "")), ("cluster-resume", (None, "")), ("cluster-resume aws --trust-vault-ca", (None, "")),
    ("cluster-resume aws" + chr(0xA0), (None, "")), ("cluster-resume" + chr(0x85) + "aws", (None, "")),
])
def test_resume_provider_wants_exactly_one_sandbox_provider_and_names_a_console_word_for_the_audit(text, expected):
    assert console_only.resume_provider(console_only.command_args(text)) == expected
    assert console_only.resume_provider(None) == (None, "")
