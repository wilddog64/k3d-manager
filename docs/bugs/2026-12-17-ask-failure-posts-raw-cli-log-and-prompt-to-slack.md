# A failed `/ask codex` posts the raw CLI log, including the end of the prompt, to Slack as the answer

**Status:** OPEN — captured, not triaged
**Priority:** P3 (proposed) — no secret leaked (tokens appear as `***REDACTED***`), but users see internal prompt markers and dozens of error lines instead of a short failure message
**Classified:** P3 by Neon (gemini-4-neon-medium, blind, doc only), 2026-12-20 — agrees: "Output and status-reporting hygiene on failed asks; tokens stay redacted and no secrets leak."
**Introduced by:** unknown
**Should have been caught by:** offline test (no test for a non-zero Codex exit without `last_message.txt`)
**Introducing change reviewed:** unknown
**Waiting on:** operator decision — since 2026-12-16
**Prior art:** docs/bugs/2026-10-08-ask-reply-leaks-cli-preamble.md (0.749) — read, different path (success replies leaking CLI warnings; fixed `e92d1d85`); hub job 15b12f1f top hit 0.754 `2026-10-06-ask-docs-model-failure-reported-as-success.md` (`/ask docs`, a different command)

## What happened

2026-12-16 ~18:35 PST, operator `/ask codex` (operator screenshot): the reply posted under 🤖 *codex:* began with the
tail of the prompt (`<<<END UNTRUSTED Slack thread 10c1eada42656eed>>>`, `---USER QUESTION START---`, the question,
`---USER QUESTION END---`) followed by the CLI's 401 / token-refresh error log (cause:
`docs/bugs/2026-12-17-ask-codex-sandbox-blocks-token-refresh.md`).

In `scripts/lib/webhook/agent.py:1176-1194`, when Codex leaves no final message, `raw` stays the captured console output
and is posted as the answer; the exit status is not checked, so a failure is reported as an answer.

## Fix options (for triage)

1. On a non-zero exit or a missing `last_message.txt`, post one `❌ codex failed: <short reason>` line (map known
   errors such as `token_expired`), and keep the full log in the job directory only.

Also: the failed job is recorded as a success. On m5, `webhook-jobs/67fa9481/status` = `success` (read 2026-12-16
18:45 PST, read-only), so the job record and any metric built on it count the failure as an answer.
