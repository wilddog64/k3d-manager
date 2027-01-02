import base64
from io import BytesIO
import importlib.machinery
import importlib.util
import json
import inspect
import re
import sys
import pytest
import time
from urllib.error import HTTPError, URLError
from types import SimpleNamespace
from datetime import datetime, timezone, timedelta
from pathlib import Path
from zoneinfo import ZoneInfo

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "lib"))

from hermes.correlator import Correlator
from hermes import repairs
from hermes.sensors import (argocd, ci, data_layer, eso, github_token_expiry, kine, kine_log_signals,
                            _human_age, _human_bytes, hostnet_drift, vault_seal, node_pressure, reachability,
                            stale_acg_registration,
                            status_checks, token_expiry_advisory, values_branch)
from hermes.slack import post_summary

ROOT = Path(__file__).resolve().parents[3]
loader = importlib.machinery.SourceFileLoader("k3dm_hermes_status", str(ROOT / "bin" / "k3dm-hermes"))
spec = importlib.util.spec_from_loader("k3dm_hermes_status", loader)
k3dm_hermes = importlib.util.module_from_spec(spec)
loader.exec_module(k3dm_hermes)


def status_payload(overall, checks=None):
    checks = checks or []
    return json.dumps({"overall": overall, "checks": checks,
                       "counts": {"services_failed": len([item for item in checks if item.get("status") == "error"]),
                                  "services_warning": len([item for item in checks if item.get("status") == "warning"]),
                                  "services_healthy": 0}})


def test_post_summary_logs_http_failure_without_webhook_url_and_succeeds_cleanly(caplog):
    # Captured read-only probe: M5, 2026-10-31, Slack reply `no_service`, HTTP 404.
    relay_url = "http://127.0.0.1:9/webhook/sensitive-token"
    assert relay_url.startswith("http://127.0.0.1:9/"), "test must target its local stub endpoint"

    def refused_opener(request, timeout):
        assert request.full_url == relay_url
        assert timeout == 10
        raise HTTPError(relay_url, 404, "Not Found", {}, BytesIO(b"no_service"))

    def accepted_opener(request, timeout):
        assert request.full_url == relay_url
        assert timeout == 10
        return type("Response", (), {"__enter__": lambda self: self,
                                     "__exit__": lambda self, *_args: False})()

    caplog.set_level("WARNING", logger="k3dm-hermes")
    assert not post_summary(relay_url, "summary", refused_opener)
    failure_logs = [record.getMessage() for record in caplog.records]
    assert any("HTTP 404" in line and "no_service" in line for line in failure_logs)
    assert all(relay_url not in line for line in failure_logs)

    caplog.clear()
    assert post_summary(relay_url, "summary", accepted_opener)
    assert not caplog.records


def _post_refused_reply(relay_url, reply, caplog):
    assert relay_url.startswith("http://127.0.0.1:9"), "test must target its local stub endpoint"

    def refused_opener(request, timeout):
        assert request.full_url == relay_url
        assert timeout == 10
        raise HTTPError(relay_url, 404, "Not Found", {}, BytesIO(reply.encode()))

    caplog.set_level("WARNING", logger="k3dm-hermes")
    assert not post_summary(relay_url, "summary", refused_opener)
    return "\n".join(record.getMessage() for record in caplog.records)


def test_post_summary_redacts_path_echo_in_reply(caplog):
    path = "/services/T000/B000/SECRETQZ7K"
    log = _post_refused_reply("http://127.0.0.1:9" + path, "no_service " + path, caplog)
    assert "HTTP 404" in log
    assert path not in log
    assert "[redacted]" in log


def test_post_summary_redacts_path_before_truncating_long_reply(caplog):
    path = "/services/T000/B000/SECRETQZ7K"
    log = _post_refused_reply("http://127.0.0.1:9" + path, "x" * 185 + path, caplog)
    assert "HTTP 404" in log
    assert "/services/T000" not in log
    assert "[redacted]" in log


def test_post_summary_redacts_full_url_before_path(caplog):
    relay_url = "http://127.0.0.1:9/services/T000/B000/SECRETQZ7K"
    log = _post_refused_reply(relay_url, "no_service " + relay_url, caplog)
    assert "HTTP 404 no_service [redacted]" in log
    assert relay_url not in log


def test_post_summary_keeps_slashes_in_reply_for_root_or_empty_path(caplog):
    for relay_url in ("http://127.0.0.1:9/", "http://127.0.0.1:9"):
        caplog.clear()
        log = _post_refused_reply(relay_url, "no_service retry/after", caplog)
        assert "HTTP 404" in log
        assert "no_service retry/after" in log


def test_status_checks_debounce_warn_and_unknown_contracts():
    failed = [{"id": "frontend_sso_login", "status": "error", "message": "HTTP 400"},
              {"id": "argocd_sso_login", "status": "error", "message": "HTTP 400"}]
    state = {}
    records = [status_checks(lambda *_: (1, status_payload("fail", failed)), state) for _ in range(2)]
    assert [item["status"] for item in records] == ["healthy", "degraded"]
    assert records[-1]["data"]["failed_ids"] == ["frontend_sso_login", "argocd_sso_login"]
    warning = status_checks(lambda *_: (0, status_payload("warn", [{"id": "grafana", "status": "warning"}])), {})
    assert warning["status"] == "healthy"
    assert warning["data"]["warned_ids"] == ["grafana"]
    assert status_checks(lambda *_: (2, status_payload("unknown")), {})["status"] == "unknown"


def test_status_checks_handles_invalid_empty_and_timeout_output_as_unknown():
    assert status_checks(lambda *_: (0, "not-json"), {})["status"] == "unknown"
    assert status_checks(lambda *_: (0, ""), {})["status"] == "unknown"
    assert status_checks(lambda *_: (_ for _ in ()).throw(TimeoutError()), {})["status"] == "unknown"


def _values_apps(revision="deploy/hub", stale=0):
    apps = []
    for number in range(45):
        source = {"repoURL": "https://github.com/wilddog64/k3d-manager",
                  "targetRevision": "k3d-manager-v1.43.15" if number < stale else revision}
        if number in (2, 4):
            source["targetRevision"] = "HEAD"
        if number == 2:
            spec = {"sources": [source, {"repoURL": "https://charts.example.invalid/helm", "targetRevision": "HEAD"}]}
        elif number == 3:
            spec = {"source": {"repoURL": "https://charts.example.invalid/helm", "targetRevision": "1.2.3"}}
        else:
            spec = {"source": source} if number % 2 else {"sources": [source]}
        apps.append({"metadata": {"name": f"app-{number}"}, "spec": spec,
                     "status": {"health": {"status": "Healthy"}, "sync": {"status": "Synced"},
                                "operationState": {"phase": "Succeeded"}, "padding": "x" * 6000}})
    return apps


def test_values_branch_realistic_fixture_ignores_head_and_other_repos():
    apps = _values_apps()
    output = json.dumps(apps)
    assert len(output) > 200_000
    calls = []
    result = values_branch(lambda *_: (0, "k3d-manager-v1.43.15"),
                           lambda argv, _env: calls.append(argv) or (0, output), {}, token="x")
    assert result["status"] == "healthy"
    assert result["data"]["checked"] == 42
    assert result["data"]["tracking_head"] == 2
    assert calls == [["argocd", "app", "list", "-o", "json", "--grpc-web"]]


def test_values_branch_defaults_to_deploy_hub_and_ignores_checkout_branch():
    git_calls = []
    checkout = lambda *args: git_calls.append(args) or (0, "k3d-manager-v1.43.15")
    healthy = values_branch(checkout, lambda *_: (0, json.dumps(_values_apps())), {}, token="x")
    assert healthy["status"] == "healthy"
    assert healthy["data"]["expected"] == "deploy/hub"
    assert repairs.propose([healthy], state={}) == []

    stale_state = {}
    stale_run = lambda *_: (0, json.dumps(_values_apps(stale=1)))
    values_branch(checkout, stale_run, stale_state, token="x")
    values_branch(checkout, stale_run, stale_state, token="x")
    stale = values_branch(checkout, stale_run, stale_state, token="x")
    assert stale["status"] == "degraded"
    assert "app-0@k3d-manager-v1.43.15" in stale["evidence"]
    assert git_calls == []
    proposals = repairs.propose([stale], state={})
    assert len(proposals) == 1 and proposals[0]["key"] == "r9"
    assert proposals[0]["name"] == "Reapply ApplicationSets pinned to deploy/hub"
    assert repairs.REPAIRS["r9"]["build_command"]([stale])[1] == {"K3D_MANAGER_BRANCH": "deploy/hub"}


def test_values_branch_debounces_lag_then_stale_and_clears():
    output = json.dumps(_values_apps(stale=2))
    current = {}
    run = lambda *_: (0, output)
    assert [values_branch(lambda *_: (0, "k3d-manager-v1.43.15"), run, current, token="x")["status"]
            for _ in range(2)] == ["healthy", "healthy"]
    third = values_branch(lambda *_: (0, "k3d-manager-v1.43.15"), run, current, token="x")
    assert third["status"] == "degraded" and "app-0@k3d-manager-v1.43.15" in third["evidence"]  # agent-audit: allow assert-removed spec fix step 4 retargets values_branch fixtures to deploy/hub and deletes the skip tests
    clean = values_branch(lambda *_: (0, "k3d-manager-v1.43.15"),
                          lambda *_: (0, json.dumps(_values_apps())), current, token="x")
    assert clean["status"] == "healthy"


def test_values_branch_counts_two_stale_sources_as_one_app():
    apps = [{"metadata": {"name": "one-app"}, "spec": {"sources": [
        {"repoURL": "https://github.com/wilddog64/k3d-manager", "targetRevision": "k3d-manager-v1.43.15"},
        {"repoURL": "https://github.com/wilddog64/k3d-manager", "targetRevision": "k3d-manager-v1.43.15"},
    ]}}]
    result = values_branch(lambda *_: (0, "k3d-manager-v1.43.15"),
                           lambda *_: (0, json.dumps(apps)), {}, token="x")

    assert result["evidence"].startswith("1 apps (2 source refs) not on")
    assert result["evidence"].count("one-app@k3d-manager-v1.43.15") == 1
    assert len(result["data"]["stale"]) == 2


def test_values_branch_counts_multiple_apps_and_mixed_sources():
    apps = [
        {"metadata": {"name": "one-app"}, "spec": {"sources": [
            {"repoURL": "https://github.com/wilddog64/k3d-manager", "targetRevision": "k3d-manager-v1.43.15"},
            {"repoURL": "https://github.com/wilddog64/k3d-manager", "targetRevision": "deploy/hub"},
        ]}},
        {"metadata": {"name": "two-app"}, "spec": {"source":
            {"repoURL": "https://github.com/wilddog64/k3d-manager", "targetRevision": "k3d-manager-v1.43.15"}}},
    ]
    result = values_branch(lambda *_: (0, "k3d-manager-v1.43.15"),
                           lambda *_: (0, json.dumps(apps)), {}, token="x")

    assert result["evidence"].startswith("2 apps (2 source refs) not on")


def test_values_branch_excludes_head_from_stale_counts():
    apps = [{"metadata": {"name": "one-app"}, "spec": {"sources": [
        {"repoURL": "https://github.com/wilddog64/k3d-manager", "targetRevision": "HEAD"},
        {"repoURL": "https://github.com/wilddog64/k3d-manager", "targetRevision": "k3d-manager-v1.43.15"},
    ]}}]
    result = values_branch(lambda *_: (0, "k3d-manager-v1.43.15"),
                           lambda *_: (0, json.dumps(apps)), {}, token="x")

    assert result["evidence"].startswith("1 apps (1 source refs) not on")
    assert result["data"]["tracking_head"] == 1


def test_values_branch_nonrelease_checkout_is_still_checked_against_deploy_hub():
    for branch in ("main", "claude/foo"):
        argo_calls, current = [], {}
        checkout = lambda *_: (0, branch)
        argo = lambda argv, _env: argo_calls.append(argv) or (0, json.dumps(_values_apps(stale=1)))
        for _ in range(2):
            values_branch(checkout, argo, current, token="x")
        item = values_branch(checkout, argo, current, token="x")
        assert len(argo_calls) == 3
        assert "skipped" not in item["data"]
        assert item["data"]["expected"] == "deploy/hub"
        assert item["status"] == "degraded"


def test_values_branch_zero_refs_and_real_failures_are_unknown():
    no_refs = json.dumps([{"metadata": {"name": "head"}, "spec": {"source": {
        "repoURL": "https://github.com/wilddog64/k3d-manager", "targetRevision": "HEAD"}}}])
    item = values_branch(lambda *_: (0, "k3d-manager-v1.43.15"),
                         lambda *_: (0, no_refs), {}, token="x")
    assert item["status"] == "unknown" and "no k3d-manager" in item["evidence"]
    failed = values_branch(lambda *_: (1, "git failure"), lambda *_: (0, "[]"), {}, token="x")
    assert failed["status"] == "unknown"


def test_values_branch_fixed_expected_ref_and_argocd_failures(monkeypatch):
    monkeypatch.setenv("K3DM_RELEASE_BRANCH", "k3d-manager-v1.39.0")
    assert k3dm_hermes is not None
    from hermes.sensors import _values_branch_expected
    git_calls = []
    run = lambda *args: git_calls.append(args) or (0, "k3d-manager-v1.43.15")
    assert _values_branch_expected(run, "deploy/hub")[0] == "deploy/hub"
    assert _values_branch_expected(run)[0] == "deploy/hub"
    assert git_calls == []
    bad_json = values_branch(run,
                             lambda *_: (0, "not json"), {}, token="x")
    assert bad_json["status"] == "unknown"
    rejected = values_branch(run,
                             lambda *_: (1, "Unauthenticated"), {}, token="x")
    assert "re-mint" in rejected["evidence"]
    from hermes import sensors as sensor_module
    monkeypatch.setattr(sensor_module, "_keychain_secret", lambda *_: "")
    missing = values_branch(run, lambda *_: (0, "[]"), {})
    assert missing["status"] == "unknown" and "credential unavailable" in missing["evidence"]


def test_status_interval_gate_wires_sensor_and_can_be_disabled(monkeypatch):
    monkeypatch.setenv("K3DM_HERMES_STATUS_ENABLED", "1")
    monkeypatch.setattr(k3dm_hermes, "_keychain_secret", lambda *_: "")
    monkeypatch.setenv("K3DM_HERMES_STATUS_INTERVAL_MIN", "39")
    calls = []
    runner = lambda *_: calls.append(True) or (0, status_payload("healthy"))
    for name in ("eso", "argocd", "reachability", "node_pressure", "data_layer", "hostnet_drift", "vault_seal", "kine", "ci",
                 "alert_delivery", "vectordb", "superseded_jobs"):
        monkeypatch.setattr(k3dm_hermes, name,
                            lambda *_args, sensor_name=name, **_kwargs: sensor(sensor_name, "healthy"))
    monkeypatch.setattr(k3dm_hermes, "values_branch", lambda *_args, **_kwargs: sensor("values_branch", "healthy"))
    monkeypatch.setattr(k3dm_hermes, "slack_app_config", lambda *_args, **_kwargs: sensor("slack_app_config", "healthy"))
    monkeypatch.setattr(k3dm_hermes, "slack_relay_reachable", lambda *_args, **_kwargs: sensor("slack_relay_reachable", "healthy"))
    state = {}
    assert k3dm_hermes._status_due(state, 1_000)
    records, _event = k3dm_hermes._run_cycle(state, runner)
    state["status_last_run"] = 1_000
    assert not k3dm_hermes._status_due(state, 1_000 + 38 * 60)
    assert k3dm_hermes._status_due(state, 1_000 + 39 * 60)
    assert calls == [True]
    assert next(item for item in records if item["sensor"] == "status_checks")["status"] == "healthy"
    monkeypatch.setenv("K3DM_HERMES_STATUS_ENABLED", "0")
    assert not k3dm_hermes._status_due({}, 1_000)


def test_c13_poll_time_and_permissions_are_forwarded_to_slack_sensor(monkeypatch, tmp_path):
    from hermes.records import record
    seen = []
    monkeypatch.setattr(k3dm_hermes, "_keychain_secret", lambda _service: "")
    for name in ("eso", "argocd", "values_branch", "reachability", "node_pressure", "data_layer",
                 "hostnet_drift", "vault_seal", "superseded_jobs", "kine", "vectordb", "alert_delivery", "ci", "app_health"):
        monkeypatch.setattr(k3dm_hermes, name,
                            lambda *_args, sensor_name=name, **_kwargs: record(sensor_name, "healthy", "fixture"))
    monkeypatch.setattr(k3dm_hermes, "slack_app_config",
                        lambda _api, _state, **kwargs: seen.append(kwargs) or
                        record("slack_app_config", "healthy", "fixture"))
    monkeypatch.setattr(k3dm_hermes, "slack_relay_reachable",
                        lambda *_args, **_kwargs: record("slack_relay_reachable", "healthy", "fixture"))
    path = tmp_path / "state.json"
    k3dm_hermes._run_cycle({}, may_rotate=True, now=1234.5, state_path=path)
    assert len(seen) == 1 and seen[0]["now"] == 1234.5
    assert seen[0]["may_rotate"] is True and seen[0]["state_path"] == path
    assert seen[0]["store"].__class__.__name__ == "_SlackKeychainStore"


def test_c6_rotation_metadata_is_saved_before_later_cycle_failure(monkeypatch, tmp_path):
    import json
    import pytest
    from hermes.records import record
    path = tmp_path / "state.json"
    monkeypatch.setattr(k3dm_hermes, "_keychain_secret", lambda _service: "")
    for name in ("eso", "argocd", "values_branch", "reachability", "node_pressure", "data_layer",
                 "hostnet_drift", "vault_seal", "superseded_jobs", "kine", "vectordb", "alert_delivery", "ci", "app_health"):
        monkeypatch.setattr(k3dm_hermes, name,
                            lambda *_args, sensor_name=name, **_kwargs: record(sensor_name, "healthy", "fixture"))
    def rotated(_api, state, **_kwargs):
        state["slack_config"] = {"rotated_at": 1000, "expires_at": 44200}
        return record("slack_app_config", "healthy", "fixture")
    monkeypatch.setattr(k3dm_hermes, "slack_app_config", rotated)
    def failed_probe(*_args, **_kwargs):
        raise RuntimeError("later sensor failed")
    monkeypatch.setattr(k3dm_hermes, "slack_relay_reachable", failed_probe)
    with pytest.raises(RuntimeError, match="later sensor failed"):
        k3dm_hermes._run_cycle({}, may_rotate=True, now=1000, state_path=path)
    assert json.loads(path.read_text())["slack_config"]["expires_at"] == 44200


def test_status_notifications_are_state_change_only(monkeypatch):
    posted = []
    monkeypatch.setattr(k3dm_hermes, "post_summary", lambda _relay, text: posted.append(text))
    monkeypatch.setattr(k3dm_hermes.e2e_bugs, "file_bugs", lambda *_args, **_kwargs: {"push": "stubbed"})
    monkeypatch.setattr(k3dm_hermes, "_status_local_date", lambda: "2026-09-16")
    record = {"data": {"checks": [{"id": "frontend_sso_login", "message": "HTTP 400", "status": "error"}], "counts": {"services_failed": 1}}}
    state = {}
    k3dm_hermes._status_notification(state, record, "relay")
    assert len(posted) == 1 and "frontend_sso_login" in posted[0]
    k3dm_hermes._status_notification(state, record, "relay")
    assert len(posted) == 1
    k3dm_hermes._status_notification(state, {"data": {"checks": [], "counts": {}}}, "relay")
    assert len(posted) == 2 and "recovered" in posted[-1]


