"""Offline contract tests for the hub component inventory."""
import importlib.util
import importlib.machinery
import re
from http.server import BaseHTTPRequestHandler, HTTPServer
import json
import os
import subprocess
import sys
import threading
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parents[3]
FIXTURES = ROOT / "scripts/tests/fixtures/component-inventory"
sys.path.insert(0, str(ROOT / "scripts/lib"))
from component_inventory import collect as collector  # noqa: E402
from component_inventory.catalog import desired_value, load_catalog  # noqa: E402
from component_inventory.render import metrics, render, table  # noqa: E402

CLI = ROOT / "bin/k3dm-component-inventory"


def setup_env(monkeypatch, tmp_path):
    home = tmp_path / "home"
    xdg = tmp_path / "xdg"
    stub_path = tmp_path / "stub-bin"
    home.mkdir()
    xdg.mkdir()
    stub_path.mkdir()
    (xdg / "k3d-manager").mkdir()
    (xdg / "k3d-manager/machine-role").write_text("hub\n")
    monkeypatch.setenv("HOME", str(home))
    monkeypatch.setenv("XDG_CONFIG_HOME", str(xdg))
    monkeypatch.setenv("PATH", str(stub_path))
    assert Path(os.environ["HOME"]) == home
    assert Path(os.environ["XDG_CONFIG_HOME"]) == xdg
    assert os.environ["PATH"] == str(stub_path)
    return home, xdg, stub_path


def _envelope_jsonl(path, key_fields):
    rows = [json.loads(line) for line in path.read_text().splitlines() if line.startswith("{")]
    items = []
    for row in rows:
        name = row.get("name") or row.get("pod")
        obj = {"metadata": {"name": name}}
        if "sources" in row:
            obj["spec"] = {"sources": row["sources"]}
            obj["status"] = {"sync": {"revisions": row.get("revs", [])}}
        elif "rev" in row:
            obj["spec"] = {"source": {"chart": row.get("chart")}}
            obj["status"] = {"sync": {"revision": row.get("rev")}}
        elif "status" in row:
            obj["status"] = {"containerStatuses": row["status"]}
        items.append(obj)
    assert all(item.get("metadata", {}).get("name") for item in items)
    return {"items": items}


def test_fixture_projections_rebuild_minimal_envelopes():
    assert _envelope_jsonl(FIXTURES / "argocd-applications.jsonl", ())
    assert _envelope_jsonl(FIXTURES / "argocd-multisource.jsonl", ())
    assert _envelope_jsonl(FIXTURES / "pods.jsonl", ())
    helm = json.loads((FIXTURES / "helm-list.json").read_text())
    assert isinstance(helm, list) and helm


def test_pins_and_version_tokens_from_captured_outputs():
    rows = {row["id"]: row for row in load_catalog(ROOT / "scripts/etc/component-inventory/components.tsv")}
    assert desired_value(rows["argocd"], ROOT)[0] == "10.10.5"
    assert desired_value(rows["external-secrets"], ROOT)[0] == "1.0.0"
    assert desired_value(rows["kube-prometheus-stack"], ROOT)[0] == "67.9.0"
    assert desired_value(rows["trivy-operator"], ROOT)[0] == "0.34.0"
    assert desired_value(rows["vault"], ROOT)[0] == "0.30.1"
    assert desired_value(rows["keycloak"], ROOT)[0] == "24.0"
    assert desired_value(rows["istio"], ROOT) == (None, "unpinned")
    host = (FIXTURES / "host-versions.txt").read_text()
    assert "Homebrew 7.0.19" in host and "cloudflared 2026.11.1" in host
    assert collector._version_token("repo/app:1.2.3@sha256:abc") == "1.2.3"
    assert collector._version_token("repo/app@sha256:abc") is None


