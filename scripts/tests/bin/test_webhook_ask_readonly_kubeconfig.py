import os
import threading
import time
import sys
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT / 'scripts' / 'lib'))
from webhook import agent


class _TestProxy:
    port = 18181

    def stop(self):
        pass


@pytest.fixture
def paths(tmp_path, monkeypatch):
    monkeypatch.setattr(agent.codex_egress, 'start', lambda *_args, **_kwargs: _TestProxy())
    home = tmp_path / 'home'
    home.mkdir()
    monkeypatch.setenv('HOME', str(home))
    kube = home / '.config' / 'k3d-manager' / 'ask-kubeconfig'
    monkeypatch.setenv('K3DM_ASK_KUBECONFIG', str(kube))
    monkeypatch.setenv('KUBECONFIG', '/ambient/kubeconfig')
    assert str(kube).startswith(str(tmp_path))
    assert agent._ask_kubeconfig_path() == str(kube)
    return home, kube


def _sandbox_on(monkeypatch, agent, present=True):
    monkeypatch.setattr(agent, '_ask_os_sandbox_enabled', lambda: True)
    original_access = agent.os.access
    monkeypatch.setattr(
        agent.os, 'access',
        lambda path, mode, *a, **k: present if str(path) == '/usr/bin/sandbox-exec' else original_access(path, mode, *a, **k))


def test_missing_kubeconfig_does_not_fall_back(paths, monkeypatch):
    monkeypatch.setattr(agent, '_spawn_capture_text', lambda *a, **k: (1, '', False))
    assert agent._ensure_ask_kubeconfig() == ''


def test_fresh_kubeconfig_is_used_without_refresh(paths, monkeypatch):
    _, kube = paths
    kube.parent.mkdir(parents=True)
    kube.write_text('stub\n')
    monkeypatch.setattr(agent, '_spawn_capture_text', lambda *a, **k: pytest.fail('unexpected refresh'))
    assert agent._ensure_ask_kubeconfig() == str(kube)


def test_codex_profile_refuses_unsafe_grants(paths, monkeypatch, tmp_path):
    home, kube = paths
    protected = home / '.kube'
    protected.mkdir()
    kube.parent.mkdir(parents=True)
    kube.write_text('stub\n')
    repo = tmp_path / 'repo'
    repo.mkdir()
    job = tmp_path / 'job'
    job.mkdir()
    codex = home / '.codex'
    codex.mkdir()
    monkeypatch.setattr(agent, 'REPO_ROOT', str(repo))
    monkeypatch.setenv('CODEX_HOME', str(codex))
    assert agent._codex_sandbox_profile(job, str(kube), 18181)  # agent-audit: allow assert-removed same assertions, new required proxy_port argument (codex egress P1 spec)
    for unsafe in (protected, home / '.config', home):
        monkeypatch.setenv('CODEX_HOME', str(unsafe))
        assert agent._ask_safe_grant(unsafe) == ''
        assert agent._codex_sandbox_profile(job, str(kube), 18181) == ''
    monkeypatch.setenv('CODEX_HOME', str(codex))
    link = home / 'link'
    link.symlink_to(protected, target_is_directory=True)
    for unsafe in (str(link / 'child'), str(link) + '/.'):
        assert agent._ask_safe_grant(unsafe) == ''
        assert agent._codex_sandbox_profile(unsafe, str(kube), 18181) == ''
    cache = Path(agent._ask_kube_cache_dir())
    cache.parent.mkdir(parents=True)
    cache.symlink_to(protected, target_is_directory=True)
    assert agent._ask_safe_grant(cache) == ''
    profile = agent._codex_sandbox_profile(job, str(kube), 18181)
    assert profile
    assert str(cache) not in profile and str(protected) not in profile


def test_codex_profile_does_not_create_cache_through_symlink(paths, monkeypatch, tmp_path):
    home, kube = paths
    protected = home / '.kube'
    protected.mkdir()
    parent = home / '.local' / 'share'
    parent.mkdir(parents=True)
    (parent / 'k3d-manager').symlink_to(protected, target_is_directory=True)
    run = tmp_path / 'run'
    run.mkdir()
    profile = agent._codex_sandbox_profile(run, str(kube), 18181)
    assert profile and str(agent._ask_kube_cache_dir()) not in profile
    assert not (protected / 'ask-kube-cache').exists()


def invoke(monkeypatch, tmp_path, name, question, kind='claude'):
    job_root = tmp_path / 'jobs'
    job_root.mkdir(exist_ok=True)
    job = job_root / name
    job.mkdir()
    monkeypatch.setattr(agent, 'JOB_DIR', job_root)
    monkeypatch.setattr(agent, '_notify_job', lambda *args: None)
    monkeypatch.setattr(agent, '_spawn_capture_text', lambda *a, **k: (1, '', False))
    captured = []
    monkeypatch.setattr(agent, '_posix_spawn_capture', lambda cmd, *a, **kw: captured.append((cmd, kw.get('env'))) or ('ANSWER: ok', False))
    agent._run_cluster_ask(name, kind, question, '', role='operator')
    return captured, (job / 'output').read_text()


