"""Promtool regressions for the persistent critical CVE alert and new fixable OS-library CVEs."""

from __future__ import annotations

import copy
import subprocess
import tempfile
from pathlib import Path
import sys

import pytest
import yaml

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from promtool_helper import resolve_promtool  # noqa: E402
# agent-audit: allow assert-removed removed assert lived in the docker fallback branch the spec deletes; the promtool run keeps check=True

pytestmark = pytest.mark.external("runs pinned promtool")

RULES = Path(__file__).resolve().parents[3] / "scripts/etc/argocd/platform-ops/prometheusrule.yaml"
ALERT = "NewFixableOsLibraryCVE"
BASE_LABELS = 'cluster="hub",image_repository="vendor/api",vulnerability_id="CVE-1"'


def _rule(source: dict, name: str = ALERT) -> dict:
    for group in source["spec"]["groups"]:
        for rule in group.get("rules", []):
            if rule.get("alert") == name:
                return rule
    raise AssertionError(f"{name} not found in prometheusrule.yaml")


def _promtool_case(tmp_path: Path, series: list[dict], checks: list[dict], rule: dict | None = None) -> None:
    tmp_path.mkdir(parents=True, exist_ok=True)
    assert tmp_path.resolve().is_relative_to(Path(tempfile.gettempdir()).resolve())
    source = yaml.safe_load(RULES.read_text())
    selected = copy.deepcopy(rule or _rule(source))
    rules_path = tmp_path / "rules.yaml"
    rules_path.write_text(yaml.safe_dump({"groups": [{"name": "cve", "rules": [selected]}]}))
    test_path = tmp_path / "test.yaml"
    test_path.write_text(yaml.safe_dump({
        "rule_files": ["rules.yaml"],
        "evaluation_interval": "1h",
        "tests": [{
            "interval": "1h",
            "input_series": series,
            "alert_rule_test": checks,
        }],
    }))
    result = subprocess.run([resolve_promtool(), "test", "rules", str(test_path)],
                            capture_output=True, text=True)
    assert result.returncode == 0, result.stdout + result.stderr


def _expected(image: str = "vendor/api", cve: str = "CVE-1", count: str = "1") -> dict:
    rule = _rule(yaml.safe_load(RULES.read_text()))
    return {
        "exp_labels": {"cluster": "hub", "group": "trivy-operator", "severity": "warning",
                       "image_repository": image},
        "exp_annotations": {
            "summary": rule["annotations"]["summary"],
            "description": f"{count} new fixable OS-library CVE pair(s) in {image}; see the CVE inventory dashboard.",
        },
    }


def test_new_fixable_library_pair_pages_for_any_image_and_severity(tmp_path: Path) -> None:
    series = [
        {"series": f'trivy_vulnerability_inventory{{{BASE_LABELS},package="libc6",patch_status="available",severity="LOW"}}',
         "values": "1+0x6"},
        {"series": 'trivy_vulnerability_inventory{cluster="hub",image_repository="vendor/api",vulnerability_id="CVE-2",package="libssl3",patch_status="available",severity="HIGH"}',
         "values": "1+0x6"},
    ]
    _promtool_case(tmp_path, series, [
        {"eval_time": "0h", "alertname": ALERT, "exp_alerts": []},
        {"eval_time": "1h", "alertname": ALERT, "exp_alerts": [_expected(count="2")]},
    ])


def test_old_backlog_stays_silent_and_recent_threshold_control_fires(tmp_path: Path) -> None:
    series = [{"series": f'trivy_vulnerability_inventory{{{BASE_LABELS},package="glibc",patch_status="available"}}',
               "values": "1+0x40"}]
    check = [{"eval_time": "30h", "alertname": ALERT, "exp_alerts": []}]
    _promtool_case(tmp_path / "baseline", series, check)

    source = yaml.safe_load(RULES.read_text())
    mutant = copy.deepcopy(_rule(source))
    mutant["expr"] = mutant["expr"].replace("25 * 3600", "35 * 3600")
    _promtool_case(tmp_path / "control", series,
                   [{"eval_time": "30h", "alertname": ALERT, "exp_alerts": [_expected()]}], mutant)


