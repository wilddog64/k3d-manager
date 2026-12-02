"""Offline tests for the C8 no-login probe."""
import base64
import re
import ssl
import sys
from pathlib import Path
from types import SimpleNamespace

import pytest

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / 'lib'))
from wcb_capture import c8c9, c8probe, isolation


class FakeConnection:
    def __init__(self, response): self.response, self.headers, self.closed = response, [], False
    def putrequest(self, *args, **kwargs): self.request = (args, kwargs)
    def putheader(self, key, value): self.headers.append((key, value))
    def endheaders(self): pass
    def getresponse(self): return self.response
    def close(self): self.closed = True


def test_probe_websocket_headers_tls_and_redaction():
    response = SimpleNamespace(status=302, getheader=lambda key: 'https://login.cloudflareaccess.com/path' if key == 'Location' else 'ray')
    connection = FakeConnection(response)
    secret = 'eyJheader.eyJpayload.signature'
    def connect(host, port, timeout, context):
        assert host == 'example.com' and port == 443 and timeout == 15
        assert_context(context)
        return connection
    result = c8probe.probe('example.com', jwt=secret, connect=connect)
    assert result == {'status': 302, 'access_login_redirect': True, 'cf_ray_present': True}
    assert connection.closed and ('Cf-Access-Jwt-Assertion', secret) in connection.headers
    assert {name for name, _ in connection.headers} == {'Host', 'Upgrade', 'Connection', 'Sec-WebSocket-Version', 'Sec-WebSocket-Key', 'User-Agent', 'Cf-Access-Jwt-Assertion'}
    assert len(base64.b64decode(dict(connection.headers)['Sec-WebSocket-Key'])) == 16
    assert secret not in repr(result)


def assert_context(context):
    assert context.verify_mode == ssl.CERT_REQUIRED and context.check_hostname
    return True


def test_probe_error_only_exposes_exception_type():
    def fail(*_args, **_kwargs): raise OSError('sensitive detail')
    assert c8probe.probe('example.com', connect=fail) == {
        'status': None, 'access_login_redirect': False, 'cf_ray_present': False, 'error': 'OSError'}


def test_probe_does_not_follow_relative_redirect():
    response = SimpleNamespace(status=302, getheader=lambda key: '/login' if key == 'Location' else None)
    result = c8probe.probe('example.com', connect=lambda *_a, **_k: FakeConnection(response))
    assert result['access_login_redirect'] is False


@pytest.mark.parametrize('status', [101, 403])
def test_probe_without_jwt_sends_only_required_headers_and_records_status(status):
    connection = FakeConnection(SimpleNamespace(status=status, getheader=lambda _key: None))
    result = c8probe.probe('h2.example.com', connect=lambda *_a, **_k: connection)
    assert result['status'] == status
    assert {name for name, _value in connection.headers} == {
        'Host', 'Upgrade', 'Connection', 'Sec-WebSocket-Version', 'Sec-WebSocket-Key', 'User-Agent'}
    assert not any(name.lower() in ('cookie', 'accept-encoding') for name, _value in connection.headers)


def _flow(tmp_path, monkeypatch, *, reloads=(True, True, True), decision='y',
          hostnames=('h1.example.com', 'h2.example.com', 'h3.example.com'), bypass_a=False):
    scratch, root = tmp_path / 'operator', tmp_path / 'root'
    scratch.mkdir(); root.mkdir()
    browser = scratch / 'browser'; browser.mkdir()
    (root / 'root-steps.log').write_text('up c8\n')
    sshd, connector = root / 'sshd.log', scratch / 'connector.log'
    sshd.touch(); connector.touch()
    monkeypatch.setattr(isolation, 'scratch_dirs', lambda **_kw: (scratch, root))
    monkeypatch.setattr(c8c9, '_capture_dir', lambda: (scratch, browser))
    monkeypatch.setattr(isolation, 'check_write', lambda *_a, **_kw: None)
    monkeypatch.setattr(isolation, 'check_port', lambda _p: None)
    monkeypatch.setattr(isolation, 'port_free', lambda _p=42723: True)
    monkeypatch.setattr(isolation, 'refuse_multiplexer', lambda *_a: None)
    monkeypatch.setattr(c8c9, '_settle', lambda paths, _s: tuple(Path(path).stat().st_size for path in paths))
    calls, probes, written, output, prompts = [], [], [], [], []
    def safe(path, text, kind='recorder'):
        written.append((Path(path).name, text))
        Path(path).write_text(text)
        return True
    monkeypatch.setattr(c8c9, '_write_safe', safe)
    monkeypatch.setattr(c8c9, '_wait_line', lambda *_a, **_kw: True)
    wait_values = iter(reloads)
    monkeypatch.setattr(c8c9, '_wait_reload', lambda *_a, **_kw: next(wait_values))
    inputs = iter(hostnames)
    def input_fn(prompt):
        prompts.append(prompt)
        if 'hostname' in prompt.lower(): return next(inputs)
        if 'Run request (d)' in prompt: return decision
        return ''
    def runner(argv, **_kwargs):
        calls.append(list(argv))
        if argv[2] == 'ssh':
            with sshd.open('ab') as stream: stream.write(b'Connection from control\n')
            return SimpleNamespace(returncode=0, stdout='', stderr='')
        if argv[2] == 'token':
            return SimpleNamespace(returncode=0, stdout='eyJheader.eyJpayload.signature', stderr='')
        raise AssertionError(argv)
    def probe(hostname, jwt=None):
        probes.append((hostname, jwt))
        index = len(probes) - 1
        status = (403, 101, 101, 403)[index]
        if bypass_a and index == 0:
            with sshd.open('ab') as stream: stream.write(b'Connection from bypass\n')
        line = (c8c9.FILTERED + ('Invalid token in jwt: [AUD_VALUE]' if index == 3 else 'no access token in request'))
        raw = '%s %s %s audTag=AUD_VALUE eyJheader.eyJpayload.signature' % (
            line, hostname, 'team-name.cloudflareaccess.com')
        with connector.open('ab') as stream: stream.write((raw + '\n').encode())
        if index in (1, 2):
            with sshd.open('ab') as stream: stream.write(b'Connection from positive-control\n')
        return {'status': status, 'access_login_redirect': False, 'cf_ray_present': True}
    monkeypatch.setattr(c8probe, 'probe', probe)
    submissions = []
    monkeypatch.setattr(c8c9.requests, 'submit', lambda verb: submissions.append(verb) or 0)
    rc = c8c9.main_c8([], runner=runner, input_fn=input_fn, output=output.append,
                       sleeper=lambda _s: None, wait_for=lambda *_a: True)
    return SimpleNamespace(rc=rc, calls=calls, probes=probes, written=written,
                           output=output, prompts=prompts, submissions=submissions,
                           browser=browser, sshd=sshd, connector=connector)