def test_claude_env_and_prompts(paths, monkeypatch, tmp_path):
    _, kube = paths
    kube.parent.mkdir(parents=True)
    kube.write_text('stub\n')
    for index, question in enumerate(('what pods are failing', 'fix the restarting pod', 'file an issue about the vault pod')):
        captured, _ = invoke(monkeypatch, tmp_path, str(index), question)
        assert captured[0][1]['KUBECONFIG'] == str(kube)
        prompt = ' '.join(captured[0][0])
        assert 'not reachable from /ask' in prompt
        assert 'any context' not in prompt
        if index == 1:
            assert 'you cannot change the cluster' in prompt
            assert '/k3dm make fix-restart' in prompt
            assert 'kubectl rollout restart' not in prompt


def test_codex_env_carries_the_ask_kubeconfig(paths, monkeypatch, tmp_path):
    _, kube = paths
    kube.parent.mkdir(parents=True)
    kube.write_text('stub\n')
    monkeypatch.setattr(agent, '_ask_os_sandbox_enabled', lambda: False, raising=False)
    captured, _ = invoke(monkeypatch, tmp_path, 'codex', 'what pods are failing', 'codex')
    assert captured[0][1]['KUBECONFIG'] == str(kube)
    assert '--dangerously-bypass-approvals-and-sandbox' not in captured[0][0]


def test_missing_kubeconfig_fails_closed(paths, monkeypatch, tmp_path):
    for name in ('claude', 'codex'):
        captured, output = invoke(monkeypatch, tmp_path, name, 'what pods are failing', name)
        assert not captured
        assert 'no read-only kubeconfig' in output


def test_concurrent_asks_refresh_once(paths, monkeypatch):
    _, kube = paths
    kube.parent.mkdir(parents=True)
    kube.write_text("stub\n")
    os.utime(kube, (time.time() - 13 * 3600,) * 2)
    entered = threading.Event()
    second_started = threading.Event()
    calls = []

    def refresh(*args, **kwargs):
        calls.append(args)
        entered.set()
        assert second_started.wait(5)
        time.sleep(0.1)
        os.utime(kube, None)
        return 0, "", False

    monkeypatch.setattr(agent, "_spawn_capture_text", refresh)
    one = threading.Thread(target=agent._ensure_ask_kubeconfig)
    def second():
        second_started.set()
        agent._ensure_ask_kubeconfig()
    two = threading.Thread(target=second)
    one.start()
    assert entered.wait(5)
    two.start()
    one.join(5)
    two.join(5)
    assert not one.is_alive() and not two.is_alive()
    assert len(calls) == 1


def test_refresh_spawn_oserror_is_contained(paths, monkeypatch):
    _, kube = paths
    def fail(*args, **kwargs):
        raise FileNotFoundError()
    monkeypatch.setattr(agent, "_spawn_capture_text", fail)
    assert agent._ensure_ask_kubeconfig() == ""
    kube.parent.mkdir(parents=True)
    kube.write_text("stub\n")
    os.utime(kube, (time.time() - 13 * 3600,) * 2)
    assert agent._ensure_ask_kubeconfig() == str(kube)


def test_missing_kubeconfig_refresh_success_is_used(paths, monkeypatch):
    _, kube = paths
    def refresh(*args, **kwargs):
        kube.parent.mkdir(parents=True)
        kube.write_text("stub\n")
        return 0, "", False
    monkeypatch.setattr(agent, "_spawn_capture_text", refresh)
    assert agent._ensure_ask_kubeconfig() == str(kube)


def test_ensure_never_returns_a_home_kube_path(paths, monkeypatch):
    home, _ = paths
    monkeypatch.delenv("K3DM_ASK_KUBECONFIG", raising=False)
    target = home / ".kube" / "config"
    target.parent.mkdir()
    target.write_text("stub\n")
    monkeypatch.setattr(agent, "_spawn_capture_text", lambda *a, **kw: (1, "", False))
    assert agent._ensure_ask_kubeconfig() == ""


def test_empty_and_symlinked_kubeconfig_are_unusable(paths, monkeypatch):
    home, kube = paths
    kube.parent.mkdir(parents=True)
    kube.touch()
    monkeypatch.setattr(agent, "_spawn_capture_text", lambda *a, **kw: (1, "", False))
    assert agent._ensure_ask_kubeconfig() == ""
    kube.unlink()
    target = home / "target"
    target.write_text("stub\n")
    kube.symlink_to(target)
    assert agent._ensure_ask_kubeconfig() == ""
    kube.unlink()
    kube.write_text("stub\n")
    assert agent._ensure_ask_kubeconfig() == str(kube)


def test_codex_outer_sandbox_and_failure(paths, monkeypatch, tmp_path):
    _, kube = paths
    kube.parent.mkdir(parents=True)
    kube.write_text("stub\n")
    _sandbox_on(monkeypatch, agent)
    source = Path.home() / ".codex"
    source.mkdir()
    (source / "auth.json").write_text("stub\n")
    monkeypatch.setenv("CODEX_HOME", str(source))
    monkeypatch.setattr(agent, "_codex_sandbox_profile", lambda *args: "profile")
    captured, _ = invoke(monkeypatch, tmp_path, "outer", "what pods are failing", "codex")
    assert captured[0][0][:3] == ["/usr/bin/sandbox-exec", "-p", "profile"]
    assert "--dangerously-bypass-approvals-and-sandbox" in captured[0][0]
    monkeypatch.setattr(agent, "_codex_sandbox_profile", lambda *args: "")
    captured, output = invoke(monkeypatch, tmp_path, "failed", "what pods are failing", "codex")
    assert not captured
    assert "could not sandbox codex" in output


