# Neon review brief: land instruction guard misses memory-bank and rules.md (fix spec)

**Status:** review brief, 2026-12-21
**Repo / branch:** `k3d-manager` `k3d-manager-v1.52.0`, read only
**Intent approval words:** "next review just go to fable/neo and send intents back to me. this does not need to ask approval" (operator, 2026-12-15, standing rule for reviews)
**Intent approved:** operator, 2026-12-15
**Reviewer role:** blind, read-only; do not read `memory-bank/`, `docs/reviews/` or other review briefs

## Task

Review the fix spec in `docs/bugs/2026-12-21-dispatch-land-instruction-guard-misses-memory-bank-and-rules.md` against `bin/k3dm-codex-dispatch` (`_dispatch_instruction_files`, the `land` path) and `scripts/tests/bin/codex_dispatch_scope.bats`.

Look for: a must_not that stays green on pre-fix code; a pattern that over-matches or under-matches (case statement on the path, nested paths, `./` prefixes, renames, deletes); another file that every session loads as trusted context but the spec leaves out (give file:line of what loads it); a landed test the change breaks but the spec does not list; anything a worker cannot do under bash 3.2.

Answer: a verdict (READY, READY WITH FIXES, NOT READY), then blocking findings, then non-blocking ones, each with file:line and a proposed fix. At most 500 words. Do not change any file.

## Files

- `docs/bugs/2026-12-21-dispatch-land-instruction-guard-misses-memory-bank-and-rules.md`
- `bin/k3dm-codex-dispatch`
- `scripts/tests/bin/codex_dispatch_scope.bats`
- `.claude/hooks/handoff-on-clear.sh`
- `CLAUDE.md`
