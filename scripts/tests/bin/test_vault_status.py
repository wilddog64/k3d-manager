"""Offline contract tests for fixed, read-only Vault status diagnostics."""

import importlib.machinery
import importlib.util
import json
import sys
from datetime import datetime, timezone
from pathlib import Path

import pytest


ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT / "scripts/lib"))
from webhook import status, vault_status

LOADER = importlib.machinery.SourceFileLoader("vault_status_webhook", str(ROOT / "bin/k3dm-webhook"))
SPEC = importlib.util.spec_from_loader(LOADER.name, LOADER)
webhook = importlib.util.module_from_spec(SPEC)
LOADER.exec_module(webhook)

NOW = datetime(2026, 12, 5, 12, 40, tzinfo=timezone.utc).timestamp()
CAPTURE = [
    "ok\n",
    "K3DM|Running|True|1|END\n",
    '{"type":"shamir","initialized":true,"sealed":false,"version":"1.20.1","cluster_id":"secret-id","nonce":"secret-nonce","cluster_name":"secret-name"}\n',
    "K3DM|True|Valid|2026-11-17T00:00:00Z|END\n",
    "K3DM|false|2026-12-05T12:35:00Z|2026-12-05T12:35:03Z|END\n",
]


def collector(output=None, failures=None):
    output = CAPTURE if output is None else output
    failures = failures or {}
    calls = []

    def spawn(cmd, timeout):
        calls.append((cmd, timeout))
        index = len(calls) - 1
        return failures.get(index, (0, output[index], False))

    return spawn, calls


@pytest.mark.parametrize("provider,context", [
    ("hub", "k3d-k3d-cluster"), ("hostinger", "ubuntu-hostinger"),
])
def test_collect_runs_exactly_five_fixed_read_only_probes(provider, context):
    spawn, calls = collector()
    result = vault_status.collect(context, provider, spawn, NOW)
    assert len(calls) == 5
    assert all(timeout == 15 for _cmd, timeout in calls)
    assert [cmd for cmd, _timeout in calls] == vault_status.PROBES[context]
    expected = [
        ["kubectl", "--context", context, "--request-timeout=10s", "get", "--raw", "/readyz"],
        ["kubectl", "--context", context, "--request-timeout=10s", "-n", "secrets", "get", "pod", "vault-0", "-o",
         'jsonpath=K3DM|{.status.phase}|{.status.conditions[?(@.type=="Ready")].status}|{.status.containerStatuses[?(@.name=="vault")].restartCount}|END'],
        ["kubectl", "--context", context, "--request-timeout=10s", "get", "--raw",
         "/api/v1/namespaces/secrets/services/vault:8200/proxy/v1/sys/seal-status"],
        ["kubectl", "--context", context, "--request-timeout=10s", "get", "clustersecretstore", "vault-backend", "-o",
         'jsonpath=K3DM|{.status.conditions[?(@.type=="Ready")].status}|{.status.conditions[?(@.type=="Ready")].reason}|{.status.conditions[?(@.type=="Ready")].lastTransitionTime}|END'],
        ["kubectl", "--context", context, "--request-timeout=10s", "-n", "secrets", "get", "cronjob", "vault-unseal-watchdog", "-o",
         'jsonpath=K3DM|{.spec.suspend}|{.status.lastScheduleTime}|{.status.lastSuccessfulTime}|END'],
    ]
    assert [cmd for cmd, _timeout in calls] == expected
    flattened = " ".join(" ".join(cmd) for cmd, _timeout in calls)
    assert "services/vault:8200/proxy/v1/sys/seal-status" in flattened
    assert all(word not in flattened for word in ("exec", "port-forward", "create", "patch", "delete"))
    assert result["provider"] == provider
    assert result["overall"] == "healthy"
    assert result["vault"]["restarts"] == 1
    assert result["vault"]["reachable"] is True
    assert result["secret_store"]["ready"] is True
    rendered = vault_status.render(result)
    assert json.loads(rendered) == result
    assert ": " not in rendered and ", " not in rendered
    assert len(rendered.encode("utf-8")) <= 1800
    assert "cluster_id" not in rendered
    assert "secret-id" not in rendered


@pytest.mark.parametrize("target", [("aws", "ubuntu-k3s"), ("Hub", "k3d-k3d-cluster"), ("", "k3d-k3d-cluster")])
def test_collector_rejects_unknown_provider_or_context(target):
    with pytest.raises(ValueError):
        vault_status.collect(target[1], target[0], lambda *_a, **_k: None, NOW)


def test_validator_accepts_fixed_targets_and_rejects_target_overrides():
    for provider, context in (("hub", "k3d-k3d-cluster"), ("hostinger", "ubuntu-hostinger")):
        body = {"action": "vault-status", "provider": provider}
        assert webhook._validate_diagnostics_request(body) is None
        assert body["context"] == context
    for provider in ("aws", "Hub", ""):
        assert webhook._validate_diagnostics_request({"action": "vault-status", "provider": provider}) == (
            "vault-status supports provider hub or hostinger only")
    for key in ("context", "namespace", "name", "container", "tail_lines", "path", "url"):
        assert webhook._validate_diagnostics_request({"action": "vault-status", "provider": "hub", key: "x"}) == (
            "vault-status takes provider only")