def _stub_status_poll(monkeypatch, payload):
    from hermes import audit
    monkeypatch.setenv("K3DM_HERMES_STATUS_ENABLED", "1")
    monkeypatch.setenv("K3DM_HERMES_STATUS_INTERVAL_MIN", "39")
    monkeypatch.setattr(k3dm_hermes, "_keychain_secret", lambda *_: "")
    monkeypatch.setattr(k3dm_hermes, "_drain_approvals", lambda *_: [])
    monkeypatch.setattr(k3dm_hermes, "token_expiry_advisory", lambda *_args, **_kw: None)
    monkeypatch.setattr(audit, "monthly_audit_advisory", lambda *_args, **_kw: None)
    monkeypatch.setattr(k3dm_hermes.pager, "security_events", lambda *_: [])
    monkeypatch.setattr(k3dm_hermes, "_schedule_e2e", lambda *_: None)
    monkeypatch.setattr(k3dm_hermes, "_publish_status", lambda *_: True)
    monkeypatch.setattr(k3dm_hermes, "_refresh_index", lambda *_: None)
    monkeypatch.setattr(k3dm_hermes, "_publish_health_metrics", lambda *_: None)
    monkeypatch.setattr(k3dm_hermes, "_publish_disk_metrics", lambda: None, raising=False)
    monkeypatch.setattr(k3dm_hermes, "_publish_cni_ipam_metrics", lambda: None, raising=False)
    monkeypatch.setattr(k3dm_hermes, "_publish_pr_checks", lambda: None, raising=False)
    monkeypatch.setattr(k3dm_hermes, "_publish_orbstack_metrics", lambda *_: None)
    monkeypatch.setattr(k3dm_hermes, "_orbstack_notice", lambda *_: None)
    monkeypatch.setattr(k3dm_hermes, "_page", lambda _state, texts, _relay: texts)
    monkeypatch.setattr(k3dm_hermes, "values_branch", lambda *_args, **_kwargs: sensor("values_branch", "healthy"))
    monkeypatch.setattr(k3dm_hermes, "slack_app_config", lambda *_args, **_kwargs: sensor("slack_app_config", "healthy"))
    monkeypatch.setattr(k3dm_hermes, "slack_relay_reachable", lambda *_args, **_kwargs: sensor("slack_relay_reachable", "healthy"))
    for name in ("eso", "argocd", "reachability", "node_pressure", "data_layer", "hostnet_drift", "vault_seal", "kine", "ci",
                 "alert_delivery", "vectordb", "superseded_jobs"):
        monkeypatch.setattr(k3dm_hermes, name,
                            lambda *_args, sensor_name=name, **_kwargs: sensor(sensor_name, "healthy"))
    calls = []
    return calls, lambda *_: calls.append(True) or (0, payload)


def test_poll_invokes_disk_publisher_and_publisher_failure_is_nonfatal(monkeypatch, tmp_path):
    publisher = getattr(k3dm_hermes, "_publish_disk_metrics", None)
    assert publisher is not None
    calls, runner = _stub_status_poll(monkeypatch, status_payload("healthy"))
    published = []
    monkeypatch.setattr(k3dm_hermes, "_publish_disk_metrics", lambda: published.append("disk"))
    monkeypatch.setattr(k3dm_hermes, "_publish_pr_checks", lambda: published.append("pr"))
    k3dm_hermes._poll({}, tmp_path / "state.json", now=1000, status_runner=runner)
    # agent-audit: allow assert-removed [True] replaced by the stricter disk-then-pr call order
    assert published == ["disk", "pr"]

    def failed_run(*_args, **_kwargs):
        raise OSError("collector unavailable")

    monkeypatch.setattr(k3dm_hermes.subprocess, "run", failed_run)
    publisher()


def test_publish_pr_checks_isolated_by_repo_and_preserves_token(monkeypatch, capsys):
    from hermes import pr_checks
    monkeypatch.setenv("K3DM_PR_CHECKS_PUSHGATEWAY_URL", "http://pushgateway.test")
    monkeypatch.setattr(k3dm_hermes, "_keychain_secret", lambda _service: "TOKEN_SENTINEL")
    monkeypatch.setattr(pr_checks, "collect", lambda _fetch, repo: [{
        "number": 66, "title": repo, "head": "12345678", "draft": False, "checks": []}])
    requests = []

    class Response:
        def close(self):
            pass

    def urlopen(request, timeout):
        requests.append((request, timeout))
        return Response()

    monkeypatch.setattr(k3dm_hermes.urllib.request, "urlopen", urlopen)
    assert k3dm_hermes._publish_pr_checks(now=100) is True
    assert [request.full_url for request, _ in requests] == [
        "http://pushgateway.test/metrics/job/k3dm-pr-checks/instance/k3d-manager",
        "http://pushgateway.test/metrics/job/k3dm-pr-checks/instance/lib-foundation",
        "http://pushgateway.test/metrics/job/k3dm-pr-checks/instance/shopping-cart-basket",
        "http://pushgateway.test/metrics/job/k3dm-pr-checks/instance/shopping-cart-e2e-tests",
        "http://pushgateway.test/metrics/job/k3dm-pr-checks/instance/shopping-cart-frontend",
        "http://pushgateway.test/metrics/job/k3dm-pr-checks/instance/shopping-cart-infra",
        "http://pushgateway.test/metrics/job/k3dm-pr-checks/instance/shopping-cart-order",
        "http://pushgateway.test/metrics/job/k3dm-pr-checks/instance/shopping-cart-payment",
        "http://pushgateway.test/metrics/job/k3dm-pr-checks/instance/shopping-cart-product-catalog",
    ]
    assert all(request.method == "PUT" for request, _ in requests)
    assert b'wilddog64/k3d-manager' in requests[0][0].data
    assert b'wilddog64/lib-foundation' not in requests[0][0].data
    captured = capsys.readouterr()
    assert "TOKEN_SENTINEL" not in captured.out + captured.err


def test_publish_pr_checks_posts_failure_and_continues(monkeypatch):
    from hermes import pr_checks
    monkeypatch.setenv("K3DM_PR_CHECKS_PUSHGATEWAY_URL", "http://pushgateway.test")
    monkeypatch.setattr(k3dm_hermes, "_keychain_secret", lambda _service: "secret")
    calls = []

    def collect(_fetch, repo):
        if repo.endswith("lib-foundation"):
            raise ValueError("lib read failed")
        return []

    monkeypatch.setattr(pr_checks, "collect", collect)

    class Response:
        def close(self):
            pass

    def urlopen(request, timeout):
        calls.append(request)
        return Response()

    monkeypatch.setattr(k3dm_hermes.urllib.request, "urlopen", urlopen)
    assert k3dm_hermes._publish_pr_checks(now=100) is False
    # agent-audit: allow assert-removed widened from two repos to the nine PR Checks repos
    assert [request.method for request in calls] == [
        "PUT", "POST", "PUT", "PUT", "PUT", "PUT", "PUT", "PUT", "PUT"
    ]
    assert b"k3dm_pr_info" not in calls[1].data
    assert b"scrape_success" in calls[1].data and b" 0" in calls[1].data


def test_publish_pr_checks_without_token_sends_nothing(monkeypatch):
    monkeypatch.setattr(k3dm_hermes, "_keychain_secret", lambda _service: "")
    monkeypatch.setattr(k3dm_hermes, "_http_json",
                        lambda *_a, **_k: (_ for _ in ()).throw(AssertionError("fetched")))
    monkeypatch.setattr(k3dm_hermes.urllib.request, "urlopen",
                        lambda *_a, **_k: (_ for _ in ()).throw(AssertionError("pushed")))
    assert k3dm_hermes._publish_pr_checks(now=100) is False


def test_publish_pr_checks_fetches_github_and_survives_push_failure(monkeypatch, capsys):
    monkeypatch.setenv("K3DM_PR_CHECKS_PUSHGATEWAY_URL", "http://pushgateway.test")
    monkeypatch.setattr(k3dm_hermes, "_keychain_secret", lambda _service: "github_pat_TESTSENTINEL0123")
    fetched = []

    def http_json(url, headers, timeout=None):
        fetched.append(url)
        assert headers["Authorization"] == "token github_pat_TESTSENTINEL0123"
        if "/lib-foundation/" in url:
            raise OSError("HTTP 401 for github_pat_TESTSENTINEL0123")
        if url.endswith("/pulls?state=open&per_page=20"):
            return [{"number": 7, "title": "t", "head": {"sha": "a" * 40}, "draft": False}]
        return {"check_runs": []}

    pushed = []

    def urlopen(request, timeout):
        pushed.append(request)
        if len(pushed) == 1:
            raise OSError("pushgateway down")

        class Response:
            def close(self):
                pass
        return Response()

    monkeypatch.setattr(k3dm_hermes, "_http_json", http_json)
    monkeypatch.setattr(k3dm_hermes.urllib.request, "urlopen", urlopen)
    assert k3dm_hermes._publish_pr_checks(now=100) is False
    assert fetched[0] == "https://api.github.com/repos/wilddog64/k3d-manager/pulls?state=open&per_page=20"
    assert any(url.startswith("https://api.github.com/repos/wilddog64/lib-foundation/") for url in fetched)
    assert [request.full_url.rsplit("/", 1)[1] for request in pushed] == [
        "k3d-manager",
        "lib-foundation",
        "shopping-cart-basket",
        "shopping-cart-e2e-tests",
        "shopping-cart-frontend",
        "shopping-cart-infra",
        "shopping-cart-order",
        "shopping-cart-payment",
        "shopping-cart-product-catalog",
    ]
    assert b'pr="7"' in pushed[0].data and pushed[1].method == "POST"
    captured = capsys.readouterr()
    assert "github_pat_TESTSENTINEL0123" not in captured.out + captured.err


def test_status_poll_advances_gate_only_when_sampled_and_defaults_off(monkeypatch, tmp_path, capsys):
    calls, runner = _stub_status_poll(monkeypatch, status_payload("healthy"))
    state, path = {}, tmp_path / "state.json"
    monkeypatch.delenv("K3DM_HERMES_STATUS_ENABLED")
    k3dm_hermes._poll(state, path, now=1000, status_runner=runner)
    assert calls == [] and "status_last_run" not in state
    monkeypatch.setenv("K3DM_HERMES_STATUS_ENABLED", "1")
    for now in (1000, 1300, 3340):
        k3dm_hermes._poll(state, path, now=now, status_runner=runner)
    assert len(calls) == 2 and state["status_last_run"] == 3340
    assert json.loads(path.read_text())["status_last_run"] == 3340
    monkeypatch.setenv("K3DM_HERMES_STATUS_ENABLED", "0")
    k3dm_hermes._poll(state, path, now=6000, status_runner=runner)
    assert len(calls) == 2


def test_status_poll_fixture_blocks_optional_orbstack_side_effects(monkeypatch, tmp_path):
    def unexpected(*_args, **_kwargs):
        raise AssertionError("poll fixture reached a real OrbStack integration hook")

    monkeypatch.setattr(k3dm_hermes, "_publish_orbstack_metrics", unexpected)
    monkeypatch.setattr(k3dm_hermes, "_orbstack_notice", unexpected)
    calls, runner = _stub_status_poll(monkeypatch, status_payload("healthy"))
    k3dm_hermes._poll({}, tmp_path / "state.json", now=10000, status_runner=runner)
    assert calls == [True]


def test_unknown_status_poll_never_pages_or_files_and_preserves_open_groups(monkeypatch, tmp_path, capsys):
    calls, runner = _stub_status_poll(monkeypatch, status_payload("unknown"))
    def unexpected(*_args, **_kw):
        raise AssertionError("unknown status must not notify or file")
    monkeypatch.setattr(k3dm_hermes, "post_summary", unexpected)
    monkeypatch.setattr(k3dm_hermes.e2e_bugs, "file_bugs", unexpected)
    groups = [{"slug": "e2e-sso-auth-frontend-sso-login"}]
    state = {"status_groups": groups}
    for n in range(7):
        k3dm_hermes._poll(state, tmp_path / "state.json", now=1000 + n * 2400, status_runner=runner)
        output = json.loads(capsys.readouterr().out)
        assert output["pages"] == []
        assert output["records"][-1]["status"] == "unknown"
    assert len(calls) == 7 and state["status_groups"] == groups


def test_status_poll_redacts_nested_payload_before_stdout(monkeypatch, tmp_path, capsys):
    payload = status_payload("fail", [{"id": "frontend_sso_login", "status": "error",
                                      "message": "password=TEST_SENTINEL",
                                      "extra": {"detail": ["Bearer NESTED_SENTINEL"]}}])
    _calls, runner = _stub_status_poll(monkeypatch, payload)
    k3dm_hermes._poll({}, tmp_path / "state.json", now=1000, status_runner=runner)
    output = capsys.readouterr().out
    assert "TEST_SENTINEL" not in output and "NESTED_SENTINEL" not in output
    assert "<redacted>" in output


def test_refresh_index_unchanged_does_not_start_indexer(monkeypatch):
    commands = []
    monkeypatch.setattr(k3dm_hermes, "_index_ref", lambda: ("origin/main", "main"))
    monkeypatch.setattr(k3dm_hermes, "corpus_fingerprint", lambda *_: "same")
    monkeypatch.setattr(k3dm_hermes, "_push_index_metrics", lambda metrics: commands.append(metrics))
    monkeypatch.setattr(k3dm_hermes.subprocess, "run",
                        lambda command, **_kw: commands.append(command) or
                        SimpleNamespace(returncode=0, stdout="", stderr=""))
    state = {"index_fingerprint": "same"}
    k3dm_hermes._refresh_index(state, now=1000)
    assert all(not (isinstance(item, list) and "index-docs.py" in item[0]) for item in commands)
    assert commands[-1]["result"] == "noop"


def test_refresh_index_rebuilds_empty_store_with_unchanged_fingerprint(monkeypatch, capsys):
    commands = []
    cleared_before_index = []
    monkeypatch.setattr(k3dm_hermes, "_index_ref", lambda: ("origin/main", "main"))
    monkeypatch.setattr(k3dm_hermes, "corpus_fingerprint", lambda *_: "same")
    monkeypatch.setattr(k3dm_hermes, "_push_index_metrics", lambda metrics: commands.append(metrics))

    status_refs = []

    def run(command, **kw):
        commands.append(command)
        if command[0].endswith("k3dm-vectordb-status"):
            status_refs.append((kw.get("env") or {}).get("K3DM_INDEX_REF"))
            return SimpleNamespace(returncode=0, stdout=json.dumps(
                {"available": True, "rows": 0, "corpus_docs": 5}), stderr="")
        if "index-docs.py" in command[0]:
            cleared_before_index.append("index_fingerprint" not in state)
            return SimpleNamespace(returncode=0, stdout="index-docs: 5 docs, 0 from cache, 0 embedded, 0 pruned, 5 in store, 0 remaining\n",
                                   stderr="")
        return SimpleNamespace(returncode=0, stdout="", stderr="")

    monkeypatch.setattr(k3dm_hermes.subprocess, "run", run)
    state = {"index_fingerprint": "same"}
    k3dm_hermes._refresh_index(state, now=1000)
    assert cleared_before_index == [True]
    assert status_refs == ["origin/main"]
    assert state["index_fingerprint"] == "same"
    assert any("index-docs.py" in item[0] for item in commands if isinstance(item, list))
    assert commands[-1]["result"] == "success"
    assert "re-indexing despite unchanged corpus" in capsys.readouterr().err


def test_refresh_index_unchanged_full_store_stays_noop(monkeypatch):
    commands = []
    monkeypatch.setattr(k3dm_hermes, "_index_ref", lambda: ("origin/main", "main"))
    monkeypatch.setattr(k3dm_hermes, "corpus_fingerprint", lambda *_: "same")
    monkeypatch.setattr(k3dm_hermes, "_push_index_metrics", lambda metrics: commands.append(metrics))

    def run(command, **_kw):
        commands.append(command)
        if command[0].endswith("k3dm-vectordb-status"):
            return SimpleNamespace(returncode=0, stdout=json.dumps(
                {"available": True, "rows": 5, "corpus_docs": 5}), stderr="")
        return SimpleNamespace(returncode=0, stdout="", stderr="")

    monkeypatch.setattr(k3dm_hermes.subprocess, "run", run)
    k3dm_hermes._refresh_index({"index_fingerprint": "same"}, now=1000)
    assert all(not (isinstance(item, list) and "index-docs.py" in item[0]) for item in commands)
    assert commands[-1]["result"] == "noop"


def test_refresh_index_unchanged_store_with_extra_rows_reindexes(monkeypatch, capsys):
    commands = []
    monkeypatch.setattr(k3dm_hermes, "_index_ref", lambda: ("origin/main", "main"))
    monkeypatch.setattr(k3dm_hermes, "corpus_fingerprint", lambda *_: "same")
    monkeypatch.setattr(k3dm_hermes, "_push_index_metrics", lambda metrics: commands.append(metrics))

    def run(command, **_kw):
        commands.append(command)
        if command[0].endswith("k3dm-vectordb-status"):
            return SimpleNamespace(returncode=0, stdout=json.dumps(
                {"available": True, "rows": 1948, "corpus_docs": 1947}), stderr="")
        if "index-docs.py" in command[0]:
            return SimpleNamespace(returncode=0, stdout=(
                "index-docs: 1947 docs, 0 written (0 from cache, 0 embedded), "
                "1 pruned, 1947 in store, 0 remaining\n"), stderr="")
        return SimpleNamespace(returncode=0, stdout="", stderr="")

    monkeypatch.setattr(k3dm_hermes.subprocess, "run", run)
    k3dm_hermes._refresh_index({"index_fingerprint": "same"}, now=1000)
    assert any("index-docs.py" in item[0] for item in commands if isinstance(item, list))
    assert commands[-1]["result"] == "success"
    assert "store has 1948 rows for 1947 corpus docs" in capsys.readouterr().err


def test_refresh_index_unchanged_status_failure_stays_noop(monkeypatch):
    commands = []
    monkeypatch.setattr(k3dm_hermes, "_index_ref", lambda: ("origin/main", "main"))
    monkeypatch.setattr(k3dm_hermes, "corpus_fingerprint", lambda *_: "same")
    monkeypatch.setattr(k3dm_hermes, "_push_index_metrics", lambda metrics: commands.append(metrics))

    def run(command, **_kw):
        commands.append(command)
        if command[0].endswith("k3dm-vectordb-status"):
            return SimpleNamespace(returncode=1, stdout="not-json", stderr="unavailable")
        return SimpleNamespace(returncode=0, stdout="", stderr="")

    monkeypatch.setattr(k3dm_hermes.subprocess, "run", run)
    k3dm_hermes._refresh_index({"index_fingerprint": "same"}, now=1000)
    assert all(not (isinstance(item, list) and "index-docs.py" in item[0]) for item in commands)
    assert commands[-1]["result"] == "noop"


def test_refresh_index_success_clears_expired_pause(monkeypatch):
    commands, pushed = [], []
    ok = SimpleNamespace(returncode=0, stderr="",
                         stdout="index-docs: 4 docs, 0 embedded, 0 pruned, 4 in store, 0 remaining\n")
    _stub_refresh(monkeypatch, commands, ok, pushed)
    state = {"index_paused_until": 999}
    k3dm_hermes._refresh_index(state, now=1000)
    assert state["index_paused_until"] == 0
    assert pushed[-1]["paused_until"] == 0 and pushed[-1]["result"] == "success"


def test_refresh_index_noop_clears_expired_pause(monkeypatch):
    commands, pushed = [], []
    monkeypatch.setattr(k3dm_hermes, "_index_ref", lambda: ("origin/main", "main"))
    monkeypatch.setattr(k3dm_hermes, "corpus_fingerprint", lambda *_: "same")
    monkeypatch.setattr(k3dm_hermes, "_push_index_metrics", pushed.append)

    def run(command, **_kw):
        commands.append(command)
        if command[0].endswith("k3dm-vectordb-status"):
            return SimpleNamespace(returncode=0, stdout=json.dumps(
                {"available": True, "rows": 5, "corpus_docs": 5}), stderr="")
        return SimpleNamespace(returncode=0, stdout="", stderr="")

    monkeypatch.setattr(k3dm_hermes.subprocess, "run", run)
    state = {"index_fingerprint": "same", "index_paused_until": 999}
    k3dm_hermes._refresh_index(state, now=1000)
    assert state["index_paused_until"] == 0
    assert pushed[-1]["paused_until"] == 0 and pushed[-1]["result"] == "noop"


