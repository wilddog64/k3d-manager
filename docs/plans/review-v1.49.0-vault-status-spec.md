# Blind spec review brief — v1.49.0 plan 1 `vault-status` (rev 2)

**Status:** REVIEW BRIEF — 2026-12-05 · reviewer: Neon (blind; medium risk)
**Repo / branch:** k3d-manager `k3d-manager-v1.49.0`, read only
**Intent approved:** operator, 2026-12-05
**Intent approval words:** "do both as you recommended" (refresh plan 1 for dispatch; the spec's E1–E3 intents go to the operator after this review)
**Role:** review — change no files, make no network request; your last message is the review.

## Files

| File | Change |
|---|---|
| `docs/plans/v1.49.0-cloud-bridge-vault-health.md`; `scripts/lib/webhook/cloud_actions.py`; `bin/k3dm-webhook` (`:340-505`, `:2630-2650`, `:3025-3060`); `scripts/lib/webhook/status.py` (`:455-560`); `scripts/lib/webhook/notify_routes.py`; `bin/k3dm-cloud-bridge`; `bin/k3dm-cloud-request`; `scripts/tests/bin/test_cloud_bridge.py`, `test_notify_routes.py`, `test_diagnostics_all_pods.py`; `scripts/tests/plugins/slack_slash_commands.bats`; `docs/howto/cloud-session-requests.md`; `docs/architecture/cloud-bridge.md` | read only |

## Questions

1. Security: can any request reach a probe other than the five fixed ones, another context, or a write/exec path? Is
   the seal-status field allowlist and the 4096-byte cap enough to keep secrets and identifiers out?
2. Truthfulness: can the `overall` / `unknown` rules ever report `healthy` or `sealed` without a measurement? Is the
   900 s watchdog freshness right for a `*/5` schedule?
3. Are Files and Contract readers complete (every reader of `ACTION_ALLOWLIST`, `_validate_diagnostics_request`,
   `_run_cluster_diagnostics`)? Will every `must_not` go red on the pre-fix code as specified? Are the mutants enough?
4. Is the worker gate runnable without network or cluster?

## Output

A verdict (APPROVE / APPROVE WITH NITS / NEEDS FIXES / REJECT), then numbered findings: severity, file:line, problem,
concrete fix. No praise.
