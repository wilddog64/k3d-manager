# Blind spec review — tw-stock-demo v0.0.21 child N rev 2 (read-only, change no files)

**Status:** READY — 2026-12-16 (Claude)
**Reviewer:** Neon (`gemini-4-neon-medium`), blind. Do not read another review's output, `docs/reviews/`, `docs/assets/` or `memory-bank/`.
**Approval:** operator, standing rule for review runs
**Intent approval words:** "next review just go to fable/neo and send intents back to me. this does not need to ask approval" (2026-12-15)
**Intent approved:** operator, 2026-12-15
**Intent:** An independent reviewer re-checks the panel speed-up (N) after its first review: the two statistics panels keep exactly today's numbers, refresh without blocking the dashboard, and existing tests are updated, not broken.

Review `docs/plans/tw-stock-demo-v0.0.21-child-n-full-history-panel-speed.md` (rev 2) against tw-stock-demo `v0.0.21`
(`/Users/cliang/src/gitrepo/personal/tw-stock-demo`, read-only, at `origin/v0.0.21`): `dashboards/tw-stock-taiex.json`,
`sql/schema.sql`, `sql/load.sql`, `sql/roles.sql`, `tests/test_assets.py`, `tests/test_sql.py`, `deploy/jobs.yaml`.
Child L (`docs/plans/tw-stock-demo-v0.0.21-child-l-index-history.md`, rev 3) is context only. Do not contact any host.

Report, each with file:line and severity (blocker / should-fix / nit):
1. Can the views change any number of panels 3 or 5 (columns materialized, CTE boundary at `s` and `pairs`, NULLs, seeds, last-row `next_close`)?
2. Refresh: every `index_bar` writer covered; `CONCURRENTLY` valid where it runs (no transaction block, unique index, first population).
3. Existing tests (F8): is the stated change to each enough, and is anything else pinned to the panel SQL?
4. Tests 1-7: each must_not red on today's code; positive controls; Test 6 measurable as written.
5. Files, Contract readers, What NOT to do, Acceptance.

End with one verdict line: ready / ready after fixes / not ready.

## Files

- `docs/plans/tw-stock-demo-v0.0.21-child-n-full-history-panel-speed.md`
