import os
import stat
import sys
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT / 'scripts' / 'lib'))
from webhook import agent
# Avoid the auth module's import-time Keychain lookup; the helper is stubbed in each test.
from webhook import proc
_real_spawn_capture = proc._spawn_capture_text
proc._spawn_capture_text = lambda *_args, **_kwargs: (1, '', False)
from webhook import auth
proc._spawn_capture_text = _real_spawn_capture


class _TestProxy:
    port = 18181

    def stop(self):
        pass

SECRETS = {
    'SLACK_BOT_TOKEN': 'xoxb-FAKE-ENV-SECRET',
    'SSH_AUTH_SOCK': '/private/tmp/fake-agent.sock',
    'K3DM_WEBHOOK_TOKEN': 'FAKE-WEBHOOK-TOKEN',
    'K3DM_SLACK_WEBHOOK_URL': 'https://hooks.example.invalid/FAKE',
    'AWS_SECRET_ACCESS_KEY': 'FAKE-AWS-SECRET',
    'GITHUB_TOKEN': 'FAKE-GH-TOKEN',
    'VAULT_TOKEN': 'FAKE-VAULT-TOKEN',
    'ANTHROPIC_API_KEY': 'FAKE-API-KEY',
    'K3DM_SMOKE_ARGOCD_PASS': 'FAKE-ARGOCD-PASS',
    'K3DM_HUB_DATA_AGE_IDENTITY': 'AGE-SECRET-KEY-1FAKE',
    'K3DM_PROMOTE_SOCK': '/private/tmp/fake-promote.sock',
    'K3DM_ALERTMANAGER_AUTH_FILE': '/fake/alertmanager-auth',
}
UNLISTED = {
    'SLACK_CHANNEL_ID': 'C0FAKECHAN',
    'K3DM_STATUS_CHANNEL_ID': 'C0FAKESTATUS',
    'K3DM_SLACK_ROLE_MAP': 'FAKE-ROLE-MAP',
    'AMBIENT_UNLISTED': 'FAKE-AMBIENT',
    'CLAUDE_CONFIG_DIR': '/fake/claude-config',
}
KEPT = {'K3DM_ASK_OS_SANDBOX': '1', 'LANG': 'en_US.UTF-8'}
AGY = {'K3DM_AGY_REAL': '/fake/agy-real', 'K3DM_AGENT_LEDGER_DIR': '/fake/ledger', 'K3DM_DISPATCH_SLUG': 'fake-slug'}
DROPPED = {**SECRETS, **UNLISTED}


@pytest.fixture
def env_paths(tmp_path, monkeypatch):
    monkeypatch.setattr(auth, '_spawn_capture_text', lambda *_args, **_kwargs: (_ for _ in ()).throw(AssertionError('real security call')))
    home = tmp_path / 'home'
    home.mkdir()
    monkeypatch.setenv('HOME', str(home))
    kube = home / '.config' / 'k3d-manager' / 'ask-kubeconfig'
    kube.parent.mkdir(parents=True)
    kube.write_text('stub\n')
    monkeypatch.setenv('K3DM_ASK_KUBECONFIG', str(kube))
    monkeypatch.setenv('KUBECONFIG', '/ambient/full-kubeconfig')
    monkeypatch.delenv('CODEX_HOME', raising=False)
    for key, value in {**DROPPED, **KEPT, **AGY}.items():
        monkeypatch.setenv(key, value)
    repo = tmp_path / 'repo'
    repo.mkdir()
    monkeypatch.setattr(agent, 'REPO_ROOT', str(repo))
    assert str(kube).startswith(str(tmp_path)) and Path(agent.REPO_ROOT) == repo
    assert all(os.environ[key] == value for key, value in DROPPED.items())
    return home, kube


def _invoke(monkeypatch, tmp_path, name, kind):
    jobs = tmp_path / 'jobs'
    jobs.mkdir(exist_ok=True)
    (jobs / name).mkdir()
    monkeypatch.setattr(agent, 'JOB_DIR', jobs)
    monkeypatch.setattr(agent, '_notify_job', lambda *args: None)
    monkeypatch.setattr(agent, '_spawn_capture_text', lambda *a, **k: (1, '', False))
    captured = []
    monkeypatch.setattr(agent, '_posix_spawn_capture',
                        lambda cmd, *a, **kw: captured.append((cmd, kw.get('env'))) or ('ANSWER: ok', False))
    agent._run_cluster_ask(name, kind, 'what pods are failing', '', role='operator')
    assert captured, 'the agent child was not spawned'
    return captured[0][1]


