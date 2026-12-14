"""Read-only incident source tests. Captured kubectl error lines: Hostinger, 2026-12-14 (proof 2)."""

import subprocess

import pytest

from hermes import incident_sources as src


def test_kube_result_for_every_captured_message():
    # Host m4, 2026-12-14; verbatim real stderr from docs/assets/2026-12-14-incident-bc-proofs.txt item 2.
    captured = (
        ('Unable to connect to the server: context deadline exceeded', "timed_out"),
        ('The connection to the server 127.0.0.1:18879 was refused - did you specify the right host or port?', "refused"),
        ('error: You must be logged in to the server (the server has asked for the client to provide credentials)', "unauthorised"),
        ('Error from server (InternalError): an error on the server ("") has prevented the request from succeeding', "server_error"),
        ('Unable to connect to the server: dial tcp: lookup nothing.invalid: no such host', "not_resolved"),
        ('error: context "missing" does not exist', "not_configured"),
    )
    cases = captured + (("does not exist together with context", "not_configured"),
             ("The connection to the server was refused", "refused"),
             ("connection refused", "refused"), ("Deadline exceeded", "timed_out"),
             ("i/o timeout", "timed_out"), ("timed out", "timed_out"),
             ("handshake timeout", "timed_out"), ("no such host", "not_resolved"),
             ("You must be logged in", "unauthorised"), ("provide credentials", "unauthorised"),
             ("forbidden", "unauthorised"), ("Error on the server", "server_error"),
             ("InternalError", "server_error"), ("ServiceUnavailable", "server_error"),
             ("unmatched", "other"))
    assert all(src.kube_result(1, line) == expected for line, expected in cases)
    assert src.kube_result(0, "anything") == "answered"
    assert src.kube_result(1, "") == "other"
    assert src.kube_result(1, "the server does not exist") == "other"
    assert src.kube_result(1, "context") == "other"


def test_app_api_command_is_bounded_and_raw():
    calls = []
    assert src.app_api(lambda *args: calls.append(args) or (0, "ok", ""), "ctx") == {
        "exit_status": 0, "transport_result": "answered"}
    assert calls == [(["kubectl", "--context", "ctx", "get", "--raw", "/readyz",
                       "--request-timeout=5s"], 8)]
    assert src.app_api(lambda *_: pytest.fail("ran"), "") is None


def test_failed_kubectl_is_never_recorded_as_healthy():
    row = src.app_api(lambda *_: (1, "", "connection refused"), "ctx")
    assert row == {"exit_status": 1, "transport_result": "refused"}
    assert "total" not in row and "not_ready" not in row


def test_app_workloads_counts_not_ready():
    calls = []
    payload = '{"items":[{"spec":{},"status":{}},{"spec":{"replicas":0},"status":{}},{"spec":{"replicas":3},"status":{"readyReplicas":2}}]}'
    runner = lambda *args: calls.append(args) or (0, payload, "")
    assert src.app_workloads(runner, "c", "ns") == {
        "exit_status": 0, "transport_result": "answered", "total": 3, "not_ready": 2}
    assert calls == [(["kubectl", "--context", "c", "get", "--raw",
                       "/apis/apps/v1/namespaces/ns/deployments?limit=100",
                       "--request-timeout=5s"], 8)]
    for malformed in ('{"items": {}}', "{}", '{"items": null}', "not json"):
        with pytest.raises(ValueError):
            src.app_workloads(lambda *_, malformed=malformed: (0, malformed, ""), "c")
    refused = 'The connection to the server 127.0.0.1:18879 was refused - did you specify the right host or port?'
    assert src.app_workloads(lambda *_: (1, "", refused), "c") == {
        "exit_status": 1, "transport_result": "refused"}
    assert src.app_workloads(lambda *_: pytest.fail("ran"), "") is None


