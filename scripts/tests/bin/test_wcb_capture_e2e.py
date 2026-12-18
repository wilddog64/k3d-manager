"""CLI e2e scope checks using injected recording command runners."""
import importlib.util
from importlib.machinery import SourceFileLoader
import json
import os
from pathlib import Path
import sys
from types import SimpleNamespace

import pytest

ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT / 'scripts' / 'lib'))


def _cli():
    path = ROOT / 'bin/k3dm-wcb-capture'
    loader = SourceFileLoader('wcb_cli_e2e', str(path))
    spec = importlib.util.spec_from_loader('wcb_cli_e2e', loader)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


@pytest.fixture
def campaign(tmp_path, monkeypatch):
    from wcb_capture import api, c8c9, collect, isolation, rootchecks, stage, supervisor

    opbase, rootbase = tmp_path / 'operator', tmp_path / 'root'
    opbase.mkdir(); rootbase.mkdir()
    monkeypatch.setattr(isolation, 'OPERATOR_BASE', opbase)
    monkeypatch.setattr(isolation, 'ROOT_BASE', rootbase)
    operator, root = isolation.scratch_dirs(create=True)
    root.mkdir()
    assert operator.is_relative_to(tmp_path) and root.is_relative_to(tmp_path)
    (root / 'root-steps.log').write_text('[root 00:00:00] start\n')
    (root / 'sshd.log').write_text('')
    (root / 'access_ca.pub').write_text('ssh-ed25519 AAAA')
    (operator / 'browser').mkdir()
    (operator / 'cfhome').mkdir()
    token = operator / 'tunnel-token'; token.write_text('fixture-token'); token.chmod(0o600)

    calls = []
    def record(name, argv):
        calls.append((name, list(argv)))

    class Runner:
        def __init__(self): self.hash_count = 0; self.ssh_count = 0
        def __call__(self, argv, **kwargs):
            name = Path(argv[0]).name if argv else 'empty'
            if argv and argv[0] == 'cloudflared': name = 'cloudflared'
            record(name, argv)
            if name == 'git':
                if argv[1:3] == ['status', '--porcelain']:
                    stdout = b''
                elif argv[1:3] == ['rev-parse', 'HEAD']:
                    stdout = b'fakecommit\n'
                elif argv[1:2] == ['rev-parse']:
                    stdout = b'0123456789abcdef0123456789abcdef01234567\n'
                elif argv[1:2] == ['show']:
                    stdout = b'fixture staged content\n'
                else: stdout = b''
            elif name == 'security':
                stdout = 'T' * 32 + '\n' if '-w' in argv else ''
            elif name == 'curl':
                config = kwargs.get('input', '')
                if '?name=wcb-capture' in config:
                    body = {'result': [{'name': 'wcb-capture', 'id': 'b' * 32,
                                        'domain': 'capture.example.net/path'}]}
                elif '?name=k3dm-capture-tunnel' in config:
                    body = {'result': [{'name': 'k3dm-capture-tunnel', 'id': 'c' * 32}]}
                elif '/access/organizations' in config and 'request = "GET"' in config and self.hash_count == 0:
                    body = {'result': [{'auth_domain': 'team-name.cloudflareaccess.com'}]}
                else:
                    body = {'result': {'public_key': 'ssh-ed25519 AAAAB3NzaC1yc2EAAAADAQAB'}} if '/ca' in config else {'result': {'status': 'healthy'}}
                stdout = json.dumps(body)
            elif name == 'ssh-keyscan':
                stdout = '127.0.0.1 ssh-ed25519 AAAAfixture\n'
            elif name == 'ssh-keygen' and '-f' in argv:
                private = Path(argv[-1]); private.write_text('private fixture\n')
                Path(str(private) + '.pub').write_text('ssh-ed25519 AAAAfixture tester\n')
                stdout = ''
            elif name == 'ssh-keygen':
                self.hash_count += 1
                current = 'SHA256:hash-a' if self.hash_count <= 3 else 'SHA256:hash-b'
                stdout = '256 %s comment-%d (ED25519)\n' % (current, self.hash_count)
            elif name == 'ssh':
                stdout = ''
            elif name == 'sudo':
                stdout = ''
                if argv[-1:] == ['--teardown']:
                    import shutil
                    shutil.rmtree(root, ignore_errors=True)
            elif name == 'sshd':
                stdout = ''
            else:
                stdout = ''
            if name == 'cloudflared':
                with (operator / 'connector.log').open('a') as stream:
                    stream.write('request arrived at connector\n')
            returncode = 0
            if name == 'ssh':
                self.ssh_count += 1
                returncode = (0, 255, 0, 255, 0, 255, 0)[self.ssh_count - 1]
            return SimpleNamespace(returncode=returncode, stdout=stdout, stderr='stub error' if name == 'cloudflared' else '')

    runner = Runner()
    monkeypatch.setattr(isolation, 'check_port', lambda port: (None if port == 42723 else (_ for _ in ()).throw(AssertionError(port))))
    monkeypatch.setattr(isolation, 'port_free', lambda port=42723: port == 42723)
    monkeypatch.setattr(isolation, 'refuse_multiplexer', lambda *_args: None)
    monkeypatch.setattr(isolation, 'check_write', lambda path, mode='operator': _assert_scoped(path, operator, root, ROOT))

    # A root-driver stand-in consumes name-only requests and records its sshd action.
    requests = []
    def submit(verb):
        requests.append(verb)
        req = operator / 'req'; req.mkdir(exist_ok=True)
        path = req / ('%04d-%s' % (len(requests), verb)); path.touch()
        if verb.startswith('up-'):
            record('sshd', ['/usr/sbin/sshd', '-f', str(root / 'sshd_config'), '-p', '42723'])
            with (root / 'root-steps.log').open('a') as stream: stream.write('[root 00:00:01] up %s\n' % verb[3:])
            if verb == 'up-c8':
                pass
            else:
                (operator / 'browser' / ('done-' + verb[3:])).touch()
        elif verb == 'down':
            with (root / 'root-steps.log').open('a') as stream: stream.write('[root 00:00:02] down\n')
        return len(requests)

    monkeypatch.setattr(supervisor.requests, 'submit', submit)
    monkeypatch.setattr(c8c9.requests, 'submit', submit)
    monkeypatch.setattr(rootchecks.requests, 'submit', submit)
    monkeypatch.setattr(stage.os, 'getlogin', lambda: 'tester')
    monkeypatch.setattr(rootchecks.os, 'getlogin', lambda: 'tester')
    monkeypatch.setattr(rootchecks, '_wait', lambda *_args, **_kwargs: True)
    fake_repo = tmp_path / 'fake-repo'; fake_repo.mkdir()
    written_paths = []
    original_write_text, original_write_bytes = Path.write_text, Path.write_bytes
    original_touch, original_mkdir = Path.touch, Path.mkdir
    def tracked_write_text(path, *args, **kwargs):
        written_paths.append(Path(path).resolve()); return original_write_text(path, *args, **kwargs)
    def tracked_write_bytes(path, *args, **kwargs):
        written_paths.append(Path(path).resolve()); return original_write_bytes(path, *args, **kwargs)
    def tracked_touch(path, *args, **kwargs):
        written_paths.append(Path(path).resolve()); return original_touch(path, *args, **kwargs)
    def tracked_mkdir(path, *args, **kwargs):
        written_paths.append(Path(path).resolve()); return original_mkdir(path, *args, **kwargs)
    monkeypatch.setattr(Path, 'write_text', tracked_write_text)
    monkeypatch.setattr(Path, 'write_bytes', tracked_write_bytes)
    monkeypatch.setattr(Path, 'touch', tracked_touch)
    monkeypatch.setattr(Path, 'mkdir', tracked_mkdir)
    monkeypatch.setattr(stage, 'REPO', fake_repo)
    monkeypatch.setattr(stage.subprocess, 'run', runner)
    monkeypatch.setattr(rootchecks.subprocess, 'run', runner)
    monkeypatch.setattr(supervisor.subprocess, 'run', runner)
    monkeypatch.setattr(c8c9.subprocess, 'run', runner)
    monkeypatch.setattr(collect.subprocess, 'run', runner)
    monkeypatch.setattr(stage.main, '__defaults__', (stage._run_command, lambda _prompt: 'yes', os.getuid()))
    monkeypatch.setattr(collect.main_collect, '__defaults__', (None, lambda _prompt: 'n', print))
    monkeypatch.setattr(collect.main_down, '__defaults__', (None, runner, lambda _prompt: 'discard', print))

    original_api_init = api.Api.__init__
    api_answers = iter(['a' * 32, 'n'])
    def api_init(instance, *args, **kwargs):
        kwargs.update(runner=runner, binary_dir=tmp_path / 'stubs',
                      input_fn=lambda _prompt: next(api_answers), output_fn=lambda _line: None,
                      sleeper=lambda _delay: None)
        original_api_init(instance, *args, **kwargs)
    monkeypatch.setattr(api.Api, '__init__', api_init)

    def c8_input(prompt=''):
        if 'Run request (d)' in prompt: return 'n'
        if 'H1' in prompt: return 'capture.example.net'
        if 'H2' in prompt: return 'capture2.example.net'
        return ''
    monkeypatch.setattr(c8c9, 'input', c8_input, raising=False)
    monkeypatch.setattr(c8c9, '_wait_line', lambda *_args, **_kwargs: True)
    monkeypatch.setattr(c8c9, '_wait_reload', lambda *_args, **_kwargs: True)
    monkeypatch.setattr(c8c9, '_settle', lambda paths, _sleeper: tuple(
        Path(path).stat().st_size if Path(path).exists() else 0 for path in paths))
    monkeypatch.setattr(c8c9.c8probe, 'probe', lambda *_args, **_kwargs: {
        'status': 403, 'access_login_redirect': False, 'cf_ray_present': False})
    monkeypatch.setattr(supervisor, 'input', lambda _prompt='': '', raising=False)
    monkeypatch.setattr(supervisor, 'Supervisor', _inject_supervisor(supervisor.Supervisor, runner, operator, root))
    monkeypatch.setattr(rootchecks.main, '__defaults__', (None, runner, print))
    monkeypatch.setattr(c8c9.main_c8, '__defaults__', (None, runner, None, print, None, None))
    monkeypatch.setattr(c8c9.main_c9, '__defaults__', (None, runner, None, print))

    def cli_runner(argv, **kwargs):
        name = Path(argv[0]).name
        record(name, argv)
        if name == 'launchctl': return SimpleNamespace(returncode=1, stdout='', stderr='')
        if name == 'netstat': return SimpleNamespace(returncode=0, stdout='', stderr='')
        if name == 'sudo': return SimpleNamespace(returncode=0, stdout='ok\n', stderr='')
        return runner(argv, **kwargs)

    return SimpleNamespace(tmp_path=tmp_path, operator=operator, root=root, calls=calls,
                           requests=requests, runner=runner, cli_runner=cli_runner,
                           written_paths=written_paths, fake_repo=fake_repo)