def test_codex_refuses_when_sandbox_exec_is_missing(paths, monkeypatch, tmp_path):
    home, kube = paths
    kube.parent.mkdir(parents=True)
    kube.write_text('stub\n')
    source = home / '.codex'
    source.mkdir()
    (source / 'auth.json').write_text('stub\n')
    monkeypatch.setenv('CODEX_HOME', str(source))
    _sandbox_on(monkeypatch, agent, present=False)
    captured, output = invoke(monkeypatch, tmp_path, 'missing', 'what pods are failing', 'codex')
    assert not captured
    assert 'could not sandbox codex' in output
    assert not (home / '.config/k3d-manager/codex-runs/missing').exists()


def test_codex_profile_denies_home_for_real(paths, monkeypatch):
    import subprocess

    if sys.platform != 'darwin' or not os.access('/usr/bin/sandbox-exec', os.X_OK):
        pytest.skip('Darwin sandbox unavailable')
    probe = subprocess.run(['/usr/bin/sandbox-exec', '-p', '(version 1)(allow default)', '/usr/bin/true'], capture_output=True, text=True)
    if probe.returncode and 'sandbox_apply' in probe.stderr:
        pytest.skip('nested sandbox; Claude runs this outside')
    assert probe.returncode == 0
    home, kube = paths
    repo = home / 'repo'
    job = home / 'job'
    repo.mkdir()
    job.mkdir()
    kube.parent.mkdir(parents=True)
    kube.write_text('ASK_CANARY\n')
    hidden = home / '.kube'
    hidden.mkdir()
    (hidden / 'config').write_text('KUBE_CANARY\n')
    monkeypatch.setattr(agent, 'REPO_ROOT', str(repo))
    monkeypatch.setenv('CODEX_HOME', str(home / '.codex'))
    profile = agent._codex_sandbox_profile(job, str(kube), 18181)
    assert profile
    read = subprocess.run(['/usr/bin/sandbox-exec', '-p', profile, '/bin/cat', str(hidden / 'config')], capture_output=True, text=True)
    assert read.returncode != 0 and 'Operation not permitted' in read.stderr
    assert 'KUBE_CANARY' not in read.stdout
    allowed = subprocess.run(['/usr/bin/sandbox-exec', '-p', profile, '/bin/cat', str(kube)], capture_output=True, text=True)
    assert allowed.returncode == 0 and 'ASK_CANARY' in allowed.stdout
    write = subprocess.run(['/usr/bin/sandbox-exec', '-p', profile, '/usr/bin/touch', str(job / 'written')], capture_output=True, text=True)
    assert write.returncode == 0 and (job / 'written').exists()


def test_stale_kubeconfig_refresh_failure_uses_old_file(paths, monkeypatch):
    _, kube = paths
    kube.parent.mkdir(parents=True)
    kube.write_text('stub\n')
    calls = []
    monkeypatch.setattr(agent, '_spawn_capture_text', lambda *a, **k: calls.append(a) or (1, '', False))
    assert agent._ensure_ask_kubeconfig() == str(kube)
    assert not calls
    os.utime(kube, (time.time() - 13 * 3600,) * 2)
    assert agent._ensure_ask_kubeconfig() == str(kube)
    assert len(calls) == 1
    assert calls[0][0][-2:] == [str(Path(agent.REPO_ROOT) / 'bin' / 'k3dm-ask-kubeconfig'), 'refresh']


def test_filing_fix_prompt_records_proposal(paths, monkeypatch, tmp_path):
    _, kube = paths
    kube.parent.mkdir(parents=True)
    kube.write_text('stub\n')
    captured, _ = invoke(monkeypatch, tmp_path, 'filing-fix', 'fix the vault pod and file an issue')
    prompt = ' '.join(captured[0][0])
    assert 'Fix proposed' in prompt and '## Fix Proposed' in prompt
    assert '## Fix Applied' not in prompt
    assert 'fix-sync and fix-force-sync take no FIX_CONTEXT' in prompt


def test_unsafe_codex_home_fails_ask_closed(paths, monkeypatch, tmp_path):
    home, kube = paths
    kube.parent.mkdir(parents=True)
    kube.write_text('stub\n')
    protected = home / '.kube'
    protected.mkdir()
    repo = home / 'repo'
    repo.mkdir()
    monkeypatch.setattr(agent, 'REPO_ROOT', str(repo))
    _sandbox_on(monkeypatch, agent)
    for index, bad in enumerate((protected, home / '.config', home)):
        monkeypatch.setenv('CODEX_HOME', str(bad))
        captured, output = invoke(monkeypatch, tmp_path, str(index), 'what pods are failing', 'codex')
        assert not captured
        assert 'could not sandbox codex' in output
    source = home / '.codex'
    source.mkdir()
    (source / 'auth.json').write_text('stub\n')
    monkeypatch.setenv('CODEX_HOME', str(source))
    captured, _ = invoke(monkeypatch, tmp_path, 'safe', 'what pods are failing', 'codex')
    assert captured


def test_safe_grant_edge_cases(paths, tmp_path):
    home, _ = paths
    elsewhere = home / 'elsewhere'
    elsewhere.mkdir()
    link = home / 'link'
    link.symlink_to(elsewhere, target_is_directory=True)
    for path in ('/', 'relative', home / '.k3dm' / 'x', home / 'Library/Keychains', link):
        assert agent._ask_safe_grant(path) == ''
    assert agent._ask_safe_grant(elsewhere) == str(elsewhere)
    if sys.platform == 'darwin':
        import tempfile
        import shutil
        p = tempfile.mkdtemp(dir='/tmp')
        try:
            assert agent._ask_safe_grant(p) == os.path.realpath(p)
        finally:
            shutil.rmtree(p)


