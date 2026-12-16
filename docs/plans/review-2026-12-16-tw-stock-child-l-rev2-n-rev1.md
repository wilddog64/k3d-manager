# Blind spec review — tw-stock-demo v0.0.21 child L rev 2 and child N rev 1 (read-only, change no files)

**Status:** READY — 2026-12-16 (Claude)
**Reviewer:** Neon (`gemini-4-neon-medium`), blind. Do not read another review's output, `docs/reviews/`, `docs/assets/` or `memory-bank/`.
**Approval:** operator, standing rule for review runs
**Intent approval words:** "next review just go to fable/neo and send intents back to me. this does not need to ask approval" (2026-12-15)
**Intent approved:** operator, 2026-12-15
**Intent:** An independent reviewer checks the index-history job (L) and the panel speed-up (N) before Luna builds them: history loads politely and keeps its progress, saved prices never change, and the two statistics panels keep exactly today's numbers while staying fast.

Review `docs/plans/tw-stock-demo-v0.0.21-child-l-index-history.md` (rev 2) and
`docs/plans/tw-stock-demo-v0.0.21-child-n-full-history-panel-speed.md` (rev 1) against tw-stock-demo `v0.0.21`
(`/Users/cliang/src/gitrepo/personal/tw-stock-demo`, read-only, at `origin/v0.0.21`): `stockdemo/parse.py`,
`stockdemo/fetch.py`, `stockdemo/index_live_load.sh`, `deploy/demo-host/app/index-live.yaml`,
`deploy/demo-host/app/kustomization.yaml`, `deploy/demo-host/deploy.sh`, `deploy/jobs.yaml`, `sql/schema.sql`,
`sql/load.sql`, `sql/roles.sql`, `dashboards/tw-stock-taiex.json`, `tests/`. You may run a local Postgres or the repo's
`make test-sql` harness read-only to measure panel queries. Do not contact the exchange or any host.

Report, each with file:line and severity (blocker / should-fix / nit):
1. L: two-digit ROC dates; pace and retries; month selection (Taipei clock, oldest-month repair); per-month atomicity and
   the two-container handoff (progress on deadline, END/exit semantics, a loader stuck forever?); insert-only; hardening;
   restore integration; overlap with the backfill.
2. N: can moving the panel SQL into materialized views change any number (window frames, ties, NULLs, the recursion's
   seed, `next_close` of the last row)? Refresh points complete (every writer of `index_bar`)? Locking during REFRESH
   while Grafana reads? Grants. Is the 200 ms / 2 s target measurable as written? Q1 and Q2.
3. Tests: each must_not red on today's code; tests that could pass with the bug present; positive controls.
4. Files, Contract readers, What NOT to do, Acceptance (interface, proves, intents) for both.

End with one verdict line per spec: ready / ready after fixes / not ready.

## Files

- `docs/plans/tw-stock-demo-v0.0.21-child-l-index-history.md`
- `docs/plans/tw-stock-demo-v0.0.21-child-n-full-history-panel-speed.md`