def test_api_failure_keeps_all_dependent_values_unknown_and_runs_all_probes():
    spawn, calls = collector(failures={0: (1, "context deadline exceeded", False)})
    result = vault_status.collect("k3d-k3d-cluster", "hub", spawn, NOW)
    assert len(calls) == 5
    assert result["kubernetes_api"]["state"] == "timeout"
    assert result["overall"] == "unknown"
    assert result["vault"] == {
        "reachable": "unknown", "initialized": "unknown", "sealed": "unknown", "type": None,
        "version": None, "pod_phase": "unknown", "pod_ready": "unknown", "restarts": None,
    }
    assert result["secret_store"]["ready"] == "unknown"
    assert result["unseal_watchdog"]["state"] == "unknown"


@pytest.mark.parametrize("failure", [
    (124, "", True), (1, 'Error from server (NotFound): service missing', False),
    (1, "connection refused", False), (1, "some error", False),
])
def test_seal_failure_is_unreachable_and_degraded_never_sealed(failure):
    spawn, _calls = collector(failures={2: failure})
    result = vault_status.collect("k3d-k3d-cluster", "hub", spawn, NOW)
    assert result["vault"]["reachable"] is False
    assert result["vault"]["sealed"] == "unknown"
    assert result["overall"] == "degraded"


def test_raw_probe_error_is_reduced_to_a_fixed_error_class():
    spawn, _calls = collector(failures={2: (1, "NotFound private-stderr-sentinel", False)})
    result = vault_status.collect("k3d-k3d-cluster", "hub", spawn, NOW)
    assert result["errors"]["vault"] == "not_found"
    assert "private-stderr-sentinel" not in vault_status.render(result)


@pytest.mark.parametrize("watchdog,state", [
    ("K3DM|false|2026-12-05T12:35:00Z|2026-12-05T12:20:00Z|END\n", "stale"),
    ("K3DM|false|2026-12-05T12:35:00Z||END\n", "stale"),
    ("K3DM|true|2026-12-05T12:35:00Z|2026-12-05T12:35:03Z|END\n", "suspended"),
    ("K3DM|false|2026-12-05T12:35:00Z|2026-12-05T12:50:00Z|END\n", "unknown"),
    ("K3DM||2026-12-05T12:35:00Z|2026-12-05T12:35:03Z|END\n", "unknown"),
])
def test_watchdog_truth_rules_degrade_stale_or_suspended(watchdog, state):
    output = list(CAPTURE)
    output[4] = watchdog
    spawn, _calls = collector(output)
    result = vault_status.collect("k3d-k3d-cluster", "hub", spawn, NOW)
    assert result["unseal_watchdog"]["state"] == state
    assert result["overall"] == ("unknown" if state == "unknown" else "degraded")


def test_parsing_is_shape_only_bounded_and_handles_merged_warning():
    output = list(CAPTURE)
    output[1] = "Warning: merged kubectl warning\nK3DM|Running|True|0|END\n"
    output[2] = json.dumps({"initialized": False, "sealed": True, "type": "!" * 90,
                            "version": "v" * 200, "cluster_id": "do-not-copy"})
    output[3] = "K3DM|False|Bad_Reason|2026-11-17T00:00:00Z|END\n"
    spawn, _calls = collector(output)
    result = vault_status.collect("k3d-k3d-cluster", "hub", spawn, NOW)
    assert result["vault"]["pod_phase"] == "Running"
    assert result["vault"]["initialized"] is False
    assert result["vault"]["sealed"] is True
    assert result["vault"]["type"] is None
    assert result["vault"]["version"] is None
    assert result["secret_store"]["ready"] is False
    rendered = vault_status.render(result)
    assert "merged kubectl warning" not in rendered
    assert "do-not-copy" not in rendered
    assert len(rendered.encode("utf-8")) <= 1800


def test_store_not_ready_alone_degrades_overall():
    output = list(CAPTURE)
    output[3] = "K3DM|False|InvalidProviderConfig|2026-11-17T00:00:00Z|END\n"
    spawn, _calls = collector(output)
    result = vault_status.collect("k3d-k3d-cluster", "hub", spawn, NOW)
    assert result["secret_store"]["ready"] is False
    assert result["secret_store"]["reason"] == "InvalidProviderConfig"
    assert result["overall"] == "degraded"
    assert result["vault"]["sealed"] is False
    assert result["vault"]["initialized"] is True
    assert result["vault"]["pod_ready"] is True
    assert result["unseal_watchdog"]["state"] == "fresh"


def test_render_refuses_oversize_output():
    with pytest.raises(ValueError):
        vault_status.render({"x": "y" * 1800})


def test_runner_writes_title_and_json_then_finishes_success(tmp_path, monkeypatch):
    job_dir = tmp_path / "job"
    job_dir.mkdir()
    output = []
    monkeypatch.setattr(status, "JOB_DIR", tmp_path)
    monkeypatch.setattr(status.commands, "set_status", lambda _dir, state: output.append(("status", state)))
    monkeypatch.setattr(status, "_post_status_report", lambda *_args: True)
    monkeypatch.setattr(status, "_posix_spawn_capture", lambda *_a, **_k: pytest.fail("legacy command runner called"))
    monkeypatch.setattr(status.time, "time", lambda: NOW)
    monkeypatch.setattr(status, "_spawn_capture_text", collector()[0])
    status._run_cluster_diagnostics("job", "", request={
        "action": "vault-status", "provider": "hub", "context": "k3d-k3d-cluster",
    })
    assert output == [("status", "success")]
    lines = (job_dir / "output").read_text().splitlines()
    assert len(lines) == 2
    assert lines[0] == "🔎 *Diagnostics* — Vault status on `k3d-k3d-cluster`"
    assert json.loads(lines[1])["provider"] == "hub"