def test_refresh_index_future_pause_is_unchanged(monkeypatch):
    commands, pushed = [], []
    _stub_refresh(monkeypatch, commands, SimpleNamespace(returncode=0, stdout="", stderr=""), pushed)
    state = {"index_paused_until": 2000}
    k3dm_hermes._refresh_index(state, now=1000)
    assert state["index_paused_until"] == 2000
    assert pushed[-1]["paused_until"] == 2000 and pushed[-1]["result"] == "paused"


def test_refresh_index_success_uses_ref_and_limit_and_stores_fingerprint(monkeypatch):
    commands = []
    pushed = []
    monkeypatch.setattr(k3dm_hermes, "_index_ref", lambda: ("origin/main", "main"))
    monkeypatch.setattr(k3dm_hermes, "corpus_fingerprint", lambda *_: "new")
    monkeypatch.setattr(k3dm_hermes, "_push_index_metrics", pushed.append)

    def run(command, **_kw):
        commands.append(command)
        if command[1:4] == ["fetch", "--quiet", "origin"]:
            return SimpleNamespace(returncode=0, stdout="", stderr="")
        return SimpleNamespace(returncode=0, stdout="index-docs: 4 docs, 1 written (1 from cache, 2 embedded), 0 pruned, 4 in store, 0 remaining\n",
                                stderr="")

    monkeypatch.setattr(k3dm_hermes.subprocess, "run", run)
    state = {}
    k3dm_hermes._refresh_index(state, now=1000)
    index_command = next(command for command in commands if "index-docs.py" in command[0])
    assert "--ref" in index_command and "origin/main" in index_command
    assert index_command[index_command.index("--limit") + 1] == "100"
    assert state["index_fingerprint"] == "new"
    assert pushed[-1]["result"] == "success"
    assert pushed[-1]["from_cache"] == 1


def test_refresh_index_failure_does_not_store_fingerprint_or_break_poll(monkeypatch):
    pushed = []
    monkeypatch.setattr(k3dm_hermes, "_index_ref", lambda: ("origin/main", "main"))
    monkeypatch.setattr(k3dm_hermes, "corpus_fingerprint", lambda *_: "new")
    monkeypatch.setattr(k3dm_hermes, "_push_index_metrics", pushed.append)

    def run(command, **_kw):
        if command[1:4] == ["fetch", "--quiet", "origin"]:
            return SimpleNamespace(returncode=0, stdout="", stderr="")
        return SimpleNamespace(returncode=1, stdout="", stderr="unavailable")

    monkeypatch.setattr(k3dm_hermes.subprocess, "run", run)
    state = {}
    k3dm_hermes._refresh_index(state, now=1000)
    assert "index_fingerprint" not in state
    assert pushed[-1]["result"] == "failed"


def _index_runner(commands, index_result):
    def run(command, **kwargs):
        commands.append((command, kwargs))
        if command[1:4] == ["fetch", "--quiet", "origin"]:
            return SimpleNamespace(returncode=0, stdout="", stderr="")
        return index_result
    return run


def _stub_refresh(monkeypatch, commands, index_result, pushed):
    monkeypatch.setattr(k3dm_hermes, "_index_ref", lambda: ("origin/main", "main"))
    monkeypatch.setattr(k3dm_hermes, "corpus_fingerprint", lambda *_: "new")
    monkeypatch.setattr(k3dm_hermes, "_push_index_metrics", pushed.append)
    monkeypatch.setattr(k3dm_hermes.subprocess, "run", _index_runner(commands, index_result))


def _index_calls(commands):
    return [command for command, _kw in commands if "index-docs.py" in command[0]]


def test_refresh_index_paused_waits_for_next_pacific_reset(monkeypatch):
    commands, pushed = [], []
    paused = SimpleNamespace(returncode=1, stdout="",
                             stderr="index-docs: paused — daily quota (quota EmbedPerDay)\n")
    _stub_refresh(monkeypatch, commands, paused, pushed)
    state = {}
    now = datetime(2026, 10, 4, 16, 42, tzinfo=ZoneInfo("America/Los_Angeles")).timestamp()
    k3dm_hermes._refresh_index(state, now=now)
    until = state["index_paused_until"]
    expected = datetime(2026, 10, 5, 0, 5, tzinfo=ZoneInfo("America/Los_Angeles")).timestamp()
    assert until == expected
    assert pushed[-1]["result"] == "paused" and "index_fingerprint" not in state
    k3dm_hermes._refresh_index(state, now=until - 60)
    assert len(_index_calls(commands)) == 1
    assert pushed[-1]["result"] == "paused"


def test_next_quota_reset_handles_dst_end():
    pacific = ZoneInfo("America/Los_Angeles")
    now = datetime(2026, 11, 1, 12, 0, tzinfo=pacific).timestamp()
    expected = datetime(2026, 11, 2, 0, 5, tzinfo=pacific).timestamp()
    assert k3dm_hermes._next_quota_reset(now) == expected


def test_embedding_usage_push_body_and_optional_limit(monkeypatch):
    now = datetime(2026, 12, 28, 12, tzinfo=ZoneInfo("America/Los_Angeles")).timestamp()
    values = {kind: index for index, kind in enumerate(k3dm_hermes.embed_usage.KINDS)}
    values["updated"] = 123.5
    monkeypatch.setattr(k3dm_hermes.embed_usage, "today", lambda at: values if at == now else None)
    monkeypatch.setenv("K3DM_VECTORDB_PUSHGATEWAY_URL", "http://127.0.0.1:9")
    monkeypatch.setenv("K3DM_EMBEDDINGS_DAILY_LIMIT", "1000")
    captured = []

    class Response:
        def close(self):
            pass

    def opener(request, timeout):
        assert request.full_url == "http://127.0.0.1:9/metrics/job/k3dm-embedding-usage"
        assert request.method == "PUT" and timeout == 5
        captured.append(request.data.decode())
        return Response()

    monkeypatch.setattr(k3dm_hermes.urllib.request, "urlopen", opener)
    k3dm_hermes._push_embedding_usage(now)
    expected = "\n".join([
        'k3dm_embedding_requests_today{result="sent"} 0',
        'k3dm_embedding_requests_today{result="ok"} 1',
        'k3dm_embedding_requests_today{result="minute_limit"} 2',
        'k3dm_embedding_requests_today{result="day_limit"} 3',
        'k3dm_embedding_requests_today{result="other_limit"} 4',
        'k3dm_embedding_requests_today{result="error"} 5',
        'k3dm_embedding_requests_today{result="no_answer"} 6',
        "k3dm_embedding_cache_hits_today 7",
        "k3dm_embedding_usage_updated_timestamp_seconds 123.5",
        f"k3dm_embedding_usage_read_timestamp_seconds {now}",
        f"k3dm_embedding_day_end_timestamp_seconds {k3dm_hermes._next_embedding_day_end(now)}",
        "k3dm_embedding_daily_limit 1000",
        "",
    ])
    assert captured == [expected]


def test_embedding_usage_none_and_bad_limit_do_not_publish(monkeypatch):
    now = 1_798_480_000
    monkeypatch.setattr(k3dm_hermes.embed_usage, "today", lambda _at: None)
    monkeypatch.setattr(k3dm_hermes.urllib.request, "urlopen", lambda *_a, **_k: pytest.fail("no data must not push"))
    k3dm_hermes._push_embedding_usage(now)
    values = {kind: 0 for kind in k3dm_hermes.embed_usage.KINDS}
    values["updated"] = 0
    monkeypatch.setattr(k3dm_hermes.embed_usage, "today", lambda _at: values)
    monkeypatch.setenv("K3DM_EMBEDDINGS_DAILY_LIMIT", "1e3")
    captured = []

    class Response:
        def close(self):
            pass

    monkeypatch.setattr(k3dm_hermes.urllib.request, "urlopen", lambda request, **_k: captured.append(request.data.decode()) or Response())
    k3dm_hermes._push_embedding_usage(now)
    assert len(captured) == 1
    assert "k3dm_embedding_daily_limit" not in captured[0]


def test_refresh_index_does_not_mind_a_pushgateway_without_the_usage(monkeypatch, capsys):
    commands, pushed, asked = [], [], []
    ok = SimpleNamespace(returncode=0, stderr="",
                         stdout="index-docs: 4 docs, 1 embedded, 0 pruned, 4 in store, 0 remaining\n")
    _stub_refresh(monkeypatch, commands, ok, pushed)
    k3dm_hermes.embed_usage.record("sent", now=1000)

    def refused(request, **_kwargs):
        asked.append(request.full_url)
        raise OSError("marked-reason")

    monkeypatch.setattr(k3dm_hermes.urllib.request, "urlopen", refused)
    k3dm_hermes._refresh_index({}, now=1000)
    assert pushed[-1]["result"] == "success"
    assert sum(url.endswith("/metrics/job/k3dm-embedding-usage") for url in asked) == 1
    assert "marked-reason" not in capsys.readouterr().err


@pytest.mark.parametrize("day, hours", [((2026, 12, 28), 24), ((2026, 3, 8), 23), ((2026, 11, 1), 25)])
def test_the_embedding_day_ends_at_midnight_pacific(day, hours):
    start = datetime(*day, tzinfo=ZoneInfo("America/Los_Angeles")).timestamp()
    assert k3dm_hermes._next_embedding_day_end(start) == start + hours * 3600
    assert k3dm_hermes._next_embedding_day_end(start + hours * 3600 - 1) == start + hours * 3600


def test_refresh_index_failure_naming_a_paused_doc_is_not_a_pause(monkeypatch):
    commands, pushed = [], []
    failed = SimpleNamespace(returncode=1, stdout="",
                             stderr="index-docs: unavailable — cannot read docs/bugs/monitoring-paused.md\n")
    _stub_refresh(monkeypatch, commands, failed, pushed)
    state = {}
    k3dm_hermes._refresh_index(state, now=1000)
    assert pushed[-1]["result"] == "failed"
    assert not state.get("index_paused_until")


def test_refresh_index_backlog_keeps_fingerprint_unset(monkeypatch):
    commands, pushed = [], []
    partial = SimpleNamespace(returncode=0, stderr="",
                              stdout="index-docs: 900 docs, 100 embedded, 0 pruned, 800 in store, 250 remaining\n")
    _stub_refresh(monkeypatch, commands, partial, pushed)
    state = {}
    k3dm_hermes._refresh_index(state, now=1000)
    assert "index_fingerprint" not in state
    assert pushed[-1]["result"] == "success" and pushed[-1]["backlog"] == 250


def test_refresh_index_never_changes_the_checkout(monkeypatch):
    commands, pushed = [], []
    ok = SimpleNamespace(returncode=0, stderr="",
                         stdout="index-docs: 4 docs, 1 embedded, 0 pruned, 4 in store, 0 remaining\n")
    _stub_refresh(monkeypatch, commands, ok, pushed)
    k3dm_hermes._refresh_index({}, now=1000)
    git = [command for command, _kw in commands if command[0] == "git"]
    assert git and all(command[1] not in ("pull", "checkout", "switch", "reset", "merge", "rebase")
                       for command in git)


def test_refresh_index_push_failure_keeps_outcome(monkeypatch):
    commands = []
    ok = SimpleNamespace(returncode=0, stderr="",
                         stdout="index-docs: 4 docs, 1 embedded, 0 pruned, 4 in store, 0 remaining\n")
    monkeypatch.setattr(k3dm_hermes, "_index_ref", lambda: ("origin/main", "main"))
    monkeypatch.setattr(k3dm_hermes, "corpus_fingerprint", lambda *_: "new")
    monkeypatch.setattr(k3dm_hermes.subprocess, "run", _index_runner(commands, ok))

    def refused(*_args, **_kw):
        raise OSError("connection refused")

    monkeypatch.setattr(k3dm_hermes.urllib.request, "urlopen", refused)
    state = {}
    k3dm_hermes._refresh_index(state, now=1000)
    assert state["index_fingerprint"] == "new" and state["index_last_success"] == 1000


def test_health_metrics_count_the_corpus_at_the_indexed_ref(monkeypatch):
    commands = []
    monkeypatch.setattr(k3dm_hermes.subprocess, "run",
                        lambda command, **kw: commands.append((command, kw)) or SimpleNamespace(returncode=0))
    k3dm_hermes._publish_health_metrics("origin/k3d-manager-v1.40.0")
    assert commands[-1][1]["env"]["K3DM_INDEX_REF"] == "origin/k3d-manager-v1.40.0"
    k3dm_hermes._publish_health_metrics(None)
    assert commands[-1][1]["env"] is None


def test_health_metrics_timeout_is_nonfatal(monkeypatch, capsys):
    def timeout(*_args, **_kwargs):
        raise k3dm_hermes.subprocess.TimeoutExpired("k3dm-vectordb-metrics", 120)

    monkeypatch.setattr(k3dm_hermes.subprocess, "run", timeout)
    k3dm_hermes._publish_health_metrics()
    assert "vectordb health metrics publish skipped" in capsys.readouterr().err


def test_refresh_index_records_the_ref_for_health_metrics(monkeypatch):
    commands, pushed = [], []
    ok = SimpleNamespace(returncode=0, stderr="",
                         stdout="index-docs: 4 docs, 0 embedded, 0 pruned, 4 in store, 0 remaining\n")
    _stub_refresh(monkeypatch, commands, ok, pushed)
    state = {}
    k3dm_hermes._refresh_index(state, now=1000)
    assert state["index_ref"] == "origin/main"


def test_index_metrics_use_separate_job_and_one_current_result(monkeypatch):
    requests = []

    class Response:
        def close(self):
            pass

    monkeypatch.setattr(k3dm_hermes.urllib.request, "urlopen",
                        lambda request, **_kw: requests.append(request) or Response())
    k3dm_hermes._push_index_metrics({"last_run": 1, "last_success": 1, "embedded": 2, "from_cache": 0,
                                     "pruned": 0, "backlog": 0, "duration": 0.2,
                                     "paused_until": 0, "result": "success"})
    assert requests[0].full_url.endswith("/metrics/job/k3dm-vectordb-index")
    body = requests[0].data.decode()
    assert 'result="success"} 1' in body
    assert sum('last_result{result=' in line and line.endswith(' 1')
               for line in body.splitlines()) == 1
    assert "/metrics/job/k3dm-vectordb\n" not in body


def test_index_metrics_use_dedicated_hub_endpoint_and_ignore_old_override(monkeypatch):
    requests = []

    class Response:
        def close(self):
            pass

    monkeypatch.setattr(k3dm_hermes.urllib.request, "urlopen",
                        lambda request, **_kw: requests.append(request) or Response())
    monkeypatch.setenv("K3DM_PUSHGATEWAY_URL", "http://old.invalid:9091")
    monkeypatch.delenv("K3DM_VECTORDB_PUSHGATEWAY_URL", raising=False)
    k3dm_hermes._push_index_metrics({"last_run": 1, "last_success": 1, "embedded": 0, "from_cache": 0,
                                     "pruned": 0, "backlog": 0, "duration": 0.1,
                                     "paused_until": 0, "result": "success"})
    assert requests[0].full_url.startswith("http://localhost:19094/metrics/job/k3dm-vectordb-index")
    requests.clear()
    monkeypatch.setenv("K3DM_VECTORDB_PUSHGATEWAY_URL", "http://hub.invalid:1234")
    k3dm_hermes._push_index_metrics({"last_run": 1, "last_success": 1, "embedded": 0, "from_cache": 0,
                                     "pruned": 0, "backlog": 0, "duration": 0.1,
                                     "paused_until": 0, "result": "success"})
    assert requests[0].full_url.startswith("http://hub.invalid:1234/metrics/job/k3dm-vectordb-index")


def test_poll_heartbeat_runs_when_sensors_raise_and_push_failure_is_nonfatal(monkeypatch, tmp_path):
    requests = []

    class Response:
        def close(self):
            pass

    monkeypatch.setattr(k3dm_hermes, "_poll_cycle", lambda *_args, **_kwargs: (_ for _ in ()).throw(RuntimeError("sensor failed")))
    monkeypatch.setattr(k3dm_hermes.urllib.request, "urlopen",
                        lambda request, **_kw: requests.append(request) or Response())
    try:
        k3dm_hermes._poll({}, tmp_path / "state.json", now=1000)
    except RuntimeError:
        pass
    assert requests[0].full_url.endswith("/metrics/job/k3dm-hermes")
    assert "k3dm_hermes_last_tick_timestamp_seconds" in requests[0].data.decode()

    def refused(*_args, **_kw):
        raise OSError("connection refused")

    monkeypatch.setattr(k3dm_hermes.urllib.request, "urlopen", refused)
    k3dm_hermes._push_hermes_heartbeat()


def test_docs_drift_subcommand_prints_report_without_state_or_post(monkeypatch, tmp_path, capsys):
    state_path = tmp_path / "hermes-state.json"
    state_path.write_text('{"sentinel": true}\n', encoding="utf-8")
    before = state_path.read_bytes()
    monkeypatch.setenv("K3DM_HERMES_STATE", str(state_path))
    monkeypatch.setenv("K3DM_HERMES_DOCS_DRIFT_ENABLED", "1")
    monkeypatch.setenv("K3DM_HERMES_DOCS_DRIFT_THRESHOLD", "0")
    monkeypatch.setattr(k3dm_hermes, "_keychain_secret", lambda _service: "stub-relay")
    git_calls, posts = [], []

    def git(args):
        git_calls.append(args)
        return "abc123 2026-01-01" if args[1] == "-1" else "def456 fix covered code"

    monkeypatch.setattr(k3dm_hermes, "_docs_git", git)
    monkeypatch.setattr(k3dm_hermes, "_covered_docs", lambda: ["docs/architecture/sample.md"])
    monkeypatch.setattr(k3dm_hermes, "_read_doc", lambda _rel: "# Sample\n\n<!-- covers: src/** -->\n")
    monkeypatch.setattr(k3dm_hermes, "post_summary", lambda relay, text: posts.append((relay, text)) or True)

    monkeypatch.setattr(sys, "argv", ["k3dm-hermes", "docs-drift"])
    assert k3dm_hermes.main() == 0
    output = capsys.readouterr().out.splitlines()
    report = json.loads(output[0])
    assert report["threshold"] == 0 and report["docs"][0]["doc"] == "docs/architecture/sample.md"
    assert output[1].startswith("Hermes docs drift (")
    assert posts == [] and state_path.read_bytes() == before

    monkeypatch.setattr(sys, "argv", ["k3dm-hermes", "docs-drift", "--post"])
    assert k3dm_hermes.main() == 0
    assert len(posts) == 1 and posts[0][0] == "stub-relay"
    capsys.readouterr()

    monkeypatch.setattr(k3dm_hermes, "_keychain_secret", lambda _service: "")
    monkeypatch.setattr(sys, "argv", ["k3dm-hermes", "docs-drift", "--post"])
    assert k3dm_hermes.main() == 1
    assert len(posts) == 1
    capsys.readouterr()

    git_calls.clear()
    monkeypatch.setenv("K3DM_HERMES_DOCS_DRIFT_ENABLED", "0")
    monkeypatch.setattr(sys, "argv", ["k3dm-hermes", "docs-drift"])
    assert k3dm_hermes.main() == 0
    assert capsys.readouterr().out.strip() == "disabled"
    assert git_calls == []


