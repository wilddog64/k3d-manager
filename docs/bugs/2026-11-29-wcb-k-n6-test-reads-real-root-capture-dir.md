# wcb capture test K_N6 reads the real `/private/var/db` capture dir (two `isolation` module copies)

**Status:** LANDED — `496a72cc` 2026-11-29 (K_N6 red pre-fix on M4 with real /private/var/db capture dir → 197 pass post-fix)
**Priority:** P3 (test-only; fails on a machine that holds a live root capture dir, passes elsewhere)
**Introduced by:** `5b1f731e` (wcb Luna fix, landed by Claude 2026-11-28)
**Should have been caught by:** review
**Introducing change reviewed:** no
**Waiting on:** live check — since 2026-11-29 (release-branch CI `lint` and pytest green on the pushed SHA)
**Prior art:** exact-slug glob none; manual grep for "multiple capture dates" none; `make find-similar-docs` unavailable (embeddings key in locked Keychain)

## What happened

On M4, 2026-11-29 ~06:00 PST, while verifying `v1470-fix-wcb-root-unused-import`:
`scripts/tests/bin/test_wcb_capture_root.py::test_K_N6_rootchecks_keygen_twice_uses_devnull` fails with
`wcb_capture.isolation.Refused: multiple capture dates`. It fails the same way on the branch HEAD without the fix
(`a5f3dbc0`), so it is not caused by that change. The other 196 capture tests pass.

## Root cause

The test file imports `isolation` as a top-level module (`sys.path` gets `scripts/lib/wcb_capture`, `:7,:10`), while
`wcb_capture.rootchecks` uses `wcb_capture.isolation`. They are two module objects (checked:
`isolation is wcb_capture.isolation` → `False`). The `capture` fixture (`:17-26`) patches `OPERATOR_BASE` and
`ROOT_BASE` on the top-level copy only; K_N6 re-patches `OPERATOR_BASE` on `rootchecks.isolation` (`:271`) but not
`ROOT_BASE`. So `rootchecks` scans the real `/private/var/db`, finds `k3dm-capture-2026-11-28` from the live capture
sitting, sees a second date next to the fixture's, and refuses.

This is the known failure mode "tests pass (or fail) on leftover machine state". CI has no such directory, so CI stays
green and hides it.

## Fix

In K_N6, also `monkeypatch.setattr(rootchecks.isolation, 'ROOT_BASE', <fixture root base>)`; better, make the
`capture` fixture patch `wcb_capture.isolation` as well, and assert the fixture's target (the module `rootchecks`
uses) as its first step, per the test-controls rule. Check the other capture test files for the same split import.

## Acceptance

```yaml
must:
  - id: KN6-M1
    text: "test_K_N6 passes on a machine where /private/var/db/k3dm-capture-<other date> exists"
must_not:
  - id: KN6-N1
    text: "any capture test reads the real /private/tmp or /private/var/db (red on pre-fix: K_N6 on M4 2026-11-29)"
```