def test_unsafe_kubeconfig_path_is_never_used_or_refreshed(paths, monkeypatch):
    home, _ = paths
    target = home / '.kube/config'
    target.parent.mkdir()
    target.write_text('stub\n')
    calls = []
    monkeypatch.setattr(agent, '_spawn_capture_text', lambda *a, **k: calls.append(a) or (1, '', False))
    for p in (str(target), str(target), 'relative'):
        monkeypatch.setenv('K3DM_ASK_KUBECONFIG', p)
        assert agent._ensure_ask_kubeconfig() == ''
        os.utime(target, (time.time() - 13 * 3600,) * 2)
    assert not calls


def test_codex_runs_with_a_job_scoped_home(paths, monkeypatch, tmp_path):
    home, kube = paths
    kube.parent.mkdir(parents=True)
    kube.write_text('stub\n')
    source = home / '.codex'
    source.mkdir()
    (source / 'auth.json').write_bytes(b'CANARY')
    (source / 'config.toml').write_text('stub\n')
    jobs = tmp_path / 'jobs'
    jobs.mkdir()
    job = jobs / 'one'
    job.mkdir()
    monkeypatch.setenv('CODEX_HOME', str(source))
    monkeypatch.setattr(agent, 'JOB_DIR', jobs)
    _sandbox_on(monkeypatch, agent)
    monkeypatch.setattr(agent, '_notify_job', lambda *a: None)
    monkeypatch.setattr(agent, '_spawn_capture_text', lambda *a, **k: (1, '', False))
    captured = []
    def record(cmd, *args, **kwargs):
        env = kwargs['env']
        root = home / '.config/k3d-manager/codex-runs/one'
        assert not (job / 'codex').exists()
        assert env['CODEX_HOME'] == str(root / 'home')
        assert env['TMPDIR'] == str(root / 'tmp') + '/'
        assert cmd[cmd.index('--output-last-message') + 1] == str(root / 'out/last_message.txt')
        auth = root / 'home/auth.json'
        assert auth.read_bytes() == (source / 'auth.json').read_bytes()
        assert auth.stat().st_mode & 0o777 == 0o600
        config = root / 'home/config.toml'
        assert config.read_bytes() == (source / 'config.toml').read_bytes()
        assert config.stat().st_mode & 0o777 == 0o600
        captured.append(cmd)
        return 'ANSWER: ok', False
    monkeypatch.setattr(agent, '_posix_spawn_capture', record)
    agent._run_cluster_ask('one', 'codex', 'what pods are failing', '', role='reader')
    assert captured
    assert not (job / 'codex').exists()
    assert not (home / '.config/k3d-manager/codex-runs/one').exists()
    (source / 'auth.json').unlink()
    (jobs / 'two').mkdir()
    agent._run_cluster_ask('two', 'codex', 'what pods are failing', '', role='reader')
    assert len(captured) == 1
    assert 'could not sandbox codex' in (jobs / 'two/output').read_text()
    assert not (jobs / 'two/codex').exists()
    assert not (home / '.config/k3d-manager/codex-runs/two').exists()


def test_codex_output_symlink_is_not_followed(paths, tmp_path):
    home, _ = paths
    protected = home / '.kube'
    protected.mkdir()
    (protected / 'config').write_text('KUBE_CANARY')
    (protected / 'last_message.txt').write_text('KUBE_CANARY')
    out = tmp_path / 'out'
    out.mkdir()
    file = out / 'last_message.txt'
    file.write_text('safe')
    assert agent._read_codex_output(out) == 'safe'
    file.write_bytes(b'x' * (agent._CODEX_OUTPUT_MAX + 10))
    assert len(agent._read_codex_output(out)) == agent._CODEX_OUTPUT_MAX
    file.unlink()
    file.symlink_to(protected / 'config')
    assert agent._read_codex_output(out) is None
    file.unlink()
    os.mkfifo(file)
    assert agent._read_codex_output(out) is None
    file.unlink()
    out.rmdir()
    out.symlink_to(protected, target_is_directory=True)
    assert agent._read_codex_output(out) is None


def test_codex_without_outer_sandbox_keeps_its_own(paths, monkeypatch, tmp_path):
    home, kube = paths
    kube.parent.mkdir(parents=True)
    kube.write_text('stub\n')
    source = home / '.codex'
    monkeypatch.setenv('CODEX_HOME', str(source))
    monkeypatch.setattr(agent, '_ask_os_sandbox_enabled', lambda: False)
    captured, _ = invoke(monkeypatch, tmp_path, 'plain', 'what pods are failing', 'codex')
    cmd, env = captured[0]
    assert cmd[0] == 'codex' and '--dangerously-bypass-approvals-and-sandbox' not in cmd
    assert env['CODEX_HOME'] == str(source)
    assert not (tmp_path / 'jobs/plain/codex').exists()
    monkeypatch.delenv('CODEX_HOME')
    captured, _ = invoke(monkeypatch, tmp_path, 'plain-absent', 'what pods are failing', 'codex')
    assert captured[0][0][0] == 'codex'
    assert 'CODEX_HOME' not in captured[0][1]
    assert not (tmp_path / 'jobs/plain-absent/codex').exists()