def test_gap_does_not_realert_old_pair_and_new_pair_on_return_fires(tmp_path: Path) -> None:
    old = {"series": 'trivy_vulnerability_inventory{cluster="hub",image_repository="vendor/old",vulnerability_id="CVE-1",package="glibc",patch_status="available"}',
           "values": "1+0x23 stale _x47 1+0x2"}
    new_labels = 'cluster="hub",image_repository="vendor/new",vulnerability_id="CVE-2",package="openssl-libs",patch_status="available"'
    new = {"series": f"trivy_vulnerability_inventory{{{new_labels}}}", "values": "_x72 1+0x2"}
    _promtool_case(tmp_path, [old, new], [
        {"eval_time": "72h", "alertname": ALERT, "exp_alerts": []},
        {"eval_time": "73h", "alertname": ALERT, "exp_alerts": [_expected(image="vendor/new", cve="CVE-2")]},
    ])

    source = yaml.safe_load(RULES.read_text())
    metric = 'trivy_vulnerability_inventory{package=~"glibc.*|libc6|libc-bin|libc-l10n|locales|openssl.*|libssl.*|libcrypto.*|musl.*", patch_status="available"}'
    pair = "cluster, image_repository, vulnerability_id"
    unguarded_offset = copy.deepcopy(_rule(source))
    unguarded_offset["expr"] = (
        f"count by (cluster, image_repository) (max by ({pair}) ({metric}) "
        f"unless on ({pair}) max by ({pair}) ({metric} offset 1d))"
    )
    _promtool_case(tmp_path / "unguarded-offset", [old, new], [
        {"eval_time": "73h", "alertname": ALERT,
         "exp_alerts": [_expected(image="vendor/new"), _expected(image="vendor/old")]},
    ], unguarded_offset)

    guarded_offset = copy.deepcopy(unguarded_offset)
    guarded_offset["expr"] = (
        f"({unguarded_offset['expr']}) and on (cluster) "
        f"(count by (cluster) ({metric} offset 1d) > 0)"
    )
    _promtool_case(tmp_path / "guarded-offset", [old, new], [
        {"eval_time": "73h", "alertname": ALERT, "exp_alerts": []},
    ], guarded_offset)


def test_non_library_and_unavailable_fix_stay_silent_with_positive_control(tmp_path: Path) -> None:
    series = [
        {"series": f'trivy_vulnerability_inventory{{{BASE_LABELS},package="myapp",patch_status="available"}}', "values": "1+0x5"},
        {"series": 'trivy_vulnerability_inventory{cluster="hub",image_repository="vendor/api",vulnerability_id="CVE-2",package="libssl3",patch_status="unavailable"}', "values": "1+0x5"},
        {"series": 'trivy_vulnerability_inventory{cluster="hub",image_repository="vendor/api",vulnerability_id="CVE-3",package="musl",patch_status="available"}', "values": "1+0x5"},
    ]
    _promtool_case(tmp_path, series, [
        {"eval_time": "3h", "alertname": ALERT,
         "exp_alerts": [_expected(cve="CVE-3")]},
    ])

    source = yaml.safe_load(RULES.read_text())
    no_library_filter = copy.deepcopy(_rule(source))
    no_library_filter["expr"] = no_library_filter["expr"].replace(
        'package=~"glibc.*|libc6|libc-bin|libc-l10n|locales|openssl.*|libssl.*|libcrypto.*|musl.*", ',
        "",
    )
    _promtool_case(tmp_path / "no-library-filter", series, [
        {"eval_time": "3h", "alertname": ALERT, "exp_alerts": [_expected(count="2")]},
    ], no_library_filter)

    no_fix_filter = copy.deepcopy(_rule(source))
    no_fix_filter["expr"] = no_fix_filter["expr"].replace(', patch_status="available"', "")
    _promtool_case(tmp_path / "no-fix-filter", series, [
        {"eval_time": "3h", "alertname": ALERT, "exp_alerts": [_expected(count="2")]},
    ], no_fix_filter)


