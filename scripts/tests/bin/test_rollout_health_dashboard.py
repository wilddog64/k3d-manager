"""Offline contract checks for the feature flag rollout dashboard."""

import json
import re
from pathlib import Path

import yaml

ROOT = Path(__file__).resolve().parents[3]
DASHBOARD_FILE = ROOT / "scripts/etc/feature-flags/rollout-health-dashboard-configmap.yaml"
ALLOWED = {
    # basket/internal/flags/flags.go:66,112; basket/internal/handler/cart_handler.go:35,60;
    # Prometheus and kube-state-metrics standard series.
    "basket_flag_evaluations_total",
    "basket_cart_get_duration_seconds_bucket",
    "basket_cart_get_duration_seconds_count",
    "up",
    "kube_pod_container_status_restarts_total",
}
ALLOWED_LABELS = {
    "flag", "variant", "reason", "flag_variant", "status_class", "le",
    "namespace", "service", "container",
}


def load():
    assert DASHBOARD_FILE == ROOT / "scripts/etc/feature-flags/rollout-health-dashboard-configmap.yaml"
    assert DASHBOARD_FILE.is_file()
    configmap = yaml.safe_load(DASHBOARD_FILE.read_text())
    assert set(configmap["data"]) == {"flag-rollout-health.json"}
    dashboard = json.loads(configmap["data"]["flag-rollout-health.json"])
    return configmap, dashboard


def exprs(dashboard):
    return [target["expr"] for panel in dashboard["panels"] for target in panel["targets"]]


def metric_names(expr):
    cleaned = re.sub(r'"(?:\\.|[^"\\])*"', '""', expr)
    cleaned = re.sub(r"\[[^\]]*\]", "", cleaned)
    cleaned = re.sub(r"\{[^}]*\}", "", cleaned)
    cleaned = re.sub(r"\b(?:by|without|on)\s*\([^)]*\)", "", cleaned)
    cleaned = re.sub(r"\b(?:by|without|on|ignoring|and|or|unless|bool)\b", "", cleaned)
    cleaned = re.sub(r"\b[A-Za-z_:][A-Za-z0-9_:]*\s*\(", "", cleaned)
    return {word for word in re.findall(r"[A-Za-z_:][A-Za-z0-9_:]*", cleaned) if not word.isdigit()}


def panel(dashboard, title):
    matches = [item for item in dashboard["panels"] if item["title"] == title]
    assert len(matches) == 1
    return matches[0]


def test_c01_fixture_reads_the_repo_dashboard_file():
    load()


def test_c02_configmap_identity_and_sidecar_label():
    configmap, dashboard = load()
    assert configmap["kind"] == "ConfigMap"
    assert configmap["metadata"]["name"] == "flag-rollout-health-dashboard"
    assert configmap["metadata"]["namespace"] == "monitoring"
    assert configmap["metadata"]["labels"] == {"grafana_dashboard": "1"}
    assert dashboard["uid"] == "flag-rollout-health"
    assert dashboard["title"] == "Feature Flag Rollout Health"
    assert dashboard["refresh"] == "5m"


def test_c03_every_query_uses_only_proven_series():
    _, dashboard = load()
    names = [metric_names(expr) for expr in exprs(dashboard)]
    assert all(names)
    assert all(found <= ALLOWED for found in names)
    for expr in exprs(dashboard):
        keys = re.findall(r"([A-Za-z_][A-Za-z0-9_]*)\s*=", expr)
        keys += re.findall(r"\b(?:by|without|on)\s*\(([^)]*)\)", expr)
        normalized = {part.strip() for key in keys for part in key.split(",") if part.strip()}
        assert normalized <= ALLOWED_LABELS
    assert metric_names("sum(rate(basket_flag_evaluations_total[5m]))") == {"basket_flag_evaluations_total"}
    assert metric_names("sum(rate(feature_flag_flagd_impression_total[5m]))") == {"feature_flag_flagd_impression_total"}
    assert next(iter(names)) and next(iter(names)) <= ALLOWED


def test_c04_evaluation_panel_splits_by_flag_and_variant():
    _, dashboard = load()
    p = panel(dashboard, "Flag evaluations per second by variant")
    assert len(p["targets"]) == 1
    assert p["targets"][0]["expr"] == "sum by (flag, variant) (rate(basket_flag_evaluations_total[5m]))"


def test_c05_fallback_panel_is_a_one_percent_threshold():
    _, dashboard = load()
    p = panel(dashboard, "Fallback share (variant=default)")
    assert p["targets"][0]["expr"] == '(sum(rate(basket_flag_evaluations_total{variant="default"}[5m])) or vector(0)) / (sum(rate(basket_flag_evaluations_total[5m])) > 0)'
    defaults = p["fieldConfig"]["defaults"]
    assert defaults["unit"] == "percentunit"
    steps = defaults["thresholds"]["steps"]
    assert steps[0] == {"color": "green", "value": None}
    assert {"color": "red", "value": 0.01} in steps[1:]