def test_poll_saves_week_stamp_before_later_steps(monkeypatch, tmp_path):
    from hermes import audit, docs_drift

    state_path = tmp_path / "hermes-state.json"
    monkeypatch.setenv("K3DM_HERMES_DOCS_DRIFT_ENABLED", "1")
    monkeypatch.setenv("K3DM_HERMES_DOCS_DRIFT_THRESHOLD", "0")
    monkeypatch.setattr(k3dm_hermes, "_refresh_index", lambda *_args: None)
    monkeypatch.setattr(k3dm_hermes, "_status_due", lambda *_args: False)
    monkeypatch.setattr(k3dm_hermes, "_run_cycle", lambda *_args, **_kwargs: ([], None))
    monkeypatch.setattr(k3dm_hermes, "_drain_approvals", lambda *_args: {})
    monkeypatch.setattr(k3dm_hermes, "_keychain_secret", lambda _service: "stub-relay")
    monkeypatch.setattr(k3dm_hermes, "token_expiry_advisory", lambda *_args, **_kwargs: None)
    monkeypatch.setattr(audit, "monthly_audit_advisory", lambda *_args, **_kwargs: None)
    git_calls, posts = [], []

    def git(args):
        git_calls.append(args)
        return "abc123 2026-01-01" if args[1] == "-1" else "def456 fix covered code"

    monkeypatch.setattr(k3dm_hermes, "_docs_git", git)
    monkeypatch.setattr(k3dm_hermes, "_covered_docs", lambda: ["docs/architecture/sample.md"])
    monkeypatch.setattr(k3dm_hermes, "_read_doc", lambda _rel: "# Sample\n\n<!-- covers: src/** -->\n")
    monkeypatch.setattr(k3dm_hermes, "post_summary", lambda relay, text: posts.append((relay, text)) or True)
    monkeypatch.setattr(k3dm_hermes.pager, "health_events",
                        lambda *_args: (_ for _ in ()).throw(RuntimeError("later poll step failed")))

    try:
        k3dm_hermes._poll_cycle({}, state_path, now=1000)
    except RuntimeError as exc:
        assert str(exc) == "later poll step failed"
    else:
        raise AssertionError("expected the later poll step to fail")
    persisted = json.loads(state_path.read_text(encoding="utf-8"))
    week = docs_drift.iso_week(k3dm_hermes.datetime.now(timezone.utc))
    assert persisted["last_docs_drift_week"] == week
    assert posts and posts[0][0] == "stub-relay" and posts[0][1].startswith("Hermes docs drift (")

    # agent-audit: allow assert-removed git_calls check replaced by a recording stub and a post-is-None check (M-o)
    empty_relay_git_calls = []
    monkeypatch.setattr(k3dm_hermes, "_keychain_secret", lambda _service: "")
    def empty_relay_git(args):
        empty_relay_git_calls.append(args)
        raise AssertionError("git called without relay")

    monkeypatch.setattr(k3dm_hermes, "_docs_git", empty_relay_git)
    original_advisory = docs_drift.weekly_docs_drift_advisory
    advisory_calls = []

    def assert_no_relay(git, read_text, list_docs, state, week, environ, post):
        advisory_calls.append(post)
        assert post is None
        status = original_advisory(git, read_text, list_docs, state, week, environ, post)
        assert status == "no_relay"
        return status

    monkeypatch.setattr(docs_drift, "weekly_docs_drift_advisory", assert_no_relay)
    try:
        k3dm_hermes._poll_cycle({}, tmp_path / "empty-relay-state.json", now=1001)
    except RuntimeError as exc:
        assert str(exc) == "later poll step failed"
    else:
        raise AssertionError("expected the later poll step to fail")
    assert advisory_calls == [None]
    assert empty_relay_git_calls == []


def test_status_reminder_waits_for_local_midnight(monkeypatch):
    class LocalClock:
        current = datetime(2026, 9, 16, 23, 50, tzinfo=timezone(timedelta(hours=-7)))
        @classmethod
        def now(cls):
            return cls
        @classmethod
        def astimezone(cls):
            return cls.current
    monkeypatch.setattr(k3dm_hermes, "datetime", LocalClock)
    monkeypatch.setattr(k3dm_hermes, "timestamp", lambda: "2026-09-17T06:50:00Z")
    posted, filed = [], []
    monkeypatch.setattr(k3dm_hermes, "post_summary", lambda _relay, text: posted.append(text))
    monkeypatch.setattr(k3dm_hermes.e2e_bugs, "file_bugs",
                        lambda *args: filed.append(args) or {"push": "stubbed"})
    record = {"sampled_at": "2026-09-17T06:50:00Z", "data": {"checks": [
        {"id": "frontend_sso_login", "status": "error", "message": "HTTP 400"}],
        "counts": {"services_failed": 1}}}
    state = {}
    k3dm_hermes._status_notification(state, record, "relay")
    assert state["status_reminder_date"] == "2026-09-16"
    assert filed[0][2]["source"] == "status" and filed[0][3] == "2026-09-16"
    k3dm_hermes._status_notification(state, record, "relay")
    assert len(posted) == 1
    LocalClock.current += timedelta(minutes=20)
    k3dm_hermes._status_notification(state, record, "relay")
    k3dm_hermes._status_notification(state, record, "relay")
    assert len(posted) == 2 and "ongoing" in posted[-1]
    assert len(filed) == 1


def health(entries):
    return {"services": entries, "all_ok": all(x["ok"] is not False for x in entries)}


def webhook(payload):
    return lambda _url, _headers: payload


def nodes_payload(ready="True", pressure=None):
    conditions = [{"type": "Ready", "status": ready},
                  {"type": "MemoryPressure", "status": "False"},
                  {"type": "DiskPressure", "status": "False"},
                  {"type": "PIDPressure", "status": "False"}]
    if pressure:
        for item in conditions:
            if item["type"] == pressure:
                item["status"] = "True"
    node = {"metadata": {"name": "node-0"}, "status": {
        "conditions": conditions,
        "images": [{"names": [f"registry.example/image-{idx}:v1"]} for idx in range(2500)]}}
    return json.dumps({"items": [node]})


def assert_normalized(item, sensor):
    assert set(item) == {"sensor", "status", "evidence", "sampled_at", "data"}
    assert item["sensor"] == sensor
    assert item["status"] in {"healthy", "degraded", "unknown"}


def test_eso_healthy_degraded_unknown_and_debounce():
    good = health([{"name": "ESO ClusterSecretStore", "ok": True, "detail": "Ready=True"},
                   {"name": "ESO ExternalSecrets", "ok": True, "detail": "7/7 synced"}])
    healthy = eso(webhook(good), {}, token="x")
    assert_normalized(healthy, "eso")
    assert healthy["status"] == "healthy"
    bad = health([{"name": "ESO ClusterSecretStore", "ok": True, "detail": "Ready=True"},
                  {"name": "ESO ExternalSecrets", "ok": False, "detail": "3/7 synced"}])
    state = {}
    assert [eso(webhook(bad), state, token="x")["status"] for _ in range(3)] == ["healthy", "healthy", "degraded"]
    unknown = health([{"name": "ESO ClusterSecretStore", "ok": None, "detail": "absent"},
                      {"name": "ESO ExternalSecrets", "ok": True, "detail": "ok"}])
    # Intentional tri-state contract inversion from docs/bugs/2026-09-27-hermes-eso-sensor-unknown-kubeconfig-error-as-absence.md.
    assert eso(webhook(unknown), {}, token="x")["status"] == "healthy"
    assert eso(webhook(good), {}, token="")["status"] == "unknown"


def test_eso_grades_hub_rows_and_ignores_unreachable_app_cluster():
    payload = health([
        {"name": "ESO ClusterSecretStore", "ok": None,
         "detail": "cluster unreachable (kube context 'ubuntu-k3s' unusable)"},
        {"name": "ESO ExternalSecrets", "ok": None,
         "detail": "cluster unreachable (kube context 'ubuntu-k3s' unusable)"},
        {"name": "Hub ESO ClusterSecretStore", "ok": True, "detail": "Ready=True"},
        {"name": "Hub ESO ExternalSecrets", "ok": False,
         "detail": "1/8 not synced: cosign-public-key"},
    ])
    state = {}
    statuses = [eso(webhook(payload), state, token="x")["status"] for _ in range(3)]
    assert statuses == ["healthy", "healthy", "degraded"]
    final = eso(webhook(payload), state, token="x")
    assert_normalized(final, "eso")
    assert final["status"] == "degraded"
    assert "cosign-public-key" in final["evidence"]


def test_eso_stays_unknown_when_all_rows_are_neutral():
    payload = health([
        {"name": "ESO ClusterSecretStore", "ok": None, "detail": "absent"},
        {"name": "Hub ESO ExternalSecrets", "ok": None, "detail": "absent"},
    ])
    assert eso(webhook(payload), {}, token="x")["status"] == "unknown"


def test_argocd_healthy_degraded_unknown_and_debounce():
    good = json.dumps([{ "name": "cart", "project": "shop", "status": {"health": {"status": "Healthy"}, "sync": {"status": "Synced"}}}])
    bad = json.dumps([{ "name": "cart", "project": "shop", "status": {"health": {"status": "Degraded"}, "sync": {"status": "OutOfSync"}}}])
    healthy = argocd(lambda *_: (0, good), {}, token="x")
    assert_normalized(healthy, "argocd")
    assert healthy["status"] == "healthy"
    state = {}
    assert [argocd(lambda *_: (0, bad), state, token="x")["status"] for _ in range(4)] == ["healthy", "healthy", "healthy", "degraded"]
    assert argocd(lambda *_: (1, ""), {}, token="x")["status"] == "unknown"
    assert argocd(lambda *_: (0, good), {}, token="")["status"] == "unknown"


def test_argocd_flags_failed_operation_behind_green_status():
    def app(name, health, sync, phase):
        status = {"health": {"status": health}, "sync": {"status": sync}}
        if phase:
            status["operationState"] = {"phase": phase}
        return {"metadata": {"name": name}, "spec": {"project": "shop"}, "status": status}

    green_failed = json.dumps([app("identity", "Healthy", "Synced", "Failed")])
    state = {}
    results = [argocd(lambda *_: (0, green_failed), state, token="x") for _ in range(4)]
    assert [r["status"] for r in results] == ["healthy", "healthy", "healthy", "degraded"]
    assert "shop/identity" in results[-1]["evidence"]
    assert "last-op=Failed" in results[-1]["evidence"]

    green_error = json.dumps([app("data-layer", "Healthy", "Synced", "Error")])
    error_state = {}
    assert [argocd(lambda *_: (0, green_error), error_state, token="x")["status"]
            for _ in range(4)][-1] == "degraded"

    for benign in ("Succeeded", "Running", "Terminating", None):
        payload = json.dumps([app("ok", "Healthy", "Synced", benign)])
        out = argocd(lambda *_: (0, payload), {}, token="x")
        assert out["status"] == "healthy", f"phase {benign} must not alert"
        assert out["evidence"] == "1 applications healthy"


def test_argocd_evidence_names_apps_from_cr_shape_and_truncates():
    apps = [{"metadata": {"name": f"app{i}"}, "spec": {"project": "shop"},
             "status": {"health": {"status": "Degraded"}, "sync": {"status": "OutOfSync"}}}
            for i in range(5)]
    state = {}
    for _ in range(4):
        out = argocd(lambda *_: (0, json.dumps(apps)), state, token="x")
    assert out["status"] == "degraded"
    assert "shop/app0" in out["evidence"]
    assert "unnamed" not in out["evidence"]
    assert "(+2 more)" in out["evidence"]


def test_reachability_healthy_degraded_unknown_and_debounce():
    good = json.dumps({"verdict": "ok", "hosts": []})
    bad = json.dumps({"verdict": "edge-down", "hosts": [{"host": "grafana.3ai-talk.org", "healthy": False}]})
    healthy = reachability(lambda *_: (0, good), {})
    assert_normalized(healthy, "reachability")
    assert healthy["status"] == "healthy"
    state = {}
    assert [reachability(lambda *_: (2, bad), state)["status"] for _ in range(3)] == ["healthy", "healthy", "degraded"]
    assert "grafana.3ai-talk.org" in reachability(lambda *_: (2, bad), {})["evidence"]
    assert reachability(lambda *_: (3, "{}"), {})["status"] == "unknown"


def test_reachability_hosts_checked_against_config(tmp_path):
    from hermes.sensors import configured_hosts
    listed = sorted(configured_hosts())
    assert listed and isinstance(listed[0], str)
    host = listed[0]
    payload = {"verdict": "single-service", "hosts": [
        {"host": host, "healthy": False, "codes": ["502", "20x"]},
        {"host": "https://user:pw@evil.example/x?y", "healthy": False},
        {"name": "x.example.test", "healthy": False},
        {"host": "other.example.test", "healthy": False}]}
    result = reachability(lambda *_: (2, json.dumps(payload)), {}, allowed_hosts=frozenset({host}))
    assert result["data"]["failed_hosts"] == [host, "<unlisted>", "<unlisted>", "<unlisted>"]
    assert result["evidence"] == f"single-service 4/4 hosts failing: {host}, <unlisted>, <unlisted>, <unlisted>"
    assert result["data"]["hosts"][0] == {"host": host, "healthy": False, "codes": ["502", "?"], "answer": "unknown", "redirects": 0}  # agent-audit: allow assert-removed rows also carry answer and redirects
    pending_state = {}
    pending = reachability(lambda *_: (2, json.dumps(payload)), pending_state,
                           allowed_hosts=frozenset({host}))
    assert pending["status"] == "healthy"
    assert (pending["data"], pending["evidence"]) == (result["data"], result["evidence"])
    other = reachability(lambda *_: (2, json.dumps(payload)), {},
                         allowed_hosts=frozenset({"other.example.test"}))
    assert other["data"]["failed_hosts"] == ["<unlisted>", "<unlisted>", "<unlisted>", "other.example.test"]
    assert reachability(lambda *_: (2, json.dumps(payload)), {})["data"]["failed_hosts"][0] == host
    order = {"verdict": "single-service", "hosts": [
        {"host": "b.example.test", "healthy": True},
        {"host": "a.example.test", "healthy": False}]}
    ordered = reachability(lambda *_: (2, json.dumps(order)), {},
                           allowed_hosts=frozenset({"a.example.test", "b.example.test"}))
    assert ordered["data"]["hosts"] == [
        {"host": "a.example.test", "healthy": False, "codes": [], "answer": "unknown", "redirects": 0},
        {"host": "b.example.test", "healthy": True, "codes": [], "answer": "unknown", "redirects": 0}]
    many_hosts = [{"host": host, "healthy": False, "codes": ["200"] * 12} for _ in range(25)]
    many = reachability(lambda *_: (2, json.dumps({"verdict": "edge-down", "hosts": many_hosts})),
                        {}, allowed_hosts=frozenset({host}))
    assert len(many["data"]["hosts"]) == 20 and len(many["data"]["hosts"][0]["codes"]) == 10
    non_list = reachability(lambda *_: (2, json.dumps({"verdict": "edge-down", "hosts": [
        {"host": host, "healthy": False, "codes": "502"}]})), {}, allowed_hosts=frozenset({host}))
    assert non_list["data"]["hosts"][0]["codes"] == []
    long_names = ["n" * 82, "m" * 82, "p" * 23]
    boundary = {"verdict": "single-service", "hosts": [{"host": name, "healthy": False} for name in long_names]}
    value = reachability(lambda *_: (2, json.dumps(boundary)), {}, allowed_hosts=frozenset(long_names))
    assert value["evidence"] == "single-service 3/3 hosts failing: " + long_names[0] + ", " + long_names[1]
    assert len(value["evidence"]) == 200
    long_name = "q" + "a" * 251 + "z"
    too_long = {"verdict": "single-service", "hosts": [{"host": long_name, "healthy": False}]}
    value = reachability(lambda *_: (2, json.dumps(too_long)), {}, allowed_hosts=frozenset({long_name}))
    assert value["evidence"] == "single-service 1/1 hosts failing"
    assert value["data"]["failed_hosts"] == [long_name]
    cfg = tmp_path / "config.yml"
    cfg.write_text("- hostname: a.example.test\n- hostname: a.example.test # note\n- hostname: bad host\n- service: http_status:404\n")
    assert configured_hosts(cfg) == frozenset({"a.example.test"})
    assert configured_hosts(tmp_path / "missing") == frozenset()
    assert reachability(lambda *_: (0, json.dumps({"verdict": "ok", "hosts": []})), {},
                        allowed_hosts=frozenset({host}))["data"] == {"verdict": "ok", "hosts": []}


def test_reachability_rows_carry_answer_and_redirects_for_both_verdicts():
    answers = ("page", "login", "redirect-page", "redirect-login", "redirect-loop", "redirect-broken", "down")
    hosts = [f"site-{index}.example.test" for index in range(7)]
    allowed = frozenset(hosts)
    redirects = (True, -1, 6, "2", None, 2, 0)
    rows = [{"host": host, "healthy": answer != "down", "codes": ["200", "bad"],
             "answer": answer, "redirects": redirects[index]}
            for index, (host, answer) in enumerate(zip(hosts, answers))]
    rows[5]["answer"] = "private words"
    rows.append("not an object")
    expected_hosts = [
        {"host": hosts[0], "healthy": True, "codes": ["200", "?"], "answer": "page", "redirects": 0},
        {"host": hosts[1], "healthy": True, "codes": ["200", "?"], "answer": "login", "redirects": 0},
        {"host": hosts[2], "healthy": True, "codes": ["200", "?"], "answer": "redirect-page", "redirects": 0},
        {"host": hosts[3], "healthy": True, "codes": ["200", "?"], "answer": "redirect-login", "redirects": 0},
        {"host": hosts[4], "healthy": True, "codes": ["200", "?"], "answer": "redirect-loop", "redirects": 0},
        {"host": hosts[5], "healthy": True, "codes": ["200", "?"], "answer": "unknown", "redirects": 2},
        {"host": hosts[6], "healthy": False, "codes": ["200", "?"], "answer": "down", "redirects": 0},
        {"host": "<unlisted>", "healthy": False, "codes": [], "answer": "unknown", "redirects": 0},
    ]
    for verdict, exit_code in (("ok", 0), ("single-service", 1)):
        payload_rows = json.loads(json.dumps(rows))
        payload_rows[4]["healthy"] = verdict == "ok"
        expected_verdict_hosts = json.loads(json.dumps(expected_hosts))
        expected_verdict_hosts[4]["healthy"] = verdict == "ok"
        if verdict != "ok":
            expected_verdict_hosts = [expected_verdict_hosts[index] for index in (4, 6, 7, 0, 1, 2, 3, 5)]
        result = reachability(lambda *_: (exit_code, json.dumps({"verdict": verdict, "hosts": payload_rows})),
                              {}, threshold=0, allowed_hosts=allowed)
        assert result["data"]["hosts"] == expected_verdict_hosts
        if verdict == "ok":
            assert result["data"] == {"verdict": "ok", "hosts": expected_verdict_hosts}
        else:
            assert result["data"]["failed_hosts"] == [hosts[4], hosts[6], "<unlisted>"]
    one_loop = {"verdict": "single-service", "hosts": [{"host": hosts[0], "healthy": False,
                                                             "answer": "redirect-loop"}]}
    evidence = reachability(lambda *_: (1, json.dumps(one_loop)), {}, threshold=0, allowed_hosts=allowed)["evidence"]
    assert evidence.endswith(f"{hosts[0]} (redirect loop)") and len(evidence) <= 200
    seven_loops = {"verdict": "edge-down", "hosts": [{"host": host, "healthy": False,
                                                           "answer": "redirect-loop"} for host in hosts]}
    evidence = reachability(lambda *_: (2, json.dumps(seven_loops)), {}, threshold=0, allowed_hosts=allowed)["evidence"]
    assert len(evidence) <= 200 and " (redirect loop)" in evidence
    assert evidence == "edge-down 7/7 hosts failing: " + ", ".join(f"{host} (redirect loop)" for host in hosts[:4])
    nested = {"verdict": "single-service", "hosts": [
        {"host": "a.x.example.test", "healthy": False, "answer": "down"},
        {"host": "x.example.test", "healthy": False, "answer": "redirect-loop"},
        {"host": "b.x.example.test", "healthy": True, "answer": "redirect-loop"}]}
    evidence = reachability(lambda *_: (1, json.dumps(nested)), {}, threshold=0, allowed_hosts=frozenset(
        {"a.x.example.test", "x.example.test", "b.x.example.test"}))["evidence"]
    assert evidence == "single-service 2/3 hosts failing: a.x.example.test, x.example.test (redirect loop)"