def _inject_supervisor(cls, runner, operator, root):
    original = cls.__init__
    def init(self, *args, **kwargs):
        kwargs.update(runner=runner, output=lambda _line: None, env={}, sleeper=lambda _delay: None, timeout=.01)
        original(self, *args, **kwargs)
        # Done markers let browser-up exercise resume without waiting for Safari.
        for name in ('c5', 'c5-exit', 'c5-notty', 'c4-login1', 'c4-login2'):
            (operator / 'browser' / ('done-' + name)).touch()
        (operator / 'browser' / 'done-c15-a').touch()
        (operator / 'browser' / 'c15-a-hash').write_text('SHA256:hash-old\n')
        # c15-b is executed to prove the new served hash is compared by field 2.
        with (root / 'root-steps.log').open('a') as stream: stream.write('[root 00:00:00] up c15-b\n')
        return None
    return type('InjectedSupervisor', (cls,), {'__init__': init})


def _assert_scoped(path, operator, root, repo):
    target = Path(path).resolve()
    allowed = (operator.resolve(), root.resolve(), (repo / 'docs/captures').resolve())
    if not any(target == base or base in target.parents for base in allowed):
        raise AssertionError('write outside scratch/collect roots: ' + str(target))


def test_all_cli_subcommands_use_recording_stubs_and_stay_in_scratch(campaign, monkeypatch):
    monkeypatch.setattr('builtins.input', lambda _prompt='': 'y')
    cli = _cli()
    monkeypatch.setattr(cli, '_ancestors', lambda: [])
    commands = ('stage', 'api', 'browser-up', 'c8', 'c9', 'root-checks', 'status', 'c14-plain', 'collect', 'down')
    expected_codes = {'stage': 0, 'api': 0, 'browser-up': 0, 'c8': 2, 'c9': 0,
                      'root-checks': 0, 'status': 0, 'c14-plain': 0, 'collect': 0, 'down': 0}
    for command in commands:
        assert cli.main([command], runner=campaign.cli_runner) == expected_codes[command]
    # Catch any command-line construction that would broaden the capture.
    observed = {name for name, _argv in campaign.calls}
    for required in ('launchctl', 'sudo', 'netstat', 'sshd', 'curl', 'security', 'ssh'):
        assert required in observed, 'recording stub was not called: ' + required
    for name, argv in campaign.calls:
        assert '42722' not in argv
        assert not any(arg in ('create', 'login', '--token') or arg.startswith('--token=') for arg in argv)
        if name == 'sshd': assert '42723' in argv
        if name == 'cloudflared':
            assert argv[:3] in (['cloudflared', 'access', 'ssh'], ['cloudflared', 'access', 'token'])
            from wcb_capture import isolation
            isolation.check_cloudflared(argv, {'HOME': str(campaign.operator / 'cfhome')})
        if name == 'sudo': assert argv[0] == '/usr/bin/sudo'
        labels = [arg for arg in argv if arg.startswith('com.k3d-manager.')]
        assert all(label == 'com.k3d-manager.capture-sshd' for label in labels)
    assert all(p.is_relative_to(campaign.tmp_path) for p in (campaign.operator, campaign.root))
    allowed = (campaign.operator.resolve(), campaign.root.resolve(),
               (campaign.fake_repo / 'docs' / 'captures').resolve())
    assert all(any(path == base or base in path.parents for base in allowed)
               for path in campaign.written_paths)
    assert not campaign.operator.exists()  # down removed only the fake (1)
    assert not campaign.root.exists()


