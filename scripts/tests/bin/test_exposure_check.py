import contextlib
import errno
import importlib.machinery
import importlib.util
import json
import socket
import threading
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parents[3]
SCRIPT = ROOT / 'bin/k3dm-exposure-check'


def load():
    loader = importlib.machinery.SourceFileLoader('exposure_check', str(SCRIPT))
    spec = importlib.util.spec_from_loader(loader.name, loader)
    module = importlib.util.module_from_spec(spec)
    loader.exec_module(module)
    return module


@pytest.fixture
def harness(tmp_path, monkeypatch):
    assert tmp_path.is_dir() and tmp_path != Path.home()
    stub = tmp_path / 'kubectl'
    stub.write_text('#!/bin/sh\ncat "$EXPOSURE_FIXTURE"\n')
    stub.chmod(0o755)
    data = tmp_path / 'data.json'
    allow = tmp_path / 'allow.tsv'
    monkeypatch.setenv('PATH', str(tmp_path) + ':' + __import__('os').environ['PATH'])
    monkeypatch.setenv('EXPOSURE_FIXTURE', str(data))
    assert stub.parent == tmp_path and data.parent == tmp_path
    def run(items, allowed, capsys, extra=()):
        data.write_text(json.dumps({'items': items}))
        allow.write_text('context\tport\treason\tapproved\n' + ''.join(f'test\t{p}\t{reason}\toperator\n' for p, reason in allowed))
        rc = load().main(['--context', 'test', '--allow-file', str(allow), '--include-loopback', '--extra-ports', '', '--timeout', '0.1', *extra])
        out = capsys.readouterr()
        assert '127.0.0.1' not in out.out + out.err and '::1' not in out.out + out.err
        return rc, out.out, out.err
    return run


@contextlib.contextmanager
def listener(family=socket.AF_INET, port=0):
    sock = socket.socket(family)
    sock.bind(('::1' if family == socket.AF_INET6 else '127.0.0.1', port))
    sock.listen(20)
    received = []
    stop = threading.Event()
    sock.settimeout(.1)
    def serve():
        while not stop.is_set():
            try:
                conn, _ = sock.accept()
                with conn:
                    conn.settimeout(.2)
                    received.append(conn.recv(1024))
            except socket.timeout:
                pass
    thread = threading.Thread(target=serve, daemon=True)
    thread.start()
    try:
        yield sock.getsockname()[1], received
    finally:
        stop.set()
        thread.join(1)
        sock.close()


def node(addr='127.0.0.1'):
    return {'kind': 'Node', 'status': {'addresses': [{'type': 'InternalIP', 'address': addr}]}}


def service(port, name='service', **spec):
    return {'kind': 'Service', 'metadata': {'namespace': 'monitoring', 'name': name}, 'spec': {'ports': [{'nodePort': port}], **spec}}


def test_reports_open_ports_without_addresses(harness, capsys):
    with contextlib.ExitStack() as stack:
        values = [stack.enter_context(listener())[0] for _ in range(5)]
        canary, a, b, lb, host = values
        idle_sock = socket.socket(); idle_sock.bind(('127.0.0.1', 0)); idle = idle_sock.getsockname()[1]; idle_sock.close()
        items = [node(), service(a, 'a'), service(b, 'b'), service(idle, 'idle'), {'kind': 'Service', 'metadata': {'namespace': 'monitoring', 'name': 'lb'}, 'spec': {'type': 'LoadBalancer', 'ports': [{'port': lb}]}}, {'kind': 'Pod', 'metadata': {'namespace': 'monitoring', 'name': 'pod'}, 'spec': {'hostNetwork': True, 'containers': [{'ports': [{'containerPort': host}]}]}}]
        rc, out, _ = harness(items, [(canary, 'canary')], capsys)
        assert rc == 1
        for port, name in ((a, 'a'), (b, 'b'), (lb, 'lb'), (host, 'pod')):
            assert f'tcp {port} ipv4 open [monitoring/{name}]' in out
        assert f'tcp {idle} ipv4 closed [monitoring/idle]' in out
        rc, out, _ = harness(items, [(p, 'reason' + str(p)) for p in values], capsys)
        assert rc == 0
        for port in values: assert f'allowed: reason{port}' in out


