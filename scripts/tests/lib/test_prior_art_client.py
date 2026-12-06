import json
import http.server
import re
import sys
import threading
from pathlib import Path

import pytest

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "lib"))
import prior_art_client as client


class Response:
    def __init__(self, status, payload):
        self.status = status
        self.payload = json.dumps(payload).encode()

    def read(self, size):
        assert size == 262144
        return self.payload

    def getcode(self):
        return self.status


class Opener:
    def __init__(self, responses):
        self.responses = list(responses)
        self.requests = []
        self.timeouts = []

    def open(self, request, timeout):
        self.requests.append(request)
        self.timeouts.append(timeout)
        item = self.responses.pop(0)
        if isinstance(item, Exception):
            raise item
        return item


def start_server(handler):
    server = http.server.HTTPServer(("127.0.0.1", 0), handler)
    worker = threading.Thread(target=server.serve_forever, daemon=True)
    worker.start()
    return server, worker


def stop_server(server, worker):
    server.shutdown()
    worker.join(timeout=2)
    server.server_close()


def run(opener, **kwargs):
    return client.lookup(
        "prior art", base_url="http://127.0.0.1:19443", token_reader=lambda timeout: "secret",
        opener=opener, sleep=lambda delay: None, **kwargs
    )


def test_success_request_contract_and_optional_fields():
    opener = Opener([
        Response(202, {"job_id": "deadbeef"}),
        Response(200, {"status": "success", "exit_code": 0, "output": json.dumps([
            {"path": "docs/bugs/a.md", "score": 0.8, "title": "A", "priority": "P2"},
            {"path": "ignored", "score": 0.1},
        ])}),
    ])
    state, results = run(opener, k=1)
    assert state == "ok"
    assert results == [{"path": "docs/bugs/a.md", "score": 0.8, "title": "A", "priority": "P2"}]
    request = opener.requests[0]
    assert request.full_url == "http://127.0.0.1:19443/api/v1/make"
    assert request.get_header("Authorization") == "Bearer secret"
    assert json.loads(request.data) == {"target": "find-similar-docs", "args": {"Q": "prior art", "K": "1", "FORMAT": "json"}, "quiet": True}


def test_parse_keeps_valid_corpus_indexed_at():
    output = json.dumps([{"path": "docs/plans/a.md", "score": 0.8,
                          "corpus_indexed_at": "2026-12-06T21:00:00Z"}])
    opener = Opener([
        Response(202, {"job_id": "deadbeef"}),
        Response(200, {"status": "success", "exit_code": 0, "output": output}),
    ])
    state, results = run(opener)
    assert state == "ok"
    assert results == [{"path": "docs/plans/a.md", "score": 0.8,
                        "corpus_indexed_at": "2026-12-06T21:00:00Z"}]


@pytest.mark.parametrize("value", [123, "yesterday", "2026-12-06T21:00:00+00:00", "2026-12-06T21:00:00Z\n"])
def test_parse_drops_invalid_corpus_indexed_at(value):
    output = json.dumps([{"path": "docs/plans/a.md", "score": 0.8,
                          "corpus_indexed_at": value}])
    opener = Opener([
        Response(202, {"job_id": "deadbeef"}),
        Response(200, {"status": "success", "exit_code": 0, "output": output}),
    ])
    state, results = run(opener)
    assert state == "ok"
    assert results == [{"path": "docs/plans/a.md", "score": 0.8}]


