# Slack thread `cleanup-stale-sandbox` runs under the parent thread's job id

**Status:** LANDED — `a8d97fde`, v1.51.2 batch 6, checked offline by Claude 2026-12-26; was: OPEN — captured; triaged 2026-12-20 (carry → v1.52.0)
**Priority:** P2 (Neon 2026-12-05; was: P3 (proposed; Neon classifies))
**Classified:** P2 by Neon (gemini-4-neon-medium, blind, doc only), 2026-12-20 — agrees: "Overwrites parent job status and mixes ledger attribution; workaround is inspecting raw job logs."
**Triage:** carry → v1.51.1 — operator, groom 2026-12-20 (debt release: "cleanup all our debt than move on to next") (was v1.52.0; bug batches go in a patch release, operator, 2026-12-23)
**Branch:** `k3d-manager-v1.51.1`
**Introduced by:** pre-existing
**Should have been caught by:** unknown
**Introducing change reviewed:** unknown
**Prior art:** none above threshold — slug glob found nothing; `make find-similar-docs` unavailable (vector store needs the local cluster), so similarity was not run

## What happened

Reported by the plan 2 worker (Luna, v148-p2-command-ledger correction round, 2026-12-02) as an out-of-scope file;
Claude moved it out of the worktree and confirmed it on m4 against the plan 2 tree (`bin/k3dm-webhook` thread
dispatch, `elif cmd == "cleanup-stale-sandbox":`): the thread command starts `_run_stale_sandbox_cleanup` with
the parent `job_id`. The neighbouring thread commands (for example `cluster-down`) create a `new_job_id`, call
`_copy_thread_context(job_id, new_job_id, channel_id)` and run under the child id.

Effect: the cleanup's status, output and ledger events share the parent thread anchor's job record, so a reader
(job status, the command ledger, notifications) cannot tell the cleanup apart from the anchor.

## Fix options (for triage)

- Give the cleanup a child job id like the other thread commands, persist its action and thread context, and keep
  the parent as the thread anchor; tests for the child status, routing and retry.
