import logging
import sys
import importlib
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT / "scripts" / "lib"))
from webhook import agent, config


TRADITIONAL = (
    "When you write Chinese, use Traditional Chinese as written in Taiwan "
    "(zh-TW, 繁體中文) unless the question explicitly asks for Simplified Chinese. "
    "Otherwise answer in the language of the question."
)
SIMPLIFIED = (
    "When you write Chinese, use Simplified Chinese (zh-CN, 简体中文) unless the "
    "question explicitly asks for Traditional Chinese. Otherwise answer in the "
    "language of the question."
)


@pytest.fixture(autouse=True)
def ask_kubeconfig(tmp_path, monkeypatch):
    kubeconfig = tmp_path / "kubeconfig"
    kubeconfig.write_text("stub\n")
    monkeypatch.setenv("K3DM_ASK_KUBECONFIG", str(kubeconfig))
    assert agent._ask_kubeconfig_path() == str(kubeconfig)


def _capture_prompts(monkeypatch, tmp_path, target_agent, question="question"):
    prompts = []
    tmp_path.mkdir(parents=True, exist_ok=True)
    jobs = tmp_path / "jobs"
    jobs.mkdir(exist_ok=True)
    (jobs / "job").mkdir(exist_ok=True)
    monkeypatch.setattr(agent, "JOB_DIR", tmp_path)
    monkeypatch.setattr(agent, "JOB_DIR", jobs)
    monkeypatch.setattr(agent, "_posix_spawn_capture", lambda cmd, *args, **kwargs:
                        prompts.append(cmd[cmd.index("--system-prompt") + 1] if target_agent == "claude"
                                       else cmd[-1]) or ("ANSWER:\nok", False))
    monkeypatch.setattr(agent, "_call_gemini", lambda prompt: prompts.append(prompt) or "ok")
    monkeypatch.setattr(agent, "_notify_job", lambda *args: None)
    monkeypatch.setattr(agent, "_slack_post", lambda *args: None)
    monkeypatch.setattr(agent, "_ensure_ask_kubeconfig", lambda: "stub-kubeconfig")
    monkeypatch.setattr(agent, "_ask_os_sandbox_enabled", lambda: False)
    agent._run_cluster_ask("job", target_agent, question, "", max_turns=1, role="operator")
    return prompts


@pytest.mark.parametrize("mode", ["plain", "filing/fix"])
def test_claude_prompt_requires_traditional_chinese(monkeypatch, tmp_path, mode):
    question = "file an issue about the broken thing" if mode == "filing/fix" else "question"
    prompts = _capture_prompts(monkeypatch, tmp_path, "claude", question)
    assert TRADITIONAL in prompts[0]


def test_gemini_prompt_requires_traditional_chinese(monkeypatch, tmp_path):
    assert TRADITIONAL in _capture_prompts(monkeypatch, tmp_path, "gemini")[0]


def test_codex_prompt_requires_traditional_chinese(monkeypatch, tmp_path):
    assert TRADITIONAL in _capture_prompts(monkeypatch, tmp_path, "codex")[0]


def test_analysis_prompt_requires_traditional_chinese(monkeypatch):
    captured = []
    monkeypatch.setattr(agent, "_ai_candidates", lambda: [("stub", ["stub-ai"])])
    monkeypatch.setattr(agent.os, "posix_spawn",
                        lambda _path, argv, *_args, **_kwargs: captured.append(argv[-1]) or 12345)
    monkeypatch.setattr(agent.os, "waitpid", lambda _pid, _options: (12345, 0))
    agent._call_gemini("analysis input")
    assert TRADITIONAL in captured[0]


def test_reply_script_rule_appears_once_per_prompt(monkeypatch, tmp_path):
    for target in ("claude", "gemini", "codex"):
        prompts = _capture_prompts(monkeypatch, tmp_path / target, target)
        assert prompts
        assert prompts[0].count(TRADITIONAL) == 1
        if target == "claude":
            assert "Be concise — answer will be posted to Slack." in prompts[0]
        elif target == "codex":
            assert "Be concise — your answer will be posted to Slack." in prompts[0]
        else:
            assert "Provide root cause analysis and concrete remediation steps." in prompts[0]


def test_chinese_script_setting(monkeypatch, tmp_path, caplog):
    monkeypatch.delenv("K3DM_ASK_CHINESE_SCRIPT", raising=False)
    importlib.reload(config)
    assert config.ASK_CHINESE_SCRIPT == "zh-TW"
    assert agent._reply_script_rule() == TRADITIONAL
    monkeypatch.setenv("K3DM_ASK_CHINESE_SCRIPT", "zh-CN")
    importlib.reload(config)
    assert agent._reply_script_rule() == SIMPLIFIED
    for target in ("claude", "gemini", "codex"):
        assert SIMPLIFIED in _capture_prompts(monkeypatch, tmp_path / target, target)[0]
    for bad_value in ("zh-tw", "en", ""):
        caplog.clear()
        monkeypatch.setenv("K3DM_ASK_CHINESE_SCRIPT", bad_value)
        with caplog.at_level(logging.WARNING):
            importlib.reload(config)
        assert config.ASK_CHINESE_SCRIPT == "zh-TW"
        assert len(caplog.records) == 1
        assert bad_value in caplog.records[0].message
        assert agent._reply_script_rule() == TRADITIONAL
        assert TRADITIONAL in _capture_prompts(monkeypatch, tmp_path / bad_value, "gemini")[0]


def test_rule_lets_the_question_override(monkeypatch):
    monkeypatch.setattr(agent.config, "ASK_CHINESE_SCRIPT", "zh-TW")
    assert "unless the question explicitly asks for Simplified Chinese" in agent._reply_script_rule()
    monkeypatch.setattr(agent.config, "ASK_CHINESE_SCRIPT", "zh-CN")
    assert "unless the question explicitly asks for Traditional Chinese" in agent._reply_script_rule()
