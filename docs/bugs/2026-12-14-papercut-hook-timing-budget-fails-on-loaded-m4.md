# Paper-cut hook timing test fails on a loaded m4 and blocks lands

**Status:** OPEN — captured 2026-12-14, not triaged
**Priority:** P3 (test-only; the hook itself is unchanged, but the test blocks a land gate)
**Introduced by:** 9be208c4
**Should have been caught by:** review
**Introducing change reviewed:** unknown
**Waiting on:** operator decision — since 2026-12-14
**Prior art:** `make find-similar-docs` (not run: vector store unavailable, kube context missing); exact-slug glob — none above threshold

## Symptom

`scripts/tests/bin/test_papercut_hook.py::test_settings_templates_and_budget` asserts that the median of ten hook
process starts is under 40 ms (`budget_ms = 40.0`, line 273; assert at line 286). On m4 at load average about 5
(2026-12-14 19:05 PST; a `k3dm-dispatch-metrics` run at ~95% CPU), medians measured 40.1, 40.6, 40.9, 41.2 and
43.1 ms (the last under `nice -n 15`). The pre-fix base `8e92f5ce` fails the same way, so no code change is involved.
It refused two land attempts of `papercut-git-pattern-luna` (the CodeQL fix for release PR #173).

## Cause

The budget times whole Python process startup, which tracks machine load, with no headroom over the measured idle
cost (about 39–41 ms). `K3DM_PAPERCUT_BUDGET_MS` exists as an override but changing it in a land gate needs the
operator.

## Options (for triage)

- Keep the 40 ms intent but measure the best of N runs instead of the median, or subtract a baseline of a bare
  `python3 -I -S -c pass` start measured in the same test.
- Raise the default budget with a written reason.
