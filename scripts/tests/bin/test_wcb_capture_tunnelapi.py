"""Offline contract checks for capture tunnel writes; external behaviour captured on m4-air 2026-12-18."""
import json

import pytest

import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / 'lib'))

from wcb_capture import tunnelapi  # noqa: E402


def _client(monkeypatch, config=None, version=4):
    client = tunnelapi.TunnelAPI.__new__(tunnelapi.TunnelAPI)
    client.h1 = 'h1.example.com'
    client.account, client.app, client.tunnel, client.zone = ('a' * 32, 'b' * 32, 'c' * 32, 'd' * 32)
    client.team, client.token = 'example', 'secret-token-value'
    client.api = type('ApiStub', (), {'_binary': lambda _self, name: '/usr/bin/' + name})()
    state = {'config': config or {'ingress': [
        {'hostname': 'h1.example.com', 'service': 'ssh://127.0.0.1:42723'},
        {'service': 'http_status:404'}]}, 'version': version}
    calls = []
    def run(argv, **kwargs):
        calls.append((argv, kwargs))
        assert kwargs['input']
        assert 'secret-token-value' not in str(argv)
        return type('Result', (), {'returncode': 0, 'stdout': json.dumps({'success': True, 'result': state})})()
    client.api._run = run
    return client, state, calls


def test_put_keeps_h1_and_catch_all_last(monkeypatch):
    client, _state, _calls = _client(monkeypatch)
    good = {'ingress': [{'hostname': 'h1.example.com', 'service': 'ssh://127.0.0.1:42723'},
                        {'hostname': 'h2.example.com', 'service': 'http_status:404'},
                        {'service': 'http_status:404'}]}
    assert client.put_config(good, 4) == 4
    for bad in ({'ingress': [{'service': 'http_status:404'}]},
                {'ingress': [{'hostname': 'h1.example.com', 'service': 'ssh://x'}]}):
        with pytest.raises(ValueError):
            client.put_config(bad, 4)


def test_put_refuses_when_version_moved(monkeypatch):
    client, state, _calls = _client(monkeypatch)
    state['version'] = 5
    with pytest.raises(ValueError, match='version changed'):
        client.put_config(state['config'], 4)


def test_secrets_never_leave_stdin(monkeypatch):
    client, _state, calls = _client(monkeypatch)
    client.zone = 'd' * 32
    client.app_aud = lambda: 'e' * 64
    body = {'config': {'ingress': [{'hostname': client.h1, 'service': 'ssh://x'}, {'service': 'http_status:404'}]}}
    client._request('PUT', 'https://api.example/config', body)
    argv, kwargs = calls[-1]
    assert argv == ['/usr/bin/curl', '-q', '--config', '-']
    assert 'secret-token-value' in kwargs['input']
    assert json.dumps(json.dumps(body)) in kwargs['input']
    assert client.zone not in str(argv) and client.app_aud() not in str(argv)


def test_zone_file_checks(tmp_path, monkeypatch):
    scratch = tmp_path / 'operator'
    scratch.mkdir(mode=0o700)
    monkeypatch.setattr(tunnelapi.isolation, 'check_write', lambda *_args, **_kwargs: None)
    client = tunnelapi.TunnelAPI.__new__(tunnelapi.TunnelAPI)
    client.scratch = scratch
    client.write_zone('a' * 32)
    assert client.read_zone() == 'a' * 32
    (scratch / 'zone').chmod(0o644)
    with pytest.raises(tunnelapi.isolation.Refused, match='unsafe'):
        client.read_zone()
    (scratch / 'zone').unlink()
    (scratch / 'zone').symlink_to(tmp_path / 'target')
    with pytest.raises(tunnelapi.isolation.Refused, match='unsafe'):
        client.read_zone()


def test_app_aud_from_api(monkeypatch):
    client, _state, _calls = _client(monkeypatch)
    client._request = lambda *_args: {'aud': 'f' * 64}
    assert client.app_aud() == 'f' * 64


def test_cname_points_at_tunnel(monkeypatch):
    client, _state, calls = _client(monkeypatch)
    client._request('POST', 'https://api.example/dns', {'type': 'CNAME', 'name': 'h2.example.com',
        'content': client.tunnel + '.cfargotunnel.com', 'proxied': True, 'ttl': 1})
    assert client.tunnel + '.cfargotunnel.com' in calls[-1][1]['input']