def test_c06_latency_and_errors_are_split_by_flag_variant():
    _, dashboard = load()
    latency = panel(dashboard, "GET /cart latency p50 and p95 by flag variant")
    assert len(latency["targets"]) == 2
    assert any("histogram_quantile(0.50" in t["expr"] and "by (le, flag_variant)" in t["expr"] and "basket_cart_get_duration_seconds_bucket" in t["expr"] for t in latency["targets"])
    assert any("histogram_quantile(0.95" in t["expr"] and "by (le, flag_variant)" in t["expr"] and "basket_cart_get_duration_seconds_bucket" in t["expr"] for t in latency["targets"])
    errors = panel(dashboard, "GET /cart 5xx per second by flag variant")["targets"][0]["expr"]
    assert 'status_class="5xx"' in errors and "sum by (flag_variant)" in errors


def test_c07_flagd_health_panels():
    _, dashboard = load()
    assert panel(dashboard, "flagd scrape up")["targets"][0]["expr"] == 'min(up{namespace="feature-flags", service="flagd"}) or vector(0)'
    restarts = panel(dashboard, "flagd restarts (1h)")["targets"][0]["expr"]
    assert "kube_pod_container_status_restarts_total" in restarts
    assert 'namespace="feature-flags"' in restarts and 'container="flagd"' in restarts


def test_c08_every_panel_has_a_description_and_fallback_is_explained():
    _, dashboard = load()
    for item in dashboard["panels"]:
        assert len(item.get("description", "")) >= 40
        assert "Answers:" in item["description"]
    fallback = panel(dashboard, "Fallback share (variant=default)")["description"].lower()
    assert "fallback" in fallback and "default" in fallback
    assert "before the flag was evaluated" in panel(dashboard, "GET /cart 5xx per second by flag variant")["description"]


def test_c09_every_panel_and_target_uses_the_acg_prometheus_datasource():
    _, dashboard = load()
    ids = []
    expected = {"type": "prometheus", "uid": "prometheus"}
    for item in dashboard["panels"]:
        ids.append(item["id"])
        assert item["datasource"] == expected
        assert item["gridPos"]["w"] and item["gridPos"]["h"]
        assert all(target["datasource"] == expected for target in item["targets"])
    assert len(ids) == len(set(ids))


def test_c10_uid_and_configmap_name_are_unique_across_dashboards():
    names, uids = set(), set()
    paths = list((ROOT / "scripts/etc/grafana/dashboards").glob("*.yaml"))
    paths += list((ROOT / "scripts/etc/argocd/platform-ops").glob("grafana-dashboard-*.yaml"))
    for path in paths:
        data = yaml.safe_load(path.read_text()) or {}
        metadata = data.get("metadata", {})
        if metadata.get("name"):
            names.add(metadata["name"])
        raw = data.get("data", {}).get("dashboard.json")
        if raw:
            uids.add(json.loads(raw).get("uid"))
        for value in data.get("data", {}).values():
            if isinstance(value, str) and value.lstrip().startswith("{"):
                try:
                    uids.add(json.loads(value).get("uid"))
                except (ValueError, AttributeError):
                    pass
    assert "k3dm-tests" in uids and "checkout-loadtest" in uids and len(uids) >= 15
    assert "flag-rollout-health-dashboard" not in names
    assert "flag-rollout-health" not in uids


def test_c11_kustomization_lists_both_new_files_and_they_exist():
    data = yaml.safe_load((ROOT / "scripts/etc/feature-flags/kustomization.yaml").read_text())
    expected = ["namespace.yaml", "deployment.yaml", "service.yaml", "networkpolicy.yaml", "servicemonitor.yaml", "basket-feature-flags-configmap.yaml", "rollout-health-dashboard-configmap.yaml", "basket-servicemonitor.yaml"]
    assert data["resources"] == expected
    assert all((ROOT / "scripts/etc/feature-flags" / name).is_file() for name in expected)
    assert len(data["configMapGenerator"]) == 1 and data["configMapGenerator"][0]["name"] == "flagd-flags"


def test_c12_dashboard_is_not_under_a_directory_other_sets_deploy():
    dirs = [ROOT / "scripts/etc/grafana/dashboards", ROOT / "scripts/etc/argocd/platform-ops", ROOT / "services"]
    files = [path for directory in dirs for path in directory.rglob("*") if path.is_file()]
    assert any("checkout-loadtest" in path.read_text(errors="ignore") for path in files if path.suffix in {".yaml", ".yml"})
    assert all("rollout-health-dashboard-configmap.yaml" not in path.read_text(errors="ignore") for path in files)
    assert all("flag-rollout-health" not in path.read_text(errors="ignore") for path in files)


def test_c13_basket_servicemonitor_matches_the_basket_service():
    data = yaml.safe_load((ROOT / "scripts/etc/feature-flags/basket-servicemonitor.yaml").read_text())
    flagd = yaml.safe_load((ROOT / "scripts/etc/feature-flags/servicemonitor.yaml").read_text())
    assert data["kind"] == "ServiceMonitor"
    assert data["metadata"]["name"] == "basket-flags-metrics"
    assert data["metadata"]["namespace"] == "shopping-cart-apps"
    expected_release = flagd["metadata"]["labels"]["release"]
    assert expected_release
    assert data["metadata"]["labels"]["release"] == expected_release
    assert data["spec"]["selector"]["matchLabels"] == {"app.kubernetes.io/name": "basket-service"}
    assert data["spec"]["endpoints"] == [{"port": "http", "path": "/metrics", "interval": "30s"}]
