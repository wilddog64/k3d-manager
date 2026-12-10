# Blind spec review brief — v1.49.0 plan 5 child A2 (Hermes runs the component-inventory push every 6 h)

**Status:** REVIEW BRIEF round 2 — 2026-12-06 (spec rev 2) · reviewer: Neon (blind; low-medium risk)
**Repo / branch:** k3d-manager `k3d-manager-v1.49.0`, read only
**Intent approved:** operator, 2026-12-06
**Intent approval words:** "should this be run by hermes?" / "yes" (file A2) and "go with 6 hours" (the standard blind spec review is part of writing it; the spec's own intents are approved separately)
**Role:** review — change no files, make no network request; your last message is the review.

## Files

| File | Change |
|---|---|
| `docs/plans/v1.49.0-component-inventory-a2-hermes-scheduled-push.md` (the spec under review); bin/k3dm-hermes (`_poll_cycle` ~998, `_status_due` ~504, `_load_state`/`_save_state` ~56-63, `_schedule_e2e`), scripts/lib/hermes/e2e_schedule.py, bin/k3dm-component-inventory, scripts/lib/component_inventory/render.py, scripts/etc/argocd/platform-ops/prometheusrule.yaml, scripts/tests/plugins/hermes_alert_rules.bats, scripts/tests/plugins/e2e_observability.bats, scripts/tests/hermes/, docs/howto/component-inventory.md, docs/howto/hermes.md; `docs/process/rules.md` (Acceptance block, contract readers, test controls), scripts/tests/hermes/conftest.py, docs/guides/hermes.md, scripts/etc/launchd/com.k3d-manager.hermes.plist.tmpl, scripts/tests/plugins/dev_hub.bats, scripts/tests/observability/test_kine_compaction_stalled.py, scripts/plugins/argocd.sh (~2126) | read only |

## Questions

The spec is at rev 2. Its "Rev 2 changes" section lists what a first review raised. Review the **whole spec**
against the code at this commit; do not limit yourself to the listed changes.

1. Does each rev 2 change close its problem in the code as it stands: the mid-step `_save_state` before the run, placement
   after `_publish_pr_checks()`, conftest isolation (incl. a default `K3DM_HERMES_INVENTORY_ENABLED=0`), the process-group
   kill in `_spawn`, strict `due()` / `configured_interval`? Does any change break an existing Hermes test or the conftest
   subprocess guard (`_no_sensitive_hermes_subprocesses`)?
2. Is the N3 real-child test (background grandchild, `start_new_session`, `killpg`) reliable on macOS bash 3.2 / BSD and in CI (Linux)?
3. Is every `must_not` red on pre-change code or on its named mutant? Any equivalent mutant left?
4. Are the promtool boundary assertions (12h15m / 12h16m, absent 14m / 15m) right for `for: 15m` and the evaluation interval a promtool unit test uses?
5. Contract readers: anything still missing, by grep with file:line? Any instruction that contradicts another?

## Output

A verdict (APPROVE / APPROVE WITH NITS / NEEDS FIXES / REJECT), then numbered findings: severity, file:line, problem, concrete fix. No praise. Do not edit any file.
