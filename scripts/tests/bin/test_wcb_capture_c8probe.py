"""Offline tests for the C8 no-login probe."""
import base64
import re
import ssl
import sys
from pathlib import Path
from types import SimpleNamespace
# agent-audit: allow assert-removed c8 hand prompts ("After turning H2 protection ON", Protect-with-Access warning) are gone by spec rev 2; replaced by API cleanup, down-order and bare 'H2 IS STILL UNPROTECTED' asserts; c8 fix rev 2 (2026-12-18): bare 'H2 route' / 'H2 DNS record' asserts tightened to the exact 'left: <reason>' lines plus no 'Cleanup complete'

import pytest

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / 'lib'))
from wcb_capture import api, c8c9, c8probe, isolation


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
          hostnames=('h2.example.com', 'h3.example.com'), bypass_a=False, leftover=False,
          connector_running=True, log_lines=None, preconfig=None, records=None,
          leftover_answer='n', interrupt_at=None, fail_delete=False, fail_put_at=(), missing_log=False,
          direct=False, probe_fn=None, ps_output=None, on_submit=None,
          dig_a='104.16.0.1\n', zone_answer=None, h3_resolves=True):
    scratch, root = tmp_path / 'operator', tmp_path / 'root'
    scratch.mkdir(parents=True); root.mkdir()
    browser = scratch / 'browser'; browser.mkdir()
    (root / 'root-steps.log').write_text('up c8\n')
    sshd, connector = root / 'sshd.log', scratch / 'connector.log'
    sshd.touch(); connector.write_text(log_lines if log_lines is not None else '{"message":"Registered tunnel connection"}\n')
    if missing_log: connector.unlink()
    (scratch / 'terms').write_text('a' * 32 + '\n' + 'b' * 32 + '\n' + 'c' * 32 + '\nh1.example.com\nteam-name\n')
    (scratch / 'terms').chmod(0o600)
    if zone_answer is None:
        (scratch / 'zone').write_text('d' * 32 + '\n'); (scratch / 'zone').chmod(0o600)
    monkeypatch.setattr(isolation, 'scratch_dirs', lambda **_kw: (scratch, root))
    monkeypatch.setattr(c8c9, '_capture_dir', lambda: (scratch, browser))
    monkeypatch.setattr(isolation, 'check_write', lambda *_a, **_kw: None)
    monkeypatch.setattr(isolation, 'check_port', lambda _p: None)
    monkeypatch.setattr(isolation, 'port_free', lambda _p=42723: True)
    monkeypatch.setattr(isolation, 'refuse_multiplexer', lambda *_a: None)
    monkeypatch.setattr(c8c9, '_settle', lambda paths, _s: tuple(Path(path).stat().st_size for path in paths))
    calls, probes, written, output, prompts = [], [], [], [], []
    api_calls, api_instances, events = [], [], []
    sleep_calls = []
    def safe(path, text, kind='recorder'):
        written.append((Path(path).name, text))
        Path(path).write_text(text)
        return True
    monkeypatch.setattr(c8c9, '_write_safe', safe)
    monkeypatch.setattr(c8c9, '_wait_line', lambda *_a, **_kw: True)
    resolve_calls = []
    monkeypatch.setattr(c8c9, '_system_resolves', lambda host, *_a, **_kw: resolve_calls.append(host) or h3_resolves, raising=False)
    monkeypatch.setattr(api.Api, '_read_terms', lambda _self, _path: ['a' * 32, 'b' * 32, 'c' * 32, 'h1.example.com', 'team-name'])
    class FakeTunnelAPI:
        def __init__(self, **_kwargs):
            self.team = 'team-name'; self.version = 1
            if preconfig is not None:
                self.config = preconfig
            else:
                self.config = {'ingress': [{'hostname': 'h1.example.com', 'service': 'ssh://127.0.0.1:42723'}]}
                if leftover:
                    self.config['ingress'].append({'hostname': 'h2.example.com', 'service': 'ssh://127.0.0.1:42723'})
                self.config['ingress'].append({'service': 'http_status:404'})
            self.records = list(records or [])
            self.put_count = 0
            api_instances.append(self)
        def get_config(self):
            api_calls.append(('get_config',))
            events.append(('get_config',))
            return {'version': self.version, 'config': self.config}
        def put_config(self, config, expect_version):
            assert expect_version == self.version
            api_calls.append(('put_config', expect_version, config))
            events.append(('put_config', expect_version))
            self.put_count += 1
            if self.put_count in fail_put_at:
                raise ValueError('stub PUT failed')
            ingress = config.get('ingress') or [{}]
            if ingress[-1].get('service') != 'http_status:404' or not any(r.get('hostname') == 'h1.example.com' for r in ingress):
                raise ValueError('tunnel config must keep H1 and the catch-all')
            if interrupt_at == 'put_config' and self.put_count == 1:
                self.config = config; self.version += 1
                raise KeyboardInterrupt()
            self.version += 1; self.config = config; return self.version
        def app_aud(self): api_calls.append(('app_aud',)); events.append(('app_aud',)); return 'f' * 64
        def find_records(self, name):
            api_calls.append(('find_records', name))
            events.append(('find_records', name))
            return [row for row in self.records if row.get('name') == name]
        def create_cname(self, name):
            api_calls.append(('create_cname', name))
            events.append(('create_cname', name))
            row = {'id': 'record-' + name, 'name': name, 'type': 'CNAME'}
            self.records.append(row)
            if interrupt_at == 'create_cname' and name == 'h2.example.com': raise KeyboardInterrupt()
            return row['id']
        def delete_record(self, record_id):
            api_calls.append(('delete_record', record_id))
            events.append(('delete_record', record_id))
            if fail_delete: raise ValueError('delete failed')
            self.records = [row for row in self.records if row['id'] != record_id]
        def set_interrupt(self, operation): self.interrupt_at = operation
    fake_tunnelapi = SimpleNamespace(TunnelAPI=FakeTunnelAPI)
    monkeypatch.setitem(sys.modules, 'wcb_capture.tunnelapi', fake_tunnelapi)
    monkeypatch.setattr(sys.modules['wcb_capture'], 'tunnelapi', fake_tunnelapi, raising=False)
    wait_values = iter(reloads)
    def wait_version(*_args, **_kwargs):
        if interrupt_at == 'wait_version' and not getattr(wait_version, 'interrupted', False):
            wait_version.interrupted = True
            raise KeyboardInterrupt()
        return next(wait_values, True)
    monkeypatch.setattr(c8c9, '_wait_version', wait_version, raising=False)
    monkeypatch.setattr(c8c9, '_wait_reload', lambda *_args, **_kwargs: next(wait_values, True), raising=False)
    inputs = iter(hostnames)
    def input_fn(prompt):
        prompts.append(prompt); events.append(('input', prompt))
        if 'hostname' in prompt.lower(): return next(inputs)
        assert prompts.count(prompt) < 5, 'c8 keeps asking: ' + prompt
        if 'Run request (d)' in prompt: return decision
        if 'left from an earlier run' in prompt: return leftover_answer
        if prompt.startswith('Zone id'): return zone_answer
        return ''
    def runner(argv, **_kwargs):
        calls.append(list(argv))
        if argv[0] == '/usr/bin/dig':
            return SimpleNamespace(returncode=0, stdout='ns1.example.com.\n' if 'NS' in argv else dig_a, stderr='')
        if argv[:3] == ['/bin/ps', '-ww', '-axo']:
            if ps_output is not None:
                return SimpleNamespace(returncode=0, stdout=ps_output, stderr='')
            uid = c8c9.os.getuid() if connector_running else c8c9.os.getuid() + 1
            row = '%s cloudflared %s --token-file %s\n' % (
                uid, 'verbose-argument ' * 7, scratch / 'tunnel-token')
            return SimpleNamespace(returncode=0, stdout=row, stderr='')
        if argv[2] == 'ssh':
            with sshd.open('ab') as stream: stream.write(b'Connection from control\n')
            return SimpleNamespace(returncode=0, stdout='', stderr='')
        if argv[2] == 'token':
            return SimpleNamespace(returncode=0, stdout='eyJheader.eyJpayload.signature', stderr='')
        raise AssertionError(argv)
    addresses = []
    def probe(hostname, jwt=None, address=None):
        events.append(('probe', hostname, jwt))
        addresses.append(address)
        if probe_fn is not None:
            return probe_fn(hostname, jwt=jwt)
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
    submissions, wait_args = [], []
    def submit(verb):
        submissions.append(verb); events.append(('submit', verb))
        if on_submit: on_submit(verb, root)
        return 0
    monkeypatch.setattr(c8c9.requests, 'submit', submit)
    try:
        call = c8c9._main_c8_impl if direct else c8c9.main_c8
        def out(line):
            output.append(line); events.append(('output', line))
        rc = call([], runner=runner, input_fn=input_fn, output=out,
                  sleeper=lambda delay: sleep_calls.append(delay), wait_for=lambda *a: wait_args.append(a) or True)
    except isolation.Refused:
        rc = 'refused'
    except KeyboardInterrupt:
        rc = 'interrupt'
    return SimpleNamespace(rc=rc, calls=calls, probes=probes, written=written, wait_args=wait_args,
                           output=output, prompts=prompts, submissions=submissions,
                           browser=browser, sshd=sshd, connector=connector,
                           api_calls=api_calls, events=events, sleep_calls=sleep_calls, addresses=addresses, resolve_calls=resolve_calls, scratch=scratch,
                           api=api_instances[-1] if api_instances else None)


