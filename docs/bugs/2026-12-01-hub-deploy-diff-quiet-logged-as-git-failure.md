# hub-deploy prints "git command failed (1)" whenever the release changed watched files

**Status:** OPEN — captured, not triaged
**Priority:** P3 (Neon 2026-12-05; was: P3 (proposed; Argon classifies))
**Triage:** v1.49.0 hub-deploy batch (with keychain-locked ok) — operator, 2026-12-05 ("approved"; Neon classification docs/reviews/2026-12-05-v149-bug-triage-neon-classification.md)
**Branch:** k3d-manager `k3d-manager-v1.49.0`
**Classified:** P3 by Fable (claude-fable, blind; agy unusable: login keychain locked), 2026-12-01
**Introduced by:** unknown (the `_run_command --soft -- git diff --quiet` lines in `bin/k3dm-hub-deploy` arrived by v1.44.0, `46ec5b36`)
**Should have been caught by:** review
**Introducing change reviewed:** unknown
**Waiting on:** dispatch — since 2026-12-05
**Prior art:** `docs/bugs/2026-11-22-restart-webhook-prints-transient-bootstrap-error.md` (not run: find-similar-docs had no embeddings credential; grep of docs/bugs for "diff --quiet" + hub-deploy found none) — read, different message, same pattern (a success that reads like a failure)

## What happened

Operator `make hub-deploy REF=52e7254a` on m5-air, 2026-12-01 ~23:15Z (deploy/hub eddb948..52e7254). The run succeeded
(`appsets-check ok; platform-ops ok; ... agents restarted`) but printed twice:

    git command failed (1): git -C .../k3d-manager diff --quiet eddb9488... 52e7254a... -- scripts/etc/argocd/applicationsets/
    git command failed (1): git -C .../k3d-manager diff --quiet --no-renames eddb9488... 52e7254a... -- bin/k3dm-webhook bin/k3dm-cloud-bridge scripts/lib/webhook/ scripts/lib/hermes/

`bin/k3dm-hub-deploy:200` and `:315` run `git diff --quiet` through `_run_command --soft`, whose failure message
(lib-foundation `_run_command`) is printed for any non-zero exit. For `git diff --quiet`, exit 1 means "the trees
differ" — the expected answer on any release that touches those paths — so every such deploy prints a false failure
right before the step it gates (appset reapply, webhook restart). Correction (Fable classification, verified by Claude 2026-12-01): a real error is NOT confused with "differs": `bin/k3dm-hub-deploy:203`
and `:317` stop the deploy on any exit other than 1, and the message carries the real code (`(128)`, not `(1)`). Only
the exit-1 line is noise.

## Fix options (for triage)

- Call `git diff --quiet` directly (no `_run_command`) and branch on 0 / 1 / other, failing or warning on >1.
- Or a `_run_command` quiet flag for expected exit codes, upstream in lib-foundation first.

## Recurrence

- 2026-12-09, `make hub-deploy REF=aac591fb` on m5 (4c801d4..aac591f): same line for the webhook watch list
  (`bin/k3dm-webhook bin/k3dm-cloud-bridge scripts/lib/webhook/ scripts/lib/hermes/`), then a correct restart and a
  clean summary. Still triaged into the v1.49.0 hub-deploy batch, not yet dispatched.