def test_gemini_early_return_releases_semaphore(paths, monkeypatch, tmp_path):
    jobs = tmp_path / 'jobs'
    jobs.mkdir()
    for name in ('one', 'two'):
        (jobs / name).mkdir()
    monkeypatch.setattr(agent, 'JOB_DIR', jobs)
    monkeypatch.setattr(agent, '_notify_job', lambda *a: None)
    calls = []
    monkeypatch.setattr(agent, '_call_gemini', lambda prompt: calls.append(prompt) or 'ANSWER: ok')
    for name in ('one', 'two'):
        agent._run_cluster_ask(name, 'gemini', 'what pods are failing', '')
        assert 'already running' not in (jobs / name / 'output').read_text()
    assert len(calls) == 2


def test_codex_profile_denies_writes_for_real(paths, monkeypatch, tmp_path):
    import subprocess
    if sys.platform != 'darwin' or not os.access('/usr/bin/sandbox-exec', os.X_OK):
        pytest.skip('Darwin sandbox unavailable')
    probe = subprocess.run(['/usr/bin/sandbox-exec', '-p', '(version 1)(allow default)', '/usr/bin/true'], capture_output=True, text=True)
    if probe.returncode and 'sandbox_apply' in probe.stderr:
        pytest.skip('nested sandbox; Claude runs this outside')
    assert probe.returncode == 0
    home, kube = paths
    kube.parent.mkdir(parents=True)
    kube.write_text('stub\n')
    repo = home / 'repo'
    repo.mkdir()
    job = home / 'job'
    out = job / 'codex/out'
    out.mkdir(parents=True)
    canary = home / 'canary'
    canary.write_text('canary')
    monkeypatch.setattr(agent, 'REPO_ROOT', str(repo))
    profile = agent._codex_sandbox_profile(job / 'codex', str(kube), 18181)
    assert profile
    def write(p):
        return subprocess.run(['/usr/bin/sandbox-exec', '-p', profile, '/bin/sh', '-c',
                               'printf x > "$1"', 'sh', str(p)], capture_output=True)
    assert write(tmp_path / 'outside').returncode != 0
    assert write(job / 'planted').returncode != 0
    assert write(out / 'allowed').returncode == 0
    control = tmp_path / 'acl-control'
    control.mkdir()
    positive = subprocess.run(['/bin/chmod', '+a', 'everyone deny list,search', str(control)], capture_output=True)
    assert positive.returncode == 0
    assert subprocess.run(['/bin/chmod', '-N', str(control)], capture_output=True).returncode == 0
    acl = subprocess.run(['/usr/bin/sandbox-exec', '-p', profile, '/bin/chmod', '+a',
                          'everyone deny list,search', str(out)], capture_output=True)
    if acl.returncode == 0:
        subprocess.run(['/bin/chmod', '-N', str(out)], capture_output=True, check=True)
    assert acl.returncode != 0
    assert subprocess.run(['/usr/bin/sandbox-exec', '-p', profile, '/usr/bin/chflags' , 'uchg', str(out / 'allowed')], capture_output=True).returncode != 0
    assert subprocess.run(['/usr/bin/sandbox-exec', '-p', profile, '/bin/ln', str(canary), str(out / 'h')], capture_output=True).returncode != 0
    assert subprocess.run(['/usr/bin/sandbox-exec', '-p', profile, '/bin/cp', '-c', str(canary), str(out / 'c')], capture_output=True).returncode != 0
    assert not (out / 'h').exists() and not (out / 'c').exists()
    assert subprocess.run(['/usr/bin/sandbox-exec', '-p', profile, '/bin/cat', str(canary)], capture_output=True).returncode != 0


def test_codex_source_cannot_read_login_from_protected_directory(paths, monkeypatch, tmp_path):
    home, _ = paths
    source = home / '.kube'
    source.mkdir()
    (source / 'auth.json').write_text('CANARY')
    job = tmp_path / 'job'
    job.mkdir()
    monkeypatch.setenv('CODEX_HOME', str(source))
    assert agent._prepare_codex_home('source-test') is None
    assert not (home / '.config/k3d-manager/codex-runs/source-test').exists()
    assert not (job / 'codex').exists()


@pytest.mark.parametrize('mode', ['file-link', 'dir-link', 'fifo', 'regular'])
def test_codex_spawn_output_never_follows_links(paths, monkeypatch, tmp_path, mode):
    home, kube = paths
    kube.parent.mkdir(parents=True)
    kube.write_text('stub\n')
    source = home / '.codex'
    source.mkdir()
    (source / 'auth.json').write_text('stub\n')
    protected = home / '.kube'
    protected.mkdir()
    (protected / 'config').write_text('KUBE_CANARY')
    (protected / 'last_message.txt').write_text('KUBE_CANARY')
    jobs = tmp_path / 'jobs'
    jobs.mkdir()
    job = jobs / 'one'
    job.mkdir()
    monkeypatch.setenv('CODEX_HOME', str(source))
    monkeypatch.setattr(agent, 'JOB_DIR', jobs)
    _sandbox_on(monkeypatch, agent)
    monkeypatch.setattr(agent, '_notify_job', lambda *a: None)
    monkeypatch.setattr(agent, '_spawn_capture_text', lambda *a, **kw: (1, '', False))
    def record(cmd, *args, **kwargs):
        output = Path(cmd[cmd.index('--output-last-message') + 1])
        if mode == 'file-link':
            output.symlink_to(protected / 'config')
        elif mode == 'dir-link':
            output.parent.rmdir()
            output.parent.symlink_to(protected, target_is_directory=True)
        elif mode == 'fifo':
            os.mkfifo(output)
        else:
            output.write_text('ANSWER: SAFE')
        return 'ANSWER: fallback', False
    monkeypatch.setattr(agent, '_posix_spawn_capture', record)
    thread = threading.Thread(target=agent._run_cluster_ask, args=('one', 'codex', 'what pods are failing', ''), daemon=True)
    thread.start()
    thread.join(3)
    assert not thread.is_alive()
    result = (job / 'output').read_text()
    assert 'KUBE_CANARY' not in result
    assert ('SAFE' if mode == 'regular' else 'fallback') in result
    assert not (job / 'codex').exists()
    assert not (home / '.config/k3d-manager/codex-runs/one').exists()