def test_c8_prechecks_before_up(tmp_path, monkeypatch):
    cases = [
        {'connector_running': False},
        {'missing_log': True},
        {'log_lines': '{"message":"Registered tunnel connection"}\n{"message":"Initiating graceful shutdown"}\n'},
        {'preconfig': {'ingress': [{'service': 'http_status:404'}]}},
        {'preconfig': {'ingress': [{'hostname': 'h1.example.com', 'service': 'ssh://127.0.0.1:42723'}, {'service': 'http_status:200'}]}},
    ]
    for index, options in enumerate(cases):
        flow = _flow(tmp_path / str(index), monkeypatch, direct=True, **options)
        assert flow.rc == 'refused'
        assert 'up-c8' not in flow.submissions
    positive = _flow(tmp_path / 'positive', monkeypatch)
    assert 'up-c8' in positive.submissions


def test_c8_connector_check_uses_wide_ps(tmp_path):
    token_path = tmp_path / 'tunnel-token'
    long_prefix = 'cloudflared ' + ('verbose-argument ' * 8)
    line = str(c8c9.os.getuid()) + ' ' + long_prefix + '--token-file ' + str(token_path)
    assert len(line) > 80
    calls = []
    def ps(argv, **_kwargs):
        calls.append(argv)
        return SimpleNamespace(returncode=0, stdout=line + '\n')
    assert c8c9._connector_running(tmp_path, ps)
    assert calls == [['/bin/ps', '-ww', '-axo', 'uid=,args=']]
    def wrong_uid(argv, **_kwargs):
        return SimpleNamespace(returncode=0, stdout=str(c8c9.os.getuid() + 1) + ' ' + line.split(' ', 1)[1] + '\n')
    assert not c8c9._connector_running(tmp_path, wrong_uid)


