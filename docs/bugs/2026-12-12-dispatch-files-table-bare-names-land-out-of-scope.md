# Dispatch accepts bare file names in a spec's `## Files` table, then land refuses them as out of scope

**Status:** OPEN — captured, triaged 2026-12-13
**Priority:** P3 (proposed; Neon classifies)
**Classified:** P3 by Neon (gemini-4-neon-medium, blind, doc only), 2026-12-20 — agrees: "Spec-validation hygiene issue easily avoided by writing full paths in the Files table."
**Introduced by:** pre-existing
**Should have been caught by:** spec
**Introducing change reviewed:** unknown
**Triage:** patch → v1.50.1 — operator, groom 2026-12-13 ("go with your suggestion")
**Branch:** k3d-manager-v1.50.1
**Waiting on:** dispatch — since 2026-12-13
**Prior art:** not run (identifier grep: no doc on bare names in `## Files`; memory note `reference_dispatch_land_start_resume_gotchas.md` records the 2026-11-18 dirused occurrence)

## What happened

`docs/plans/v1.50.0-docs-drift-b-covers-and-weekly-digest.md` listed four docs in one Files row as
`` `docs/architecture/webhook-server.md`, `cloud-bridge.md`, `vector-store.md`, `hermes-phase1-monitoring-scope.md` ``.
`bin/k3dm-codex-dispatch start` accepted the spec (it needs only one backticked path). After a clean verification,
`land --slug v150-docs-drift-b` (m4, 2026-12-12) refused:

```
out-of-scope: docs/architecture/cloud-bridge.md
out-of-scope: docs/architecture/hermes-phase1-monitoring-scope.md
out-of-scope: docs/architecture/vector-store.md
[codex-dispatch] ERROR: task changes are out of scope
```

The spec is frozen at dispatch, so correcting it does not help; the operator approved `--allow-out-of-scope` for the
three files. Second occurrence (first: dirused M5, 2026-11-18). Two independent spec reviews (Fable, Astra) and
`/spec-review` did not flag the row.

## Fix options (for triage)

1. `dispatch start` refuses a Files entry that has no `/` when an earlier entry in the same row has one, naming the
   entry (fails before any work is done).
2. Or land resolves a bare name against the directory of the previous full path in the same row.
3. Plus a `/spec-review` checklist line: every backticked Files entry is a full repo path.