def test_safe_grant_case_folded(paths):
    home, _ = paths
    for path in (home / '.KUBE/config', home / 'library/KEYCHAINS/x', home / '.K3DM'):
        assert agent._ask_safe_grant(path) == ''
    assert agent._ask_safe_grant(home / 'safe') != ''


def test_ensure_returns_resolved_path(paths, monkeypatch):
    import tempfile
    if sys.platform != 'darwin':
        pytest.skip('Darwin only')
    with tempfile.TemporaryDirectory(dir='/tmp') as d:
        kube = Path(d) / 'ask'
        kube.write_text('stub\n')
        monkeypatch.setenv('K3DM_ASK_KUBECONFIG', str(kube))
        monkeypatch.setattr(agent, '_spawn_capture_text', lambda *a, **k: pytest.fail('unexpected refresh'))
        assert agent._ensure_ask_kubeconfig() == os.path.realpath(kube)


def test_prepare_does_not_delete_an_existing_run(paths, monkeypatch):
    home, _ = paths
    source = home / '.codex'
    source.mkdir()
    (source / 'auth.json').write_text('stub\n')
    monkeypatch.setenv('CODEX_HOME', str(source))
    root = home / '.config/k3d-manager/codex-runs/one'
    root.mkdir(parents=True)
    (root / 'marker').write_text('safe')
    created = agent._prepare_codex_home('fresh')
    assert created == root.parent / 'fresh'
    agent._remove_codex_root(created)
    assert agent._prepare_codex_home('one') is None
    assert (root / 'marker').read_text() == 'safe'


def test_codex_stale_runs_are_swept(paths, monkeypatch):
    home, _ = paths
    source = home / '.codex'
    source.mkdir()
    (source / 'auth.json').write_text('stub\n')
    monkeypatch.setenv('CODEX_HOME', str(source))
    parent = home / '.config/k3d-manager/codex-runs'
    parent.mkdir(parents=True)
    stale = parent / 'stale'
    stale.mkdir()
    os.utime(stale, (time.time() - 7200,) * 2)
    fresh = parent / 'fresh'
    fresh.mkdir()
    target = home / 'target'
    target.mkdir()
    (target / 'marker').write_text('safe')
    link = parent / 'link'
    link.symlink_to(target, target_is_directory=True)
    root = agent._prepare_codex_home('new')
    assert root == parent / 'new'
    assert not stale.exists() and fresh.is_dir() and link.is_symlink()
    assert (target / 'marker').read_text() == 'safe'
    agent._remove_codex_root(root)


def test_codex_run_folder_is_outside_job_dir(paths, monkeypatch, tmp_path):
    home, kube = paths
    kube.parent.mkdir(parents=True)
    kube.write_text('stub\n')
    source = home / '.codex'
    source.mkdir()
    (source / 'auth.json').write_text('stub\n')
    monkeypatch.setenv('CODEX_HOME', str(source))
    _sandbox_on(monkeypatch, agent)
    jobs = tmp_path / 'jobs'
    jobs.mkdir()
    (jobs / 'one').mkdir()
    monkeypatch.setattr(agent, 'JOB_DIR', jobs)
    monkeypatch.setattr(agent, '_notify_job', lambda *a: None)
    monkeypatch.setattr(agent, '_spawn_capture_text', lambda *a, **kw: (1, '', False))
    calls = []
    def record(cmd, *args, **kwargs):
        expected = home / '.config/k3d-manager/codex-runs/one'
        assert kwargs['env']['CODEX_HOME'] == str(expected / 'home')
        assert not (jobs / 'one/codex').exists()
        calls.append(cmd)
        return 'ANSWER: ok', False
    monkeypatch.setattr(agent, '_posix_spawn_capture', record)
    agent._run_cluster_ask('one', 'codex', 'what pods are failing', '')
    assert len(calls) == 1
    assert not (home / '.config/k3d-manager/codex-runs/one').exists()
    assert agent._prepare_codex_home('../bad') is None
    assert agent._prepare_codex_home('bad/id') is None
    for invalid in ('bad/id', 'one..two'):
        invalid_job = jobs / invalid
        invalid_job.mkdir(parents=True)
        agent._run_cluster_ask(invalid, 'codex', 'what pods are failing', '')
        assert 'could not sandbox codex' in (invalid_job / 'output').read_text()
        assert len(calls) == 1