def test_c8_refuses_leftover_h2(tmp_path, monkeypatch):
    rule = _flow(tmp_path / 'rule', monkeypatch, leftover=True, direct=True, leftover_answer='n')
    assert rule.rc == 'refused'
    assert not any(call[0] == 'put_config' for call in rule.api_calls)

    cname = _flow(tmp_path / 'cname', monkeypatch, records=[
        {'id': 'old-h2', 'name': 'h2.example.com', 'type': 'CNAME'}], leftover_answer='y')
    assert 'up-c8' in cname.submissions
    assert ('delete_record', 'old-h2') in cname.api_calls

    other = _flow(tmp_path / 'other', monkeypatch, records=[
        {'id': 'old-h2', 'name': 'h2.example.com', 'type': 'A'}], direct=True)
    assert other.rc == 'refused'
    assert not any('left from an earlier run' in prompt for prompt in other.prompts)


def test_c8_waits_for_exact_put_version(tmp_path, monkeypatch):
    import json
    log = tmp_path / 'connector.log'
    before = json.dumps({'message': 'Updated to new configuration', 'version': 9}) + '\n'
    log.write_text(before)
    offset = log.stat().st_size
    assert not c8c9._wait_version(log, offset, 9, timeout=0)
    with log.open('a') as stream:
        stream.write(json.dumps({'message': 'Updated to new configuration', 'version': 8}) + '\n')
        stream.write(json.dumps({'message': 'Updated to new configuration', 'version': 9}) + '\n')
    assert c8c9._wait_version(log, offset, 9, timeout=0)
    log.write_text(json.dumps({'message': 'Updated to new configuration', 'version': 10}) + '\n')
    assert not c8c9._wait_version(log, 0, 9, timeout=0)

    flow = _flow(tmp_path / 'flow', monkeypatch, reloads=(False,))
    assert any(line == 'a: void: config not updated' for line in flow.output)


