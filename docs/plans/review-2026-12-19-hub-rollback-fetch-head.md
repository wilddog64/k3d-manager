# Blind review brief — hub rollback reads `FETCH_HEAD` (rev 1)

**Status:** review brief, 2026-12-19
**Repo / branch:** `k3d-manager`, `k3d-manager-v1.51.0`, read only
**Intent approved:** operator, 2026-12-15
**Intent approval words:** "next review just go to fable/neo and send intents back to me. this does not need to ask approval" (operator, 2026-12-15, standing rule for spec reviews; no separate go was asked for this one)
**Note:** review only; the spec's own evidence intents go to the operator after this review.
**Reviewer role:** blind, read-only; do not read other reviewers' output or `memory-bank/`; change no files

## What to review

Spec: `docs/bugs/2026-12-19-hub-rollback-fails-when-fetch-head-is-replaced.md`.
Code: `bin/k3dm-hub-promote` (`rollback`, `record_move`, `git_cmd`), `scripts/tests/bin/hub_promote.bats`, `scripts/lib/promote_mover.py`, `bin/k3dm-repo-sync`.

## Questions

1. Can a rollback still pick a wrong or missing record after this change (tag order, pruning, deleted tags, a tag pushed during the run, two rollbacks at once)?
2. Does anything after the read depend on `FETCH_HEAD` or on objects that the old per-tag fetch brought in (for example the old commits)?
3. Can the new refs collide with another tool, or be pushed to origin by accident?
4. Is each new test red on the current code or on its named mutant? Which existing test changes behaviour?
5. Missing files, contract readers or rollback paths?

## Files

- `docs/bugs/2026-12-19-hub-rollback-fails-when-fetch-head-is-replaced.md` (read only)
- all code named above (read only)

## Output

A verdict (READY / READY WITH FIXES / NOT READY), then numbered findings, blocking first, each with file:line and the smallest fix.
