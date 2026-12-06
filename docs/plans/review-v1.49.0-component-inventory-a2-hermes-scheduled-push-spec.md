# Blind spec review brief — v1.49.0 plan 5 child A2 (Hermes runs the component-inventory push every 6 h)

**Status:** REVIEW BRIEF — 2026-12-06 · reviewer: Neon (blind; low-medium risk)
**Repo / branch:** k3d-manager `k3d-manager-v1.49.0`, read only
**Intent approved:** operator, 2026-12-06
**Intent approval words:** "should this be run by hermes?" / "yes" (file A2) and "go with 6 hours" (the standard blind spec review is part of writing it; the spec's own intents are approved separately)
**Role:** review — change no files, make no network request; your last message is the review.

## Files

| File | Change |
|---|---|
| `docs/plans/v1.49.0-component-inventory-a2-hermes-scheduled-push.md` (the spec under review); bin/k3dm-hermes (`_poll_cycle` ~998, `_status_due` ~504, `_load_state`/`_save_state` ~56-63, `_schedule_e2e`), scripts/lib/hermes/e2e_schedule.py, bin/k3dm-component-inventory, scripts/lib/component_inventory/render.py, scripts/etc/argocd/platform-ops/prometheusrule.yaml, scripts/tests/plugins/hermes_alert_rules.bats, scripts/tests/plugins/e2e_observability.bats, scripts/tests/hermes/, docs/howto/component-inventory.md, docs/howto/hermes.md; `docs/process/rules.md` (Acceptance block, contract readers, test controls) | read only |

## Questions

1. Can the new step stall, crash or slow the Hermes cycle in any path (state save timing, exceptions in `configured_interval`, a hung child that ignores SIGTERM after `timeout`)? Does `subprocess.run(timeout=…)` kill the child on timeout, and is a grandchild (kubectl/helm) left behind?
2. Is "set `inventory_last_attempt` before `run`" persisted before a crash, given when `_poll_cycle` calls `_save_state`?
3. Is the alert expression right for how the hub Prometheus stores Pushgateway series (`honor_labels`, `job`/`exported_job`), and does `max(...)` behave across the label sets? Does `for: 15m` plus 12 h fit a 6 h interval and the Pushgateway's replay of the last push?
4. Is each `must_not` red on pre-change code or by its named mutant? Is any untestable as written?
5. Contract readers: grep for every reader/writer of Hermes state keys, the new env vars, `prometheusrule.yaml` groups and the Pushgateway job; anything missing?
6. Anything in Files missing (e.g. a test that pins the list of `_poll_cycle` steps or the rule-file group count).

## Output

A verdict (APPROVE / APPROVE WITH NITS / NEEDS FIXES / REJECT), then numbered findings: severity, file:line, problem, concrete fix. No praise. Do not edit any file.
