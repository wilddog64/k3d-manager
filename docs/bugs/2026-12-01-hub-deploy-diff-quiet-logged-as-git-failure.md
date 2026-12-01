# hub-deploy prints "git command failed (1)" whenever the release changed watched files

**Status:** OPEN — captured, not triaged
**Priority:** P3 (proposed; Argon classifies)
**Introduced by:** unknown (the `_run_command --soft -- git diff --quiet` lines in `bin/k3dm-hub-deploy` arrived by v1.44.0, `46ec5b36`)
**Should have been caught by:** review
**Introducing change reviewed:** unknown
**Waiting on:** operator decision — since 2026-12-01
**Prior art:** `docs/bugs/2026-11-22-restart-webhook-prints-transient-bootstrap-error.md` (not run: find-similar-docs had no embeddings credential; grep of docs/bugs for "diff --quiet" + hub-deploy found none) — read, different message, same pattern (a success that reads like a failure)

## What happened

Operator `make hub-deploy REF=52e7254a` on m5-air, 2026-12-01 ~23:15Z (deploy/hub eddb948..52e7254). The run succeeded
(`appsets-check ok; platform-ops ok; ... agents restarted`) but printed twice:

    git command failed (1): git -C .../k3d-manager diff --quiet eddb9488... 52e7254a... -- scripts/etc/argocd/applicationsets/
    git command failed (1): git -C .../k3d-manager diff --quiet --no-renames eddb9488... 52e7254a... -- bin/k3dm-webhook bin/k3dm-cloud-bridge scripts/lib/webhook/ scripts/lib/hermes/

`bin/k3dm-hub-deploy:200` and `:315` run `git diff --quiet` through `_run_command --soft`, whose failure message
(lib-foundation `_run_command`) is printed for any non-zero exit. For `git diff --quiet`, exit 1 means "the trees
differ" — the expected answer on any release that touches those paths — so every such deploy prints a false failure
right before the step it gates (appset reapply, webhook restart). A real error (exit 128) takes the same "differs"
branch and prints the same text, so the two cannot be told apart from the output.

## Fix options (for triage)

- Call `git diff --quiet` directly (no `_run_command`) and branch on 0 / 1 / other, failing or warning on >1.
- Or a `_run_command` quiet flag for expected exit codes, upstream in lib-foundation first.