def test_running_uses_named_pod_container_and_never_deployment_fallback(monkeypatch):
    row = next(r for r in load_catalog(ROOT / "scripts/etc/component-inventory/components.tsv") if r["id"] == "argocd")
    pod_payload = _envelope_jsonl(FIXTURES / "pods.jsonl", ())
    def run(argv):
        assert argv[0] == "kubectl" and argv[1].startswith("--context=")
        return subprocess.CompletedProcess(argv, 0, json.dumps(pod_payload), "")
    monkeypatch.setattr(collector, "_run", run)
    running = collector._running_pod(row, "k3d-k3d-cluster")
    assert running["value"] == "v3.5.5"  # positive control: named `server`, not istio-proxy
    monkeypatch.setattr(collector, "_run", lambda argv: subprocess.CompletedProcess(argv, 1, "", ""))
    failed = collector._running_pod(row, "k3d-k3d-cluster")
    assert failed["value"] is None and failed["method"] == "unavailable"
    assert failed["value"] != "v3.5.5"

    deployment_row = next(r for r in load_catalog(ROOT / "scripts/etc/component-inventory/components.tsv") if r["id"] == "keycloak")
    deployment = {"items": [{"metadata": {"name": "keycloak"}, "spec": {"template": {"spec": {
        "containers": [{"name": "keycloak", "image": "quay.io/keycloak/keycloak:v9.9.9"}]}}}}]}
    def runner(argv):
        assert argv[0] == "kubectl"
        if "deploy" in argv:
            return subprocess.CompletedProcess(argv, 0, json.dumps(deployment), "")
        return subprocess.CompletedProcess(argv, 0, json.dumps({"items": []}), "")
    monkeypatch.setattr(collector, "_run", runner)
    installed, running = collector.collect(deployment_row, "k3d-k3d-cluster")
    assert installed["value"] == "v9.9.9"
    assert running["value"] is None and running["method"] == "unavailable"
    assert running["value"] != installed["value"]


def test_allowlist_requires_context_and_rejects_mutation(monkeypatch):
    calls = []
    monkeypatch.setattr(collector.subprocess, "run", lambda argv, **kwargs: (calls.append(argv) or subprocess.CompletedProcess(argv, 0, "26.5.1\n", "")))
    collector._run(["sw_vers", "-productVersion"])
    assert calls == [["sw_vers", "-productVersion"]]
    with pytest.raises(ValueError):
        collector._run(["kubectl", "get", "pods", "-n", "cicd", "-o", "json"])
    with pytest.raises(ValueError):
        collector._run(["kubectl", "--context=k3d-k3d-cluster", "delete", "pods", "-n", "cicd", "-o", "json"])
    with pytest.raises(ValueError):
        collector._run(["helm", "list", "-A", "-o", "json"])
    assert calls == [["sw_vers", "-productVersion"]]


def test_collect_always_passes_explicit_context_to_cluster_tools(monkeypatch):
    calls = []

    def runner(argv):
        calls.append(list(argv))
        return subprocess.CompletedProcess(argv, 1, "", "")

    monkeypatch.setattr(collector, "_run", runner)
    for row in load_catalog(ROOT / "scripts/etc/component-inventory/components.tsv"):
        if row["role"] == "hub-cluster":
            collector.collect(row, "test-context")
    cluster_calls = [argv for argv in calls if argv[0] in ("kubectl", "helm")]
    assert cluster_calls
    assert all(argv[1] == "--kube-context" and argv[2] == "test-context" for argv in cluster_calls if argv[0] == "helm")
    assert all(argv[1] == "--context=test-context" for argv in cluster_calls if argv[0] == "kubectl")


