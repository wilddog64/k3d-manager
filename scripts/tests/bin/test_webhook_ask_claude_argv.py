import sys
import pytest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT / "scripts" / "lib"))
from webhook import agent


@pytest.fixture(autouse=True)
def _ask_kubeconfig(tmp_path, monkeypatch):
    kc = tmp_path / "ask-kubeconfig"
    kc.write_text("stub\n")
    monkeypatch.setenv("K3DM_ASK_KUBECONFIG", str(kc))
    assert agent._ask_kubeconfig_path() == str(kc)


def test_claude_prompt_is_after_option_terminator(monkeypatch, tmp_path):
    captured = []
    monkeypatch.setattr(agent, "JOB_DIR", tmp_path)
    monkeypatch.setattr(agent, "_fetch_thread_context", lambda _thread_ts: "prior reply")
    monkeypatch.setattr(agent, "_posix_spawn_capture",
                        lambda cmd, *args, **kwargs: captured.append(cmd) or ("ok", False))
    monkeypatch.setattr(agent, "_notify_job", lambda *args: None)
    monkeypatch.setattr(agent, "_slack_post", lambda *args: None)

    cases = [
        ("plain question", None),
        ("file an issue about the broken thing", None),
        ("follow up question", "THREAD"),
    ]
    for index, (question, thread_ts) in enumerate(cases):
        (tmp_path / str(index)).mkdir()
        agent._run_cluster_ask(str(index), "claude", question, "", thread_ts=thread_ts, max_turns=1)

    assert len(captured) == len(cases)
    for cmd in captured:
        assert cmd[-2] == "--"
        assert "---USER QUESTION START---" in cmd[-1]
        assert cmd[-1] not in cmd[:-2]


def test_parse_observations_strips_cli_preamble_before_answer():
    raw = "Permission allow rule: warning\nANSWER:\nhello"

    answer, filed = agent._parse_gemini_observations(raw)

    assert answer == "hello"
    assert filed == []
    assert "Permission allow rule" not in answer


def test_parse_observations_keeps_observations_after_preamble(monkeypatch, tmp_path):
    monkeypatch.setattr(agent, "REPO_ROOT", tmp_path)
    (tmp_path / "docs" / "bugs").mkdir(parents=True)
    raw = (
        "Permission allow rule: warning\n"
        "ANSWER:\nhello\n\n"
        "OBSERVATIONS:\n- TITLE: t | BODY: b"
    )

    answer, filed = agent._parse_gemini_observations(raw)

    assert answer == "hello"
    assert len(filed) == 1
    assert filed[0].endswith("-t.md")


def test_parse_observations_without_answer_marker_returns_raw_unchanged():
    raw = "Permission allow rule: warning\nhello"

    answer, filed = agent._parse_gemini_observations(raw)

    assert answer == raw
    assert filed == []


def test_parse_observations_ignores_mid_sentence_answer_marker():
    raw = "The answer: ANSWER:\nhello"

    answer, filed = agent._parse_gemini_observations(raw)

    assert answer == raw
    assert filed == []


def _capture_claude_cases(monkeypatch, tmp_path):
    captured = []
    monkeypatch.setenv("HOME", str(tmp_path))
    assert Path.home() == tmp_path
    monkeypatch.setattr(agent, "JOB_DIR", tmp_path)
    monkeypatch.setattr(agent, "_fetch_thread_context", lambda _thread_ts: "prior reply")
    monkeypatch.setattr(agent, "_posix_spawn_capture",
                        lambda cmd, *args, **kwargs: captured.append((cmd, kwargs["env"])) or ("ok", False))
    monkeypatch.setattr(agent, "_notify_job", lambda *args: None)
    monkeypatch.setattr(agent, "_slack_post", lambda *args: None)
    cases = [("plain question", "admin"), ("file an issue about the broken thing", "admin"),
             ("restart the argocd-server deployment", "operator")]
    assert not agent._is_filing_request(cases[0][0])
    assert agent._is_filing_request(cases[1][0])
    assert agent._fix_mode_enabled(cases[2][0], "operator")
    for index, (question, role) in enumerate(cases):
        (tmp_path / str(index)).mkdir()
        agent._run_cluster_ask(str(index), "claude", question, "", max_turns=1, role=role)
    assert len(captured) == 3
    return captured


def test_claude_argv_limits_tools_settings_and_mcp(monkeypatch, tmp_path):
    for index, (cmd, _) in enumerate(_capture_claude_cases(monkeypatch, tmp_path)):
        end = cmd.index("--")
        for option in ("--tools", "--strict-mcp-config", "--setting-sources"):
            assert cmd.index(option) < end
        tools = cmd[cmd.index("--tools") + 1]
        assert tools == ("Bash,Write" if index == 1 else "Bash")
        assert cmd[cmd.index("--tools") + 2].startswith("-")
        assert not any(name in tools for name in ("Read", "Edit", "Task", "WebSearch", "WebFetch", "NotebookEdit"))
        assert cmd[cmd.index("--setting-sources") + 1] == ""
        assert cmd[-2] == "--"


def test_claude_filing_write_is_confined_to_docs_issues(monkeypatch, tmp_path):
    for index, (cmd, _) in enumerate(_capture_claude_cases(monkeypatch, tmp_path)):
        pos = cmd.index("--allowedTools")
        assert pos < cmd.index("--")
        assert cmd[pos + 1] == ("Bash,Edit(docs/issues/**)" if index == 1 else "Bash")
        assert cmd[pos + 2].startswith("-")


def test_claude_model_effort_and_telemetry_are_pinned(monkeypatch, tmp_path):
    monkeypatch.setenv("CLAUDE_CODE_DISABLE_TELEMETRY", "0")
    monkeypatch.delenv("DISABLE_ERROR_REPORTING", raising=False)
    monkeypatch.setenv("CLAUDE_CODE_SHELL", "/bin/bash")
    monkeypatch.setenv("CLAUDE_CODE_SHELL_PREFIX", "/usr/bin/env")
    for cmd, env in _capture_claude_cases(monkeypatch, tmp_path):
        assert cmd[cmd.index("--model") + 1] == "opus"
        assert cmd[cmd.index("--effort") + 1] == "medium"
        assert env["CLAUDE_CODE_DISABLE_TELEMETRY"] == "1"
        assert env["DISABLE_ERROR_REPORTING"] == "1"
        assert env["CLAUDE_CODE_SHELL"] == env["SHELL"]
        assert env["SHELL"].endswith(".ask-sandbox/bash")
        assert "CLAUDE_CODE_SHELL_PREFIX" not in env
        assert "K3DM_ASK_JOB_DIR" in env and "K3DM_FIX_MODE" in env
