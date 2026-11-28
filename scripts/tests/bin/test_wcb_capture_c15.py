"""c15 supervisor fingerprint timing and cleanup acceptance tests."""
from pathlib import Path
import sys
from types import SimpleNamespace

import pytest

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / 'lib'))
from wcb_capture import isolation, supervisor


@pytest.fixture
def capture(tmp_path, monkeypatch):
    opbase, rootbase = tmp_path / 'operator', tmp_path / 'root'
    opbase.mkdir(); rootbase.mkdir()
    monkeypatch.setattr(isolation, 'OPERATOR_BASE', opbase)
    monkeypatch.setattr(isolation, 'ROOT_BASE', rootbase)
    scratch, root = isolation.scratch_dirs(create=True)
    root.mkdir(parents=True)
    assert scratch.is_relative_to(tmp_path) and root.is_relative_to(tmp_path)
    return scratch, root


def _supervisor(capture, monkeypatch, runner, requests):
    scratch, root = capture
    browser = scratch / 'browser'; browser.mkdir()
    steps = root / 'root-steps.log'; steps.write_text('')
    (root / 'sshd.log').write_text('')
    (root / 'host_key.pub').write_text('host key')
    monkeypatch.setattr(supervisor.isolation, 'scratch_dirs', lambda: (scratch, root))
    monkeypatch.setattr(supervisor.isolation, 'check_write', lambda *_a, **_k: None)
    monkeypatch.setattr(supervisor.isolation, 'port_free', lambda _port=42723: True)

    def submit(verb):
        requests.append(verb)
        if verb.startswith('up-'):
            with steps.open('a') as stream:
                stream.write('[root] up ' + verb[3:] + '\n')
        elif verb == 'down':
            with steps.open('a') as stream:
                stream.write('[root] down\n')
        elif verb == 'rekey':
            with steps.open('a') as stream:
                stream.write('[root] rekey\n')
        return len(requests)

    monkeypatch.setattr(supervisor.requests, 'submit', submit)
    return supervisor.Supervisor(runner=runner, output=lambda _line: None, env={}, sleeper=lambda _delay: None)


@pytest.mark.parametrize('profile', ['c15-a', 'c15-b'])
def test_matching_key_is_read_after_up_and_profile_proceeds(capture, monkeypatch, profile):
    requests = []
    seen_up = []

    def runner(argv, **_kwargs):
        if argv[0].endswith('ssh-keyscan'):
            seen_up.append(any(item.startswith('up-') for item in requests))
            return SimpleNamespace(stdout='ssh-ed25519 AAAA\n' if seen_up[-1] else '', stderr='')
        if argv[-1] == '-' and not _kwargs.get('input'):
            return SimpleNamespace(stdout='', stderr='')
        return SimpleNamespace(stdout='256 SHA256:matching key (ED25519)\n', stderr='')

    sup = _supervisor(capture, monkeypatch, runner, requests)
    if profile == 'c15-b': sup.hash_a = 'SHA256:prior'
    sup._watch_profile = lambda _name: ('done', None)
    assert sup.profile(profile) is True
    assert seen_up == [True]
    assert requests == ['up-' + profile, 'down'] + (['rekey'] if profile == 'c15-a' else [])
    assert (capture[0] / 'browser' / (profile + '-comparison')).is_file()


def test_mismatch_after_up_records_void_and_cleans_up(capture, monkeypatch):
    requests = []
    seen_up = []

    def runner(argv, **_kwargs):
        if argv[0].endswith('ssh-keyscan'):
            seen_up.append(any(item == 'up-c15-a' for item in requests))
            return SimpleNamespace(stdout='ssh-ed25519 AAAA\n', stderr='')
        if argv[-1] == '-' and not _kwargs.get('input'):
            return SimpleNamespace(stdout='', stderr='')
        fingerprint = 'SHA256:served' if argv[-1] == '-' else 'SHA256:expected'
        return SimpleNamespace(stdout='256 %s key (ED25519)\n' % fingerprint, stderr='')

    sup = _supervisor(capture, monkeypatch, runner, requests)
    assert sup.profile('c15-a') is True
    assert seen_up == [True]
    assert requests == ['up-c15-a', 'down']
    assert sup.results == [('c15-a', 'void')]
    assert (capture[0] / 'browser' / 'result-c15-a').read_text() == 'void\n'


def test_c5_request_order_is_unchanged(capture, monkeypatch):
    requests = []
    sup = _supervisor(capture, monkeypatch,
                      lambda *_args, **_kwargs: SimpleNamespace(stdout='', stderr=''), requests)
    sup._watch_profile = lambda _name: ('done', None)
    assert sup.profile('c5') is True
    assert requests == ['up-c5', 'down']