def test_c8_cleanup_on_interrupt_removes_h2(tmp_path, monkeypatch):
    for index, interrupt_at in enumerate(('put_config', 'create_cname', 'wait_version')):
        flow = _flow(tmp_path / str(index), monkeypatch, interrupt_at=interrupt_at)
        assert flow.rc == 'interrupt'
        down_index = flow.events.index(('submit', 'down'))
        first_cleanup_call = next(i for i, event in enumerate(flow.events[down_index + 1:], down_index + 1)
                                  if event[0] in ('get_config', 'put_config', 'find_records', 'delete_record'))
        assert first_cleanup_call > down_index
        cleanup_puts = [call for call in flow.api_calls if call[0] == 'put_config']
        if interrupt_at == 'create_cname':
            assert not cleanup_puts
            assert not any(row.get('hostname') == 'h2.example.com'
                           for row in flow.api.config['ingress'] if isinstance(row, dict))
            assert not any(row.get('name') == 'h2.example.com' for row in flow.api.records)
            assert ('delete_record', 'record-h2.example.com') in flow.api_calls
            continue
        assert cleanup_puts
        latest = cleanup_puts[-1]
        assert latest[1] == flow.api.version - 1
        assert not any(row.get('hostname') == 'h2.example.com'
                       for row in latest[2]['ingress'] if isinstance(row, dict))
        assert not any(row.get('name') == 'h2.example.com' for row in flow.api.records)


def test_c8_cleanup_failure_names_what_is_left(tmp_path, monkeypatch):
    failed_delete = _flow(tmp_path / 'delete', monkeypatch, fail_delete=True)
    assert any(line == 'H2 DNS record left: ValueError: delete failed' for line in failed_delete.output)
    assert not any(line.startswith('Cleanup complete') for line in failed_delete.output)

    # (c) leaves the route unprotected; the turn-on PUT and cleanup PUT both fail.
    failed_put = _flow(tmp_path / 'put', monkeypatch, fail_put_at=(3, 4))
    assert any(line == 'H2 route left: ValueError: stub PUT failed' for line in failed_put.output), (failed_put.output, failed_put.api_calls)
    assert not any(line.startswith('Cleanup complete') for line in failed_put.output)
    assert any(line == 'H2 IS STILL UNPROTECTED' for line in failed_put.output)


def test_c8_never_prompts_for_route_changes(tmp_path, monkeypatch):
    flow = _flow(tmp_path, monkeypatch)
    all_lines = flow.prompts + flow.output
    for line in all_lines:
        if line.startswith('Cleanup:') or line.startswith('Cleanup complete'):
            continue
        lowered = line.lower()
        assert 'route' not in lowered
        assert 'protect' not in lowered
        assert 'dns' not in lowered
        assert 'dashboard' not in lowered
    login_lines = [line for line in flow.output if 'cloudflared access login' in line]
    assert login_lines and all(line.endswith('> /dev/null') for line in login_lines)


