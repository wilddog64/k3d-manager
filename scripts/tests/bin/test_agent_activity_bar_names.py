"""Exercise Agent Activity bar queries against small Prometheus fixtures."""

import json
from pathlib import Path
import subprocess
import sys

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from promtool_helper import resolve_promtool  # noqa: E402

ROOT = Path(__file__).parents[3]
DASHBOARD = ROOT / "scripts/etc/argocd/platform-ops/grafana-dashboard-agent-activity.yaml"


def load_panels(path=DASHBOARD):
    text = Path(path).read_text()
    embedded = text.split("  agent-activity.json: |\n", 1)[1]
    return json.loads("\n".join(line[4:] for line in embedded.splitlines()))["panels"]


def query(title, index=0):
    panel = next(panel for panel in load_panels() if panel["title"] == title)
    return panel["targets"][index]["expr"].replace('$window', '30d')


def run_promql(tmp_path, exprs, metrics, checks):
    """Use promtool's rule evaluator; assert the scratch fixture is the input."""
    assert tmp_path.name.startswith("test_")
    rules = ["groups:", "- name: dashboard", "  rules:"]
    tests = ["rule_files:", "- rules.yml", "evaluation_interval: 1m", "tests:",
             "- interval: 1m", "  input_series:"]
    for metric, labels, value in metrics:
        tests += [f'  - series: \'{metric}{{{labels}}}\'', f"    values: '{value}'"]
    for name, expr in exprs.items():
        rules += [f"  - record: {name}", f"    expr: {json.dumps(expr)}"]
    for alert, condition in checks.items():
        expression, expected_labels = condition if isinstance(condition, tuple) else (condition, {})
        rules += [f"  - alert: Check_{alert}", f"    expr: {json.dumps(expression)}"]
        tests += ["  alert_rule_test:", "  - eval_time: 0m", f"    alertname: Check_{alert}",
                  "    exp_alerts:",
                  f"    - exp_labels: {json.dumps({'alertname': f'Check_{alert}', **expected_labels})}"]
    # Flatten rule tests into one Prometheus alert_rule_test list.
    position = tests.index("  alert_rule_test:")
    entries = [line for line in tests[position:] if line != "  alert_rule_test:"]
    tests = tests[:position] + ["  alert_rule_test:"] + entries
    (tmp_path / "rules.yml").write_text("\n".join(rules) + "\n")
    (tmp_path / "tests.yml").write_text("\n".join(tests) + "\n")
    result = subprocess.run([resolve_promtool(), "test", "rules", "tests.yml"], cwd=tmp_path,
                            text=True, capture_output=True)
    assert result.returncode == 0, result.stdout + result.stderr


def metrics(metric, values):
    return [(metric, f'repo="{repo}",window="30d"', str(value))
            for repo, value in values]


def test_tokens_by_repo_has_one_other_bar(tmp_path):
    first, remainder = query("Tokens by repo", 0), query("Tokens by repo", 1)
    failures = []
    for case, other_value in (("large", 1000), ("small", 1)):
        data = [(f"repo{i}", 100 - i) for i in range(10)] + [("other", other_value)]
        case_dir = tmp_path / f"test_{case}"
        case_dir.mkdir()
        try:
            run_promql(case_dir, {"named": first, "remainder": remainder},
                       metrics("k3dm_codex_tokens", data), {
                           "eight_named": "count(named) == 8",
                           "one_remainder": "count(remainder) == 1",
                           "sums_match": "sum(named) + sum(remainder) == sum(k3dm_codex_tokens)",
                           "no_named_other": 'absent(count(named{repo="other"}))',
                       })
        except AssertionError as exc:
            failures.append(f"{case} other={other_value}: {exc}")
    assert not failures, "\n".join(failures)