def test_capture_sources_documented_set_and_mapping(monkeypatch, tmp_path):
    import os
    import socket
    import subprocess
    from hermes import incident_capture
    from host_status import probes

    for key, filename in (("K3DM_HERMES_CAPTURE_TUNNEL_LOG", "tunnel.log"),
                          ("K3DM_HERMES_CAPTURE_SSH_LOG", "ssh.log"),
                          ("K3DM_HERMES_CAPTURE_SSH_VAULT_LOG", "vault.log")):
        path = tmp_path / filename
        path.write_text("Connection refused\n")
        monkeypatch.setenv(key, str(path))
    healthy = {"status": "healthy", "sampled_at": "2026-12-12T00:00:00Z", "data": {"verdict": "ok"}}
    sources = k3dm_hermes._capture_sources(healthy)
    assert [name for name, _ in sources] == ["reachability", "tunnel_launchd", "tunnel_ready",
                                            "tunnel_log", "ssh_tunnel_log", "ssh_tunnel_vault_log",
                                            "local_origins", "app_api", "app_workloads"]
    source_calls = []
    def record_origin(argv, timeout):
        source_calls.append((argv, timeout))
        if "/readyz" in argv:
            return 0, "ok", ""
        return 0, '{"items":[]}', ""
    monkeypatch.setattr(k3dm_hermes, "_origin_run", record_origin)
    monkeypatch.setenv("K3DM_HERMES_APP_CONTEXT", "ubuntu-hostinger")
    mapped = dict(k3dm_hermes._capture_sources(healthy))
    assert mapped["app_api"]() == {"exit_status": 0, "transport_result": "answered"}
    assert mapped["app_workloads"]() == {"exit_status": 0, "transport_result": "answered",
                                         "total": 0, "not_ready": 0}
    assert source_calls == [
        (["kubectl", "--context", "ubuntu-hostinger", "get", "--raw", "/readyz",
          "--request-timeout=5s"], 8),
        (["kubectl", "--context", "ubuntu-hostinger", "get", "--raw",
          "/apis/apps/v1/namespaces/shopping-cart-apps/deployments?limit=100",
          "--request-timeout=5s"], 8)]
    monkeypatch.delenv("K3DM_HERMES_APP_CONTEXT")
    source_calls.clear()
    mapped = dict(k3dm_hermes._capture_sources(healthy))
    assert mapped["app_api"]() is None and mapped["app_workloads"]() is None
    assert source_calls == []
    assert sources[0][1]() == {"verdict": "ok", "sampled_at": healthy["sampled_at"]}
    for _name, source in sources[3:6]:
        assert source()["matches"]["connection_refused"] == 1

    monkeypatch.delenv("K3DM_HERMES_CAPTURE_TUNNEL_LOG")
    default_path = tmp_path / ".local/share/k3d-manager/k3s-aws/logs/cloudflare-tunnel.log"
    default_path.parent.mkdir(parents=True)
    default_path.write_text("Connection refused\n")
    monkeypatch.setenv("HOME", str(tmp_path))
    assert k3dm_hermes._capture_sources(healthy)[3][1]()["matches"]["connection_refused"] == 1

    monkeypatch.setattr(probes, "_launchd", lambda _name: {
        "launchd_status": "loaded", "state": "running", "pid": 12, "last_exit_code": 0})
    launchd = k3dm_hermes._capture_sources(healthy)[1][1]
    assert launchd() == {"launchd_status": "loaded", "state": "running", "pid": 12, "last_exit_code": 0}
    monkeypatch.setattr(probes, "_launchd", lambda _name: {
        "launchd_status": "not_loaded", "state": None, "pid": None, "last_exit_code": None})
    assert k3dm_hermes._capture_sources(healthy)[1][1]() is not None
    monkeypatch.setattr(probes, "_launchd", lambda _name: {
        "launchd_status": "unavailable", "state": None, "pid": None, "last_exit_code": None})
    assert k3dm_hermes._capture_sources(healthy)[1][1]() is None
    for result, expected in ((('ready', 200, 2), {"connector_status": "ready", "ready_payload_status": 200,
                                                   "ready_connections": 2}),
                            (('zero', 200, 0), {"connector_status": "zero", "ready_payload_status": 200,
                                                 "ready_connections": 0}),
                            ((None, None, None), None)):
        monkeypatch.setattr(probes, "_connector", lambda result=result: result)
        assert k3dm_hermes._capture_sources(healthy)[2][1]() == expected
    monkeypatch.setattr(probes, "_connector", lambda: ("invalid", None, None))
    rows = incident_capture.collect(k3dm_hermes._capture_sources(healthy)[2:3], 1, frozenset())
    assert rows[0]["collection_result"] == "error" and rows[0]["error_class"] == "ValueError"
    assert k3dm_hermes._capture_sources({"status": "unknown", "data": {}})[0][1]() is None
    failing = {"status": "healthy", "sampled_at": healthy["sampled_at"],
               "data": {"verdict": "single-service", "failed_hosts": ["x.example.test"]}}
    assert k3dm_hermes._capture_sources(failing)[0][1]() == {**failing["data"], "sampled_at": healthy["sampled_at"]}

    def forbidden(*_args, **_kwargs):
        raise AssertionError("source started a process or socket")
    monkeypatch.setattr(subprocess, "run", forbidden)
    monkeypatch.setattr(subprocess, "Popen", forbidden)
    monkeypatch.setattr(os, "system", forbidden)
    monkeypatch.setattr(socket, "socket", forbidden)
    sources = k3dm_hermes._capture_sources(healthy)
    assert sources[0][1]() and sources[3][1]()
    monkeypatch.setattr(probes, "_launchd", lambda _name: subprocess.run([]))
    rows = incident_capture.collect(k3dm_hermes._capture_sources(healthy)[1:2], 1, frozenset())
    assert rows[0]["collection_result"] == "error" and rows[0]["error_class"] == "AssertionError"


def test_origin_run_uses_private_kubeconfig_and_bounded_process(monkeypatch):
    import subprocess
    calls = []
    monkeypatch.setenv("K3DM_HERMES_APP_KUBECONFIG", "/private/kubeconfig")
    def fake_run(command, **kwargs):
        calls.append((command, kwargs))
        return SimpleNamespace(returncode=1, stdout="", stderr="refused")
    monkeypatch.setattr(subprocess, "run", fake_run)
    assert k3dm_hermes._origin_run(["kubectl", "get", "--raw", "/readyz"], 8) == (1, "", "refused")
    command, kwargs = calls[0]
    assert command == ["kubectl", "get", "--raw", "/readyz"]
    assert kwargs["env"]["KUBECONFIG"] == "/private/kubeconfig"
    assert kwargs["timeout"] == 8 and kwargs["capture_output"] and kwargs["text"]
    assert kwargs["check"] is False and kwargs["stdin"] == subprocess.DEVNULL


def test_published_record_poll_line_and_exporter_inputs_carry_only_listed_hosts(monkeypatch, tmp_path, capsys):
    from hermes.sensors import configured_hosts
    listed = sorted(configured_hosts())
    assert listed
    host = listed[0]
    bad = json.dumps({"verdict": "single-service", "hosts": [
        {"host": host, "healthy": False, "codes": ["502", "20x"]},
        {"host": "https://user:pw@evil.example/x?y", "healthy": False},
        {"name": "x.example.test", "healthy": False},
        {"host": "other.example.test", "healthy": False}]})
    rec = reachability(lambda *_: (2, bad), {}, allowed_hosts=frozenset({host}))
    checker = lambda item: (
        all(value in configured_hosts() or value == "<unlisted>" for value in item["data"]["failed_hosts"])
        and re.fullmatch(r"(single-service|edge-down) \d+/\d+ hosts failing(: .*)?", item["evidence"])
        and all(part in configured_hosts() or part == "<unlisted>"
                for part in item["evidence"].partition(": ")[2].split(", ") if part)
        and all(host_row["host"] in configured_hosts() or host_row["host"] == "<unlisted>"
                for host_row in item["data"]["hosts"])
        and all(code == "?" or re.fullmatch(r"\d{3}", code)
                for host_row in item["data"]["hosts"] for code in host_row["codes"]))
    assert checker(rec)
    assert not checker({"evidence": "single-service 1/1 hosts failing: https://user:pw@evil.example/x?y",
                        "data": {"failed_hosts": ["https://user:pw@evil.example/x?y"], "hosts": []}})

    captured = {}
    def run(cmd, **kwargs):
        if "create" in cmd:
            captured["create"] = cmd
            return SimpleNamespace(returncode=0, stdout='{"kind":"ConfigMap","data":{}}', stderr="")
        return SimpleNamespace(returncode=0, stdout="", stderr="")
    monkeypatch.setattr(k3dm_hermes.subprocess, "run", run)
    assert k3dm_hermes._publish_status([rec], {})
    value = next(part[len("--from-literal=status.json="):] for part in captured["create"]
                 if part.startswith("--from-literal=status.json="))
    published = json.loads(value)["records"][0]
    assert checker(published)

    calls, runner = _stub_status_poll(monkeypatch, bad)
    monkeypatch.setattr(k3dm_hermes, "reachability", lambda *_args, **_kwargs: rec)
    monkeypatch.setattr(k3dm_hermes, "app_health", lambda *_args, **_kwargs: sensor("app_health", "healthy"))
    monkeypatch.setattr(k3dm_hermes, "_publish_status", lambda records, _state: captured.update(poll=records) or True)
    monkeypatch.setattr(k3dm_hermes, "_publish_orbstack_metrics", lambda *_: None)
    monkeypatch.setattr(k3dm_hermes, "_orbstack_notice", lambda *_: None)
    monkeypatch.setattr(k3dm_hermes, "_publish_pr_checks", lambda: None)
    for name in ("health_events", "security_events", "job_events"):
        monkeypatch.setattr(k3dm_hermes.pager, name, lambda *_: [])
    monkeypatch.setattr(k3dm_hermes, "_file_app_health_bugs", lambda *_: None)
    monkeypatch.setattr(k3dm_hermes, "_publish_inventory", lambda *_: None)
    monkeypatch.setattr(k3dm_hermes, "_push_kine_metrics", lambda *_: None)
    monkeypatch.setattr(k3dm_hermes, "_push_public_endpoints", lambda *_: None)
    monkeypatch.setattr(k3dm_hermes, "_publish_cni_ipam_metrics", lambda: None)
    monkeypatch.setattr(k3dm_hermes, "_write_heartbeat_marker", lambda *_: None)
    monkeypatch.setattr(k3dm_hermes, "_save_state", lambda *_: None)
    monkeypatch.setattr(k3dm_hermes, "_keychain_secret", lambda *_: "")
    monkeypatch.setattr(k3dm_hermes, "_refresh_index", lambda *_: None)
    monkeypatch.setattr(k3dm_hermes, "_publish_health_metrics", lambda *_: None)
    monkeypatch.setattr(k3dm_hermes, "_publish_disk_metrics", lambda: None, raising=False)
    monkeypatch.setattr(k3dm_hermes, "_publish_cni_ipam_metrics", lambda: None)
    monkeypatch.setattr(k3dm_hermes, "_schedule_e2e", lambda *_: None)
    k3dm_hermes._poll({}, tmp_path / "state.json", now=1_000, status_runner=runner)
    line = json.loads(capsys.readouterr().out.strip().splitlines()[-1])
    poll_record = next(item for item in line["records"] if item["sensor"] == "reachability")
    assert checker(poll_record) and checker(next(item for item in captured["poll"] if item["sensor"] == "reachability"))


def test_run_cycle_captures_first_before_other_sensors_and_repairs(monkeypatch, tmp_path):
    import os
    from hermes import incident_capture
    from hermes.records import record
    from datetime import datetime, timezone

    monkeypatch.setenv("K3DM_HERMES_INCIDENT_CAPTURE_ENABLED", "1")
    assert os.environ["K3DM_HERMES_INCIDENT_CAPTURE_ENABLED"] == "1"
    assert incident_capture.enabled(os.environ)
    monkeypatch.setenv("K3DM_HERMES_INCIDENT_DIR", str(tmp_path / "incidents"))
    monkeypatch.setattr(k3dm_hermes, "_keychain_secret", lambda *_: "")
    log = []
    sensors = ("eso", "argocd", "values_branch", "node_pressure", "data_layer", "hostnet_drift",
               "vault_seal", "superseded_jobs", "kine", "vectordb", "alert_delivery", "ci", "app_health")
    for name in sensors:
        def sample(*_args, sensor_name=name, **_kwargs):
            log.append(sensor_name)
            return record(sensor_name, "healthy", "fixture")
        monkeypatch.setattr(k3dm_hermes, name, sample)
    def reach(*_args, **_kwargs):
        log.append("reachability")
        return record("reachability", "healthy", "first failing sample", data={
            "verdict": "single-service", "failed_hosts": ["a.example.test"], "hosts": []})
    monkeypatch.setattr(k3dm_hermes, "reachability", reach)
    def slack(*_args, **_kwargs):
        log.append("slack_app_config")
        return record("slack_app_config", "healthy", "fixture")
    monkeypatch.setattr(k3dm_hermes, "slack_app_config", slack)
    monkeypatch.setattr(k3dm_hermes, "slack_relay_reachable",
                        lambda *_args, **_kwargs: record("slack_relay_reachable", "healthy", "fixture"))
    monkeypatch.setattr(k3dm_hermes.repairs, "propose", lambda *_args, **_kwargs: log.append("repair proposal") or [])
    monkeypatch.setattr(k3dm_hermes.repairs, "auto_remediate_kine",
                        lambda *_args, **_kwargs: log.append("Kine guard") or None)
    monkeypatch.setattr(k3dm_hermes.Correlator, "process", lambda *_args, **_kwargs: None)
    def source_factory(_record):
        log.append("capture")
        return [("reachability", lambda: {"verdict": "single-service", "failed_hosts": ["a.example.test"], "hosts": []}),
                *[(name, lambda: None) for name in ("tunnel_launchd", "tunnel_ready", "tunnel_log", "ssh_tunnel_log", "ssh_tunnel_vault_log")]]
    monkeypatch.setattr(k3dm_hermes, "_capture_sources", source_factory)
    captured_at = datetime(2026, 12, 12, 5, 30, tzinfo=timezone.utc)
    monkeypatch.setattr(k3dm_hermes, "_utcnow", lambda: captured_at)
    state_file = tmp_path / "state.json"
    state = {}
    k3dm_hermes._run_cycle(state, now=1000.0, state_path=state_file, withdraw_on_resolve=True)
    assert log[:2] == ["reachability", "capture"]
    assert log.index("capture") < log.index("eso") and log.index("capture") < log.index("slack_app_config")
    assert log.index("capture") < log.index("repair proposal") and log.index("capture") < log.index("Kine guard")
    assert json.loads(state_file.read_text())["incident_capture"]["captures"] == 1
    assert list((tmp_path / "incidents").iterdir()), state["incident_capture"]
    capdir = tmp_path / "incidents" / "cap-20261212T053000Z"
    bundle = json.loads((capdir / "bundle.json").read_text())
    assert bundle["captured_at"] == "2026-12-12T05:30:00Z"
    assert state["incident_capture"]["last_capture_at"] == captured_at.timestamp()
    before = len(list((tmp_path / "incidents").glob("cap-*")))
    k3dm_hermes._run_cycle(state, now=2000.0, state_path=state_file)
    assert len(list((tmp_path / "incidents").glob("cap-*"))) == before
    log.clear()
    k3dm_hermes._run_cycle({}, now=1000.0, state_path=None, capture=False)
    assert "capture" not in log
    assert len(list((tmp_path / "incidents").glob("cap-*"))) == before
    log.clear()
    real_advisory = incident_capture.capture_advisory
    monkeypatch.setattr(incident_capture, "capture_advisory",
                        lambda *args, **kwargs: log.append("advisory") or real_advisory(*args, **kwargs))
    monkeypatch.setenv("K3DM_HERMES_INCIDENT_CAPTURE_ENABLED", "0")
    k3dm_hermes._run_cycle({}, now=1000.0, state_path=None)
    assert "capture" not in log and "advisory" not in log
    monkeypatch.setenv("K3DM_HERMES_INCIDENT_CAPTURE_ENABLED", "1")
    k3dm_hermes._run_cycle(state, now=3000.0, state_path=None)
    assert log.count("advisory") == 1
    monkeypatch.setenv("K3DM_HERMES_INCIDENT_CAPTURE_ENABLED", "0")
    assert len(list((tmp_path / "incidents").glob("cap-*"))) == before

    import pytest
    seen = []
    class StopCycle(Exception):
        pass
    def stop_cycle(*args, **kwargs):
        seen.append(kwargs)
        raise StopCycle
    monkeypatch.setattr(k3dm_hermes, "_refresh_index", lambda *_: None)
    monkeypatch.setattr(k3dm_hermes, "_run_cycle", stop_cycle)
    with pytest.raises(StopCycle):
        k3dm_hermes._poll_cycle({}, tmp_path / "poll-state", now=1000)
    assert "capture" not in seen[-1]

    seen.clear()
    monkeypatch.setattr(k3dm_hermes, "fetch_approvals", lambda *_: [{"action_id": "a", "nonce": "n",
                                                                        "approved_by": "u"}])
    monkeypatch.setattr(k3dm_hermes, "_keychain_secret", lambda *_: "token")
    monkeypatch.setattr(k3dm_hermes, "delete_approval", lambda *_: None)
    monkeypatch.setattr(k3dm_hermes.repairs, "approve", lambda *_: {"outcome": "executed"})
    with pytest.raises(StopCycle):
        k3dm_hermes._drain_approvals({"pending_repairs": {"a": {"name": "repair", "nonce": "n"}}},
                                     "relay", "url")
    assert seen == [{"capture": False}]

    seen.clear()
    monkeypatch.setattr(k3dm_hermes, "_load_state", lambda _path: {"pending_repairs": {}, "incident_nonce": "n"})
    monkeypatch.setattr(k3dm_hermes, "_save_state", lambda *_: None)
    monkeypatch.setattr(k3dm_hermes, "_usage", lambda: None)
    monkeypatch.setattr(sys, "argv", ["k3dm-hermes", "approve", "a"])
    with pytest.raises(StopCycle):
        k3dm_hermes.main()
    assert seen == [{"capture": False}]

    seen.clear()
    monkeypatch.setattr(k3dm_hermes, "_run_cycle", lambda *_args, **kwargs: seen.append(kwargs) or ([], None))
    k3dm_hermes.main()
    assert seen == [{"capture": False}, {"capture": False}]


def _stub_capture_run_cycle(monkeypatch, incident_capture, tmp_path):
    from hermes.records import record

    monkeypatch.setenv("K3DM_HERMES_INCIDENT_CAPTURE_ENABLED", "1")
    monkeypatch.setenv("K3DM_HERMES_INCIDENT_DIR", str(tmp_path / "incidents"))
    monkeypatch.setattr(k3dm_hermes, "_keychain_secret", lambda *_: "")
    for name in ("eso", "argocd", "values_branch", "node_pressure", "data_layer", "hostnet_drift",
                 "vault_seal", "superseded_jobs", "kine", "vectordb", "alert_delivery", "ci", "app_health",
                 "slack_app_config", "slack_relay_reachable"):
        monkeypatch.setattr(k3dm_hermes, name,
                            lambda *_args, _sensor=name, **_kwargs: record(_sensor, "healthy", "fixture"))
    monkeypatch.setattr(k3dm_hermes, "reachability", lambda *_args, **_kwargs: record(
        "reachability", "healthy", "fixture", data={"verdict": "single-service", "failed_hosts": [], "hosts": []}))
    monkeypatch.setattr(k3dm_hermes, "_capture_sources", lambda _record: [
        ("reachability", lambda: {"verdict": "single-service", "failed_hosts": [], "hosts": []}),
        *[(name, lambda: None) for name in ("tunnel_launchd", "tunnel_ready", "tunnel_log",
                                            "ssh_tunnel_log", "ssh_tunnel_vault_log")]])
    monkeypatch.setattr(k3dm_hermes.Correlator, "process", lambda *_args, **_kwargs: None)
    monkeypatch.setattr(k3dm_hermes.repairs, "propose", lambda *_args, **_kwargs: [])
    monkeypatch.setattr(k3dm_hermes.repairs, "auto_remediate_kine", lambda *_args, **_kwargs: None)
    return {}