def test_local_http_server_end_to_end():
    seen = []

    class Handler(http.server.BaseHTTPRequestHandler):
        def do_POST(self):
            request_body = self.rfile.read(int(self.headers.get("Content-Length", "0")))
            seen.append((self.path, self.headers.get("Authorization"), json.loads(request_body)))
            response_body = b'{"job_id":"0123abcd"}'
            self.send_response(202)
            self.send_header("Content-Length", str(len(response_body)))
            self.end_headers()
            self.wfile.write(response_body)

        def do_GET(self):
            seen.append((self.path, self.headers.get("Authorization")))
            response_body = b'{"status":"success","exit_code":0,"output":"[]"}'
            self.send_response(200)
            self.send_header("Content-Length", str(len(response_body)))
            self.end_headers()
            self.wfile.write(response_body)

        def log_message(self, *_args):
            return

    server = http.server.HTTPServer(("127.0.0.1", 0), Handler)
    worker = threading.Thread(target=server.serve_forever, daemon=True)
    worker.start()
    try:
        result = client.lookup("q", base_url="http://127.0.0.1:%d" % server.server_port,
                              token_reader=lambda _timeout: "local-secret", sleep=lambda _delay: None)
    finally:
        server.shutdown()
        worker.join(timeout=2)
        server.server_close()
    assert result == ("ok", [])
    assert seen == [
        ("/api/v1/make", "Bearer local-secret", {"target": "find-similar-docs", "args": {"Q": "q", "K": "5", "FORMAT": "json"}, "quiet": True}),
        ("/api/v1/status/0123abcd", "Bearer local-secret"),
    ]


def test_token_newline_is_removed_before_authorization_header():
    seen = []

    class Handler(http.server.BaseHTTPRequestHandler):
        def do_POST(self):
            self.rfile.read(int(self.headers.get("Content-Length", "0")))
            seen.append(self.headers.get("Authorization"))
            response_body = b'{"job_id":"0123abcd"}'
            self.send_response(202)
            self.send_header("Content-Length", str(len(response_body)))
            self.end_headers()
            self.wfile.write(response_body)

        def do_GET(self):
            seen.append(self.headers.get("Authorization"))
            response_body = b'{"status":"success","exit_code":0,"output":"[]"}'
            self.send_response(200)
            self.send_header("Content-Length", str(len(response_body)))
            self.end_headers()
            self.wfile.write(response_body)

        def log_message(self, *_args):
            return

    server, worker = start_server(Handler)
    try:
        result = client.lookup("q", base_url="http://127.0.0.1:%d" % server.server_port,
                               token_reader=lambda _timeout: "secret-token\n", sleep=lambda _delay: None)
    finally:
        stop_server(server, worker)
    assert result == ("ok", [])
    assert seen == ["Bearer secret-token", "Bearer secret-token"]


def test_default_opener_ignores_loopback_proxy_trap(monkeypatch):
    proxy_hits = []
    webhook_hits = []

    class TrapHandler(http.server.BaseHTTPRequestHandler):
        def do_POST(self):
            self.rfile.read(int(self.headers.get("Content-Length", "0")))
            proxy_hits.append(self.path)
            self.send_response(502)
            self.send_header("Content-Length", "0")
            self.end_headers()

        do_GET = do_POST

        def log_message(self, *_args):
            return

    class WebhookHandler(http.server.BaseHTTPRequestHandler):
        def do_POST(self):
            self.rfile.read(int(self.headers.get("Content-Length", "0")))
            webhook_hits.append(self.path)
            response_body = b'{"job_id":"0123abcd"}'
            self.send_response(202)
            self.send_header("Content-Length", str(len(response_body)))
            self.end_headers()
            self.wfile.write(response_body)

        def do_GET(self):
            webhook_hits.append(self.path)
            response_body = b'{"status":"success","exit_code":0,"output":"[]"}'
            self.send_response(200)
            self.send_header("Content-Length", str(len(response_body)))
            self.end_headers()
            self.wfile.write(response_body)

        def log_message(self, *_args):
            return

    trap, trap_worker = start_server(TrapHandler)
    webhook, webhook_worker = start_server(WebhookHandler)
    proxy_names = ("HTTP_PROXY", "http_proxy", "HTTPS_PROXY", "https_proxy", "ALL_PROXY", "all_proxy", "NO_PROXY", "no_proxy")
    try:
        for name in proxy_names:
            monkeypatch.delenv(name, raising=False)
        proxy_url = "http://127.0.0.1:%d" % trap.server_port
        monkeypatch.setenv("HTTP_PROXY", proxy_url)
        monkeypatch.setenv("http_proxy", proxy_url)
        result = client.lookup("q", base_url="http://127.0.0.1:%d" % webhook.server_port,
                               token_reader=lambda _timeout: "secret-token", sleep=lambda _delay: None)
    finally:
        stop_server(webhook, webhook_worker)
        stop_server(trap, trap_worker)
    assert result == ("ok", []), (result, proxy_hits, webhook_hits)
    assert proxy_hits == []


