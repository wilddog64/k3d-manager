import importlib.util
from importlib.machinery import SourceFileLoader
import io
import json
import os
from pathlib import Path
import shutil
import sys
import threading

import pytest

ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT / "scripts" / "lib"))
from webhook import agent, commands, config, policy  # noqa: E402

_spec = importlib.util.spec_from_file_location(
    "k3dm_webhook_ask_context", ROOT / "bin" / "k3dm-webhook",
    loader=SourceFileLoader("k3dm_webhook_ask_context", str(ROOT / "bin" / "k3dm-webhook")),
)
wh = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(wh)


@pytest.fixture(autouse=True)
def isolated(monkeypatch, tmp_path):
    home = tmp_path / "home"
    home.mkdir()
    monkeypatch.setenv("HOME", str(home))
    assert Path.home() == home
    kc = tmp_path / "kubeconfig"
    kc.write_text("stub\n")
    monkeypatch.setenv("K3DM_ASK_KUBECONFIG", str(kc))
    assert agent._ask_kubeconfig_path() == str(kc)
    jobs = tmp_path / "jobs"
    jobs.mkdir()
    for module in (agent, wh, config):
        monkeypatch.setattr(module, "JOB_DIR", jobs)
        assert module.JOB_DIR == jobs
    ledger = tmp_path / "ledger"
    monkeypatch.setattr(commands, "COMMAND_LEDGER", ledger)
    monkeypatch.setenv("K3DM_COMMAND_LEDGER", str(ledger))
    assert commands.COMMAND_LEDGER == ledger
    for module in (policy, config):
        monkeypatch.setattr(module, "AUDIT_DIR", tmp_path / "audit")
        assert module.AUDIT_DIR == tmp_path / "audit"
    monkeypatch.setattr(wh, "_rate_limited", lambda _bucket: False)
    clean_bin = tmp_path / "bin"
    clean_bin.mkdir()
    monkeypatch.setenv("PATH", str(clean_bin))
    assert shutil.which("claude") is None
    monkeypatch.setattr(agent, "_notify_job", lambda *a: None)
    monkeypatch.setattr(wh, "_notify_job", lambda *a: None)
    monkeypatch.setattr(agent, "_slack_post", lambda *a, **kw: None)
    monkeypatch.setattr(agent, "_post_slack_bot", lambda *a, **kw: True)
    monkeypatch.setattr(agent, "_start_bot_thread", lambda *a: "NEWTS")
    monkeypatch.setattr(agent, "SLACK_BOT_TOKEN", "test-token")
    monkeypatch.setattr(agent, "SLACK_CHANNEL_ID", "CHANNEL")


@pytest.fixture
def harness(monkeypatch):
    calls, contexts, threads = [], [], []
    monkeypatch.setattr(agent, "_posix_spawn_capture", lambda cmd, *a, **kw: calls.append((cmd, kw.get("env"))) or ("ANSWER:\nok", False))
    monkeypatch.setattr(agent, "_fetch_thread_context", lambda ts: contexts.append(ts) or ("human note" if ts == "OLDTS" else ""))

    class Thread:
        def __init__(self, target=None, args=(), kwargs=None, daemon=None):
            self.target, self.args, self.kwargs = target, args, kwargs or {}
            threads.append(self)

        def start(self):
            pass

    monkeypatch.setattr(threading, "Thread", Thread)
    old = agent.JOB_DIR / "e23ab9ae"
    old.mkdir()
    (old / "status").write_text("failed")
    (old / "output").write_text("Claude CLI not logged in")
    return calls, contexts, threads


def slash(harness, **extra):
    body = {"agent": "claude", "question": "what is the vault status on the hub?", "channel_id": "CHANNEL", **extra}
    encoded = json.dumps(body).encode()
    handler = object.__new__(wh._Handler)
    handler.path = "/api/v1/ask"
    handler.headers = {"Content-Length": str(len(encoded))}
    handler.rfile = io.BytesIO(encoded)
    handler._auth = lambda: True
    handler._token_role = "operator"
    handler._json = lambda *a: None
    handler.do_POST()
    t = harness[2][-1]
    t.target(*t.args, **t.kwargs)
    return t


def test_slash_ask_outside_thread_prompt_has_no_prior_job_output(harness):
    slash(harness)
    calls, contexts, _ = harness
    assert len(calls) == 1
    cmd = calls[0][0]
    assert "what is the vault status on the hub?" in cmd[-1]
    for text in (cmd[-1], cmd[cmd.index("--system-prompt") + 1]):
        assert "e23ab9ae" not in text and "not logged in" not in text
    assert contexts == ["NEWTS"]


def test_slash_ask_inside_thread_discards_the_old_thread_in_the_configured_channel(harness):
    t = slash(harness, thread_ts="OLDTS")
    assert "OLDTS" not in harness[1]
    assert (agent.JOB_DIR / t.args[0] / "thread_ts").read_text() == "NEWTS"


def test_slash_ask_in_other_channel_uses_supplied_thread_but_not_job_output(harness):
    slash(harness, channel_id="OTHER", thread_ts="OLDTS")
    assert harness[1] == ["OLDTS"]
    assert "human note" in harness[0][0][0][-1]
    assert "e23ab9ae" not in str(harness[0][0][0])