def test_flow_uses_token_positive_control_for_h2_and_reports_b2(tmp_path, monkeypatch):
    flow = _flow(tmp_path, monkeypatch)
    assert [argv[2] for argv in flow.calls].count('ssh') == 1
    token_calls = [argv for argv in flow.calls if argv[2] == 'token']
    assert token_calls == [
        ['cloudflared', 'access', 'token', '--app=https://h1.example.com'],
        ['cloudflared', 'access', 'token', '--app=https://h3.example.com']]
    assert flow.probes[0] == ('h2.example.com', None)
    assert flow.probes[1] == ('h2.example.com', 'eyJheader.eyJpayload.signature')
    assert flow.probes[2][0] == 'h2.example.com'
    verdicts = [line for line in flow.output if line.startswith(('a: ', 'b: ', 'b2: ', 'c: ', 'd: '))]
    assert verdicts == ['a: pass', 'b: reached', 'b2: reached', 'c: reached', 'd: pass']
    assert 'origin JWT validation shown' in flow.output
    assert flow.rc == 0
    assert (flow.browser / 'c8-b2-result.txt').exists()
    for key in ('a', 'd'):
        connector_capture = (flow.browser / ('c8-' + key + '-connector.txt')).read_text()
        assert c8c9.FILTERED in connector_capture and '<h2>' in connector_capture
        assert all(secret not in connector_capture for secret in (
            'h2.example.com', '=AUD_VALUE', '[AUD_VALUE]', 'eyJheader.eyJpayload.signature'))
    assert [name for name, _text in flow.written].count('c8-a-sshd.txt') == 1
    assert 'a: ' in (flow.browser / 'c8-summary.txt').read_text()
    assert (flow.browser / 'c8-summary.txt').read_text().splitlines()[0].startswith('a:')
    assert (flow.browser / 'c8-summary.txt').read_text().splitlines()[2].startswith('b2:')
    all_written = '\n'.join(text for _name, text in flow.written)
    assert all(secret not in all_written for secret in ('h1.example.com', 'h2.example.com',
                                                        'h3.example.com', 'AUD_VALUE',
                                                        'eyJheader.eyJpayload.signature',
                                                        'team-name.cloudflareaccess.com'))
    assert not any('eyJheader.eyJpayload.signature' in arg or 'audTag' in arg or
                   re.search(re.escape('team-name.cloudflareaccess.com'), arg)
                   for argv in flow.calls for arg in argv)
    assert not any(secret in '\n'.join(flow.output) for secret in (
        'h1.example.com', 'h2.example.com', 'h3.example.com', 'AUD_VALUE',
        'eyJheader.eyJpayload.signature', 'team-name.cloudflareaccess.com'))
    assert flow.submissions == ['up-c8', 'down']


def test_probe_connection_on_a_is_bypass(tmp_path, monkeypatch):
    flow = _flow(tmp_path, monkeypatch, bypass_a=True)
    assert 'a: fail' in flow.output
    assert 'origin JWT validation bypassed' in flow.output
    assert flow.rc == 0


