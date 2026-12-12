# Process: "Waiting on" names its owner; `operator decision` only with a recorded question

**Status:** STUB — 2026-12-11; for the Sunday 2026-12-13 `/release-groom` (process work; the groom decides the slot)
**Filed:** 2026-12-11, by Claude
**Approval:** operator 2026-12-11, "yes" to "Should I write the 'Waiting on must name its owner' change as a spec for
Sunday's groom, and fix the Hostinger doc's line now?"
**Intent approved:** pending

## Problem (measured 2026-12-11, open bugs in `docs/bugs/`)

The operator asked whether the Hostinger P0 (`2026-12-10-hostinger-monitoring-and-nodeports-open-on-public-ipv4.md`)
still needed their call. Its line said `operator decision`, but the remaining work was a spec owed by Claude plus one
operator action. Across the repo:

| Measure | Count |
|---|---|
| Open bugs with a Waiting on line | 159 |
| …saying `operator decision` | 81 |
| …of those, only captured and not triaged (no question was asked) | 55 |
| …of those, whose note says Claude owes the work | 2 |
| Open bugs whose `— since` date the dashboard drops (text after the date) | 14 |
| Open bugs with a word outside the allowed list (`invalid`) | 1 |

Causes:
- `/bugfix` and `scripts/lib/acceptance/drafts.py:141` write `operator decision` as the capture default, so the word
  means "not yet looked at" more often than "a question is waiting for you".
- The line holds one word, so a bug with blockers owned by different people shows only one.
- `scripts/lib/hermes/prior_art.py:174-181` accepts only an exact ISO date after `— since `; any note after the date
  turns the date into `-` silently.

## Proposed change (to confirm at groom)

1. Add `triage` to the allowed words; it becomes the capture default (`/bugfix`, `drafts.py`). The 55 untriaged
   docs move to `triage`.
2. `operator decision` requires the question: `**Waiting on:** operator decision — since YYYY-MM-DD` plus a header
   line `**Question:** asked YYYY-MM-DD: "<question>"`. `scripts/check-bug-status.py` (pre-commit) refuses an
   `OPEN` doc with `operator decision` and no `**Question:**` line.
3. Several blockers: the Waiting on word names the next step; a `**Blockers:**` header line lists each blocker with
   its owner (`— Claude`, `— Luna`, `— operator`). First used on the Hostinger doc, 2026-12-11.
4. The Waiting on line stays strict (word, optional `— since` date, nothing after); pre-commit refuses trailing text
   so the dashboard never drops a date silently. The 14 affected docs move their notes to `**Blockers:**`.
5. Bugs dashboard: a "waiting on you" view = `operator decision` rows with their `**Question:**` text.

## Contract readers (grep 2026-12-11; full list with file:line owed in the full spec)

- `scripts/lib/hermes/prior_art.py:155-185` (allowed words, date parsing).
- `scripts/etc/argocd/platform-ops/grafana-dashboard-bugs.yaml` (Bugs table).
- `scripts/lib/acceptance/drafts.py:141` (writer of the default).
- `scripts/check-bug-status.py` (pre-commit; new rule).
- `~/.claude/skills/bugfix/SKILL.md` (capture template, in the claude-settings repo).
- `docs/process/rules.md` "Waiting on line" and the CLAUDE.md / AGENTS.md / GEMINI.md shared blocks
  (`bin/k3dm-check-agent-docs` checks drift).
- Tests: `scripts/tests/bin/test_prior_art.py`, `test_vectordb_bug_metrics.py`, `test_operator_acceptance_live.py`.

## Open for the full spec

- Migration of about 70 docs in one commit (script, reviewed diff) vs as each bug moves.
- Whether `triage` docs also need the `— since` date (for the 7-day triage trigger).