def test_allowlist_passes(harness, capsys):
    with contextlib.ExitStack() as stack:
        values = [stack.enter_context(listener())[0] for _ in range(5)]
        items = [node()] + [service(port, 'allowed-' + str(port)) for port in values[1:]]
        rc, out, _ = harness(items, [(port, 'reason' + str(port)) for port in values], capsys)
        assert rc == 0
        for port in values:
            line = next(line for line in out.splitlines() if line.startswith(f'tcp {port} '))
            assert line.endswith('allowed: reason' + str(port))


def test_allow_file_requires_reason(harness, capsys):
    rc, out, _ = harness([node()], [(1234, '')], capsys)
    assert rc == 2 and 'tcp ' not in out


def test_externalips_and_hostport(harness, capsys):
    with listener() as (canary, _), listener() as (a, _), listener() as (b, _):
        items = [node(), {'kind': 'Service', 'metadata': {'name': 'external'}, 'spec': {'externalIPs': ['192.0.2.1'], 'ports': [{'port': a}]}}, {'kind': 'Pod', 'metadata': {'name': 'pod'}, 'spec': {'containers': [{'ports': [{'hostPort': b}]}]}}]
        rc, out, _ = harness(items, [(canary, 'canary')], capsys)
        assert rc == 1 and f'tcp {a} ipv4 open' in out and f'tcp {b} ipv4 open' in out


def test_open_port_fails_even_without_canary(harness, capsys):
    with listener() as (port, _):
        rc, out, _ = harness([node(), service(port)], [(1, 'canary')], capsys)
        assert rc == 1 and 'FAILED' in out


def test_ipv6_loopback(harness, capsys):
    try:
        with listener(socket.AF_INET6) as (port, _):
            rc, out, _ = harness([node('::1')], [(port, 'canary')], capsys)
            assert rc == 0 and f'tcp {port} ipv6 open' in out
    except OSError as error:
        if error.errno not in (errno.EAFNOSUPPORT, errno.EADDRNOTAVAIL, errno.EPROTONOSUPPORT):
            raise
        pytest.skip('IPv6 loopback unavailable')


def test_inconclusive_cases(harness, capsys):
    for items in ([], [node()], [node('10.0.0.1')]):
        rc, out, err = harness(items, [(1, 'canary')], capsys)
        assert rc == 2 and 'INCONCLUSIVE' in out
        assert '10.0.0.1' not in out + err


def test_kubectl_failure_is_exit_2(harness, capsys, monkeypatch):
    monkeypatch.setenv('PATH', '/nonexistent')
    rc, out, _ = harness([node()], [(1, 'canary')], capsys)
    assert rc == 2 and 'tcp ' not in out


def test_socket_errors_have_no_traceback(harness, capsys, monkeypatch):
    def fail(*args, **kwargs): raise OSError(errno.ENETUNREACH, 'unreachable')
    monkeypatch.setattr(socket, 'create_connection', fail)
    rc, out, err = harness([node()], [(1, 'canary')], capsys)
    assert rc == 2 and 'unreachable' in out and 'Traceback' not in err


def test_never_sends_data(harness, capsys):
    with listener() as (port, received):
        rc, _, _ = harness([node()], [(port, 'canary')], capsys)
        assert rc == 0
    assert received == [b'']


def test_hostinger_api_port_is_not_in_shipped_allow_file(tmp_path, monkeypatch, capsys):
    assert tmp_path.is_dir() and tmp_path != Path.home()
    allow_file = ROOT / 'scripts/etc/security/public-ports.tsv'
    assert allow_file.is_file()
    assert not any(line.split('\t')[:2] == ['ubuntu-hostinger', '6443']
                   for line in allow_file.read_text().splitlines() if line and not line.startswith('context'))
    try:
        api_listener = listener(port=6443)
        port, received = api_listener.__enter__()
    except OSError as error:
        pytest.skip(f'cannot bind loopback 6443 for isolated exposure check: {error}')
    try:
        data = tmp_path / 'exposure.json'
        stub = tmp_path / 'kubectl'
        stub.write_text('#!/bin/sh\ncat "$EXPOSURE_FIXTURE"\n')
        stub.chmod(0o755)
        data.write_text(json.dumps({'items': [node()]}))
        monkeypatch.setenv('PATH', str(tmp_path) + ':' + __import__('os').environ['PATH'])
        monkeypatch.setenv('EXPOSURE_FIXTURE', str(data))
        rc = load().main(['--context', 'ubuntu-hostinger', '--allow-file', str(allow_file),
                          '--include-loopback', '--extra-ports', '6443', '--timeout', '0.1'])
        out = capsys.readouterr().out
        assert rc == 1 and 'FAILED' in out
    finally:
        api_listener.__exit__(None, None, None)