def test_staleness_changes_with_max_age_and_metrics_are_bounded():
    base = {"id": "macos", "role": "hub", "desired": {"value": None, "method": "none", "observed_at": None, "source": "none"},
            "installed": {"value": "26.5.1", "method": "os", "observed_at": 100, "source": "os"},
            "running": {"value": "26.5.1", "method": "os", "observed_at": 100, "source": "os"}, "drift": None}
    assert render([base], 10, now=200)[0]["freshness"] == "stale"
    assert render([base], 200, now=200)[0]["freshness"] == "fresh"
    body = metrics(render([base], 3600, now=100))
    assert set(line.split("{", 1)[0] for line in body.splitlines()) == {
        "k3dm_component_info", "k3dm_component_drift", "k3dm_component_observed_timestamp_seconds"}
    assert 'version="26.5.1"' in body and body.count("k3dm_component_info") == 2
    label_sets = [part.split(",") for part in (line[line.index("{") + 1:line.index("}")]
                                                for line in body.splitlines() if line.startswith("k3dm_component_info"))]
    assert all({label.split("=", 1)[0] for label in labels} == {"role", "component", "version_kind", "version"}
               for labels in label_sets)
    assert all(label.split("=", 1)[1].strip('"') in {"installed", "running"}
               for labels in label_sets for label in labels if label.startswith("version_kind="))


def test_metrics_reject_raw_versions_and_bound_all_info_series():
    from component_inventory.render import metrics as render_metrics

    components = []
    for index in range(5):
        components.append({"id": f"component-{index}", "role": "hub", "drift": None, "observed_at": 1,
                           "desired": {"value": "1.0", "method": "pin", "observed_at": 1, "source": "fixture"},
                           "installed": {"value": '7.0.19 extra$(id)', "method": "probe", "observed_at": 1, "source": "fixture"},
                           "running": {"value": "2.0", "method": "probe", "observed_at": 1, "source": "fixture"}})
    body = render_metrics(components)
    assert 'version="unknown"' in body
    assert '7.0.19 extra$(id)' not in body
    info = [line for line in body.splitlines() if line.startswith("k3dm_component_info{")]
    assert all(sum(f'component="component-{index}"' in line for line in info) <= 3 for index in range(5))
    for line in info:
        version = re.search(r',version="([^"]+)"}', line).group(1)
        assert re.fullmatch(r"[A-Za-z0-9._+-]{1,64}|unknown", version)


@pytest.mark.parametrize(("installed_value", "running_value", "expected"), [
    ("1.0", "2.0", False), ("2.0", "1.0", True), (None, "2.0", None),
])
def test_drift_uses_only_desired_and_installed(tmp_path, monkeypatch, capsys, installed_value, running_value, expected):
    setup_env(monkeypatch, tmp_path)
    module = _load_cli()
    catalog_row = {"id": "drift-check", "role": "hub", "desired_kind": "shell-var", "desired_file": "pin.sh",
                   "desired_anchor": "PIN", "installed_kind": "host", "installed_ref": "unused",
                   "running_kind": "pod", "running_ref": "ns/pod-/container"}
    installed = collector._entry(installed_value, "probe", "installed")
    running = collector._entry(running_value, "probe", "running")
    monkeypatch.setattr(module, "load_catalog", lambda _path: [catalog_row])
    monkeypatch.setattr(module, "desired_value", lambda *_args: ("1.0", "shell-var"))
    monkeypatch.setattr(module, "collect", lambda *_args: (installed, running))
    artifact_path = tmp_path / "drift.json"
    assert module.main(["--report", "--json", str(artifact_path)]) == 0
    assert json.loads(artifact_path.read_text())["components"][0]["drift"] is expected
    capsys.readouterr()
    assert module.main(["--dry-run"]) == 0
    body = capsys.readouterr().out
    metric_value = 1 if expected is True else (0 if expected is False else -1)
    assert f'k3dm_component_drift{{role="hub",component="drift-check"}} {metric_value}' in body


