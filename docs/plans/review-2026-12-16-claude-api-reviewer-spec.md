# Blind spec review — Claude API blind reviewer, rev 2 (read-only, change no files)

**Status:** READY — 2026-12-16 (Claude)
**Reviewer:** Neon (`gemini-4-neon-medium`), blind. Do not read `docs/assets/`, `memory-bank/` or any review output.
**Approval:** operator, standing rule for review runs
**Intent approval words:** "next review just go to fable/neo and send intents back to me. this does not need to ask approval" (2026-12-15)
**Intent approved:** operator, 2026-12-15
**Intent:** An independent reviewer checks that the API reviewer tool is safe with the key, correct against the documented API, cheap to run, and actually wired into the review routine, before anything is built.

Review `docs/plans/v1.48.0-claude-api-blind-reviewer.md` (rev 2) against the repo: `bin/k3dm-dispatch-stall-diagnose`
(existing key reader), `bin/k3dm-dispatch-metrics`, `scripts/etc/agent/codex-model-prices.json`,
`scripts/etc/argocd/platform-ops/grafana-dashboard-agent-cost.yaml`, `docs/process/rules.md`, the `shared:` blocks of
`CLAUDE.md`/`AGENTS.md`/`GEMINI.md`, and whatever file `make install-pytest-venv` installs from. Take the spec's
"Verified API facts" section as given (checked against Anthropic's docs today).

Report, each with file:line and severity (blocker / should-fix / nit):
1. Key safety: any path where the key can reach argv, env, logs, ledger, output or a child process.
2. Correctness of the request and every stop_reason / error path; exit codes; cost guard maths; no silent truncation.
3. Ledger, metrics and dashboard: every reader of a new event or series listed; names collide with nothing.
4. Process integration (change 9): does the routine really default to the tool; fallback rules; drift check.
5. Tests: each must_not red on today's code; SDK stubbed from a real response shape; missing tests.
6. Files, Contract readers, What NOT to do, Acceptance (`interface` present?), and the open question.

End with a one-line verdict: ready / ready after fixes / not ready.

## Files

- `docs/plans/v1.48.0-claude-api-blind-reviewer.md`