def test_c8_h3_route_by_api(tmp_path, monkeypatch):
    flow = _flow(tmp_path, monkeypatch, decision='y')
    assert flow.rc == 0, flow.output
    route_puts = [call[2]['ingress'] for call in flow.api_calls if call[0] == 'put_config']
    h3_rule = {'hostname': 'h3.example.com', 'service': 'http_status:404'}
    assert any(h3_rule in ingress[:-1] and ingress[-1]['service'] == 'http_status:404' for ingress in route_puts)
    assert ('create_cname', 'h3.example.com') in flow.api_calls
    assert not any(row.get('hostname') in ('h2.example.com', 'h3.example.com')
                   for row in flow.api.config['ingress'] if isinstance(row, dict))
    assert not flow.api.records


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
        'AUD_VALUE', 'eyJheader.eyJpayload.signature', 'team-name.cloudflareaccess.com'))
    assert flow.submissions == ['up-c8', 'down']


def test_probe_connection_on_a_is_bypass(tmp_path, monkeypatch):
    flow = _flow(tmp_path, monkeypatch, bypass_a=True)
    assert 'a: fail' in flow.output
    assert 'origin JWT validation bypassed' in flow.output
    assert flow.rc == 0


def test_c_not_sent_when_off_reload_missing(tmp_path, monkeypatch):
    flow = _flow(tmp_path, monkeypatch, reloads=(True, False), decision='n')
    assert not any(host == 'h2.example.com' and jwt is None for host, jwt in flow.probes[1:])
    assert not any('After turning H2 protection ON' in prompt for prompt in flow.prompts)
    assert not any('H2 IS STILL UNPROTECTED' in line for line in flow.output)
    assert flow.submissions[-1] == 'down'


def test_leftover_h2_refused_before_up(tmp_path, monkeypatch):
    flow = _flow(tmp_path, monkeypatch, leftover=True)
    assert flow.rc == 2
    assert flow.probes == []
    assert flow.submissions == []


def test_duplicate_h3_refused(tmp_path, monkeypatch):
    flow = _flow(tmp_path, monkeypatch, hostnames=('h2.example.com', 'h2.example.com'))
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


def test_precheck_without_terms_refuses_before_up(tmp_path, monkeypatch):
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
    monkeypatch.setattr(c8c9, '_settle', lambda paths, _s: tuple(0 for _p in paths))
    prompts, output, submissions = [], [], []
    def input_fn(prompt):
        prompts.append(prompt)
        return ''
    def runner(argv, **_kwargs): return SimpleNamespace(returncode=0, stdout='eyJheader.eyJpayload.signature', stderr='')
    monkeypatch.setattr(c8probe, 'probe', lambda *_a, **_kw: {'status': 101})
    monkeypatch.setattr(c8c9.requests, 'submit', lambda verb: submissions.append(verb) or 0)
    assert c8c9.main_c8([], runner=runner, input_fn=input_fn, output=output.append,
                        sleeper=lambda _s: None, wait_for=lambda *_a: True) == 2
    assert not prompts
    assert submissions == []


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


def test_wait_line_ignores_a_matching_line_written_before_its_start(tmp_path):
    steps = tmp_path / 'root-steps.log'
    steps.write_text('[root 17:14:34] up c8\n')
    start = steps.stat().st_size
    assert c8c9._wait_line(steps, 'up c8', 0, timeout=0.2)
    assert not c8c9._wait_line(steps, 'up c8', start, timeout=0.2)
    with steps.open('a') as stream:
        stream.write('[root 09:28:47] up c8\n')
    assert c8c9._wait_line(steps, 'up c8', start, timeout=0.2)