def test_stage_writes_rootd_line(campaign, monkeypatch, capsys):
    from wcb_capture import stage
    line_path = campaign.operator / 'rootd-line'
    assert stage.main([], runner=campaign.runner, prompt=lambda _prompt: 'yes', owner=os.getuid()) == 0
    printed = capsys.readouterr().out.strip().splitlines()[-1]
    assert line_path.read_text().rstrip('\n') == printed
    assert line_path.stat().st_mode & 0o777 == 0o600
    first = line_path.read_text()
    first_inode = line_path.stat().st_ino
    assert stage.main([], runner=campaign.runner, prompt=lambda _prompt: 'yes', owner=os.getuid()) == 0
    assert line_path.read_text() == first
    assert line_path.stat().st_ino != first_inode

    target = campaign.operator / 'target'
    target.write_text('keep me\n')
    line_path.unlink(); line_path.symlink_to(target)
    assert stage.main([], runner=campaign.runner, prompt=lambda _prompt: 'yes', owner=os.getuid()) == 2
    assert target.read_text() == 'keep me\n'
    assert line_path.is_symlink()


def test_collect_filters_browser_files(campaign, monkeypatch):
    from wcb_capture import api, collect, isolation, scan
    monkeypatch.setattr(isolation, 'REPO', campaign.fake_repo)
    monkeypatch.setattr(collect.filters.getpass, 'getuser', lambda: 'capture-login')
    terms = campaign.operator / 'terms'
    api.Api._write_terms(terms, ['a' * 32, 'b' * 32, 'c' * 32,
                                 'capture.example.net', 'team-name'])
    browser = campaign.operator / 'browser'
    raw = browser / 'sshd-c5.txt'
    payload = 'Accepted publickey for capture-login from 100.64.12.34 port 22\n'
    raw.write_bytes(payload.encode())
    marker = browser / 'done-c5'; marker.touch()
    shown = []
    assert collect.main_collect(input_fn=lambda _prompt: 'y', output_fn=shown.append) == 0
    offered = '\n'.join(shown)
    assert 'capture-login' not in offered and '100.64.12.34' not in offered
    assert raw.read_bytes() == payload.encode()
    assert any('browser marker: done-c5' == line for line in shown)
    assert not any(line.startswith('--- browser/done-c5') for line in shown)
    assert not list(campaign.operator.glob('.collect-*'))

    original_scan = scan.scan_file
    monkeypatch.setattr(scan, 'scan_file', lambda path, **kwargs:
                        [scan.Hit('ipv4', 1)] if Path(path).name.startswith('.collect-') else original_scan(path, **kwargs))
    assert collect.main_collect(input_fn=lambda _prompt: 'n', output_fn=lambda _line: None) == 0
    assert not list(campaign.operator.glob('.collect-*'))