def test_untrusted_version_is_unknown_and_cli_puts_only_expected_metrics(tmp_path, monkeypatch, capsys):
    home, _, _ = setup_env(monkeypatch, tmp_path)
    captured = {}

    class Handler(BaseHTTPRequestHandler):
        def do_PUT(self):
            captured["path"] = self.path
            captured["body"] = self.rfile.read(int(self.headers["Content-Length"])).decode()
            self.send_response(202)
            self.end_headers()

        def log_message(self, *_args):
            pass

    server = HTTPServer(("127.0.0.1", 0), Handler)
    thread = threading.Thread(target=server.serve_forever, daemon=True)
    thread.start()
    try:
        module = _load_cli()
        monkeypatch.setenv("K3DM_COMPONENT_INVENTORY_PUSHGATEWAY_URL", f"http://127.0.0.1:{server.server_port}")
        row = {"id": "one", "role": "hub", "desired": {"value": None, "method": "none", "observed_at": None, "source": "none"},
               "installed": collector._entry("secret token!", "probe", "fixture"),
               "running": {"value": None, "method": "unavailable", "observed_at": None, "source": "fixture"},
               "drift": None, "observed_at": None, "freshness": "unknown"}
        monkeypatch.setattr(module, "load_catalog", lambda _path: [{"id": "one", "role": "hub", "desired_kind": "none",
                                                                      "desired_file": "", "desired_anchor": ""}])
        monkeypatch.setattr(module, "desired_value", lambda *_args: (None, "none"))
        monkeypatch.setattr(module, "collect", lambda *_args: (row["installed"], row["running"]))
        assert module.main(["--push", "--catalog", "unused", "--repo-root", str(ROOT)]) == 0
        assert captured["path"] == "/metrics/job/k3dm-component-inventory"
        assert "secret token!" not in captured["body"]
        assert 'version="unknown"' in captured["body"]
        assert "secret token!" not in capsys.readouterr().out
        families = {line.split("{", 1)[0] for line in captured["body"].splitlines()}
        assert families == {"k3dm_component_info", "k3dm_component_drift"}
        artifact = home / ".local/share/k3d-manager/component-inventory/inventory.json"
        assert artifact.is_file()
        assert "secret token!" not in artifact.read_text()
    finally:
        server.shutdown()
        thread.join(timeout=2)
        server.server_close()


def _load_cli():
    loader = importlib.machinery.SourceFileLoader("inventory_cli", str(CLI))
    spec = importlib.util.spec_from_loader("inventory_cli", loader)
    module = importlib.util.module_from_spec(spec)
    loader.exec_module(module)
    return module


def test_cli_reports_bad_anchor_and_non_hub_status(tmp_path, monkeypatch, capsys):
    home, xdg, _ = setup_env(monkeypatch, tmp_path)
    bad_catalog = tmp_path / "bad.tsv"
    bad_catalog.write_text("id\trole\tdesired_kind\tdesired_file\tdesired_anchor\tinstalled_kind\tinstalled_ref\trunning_kind\trunning_ref\n"+
                          "anchor-test\thub\tshell-var\tnope.sh\tMISSING\thost\tmacos\thost\tos\n")
    module = _load_cli()
    assert module.main(["--catalog", str(bad_catalog), "--repo-root", str(tmp_path)]) == 1
    assert "anchor-test" in capsys.readouterr().err
    (xdg / "k3d-manager/machine-role").write_text("worker\n")
    assert module.main(["--dry-run"]) == 3
    assert "not hub" in capsys.readouterr().err


@pytest.mark.parametrize("argv", [["--bogus"], ["--max-age", "abc"], ["--report", "--push"]])
def test_usage_errors_return_three_without_echoing_arguments(argv, capsys):
    assert _load_cli().main(argv) == 3
    output = capsys.readouterr()
    assert output.out == ""
    assert output.err == "component inventory: usage error\n"
    assert all(argument not in output.err for argument in argv)