def _assert_clean(env, home, kube=None, allow=()):
    for key in DROPPED:
        if key not in allow:
            assert key not in env, key
    joined = ' '.join(value for key, value in env.items() if key not in allow)
    assert not any(value in joined for value in DROPPED.values())
    assert env['HOME'] == str(home)
    assert env['K3DM_ASK_OS_SANDBOX'] == '1' and env['LANG'] == 'en_US.UTF-8'
    if kube is not None:
        assert env['KUBECONFIG'] == str(kube)
    assert os.environ['PATH'] in env['PATH']
    if 'agy' not in allow:
        assert not any(key in env for key in AGY)


def test_claude_child_env_has_no_secrets(env_paths, monkeypatch, tmp_path):
    home, kube = env_paths
    monkeypatch.setenv('CODEX_HOME', str(home / '.codex'))
    env = _invoke(monkeypatch, tmp_path, 'claude', 'claude')
    _assert_clean(env, home, kube, allow=('CLAUDE_CONFIG_DIR',))
    assert env['CLAUDE_CONFIG_DIR'] == '/fake/claude-config'
    assert 'CODEX_HOME' not in env


def test_codex_child_env_has_no_secrets(env_paths, monkeypatch, tmp_path):
    home, kube = env_paths
    monkeypatch.setattr(agent, '_ask_os_sandbox_enabled', lambda: False)
    monkeypatch.setenv('CODEX_HOME', str(home / '.codex'))
    env = _invoke(monkeypatch, tmp_path, 'codex', 'codex')
    _assert_clean(env, home, kube)
    assert env['CODEX_HOME'] == str(home / '.codex')
    assert not {'HTTPS_PROXY', 'HTTP_PROXY', 'https_proxy', 'http_proxy', 'NO_PROXY', 'no_proxy'} & env.keys()


def test_sandboxed_codex_child_env_has_no_secrets(env_paths, monkeypatch, tmp_path):
    home, kube = env_paths
    source = home / '.codex'
    source.mkdir()
    (source / 'auth.json').write_bytes(b'stub')
    (source / 'config.toml').write_text('stub\n')
    monkeypatch.setenv('CODEX_HOME', str(source))
    monkeypatch.setattr(agent, '_ask_os_sandbox_enabled', lambda: True)
    original_access = agent.os.access
    monkeypatch.setattr(agent.os, 'access',
                        lambda path, mode, *a, **k: True if str(path) == '/usr/bin/sandbox-exec'
                        else original_access(path, mode, *a, **k))
    monkeypatch.setattr(agent, '_codex_sandbox_profile', lambda *args: 'profile')
    monkeypatch.setattr(agent.codex_egress, 'start', lambda *_args, **_kwargs: _TestProxy())
    env = _invoke(monkeypatch, tmp_path, 'sandboxed', 'codex')
    _assert_clean(env, home, kube)
    assert env['CODEX_HOME'] == str(home / '.config/k3d-manager/codex-runs/sandboxed/home')
    proxy = env['HTTPS_PROXY']
    assert proxy.startswith('http://127.0.0.1:')
    assert all(env[key] == proxy for key in ('HTTP_PROXY', 'https_proxy', 'http_proxy'))
    assert env['NO_PROXY'] == env['no_proxy'] == 'localhost,127.0.0.1,::1'


def test_analysis_child_env_has_no_secrets(env_paths, monkeypatch, tmp_path):
    home, _ = env_paths
    policy = Path(agent.REPO_ROOT) / 'scripts' / 'etc' / 'webhook' / 'gemini-no-tools.toml'
    policy.parent.mkdir(parents=True)
    policy.write_text('[[rule]]\ntoolName="*"\ndecision="deny"\npriority=999\n')
    monkeypatch.delenv('K3DM_GEMINI_BIN', raising=False)
    monkeypatch.delenv('K3DM_ANALYSIS_MODEL_GEMINI', raising=False)
    monkeypatch.setenv('CODEX_HOME', str(home / '.codex'))
    bin_dir = tmp_path / 'bin'
    bin_dir.mkdir()
    dump = tmp_path / 'child-env.txt'
    fake = bin_dir / 'gemini'
    fake.write_text(f'#!/bin/sh\nenv > "{dump}"\necho ANSWER-OK\n')
    fake.chmod(fake.stat().st_mode | stat.S_IXUSR)
    monkeypatch.setenv('PATH', f"{bin_dir}:{os.environ['PATH']}")
    monkeypatch.setenv('K3DM_AI_BIN_ORDER', 'gemini')
    monkeypatch.setenv('K3DM_AI_TOTAL_BUDGET_S', '30')
    monkeypatch.setattr(auth, '_keychain_secret', lambda service: 'KEYCHAIN-ONLY-KEY')
    assert agent._call_gemini('synthetic prompt') == 'ANSWER-OK'
    child = dict(line.split('=', 1) for line in dump.read_text().splitlines() if '=' in line)
    _assert_clean(child, home, allow=('agy',))
    assert all(child[key] == value for key, value in AGY.items())
    assert str(bin_dir) in child['PATH']
    assert 'KUBECONFIG' not in child and 'CODEX_HOME' not in child
    assert child['TERM'] == 'xterm-256color'
    assert child['GEMINI_API_KEY'] == 'KEYCHAIN-ONLY-KEY'
    assert [key for key in child if agent._AGENT_ENV_SECRET.search(key)] == ['GEMINI_API_KEY']


