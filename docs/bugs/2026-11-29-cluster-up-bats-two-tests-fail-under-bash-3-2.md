# Two `acg-up` BATS tests fail under macOS bash 3.2 (pass under bash 5)

**Status:** CLOSED — won't fix (operator, 2026-12-27): still in the code (scripts/tests/bin/cluster_up.bats:523,1252), visible when it happens and harmless; a recurrence that hurts opens it again
**Priority:** P3 (test-only; CI and the hub run bash 5, where both pass)
**Classified:** P2 by gemini-4-argon-medium, 2026-11-29 — Two acg-up BATS tests fail under macOS bash 3.2 (indicating potential bash 3.2 incompatibility), with putting Homebrew bash 5 first in PATH as a workaround.
**Introduced by:** unknown
**Should have been caught by:** offline test
**Introducing change reviewed:** unknown
**Branch:** `k3d-manager-v1.50.2`
**Triage:** close — operator, 2026-12-27 (was: patch → v1.50.2)
**Prior art:** `docs/bugs/2026-10-04-cluster-up-keycloak-reverse-tunnel-rerun-false-failure.md` (exact-slug glob; `find-similar-docs` unavailable: embeddings key unreadable, Keychain locked) — read, different root cause (closed functional fix, not a shell-version failure)

## What happened

Found by Claude on m4-air, 2026-11-29, while checking the lib-foundation v0.5.13 subtree pull (`e7d3709b`).
`scripts/tests/bin/cluster_up.bats` run with
`env -i HOME="$HOME" PATH="/usr/bin:/bin:/opt/homebrew/bin" TMPDIR="$TMPDIR" bash --norc --noprofile -c 'bats …'`
(bash 3.2.57) fails:

- `acg-up dry-run previews core and never crosses the Step 4 seam` — `cluster_up.bats:515`, `[ "$status" -eq 0 ]` failed
- `acg-up Keycloak reverse tunnel helper accepts a non-zero HTTP status` — `cluster_up.bats:1222`, `[ "${status}" -eq 0 ]` failed

The same two fail on the commit before the pull (`00a87eb2`), so the pull did not cause them. With `/opt/homebrew/bin`
first (bash 5.3.20) the same files pass (125/125 with `dry_run.bats`, `cluster_down.bats`,
`system_overrides_redaction.bats`).

## Why it matters

`bin/acg-up` and its helpers can run under macOS `/bin/bash` 3.2 on the M4 (repo rule: bash 3.2 compatible). A test that
only fails there may be a real 3.2 incompatibility in the code under test, not just in the test. Not yet diagnosed.

## Not done

No root-cause work; capture only, for triage.