def test_empty_xdg_config_home_falls_back_to_home_config(tmp_path, monkeypatch, capsys):
    home, _, _ = setup_env(monkeypatch, tmp_path)
    fallback = home / ".config/k3d-manager"
    fallback.mkdir(parents=True)
    (fallback / "machine-role").write_text("hub\n")
    monkeypatch.setenv("XDG_CONFIG_HOME", "")
    artifact = tmp_path / "saved.json"
    artifact.write_text(json.dumps({"role": "hub", "components": []}))
    assert _load_cli().main(["--from-json", str(artifact)]) == 0
    assert "component | role | desired" in capsys.readouterr().out


def test_invalid_from_json_token_never_appears_in_cli_output(tmp_path, monkeypatch, capsys):
    home, _, _ = setup_env(monkeypatch, tmp_path)
    token = "ghp_PLANTEDTOKEN0000000000000000000000"
    bad_json = tmp_path / "invalid.json"
    bad_json.write_text(token)
    assert token in bad_json.read_text()  # positive control: the planted input contains the token
    assert _load_cli().main(["--from-json", str(bad_json)]) == 3
    output = capsys.readouterr()
    assert token not in output.out and token not in output.err
    assert not (home / ".local/share/k3d-manager/component-inventory/inventory.json").exists()


def test_stubbed_tool_error_token_is_absent_from_table_artifact_and_metrics(tmp_path, monkeypatch, capsys):
    home, _, stub_path = setup_env(monkeypatch, tmp_path)
    token = "ghp_PLANTEDTOKEN0000000000000000000000"
    stubs = {"brew": "#!/bin/sh\nprintf '%s\\n' 'Homebrew 7.0.19' '" + token + "'\n",
             "kubectl": "#!/bin/sh\nprintf '%s\\n' '" + token + "'\nexit 1\n"}
    for command, body in stubs.items():
        stub = stub_path / command
        stub.write_text(body)
        stub.chmod(0o755)
    assert token in (stub_path / "kubectl").read_text() and token in (stub_path / "brew").read_text()
    brew_entry = collector._probe(["brew", "--version"], lambda text: re.search(r"Homebrew\s+(\S+)", text.splitlines()[0])[1], "brew", "cli")
    kubectl_result = collector._json_probe(["kubectl", "--context=k3d-k3d-cluster", "get", "pods", "-n", "cicd", "-o", "json"])
    assert brew_entry["value"] == "7.0.19" and kubectl_result is None
    module = _load_cli()
    monkeypatch.setattr(module, "load_catalog", lambda _path: [{"id": "one", "role": "hub", "desired_kind": "none",
                                                                  "desired_file": "", "desired_anchor": ""}])
    monkeypatch.setattr(module, "desired_value", lambda *_args: (None, "none"))
    monkeypatch.setattr(module, "collect", lambda *_args: (brew_entry, collector._entry(None, "unavailable", "pod:fixture")))
    artifact = tmp_path / "inventory.json"
    assert module.main(["--report", "--json", str(artifact)]) == 0
    output = capsys.readouterr()
    report = artifact.read_text()
    assert token not in output.out and token not in output.err and token not in report
    assert module.main(["--dry-run", "--catalog", "unused"]) == 0
    output = capsys.readouterr()
    assert token not in output.out and token not in output.err and token not in report


def test_report_schema_has_no_advisory_fields():
    forbidden = {"current", "secure", "latest", "update_available"}
    sample = {"id": "macos", "role": "hub", "desired": {"value": None, "method": "none", "observed_at": None, "source": "none"},
              "installed": {"value": "26.5.1", "method": "os", "observed_at": 1, "source": "os"},
              "running": {"value": "26.5.1", "method": "os", "observed_at": 1, "source": "os"}, "drift": None}
    rows = render([sample], now=1)
    artifact = {"generated_at": 1, "role": "hub", "components": rows}
    assert set(artifact) == {"generated_at", "role", "components"}
    assert all(not forbidden.intersection(row) for row in artifact["components"])
    assert forbidden.isdisjoint(table(rows).splitlines()[0].lower().replace(" ", "").split("|"))
    serialized = json.dumps(artifact)
    assert not any(f'"{field}"' in serialized for field in forbidden)