def test_c_not_sent_when_off_reload_missing(tmp_path, monkeypatch):
    flow = _flow(tmp_path, monkeypatch, reloads=(True, False), decision='n')
    assert not any(host == 'h2.example.com' and jwt is None for host, jwt in flow.probes[1:])
    assert any('After turning H2 protection ON' in prompt for prompt in flow.prompts)
    assert any('H2 IS STILL UNPROTECTED: turn Protect with Access ON for h2.example.com' in line
               for line in flow.output)
    assert flow.submissions[-1] == 'down'


def test_duplicate_h2_refused(tmp_path, monkeypatch):
    flow = _flow(tmp_path, monkeypatch, hostnames=('same.example.com', 'same.example.com'))
    assert flow.rc == 2
    assert flow.probes == []
    assert flow.submissions == ['up-c8', 'down']


def test_duplicate_h3_refused(tmp_path, monkeypatch):
    flow = _flow(tmp_path, monkeypatch, hostnames=('h1.example.com', 'h2.example.com', 'h1.example.com'))
    assert flow.rc == 2
    assert flow.submissions == ['up-c8', 'down']


def test_c_not_sent_when_reload_line_is_before_prompt_offset(tmp_path):
    log = tmp_path / 'connector.log'
    log.write_text('Updated to new configuration\n')
    offset = log.stat().st_size
    assert not c8c9._wait_reload(log, offset, timeout=0)


def test_wait_reload_ignores_lines_before_offset(tmp_path):
    log = tmp_path / 'connector.log'
    log.write_text('Updated to new configuration\n')
    assert not c8c9._wait_reload(log, log.stat().st_size, timeout=0)
    with log.open('a') as stream: stream.write('Updated to new configuration\n')
    assert c8c9._wait_reload(log, 0, timeout=0)


def test_refusal_after_off_prompt_runs_down_turn_on_prompt_and_warning(tmp_path, monkeypatch):
    scratch, root = tmp_path / 'operator', tmp_path / 'root'
    scratch.mkdir(); root.mkdir(); (scratch / 'browser').mkdir()
    (root / 'root-steps.log').write_text('up c8\n'); (root / 'sshd.log').touch()
    (scratch / 'connector.log').touch()
    monkeypatch.setattr(isolation, 'scratch_dirs', lambda **_kw: (scratch, root))
    monkeypatch.setattr(c8c9, '_capture_dir', lambda: (scratch, scratch / 'browser'))
    monkeypatch.setattr(isolation, 'check_write', lambda *_a, **_kw: None)
    monkeypatch.setattr(isolation, 'check_port', lambda _p: None)
    monkeypatch.setattr(isolation, 'port_free', lambda _p=42723: True)
    monkeypatch.setattr(isolation, 'refuse_multiplexer', lambda *_a: None)
    monkeypatch.setattr(c8c9, '_write_safe', lambda *_a, **_kw: True)
    monkeypatch.setattr(c8c9, '_wait_line', lambda *_a, **_kw: True)
    waits = iter([True, True, False])
    def wait_reload(*_a, **_kw):
        if next(waits): return True
        raise isolation.Refused('reload timeout')
    monkeypatch.setattr(c8c9, '_wait_reload', wait_reload)
    monkeypatch.setattr(c8c9, '_settle', lambda paths, _s: tuple(0 for _p in paths))
    prompts, output, submissions = [], [], []
    hosts = iter(['h1.example.com', 'h2.example.com'])
    def input_fn(prompt):
        prompts.append(prompt)
        return next(hosts) if 'hostname' in prompt.lower() else ''
    def runner(argv, **_kwargs): return SimpleNamespace(returncode=0, stdout='eyJheader.eyJpayload.signature', stderr='')
    monkeypatch.setattr(c8probe, 'probe', lambda *_a, **_kw: {'status': 101})
    monkeypatch.setattr(c8c9.requests, 'submit', lambda verb: submissions.append(verb) or 0)
    assert c8c9.main_c8([], runner=runner, input_fn=input_fn, output=output.append,
                        sleeper=lambda _s: None, wait_for=lambda *_a: True) == 2
    assert any('After turning H2 protection ON' in prompt for prompt in prompts)
    assert any('H2 IS STILL UNPROTECTED: turn Protect with Access ON for h2.example.com' in line for line in output)
    assert submissions == ['up-c8', 'down']


def test_token_cleanup_is_limited_and_refuses_symlink(tmp_path, monkeypatch):
    monkeypatch.setattr(isolation, 'check_write', lambda *_a, **_kw: None)
    home = tmp_path / 'cfhome'; store = home / '.cloudflared'
    store.mkdir(parents=True)
    (store / 'h-aud-token').write_text('x')
    (store / 'h-aud-token.lock').write_text('x')
    (store / 'keep').write_text('x')
    c8c9._delete_tokens(home)
    assert sorted(path.name for path in store.iterdir()) == ['keep']
    target = tmp_path / 'real-token'; target.write_text('x')
    (store / 'linked-token').symlink_to(target)
    with pytest.raises(isolation.Refused): c8c9._delete_tokens(home)
    assert target.read_text() == 'x'
