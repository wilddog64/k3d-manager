# Land scope check treats a Files-table directory row as one path, so files under it are "out of scope"

**Status:** OPEN — captured, not triaged
**Priority:** P3 (proposed; Neon classifies)
**Introduced by:** unknown
**Should have been caught by:** offline test
**Introducing change reviewed:** unknown
**Waiting on:** operator decision — since 2026-12-02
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