def test_host_rows_report_same_value_from_one_probe(monkeypatch):
    rows = {row["id"]: row for row in load_catalog(ROOT / "scripts/etc/component-inventory/components.tsv")}
    outputs = {"macos": "26.5.1\n", "orbstack": "Version: 2.2.5 (2020500)\n", "homebrew": "Homebrew 7.0.19\n"}
    for row_id, value in outputs.items():
        calls = []
        monkeypatch.setattr(collector, "_run", lambda argv, calls=calls, value=value:
                            calls.append(list(argv)) or subprocess.CompletedProcess(argv, 0, value, ""))
        installed, running = collector.collect(rows[row_id], "unused")
        expected = {"macos": "26.5.1", "orbstack": "2.2.5", "homebrew": "7.0.19"}[row_id]
        assert installed["value"] == running["value"] == expected
        assert installed is not running
        assert calls == [{"macos": ["sw_vers", "-productVersion"], "orbstack": ["orbctl", "version"],
                          "homebrew": ["brew", "--version"]}[row_id]]


def test_cloudflared_running_uses_lsof_cellar_path(monkeypatch):
    row = next(r for r in load_catalog(ROOT / "scripts/etc/component-inventory/components.tsv") if r["id"] == "cloudflared")
    lsof = (FIXTURES / "lsof-cloudflared-txt.txt").read_text()
    calls = []
    def runner(argv):
        calls.append(list(argv))
        if argv[0] == "brew":
            return subprocess.CompletedProcess(argv, 0, "cloudflared 2026.11.1\n", "")
        if argv[0] == "launchctl":
            return subprocess.CompletedProcess(argv, 0, "    pid = 18779\n", "")
        return subprocess.CompletedProcess(argv, 0, lsof, "")
    monkeypatch.setattr(collector, "_run", runner)
    installed, running = collector.collect(row, "unused")
    assert installed["value"] == "2026.11.1"
    assert running["value"] == "2026.10.7" and installed["value"] != running["value"]
    assert running["method"] == "process" and running["source"] == "process:cloudflared"
    assert not any(call[-1:] == ["--version"] for call in calls)


def test_inventory_report_runs_all_catalog_rows_with_fixture_outputs(tmp_path, monkeypatch, capsys):
    _home, xdg, _stub_path = setup_env(monkeypatch, tmp_path)
    assert (xdg / "k3d-manager/machine-role").read_text().strip() == "hub"
    rows = load_catalog(ROOT / "scripts/etc/component-inventory/components.tsv")
    fixture = (FIXTURES / "host-versions.txt").read_text()
    def runner(argv):
        if argv == ["sw_vers", "-productVersion"]:
            output = re.search(r"(?m)^sw_vers=(.*)$", fixture)[1] + "\n"
        elif argv == ["orbctl", "version"]:
            output = re.search(r"(?m)^orbctl: (.*)$", fixture)[1] + "\n"
        elif argv == ["brew", "--version"]:
            output = re.search(r"(?m)^brew: (.*)$", fixture)[1] + "\n"
        elif argv == ["brew", "list", "--versions", "cloudflared"]:
            output = "cloudflared 2026.11.1\n"
        elif argv == ["brew", "list", "--cask", "--versions", "tailscale-app"]:
            output = "tailscale-app 1.104.7\n"
        elif argv == ["tailscale", "version"]:
            output = "1.104.7\n"
        elif argv[0] == "launchctl":
            output = "    pid = 18779\n"
        elif argv[0] == "/usr/sbin/lsof":
            output = (FIXTURES / "lsof-cloudflared-txt.txt").read_text()
        elif argv[0] == "helm":
            output = "[]"
        else:
            output = '{"items": []}'
        return subprocess.CompletedProcess(argv, 0, output, "")
    monkeypatch.setattr(collector, "_run", runner)
    module = _load_cli()
    artifact = tmp_path / "inventory.json"
    assert module.main(["--report", "--json", str(artifact)]) == 0
    output = capsys.readouterr().out
    assert all(row["id"] in output for row in rows)
    components = json.loads(artifact.read_text())["components"]
    by_id = {component["id"]: component for component in components}
    for key, value in (("macos", "26.5.1"), ("orbstack", "2.2.5"), ("homebrew", "7.0.19")):
        assert by_id[key]["installed"]["value"] == by_id[key]["running"]["value"] == value
    assert by_id["cloudflared"]["installed"]["value"] == "2026.11.1"
    assert by_id["cloudflared"]["running"]["value"] == "2026.10.7"
    assert by_id["cloudflared"]["drift"] is None


