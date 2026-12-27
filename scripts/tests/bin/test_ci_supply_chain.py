"""Regression checks for pinned, token-free GitHub Actions."""

import os
import re
from collections import Counter
from pathlib import Path

import yaml


ROOT = Path(os.environ.get("CI_SUPPLY_CHAIN_ROOT", Path(__file__).resolve().parents[3]))
PIN_RE = re.compile(r"^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+(?:/[A-Za-z0-9_.-]+)*@[0-9a-fA-F]{40}$")
COMMENT_RE = re.compile(
    r"^\s*(?:-\s*)?[\"']?uses[\"']?\s*:\s*"
    r"(?:\"([^\"]*)\"|'([^']*)'|([^#\s]+))\s+# v[0-9]+\.[0-9]+\.[0-9]+\s*$"
)


def _yaml_files(github_dir):
    files = []
    for folder in (github_dir / "workflows", github_dir / "actions"):
        if folder.is_dir():
            files.extend(folder.rglob("*.yml"))
            files.extend(folder.rglob("*.yaml"))
    return sorted(files)


def _steps_uses(steps):
    for step in steps or []:
        if isinstance(step, dict) and isinstance(step.get("uses"), str):
            yield step["uses"]


def outside_action_uses(github_dir):
    """Return outside action references from workflow jobs and composite steps."""
    refs = []
    for path in _yaml_files(github_dir):
        document = yaml.safe_load(path.read_text()) or {}
        if github_dir / "workflows" in path.parents:
            for job in document.get("jobs", {}).values():
                if isinstance(job, dict):
                    if isinstance(job.get("uses"), str):
                        refs.append((path, job["uses"]))
                    refs.extend((path, value) for value in _steps_uses(job.get("steps")))
        elif github_dir / "actions" in path.parents:
            runs = document.get("runs", {})
            if isinstance(runs, dict):
                refs.extend((path, value) for value in _steps_uses(runs.get("steps")))
    return [(path, value) for path, value in refs if not value.startswith("./")]


def _version_comment_values(path):
    values = []
    for line in path.read_text().splitlines():
        match = COMMENT_RE.fullmatch(line)
        if match:
            values.append(next(part for part in match.groups() if part is not None))
    return Counter(values)


def invalid_action_uses(github_dir):
    comments_by_file = {}
    invalid = []
    for path, value in outside_action_uses(github_dir):
        if not PIN_RE.fullmatch(value):
            invalid.append(value)
            continue
        if path not in comments_by_file:
            comments_by_file[path] = _version_comment_values(path)
        if comments_by_file[path][value]:
            comments_by_file[path][value] -= 1
        else:
            invalid.append(value)
    return invalid


def _checkout_steps(github_dir):
    steps = []
    for path in _yaml_files(github_dir):
        document = yaml.safe_load(path.read_text()) or {}
        if github_dir / "workflows" in path.parents:
            jobs = document.get("jobs", {}).values()
            for job in jobs:
                if isinstance(job, dict):
                    steps.extend(
                        step for step in job.get("steps", [])
                        if isinstance(step, dict)
                        and step.get("uses", "").split("@", 1)[0].lower() == "actions/checkout"
                    )
        elif github_dir / "actions" in path.parents:
            runs = document.get("runs", {})
            if isinstance(runs, dict):
                steps.extend(
                    step for step in runs.get("steps", [])
                    if isinstance(step, dict)
                    and step.get("uses", "").split("@", 1)[0].lower() == "actions/checkout"
                )
    return steps


def checkouts_keeping_token(github_dir):
    """Return checkout steps that do not explicitly disable credential persistence."""
    return [
        step for step in _checkout_steps(github_dir)
        if step.get("with", {}).get("persist-credentials") is not False
    ]


def copilot_ci_violations(text):
    parsed = yaml.safe_load(text)
    violations = []
    if "COPILOT_TOKEN" in text:
        violations.append("COPILOT_TOKEN")
    for job in parsed.get("jobs", {}).values():
        for step in job.get("steps", []):
            if "copilot-install" in step.get("run", ""):
                violations.append("copilot-install")
    return violations