def test_origins_skips_path_rules_and_non_local_services(tmp_path):
    from hermes.sensors import configured_hosts

    config = tmp_path / "config.yml"
    config.write_text("ingress:\n  - hostname: a.example.test\n    path: /x\n    service: http_status:404\n  - hostname: a.example.test\n    service: http://127.0.0.1:8000\n  - hostname: a.example.test\n    service: http://127.0.0.1:8001\n  - hostname: b.example.test\n    service: http://10.0.0.1:80\n  - hostname: c.example.test\n    service: http://127.0.0.1:80/path\n  - hostname: d.example.test\n    service: https://127.0.0.1:443\n")
    assert src.origins(config) == {"a.example.test": "http://127.0.0.1:8000"}
    shipped = src.origins()
    assert set(shipped) == set(configured_hosts()) and len(shipped) == 7


def test_local_origins_asks_only_failing_hosts_with_their_host_header():
    import threading

    calls = []
    release_first = threading.Event()
    def runner(argv, timeout):
        calls.append((argv, timeout))
        host = argv[9].split(": ", 1)[1]
        if host == "first.example.test":
            assert release_first.wait(2)
            return 0, "200", ""
        release_first.set()
        return 0, "302", ""
    record = {"data": {"hosts": [{"host": "ok.example.test", "healthy": True},
                                  {"host": "first.example.test", "healthy": False},
                                  {"host": "last.example.test", "healthy": False}]}}
    origins = {"ok.example.test": "http://127.0.0.1:1", "first.example.test": "http://127.0.0.1:2",
               "last.example.test": "http://127.0.0.1:3"}
    got = src.local_origins(runner, record, origins)
    assert got == {"hosts": [
        {"host": "first.example.test", "code": "200", "exit_status": 0, "transport_result": "answered"},
        {"host": "last.example.test", "code": "302", "exit_status": 0, "transport_result": "answered"}]}
    expected_calls = [(["curl", "-s", "--max-time", "3", "-o", "/dev/null", "-w",
                        "%{http_code}", "-H", f"Host: {host}", "--", address], 5)
                      for host, address in (("first.example.test", "http://127.0.0.1:2/"),
                                            ("last.example.test", "http://127.0.0.1:3/"))]
    assert sorted(calls) == sorted(expected_calls)

    for exit_status, expected in ((28, "timed_out"), (6, "other"), (7, "refused")):
        row = src.local_origins(lambda *_: (exit_status, "200", ""),
                                {"data": {"hosts": [{"host": "first.example.test", "healthy": False}]}},
                                origins)["hosts"][0]
        assert row == {"host": "first.example.test", "code": "000", "exit_status": exit_status,
                       "transport_result": expected}
    malformed_code = src.local_origins(lambda *_: (0, "200 OK", ""),
                                       {"data": {"hosts": [{"host": "first.example.test", "healthy": False}]}},
                                       origins)["hosts"][0]
    assert malformed_code["code"] == "000" and malformed_code["transport_result"] == "answered"

    large_hosts = [{"host": f"h{index}.example.test", "healthy": False} for index in range(25)]
    many_calls = []
    many = src.local_origins(lambda argv, _timeout: many_calls.append(argv) or (0, "200", ""),
                             {"data": {"hosts": large_hosts}},
                             {row["host"]: "http://127.0.0.1:1234" for row in large_hosts})
    assert len(many["hosts"]) == len(many_calls) == 20

    for record_without_target, address_map in (
        ({"data": {"hosts": [{"host": "ok.example.test", "healthy": True}]}}, origins),
        ({"data": {"hosts": [{"host": "missing.example.test", "healthy": False}]}}, origins),
    ):
        assert src.local_origins(lambda *_: pytest.fail("ran"), record_without_target, address_map) is None


def test_local_origins_runs_at_the_same_time_and_survives_a_timeout():
    import threading
    barrier = threading.Barrier(3)
    def runner(argv, _timeout):
        barrier.wait(timeout=2)
        if "a.example.test" in " ".join(argv):
            raise subprocess.TimeoutExpired(argv, 5)
        return 7, "", ""
    record = {"data": {"hosts": [{"host": f"{x}.example.test", "healthy": False}
                                  for x in "abc"]}}
    rows = src.local_origins(runner, record, {f"{x}.example.test": "http://127.0.0.1:1" for x in "abc"})["hosts"]
    assert [row["host"] for row in rows] == [f"{x}.example.test" for x in "abc"]
    assert rows[0]["transport_result"] == "timed_out" and rows[0]["code"] == "000"
