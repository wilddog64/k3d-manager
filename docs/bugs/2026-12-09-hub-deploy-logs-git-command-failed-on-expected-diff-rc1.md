# hub-deploy prints "git command failed (1)" when the webhook-change check finds changes (expected rc 1)

**Status:** OPEN — captured, not triaged
**Priority:** P3 (proposed; Neon classifies) — misleading log line only; the restart it gates ran correctly
**Introduced by:** unknown
**Should have been caught by:** review
**Introducing change reviewed:** unknown
**Waiting on:** operator decision — since 2026-12-09
**Prior art:** not run (exact-slug `*hub-deploy*git*` no match; embeddings credential rc 36)

## What happened

`make hub-deploy REF=aac591fb` on m5 (2026-12-09, operator paste) printed
`git command failed (1): git -C … diff --quiet --no-renames 4c801d4… aac591f… -- bin/k3dm-webhook bin/k3dm-cloud-bridge scripts/lib/webhook/ scripts/lib/hermes/`
and then, correctly, `restarted webhook … and cloud-bridge` and a clean summary line.

`bin/k3dm-hub-deploy:315` runs `git diff --quiet` through `_run_command --soft`; rc 1 from `diff --quiet` means "the
watched files changed", which is the answer the check wants, but `_run_command` logs every non-zero exit as a failure.
An operator reading the promote output sees a failure that is not one.

## Fix direction (for triage)

Run that one `git diff --quiet` directly (no `_run_command`), or pass a quiet flag, and treat rc 0 / 1 as answers and
rc > 1 as the real error.
