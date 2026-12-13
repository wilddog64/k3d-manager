# Hermes cannot send any text message from the hub, and says nothing about it

**Status:** OPEN — captured, not triaged
**Priority:** P2 (proposed; Neon classifies)
**Introduced by:** unknown
**Should have been caught by:** live check
**Introducing change reviewed:** unknown
**Waiting on:** operator decision — since 2026-12-12
**Prior art:** `docs/plans/v1.34.0-hermes-sms-pager.md` (grep) — the feature's plan; no bug doc found by slug or keyword; `make find-similar-docs` not run

## What happened

Found 2026-12-12 while answering the operator's question about a text for repair requests. Read-only presence checks on the hub, no values read.

- The two text-message items that `docs/guides/hermes.md` (SMS pager) says must be added by hand are absent on the hub. Control: the other Hermes
  items checked the same way, such as the approval and audit ones, are present. The shared mail password is present.
- `send_sms` (`scripts/lib/hermes/pager.py:27-33`) returns `False` when any item is missing. `deliver` then drops the text, but it has already
  counted it against the daily budget. Nothing is logged.
- The guide documents that the pager is off until the items exist. Nothing reports that it is off.
- No page was lost in the hub log that is still kept: 0 polls had a page to send.

Effect: a dead webhook, a stuck sensor, a failing Hermes job or a new critical security alert would reach Slack only.

## Fix options (for triage)

1. Operator adds the two items at the hub's prompt (guide, SMS pager).
2. Use the iMessage helper that power watch uses (`bin/k3dm-imessage-notify`); its recipient item is present on the hub. Not proven from Hermes on
   the hub: macOS may ask for permission first.
3. Report once in Slack when a text could not be sent.
