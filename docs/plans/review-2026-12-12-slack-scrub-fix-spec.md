# Review brief — Slack scrubber fix spec, rev 1 (blind, read-only)

**Status:** READY — 2026-12-12 (Claude)
**Reviewers:** Fable, Astra (`gpt-6.3-astra`) and Neon (`gemini-4-neon-medium`), each blind: do not read any other
review output, `memory-bank/`, or anything under `docs/assets/` named `*-review.md`.
**Approval:** operator 2026-12-12: "then write specs, review by fable/astra/neon then send me intents"
**Intent approval words:** "then write specs, review by fable/astra/neon then send me intents" (review run only)
**Intent approved:** operator, 2026-12-12
**Intent:** An independent reviewer confirms the Slack scrubber fix spec hides every real Slack secret shape without mangling ordinary text, and that its tests would catch a broken fix.

## What to review

The fix spec inside `docs/bugs/2026-12-12-webhook-redact-misses-slack-token-shapes.md` (sections from
"Recurrence / widened finding" to the end). It adds Slack token and Slack webhook URL patterns to the shared
credential scrubber. Check it against the code, not against the spec's own claims:

- **Coverage:** every real Slack secret shape (bot, user, app-level, refresh, rotating, legacy, workflow and
  incoming-webhook URLs, any form the spec misses); does the `{6,}` floor or the path anchor let a real secret through?
- **False positives:** text the new patterns would wrongly redact in real logs, commit subjects or docs.
- **Interaction:** order inside `scrub_credentials` (key=value runs first), overlap with `_URL_USERINFO_RE`,
  surrounding punctuation (quotes, `>`, `)`), JSON-escaped forms (`\/`), URL-encoded forms.
- **Callers:** is any caller listed (or missed) under Contract readers using the scrubbed text in a way that more
  redaction could break? Is the caller list complete (grep `scrub_credentials`)?
- **Tests and mutants:** do the named tests go red on pre-fix code; is each mutant M-a..M-f caught by its named test
  and only that one; is any must_not untested?
- **Scope:** should the four other Slack scrubbers be in scope (risk of leaving them), or is out-of-scope right?

## Files

- `docs/bugs/2026-12-12-webhook-redact-misses-slack-token-shapes.md`
- `scripts/lib/webhook/redact.py`
- `scripts/tests/bin/test_redact.py`
- `scripts/lib/acceptance/runner.py`
- `bin/k3dm-dispatch-logs`
- `bin/k3dm-dispatch-metrics`
- `bin/k3dm-ask-bash`

## Rules

Read-only: no file edits, no commits, no network calls, no Keychain, no live systems. Do not print real secrets; use
made-up examples only.

## Output

Verdict READY / READY WITH FIXES / NOT READY; then findings as BLOCKING / SHOULD / NIT, each with file:line evidence
and a concrete fix. Say what you checked and found fine.
