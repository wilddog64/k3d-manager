# Alert analysis in Slack shows literal `**` around its headings

**Status:** OPEN — captured 2026-12-14, not triaged
**Priority:** P3 (cosmetic; the text is readable)
**Classified:** P3 by Neon (gemini-4-neon-medium, blind, doc only), 2026-12-20 — agrees: "Purely cosmetic Markdown-to-Slack bold formatting mismatch; text remains readable."
**Introduced by:** unknown
**Should have been caught by:** live check
**Introducing change reviewed:** unknown
**Waiting on:** operator decision — since 2026-12-14
**Prior art:** `docs/bugs/2026-10-31-ai-analysis-filter-withholds-whole-prose-lines.md` (by grep) — read, different root cause (that one withholds lines; this one is formatting)

## Symptom

The test alert for the alert-intake live check (2026-12-15 01:40Z, `ArgoCDAppDegraded` / `demo-alert-intake`)
posted to #grafana-notification with `**Diagnosis:**` and `**Most likely next step / fix:**` shown with the
asterisks, as plain text. Slack's own format bolds with a single `*`.

## Likely cause

The headings come from the model's reply, which uses Markdown `**bold**`; the webhook passes the reply to Slack
without converting it. No webhook code writes `**Diagnosis:**` (`grep` of `bin/k3dm-webhook`, 2026-12-14).

## Fix direction (for triage)

Convert `**text**` to `*text*` in the analysis text before posting, or ask the model for Slack format.