def test_only_gemini_gets_the_gemini_key(env_paths, monkeypatch, tmp_path):
    monkeypatch.delenv('K3DM_GEMINI_BIN', raising=False)
    monkeypatch.delenv('K3DM_ANALYSIS_MODEL_GEMINI', raising=False)
    repo = Path(agent.REPO_ROOT)
    policy = repo / 'scripts' / 'etc' / 'webhook' / 'gemini-no-tools.toml'
    policy.parent.mkdir(parents=True)
    policy.write_text('[[rule]]\ntoolName="*"\ndecision="deny"\npriority=999\n')
    bin_dir = tmp_path / 'key-bin'
    bin_dir.mkdir()
    gemini_dump = tmp_path / 'gemini-dump'
    agy_dump = tmp_path / 'agy-dump'
    gemini = bin_dir / 'gemini'
    gemini.write_text(f'#!/bin/sh\nenv > "{gemini_dump}"\nprintf "%s\\n" "$@" > "{tmp_path / "gemini-args"}"\nexit 1\n')
    agy = bin_dir / 'agy'
    agy.write_text(f'#!/bin/sh\nenv > "{agy_dump}"\nprintf "%s\\n" "$@" > "{tmp_path / "agy-args"}"\necho AGY-ANSWER\n')
    for path in (gemini, agy):
        path.chmod(path.stat().st_mode | stat.S_IXUSR)
    monkeypatch.setenv('PATH', f"{bin_dir}:{os.environ['PATH']}")
    monkeypatch.setenv('K3DM_AI_BIN_ORDER', 'gemini,agy')
    monkeypatch.setenv('K3DM_AI_TOTAL_BUDGET_S', '30')
    monkeypatch.setenv('GEMINI_API_KEY', 'WEBHOOK-ENV-KEY')
    monkeypatch.setattr(auth, '_keychain_secret', lambda service: 'KEYCHAIN-ONLY-KEY')
    assert agent._call_gemini('synthetic prompt') == 'AGY-ANSWER'
    gemini_env = gemini_dump.read_text()
    agy_env = agy_dump.read_text()
    assert 'GEMINI_API_KEY=KEYCHAIN-ONLY-KEY' in gemini_env
    assert 'WEBHOOK-ENV-KEY' not in gemini_env
    assert 'GEMINI_API_KEY' not in agy_env
    assert 'KEYCHAIN-ONLY-KEY' not in agy_env
    gemini_args = (tmp_path / 'gemini-args').read_text()
    agy_args = (tmp_path / 'agy-args').read_text()
    assert 'KEYCHAIN-ONLY-KEY' not in gemini_args + agy_args
    assert f'--admin-policy\n{policy}\n' in gemini_args  # agent-audit: allow assert-removed the path is checked too, not only the flag


def test_a_pinned_program_gets_no_key(env_paths, monkeypatch, tmp_path):
    env_paths
    bin_dir = tmp_path / 'pinned-bin'
    bin_dir.mkdir()
    dump = tmp_path / 'pinned-env'
    pinned = bin_dir / 'other-agent'
    pinned.write_text(f'#!/bin/sh\nenv > "{dump}"\necho PINNED-ANSWER\n')
    pinned.chmod(pinned.stat().st_mode | stat.S_IXUSR)
    monkeypatch.setenv('K3DM_GEMINI_BIN', str(pinned))
    monkeypatch.setenv('GEMINI_API_KEY', 'WEBHOOK-ENV-KEY')
    monkeypatch.setattr(auth, '_keychain_secret', lambda service: (_ for _ in ()).throw(AssertionError('key read')))
    assert agent._call_gemini('synthetic prompt') == 'PINNED-ANSWER'
    assert 'GEMINI_API_KEY' not in dump.read_text()


def test_agent_env_extra_never_admits_a_secret_name(env_paths, monkeypatch):
    home, _ = env_paths
    monkeypatch.setenv('CODEX_HOME', str(home / '.codex'))
    env = agent._agent_env(tuple(SECRETS) + ('CODEX_HOME',))
    for key in SECRETS:
        assert key not in env, key
    assert env['CODEX_HOME'] == str(home / '.codex')
    assert env['HOME'] == str(home)