def run_ask(harness, question="plain question", **kwargs):
    (agent.JOB_DIR / "0").mkdir(exist_ok=True)
    agent._run_cluster_ask("0", "claude", question, "", **kwargs)


def thread(harness, question):
    wh._handle_thread_command("e23ab9ae", "ask " + question, role="operator")
    return harness[2][-1]


def test_ask_context_json_records_counts_and_no_text(harness):
    run_ask(harness, thread_ts="OLDTS")
    path = agent.JOB_DIR / "0" / "ask-context.json"
    text = path.read_text()
    assert json.loads(text) == {"question_chars": 14, "thread_context_chars": 10, "thread_ts_given": True, "job_output_context": False, "job_output_context_job": ""}
    assert path.stat().st_mode & 0o777 == 0o600
    assert "human note" not in text and "plain question" not in text


def test_ask_context_json_flags_job_output_context_for_a_job_referring_thread_reply(harness):
    for question, expected in [("why did this job fail?", True), ("what is the vault status on the hub?", False)]:
        t = thread(harness, question)
        t.target(*t.args, **t.kwargs)
        record = json.loads((agent.JOB_DIR / t.args[0] / "ask-context.json").read_text())
        assert record["job_output_context"] is expected
        assert record["job_output_context_job"] == ("e23ab9ae" if expected else "")


def test_ask_context_record_failure_does_not_fail_the_ask(harness, monkeypatch):
    monkeypatch.setattr(agent.os, "open", lambda *a, **kw: (_ for _ in ()).throw(OSError()))
    run_ask(harness)
    assert (agent.JOB_DIR / "0" / "status").read_text().strip() == "success"


def test_ask_context_json_refuses_a_symlink(harness, tmp_path):
    if not hasattr(os, "O_NOFOLLOW"):
        pytest.skip("O_NOFOLLOW is unavailable")
    target = tmp_path / "target"
    target.write_text("unchanged")
    (agent.JOB_DIR / "0").mkdir()
    (agent.JOB_DIR / "0" / "ask-context.json").symlink_to(target)
    run_ask(harness)
    assert target.read_text() == "unchanged"


def test_thread_ask_unrelated_question_gets_no_job_output_context(harness):
    question = "what is the vault status on the hub?"
    t = thread(harness, question)
    assert t.args[2] == question
    assert "Job output context" not in t.args[2] and "Investigation task" not in t.args[2]
    assert t.kwargs["max_turns"] == agent._ASK_MAX_TURNS_DEFAULT
    assert t.kwargs["user_question"] == question


POSITIVE = ["why did this job fail?", "what failed?", "explain job E23AB9AE", "why did the last run fail", "what went wrong", "fix this", "what broke?"]


@pytest.mark.parametrize("question", POSITIVE)
def test_thread_ask_job_referring_question_still_gets_job_output_context(harness, question):
    t = thread(harness, question)
    assert "Job output context (last 80 lines of job `e23ab9ae`)" in t.args[2]
    assert "not logged in" in t.args[2]
    assert t.kwargs["max_turns"] >= 40


def test_question_refers_to_job_table():
    for q in ["what is the vault status on the hub?", "show pods in monitoring", "is vault sealed on hostinger", "list the namespaces", "why is keycloak failing on hostinger?", "", None]:
        assert not agent._question_refers_to_job(q, "e23ab9ae")
    for q in POSITIVE + ["explain this", "why did it time out?", "root cause?", "which test failed?"]:
        assert agent._question_refers_to_job(q, "e23ab9ae")
    assert not agent._question_refers_to_job("x", "")


def check_facts(prompt):
    for text in ("namespace `secrets`", "/api/v1/namespaces/secrets/services/vault:8200/proxy/v1/sys/seal-status", "Never use kubectl exec to read Vault status", "Past job output"):
        assert text in prompt
    assert "-n vault" not in prompt


@pytest.mark.parametrize("question", ["what is the vault status on the hub?", "file an issue about the broken thing"])
def test_claude_system_prompt_states_vault_namespace_and_seal_status_path(harness, question):
    run_ask(harness, question)
    cmd = harness[0][0][0]
    check_facts(cmd[cmd.index("--system-prompt") + 1])


def test_gemini_prompt_has_no_cluster_facts_block(harness, monkeypatch):
    prompts = []
    monkeypatch.setattr(agent, "_call_gemini", lambda prompt: prompts.append(prompt) or "ANSWER:\nok")
    (agent.JOB_DIR / "0").mkdir()
    agent._run_cluster_ask("0", "gemini", "plain question", "")
    assert "CLUSTER FACTS" not in prompts[0]


def test_codex_prompt_has_no_cluster_facts_block(harness, monkeypatch):
    monkeypatch.setattr(agent, "_ask_os_sandbox_enabled", lambda: False)
    monkeypatch.setattr(agent, "_read_codex_output", lambda *a: "ok")
    (agent.JOB_DIR / "0").mkdir()
    agent._run_cluster_ask("0", "codex", "plain question", "")
    assert "CLUSTER FACTS" not in harness[0][0][0][-1]


@pytest.mark.parametrize("question", ["plain question", "file an issue about the broken thing"])
def test_claude_env_carries_the_job_dir(harness, question):
    run_ask(harness, question)
    env = harness[0][0][1]
    assert env["K3DM_ASK_JOB_DIR"] == str(agent.JOB_DIR / "0")
    assert "K3DM_FIX_MODE" in env
