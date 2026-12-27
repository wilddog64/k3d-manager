# Land scope check treats a Files-table directory row as one path, so files under it are "out of scope"

**Status:** LANDED — `51fa76a0`, `docs/plans/v1.51.2-batch-4b-5-dispatcher.md`, checked offline by Claude 2026-12-26; was: OPEN — captured; triaged 2026-12-20 (carry → v1.52.0)
**Priority:** P2 (Neon 2026-12-05; was: P3 (proposed; Neon classifies))
**Classified:** P2 by Neon (gemini-4-neon-medium, blind, doc only), 2026-12-20 — agrees: "Repeatedly blocks valid task landings; workaround disables scope checking for the entire land."
**Triage:** carry → v1.51.1 — operator, groom 2026-12-20 (debt release: "cleanup all our debt than move on to next") (was v1.52.0; bug batches go in a patch release, operator, 2026-12-23)
**Branch:** `k3d-manager-v1.51.1`
**Introduced by:** unknown
**Should have been caught by:** offline test
**Introducing change reviewed:** unknown
**Prior art:** `make find-similar-docs` unavailable (vector store needs the dead m4 kube context); exact-slug and name scan: none; related, different root cause: `docs/bugs/2026-11-08-dispatch-land-allow-out-of-scope-lands-instruction-file-changes.md` (read, different root cause)

## What happened

m4, 2026-12-02: `bin/k3dm-codex-dispatch land --slug v148-p3-coordinator-activity` refused:

```text
out-of-scope: scripts/tests/fixtures/coord_activity/session.jsonl
out-of-scope: scripts/tests/fixtures/coord_activity/session/subagents/child.jsonl
[codex-dispatch] ERROR: task changes are out of scope
```

The plan's Files table (`docs/plans/v1.48.0-coordinator-activity-analysis.md:119`) has the row
`` `scripts/tests/fixtures/coord_activity/` | new — synthetic transcripts (incl. a `subagents/` file) ``: the files are in
scope by the spec.

Cause: land's check (`bin/k3dm-codex-dispatch:875-885`) matches each changed path against each Files token with
`case "$path" in $pattern`, a shell glob, so `scripts/tests/fixtures/coord_activity/` matches only that literal string.
The overlap check at `start` (`scripts/lib/dispatch_overlap.py` `spec_paths`/`conflicts`) treats the same directory row
as claiming every file under it (it blocked the TMPDIR fix on plan 1's `scripts/tests/bin/` row). The two gates read one
Files table two ways. Plan 1's land also needed `--allow-out-of-scope` for a file under a directory it named (spec
`**Approval:**` line, 2026-12-02).

## Fix options (for triage)

1. In land's loop, treat a pattern ending in `/` as a prefix (`$pattern*`), matching the overlap check; add a bats case
   with a directory row and a nested file (red today), plus a control that a sibling directory stays out of scope.
2. Share one Files parser between both gates (`dispatch_overlap.py` already parses rows and annotations).

## Recurrence — 2026-12-03, plan 4 (`v148-p4-waiting-queue`)

m4, 2026-12-03: land refused the seven fixtures under the spec's row `` `scripts/tests/fixtures/waiting/` ``
(`docs/plans/v1.48.0-operator-waiting-queue.md`, Files table) as out of scope; every other file matched. Verification
had passed (15/15 pytest, ruff, lint-python, nine mutants killed). Third land to hit this (plan 1, plan 3, plan 4); each
needs an operator approval for `--allow-out-of-scope`, which also stops the check from catching a genuinely
out-of-scope file in the same land.