def test_codex_cleanup_survives_locked_folders(paths, monkeypatch, tmp_path):
    home, kube = paths
    kube.parent.mkdir(parents=True)
    kube.write_text('stub\n')
    source = home / '.codex'
    source.mkdir()
    (source / 'auth.json').write_text('stub\n')
    monkeypatch.setenv('CODEX_HOME', str(source))
    _sandbox_on(monkeypatch, agent)
    jobs = tmp_path / 'jobs'
    jobs.mkdir()
    (jobs / 'one').mkdir()
    monkeypatch.setattr(agent, 'JOB_DIR', jobs)
    monkeypatch.setattr(agent, '_notify_job', lambda *a: None)
    monkeypatch.setattr(agent, '_spawn_capture_text', lambda *a, **kw: (1, '', False))
    calls = []
    def record(cmd, *args, **kwargs):
        root = home / '.config/k3d-manager/codex-runs/one'
        assert root.is_dir()
        calls.append(True)
        os.chmod(root / 'home', 0)
        os.chmod(root, 0o500)
        return 'ANSWER: ok', False
    monkeypatch.setattr(agent, '_posix_spawn_capture', record)
    agent._run_cluster_ask('one', 'codex', 'what pods are failing', '')
    assert calls == [True]
    assert not (home / '.config/k3d-manager/codex-runs/one').exists()


def test_codex_cleanup_handles_deep_locked_directories(paths, tmp_path):
    import shutil
    root = tmp_path / 'run'
    root.mkdir()
    assert root.is_relative_to(tmp_path)
    fd = os.open(str(root), os.O_RDONLY)
    try:
        for _ in range(600):
            os.mkdir('d', dir_fd=fd)
            child = os.open('d', os.O_RDONLY | os.O_DIRECTORY, dir_fd=fd)
            os.close(fd)
            fd = child
        os.fchmod(fd, 0)
        agent._remove_codex_root(root)
        assert not root.exists()
    finally:
        os.fchmod(fd, 0o700)
        os.close(fd)
        shutil.rmtree(root, ignore_errors=True)


def test_codex_cleanup_handles_many_locked_subtrees(paths, tmp_path):
    import subprocess
    root = tmp_path / 'wide-run'
    root.mkdir()
    assert root.is_relative_to(tmp_path)
    program = r'''
import os, resource, sys
from pathlib import Path
sys.path.insert(0, sys.argv[1])
from webhook import agent
root = Path(sys.argv[2])
for i in range(120):
    parent = root / str(i)
    parent.mkdir()
    (parent / 'inner').mkdir()
    os.chmod(parent / 'inner', 0)
    os.chmod(parent, 0)
soft, hard = resource.getrlimit(resource.RLIMIT_NOFILE)
try:
    resource.setrlimit(resource.RLIMIT_NOFILE, (min(64, hard), hard))
    agent._remove_codex_root(root)
    ok = not root.exists()
finally:
    resource.setrlimit(resource.RLIMIT_NOFILE, (soft, hard))
    if root.exists():
        for parent in root.iterdir():
            os.chmod(parent, 0o700)
            inner = parent / 'inner'
            if inner.exists():
                os.chmod(inner, 0o700)
        agent._remove_codex_root(root)
sys.exit(0 if ok else 1)
'''
    result = subprocess.run([sys.executable, '-c', program, str(ROOT / 'scripts/lib'), str(root)],
                            capture_output=True, text=True, timeout=20)
    assert result.returncode == 0, result.stderr
    assert not root.exists()


def test_codex_cleanup_handles_deep_tree_with_low_fd_limit(paths, tmp_path):
    import subprocess
    root = tmp_path / 'deep-run'
    root.mkdir()
    assert root.is_relative_to(tmp_path)
    program = r'''
import os, resource, shutil, sys
from pathlib import Path
sys.path.insert(0, sys.argv[1])
from webhook import agent
root = Path(sys.argv[2])
fd = os.open(str(root), os.O_RDONLY)
for _ in range(120):
    os.mkdir('d', dir_fd=fd)
    child = os.open('d', os.O_RDONLY | os.O_DIRECTORY, dir_fd=fd)
    os.close(fd)
    fd = child
os.fchmod(fd, 0)
soft, hard = resource.getrlimit(resource.RLIMIT_NOFILE)
try:
    resource.setrlimit(resource.RLIMIT_NOFILE, (min(64, hard), hard))
    agent._remove_codex_root(root)
    ok = not root.exists()
finally:
    resource.setrlimit(resource.RLIMIT_NOFILE, (soft, hard))
    os.fchmod(fd, 0o700)
    os.close(fd)
    shutil.rmtree(root, ignore_errors=True)
sys.exit(0 if ok else 1)
'''
    result = subprocess.run([sys.executable, '-c', program, str(ROOT / 'scripts/lib'), str(root)],
                            capture_output=True, text=True, timeout=30)
    assert result.returncode == 0, result.stderr
    assert not root.exists()


def test_codex_cleanup_never_follows_symlinks(paths, tmp_path):
    home, _ = paths
    target = home / '.kube'
    target.mkdir()
    marker = target / 'config'
    marker.write_text('canary')
    root = tmp_path / 'run'
    root.mkdir()
    (root / 'link').symlink_to(target, target_is_directory=True)
    (root / 'normal').write_text('stub')
    agent._remove_codex_root(root)
    assert not root.exists()
    assert marker.read_text() == 'canary'