def test_pair_repaired_within_window_is_silent_with_positive_control(tmp_path: Path) -> None:
    labels = f'{BASE_LABELS},package="glibc",patch_status="available"'
    series = [{"series": f"trivy_vulnerability_inventory{{{labels}}}", "values": "1+0x5 stale _x3"}]
    _promtool_case(tmp_path, series, [{"eval_time": "8h", "alertname": ALERT, "exp_alerts": []}])

    source = yaml.safe_load(RULES.read_text())
    mutant = copy.deepcopy(_rule(source))
    mutant["expr"] = mutant["expr"].split("\n  and max by", maxsplit=1)[0] + "\n)"
    _promtool_case(tmp_path / "control", series,
                   [{"eval_time": "8h", "alertname": ALERT, "exp_alerts": [_expected()]}], mutant)


def test_existing_critical_alert_is_unchanged() -> None:
    source = yaml.safe_load(RULES.read_text())
    rule = _rule(source, "CriticalCVEFixAvailableNotRemediated")
    assert rule == {
        "alert": "CriticalCVEFixAvailableNotRemediated",
        "expr": "max by (image_repository, vulnerability_id) (\n  trivy_vulnerability_inventory{severity=\"CRITICAL\", image_repository=~\"wilddog64/.*\", patch_status=\"available\"}\n) > 0\n",
        "for": "2d",
        "labels": {"group": "trivy-operator", "severity": "warning"},
        "annotations": {
            "summary": "Fixable critical CVE remains open",
            "description": "{{ $labels.vulnerability_id }} in {{ $labels.image_repository }} remains open for two days; see docs/guides/grafana-dashboards/cve-autopatch.md.",
        },
    }


def test_pause_longer_than_the_lookback_counts_the_list_as_new(tmp_path: Path) -> None:
    old = {"series": f'trivy_vulnerability_inventory{{{BASE_LABELS},package="glibc",patch_status="available"}}',
           "values": "1+0x23 stale _x79 1+0x30"}
    _promtool_case(tmp_path, [old], [
        {"eval_time": "50h", "alertname": ALERT, "exp_alerts": []},
        {"eval_time": "106h", "alertname": ALERT, "exp_alerts": [_expected()]},
        {"eval_time": "132h", "alertname": ALERT, "exp_alerts": []},
    ])


def test_fixable_critical_survives_digest_change(tmp_path):
    promtool = resolve_promtool()
    source = yaml.safe_load(RULES.read_text())
    rule = next(r for g in source["spec"]["groups"] for r in g["rules"]
                if r.get("alert") == "CriticalCVEFixAvailableNotRemediated")
    (tmp_path / "rules.yml").write_text(yaml.safe_dump({"groups": [{"name": "cve", "rules": [rule]}]}))
    labels = 'severity="CRITICAL",patch_status="available",image_repository="wilddog64/app",vulnerability_id="CVE-1"'
    test = {"rule_files": ["rules.yml"], "evaluation_interval": "1h", "tests": [{
        "interval": "1h", "input_series": [
            {"series": f'trivy_vulnerability_inventory{{{labels},digest="old"}}', "values": "1+0x23 stale _x25"},
            {"series": f'trivy_vulnerability_inventory{{{labels},digest="new"}}', "values": "_x24 1+0x24"},
            {"series": 'trivy_vulnerability_inventory{severity="CRITICAL",patch_status="unavailable",image_repository="wilddog64/app",vulnerability_id="CVE-2"}', "values": "1+0x48"},
            {"series": 'trivy_vulnerability_inventory{severity="CRITICAL",patch_status="available",image_repository="other/app",vulnerability_id="CVE-3"}', "values": "1+0x48"},
        ], "alert_rule_test": [
            {"eval_time": "47h", "alertname": rule["alert"], "exp_alerts": []},
            {"eval_time": "48h", "alertname": rule["alert"], "exp_alerts": [{
                "exp_labels": {"group": "trivy-operator", "severity": "warning", "image_repository": "wilddog64/app", "vulnerability_id": "CVE-1"},
                "exp_annotations": {"summary": rule["annotations"]["summary"], "description": "CVE-1 in wilddog64/app remains open for two days; see docs/guides/grafana-dashboards/cve-autopatch.md."},
            }]},
        ]}]}
    (tmp_path / "test.yml").write_text(yaml.safe_dump(test))
    subprocess.run([promtool, "test", "rules", str(tmp_path / "test.yml")], check=True)
