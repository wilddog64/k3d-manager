# Neon review brief: /ask wrapper path-word spellings (v1.52.0 batch B1), rev 3

**Status:** review brief, 2026-12-20
**Repo / branch:** `k3d-manager`, `k3d-manager-v1.52.0`, read only
**Intent approval words:** "next review just go to fable/neo and send intents back to me. this does not need to ask approval" (operator, 2026-12-15, standing rule for reviews)
**Intent approved:** operator, 2026-12-15
**Reviewer role:** blind, read-only; do not read `memory-bank/`, `docs/reviews/` or other review briefs

## Task

Review `docs/plans/fix-ask-bash-path-word-spellings.md` against `bin/k3dm-ask-bash` and `scripts/tests/bin/ask_bash_scope.bats`, and the bug it fixes.

Look for: another spelling that still hides a path after the new check (try to find one, and say which rule misses it); a command /ask agents need that the new rule refuses; a must_not that stays green on its named mutant; a bash 3.2 problem; anything a worker cannot do without guessing.

Answer: a verdict (READY, READY WITH FIXES, NOT READY), then blocking and non-blocking findings, each with file:line and a proposed fix. At most 500 words.

This is rev 3 after your rev 1 and rev 2 reviews (both NOT READY; saved under `docs/reviews/`). Check that each finding of both is closed, and try again to find a spelling that hides a path or an everyday command that rev 3 would refuse.

## Files

- `docs/plans/fix-ask-bash-path-word-spellings.md`
- `docs/bugs/2026-12-10-ask-bash-scope-check-bypassed-by-backslash-brace-and-split-dot-paths.md`
