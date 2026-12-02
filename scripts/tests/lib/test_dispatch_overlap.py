import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / 'lib'))
from dispatch_overlap import conflicts, open_build_tasks, spec_paths


def test_spec_paths_only_reads_file_cells_and_filters_noise():
    # Verbatim Files excerpts: docs/bugs/2026-11-14-dispatch-stall-b-approval.md:227;
    # docs/plans/v1.46.0-p2b-webhook-notify-route.md:102; docs/plans/test-all-metrics-explicit-pushgateway.md:48.
    # The quoted API route and path:line citation are Change-cell examples from those excerpts.
    # docs/bugs/2026-11-11-frontend-ci-cannot-rebuild-to-pick-up-alpine-security-fixes.md:34 supplies the GitHub expression.
    # docs/bugs/2026-11-17-hermes-r7-signing-restore-offered-when-vault-sealed.md:82 supplies the JSON braces.
    # docs/plans/review-hoverfocus-idle-cpu-bug.md:72 supplies the read-only row.
    # docs/plans/v1.43.9-cni-ipam-reclaim-visibility.md:23-24 supplies the prose bullets.
    # docs/plans/v1.43.10-hostinger-public-path-on-node.md:121 supplies the directory token.
    # docs/plans/dirused-m1b-fleet-runner.md:72 and docs/plans/v1.45.1-r2-a-verified-stage-bootstrap.md:53 supply exclusions.
    # docs/plans/v1.45.0-service-password-travel-bundle.md:113 supplies a prose bullet citing a second file.
    text = """## Files
| File | Change |
|---|---|
| `scripts/tests/hermes/test_dispatch_recover.py` | new: E4 to E8 (load the script with `SourceFileLoader` like `test_approvals.py:15-18`; stub `urlopen`, `subprocess.run`, `_keychain_secret`; scratch HOME and worktree root; fixture git repo made in `tmp_path`) |
| `bin/k3dm-webhook` | `/api/v1/make`, `/api/v1/cluster`, three status handlers, `_persist_notification_context`, `_notify_job`, `_record_notification_delivery` |
| `scripts/tests/bin/test_k3dm_test_metrics.py` | tests 1-4; the four existing `test_main_*` tests (`:107`, `:117`, `:329`, `:344`) set `K3DM_PUSHGATEWAY_URL` with `monkeypatch.setenv` so they keep testing publication |
| `.github/workflows/ci.yml` | push job also on `workflow_dispatch` from main; `APK_UPGRADE_EPOCH=${{ github.run_id }}` in both build steps |
| `Sources/HoverFocusPlatform/Controller.swift` | read only (start here) |

- `docs/guides/alerting.md` (triage row for `HostCniIpamOrphanNotReclaimed`)
- `scripts/etc/prometheus/rules/password-bundle.yaml` (new; `PasswordBundleStale`); no wiring needed, `scripts/plugins/observability.sh:58` applies every `*.yaml` in that folder
- `scripts/etc/argocd/hostinger-edge/` (new: namespace, externalsecret, configmap, deployment, networkpolicy)
- `scripts/kept.py`: this sentence says read-only, but the path is still declared
- `test_repairs.py:330` `test_r7_requires_cosign_evidence_for_two_cycles` has no `vault_seal` record: add `record("vault_seal", "healthy", "unsealed: 1 pod(s)")` with `data={"pods": [{"name": "vault-0", "sealed": False, "initialized": True, "active": True}]}` (extend the `record` helper if it takes no `data`).
- Not touched (phase 1a owns them): `Targets/TargetParser.cs`, `Targets/TargetResolver.cs`, `Targets/NodeShares.cs`, `Native/`
- Nothing under `scripts/lib/`; other children own the remaining files
| `${{ github.run_id }}` | action expression |
| `{"target":1}` | JSON object |
| `dir/` | directory |
| `test_main_*` | wildcard without slash |
| `*.yaml` | wildcard without slash |
## Acceptance
"""
    assert spec_paths(text, {"route"}) == {
        "scripts/tests/hermes/test_dispatch_recover.py",
        "bin/k3dm-webhook",
        "scripts/tests/bin/test_k3dm_test_metrics.py",
        ".github/workflows/ci.yml",
        "docs/guides/alerting.md",
        "scripts/etc/prometheus/rules/password-bundle.yaml",
        "scripts/etc/argocd/hostinger-edge/",
        "dir/",
        "scripts/kept.py",
    }


def test_table_numbered_file_column_and_braces_repeat():
    assert spec_paths("## Files\n| 1a | `src/{a,b}/test.{py,rb}` | edit |\n", set()) == {
        "src/a/test.py", "src/a/test.rb", "src/b/test.py", "src/b/test.rb"
    }


def test_open_build_tasks_uses_last_start_and_latest_link_role():
    rows = [
        {"event": "start", "version": "v1", "slug": "restart", "repo": "k3d-manager", "role": "build"},
        {"event": "land", "version": "v1", "slug": "restart"},
        {"event": "start", "version": "v1", "slug": "restart", "repo": "k3d-manager"},
        {"event": "start", "version": "v1", "slug": "linked", "repo": "k3d-manager"},
        {"event": "link", "version": "v1", "slug": "linked", "role": "review"},
        {"event": "start", "version": "v1", "slug": "project", "repo": "other", "project": "project-x"},
    ]
    assert open_build_tasks(rows) == [
        {"version": "v1", "slug": "restart", "pool": "k3d-manager", "role": ""},
        {"version": "v1", "slug": "project", "pool": "project-x", "role": ""},
    ]


def test_closed_after_latest_start_is_not_open():
    for close_event in ("land", "abandon"):
        rows = [
            {"event": "start", "version": "v1", "slug": "done", "repo": "k3d-manager"},
            {"event": close_event, "version": "v1", "slug": "done"},
        ]
        assert open_build_tasks(rows) == []


def test_conflicts_match_paths_globs_directories_and_sort():
    tasks = [
        {"version": "v2", "slug": "b", "paths": ["src/*.py", "docs/"]},
        {"version": "v1", "slug": "a", "paths": ["src/main.py"]},
    ]
    assert conflicts({"src/main.py", "docs/guide.md"}, tasks) == [
        ("docs/guide.md", "v2", "b"),
        ("src/main.py", "v1", "a"),
        ("src/main.py", "v2", "b"),
    ]
