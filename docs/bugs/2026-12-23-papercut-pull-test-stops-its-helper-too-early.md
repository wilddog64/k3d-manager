# The papercut pull test stops its helper before the helper has started

**Status:** OPEN
**Priority:** P3
**Classified:** P3 by Neon (gemini-4-neon-medium, blind, doc only), 2026-12-27 — agrees: "Test-only timing bug where the timeout is shorter than Python startup; the production program has no fault."
**Severity:** Low
**Introduced by:** decd29f0 (v1.50.0)
**Should have been caught by:** review
**Introducing change reviewed:** unknown
**Waiting on:** operator decision — since 2026-12-23
**Prior art:** exact-slug search only, no match; `make find-similar-docs` could not run (the Keychain is locked on the m4).

## Symptom

`test_pull_failure_dry_run_and_file_modes` in `scripts/tests/bin/test_papercut_pull.py` fails on the m4, also alone and also without other changes:
`FileNotFoundError: …-child.pid`.

## Cause

The test gives the helper `ssh-reap` a time limit of 0.05 seconds (`K3DM_PULL_TIMEOUT="0.05"`). The helper is a Python script, and Python alone needs about 0.15 seconds to start here (measured 2026-12-23, three runs: 0.14, 0.15, 0.15).
The program stops the helper on time, as it must, but the helper has not written its process id yet, and the test reads that file. The program has no fault.

## Fix

Give this one case a longer limit (1 second is enough), or write the process id from a `/bin/sh` helper, and wait for the file before the test reads it.