@pytest.mark.parametrize('answer,expected_seen', [
    ('y', 'yes'),
    ('yes', 'yes'),
    ('Y', 'yes'),
    ('YES', 'yes'),
    ('  Yes  ', 'yes'),
    ('n', 'no'),
    ('no', 'no'),
    ('other', 'no'),
    ('', 'no'),
])
def test_c14_plain_answers(capsys, monkeypatch, answer, expected_seen):
    cli = _cli()
    monkeypatch.setattr(cli, '_ancestors', lambda: [])
    prompts = []

    def fake_runner(argv, **kwargs):
        assert argv[0] == '/usr/bin/sudo'
        return SimpleNamespace(returncode=0, stdout='', stderr='')

    def fake_input(prompt):
        prompts.append(prompt)
        captured = capsys.readouterr()
        assert 'exit code:' not in captured.out
        return answer

    rc = cli._c14_plain(runner=fake_runner, input_fn=fake_input)
    assert rc == 0
    assert prompts == ['Did "ok" appear above? [y/n] ']
    captured = capsys.readouterr()
    lines = [line.strip() for line in captured.out.strip().splitlines()]
    assert lines == [f'ok seen by operator: {expected_seen}', 'exit code: 0']


@pytest.mark.parametrize('exc', [EOFError, OSError])
def test_c14_plain_exceptions(capsys, monkeypatch, exc):
    cli = _cli()
    monkeypatch.setattr(cli, '_ancestors', lambda: [])

    def fake_runner(argv, **kwargs):
        return SimpleNamespace(returncode=42, stdout='', stderr='')

    def fake_input(prompt):
        raise exc('stream ended')

    rc = cli._c14_plain(runner=fake_runner, input_fn=fake_input)
    assert rc == 0
    captured = capsys.readouterr()
    lines = [line.strip() for line in captured.out.strip().splitlines()]
    assert lines == ['ok seen by operator: no', 'exit code: 42']


def test_c14_plain_via_main_uses_builtins_input(capsys, monkeypatch):
    cli = _cli()
    monkeypatch.setattr(cli, '_ancestors', lambda: [])
    monkeypatch.setattr('builtins.input', lambda prompt: 'yes')
    fake_runner = lambda argv, **kw: SimpleNamespace(returncode=0, stdout='', stderr='')
    rc = cli.main(['c14-plain'], runner=fake_runner)
    assert rc == 0
    captured = capsys.readouterr()
    assert 'ok seen by operator: yes' in captured.out
    assert 'exit code: 0' in captured.out