def test_untracked_by_repo_has_one_other_bar(tmp_path):
    failures = []
    for case, other_value in (("large", 1000), ("small", 1)):
        fixture = []
        for mode, factor in (("exec", 2), ("interactive", 1)):
            data = [(f"repo{i}", factor * (20 - i)) for i in range(10)]
            data.append(("other", other_value * factor))
            fixture.extend((metric, labels + f',mode="{mode}"', value)
                           for metric, labels, value in metrics("k3dm_codex_untracked_sessions", data))
        case_dir = tmp_path / f"test_{case}"
        case_dir.mkdir()
        try:
            run_promql(case_dir, {"named": query("Codex untracked by repo", 0),
                                  "remainder": query("Codex untracked by repo", 1)}, fixture, {
                                      "eight_named": "count(named) == 8",
                                      "one_remainder": "count(remainder) == 1",
                                      "sums_match": "sum(named) + sum(remainder) == sum(k3dm_codex_untracked_sessions)",
                                      "no_named_other": 'absent(count(named{repo="other"}))',
                                  })
        except AssertionError as exc:
            failures.append(f"{case} other={other_value}: {exc}")
    assert not failures, "\n".join(failures)


def test_other_bar_is_absent_when_nothing_is_left_over(tmp_path):
    fixture = metrics("k3dm_codex_tokens", [("alpha", 3), ("beta", 2), ("gamma", 1)])
    run_promql(tmp_path, {"remainder": query("Tokens by repo", 1)}, fixture,
               {"no_remainder": "absent(remainder)"})


def test_only_other_is_one_bar_with_the_total(tmp_path):
    fixture = metrics("k3dm_codex_tokens", [("other", 9)])
    run_promql(tmp_path, {"named": query("Tokens by repo", 0),
                          "remainder": query("Tokens by repo", 1)}, fixture, {
                              "no_named": "absent(named)", "total_remainder": "sum(remainder) == 9",
                          })


def test_sessions_by_mode_has_no_unnamed_bar(tmp_path):
    fixture = [("k3dm_codex_sessions", 'window="30d",mode="headless",repo="alpha"', "689"),
               ("k3dm_codex_sessions", 'window="30d",mode="interactive",repo="beta"', "2"),
               ("k3dm_codex_sessions", 'window="30d",category="dispatch_unrecorded"', "691")]
    run_promql(tmp_path, {"modes": query("Codex sessions by mode")}, fixture,
               {"two_modes": "count(modes) == 2", "mode_total": "sum(modes) == 691"})


