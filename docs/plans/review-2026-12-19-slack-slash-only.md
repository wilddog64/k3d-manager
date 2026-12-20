# Blind review brief — Slack admin commands only as slash commands (rev 1)

**Status:** review brief, 2026-12-19
**Repo / branch:** `k3d-manager`, `k3d-manager-v1.51.0`, read only
**Intent approved:** operator, 2026-12-19
**Intent approval words:** "yes" (operator, 2026-12-19, to the design; spec reviews start without a separate go)
**Note:** review only; the spec's own evidence intents go to the operator after this review.
**Reviewer role:** blind, read-only; do not read other reviewers' output or `memory-bank/`; change no files

## What to review

Spec: `docs/bugs/2026-12-19-slack-admin-commands-only-as-slash-commands.md`. Background: `docs/bugs/2026-12-12-slack-bot-runs-admin-commands-from-any-app-posting-as-operator.md`.
Code: `bin/k3dm-webhook`, `scripts/lib/webhook/policy.py`, `scripts/lib/webhook/audit_vocab.py`, `workers/slack-relay/index.js`; tests named in the spec.
The choice of slash commands over a card, and the commands left uncovered, are the operator's decisions; do not report them.

## Questions

1. Is there any Slack message, or any other path that starts from `/slack/events`, that still runs an admin command after the change?
2. Can a message be read differently by the gate and by the handler?
3. Does anything that works today and is not an admin command stop working or start replying?
4. Are the changed existing tests complete, and does any lose a check it has today?
5. Is every `must_not` red on pre-fix code or its named mutant? Missing files or contract readers?

## Files

- `docs/bugs/2026-12-19-slack-admin-commands-only-as-slash-commands.md` (read only)
- all code and tests named above (read only)

## Output

A verdict (READY / READY WITH FIXES / NOT READY), then numbered findings, each with severity (blocker / should / nit),
file:line, the problem, and a concrete fix. No praise, no restating the spec.