def test_outside_actions_name_a_full_commit(tmp_path):
    github = ROOT / ".github"
    refs = outside_action_uses(github)
    assert len(refs) >= 7  # agent-audit: allow assert-removed the wrangler action is gone, seven are left
    assert (github / "workflows").is_dir() and (github / "actions").is_dir()
    assert invalid_action_uses(github) == []

    fixture = tmp_path / ".github"
    workflows = fixture / "workflows"
    actions = fixture / "actions"
    workflows.mkdir(parents=True)
    actions.mkdir()
    (workflows / "ci.yml").write_text("""jobs:
  t:
    steps:
      - uses: actions/checkout@v4 # v4.0.0
      - uses: actions/setup-go@main
      - uses: actions/cache@123456789abc # v1.2.3
      - uses: actions/upload-artifact@0123456789abcdef0123456789abcdef01234567
      - uses: ./local-action
      - \"uses\": \"actions/checkout@v7\"
      - \"uses\": \"actions/checkout@3d3c42e5aac5ba805825da76410c181273ba90b1\" # v7.0.1
      - uses: \"actions/checkout@3d3c42e5aac5ba805825da76410c181273ba90b1 # v7.0.1\"
      - uses: evil/action@main
      - {uses: evil/action@main}
  reusable:
    uses: evil/repo/.github/workflows/x.yml@main
""")
    (workflows / "extra.yaml").write_text("""jobs:
  t:
    steps:
      - uses: evil/action@main
""")
    (actions / "extra").mkdir()
    (actions / "extra" / "action.yaml").write_text("""runs:
  using: composite
  steps:
    - uses: evil/action@main
""")
    (actions / "demo").mkdir()
    (actions / "demo" / "action.yml").write_text("""runs:
  using: composite
  steps:
    - uses: evil/action@main
""")

    bad = invalid_action_uses(fixture)
    assert bad == [
        "evil/action@main", "evil/action@main", "actions/checkout@v4",
        "actions/setup-go@main", "actions/cache@123456789abc",
        "actions/upload-artifact@0123456789abcdef0123456789abcdef01234567",
        "actions/checkout@v7", "actions/checkout@3d3c42e5aac5ba805825da76410c181273ba90b1 # v7.0.1",
        "evil/action@main", "evil/action@main",
        "evil/repo/.github/workflows/x.yml@main", "evil/action@main",
    ]


def test_every_checkout_drops_its_token(tmp_path):
    github = ROOT / ".github"
    steps = _checkout_steps(github)
    assert len(steps) == 5
    assert checkouts_keeping_token(github) == []

    fixture = tmp_path / ".github"
    workflows = fixture / "workflows"
    action = fixture / "actions" / "extra"
    workflows.mkdir(parents=True)
    action.mkdir(parents=True)
    (workflows / "controls.yml").write_text("""jobs:
  t:
    steps:
      - uses: actions/checkout@0123456789abcdef0123456789abcdef01234567
        with:
          fetch-depth: 1
      - uses: actions/checkout@0123456789abcdef0123456789abcdef01234567
      - uses: actions/checkout@0123456789abcdef0123456789abcdef01234567
        with:
          persist-credentials: true
      - uses: actions/checkout@0123456789abcdef0123456789abcdef01234567
        with:
          persist-credentials: \"false \"
      - uses: actions/checkout@0123456789abcdef0123456789abcdef01234567
        with:
          persist-credentials: false
      - uses: Actions/Checkout@0123456789abcdef0123456789abcdef01234567
""")
    (action / "action.yaml").write_text("""runs:
  using: composite
  steps:
    - uses: actions/checkout@0123456789abcdef0123456789abcdef01234567
""")
    bad = checkouts_keeping_token(fixture)
    assert len(bad) == 6
    assert all(step.get("with", {}).get("persist-credentials") is not False for step in bad)


def test_ci_has_no_copilot_token_and_no_piped_installer():
    ci = (ROOT / ".github/workflows/ci.yml").read_text()
    assert copilot_ci_violations(ci) == []

    old_ci = """jobs:
  test:
    steps:
      - name: Install Copilot CLI
        env:
          COPILOT_GITHUB_TOKEN: ${{ secrets.COPILOT_TOKEN }}
        run: curl https://gh.io/copilot-install | bash
"""
    assert copilot_ci_violations(old_ci) == ["COPILOT_TOKEN", "copilot-install"]
