# Bug "Waiting on" lines go stale: nothing updates or checks them after a groom, dispatch or scheduled run

**Status:** OPEN — captured, not triaged
**Priority:** P3 (proposed; Neon classifies): hygiene; the Bugs dashboard shows wrong next steps, the operator can be asked for decisions already made
**Classified:** P3 by Neon (gemini-4-neon-medium, blind, doc only), 2026-12-27 — agrees: "Doc metadata hygiene drift on the Bugs dashboard; nothing is broken and stale lines can be updated manually."
**Introduced by:** pre-existing (the Waiting on line, operator 2026-11-06, has always been hand-written)
**Should have been caught by:** offline test (no check holds the line to the Triage line)
**Introducing change reviewed:** unknown
**Waiting on:** operator decision — since 2026-12-21 (Sunday triage)
**Prior art:** exact slug: none; identifiers `Waiting on` + stale + `check-bug-status`: `docs/bugs/2026-10-25-bug-table-fix-commit-ignores-fix-commit-header.md` — read, different root cause (Fix commit column); similarity: not run (m4)

## What happened

2026-12-21 ~16:40 PST, the operator asked of the Bugs dashboard (v1.52.0 rows): "are these state correct?". Claude read
every OPEN doc triaged `carry → v1.52.0` (46 docs). Wrong or missing lines, fixed by hand in 1245f690:

- 5 said `operator decision` although the operator decided at the 12-20 groom (now `dispatch`).
- 12 kept `captured, not triaged` in Status beside a `**Triage:**` line.
- 2 had no `**Waiting on:**` line.
- 2 say `scheduled run` since 2026-12-11 and 2026-12-13; the runs they wait for were due about 12-14 and 12-16
  (shopping-cart basket rebuild; Sat/Wed e2e run after the key fix). Not yet re-read.

Kept as `operator decision`, because a real question is open: 2026-12-08 ask filing (policy), and the Neon P2 against
Claude P3 disputes (2026-12-15 ×2, 2026-12-18).

## Cause

Who writes or checks the line today:

| Event | Updates Waiting on? |
|---|---|
| `/release-groom` triage | told to (`~/.claude/skills/release-groom/SKILL.md:57`), by hand; 5 missed on 12-20 |
| `bin/k3dm-codex-dispatch start` / `land` | no (the tool never touches it) |
| a scheduled run happens | no; the line carries no due date |
| pre-commit `scripts/check-bug-status.py` (66 lines) | checks only the Status first word |

## Fix options (for triage; operator asked for all three in one doc, 2026-12-21: "yes")

1. **Pre-commit refuses contradictions** (`scripts/check-bug-status.py`): a `**Triage:**` line with Status
   `not triaged`; an OPEN bug with no Waiting on line; `operator decision` beside a `**Triage:**` line unless the line
   names the question. Would have refused every wrong line above. About 30 lines and tests.
2. **Waits get a due date:** `scheduled run — until YYYY-MM-DD (<run>)`; the dashboard shows a past date as overdue.
3. **Tools write it at the event:** `dispatch start` → `fix running`, `land` → `live check`, the groom writes
   `dispatch` with the triage. Touches `bin/k3dm-codex-dispatch`: a full spec, contract readers (dashboard parser).