def test_no_bar_panel_returns_one_name_twice(tmp_path):
    metric_names = ("k3dm_codex_sessions", "k3dm_codex_tokens",
                    "k3dm_codex_untracked_sessions")
    panels = [panel for panel in load_panels() if panel.get("type") == "bargauge" and
              any(any(metric in target.get("expr", "") for metric in metric_names)
                  for target in panel.get("targets", []))]
    selected_ids = {panel["id"] for panel in panels}
    assert {54, 55, 56} <= selected_ids
    assert selected_ids == {54, 55, 56}, f"include newly matching bar panels: {selected_ids}"

    fixture = []
    repos = [(f"repo{i}", 100 - i) for i in range(10)] + [("other", 1000)]
    fixture += metrics("k3dm_codex_tokens", repos)
    untracked = metrics("k3dm_codex_untracked_sessions", repos)
    for mode in ("exec", "interactive"):
        fixture += [(metric, labels + f',mode="{mode}"', value)
                    for metric, labels, value in untracked]
    fixture += [(metric, labels + ',mode=""', value)
                for metric, labels, value in untracked if 'repo="other"' in labels]
    fixture += [
        ("k3dm_codex_sessions", 'window="30d",repo="alpha",mode="exec"', "689"),
        ("k3dm_codex_sessions", 'window="30d",repo="beta",mode="interactive"', "2"),
        ("k3dm_codex_sessions", 'window="30d",category="dispatch_unrecorded"', "691"),
    ]

    def names_query(panel):
        """Render target results with Grafana's legend and rename as bar labels."""
        target_queries = []
        for index, target in enumerate(panel["targets"]):
            expr = target["expr"].replace('$window', '30d')
            legend = target.get("legendFormat", "")
            fields = {field for field in ("repo", "mode") if "{{" + field + "}}" in legend}
            if fields:
                parts = [field for field in ("repo", "mode") if field in fields]
                separator = " " if len(parts) == 2 else ""
                expr = f'label_join(({expr}), "bar", "{separator}", {", ".join(json.dumps(x) for x in parts)})'
            else:
                fixed = legend.replace('"', '\\"')
                expr = f'label_replace(({expr}), "bar", "{fixed}", "__name__", ".*")'
            expr = f'label_replace(({expr}), "src", "{index}", "__name__", ".*")'
            for transform in panel.get("transformations", []):
                if transform["id"] == "renameByRegex":
                    options = transform["options"]
                    pattern = options["regex"].replace('"', '\\"')
                    replacement = options["renamePattern"].replace("$1", "${1}").replace('"', '\\"')
                    expr = f'label_replace(({expr}), "bar", "{replacement}", "bar", "{pattern}")'
            expr = f'label_replace(({expr}), "bar", "${{1}}", "bar", "^(.*) $")'
            target_queries.append(f"({expr})")
        return " or ".join(target_queries)

    def checks_for(names, expected_issue=None):
        checks = {
            "present": f"count({names}) > 0",
            "unique": f"absent(count by (bar) ({names}) > 1)",
            "named": f'absent({names}{{bar=""}})',
        }
        if expected_issue == "duplicate":
            checks["duplicate_other"] = (f'count by (bar) ({names}) > 1 and on (bar) '
                                          f'{names}{{bar="other"}}', {"bar": "other"})
        elif expected_issue == "empty":
            checks["empty_name"] = (f'{names}{{bar=""}}', {"src": "0"})
        return checks

    actual_exprs = {f"panel_{panel['id']}_names": names_query(panel) for panel in panels}
    actual_checks = {}
    for panel in panels:
        name = f"panel_{panel['id']}_names"
        for check, expression in checks_for(name).items():
            actual_checks[f"{panel['id']}_{check}"] = expression
    actual_failure = None
    try:
        run_promql(tmp_path, actual_exprs, fixture, actual_checks)
    except AssertionError as exc:
        actual_failure = exc

    # Captured from git show HEAD:scripts/etc/argocd/platform-ops/grafana-dashboard-agent-activity.yaml.
    old_panels = [
        {"id": 54, "targets": [
            {"expr": 'topk(8, sum by (repo, mode) (k3dm_codex_untracked_sessions{window="$window"}))',
             "legendFormat": "{{repo}} {{mode}}"},
            {"expr": '(sum(sum by (repo, mode) (k3dm_codex_untracked_sessions{window="$window"})) - sum(topk(8, sum by (repo, mode) (k3dm_codex_untracked_sessions{window="$window"})))) > 0',
             "legendFormat": "other"}], "transformations": [{"id": "renameByRegex", "options": {
                 "regex": "^(.* )?(exec|print)$", "renamePattern": "$1headless"}}]},
        {"id": 55, "targets": [
            {"expr": 'sum by (mode) (k3dm_codex_sessions{window="$window"})',
             "legendFormat": "{{mode}}"}], "transformations": [{"id": "renameByRegex", "options": {
                 "regex": "^(.* )?(exec|print)$", "renamePattern": "$1headless"}}]},
        {"id": 56, "targets": [
            {"expr": 'topk(8, sum by (repo) (k3dm_codex_tokens{window="$window"}))',
             "legendFormat": "{{repo}}"},
            {"expr": '(sum(sum by (repo) (k3dm_codex_tokens{window="$window"})) - sum(topk(8, sum by (repo) (k3dm_codex_tokens{window="$window"})))) > 0',
             "legendFormat": "other"}]},
    ]
    old_exprs = {f"old_panel_{panel['id']}_names": names_query(panel) for panel in old_panels}
    old_checks = {}
    for panel in old_panels:
        name = f"old_panel_{panel['id']}_names"
        expected = "empty" if panel["id"] == 55 else "duplicate"
        for check, expression in checks_for(name, expected).items():
            if check in ("present", "duplicate_other", "empty_name"):
                old_checks[f"{panel['id']}_{check}"] = expression
    run_promql(tmp_path, old_exprs, fixture, old_checks)
    if actual_failure is not None:
        raise actual_failure