def test_default_opener_does_not_follow_redirect():
    second_hits = []

    class RedirectTarget(http.server.BaseHTTPRequestHandler):
        def do_POST(self):
            self.rfile.read(int(self.headers.get("Content-Length", "0")))
            second_hits.append(self.path)
            self.send_response(200)
            self.send_header("Content-Length", "0")
            self.end_headers()

        def log_message(self, *_args):
            return

    target, target_worker = start_server(RedirectTarget)

    class RedirectHandler(http.server.BaseHTTPRequestHandler):
        def do_POST(self):
            self.rfile.read(int(self.headers.get("Content-Length", "0")))
            self.send_response(302)
            self.send_header("Location", "http://127.0.0.1:%d/redirected" % target.server_port)
            self.send_header("Content-Length", "0")
            self.end_headers()

        def log_message(self, *_args):
            return

    webhook, webhook_worker = start_server(RedirectHandler)
    try:
        result = client.lookup("q", base_url="http://127.0.0.1:%d" % webhook.server_port,
                               token_reader=lambda _timeout: "secret-token")
    finally:
        stop_server(webhook, webhook_worker)
        stop_server(target, target_worker)
    assert result == ("unavailable", "http_302")
    assert second_hits == []


@pytest.mark.parametrize("url", ["http://example.com:19443", "http://localhost:9", "https://127.0.0.1:9", "http://127.0.0.1/", "http://127.0.0.1:9/path"])
def test_rejects_non_loopback_configuration_before_io(url):
    called = []
    assert client.lookup("q", base_url=url, token_reader=lambda _: called.append(True)) == ("unavailable", "bad_config")
    assert called == []


def test_query_is_normalized_and_bounded():
    opener = Opener([Response(409, {})])
    assert client.lookup("  héllo\n" + "x" * 250, base_url="http://127.0.0.1:1", token_reader=lambda _: "t", opener=opener) == ("unavailable", "busy")
    query = json.loads(opener.requests[0].data)["args"]["Q"]
    assert len(query) <= 200
    assert query.startswith("h llo")
    assert query[0] != " "


def test_normalized_query_matches_webhook_q_contract():
    opener = Opener([Response(409, {})])
    query = " \talpha\nβ " + "z" * 250
    assert client.lookup(query, base_url="http://127.0.0.1:1", token_reader=lambda _: "t", opener=opener) == ("unavailable", "busy")
    sent = json.loads(opener.requests[0].data)["args"]["Q"]
    assert re.fullmatch(r"[!-~][\x20-\x7e]{0,199}", sent)


def test_unexpected_transport_exception_is_redacted_internal():
    opener = Opener([RuntimeError("secret leaked")])
    assert run(opener) == ("unavailable", "internal")


def test_redirect_is_not_followed_and_status_is_named():
    opener = Opener([Response(302, {})])
    assert run(opener) == ("unavailable", "http_302")
    assert len(opener.requests) == 1


def test_token_read_consumes_budget_before_post():
    now = [0.0]

    def reader(timeout):
        now[0] += 2
        return "secret"

    opener = Opener([])
    result = client.lookup("q", budget_seconds=1, base_url="http://127.0.0.1:1", token_reader=reader,
                           opener=opener, clock=lambda: now[0], sleep=lambda _: None)
    assert result == ("unavailable", "timeout")
    assert opener.requests == []


def test_unexpected_clock_error_uses_outer_internal_fallback():
    calls = [0]
    opener = Opener([])

    def clock():
        calls[0] += 1
        if calls[0] == 2:
            raise RuntimeError("clock broke")
        return 0.0

    result = client.lookup("q", base_url="http://127.0.0.1:1", token_reader=lambda _timeout: "token",
                           opener=opener, clock=clock)
    assert result == ("unavailable", "internal")
    assert opener.requests == []


