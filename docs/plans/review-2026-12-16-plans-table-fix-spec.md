# Blind spec review — release plans table fix (read-only, change no files)

**Status:** READY — 2026-12-16 (Claude)
**Reviewers:** Neon (`gemini-4-neon-medium`) and Fable, each blind. Do not read another review's output, `docs/assets/` or `memory-bank/`.
**Approval:** operator, standing rule for review runs
**Intent approval words:** "next review just go to fable/neo and send intents back to me. this does not need to ask approval" (2026-12-15)
**Intent approved:** operator, 2026-12-15
**Intent:** An independent reviewer checks that the fix makes the release plans table stop asking the operator to approve finished or non-dispatchable plans, reads intent approval correctly, and is fully tested, before anything is built.

Review the "Recurrence, 2026-12-16" and "Fix spec (rev 1)" sections of
`docs/bugs/2026-11-27-release-dashboard-counts-child-specs-as-plans.md` against `bin/k3dm-vectordb-metrics` (plan
section), its tests (`scripts/tests/bin/test_vectordb_bug_metrics.py`, `scripts/tests/bin/test_dashboard_queries.py`,
`scripts/tests/plugins/grafana_dashboard_bugs.bats`) and the dashboard (`scripts/etc/argocd/platform-ops/grafana-dashboard-bugs.yaml`).
You may run the script's `_plan_metrics` on the real `docs/plans/*.md` files read-only.

Report, each with file:line and severity (blocker / should-fix / nit):
1. Correctness of child detection and parent roll-up across every header form actually used in `docs/plans/` (count them);
   parents of parents; children in another release; a child naming a missing parent.
2. Whether the dashboard panel's query and transformations still render (labels/values it filters on, e.g. hiding implemented rows).
3. Spec approval / intent blocker / Waiting on rules: false positives on older plans; text cleaning.
4. Tests: each must_not red on today's code; tests that pass with the bug present; existing tests that will break.
5. Contract readers, Files, What NOT to do, Acceptance intents.

End with a one-line verdict: ready / ready after fixes / not ready.

## Files

- `docs/bugs/2026-11-27-release-dashboard-counts-child-specs-as-plans.md`
- `bin/k3dm-vectordb-metrics`