@pytest.mark.parametrize("failure,expected", [
    ("advisory", "RuntimeError"),
    ("root", "RuntimeError"),
    ("save", "OSError"),
    ("import", "ModuleNotFoundError"),
])
def test_run_cycle_survives_capture_failure(monkeypatch, tmp_path, capsys, failure, expected):
    import sys
    import hermes
    from hermes import incident_capture

    state = _stub_capture_run_cycle(monkeypatch, incident_capture, tmp_path)
    state_file = tmp_path / "state.json"
    if failure == "advisory":
        def broken(*_args, **_kwargs):
            raise RuntimeError("private detail")
        monkeypatch.setattr(incident_capture, "capture_advisory", broken)
    elif failure == "root":
        monkeypatch.setattr(k3dm_hermes, "_CAPTURE_ROOT",
                            lambda: (_ for _ in ()).throw(RuntimeError("private detail")))
    elif failure == "save":
        def changed(*_args, **_kwargs):
            state["incident_capture"] = {"captures": 1}
            return "captured"
        monkeypatch.setattr(incident_capture, "capture_advisory", changed)
        monkeypatch.setattr(k3dm_hermes, "_save_state",
                            lambda *_args, **_kwargs: (_ for _ in ()).throw(OSError("private detail")))
    else:
        monkeypatch.setitem(sys.modules, "hermes.incident_capture", None)
        monkeypatch.delattr(hermes, "incident_capture")

    records, _event = k3dm_hermes._run_cycle(state, now=1000, state_path=state_file)
    assert records and any(item["sensor"] == "reachability" for item in records)
    captured = capsys.readouterr()
    assert captured.out == ""
    assert captured.err == f"[k3dm-hermes] incident capture skipped: {expected}\n"


def test_run_cycle_prints_nothing_when_capture_works(monkeypatch, tmp_path, capsys):
    from hermes import incident_capture

    state = _stub_capture_run_cycle(monkeypatch, incident_capture, tmp_path)
    records, _event = k3dm_hermes._run_cycle(state, now=1000, state_path=tmp_path / "state.json")
    assert records and any(item["sensor"] == "reachability" for item in records)
    captured = capsys.readouterr()
    assert "incident capture skipped" not in captured.err
    folders = list((tmp_path / "incidents").glob("cap-*/bundle.json"))
    assert len(folders) == 1


def test_incident_capture_subcommand_threshold_zero_and_no_side_effects(monkeypatch, tmp_path, capsys):
    import json
    from datetime import datetime, timezone
    from host_status import probes
    from hermes import incident_capture

    root = tmp_path / "incidents"
    state_file = tmp_path / "state.json"
    original_state = '{"sentinel":"untouched"}\n'
    state_file.write_text(original_state)
    monkeypatch.setenv("K3DM_HERMES_STATE", str(state_file))
    monkeypatch.setenv("K3DM_HERMES_INCIDENT_DIR", str(root))
    monkeypatch.setenv("K3DM_HERMES_INCIDENT_CAPTURE_ENABLED", "0")
    frozen = datetime(2026, 12, 12, 5, 30, tzinfo=timezone.utc)
    monkeypatch.setattr(k3dm_hermes, "_utcnow", lambda: frozen)
    responses = [json.dumps({"verdict": "edge-down", "hosts": []}),
                 json.dumps({"verdict": "ok", "hosts": []}),
                 json.dumps({"verdict": "ok", "hosts": []}),
                 json.dumps({"verdict": "ok", "hosts": []})]
    monkeypatch.setattr(k3dm_hermes, "_probe_run", lambda *_args: (2, responses.pop(0)))
    monkeypatch.setattr(probes, "_launchd", lambda _name: {
        "launchd_status": "not_loaded", "state": None, "pid": None, "last_exit_code": None})
    monkeypatch.setattr(probes, "_connector", lambda: ("zero", 200, 0))
    for name, filename in (("K3DM_HERMES_CAPTURE_TUNNEL_LOG", "tunnel.log"),
                           ("K3DM_HERMES_CAPTURE_SSH_LOG", "ssh.log"),
                           ("K3DM_HERMES_CAPTURE_SSH_VAULT_LOG", "vault.log")):
        monkeypatch.setenv(name, str(tmp_path / filename))
    monkeypatch.setattr(k3dm_hermes, "post_summary", lambda *_: pytest.fail("manual capture must not post"))
    monkeypatch.setattr(k3dm_hermes, "post_interactive", lambda *_: pytest.fail("manual capture must not post"))
    monkeypatch.setattr(sys, "argv", ["k3dm-hermes", "incident-capture"])

    assert k3dm_hermes.main() == 0
    first_out = capsys.readouterr()
    assert first_out.err == "" and len(first_out.out.splitlines()) == 1
    first = json.loads(first_out.out)
    assert set(first) == {"capture_id", "path", "summary"}
    assert first["capture_id"] == "cap-20261212T053000Z"
    assert first["path"] == str(root / first["capture_id"])
    first_bundle = json.loads((Path(first["path"]) / "bundle.json").read_text())
    assert first_bundle["trigger"] == {"sensor": "manual", "status": "degraded", "verdict": "edge-down"}
    assert state_file.read_text() == original_state

    assert k3dm_hermes.main() == 0
    second_out = capsys.readouterr()
    second = json.loads(second_out.out)
    assert second["capture_id"] == "cap-20261212T053000Z-2"
    second_bundle = json.loads((Path(second["path"]) / "bundle.json").read_text())
    assert second_bundle["trigger"]["status"] == "healthy"
    reach_source = next(row for row in second_bundle["sources"] if row["name"] == "reachability")
    assert reach_source["collection_result"] == "ok" and reach_source["data"]["verdict"] == "ok"
    assert state_file.read_text() == original_state

    assert k3dm_hermes.main() == 0
    third_out = capsys.readouterr()
    assert json.loads(third_out.out)["capture_id"] == "cap-20261212T053000Z-3"
    assert state_file.read_text() == original_state

    monkeypatch.setattr(incident_capture, "capture_once",
                        lambda *_args, **_kwargs: (_ for _ in ()).throw(RuntimeError("private detail")))
    assert k3dm_hermes.main() == 1
    failed = capsys.readouterr()
    assert failed.out == "" and failed.err == "RuntimeError\n"
    assert state_file.read_text() == original_state


def test_conftest_disables_incident_capture_by_default(tmp_path, monkeypatch):
    import os
    from hermes import incident_capture

    assert not incident_capture.enabled(os.environ)
    assert k3dm_hermes._CAPTURE_ROOT() == tmp_path / "incidents"
    for key, filename in (("K3DM_HERMES_CAPTURE_TUNNEL_LOG", "tunnel.log"),
                          ("K3DM_HERMES_CAPTURE_SSH_LOG", "ssh.log"),
                          ("K3DM_HERMES_CAPTURE_SSH_VAULT_LOG", "ssh-vault.log")):
        assert Path(os.environ[key]) == tmp_path / filename
    state = {}
    record = {"sensor": "reachability", "status": "degraded", "sampled_at": "2026-12-12T05:30:00Z",
              "data": {"verdict": "single-service", "failed_hosts": [], "hosts": []}}
    called = []
    assert incident_capture.capture_advisory([record], state, 1_800_000_000,
                                             lambda: called.append(True), k3dm_hermes._CAPTURE_ROOT(),
                                             os.environ, frozenset()) == "disabled"
    assert called == []

    monkeypatch.setenv("K3DM_HERMES_INCIDENT_CAPTURE_ENABLED", "1")
    sources = lambda: [("reachability", lambda: {"verdict": "single-service", "failed_hosts": [], "hosts": []}),
                       *[(name, lambda: None) for name in ("tunnel_launchd", "tunnel_ready", "tunnel_log",
                                                           "ssh_tunnel_log", "ssh_tunnel_vault_log")]]
    assert incident_capture.capture_advisory([record], {}, 1_800_000_000,
                                             lambda: called.append(True) or sources(),
                                             k3dm_hermes._CAPTURE_ROOT(), os.environ, frozenset()) == "captured"
    assert called == [True]

def test_node_pressure_and_data_layer_ignore_unrelated_webhook_failures():
    runner = lambda _command, _env: (0, nodes_payload())
    service_payload = health([{"name": "Frontend", "ok": False, "detail": "down"},
                              {"name": "Hub ESO ExternalSecrets", "ok": False, "detail": "unsynced"},
                              {"name": "Data layer", "ok": True, "detail": "4/4 ready"}])
    node_state, data_state = {}, {}
    assert [node_pressure(runner, node_state)["status"] for _ in range(3)] == ["healthy"] * 3
    assert [data_layer(webhook(service_payload), data_state, token="x")["status"] for _ in range(3)] == ["healthy"] * 3


def test_node_pressure_detects_pressure_and_not_ready_with_realistic_payloads():
    pressure_runner = lambda _command, _env: (0, nodes_payload(pressure="DiskPressure"))
    state = {}
    assert [node_pressure(pressure_runner, state)["status"] for _ in range(3)] == ["healthy", "healthy", "degraded"]
    assert "k3d-k3d-cluster/node-0 DiskPressure" in node_pressure(
        pressure_runner, {}, contexts=["k3d-k3d-cluster"])["evidence"]
    not_ready = node_pressure(lambda _command, _env: (0, nodes_payload(ready="False")), {},
                              contexts=["k3d-k3d-cluster"])
    assert "NotReady" in not_ready["evidence"]


def test_node_pressure_unreadable_contexts_are_partial_or_unknown():
    payload = nodes_payload()
    def runner(command, _env):
        return (0, payload) if command[2] == "k3d-k3d-cluster" else (1, "")
    partial = node_pressure(runner, {}, contexts=["k3d-k3d-cluster", "ubuntu-hostinger"])
    assert partial["status"] == "healthy"
    assert partial["data"]["unreadable"] == ["ubuntu-hostinger"]
    unknown = node_pressure(lambda _command, _env: (1, ""), {},
                           contexts=["k3d-k3d-cluster", "ubuntu-hostinger"])
    assert unknown["status"] == "unknown"


def test_data_layer_narrow_tri_state_and_failure_contracts():
    bad = health([{"name": "Data layer", "ok": False, "detail": "1 not ready"}])
    state = {}
    assert [data_layer(webhook(bad), state, token="x")["status"] for _ in range(3)] == ["healthy", "healthy", "degraded"]
    assert data_layer(webhook(health([{"name": "Data layer", "ok": None, "detail": "not deployed"}])), {}, token="x")["status"] == "healthy"
    assert data_layer(webhook(health([{"name": "Frontend", "ok": True}])), {}, token="x")["status"] == "unknown"
    assert data_layer(lambda *_: (_ for _ in ()).throw(TimeoutError()), {}, token="x")["status"] == "unknown"


def test_data_layer_unknown_evidence_names_each_cause():
    cases = [
        (data_layer(lambda *_: {}, {}, token=""), "credential unavailable: k3dm-webhook-token"),
        (data_layer(webhook(health([])), {}, token="x"), "data layer status source unavailable: webhook returned no service checks"),
        (data_layer(webhook(health([{"name": "Frontend", "ok": None}])), {}, token="x"),
         "data layer status source unavailable: all webhook checks ungraded"),
        (data_layer(webhook(health([{"name": "Frontend", "ok": True}])), {}, token="x"),
         "data layer check absent from webhook payload"),
        (data_layer(webhook(health([{"name": "Frontend", "ok": True},
                                    {"name": "Data layer", "ok": None, "detail": "payload pending"}])), {}, token="x"),
         "data layer ungraded: payload pending"),
        (data_layer(lambda *_: (_ for _ in ()).throw(TimeoutError()), {}, token="x"),
         "data layer status source unavailable: TimeoutError"),
    ]
    assert all(item["status"] == "unknown" for item, _ in cases)
    assert [item["evidence"] for item, _ in cases] == [evidence for _, evidence in cases]


def test_data_layer_unknown_evidence_is_pairwise_distinct():
    records = [
        data_layer(lambda *_: {}, {}, token=""),
        data_layer(webhook(health([])), {}, token="x"),
        data_layer(webhook(health([{"name": "Frontend", "ok": None}])), {}, token="x"),
        data_layer(webhook(health([{"name": "Frontend", "ok": True}])), {}, token="x"),
        data_layer(webhook(health([{"name": "Frontend", "ok": True},
                                   {"name": "Data layer", "ok": None, "detail": "payload pending"}])), {}, token="x"),
        data_layer(lambda *_: (_ for _ in ()).throw(TimeoutError()), {}, token="x"),
    ]
    assert all(item["status"] == "unknown" for item in records)
    assert {item["evidence"] for item in records} == {
        "credential unavailable: k3dm-webhook-token",
        "data layer status source unavailable: webhook returned no service checks",
        "data layer status source unavailable: all webhook checks ungraded",
        "data layer check absent from webhook payload",
        "data layer ungraded: payload pending",
        "data layer status source unavailable: TimeoutError",
    }


def test_data_layer_exception_evidence_does_not_include_exception_message():
    def failing_fetch(*_args):
        raise RuntimeError("Bearer synthetic0token")

    result = data_layer(failing_fetch, {}, token="x")
    assert result["status"] == "unknown"
    assert result["evidence"] == "data layer status source unavailable: RuntimeError"
    assert "Bearer synthetic0token" not in result["evidence"]


def test_hostnet_drift_healthy_degraded_after_two_cycles_and_unknown_on_failure():
    payload = json.dumps({"drifted": [{"namespace": "monitoring", "pod": "node-exporter",
                                        "owner_kind": "DaemonSet"}]})
    state = {}
    runner = lambda *_: (0, payload)
    assert hostnet_drift(runner, state)["status"] == "healthy"
    degraded = hostnet_drift(runner, state)
    assert degraded["status"] == "degraded"
    assert "monitoring/node-exporter" in degraded["evidence"]
    assert hostnet_drift(lambda *_: (1, ""), {})["status"] == "unknown"


def _vault_payload(labels):
    return json.dumps({"items": [{"metadata": {"name": "vault-0", "labels": labels}}]})


def test_vault_seal_unsealed_is_healthy():
    result = vault_seal(lambda *_: (0, _vault_payload({"vault-sealed": "false",
        "vault-initialized": "true", "vault-active": "true"})), {})
    assert result["status"] == "healthy" and result["evidence"] == "unsealed: 1 pod(s)"


def test_vault_seal_sealed_degrades_on_second_cycle():
    state = {}
    run = lambda *_: (0, _vault_payload({"vault-sealed": "true", "vault-initialized": "true",
                                          "vault-active": "true"}))
    assert vault_seal(run, state)["status"] == "healthy"
    second = vault_seal(run, state)
    assert second["status"] == "degraded" and second["evidence"] == "sealed: vault-0"


def test_vault_seal_no_pods_is_unknown():
    assert vault_seal(lambda *_: (0, '{"items":[]}'), {})["status"] == "unknown"


def test_vault_seal_missing_label_is_unknown():
    result = vault_seal(lambda *_: (0, _vault_payload({"vault-initialized": "true",
                                                       "vault-active": "true"})), {})
    assert result["status"] == "unknown"


def test_vault_seal_unexpected_label_value_is_unknown():
    for value in ("True", "", "yes"):
        assert vault_seal(lambda *_: (0, _vault_payload({"vault-sealed": value})), {})["status"] == "unknown"
    assert vault_seal(lambda *_: (0, _vault_payload({"vault-sealed": "false"})), {})["status"] == "healthy"


def test_vault_seal_kubectl_error_is_unknown():
    assert vault_seal(lambda *_: (1, ""), {})["status"] == "unknown"


def test_vault_seal_argv_is_read_only():
    calls = []
    runner = lambda argv, _env: calls.append(argv) or (0, _vault_payload({
        "vault-sealed": "false", "vault-initialized": "true", "vault-active": "true"}))
    vault_seal(runner, {}, context="ctx")
    assert calls == [["kubectl", "--context", "ctx", "-n", "secrets", "get", "pods", "-l",
                      "app.kubernetes.io/name=vault,component=server", "-o", "json",
                      "--request-timeout=10s"]]


def test_vault_seal_data_is_boolean():
    result = vault_seal(lambda *_: (0, _vault_payload({"vault-sealed": "false",
        "vault-initialized": "true", "vault-active": "true"})), {})
    assert result["data"]["pods"][0] == {"name": "vault-0", "sealed": False,
        "initialized": True, "active": True}


def test_vault_seal_no_repair_can_unseal():
    for entry in repairs.REPAIRS.values():
        source = inspect.getsource(entry["build_command"]).lower()
        assert "unseal" not in source and "vault operator" not in source
    readers = [key for key, entry in repairs.REPAIRS.items() if "vault_seal" in entry["reads"]]
    assert readers == ["r7"]


def test_vault_seal_run_cycle_includes_record(monkeypatch):
    names = ("eso", "argocd", "values_branch", "reachability", "node_pressure", "data_layer",
             "hostnet_drift", "vault_seal", "superseded_jobs", "kine", "vectordb", "alert_delivery",
             "slack_app_config", "slack_relay_reachable", "ci", "app_health")
    for name in names:
        monkeypatch.setattr(k3dm_hermes, name, lambda *a, __name=name, **kw: {
            "sensor": __name, "status": "healthy", "evidence": "ok", "data": {}})
    monkeypatch.setattr(k3dm_hermes, "_keychain_secret", lambda *_: "")
    monkeypatch.setattr(k3dm_hermes, "_save_state", lambda *_: None)
    records, _event = k3dm_hermes._run_cycle({})
    assert any(item["sensor"] == "vault_seal" for item in records)


def test_root_cause_vault_sealed_leads_and_skips_llm():
    calls, corr = [], Correlator(correlation_window=1)
    records = [sensor("vault_seal", "degraded"), sensor("eso", "degraded"), sensor("argocd", "degraded")]
    event = corr.process(records, {}, lambda *args: calls.append(args) or "rewritten")
    assert event["text"].startswith("Root cause: Vault sealed") and calls == []


def test_root_cause_names_only_contributing_sensors():
    vault = sensor("vault_seal", "degraded")
    eso = sensor("eso", "degraded")
    argocd = sensor("argocd", "degraded")
    text = Correlator(correlation_window=1).process([vault, eso], {})["text"]
    assert "ESO failures listed below follow from it." in text
    assert "ArgoCD" not in text
    text = Correlator(correlation_window=1).process([vault, eso, argocd], {})["text"]
    assert "ESO and ArgoCD failures" in text
    text = Correlator._template([vault], ["vault_seal"], "incident")
    assert "failures listed below" not in text
    text = Correlator._template([vault, eso, argocd, sensor("ci", "degraded")],
                                ["eso", "argocd", "ci", "vault_seal"], "incident")
    assert "ESO, ArgoCD and ci failures" in text


def test_root_cause_absent_when_vault_healthy():
    calls, corr = [], Correlator(correlation_window=1)
    records = [sensor("vault_seal", "healthy"), sensor("eso", "degraded"), sensor("argocd", "degraded")]
    corr.process(records, {}, lambda *args: calls.append(args) or "rewritten")
    assert calls and "Root cause" not in calls[0][0]


def _cycle_with_stubs(monkeypatch, state, event):
    names = ("eso", "argocd", "values_branch", "reachability", "node_pressure", "data_layer",
             "hostnet_drift", "vault_seal", "superseded_jobs", "kine", "vectordb", "alert_delivery",
             "slack_app_config", "slack_relay_reachable", "ci", "app_health")
    for name in names:
        monkeypatch.setattr(k3dm_hermes, name, lambda *a, __name=name, **kw: {
            "sensor": __name, "status": "healthy", "evidence": "ok", "data": {}})
    monkeypatch.setattr(k3dm_hermes, "_keychain_secret", lambda *_: "")
    monkeypatch.setattr(k3dm_hermes, "_save_state", lambda *_: None)
    monkeypatch.setattr(k3dm_hermes.Correlator, "process", lambda *_: event)


# agent-audit: allow assert-removed two withdrawal tests retired by the repair offers fix, child B
def test_resolved_without_pending_keeps_text(monkeypatch):
    state = {"pending_repairs": {}}
    _cycle_with_stubs(monkeypatch, state, {"kind": "resolved", "sensors": [], "text": "today's text"})
    _, event = k3dm_hermes._run_cycle(state, withdraw_on_resolve=True)
    assert event["text"].startswith("today's text")


def test_resolved_keeps_pending_on_approval_resample(monkeypatch):
    proposal = {"action_id": "r7-12345678", "name": "Restore", "expires_at": "2099-01-01T00:00:00Z"}
    state = {"pending_repairs": {proposal["action_id"]: proposal}}
    _cycle_with_stubs(monkeypatch, state, {"kind": "resolved", "sensors": [], "text": "resolved"})
    monkeypatch.setattr(k3dm_hermes.repairs, "propose", lambda *_: [])
    k3dm_hermes._run_cycle(state)
    assert state["pending_repairs"].get(proposal["action_id"]) == proposal


