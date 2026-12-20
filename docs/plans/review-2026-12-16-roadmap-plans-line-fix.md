# Blind spec review — roadmap Plans line fix rev 2 (read-only, change no files)

**Status:** READY — 2026-12-16 (Claude)
**Reviewer:** Neon (`gemini-4-neon-medium`), blind. Do not read `docs/reviews/`, `docs/assets/` or `memory-bank/`.
**Approval:** operator, standing rule for review runs
**Intent approval words:** "next review just go to fable/neo and send intents back to me. this does not need to ask approval" (2026-12-15)
**Intent approved:** operator, 2026-12-15
**Intent:** An independent reviewer checks the fix that makes release plan counts come from one roadmap line before Luna builds it.

Review the "Fix spec (rev 2)" section of `docs/bugs/2026-12-16-roadmap-plan-files-drift-unchecked.md` against this repo
(read-only): `docs/roadmap.md`, `docs/plans/`, `bin/k3dm-vectordb-metrics` (`_plan_metrics`, `_PLAN_FILE_RE`),
`scripts/tests/bin/test_release_milestones_drift.py`, `.githooks/pre-commit`, `Makefile` (`check-release-milestones`),
`scripts/etc/argocd/platform-ops/grafana-dashboard-bugs.yaml`, and the tests of `_plan_metrics`.

Report, each with file:line and severity (blocker / should-fix / nit):
1. Rules: can a correct repo fail, or a drifted one pass (children, backlog, fix specs, tagged releases, patch sections, v2.x headings like `v2.2`/`v2.7.x`)?
2. Metric: every reader of the release label; history unchanged for tagged releases; reading the roadmap at the same ref.
3. Pre-commit: staged mode reads staged roadmap and staged file list; renames (`git mv`) handled.
4. Prep list: complete? Anything else that would fail `test_real_roadmap_passes` today?
5. Tests: each must_not red on today's code; positive controls; Files, contract readers, Acceptance.

End with one verdict line: ready / ready after fixes / not ready.

## Files

- `docs/bugs/2026-12-16-roadmap-plan-files-drift-unchecked.md`
