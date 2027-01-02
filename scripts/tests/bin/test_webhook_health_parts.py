import json
import logging
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT / "scripts" / "lib"))
from webhook import smoke


def _prepare_smoke(monkeypatch, times, quick=False):
    monkeypatch.setattr(smoke, "_resolve_provider", lambda provider: provider or "k3d")
    monkeypatch.setattr(smoke, "_provider_context", lambda _provider: "k3d-k3d-cluster")
    monkeypatch.setattr(smoke, "_provider_supports_pushgateway", lambda _provider: False)
    monkeypatch.setattr(smoke, "_eso_health_results", lambda *_args: [("ESO", False, "detail secret")])
    monkeypatch.setattr(smoke, "_smoke_test_logins", lambda *_args: [("Login", False, "token secret")])
    monkeypatch.setattr(smoke, "_monitoring_paused", lambda: False)
    monkeypatch.setattr(smoke, "_posix_spawn_capture", lambda *_args, **_kwargs: ("1", False))
    monkeypatch.setattr(smoke.time, "monotonic", lambda: next(times))
    emitted = []

    class Logger:
        def warning(self, message, total, fields):
            emitted.append(message % (total, fields))

    from webhook import log as webhook_log
    monkeypatch.setattr(webhook_log, "get_logger", lambda _name: Logger())

    def urlopen(request, timeout, context=None):
        class Response:
            status = 200

            def __enter__(self):
                return self

            def __exit__(self, *_args):
                return False

            def read(self):
                return json.dumps([{"imageUrl": "ok"}]).encode()

        if request.full_url.endswith("/api/products"):
            return Response()
        return Response()

    monkeypatch.setattr(smoke.urllib.request, "urlopen", urlopen)
    result = smoke._smoke_test_services(retries=1, provider="k3d", quick=quick)
    return result, emitted


def test_slow_health_logs_total_and_all_part_names_without_result_details(monkeypatch, caplog):
    caplog.set_level(logging.WARNING, logger="webhook.smoke")
    # start, endpoints end, products end, ESO end, hub ESO end, data end, logins end, total
    results, lines = _prepare_smoke(monkeypatch, iter([0, 8, 8, 38, 38, 39, 39, 39, 49, 69, 69, 79, 161]))
    assert results
    assert len(lines) == 1
    assert lines[0].startswith("health report slow total=161")
    assert all(f"{name}=" in lines[0] for name in ("endpoints", "products", "eso", "hub_eso", "data_layer", "logins"))
    assert "detail secret" not in lines[0] and "token secret" not in lines[0]
    assert all("=" in item for item in lines[0].split()[3:])


def test_59_second_and_quick_health_reports_do_not_log(monkeypatch, caplog):
    caplog.set_level(logging.WARNING, logger="webhook.smoke")
    _, lines = _prepare_smoke(monkeypatch, iter([0, 1, 1, 20, 20, 21, 21, 21, 22, 30, 30, 40, 59]))
    assert not lines
    _, lines = _prepare_smoke(monkeypatch, iter([0, 70]), quick=True)
    assert not lines