@pytest.mark.parametrize("lsof_result", [
    subprocess.CompletedProcess([], 1, "", ""),
    subprocess.CompletedProcess([], 0, "n/opt/homebrew/bin/other\n", ""),
    subprocess.CompletedProcess([], 0, "n/opt/homebrew/Cellar/cloudflared/../bin/cloudflared\n", ""),
])
def test_cloudflared_lsof_failures_never_fall_back(monkeypatch, lsof_result):
    row = {"installed_kind": "host", "installed_ref": "cloudflared"}
    def runner(argv):
        if argv[0] == "brew": return subprocess.CompletedProcess(argv, 0, "cloudflared 2026.11.1\n", "")
        if argv[0] == "launchctl": return subprocess.CompletedProcess(argv, 0, "    pid = 1\n", "")
        return lsof_result
    monkeypatch.setattr(collector, "_run", runner)
    installed, running = collector.collect(row, "unused")
    assert installed["value"] == "2026.11.1"
    assert running["value"] is None and running["method"] == "unavailable"


def test_cloudflared_non_cellar_execution_requires_regular_non_symlink_file(tmp_path, monkeypatch):
    directory = tmp_path / "folder with space"
    directory.mkdir()
    binary = directory / "cloudflared"
    binary.write_text("stub")
    symlink_dir = directory / "symlink"
    symlink_dir.mkdir()
    link = symlink_dir / "cloudflared"
    link.symlink_to(binary)
    directory_binary = directory / "directory" / "cloudflared"
    directory_binary.parent.mkdir()
    directory_binary.mkdir()
    cases = [(str(binary), True), (str(directory / "missing-dir" / "cloudflared"), False),
             (str(link), False), (str(directory_binary), False)]
    for path, should_run in cases:
        calls = []
        def runner(argv):
            calls.append(list(argv))
            if argv[0] == "brew": return subprocess.CompletedProcess(argv, 0, "cloudflared 2026.11.1\n", "")
            if argv[0] == "launchctl": return subprocess.CompletedProcess(argv, 0, "    pid = 1\n", "")
            if argv[0] == "/usr/sbin/lsof": return subprocess.CompletedProcess(argv, 0, "n" + path + "\n", "")
            return subprocess.CompletedProcess(argv, 0, "cloudflared version 2026.12.0\n", "")
        monkeypatch.setattr(collector, "_run", runner)
        _installed, running = collector.collect({"installed_kind": "host", "installed_ref": "cloudflared"}, "unused")
        assert any(call == [path, "--version"] for call in calls) is should_run
        assert running["value"] == ("2026.12.0" if should_run else None)


@pytest.mark.parametrize(("path", "expected"), [
    ("/usr/local/Cellar/cloudflared/2026.9.0/bin/cloudflared", "2026.9.0"),
    ("/usr/local/Cellar/cloudflared/2026.10.7_1/bin/cloudflared", "2026.10.7"),
    ("/opt/homebrew/Cellar/cloudflared/not a token!/bin/cloudflared", None),
])
def test_cloudflared_cellar_paths_extract_without_execution(monkeypatch, path, expected):
    row = {"installed_kind": "host", "installed_ref": "cloudflared"}
    calls = []
    def runner(argv):
        calls.append(list(argv))
        if argv[0] == "brew": return subprocess.CompletedProcess(argv, 0, "cloudflared 2026.11.1\n", "")
        if argv[0] == "launchctl": return subprocess.CompletedProcess(argv, 0, "    pid = 1\n", "")
        return subprocess.CompletedProcess(argv, 0, "n" + path + "\n", "")
    monkeypatch.setattr(collector, "_run", runner)
    _installed, running = collector.collect(row, "unused")
    assert running["value"] == expected
    assert not any(call[-1:] == ["--version"] for call in calls)