def test_run_cycle_adds_independent_webhook_answer_data_before_approval_return(monkeypatch):
    _cycle_with_stubs(monkeypatch, {}, None)
    monkeypatch.setattr(k3dm_hermes, "data_layer", lambda *_a, **_k: {
        "sensor": "data_layer", "status": "unknown", "evidence": "unavailable", "data": {"kept": 2}})
    monkeypatch.setattr(k3dm_hermes, "_webhook_answers", lambda host: host == "127.0.0.1:9")
    original = {"kept": 1}
    monkeypatch.setattr(k3dm_hermes, "eso", lambda *_a, **_k: {
        "sensor": "eso", "status": "unknown", "evidence": "unavailable", "data": original})
    records, _ = k3dm_hermes._run_cycle({}, withdraw_on_resolve=False, capture=False)
    eso_record = next(item for item in records if item["sensor"] == "eso")
    layer_record = next(item for item in records if item["sensor"] == "data_layer")
    assert original == {"kept": 1}
    assert eso_record["data"] == {"kept": 1, "webhook_answers": True}
    assert layer_record["data"] == {"kept": 2, "webhook_answers": True}
    assert eso_record["data"] is not layer_record["data"]


def test_real_approval_sample_keeps_false_webhook_answer_reading(monkeypatch):
    _cycle_with_stubs(monkeypatch, {}, None)
    for sensor in ("eso", "data_layer"):
        monkeypatch.setattr(k3dm_hermes, sensor, lambda *_a, __sensor=sensor, **_k: {
            "sensor": __sensor, "status": "unknown", "evidence": "source unavailable", "data": {}})
    monkeypatch.setattr(k3dm_hermes, "_webhook_answers", lambda _host: False)
    current = {}
    sampled = k3dm_hermes._sample(current)
    assert all(item["data"]["webhook_answers"] is False
               for item in sampled if item["sensor"] in ("eso", "data_layer"))
    k3dm_hermes.repairs.propose(sampled, current)
    offer = k3dm_hermes.repairs.propose(sampled, current)[0]
    monkeypatch.setattr(k3dm_hermes.repairs, "_webhook_agent_present", lambda: True)
    approved_sample = k3dm_hermes._sample(current)
    result = k3dm_hermes.repairs.approve(offer["action_id"], current, approved_sample,
                                         lambda *_args: (0, "done"))
    assert result["outcome"] == "executed"


@pytest.mark.parametrize("status", [200, 401, 404])
def test_webhook_root_any_http_status_counts_as_answer(status):
    from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
    import threading
    seen = []

    class Handler(BaseHTTPRequestHandler):
        def do_GET(self):
            seen.append((self.path, self.headers.get("Authorization")))
            self.send_response(status)
            self.end_headers()

        def log_message(self, *_args):
            pass

    server = ThreadingHTTPServer(("127.0.0.1", 0), Handler)
    assert server.server_address[0] == "127.0.0.1", "test server must bind loopback only"
    thread = threading.Thread(target=server.serve_forever, daemon=True)
    thread.start()
    try:
        assert k3dm_hermes._webhook_answers(f"127.0.0.1:{server.server_port}", timeout=0.5)
        assert seen == [("/", None)]
    finally:
        server.shutdown()
        server.server_close()
        thread.join()


def test_webhook_root_closed_and_silent_endpoints_are_not_answers():
    from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
    import socket
    import threading

    sock = socket.socket()
    sock.bind(("127.0.0.1", 0))
    address = sock.getsockname()
    assert address[0] == "127.0.0.1", "closed-port fixture must target loopback only"
    port = address[1]
    sock.close()
    assert not k3dm_hermes._webhook_answers(f"127.0.0.1:{port}", timeout=0.2)

    class SilentHandler(BaseHTTPRequestHandler):
        def do_GET(self):
            threading.Event().wait(4)

        def log_message(self, *_args):
            pass

    server = ThreadingHTTPServer(("127.0.0.1", 0), SilentHandler)
    assert server.server_address[0] == "127.0.0.1", "silent test server must bind loopback only"
    thread = threading.Thread(target=server.serve_forever, daemon=True)
    thread.start()
    started = time.monotonic()
    try:
        assert not k3dm_hermes._webhook_answers(f"127.0.0.1:{server.server_port}", timeout=0.1)
        assert time.monotonic() - started < 2
    finally:
        server.shutdown()
        server.server_close()
        thread.join()


@pytest.mark.parametrize("statuses", [("unknown", "healthy"), ("healthy", "healthy")])
def test_run_cycle_does_not_probe_unless_both_webhook_sensors_unknown(monkeypatch, statuses):
    _cycle_with_stubs(monkeypatch, {}, None)
    for sensor, status in zip(("eso", "data_layer"), statuses):
        monkeypatch.setattr(k3dm_hermes, sensor, lambda *_a, __sensor=sensor, __status=status, **_k: {
            "sensor": __sensor, "status": __status, "evidence": "fixture", "data": {}})
    calls = []
    monkeypatch.setattr(k3dm_hermes, "_webhook_answers", lambda *_a: calls.append(True))
    records, _ = k3dm_hermes._run_cycle({}, withdraw_on_resolve=False, capture=False)
    assert not calls
    assert all("webhook_answers" not in item["data"] for item in records if item["sensor"] in ("eso", "data_layer"))


def test_recommended_line_on_text_card(monkeypatch):
    proposal = {"action_id": "r2-12345678", "name": "repair", "command": "run", "approve_when": "condition",
                "if_ignored": "still broken"}
    state = {}
    _cycle_with_stubs(monkeypatch, state, {"kind": "incident", "sensors": ["eso"], "text": "incident"})
    monkeypatch.setattr(k3dm_hermes.repairs, "propose", lambda *_: [proposal])
    _, event = k3dm_hermes._run_cycle(state, withdraw_on_resolve=True)
    text = k3dm_hermes._offer_lines([proposal])
    assert "Recommended: Approve — condition" in text and "If you do nothing: still broken" in text


def test_kine_log_signals_ignores_compact_rev_key_in_slow_sql():
    """A stalled hub emits Slow SQL lines that embed compact_rev_key.

    Regression guard for the 2026-09-11 blind spot: a bare "compact" substring
    test reported compaction_recent=True during a total compaction outage,
    making the stall branch of the kine sensor unreachable.
    """
    stalled = (
        'time="..." level=info msg="Slow SQL (total time: 2.37s): SELECT '
        "( SELECT MAX(crkv.prev_revision) FROM kine AS crkv WHERE "
        "crkv.name = 'compact_rev_key'), kv.id FROM kine AS kv\"\n"
    ) * 3
    signals = kine_log_signals(stalled)
    assert signals["slow_sql_count"] == 3
    assert signals["compaction_recent"] is False
    assert signals["compaction_failed"] is False

    progressing = stalled + (
        'time="..." level=info msg="COMPACT deleted 467 rows from 1000 '
        'revisions in 3.49s - compacted to 1000/91537"\n'
    )
    assert kine_log_signals(progressing)["compaction_recent"] is True

    failing = stalled + (
        'time="..." level=error msg="Compact failed: failed to record compact '
        'revision: sql: transaction has already been committed or rolled back"\n'
    )
    assert kine_log_signals(failing)["compaction_failed"] is True


def test_kine_log_signals_keeps_only_the_last_case_sensitive_compaction_timestamp():
    text = (
        '2026-10-11T10:00:00.000000000Z time="..." level=info msg="COMPACT deleted 1 rows"\n'
        '2026-10-11T10:05:00.000000000Z time="..." level=info msg="COMPACT deleted 2 rows"\n'
        '2026-10-11T10:06:00.000000000Z time="..." level=info msg="compact deleted 3 rows"\n'
    )
    assert kine_log_signals(text)["last_compaction_ts"] == datetime(
        2026, 10, 11, 10, 5, tzinfo=timezone.utc).timestamp()


def test_kine_human_bytes_uses_binary_units():
    assert _human_bytes(2043133952) == "1.9 GiB"
    assert _human_bytes(554 * 1024 * 1024) == "554.0 MiB"
    assert _human_bytes(512) == "512 B"
    assert _human_bytes(1023) == "1023 B"
    assert _human_bytes(1024) == "1.0 KiB"


def test_kine_human_age_uses_compact_units():
    assert _human_age(240) == "4m"
    assert _human_age(3600) == "1h 0m"
    assert _human_age(726883) == "8d 9h"
    assert _human_age(59) == "<1m"
    assert _human_age(60) == "1m"
    assert _human_age(86399) == "23h 59m"
    assert _human_age(86400) == "1d 0h"


def test_kine_quiet_stalled_loop_degrades_without_slow_sql_after_debounce(monkeypatch):
    now = datetime(2026, 10, 11, 12, tzinfo=timezone.utc).timestamp()
    monkeypatch.setattr("hermes.sensors.time.time", lambda: now)
    payload = json.dumps({"available": True, "state_db_bytes": 554 * 1024 * 1024,
                          "slow_sql_count": 0, "compaction_recent": False,
                          "compaction_failed": False,
                          "last_compaction_ts": now - 3600,
                          "stale_acg_registration": False})
    state = {}
    assert [kine(lambda *_: (0, payload), state)["status"] for _ in range(3)] == [
        "healthy", "healthy", "degraded"]
    # agent-audit: allow assert-removed last_compaction_age=3600s evidence replaced by
    # the readable format (docs/bugs/2026-10-11-hermes-kine-evidence-not-human-readable.md)
    evidence = kine(lambda *_: (0, payload), state)["evidence"]
    assert evidence.startswith("last compaction 1h 0m ago;")
    assert "state.db 554.0 MiB" in evidence
    assert "state_db_bytes" not in evidence


def test_kine_recent_compaction_with_slow_sql_is_healthy(monkeypatch):
    now = datetime(2026, 10, 11, 12, tzinfo=timezone.utc).timestamp()
    monkeypatch.setattr("hermes.sensors.time.time", lambda: now)
    payload = json.dumps({"available": True, "state_db_bytes": 554 * 1024 * 1024,
                          "slow_sql_count": 3, "compaction_recent": False,
                          "compaction_failed": False,
                          "last_compaction_ts": now - 240,
                          "stale_acg_registration": False})
    assert kine(lambda *_: (0, payload), {})["status"] == "healthy"


def test_kine_old_probe_without_compaction_timestamp_keeps_existing_behavior():
    payload = json.dumps({"available": True, "state_db_bytes": 554 * 1024 * 1024,
                          "slow_sql_count": 0, "compaction_recent": False,
                          "compaction_failed": False, "stale_acg_registration": False})
    assert kine(lambda *_: (0, payload), {})["status"] == "healthy"


def test_kine_degraded_evidence_reports_compaction_failure():
    payload = json.dumps({"available": True, "state_db_bytes": 554 * 1024 * 1024,
                          "slow_sql_count": 133, "compaction_recent": False,
                          "compaction_failed": True, "stale_acg_registration": False})
    state = {}
    result = [kine(lambda *_: (0, payload), state) for _ in range(3)][-1]
    assert result["status"] == "degraded"
    assert "compaction failed: yes" in result["evidence"]


def test_kine_healthy_evidence_is_human_readable_and_data_stays_raw(monkeypatch):
    now = datetime(2026, 10, 11, 12, tzinfo=timezone.utc).timestamp()
    monkeypatch.setattr("hermes.sensors.time.time", lambda: now)
    payload = json.dumps({"available": True, "state_db_bytes": 2043133952,
                          "slow_sql_count": 0, "compaction_recent": True,
                          "compaction_failed": False, "last_compaction_ts": now - 240,
                          "stale_acg_registration": False})
    result = kine(lambda *_: (0, payload), {})
    assert "GiB" in result["evidence"] or "MiB" in result["evidence"]
    assert not re.search(r"\d{7,}", result["evidence"])
    assert result["data"]["state_db_bytes"] == 2043133952


def test_datastore_probe_persists_history_and_falls_back_to_container_start(monkeypatch):
    class Result:
        def __init__(self, stdout="", returncode=0):
            self.stdout = stdout
            self.stderr = ""
            self.returncode = returncode

    def fake_run(command, **_kwargs):
        if command[:2] == ["docker", "exec"]:
            return Result("2048\n")
        if command[:3] == ["docker", "logs", "--since"] and "--timestamps" in command:
            return Result("2026-10-11T10:05:00.000000000Z msg=\"COMPACT deleted 2 rows\"\n")
        if command[:2] == ["docker", "logs"]:
            return Result("")
        if command[:2] == ["docker", "inspect"]:
            return Result("2026-10-11T09:00:00.000000000Z\n")
        return Result('{"items": []}')

    monkeypatch.setattr(k3dm_hermes.subprocess, "run", fake_run)
    code, output = k3dm_hermes._datastore_run([], {})
    payload = json.loads(output)
    assert code == 0
    assert payload["last_compaction_ts"] == datetime(
        2026, 10, 11, 10, 5, tzinfo=timezone.utc).timestamp()
    assert payload["container_started_ts"] == datetime(
        2026, 10, 11, 9, tzinfo=timezone.utc).timestamp()


def test_datastore_probe_uses_stored_timestamp_when_history_is_empty(monkeypatch):
    class Result:
        def __init__(self, stdout="", returncode=0):
            self.stdout = stdout
            self.stderr = ""
            self.returncode = returncode

    def fake_run(command, **_kwargs):
        if command[:2] == ["docker", "exec"]:
            return Result("2048\n")
        if command[:2] == ["docker", "logs"]:
            return Result("")
        if command[:2] == ["docker", "inspect"]:
            return Result("2026-10-11T09:00:00Z\n")
        return Result('{"items": []}')

    monkeypatch.setattr(k3dm_hermes.subprocess, "run", fake_run)
    stored = datetime(2026, 10, 11, 9, 30, tzinfo=timezone.utc).timestamp()
    code, output = k3dm_hermes._datastore_run([], {"kine_last_compaction_ts": stored})
    payload = json.loads(output)
    assert code == 0
    assert payload["last_compaction_ts"] == stored

    code, output = k3dm_hermes._datastore_run([], {"kine_last_compaction_ts": 123.0})
    assert json.loads(output)["last_compaction_ts"] == datetime(
        2026, 10, 11, 9, tzinfo=timezone.utc).timestamp()


def test_kine_metrics_use_dedicated_put_endpoint_and_skip_unavailable(monkeypatch):
    requests = []

    class Response:
        def close(self):
            pass

    monkeypatch.setattr(k3dm_hermes.urllib.request, "urlopen",
                        lambda request, **_kwargs: requests.append(request) or Response())
    monkeypatch.setenv("K3DM_KINE_PUSHGATEWAY_URL", "http://example.invalid:1234")
    k3dm_hermes._push_kine_metrics({"data": {"last_compaction_ts": 10,
                                                "state_db_bytes": 2048}})
    assert requests[0].method == "PUT"
    assert requests[0].full_url == "http://example.invalid:1234/metrics/job/k3dm-hub-kine"
    assert "k3dm_hub_kine_state_db_bytes 2048" in requests[0].data.decode()
    k3dm_hermes._push_kine_metrics({"status": "unknown"})
    assert len(requests) == 1


def test_public_endpoint_metrics_body_and_unknown_record(monkeypatch):
    from http.server import BaseHTTPRequestHandler, HTTPServer
    import threading
    seen = []

    class Handler(BaseHTTPRequestHandler):
        def do_PUT(self):
            body = self.rfile.read(int(self.headers["Content-Length"]))
            seen.append((self.command, self.path, body.decode()))
            self.send_response(202)
            self.end_headers()
        def log_message(self, *_args):
            pass

    server = HTTPServer(("127.0.0.1", 0), Handler)
    assert server.server_address[0] == "127.0.0.1", "test server must bind loopback"
    thread = threading.Thread(target=server.serve_forever, daemon=True)
    thread.start()
    try:
        monkeypatch.setattr(k3dm_hermes, "configured_hosts", lambda: frozenset({"listed.example.test"}))
        monkeypatch.setattr(k3dm_hermes.time, "time", lambda: 1234)
        monkeypatch.setenv("K3DM_VECTORDB_PUSHGATEWAY_URL", f"http://127.0.0.1:{server.server_port}/root")
        rec = {"status": "healthy", "data": {"hosts": [
            {"host": "listed.example.test", "answer": "login"},
            {"host": "unlisted.example.test", "answer": "page"},
            {"host": "listed.example.test", "answer": "unknown"}]}}
        k3dm_hermes._push_public_endpoints(rec)
        assert seen == [("PUT", "/root/metrics/job/k3dm-public-endpoints",
                        'k3dm_public_endpoint_answer{host="listed.example.test",answer="login"} 1\n'
                        'k3dm_public_endpoint_last_check_timestamp_seconds 1234\n')]
        k3dm_hermes._push_public_endpoints({"status": "unknown", "data": rec["data"]})
        k3dm_hermes._push_public_endpoints(None)
        k3dm_hermes._push_public_endpoints("not a record")
        assert len(seen) == 1
    finally:
        server.shutdown()
        server.server_close()
        thread.join(timeout=5)


def test_public_endpoint_push_failure_does_not_fail_the_poll(monkeypatch, capsys):
    monkeypatch.setattr(k3dm_hermes, "configured_hosts", lambda: frozenset({"listed.example.test"}))
    monkeypatch.setattr(k3dm_hermes.time, "time", lambda: 1234)
    monkeypatch.setenv("K3DM_VECTORDB_PUSHGATEWAY_URL", "http://127.0.0.1:9")
    monkeypatch.setattr(k3dm_hermes.urllib.request, "urlopen",
                        lambda *_a, **_k: (_ for _ in ()).throw(OSError("refused")))
    k3dm_hermes._push_public_endpoints({"status": "healthy", "data": {"hosts": "bad"}})
    assert "non-fatal" in capsys.readouterr().err
    monkeypatch.setattr(k3dm_hermes, "configured_hosts",
                        lambda: (_ for _ in ()).throw(RuntimeError("config unavailable")))
    k3dm_hermes._push_public_endpoints({"status": "healthy", "data": {"hosts": []}})
    assert "non-fatal" in capsys.readouterr().err


def test_public_endpoint_push_refusal_does_not_fail_poll_cycle(monkeypatch, tmp_path, capsys):
    from hermes import audit
    from hermes import docs_drift
    # Explicit local refused endpoint; the real poll cycle calls the real push function.
    monkeypatch.setenv("K3DM_VECTORDB_PUSHGATEWAY_URL", "http://127.0.0.1:9")
    reach = {"sensor": "reachability", "status": "healthy", "evidence": "healthy",
             "data": {"verdict": "ok", "hosts": "malformed"}}
    monkeypatch.setattr(k3dm_hermes, "_refresh_index", lambda *_: None)
    monkeypatch.setattr(k3dm_hermes, "_status_due", lambda *_: False)
    monkeypatch.setattr(k3dm_hermes, "_run_cycle", lambda *_a, **_k: ([reach], None))
    monkeypatch.setattr(k3dm_hermes, "_keychain_secret", lambda *_: "")
    monkeypatch.setattr(k3dm_hermes, "_drain_approvals", lambda *_: {})
    monkeypatch.setattr(k3dm_hermes, "token_expiry_advisory", lambda *_a, **_k: None)
    monkeypatch.setattr(audit, "monthly_audit_advisory", lambda *_a, **_k: None)
    monkeypatch.setattr(docs_drift, "weekly_docs_drift_advisory", lambda *_a, **_k: "quiet")
    monkeypatch.setattr(k3dm_hermes.pager, "health_events", lambda *_: [])
    monkeypatch.setattr(k3dm_hermes.pager, "security_events", lambda *_: [])
    monkeypatch.setattr(k3dm_hermes.pager, "job_events", lambda *_: [])
    monkeypatch.setattr(k3dm_hermes, "_page", lambda *_: None)
    monkeypatch.setattr(k3dm_hermes, "_publish_status", lambda *_: True)
    monkeypatch.setattr(k3dm_hermes, "_push_kine_metrics", lambda *_: None)
    monkeypatch.setattr(k3dm_hermes, "_publish_health_metrics", lambda *_: None)
    monkeypatch.setattr(k3dm_hermes, "_publish_disk_metrics", lambda: None)
    monkeypatch.setattr(k3dm_hermes, "_publish_orbstack_metrics", lambda *_: None)
    monkeypatch.setattr(k3dm_hermes, "_orbstack_notice", lambda *_: None)
    monkeypatch.setattr(k3dm_hermes, "_publish_cni_ipam_metrics", lambda: None)
    monkeypatch.setattr(k3dm_hermes, "_publish_pr_checks", lambda: None)
    monkeypatch.setattr(k3dm_hermes, "_publish_inventory", lambda *_: None)
    monkeypatch.setattr(k3dm_hermes, "_schedule_e2e", lambda *_: None)
    monkeypatch.setattr(k3dm_hermes, "_save_state", lambda *_: None)
    monkeypatch.setattr(k3dm_hermes, "_write_heartbeat_marker", lambda *_: None)
    monkeypatch.setattr(k3dm_hermes, "_file_app_health_bugs", lambda *_: None)
    monkeypatch.setattr(k3dm_hermes, "_drain_approvals", lambda *_: {})
    assert k3dm_hermes._poll_cycle({}, tmp_path / "state.json", now=1000) == 0
    assert "non-fatal" in capsys.readouterr().err

    monkeypatch.setattr(k3dm_hermes, "configured_hosts",
                        lambda: (_ for _ in ()).throw(RuntimeError("config unavailable")))
    assert k3dm_hermes._poll_cycle({}, tmp_path / "state-config.json", now=1001) == 0
    assert "non-fatal" in capsys.readouterr().err

    monkeypatch.setattr(k3dm_hermes, "configured_hosts", lambda: frozenset())
    assert k3dm_hermes._poll_cycle({}, tmp_path / "state-hosts.json", now=1002) == 0
    assert "non-fatal" in capsys.readouterr().err