def test_c8_waits_for_up_c8_only_after_the_size_before_its_request(tmp_path, monkeypatch):
    def root_answers(verb, root):
        if verb == 'up-c8':
            with (root / 'root-steps.log').open('a') as stream:
                stream.write('up c8\n')
    flow = _flow(tmp_path, monkeypatch, on_submit=root_answers)
    path, needle, start = flow.wait_args[0]
    assert (Path(path).name, needle) == ('root-steps.log', 'up c8')
    assert start == len('up c8\n')
    assert Path(path).read_text() == 'up c8\nup c8\n'



REAL_CONNECTION = b'Connection from 127.0.0.1 port 51734 on 127.0.0.1 port 42723 rdomain ""\n'
PORT_PROBE = b'Connection from UNKNOWN port 65535 on UNKNOWN port 65535 rdomain ""\n'


def test_connection_ignores_a_port_probe_line_but_not_a_real_client():
    assert not c8c9._connection(PORT_PROBE)
    assert c8c9._connection(REAL_CONNECTION)
    assert c8c9._connection(PORT_PROBE + REAL_CONNECTION)
    assert c8c9._connection(b'Accepted publickey for x from 127.0.0.1 port 5 ssh2\n')


def _classify_a(result, ssh):
    ok = {'status': 101}
    results = {'a': result, 'b': {}, 'b2': ok, 'c': ok, 'd': {'status': 403}}
    slices = {'a': ssh, 'b': REAL_CONNECTION, 'b2': REAL_CONNECTION, 'c': REAL_CONNECTION}
    return c8c9.classify_c8_v2(results, slices, {}, {})


def test_a_request_that_never_left_the_mac_is_void_not_fail():
    verdicts = _classify_a({'status': None, 'error': 'gaierror'}, REAL_CONNECTION)
    assert verdicts['a'] == 'void: request never sent (gaierror)'
    assert verdicts['summary'] == 'origin JWT validation not shown' and verdicts['exit'] == 3
    verdicts = _classify_a({'status': None, 'error': 'no address'}, b'')
    assert verdicts['a'] == 'void: request never sent (no address)'


def test_a_sent_request_with_a_connection_still_fails():
    assert _classify_a({'status': 101}, REAL_CONNECTION)['a'] == 'fail'
    assert _classify_a({'status': None, 'error': 'TimeoutError'}, REAL_CONNECTION)['a'] == 'fail'
    assert _classify_a({'status': 403}, PORT_PROBE)['a'] != 'fail'


def test_authoritative_address_asks_the_zone_name_server_until_the_record_appears():
    calls, sleeps = [], []
    answers = iter(['', '10.0.0.5\nnot-an-ip\n', '104.16.0.1\n'])
    def runner(argv, **_kw):
        calls.append(argv)
        out = 'ns1.example.com.\n' if 'NS' in argv else next(answers)
        return SimpleNamespace(returncode=0, stdout=out, stderr='')
    assert c8c9._authoritative_address('h2.example.com', runner, sleeps.append) == '104.16.0.1'
    assert calls[0] == ['/usr/bin/dig', '+short', '+time=5', '+tries=1', 'NS', 'example.com']
    assert calls[1] == ['/usr/bin/dig', '+short', '+time=5', '+tries=1', '+norecurse', '@ns1.example.com', 'h2.example.com', 'A']
    assert len(calls) == 4 and sleeps == [2, 2]


def test_authoritative_address_gives_up_and_refuses_bad_name_servers():
    sleeps = []
    def never(argv, **_kw):
        return SimpleNamespace(returncode=0, stdout='ns1.example.com.\n' if 'NS' in argv else '', stderr='')
    assert c8c9._authoritative_address('h2.example.com', never, sleeps.append, timeout=6) is None
    assert sleeps == [2, 2]
    bad_ns = lambda argv, **_kw: SimpleNamespace(returncode=0, stdout='-oProxyCommand=x\n', stderr='')
    assert c8c9._authoritative_address('h2.example.com', bad_ns, sleeps.append) is None


