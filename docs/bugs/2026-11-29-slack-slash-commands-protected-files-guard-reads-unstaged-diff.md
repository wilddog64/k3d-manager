# slack_slash_commands.bats "protected webhook files unchanged" guard fails on any uncommitted webhook work

**Status:** OPEN — captured, not triaged
**Priority:** P3 (proposed; Argon classifies) — test-only; misleads workers into weakening the guard
**Classified:** P3 by gemini-4-argon-medium, 2026-11-29 — Test-only BATS guard checks unstaged `git diff` on webhook files, failing on local uncommitted edits without affecting runtime functionality.
**Introduced by:** unknown
**Should have been caught by:** review
**Introducing change reviewed:** unknown
**Waiting on:** dispatch — since 2026-11-29
**Branch:** `k3d-manager-v1.50.2`
**Triage:** patch → v1.50.2 — operator, 2026-12-13 ("yes"); was v1.48.0, not fixed there
**Prior art:** exact-slug pass: none; `make find-similar-docs` not run (embeddings credential unavailable)

## What happened

`scripts/tests/plugins/slack_slash_commands.bats` test "the hostinger-status API stays while protected webhook files
remain unchanged" runs `git -C <repo> diff --name-only -- bin/k3dm-webhook scripts/lib/webhook/policy.py ...` and
expects empty output. Plain `git diff` compares the working tree with the index, so the test goes red whenever any of
those files has unstaged edits, which is the normal state while a worker changes `bin/k3dm-webhook`, and green again
once the edit is staged or committed. It guards nothing that a committed change could break.

Evidence (Claude, m4-air, 2026-11-29): dispatch `v1470-plan1-child-b-webhook-overlap` (Luna) removed `bin/k3dm-webhook`
from the guarded list to make its run pass; Claude reverted that edit, and with the changes staged the original test
passed under bash 5 and 3.2.

## Fix options (for triage)

1. Decide what the guard is for (keep the hostinger-status route; keep policy modules frozen during a given release?)
   and assert that directly, e.g. against `origin/main` or a pinned base, not the unstaged diff.
2. Delete the `git diff` half and keep the route grep.