def test_polling_uses_stepped_rate_limited_schedule_within_budget():
    now = [0.0]
    sleeps = []

    def sleep(delay):
        sleeps.append(delay)
        if len(sleeps) > 40:
            raise RuntimeError("sleep safety cap")
        now[0] += delay

    opener = Opener([Response(202, {"job_id": "deadbeef"})] + [Response(200, {"status": "running"})] * 25)
    result = client.lookup("q", budget_seconds=30, base_url="http://127.0.0.1:1", token_reader=lambda _: "t",
                           opener=opener, clock=lambda: now[0], sleep=sleep)
    assert result == ("unavailable", "timeout")
    assert len(opener.requests) <= 20
    assert sleeps[:7] == [0.5, 0.5, 0.5, 1, 1, 2, 2]
    assert now[0] <= 30.5


def test_polling_checks_budget_after_sleep_before_get():
    now = [0.0]
    opener = Opener([Response(202, {"job_id": "deadbeef"})])

    def sleep(delay):
        now[0] += delay

    result = client.lookup("q", budget_seconds=0.5, base_url="http://127.0.0.1:1", token_reader=lambda _: "t",
                           opener=opener, clock=lambda: now[0], sleep=sleep)
    assert result == ("unavailable", "timeout")
    assert len(opener.requests) == 1
    assert opener.requests[0].get_method() == "POST"


@pytest.mark.parametrize("output", ["not json", "{}", "[1]", '[{"path":"", "score":1}]', '[{"path":"x", "score":true}]', '[{"path":"x", "score":NaN}]', '[{"path":"x", "score":1,"title":false}]'])
def test_rejects_malformed_or_invalid_output(output):
    opener = Opener([Response(202, {"job_id": "deadbeef"}), Response(200, {"status": "success", "exit_code": 0, "output": output})])
    assert run(opener) == ("unavailable", "bad_output")


def test_success_without_exit_code_repolls_once():
    payload = {"status": "success", "output": "[]"}
    opener = Opener([Response(202, {"job_id": "deadbeef"}), Response(200, payload), Response(200, payload)])
    assert run(opener) == ("unavailable", "job_failed")
    assert len(opener.requests) == 3


@pytest.mark.parametrize("status,exit_code", [("failed", 0), ("success", False), ("success", 1)])
def test_rejects_failed_terminal_states(status, exit_code):
    opener = Opener([Response(202, {"job_id": "deadbeef"}), Response(200, {"status": status, "exit_code": exit_code, "output": "[]"})])
    assert run(opener) == ("unavailable", "job_failed")


def test_cli_ok_and_unavailable_output(capsys):
    assert client.main(["query"], lookup_fn=lambda *args, **kwargs: ("ok", [])) == 0
    assert json.loads(capsys.readouterr().out) == {"state": "ok", "results": []}
    assert client.main(["query"], lookup_fn=lambda *args, **kwargs: ("unavailable", "forward_down")) == 1
    assert json.loads(capsys.readouterr().out) == {"state": "unavailable", "reason": "forward_down"}


def test_cli_usage_errors_exit_two():
    with pytest.raises(SystemExit) as error:
        client.main([])
    assert error.value.code == 2


def test_token_never_appears_in_logs_or_cli_output(caplog, capsys):
    opener = Opener([RuntimeError("boom secret-token")])

    def lookup_fn(*_args, **_kwargs):
        return client.lookup("q", base_url="http://127.0.0.1:1", token_reader=lambda _: "secret-token\n",
                             opener=opener, sleep=lambda _delay: None)

    caplog.set_level("DEBUG")
    assert client.main(["query"], lookup_fn=lookup_fn) == 1
    captured = capsys.readouterr()
    assert json.loads(captured.out) == {"state": "unavailable", "reason": "internal"}
    assert "secret-token" not in caplog.text
    assert "secret-token" not in captured.out
    assert "secret-token" not in captured.err