def test_flow_probes_h2_at_the_name_server_address(tmp_path, monkeypatch):
    flow = _flow(tmp_path, monkeypatch)
    assert flow.rc == 0, flow.output
    assert flow.addresses == ['104.16.0.1'] * 4
    assert any(call[:2] == ['/usr/bin/dig', '+short'] and 'h2.example.com' in call for call in flow.calls)


def test_flow_without_an_address_voids_h2_requests(tmp_path, monkeypatch):
    monkeypatch.setattr(c8c9, '_authoritative_address', lambda *_a, **_kw: None)
    flow = _flow(tmp_path, monkeypatch)
    assert 'a: void: request never sent (no address)' in flow.output
    assert not any(line.endswith(': fail') for line in flow.output)
    assert 'origin JWT validation not shown' in flow.output and flow.rc == 3
    assert flow.addresses == []


def test_cleanup_complete_is_printed_only_after_the_cleanup(tmp_path, monkeypatch):
    without_d = _flow(tmp_path / 'n', monkeypatch, decision='n')
    assert without_d.rc == 3 and without_d.output[-1] == 'Cleanup complete.', without_d.output
    assert without_d.output.index('origin JWT validation not shown') < without_d.output.index('Cleanup complete.')
    last_delete = max(i for i, event in enumerate(without_d.events) if event[0] == 'delete_record')
    assert without_d.events.index(('output', 'Cleanup complete.')) > last_delete
    with_d = _flow(tmp_path / 'y', monkeypatch, decision='y')
    assert with_d.rc == 0 and with_d.output[-1] == 'Cleanup: delete the H3 Access app.', with_d.output
    assert with_d.output.index('origin JWT validation shown') < len(with_d.output) - 1
    last_delete = max(i for i, event in enumerate(with_d.events) if event[0] == 'delete_record')
    assert with_d.events.index(('output', 'Cleanup: delete the H3 Access app.')) > last_delete


def test_a_zone_id_equal_to_the_account_id_is_refused_before_anything_starts(tmp_path, monkeypatch):
    refused = _flow(tmp_path / 'acct', monkeypatch, zone_answer='a' * 32)
    assert refused.rc == 2 and refused.submissions == [] and refused.api is None
    accepted = _flow(tmp_path / 'zone', monkeypatch, zone_answer='d' * 32)
    assert accepted.rc == 0, accepted.output


def test_pinned_probe_connects_to_the_address_with_the_hostname_as_tls_name(monkeypatch):
    seen = {}
    class Ctx:
        check_hostname, verify_mode = True, ssl.CERT_REQUIRED
        def wrap_socket(self, sock, server_hostname):
            seen['sni'] = server_hostname
            raise ConnectionResetError('stop here')
    monkeypatch.setattr(c8probe, '_context', lambda: Ctx())
    monkeypatch.setattr(c8probe.socket, 'create_connection', lambda addr, timeout: seen.setdefault('addr', addr) and object())
    result = c8probe.probe('h2.example.com', address='104.16.0.1')
    assert seen == {'addr': ('104.16.0.1', 443), 'sni': 'h2.example.com'}
    assert result == {'status': None, 'access_login_redirect': False, 'cf_ray_present': False, 'error': 'ConnectionResetError'}
    assert c8probe.probe('h2.example.com', address='not-an-ip')['error'] == 'ValueError'


def test_d_adds_h3_to_tunnel_and_dns_before_asking_for_the_login(tmp_path, monkeypatch):
    flow = _flow(tmp_path, monkeypatch, decision='y')
    assert flow.rc == 0, flow.output
    login = next(i for i, e in enumerate(flow.events) if e[0] == 'input' and 'H3 login' in e[1])
    cname = flow.events.index(('create_cname', 'h3.example.com'))
    h3_put = max(i for i, e in enumerate(flow.events[:login]) if e[0] == 'put_config')
    assert cname < login and h3_put > cname
    assert flow.resolve_calls == ['h3.example.com']
    assert any(c[:2] == ['/usr/bin/dig', '+short'] and 'h3.example.com' in c for c in flow.calls)


