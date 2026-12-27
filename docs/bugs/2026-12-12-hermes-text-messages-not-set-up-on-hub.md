# Hermes cannot send any text message from the hub, and says nothing about it

**Status:** LANDED — `4a212971` on `k3d-manager-v1.51.2`, 2026-12-26 (Luna, one fault repaired by Claude; HT-E1 passed: 754 Hermes tests, 15 of 15 deliberate faults found); HT-E2 after the hub deploy
**Priority:** P2 (proposed; Neon classifies)
**Classified:** P2 by Neon (gemini-4-neon-medium, blind, doc only), 2026-12-20 — agrees: "Urgent text paging is silently disabled on the hub, though Slack still delivers alerts."
**Introduced by:** unknown
**Should have been caught by:** live check
**Introducing change reviewed:** unknown
**Triage:** carry → v1.51.1 — operator, groom 2026-12-20 (debt release: "cleanup all our debt than move on to next") (was v1.52.0; bug batches go in a patch release, operator, 2026-12-23)
**Branch:** `k3d-manager-v1.51.1`
**Waiting on:** hub deploy — since 2026-12-26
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

## Operator decisions (2026-12-12)

Asked by Claude, with recommendations: (1) iMessage or the email-to-text route; (2) no texts 11 PM to 7 AM, a repair still waiting at 7 is texted
then, with hub-restart and webhook repairs texting at any hour; (3) one text when a repair is offered, one reminder after 4 hours, then no more;
(4) Hermes's other urgent alerts (webhook down, stuck check, Hermes job failing, new security alerts) use the same route.

Operator, verbatim: "1. iMessage for sure 2. Only day time 3, and 4 as you recommeded"

Reading for the spec:

- Route: iMessage only.
- **No text of any kind from 11 PM to 7 AM hub local time.** "Only day time" replaces the recommended exceptions for hub-restart and webhook repairs,
  and it also covers the urgent alerts of point 4. At 7 AM, what is still open is texted; what has cleared is not. Slack is unchanged at night.
- One text per offered repair and one reminder 4 hours later if it is still waiting. Approval stays in Slack; a reply to a text is never an approval.

The spec is written after the fix in `2026-12-12-hermes-withdraws-repair-and-says-resolved-while-fault-remains.md` is specified, because both change
`bin/k3dm-hermes`. These answers do not approve evidence intents or a dispatch.

## Live test on the hub (2026-12-26, operator: "yes")

A one-time launchd job on the M5 (macOS 27.3) ran the same Python path as Hermes (`/opt/homebrew/opt/python@3.14/bin/python3.14`), and that called
`bin/k3dm-imessage-notify`. The job and its files are removed; Hermes was not changed.

- 16:28:07 to 16:31:54: ten permission probes ended with `-1712` (timeout), about 25 s apart.
- 16:32:09: the probe passed. 16:32:10: one text sent, exit 0, so the recipient was read from the Keychain without a prompt.
- Exit 0 means that Messages took the text. The operator confirmed that it arrived on the phone.

For the spec: until the permission exists, each send blocks for up to 30 s and fails. Hermes must treat that as a text that was not sent.