def test_stale_acg_registration_decodes_base64_secret_data():
    def secret(server):
        return {"metadata": {"name": "cluster-x"},
                "data": {"server": base64.b64encode(server.encode()).decode()}}
    assert "host.k3d.internal" not in json.dumps(secret("https://host.k3d.internal:6443"))
    hostinger = secret("https://host.k3d.internal:6443")
    hostinger["metadata"]["labels"] = {"k3d-manager/provider": "k3s-hostinger"}
    assert stale_acg_registration([hostinger]) is False
    assert stale_acg_registration([secret("https://host.k3d.internal:6443")]) is True
    assert stale_acg_registration([secret("https://kubernetes.default.svc")]) is False
    assert stale_acg_registration([{"data": {"server": "not base64!"}}]) is False
    assert stale_acg_registration([{"stringData": {"server": "https://host.k3d.internal:6443"}}]) is True
    assert stale_acg_registration([]) is False


def test_kine_degrades_on_reported_compaction_failure_below_size_threshold():
    failing = json.dumps({"available": True, "state_db_bytes": 554 * 1024 * 1024,
                          "slow_sql_count": 133, "compaction_recent": False,
                          "compaction_failed": True, "stale_acg_registration": False})
    state = {}
    assert [kine(lambda *_: (0, failing), state)["status"]
            for _ in range(3)] == ["healthy", "healthy", "degraded"]


def test_kine_degraded_only_for_stalled_compaction_or_size_and_never_writes():
    healthy = json.dumps({"available": True, "state_db_bytes": 1024,
                          "slow_sql_count": 0, "compaction_recent": True,
                          "stale_acg_registration": False})
    bad = json.dumps({"available": True, "state_db_bytes": 9 * 1024 * 1024 * 1024,
                      "slow_sql_count": 2, "compaction_recent": False,
                      "stale_acg_registration": True})
    assert kine(lambda *_: (0, healthy), {})["status"] == "healthy"
    state = {}
    assert [kine(lambda *_: (0, bad), state)["status"] for _ in range(3)] == ["healthy", "healthy", "degraded"]
    assert kine(lambda *_: (1, ""), {})["status"] == "unknown"


def test_ci_healthy_degraded_unknown_and_debounce():
    now = datetime(2026, 9, 5, tzinfo=timezone.utc)
    def source(conclusion="success", status="completed", checks=None):
        def fetch(url, _headers):
            if "actions/runs" in url:
                return {"workflow_runs": [{"head_sha": "abc", "id": 123,
                                            "html_url": "https://github.com/wilddog64/k3d-manager/actions/runs/123"}]}
            return {"check_runs": checks if checks is not None else
                    [{"name": "test", "conclusion": conclusion, "status": status,
                      "started_at": "2026-09-05T00:00:00Z"}]}
        return fetch
    healthy = ci(source(), {}, token="x", now=now)
    assert_normalized(healthy, "ci")
    assert healthy["status"] == "healthy"
    state = {}
    failed = [ci(source("failure"), state, token="x", now=now) for _ in range(2)]
    assert [item["status"] for item in failed] == ["healthy", "degraded"]
    assert failed[-1]["data"]["run_url"].endswith("/actions/runs/123")
    assert ci(lambda *_: (_ for _ in ()).throw(RuntimeError()), {}, token="x", now=now)["status"] == "unknown"
    assert ci(source(), {}, token="", now=now)["status"] == "unknown"
    stuck_now = datetime(2026, 9, 5, 2, tzinfo=timezone.utc)
    assert ci(source("success", "in_progress"), {"debounce": {"ci": 1}}, token="x", now=stuck_now)["status"] == "degraded"


def test_ci_prefers_rerunnable_conclusion_after_failure():
    now = datetime(2026, 9, 5, 2, tzinfo=timezone.utc)
    def source(checks):
        return lambda url, _headers: (
            {"workflow_runs": [{"head_sha": "abc", "id": 123,
                                 "html_url": "https://example.test/run/123"}]}
            if "actions/runs" in url else {"check_runs": checks})

    cancelled = [{"name": "failed", "conclusion": "failure", "status": "completed"},
                 {"name": "cancelled", "conclusion": "cancelled", "status": "completed"}]
    record = ci(source(cancelled), {"debounce": {"ci": 1}}, token="x", now=now)
    assert record["data"]["conclusion"] == "cancelled"
    assert record["data"]["run_url"]
    assert repairs._r4_precondition([record], [], {}) is True

    stuck = [{"name": "failed", "conclusion": "failure", "status": "completed"},
             {"name": "stuck", "conclusion": None, "status": "in_progress",
              "started_at": "2026-09-05T00:00:00Z"}]
    record = ci(source(stuck), {"debounce": {"ci": 1}}, token="x", now=now)
    assert record["data"]["conclusion"] == "stuck"
    assert repairs._r4_precondition([record], [], {}) is True

    record = ci(source([{"name": "failed", "conclusion": "failure", "status": "completed"}]),
                {"debounce": {"ci": 1}}, token="x", now=now)
    assert record["data"]["conclusion"] == "failure"
    assert record["data"]["run_url"]
    assert repairs._r4_precondition([record], [], {}) is False

    record = ci(source([{ "name": "cancelled", "conclusion": "cancelled", "status": "completed"},
                        {"name": "failed", "conclusion": "failure", "status": "completed"}]),
                {"debounce": {"ci": 1}}, token="x", now=now)
    assert record["data"]["conclusion"] == "cancelled"


def test_ci_unknown_evidence_names_repo_and_cause_and_logs_to_stderr(capsys):
    now = datetime(2026, 9, 5, tzinfo=timezone.utc)
    secret_token = "ghp_SECRET_TOKEN_12345"

    def fail_with(exc):
        def fetch(url, headers):
            assert headers.get("Authorization") == f"token {secret_token}"
            raise exc
        return fetch

    # HTTP 502
    err_502 = HTTPError("https://api.github.com", 502, "Bad Gateway", {}, None)
    rec = ci(fail_with(err_502), {}, repos=["wilddog64/k3d-manager"], token=secret_token, now=now)
    assert rec["status"] == "unknown"
    assert rec["evidence"] == "wilddog64/k3d-manager: GitHub API HTTP 502"
    out, err = capsys.readouterr()
    assert err == "Hermes ci unknown: wilddog64/k3d-manager HTTPError 502\n"

    # TimeoutError
    rec = ci(fail_with(TimeoutError("request timed out")), {}, repos=["wilddog64/k3d-manager"], token=secret_token, now=now)
    assert rec["status"] == "unknown"
    assert rec["evidence"] == "wilddog64/k3d-manager: timeout"
    out, err = capsys.readouterr()
    assert err == "Hermes ci unknown: wilddog64/k3d-manager TimeoutError -\n"

    # URLError
    rec = ci(fail_with(URLError("connection refused")), {}, repos=["wilddog64/k3d-manager"], token=secret_token, now=now)
    assert rec["status"] == "unknown"
    assert rec["evidence"] == "wilddog64/k3d-manager: network error"
    out, err = capsys.readouterr()
    assert err == "Hermes ci unknown: wilddog64/k3d-manager URLError -\n"

    # ValueError("missing workflow run")
    def fetch_no_runs(url, headers):
        return {"workflow_runs": []}
    rec = ci(fetch_no_runs, {}, repos=["wilddog64/k3d-manager"], token=secret_token, now=now)
    assert rec["status"] == "unknown"
    assert rec["evidence"] == "wilddog64/k3d-manager: no workflow runs"
    out, err = capsys.readouterr()
    assert err == "Hermes ci unknown: wilddog64/k3d-manager ValueError -\n"

    # Any other ValueError -> invalid response
    def fetch_invalid_checks(url, headers):
        if "actions/runs" in url:
            return {"workflow_runs": [{"head_sha": "abc", "id": 123}]}
        return "not a dict"
    rec = ci(fetch_invalid_checks, {}, repos=["wilddog64/k3d-manager"], token=secret_token, now=now)
    assert rec["status"] == "unknown"
    assert rec["evidence"] == "wilddog64/k3d-manager: invalid response"
    out, err = capsys.readouterr()
    assert err == "Hermes ci unknown: wilddog64/k3d-manager ValueError -\n"

    # N1: Token leakage test: exception message contains secret token
    leaky_err = RuntimeError(f"error referencing {secret_token} and Bearer secret")
    rec = ci(fail_with(leaky_err), {}, repos=["wilddog64/k3d-manager"], token=secret_token, now=now)
    assert rec["status"] == "unknown"
    assert secret_token not in rec["evidence"]
    assert rec["evidence"] == "wilddog64/k3d-manager: RuntimeError"
    out, err = capsys.readouterr()
    assert secret_token not in err
    assert secret_token not in out
    assert err == "Hermes ci unknown: wilddog64/k3d-manager RuntimeError -\n"
    # N3: must not report bare "CI status source unavailable"
    assert rec["evidence"] != "CI status source unavailable"


def test_ci_multi_repo_partial_failure_and_degraded_precedence(capsys):
    now = datetime(2026, 9, 5, tzinfo=timezone.utc)
    token = "ghp_dummy"

    def fetch_multi(url, headers):
        if "repo1" in url:
            raise HTTPError("https://api.github.com", 502, "Bad Gateway", {}, None)
        if "repo2" in url:
            if "actions/runs" in url:
                return {"workflow_runs": [{"head_sha": "def", "id": 456, "name": "PR Checks",
                                            "head_branch": "feat-branch", "html_url": "https://github.com/org/repo2/actions/runs/456"}]}
            return {"check_runs": [{"name": "lint", "conclusion": "failure", "status": "completed",
                                     "started_at": "2026-09-05T00:00:00Z"}]}
        if "repo3" in url:
            if "actions/runs" in url:
                return {"workflow_runs": [{"head_sha": "789", "id": 789, "name": "CI",
                                            "head_branch": "main", "html_url": "https://github.com/org/repo3/actions/runs/789"}]}
            return {"check_runs": [{"name": "test", "conclusion": "success", "status": "completed",
                                     "started_at": "2026-09-05T00:00:00Z"}]}
        raise ValueError(f"unknown url {url}")

    # M2 & M3: repo1 fails, repo2 degraded. Degraded takes precedence, evidence has workflow and branch
    state = {"debounce": {"ci": 1}}
    rec = ci(fetch_multi, state, repos=["repo1", "repo2"], token=token, now=now)
    assert rec["status"] == "degraded"
    assert rec["evidence"] == "repo2 PR Checks@feat-branch lint failure"
    assert rec["data"]["repo"] == "repo2"
    assert rec["data"]["run_id"] == 456
    out, err = capsys.readouterr()
    assert "Hermes ci unknown: repo1 HTTPError 502\n" in err

    # Positive control: repo1 fails, repo3 is healthy. No bad checks -> reports unknown for repo1,
    # does NOT touch debounce counter.
    state_ctrl = {}
    rec_ctrl = ci(fetch_multi, state_ctrl, repos=["repo1", "repo3"], token=token, now=now)
    assert rec_ctrl["status"] == "unknown"
    assert rec_ctrl["evidence"] == "repo1: GitHub API HTTP 502"
    assert "debounce" not in state_ctrl or "ci" not in state_ctrl.get("debounce", {})
    out, err = capsys.readouterr()
    assert "Hermes ci unknown: repo1 HTTPError 502\n" in err


def sensor(name, status):
    return {"sensor": name, "status": status, "evidence": name,
            "sampled_at": "2026-09-05T12:00:00Z", "data": {}}


def test_correlator_fire_silence_dedupe_resolved_and_unknown():
    corr, state = Correlator(correlation_window=1), {}
    assert corr.process([sensor("eso", "degraded")], state) is None
    incident = corr.process([sensor("eso", "degraded"), sensor("ci", "degraded")], state)
    assert incident["kind"] == "incident"
    assert corr.process([sensor("eso", "degraded"), sensor("ci", "degraded")], state) is None
    assert corr.process([sensor("eso", "healthy"), sensor("ci", "healthy")], state)["kind"] == "resolved"
    assert Correlator().process([sensor("eso", "unknown"), sensor("ci", "unknown")], {}) is None


def test_correlator_re_pages_when_a_sensor_joins_an_active_incident():
    corr, state = Correlator(correlation_window=1), {}
    assert corr.process([sensor("kine", "degraded"), sensor("eso", "degraded")], state)["kind"] == "incident"
    assert corr.process([sensor("kine", "degraded"), sensor("eso", "degraded")], state) is None
    escalation = corr.process([sensor("kine", "degraded"), sensor("eso", "degraded"),
                               sensor("reachability", "degraded")], state)
    assert escalation["kind"] == "escalation"
    assert "reachability" in escalation["text"]
    assert corr.process([sensor("kine", "degraded"), sensor("eso", "degraded"),
                         sensor("reachability", "degraded")], state) is None
    assert corr.process([sensor("kine", "healthy"), sensor("eso", "healthy"),
                         sensor("reachability", "healthy")], state)["kind"] == "resolved"
    assert state["incident_sensors"] == []


def test_correlator_does_not_re_page_a_flapping_sensor_within_one_incident():
    corr, state = Correlator(correlation_window=1), {}
    corr.process([sensor("kine", "degraded"), sensor("eso", "degraded")], state)
    corr.process([sensor("kine", "degraded"), sensor("eso", "degraded"),
                  sensor("reachability", "degraded")], state)
    assert corr.process([sensor("kine", "degraded"), sensor("eso", "degraded")], state) is None
    assert corr.process([sensor("kine", "degraded"), sensor("eso", "degraded"),
                         sensor("reachability", "degraded")], state) is None


def test_llm_budget_cap_and_deterministic_fallback():
    calls, state = [], {}
    corr = Correlator(correlation_window=1, daily_budget=1)
    llm = lambda text, provider: calls.append(provider) or "LLM summary"
    assert corr.process([sensor("eso", "degraded"), sensor("ci", "degraded")], state, llm, "2026-09-05")["text"] == "LLM summary"
    corr.process([sensor("eso", "healthy"), sensor("ci", "healthy")], state)
    fallback = corr.process([sensor("eso", "degraded"), sensor("ci", "degraded")], state, llm, "2026-09-05")
    assert calls == ["gemini"]
    assert fallback["text"].startswith("Hermes incident:")


def test_claude_is_not_an_llm_summary_author():
    calls = []
    event = Correlator(provider="claude").process(
        [sensor("eso", "degraded"), sensor("ci", "degraded")], {},
        lambda *_: calls.append(True), "2026-09-05")
    assert not calls
    assert event["text"].startswith("Hermes incident:")


def token_headers(mapping):
    return lambda _url, _headers: mapping


def test_github_token_expiry_window_and_no_header():
    now = datetime(2026, 11, 25, tzinfo=timezone.utc)
    hdr = token_headers({"github-authentication-token-expiration": "2026-12-04 02:33:02 UTC"})
    info = github_token_expiry(hdr, token="x", warn_days=14, now=now)
    assert info == {"service": "k3dm-hermes-gh-token", "days": 9,
                    "expires_at": "2026-12-04T02:33:02Z"}
    assert github_token_expiry(hdr, token="x", warn_days=5, now=now) is None
    assert github_token_expiry(token_headers({}), token="x", now=now) is None
    assert github_token_expiry(hdr, token="", now=now) is None


def test_token_expiry_advisory_dedup_and_silence():
    now = datetime(2026, 11, 25, tzinfo=timezone.utc)
    hdr = token_headers({"github-authentication-token-expiration": "2026-12-04 02:33:02 UTC"})
    state = {}
    first = token_expiry_advisory(hdr, state, "2026-11-25", token="x", now=now)
    assert first is not None and "k3dm-hermes-gh-token" in first and "preflight" in first
    assert "Regenerate token" in first and "Fine-grained" in first
    assert "security add-generic-password -U -a k3dm -s k3dm-hermes-gh-token -w" in first
    assert "no-expiration" not in first and "repo + workflow" not in first
    assert token_expiry_advisory(hdr, state, "2026-11-25", token="x", now=now) is None
    assert token_expiry_advisory(hdr, state, "2026-11-26", token="x", now=now) is not None
    far = token_headers({"github-authentication-token-expiration": "2027-06-01 00:00:00 UTC"})
    assert token_expiry_advisory(far, {}, "2026-11-25", token="x", now=now) is None
    assert token_expiry_advisory(token_headers({}), {}, "2026-11-25", token="x", now=now) is None


def test_orbstack_metrics_publisher_runs_hourly(monkeypatch):
    calls = []
    monkeypatch.setattr(k3dm_hermes.subprocess, "run", lambda *args, **kwargs: calls.append(args[0]))
    recent = {"orbstack_last_run": 1000}
    k3dm_hermes._publish_orbstack_metrics(recent, 1600)
    assert calls == []
    due = {"orbstack_last_run": 1000}
    k3dm_hermes._publish_orbstack_metrics(due, 4660)
    assert calls == [[str(ROOT / "bin" / "k3dm-orbstack-metrics")]]
    assert due["orbstack_last_run"] == 4660


def test_orbstack_notice_names_and_deduplicates_available_version(monkeypatch):
    posted = []
    commands = []
    monkeypatch.setattr(k3dm_hermes.urllib.request, "urlopen",
                        lambda *_args, **_kwargs: type("Response", (), {
                            "__enter__": lambda self: self,
                            "__exit__": lambda self, *_: None,
                            "read": lambda self: b'k3dm_orbstack_info{version="2.2.5"} 1\n'
                            b'k3dm_orbstack_update_available 1\n'
                            b'k3dm_orbstack_upgrade_last_success 0\n'
                            b'k3dm_orbstack_upgrade_last_timestamp_seconds 12345\n'
                        })())
    def run(command, **_kwargs):
        commands.append(command)
        return type("Result", (), {"returncode": 3, "stdout": "Update available: 2.2.6",
                                   "stderr": ""})()
    monkeypatch.setattr(k3dm_hermes.subprocess, "run", run)
    monkeypatch.setattr(k3dm_hermes, "post_summary", lambda _relay, text: posted.append(text))
    state = {}
    k3dm_hermes._orbstack_notice(state, "relay")
    k3dm_hermes._orbstack_notice(state, "relay")
    assert len(posted) == 2
    assert "2.2.6" in posted[0] and "running 2.2.5" in posted[0]
    assert "make orbstack-upgrade" in posted[0]
    assert "failed recovery checks" in posted[1]
    assert commands == [["orbctl", "update", "--check"], ["orbctl", "update", "--check"]]
    assert sum("failed recovery checks" in message for message in posted) == 1