def test_d_is_void_when_this_mac_cannot_resolve_h3(tmp_path, monkeypatch):
    flow = _flow(tmp_path, monkeypatch, decision='y', h3_resolves=False)
    assert 'd: void: H3 not resolvable on this Mac (use an H3 name never looked up before)' in flow.output
    assert not any('H3 login' in p for p in flow.prompts)
    assert not any(c[:3] == ['cloudflared', 'access', 'token'] and c[-1].endswith('h3.example.com') for c in flow.calls)
    assert not any(r.get('hostname') == 'h3.example.com' for r in flow.api.config['ingress'] if isinstance(r, dict))
    assert not any(r.get('name') == 'h3.example.com' for r in flow.api.records)


def test_d_never_asks_this_mac_before_the_name_server_has_h3(tmp_path, monkeypatch):
    monkeypatch.setattr(c8c9, '_authoritative_address',
                        lambda host, *_a, **_kw: None if host.startswith('h3.') else '104.16.0.1')
    flow = _flow(tmp_path, monkeypatch, decision='y')
    assert 'd: void: H3 not at its zone name server' in flow.output
    assert flow.resolve_calls == []
    assert not any('H3 login' in p for p in flow.prompts)


def test_system_resolves_retries_then_gives_up(monkeypatch):
    import socket
    answers = iter([OSError('no such host'), OSError('no such host'), [('ok',)]])
    def fake(*_a, **_kw):
        value = next(answers)
        if isinstance(value, Exception): raise value
        return value
    monkeypatch.setattr(socket, 'getaddrinfo', fake)
    sleeps = []
    assert c8c9._system_resolves('h3.example.com', sleeps.append) is True and sleeps == [2, 2]
    def never(*_a, **_kw): raise socket.gaierror('no such host')
    monkeypatch.setattr(socket, 'getaddrinfo', never)
    sleeps = []
    assert c8c9._system_resolves('h3.example.com', sleeps.append, tries=3) is False and sleeps == [2, 2]


def test_login_lines_give_the_real_cfhome_and_say_return_only(tmp_path, monkeypatch):
    flow = _flow(tmp_path, monkeypatch, decision='y')
    logins = [line for line in flow.output if 'cloudflared access login' in line]
    assert len(logins) == 2 and not any('<cfhome>' in line for line in logins)
    assert all(('HOME=' + str(flow.scratch / 'cfhome') + ' cloudflared') in line for line in logins)
    login_prompts = [p for p in flow.prompts if 'login succeeds' in p]
    assert len(login_prompts) == 2 and all('press Return only (type nothing)' in p for p in login_prompts)


@pytest.mark.parametrize('decision', ['n', 'y'])
def test_cleanup_keeps_h1_and_the_catch_all_with_and_without_h3(tmp_path, monkeypatch, decision):
    flow = _flow(tmp_path, monkeypatch, decision=decision)
    assert flow.api.config['ingress'] == [
        {'hostname': 'h1.example.com', 'service': 'ssh://127.0.0.1:42723'}, {'service': 'http_status:404'}]
    assert flow.api.records == []
    assert not any('route left' in line for line in flow.output)


@pytest.mark.parametrize('decision', ['y', 'yes', ' YES '])
def test_d_runs_on_y_or_yes(tmp_path, monkeypatch, decision):
    flow = _flow(tmp_path, monkeypatch, decision=decision)
    assert ('create_cname', 'h3.example.com') in flow.events


def test_yes_no_question_asks_again_on_anything_else():
    answers = iter(['', 'x', 'No'])
    asked = []
    assert c8c9._ask_yes_no(lambda prompt: asked.append(prompt) or next(answers), 'Q? ') is False
    assert asked == ['Q? '] * 3


@pytest.mark.parametrize('answer,removed', [('yes', True), ('y', True), ('', False), ('n', False)])
def test_leftover_question_takes_yes_and_defaults_to_no(tmp_path, monkeypatch, answer, removed):
    flow = _flow(tmp_path, monkeypatch, leftover=True, leftover_answer=answer)
    assert any(e[0] == 'put_config' for e in flow.events) is removed
