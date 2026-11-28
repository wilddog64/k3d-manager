# Hub `make test-all` fails: 92 BATS cases, 55 from missing PyYAML on m5

**Status:** OPEN — captured 2026-11-28
**Priority:** P2 (proposed: the hub's test-all signal is red for every run, so a real regression would be hidden; Argon classifies)
**Introduced by:** unknown (environment drift: m4 has PyYAML in the user site, m5 has none)
**Should have been caught by:** deploy step
**Introducing change reviewed:** unknown
**Waiting on:** operator decision
**Prior art:** `ls docs/bugs/*pyyaml*` none; find-similar-docs not run (vector store unavailable)

## Evidence (m5-air, read-only, Claude 2026-11-28)

- Slack job `0f383153` (`make test-all`, started 18:28 2026-11-27): Python 3007 passed, 2 skipped; BATS stages
  `test` and `test-bin` complete; `[k3dm-test-metrics] 7001 cases, 92 failed`; `make: *** [test-all] Error 2`.
  The previous hub test-all job `16aadbe5` also failed (rc 124, timeout) with the same 55 PyYAML messages.
- 55 of 92 failures print `no python3 with PyYAML found (tried: /opt/homebrew/bin/python3, … /usr/bin/python3); set
  K3DM_TEST_PYTHON3` (e.g. `scripts/tests/lib/ci_workflow_no_stage2.bats:34`). On m5: `/opt/homebrew/bin/python3`
  3.15.2 and `/usr/bin/python3` 3.9.6 both `ModuleNotFoundError: No module named 'yaml'`; brew has `libyaml` only.
  On m4: PyYAML in `~/Library/Python/3.15/lib/python/site-packages`.
- 37 other failures, not yet read: 17 `hub snapshot:` cases (1700–1732), `_acg_resolve_provider … k3s-hostinger`
  (371), `configure_vault_app_auth_for_context` (2152–2153), `deploy_observability renders deploy/hub by default` (24),
  and others. The m5 working checkout is `k3d-manager-v1.46.0` at `d5c16fb08`, behind origin by 282; which checkout the
  webhook job ran is not yet confirmed.

## Next

1. Operator: install PyYAML for the hub's Python (e.g. `brew install pyyaml`, or a user-site install as on m4), then
   rerun test-all.
2. Claude: read the remaining 37 after the rerun; split real failures into their own docs.
3. Consider a preflight in `test-all` that fails fast with one clear line when no PyYAML python exists.