def test_safe_grant_rejects_unicode_casefold_aliases(paths):
    home, _ = paths
    for path in (home / '.ſsh/config', home / '.conﬁg/argocd/token', home / '.KUBE/config'):
        assert agent._ask_safe_grant(path) == ''
    assert agent._ask_safe_grant(home / 'ordinary')


def test_ensure_refuses_unicode_kubeconfig_consistently_with_wrapper(paths, monkeypatch):
    home, _ = paths
    kube = home / 'café' / 'ask'
    kube.parent.mkdir()
    kube.write_text('stub\n')
    monkeypatch.setenv('K3DM_ASK_KUBECONFIG', str(kube))
    calls = []
    monkeypatch.setattr(agent, '_spawn_capture_text', lambda *a, **kw: calls.append(a) or (1, '', False))
    assert agent._ensure_ask_kubeconfig() == ''
    assert not calls


def test_codex_runs_symlinked_parent_is_refused(paths, monkeypatch, tmp_path):
    home, kube = paths
    kube.parent.mkdir(parents=True)
    kube.write_text('stub\n')
    source = home / '.codex'
    source.mkdir()
    (source / 'auth.json').write_text('CANARY\n')
    monkeypatch.setenv('CODEX_HOME', str(source))
    _sandbox_on(monkeypatch, agent)
    target = home / 'elsewhere-runs'
    target.mkdir()
    parent = home / '.config/k3d-manager/codex-runs'
    parent.symlink_to(target, target_is_directory=True)
    assert parent.is_symlink() and target.is_dir() and not list(target.iterdir())
    assert agent._prepare_codex_home('job1') is None
    assert not list(target.iterdir())
    captured, output = invoke(monkeypatch, tmp_path, 'job1', 'what pods are failing', 'codex')
    assert not captured
    assert 'could not sandbox codex' in output
    assert not list(target.iterdir())


def test_codex_kube_cache_is_per_run(paths, monkeypatch, tmp_path):
    home, kube = paths
    kube.parent.mkdir(parents=True)
    kube.write_text('stub\n')
    source = home / '.codex'
    source.mkdir()
    (source / 'auth.json').write_text('stub\n')
    monkeypatch.setenv('CODEX_HOME', str(source))
    _sandbox_on(monkeypatch, agent)
    jobs = tmp_path / 'jobs'
    jobs.mkdir()
    (jobs / 'one').mkdir()
    monkeypatch.setattr(agent, 'JOB_DIR', jobs)
    monkeypatch.setattr(agent, '_notify_job', lambda *a: None)
    monkeypatch.setattr(agent, '_spawn_capture_text', lambda *a, **kw: (1, '', False))
    calls = []
    def record(cmd, *args, **kwargs):
        run = home / '.config/k3d-manager/codex-runs/one'
        assert kwargs['env']['KUBECACHEDIR'] == str(run / 'cache')
        assert (run / 'cache').is_dir()
        assert agent._ask_kube_cache_dir() not in cmd[2]
        calls.append(True)
        return 'ANSWER: ok', False
    monkeypatch.setattr(agent, '_posix_spawn_capture', record)
    agent._run_cluster_ask('one', 'codex', 'what pods are failing', '')
    assert calls == [True]
    assert not (home / '.config/k3d-manager/codex-runs/one').exists()


def test_cleanup_error_still_releases_semaphore(paths, monkeypatch, tmp_path):
    home, kube = paths
    kube.parent.mkdir(parents=True)
    kube.write_text('stub\n')
    source = home / '.codex'
    source.mkdir()
    (source / 'auth.json').write_text('stub\n')
    monkeypatch.setenv('CODEX_HOME', str(source))
    _sandbox_on(monkeypatch, agent)
    monkeypatch.setattr(agent, '_ask_semaphore', threading.Semaphore(1))
    jobs = tmp_path / 'jobs'
    jobs.mkdir()
    for name in ('one', 'two'):
        (jobs / name).mkdir()
    monkeypatch.setattr(agent, 'JOB_DIR', jobs)
    monkeypatch.setattr(agent, '_notify_job', lambda *a: None)
    monkeypatch.setattr(agent, '_spawn_capture_text', lambda *a, **kw: (1, '', False))
    calls = []
    monkeypatch.setattr(agent, '_posix_spawn_capture', lambda *a, **kw: calls.append(True) or ('ANSWER: ok', False))
    remove = agent._remove_codex_root
    def fail(_root):
        raise RuntimeError('cleanup failed')
    monkeypatch.setattr(agent, '_remove_codex_root', fail)
    try:
        for name in ('one', 'two'):
            with pytest.raises(RuntimeError, match='cleanup failed'):
                agent._run_cluster_ask(name, 'codex', 'what pods are failing', '')
            assert 'already running' not in (jobs / name / 'output').read_text()
        assert calls == [True, True]
    finally:
        for name in ('one', 'two'):
            remove(home / '.config/k3d-manager/codex-runs' / name)


def test_sweep_removes_future_dated_runs(paths):
    home, _ = paths
    parent = home / '.config/k3d-manager/codex-runs'
    parent.mkdir(parents=True)
    future = parent / 'future'
    future.mkdir()
    os.utime(future, (time.time() + 86400,) * 2)
    fresh = parent / 'fresh'
    fresh.mkdir()
    agent._sweep_codex_runs(parent)
    assert not future.exists()
    assert fresh.is_dir()