def test_lsof_allowlist_is_exact(monkeypatch):
    called = []
    monkeypatch.setattr(collector.subprocess, "run", lambda argv, **kwargs:
                        called.append(list(argv)) or subprocess.CompletedProcess(argv, 0, "", ""))
    collector._run(["/usr/sbin/lsof", "-p", "1", "-a", "-d", "txt", "-Fn"])
    assert len(called) == 1
    for argv in (["ps", "-o", "comm=", "-p", "1"], ["/usr/sbin/lsof", "-p", "1"],
                 ["/usr/sbin/lsof", "-p", "1", "-Fn"],
                 ["/usr/sbin/lsof", "-p", "x", "-a", "-d", "txt", "-Fn"],
                 ["lsof", "-p", "1", "-a", "-d", "txt", "-Fn"]):
        with pytest.raises(ValueError):
            collector._run(list(argv))
    assert len(called) == 1


def test_cli_names_collection_row_but_not_from_json_error(tmp_path, monkeypatch, capsys):
    setup_env(monkeypatch, tmp_path)
    module = _load_cli()
    row = {"id": "row-sentinel", "role": "hub", "desired_kind": "none", "desired_file": "", "desired_anchor": ""}
    monkeypatch.setattr(module, "load_catalog", lambda _path: [row])
    monkeypatch.setattr(module, "desired_value", lambda *_args: (None, "none"))
    monkeypatch.setattr(module, "collect", lambda *_args: (_ for _ in ()).throw(ValueError("PLANTED_EXC_DETAIL")))
    assert module.main(["--report", "--json", str(tmp_path / "out.json")]) == 3
    row_error = capsys.readouterr().err
    assert row_error == "component inventory input unavailable: row-sentinel\n"
    assert "PLANTED_EXC_DETAIL" not in row_error
    bad_json = tmp_path / "bad.json"
    bad_json.write_text("{")
    assert module.main(["--from-json", str(bad_json)]) == 3
    assert capsys.readouterr().err == "component inventory input unavailable\n"


def test_missing_catalog_uses_unavailable_error_without_row_id(tmp_path, monkeypatch, capsys):
    setup_env(monkeypatch, tmp_path)
    missing = tmp_path / "missing.tsv"
    assert not missing.exists()
    assert _load_cli().main(["--report", "--catalog", str(missing)]) == 3
    assert capsys.readouterr().err == "component inventory input unavailable\n"


def test_render_error_has_no_stale_collection_row_id(tmp_path, monkeypatch, capsys):
    setup_env(monkeypatch, tmp_path)
    module = _load_cli()
    rows = load_catalog(ROOT / "scripts/etc/component-inventory/components.tsv")
    entry = collector._entry("1.2.3", "fixture", "test")
    monkeypatch.setattr(module, "load_catalog", lambda _path: rows)
    monkeypatch.setattr(module, "desired_value", lambda *_args: (None, "none"))
    monkeypatch.setattr(module, "collect", lambda *_args: (entry, dict(entry)))
    monkeypatch.setattr(module, "render", lambda *_args: (_ for _ in ()).throw(KeyError("PLANTED")))
    assert module.main(["--report", "--json", str(tmp_path / "out.json")]) == 3
    error = capsys.readouterr().err
    assert error == "component inventory input unavailable\n"
    assert "PLANTED" not in error and ": " not in error
