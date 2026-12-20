# Blind review brief — daily Slack reminder for open P0 and P1 bugs (rev 1)

**Status:** review brief, 2026-12-19
**Repo / branch:** `k3d-manager`, `k3d-manager-v1.51.0`, read only
**Intent approved:** operator, 2026-12-19
**Intent approval words:** "yes" (operator, 2026-12-19, to writing the spec; spec reviews start without a separate go)
**Note:** review only; the spec's own evidence intents go to the operator after this review.
**Reviewer role:** blind, read-only; do not read other reviewers' output or `memory-bank/`; change no files

## What to review

Spec: `docs/bugs/2026-12-19-open-p0-and-p1-bugs-have-no-daily-slack-reminder.md`.
Parent spec (not built yet): `docs/bugs/2026-12-19-open-p0-and-p1-bugs-not-raised-at-session-start.md`.
Code: `bin/k3dm-hermes` (`_refresh_index`, `_index_ref`, `_poll_cycle`), `scripts/lib/hermes/docs_drift.py`, `scripts/lib/hermes/slack.py`,
`scripts/lib/hermes/prior_art.py`, `scripts/tests/hermes/`.
That the reminder is wanted, the limits (P0 1 day, P1 3 days) and "every day until closed" are the operator's decisions; do not report them.

## Questions

1. Can a due bug be missing from the message, or a closed one be in it (which branch is read, fetch failure, release change, time zone, day change)?
2. Can a failure look like a quiet day, or a failed post be lost?
3. Can it post more than once a day, or break or slow down the Hermes cycle?
4. Can text from a doc, or a secret, reach Slack or a log?
5. Which existing Hermes tests change behaviour? Is every `must_not` red on its named mutant? Missing files or contract readers?

## Files

- `docs/bugs/2026-12-19-open-p0-and-p1-bugs-have-no-daily-slack-reminder.md` (read only)
- all code named above (read only)

## Output

A verdict (READY / READY WITH FIXES / NOT READY), then numbered findings, each with severity (blocker / should / nit),
file:line, the problem, and a concrete fix. No praise, no restating the spec.
