# Paper-cut hook timing test fails on a loaded m4 and blocks lands

**Status:** OPEN — captured 2026-12-14, not triaged
**Priority:** P1 — operator 2026-12-16 ("approved"): blocks every land and every push of the release branch from m4 (pre-push fast gate); was P3
**Waiting on:** dispatch — since 2026-12-16
**Approval:** operator 2026-12-16, "approved": one-off `K3DM_PAPERCUT_BUDGET_MS=80` for the plans-line-luna land and for the push of `35722737`; fix spec next (budget the hook's own cost: subtract a bare `python3 -I -S -c pass` start measured in the same test)
**Introduced by:** 9be208c4
**Should have been caught by:** review
**Introducing change reviewed:** unknown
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

## Recurrence

2026-12-16 18:0x-18:1x PST, m4: refused both land attempts of `plans-line-luna` (fast gate after rebase onto
`k3d-manager-v1.51.0`; the dispatch's own `--test` gate passed). Medians 45.2 ms (land under `nice -n 15`, load ~6.4,
`k3dm-dispatch-metrics` at ~95% CPU) and 50.5 ms (retry at normal priority after the metrics run exited, load ~5.7).
The fast gate runs `hub_deploy.bats` (148 s) in the same gate, so the timing test now cannot pass on m4 during a land.
Third and fourth refused lands overall; Claude proposes raising this to P2 (blocks every land with no workaround but an
operator-approved `K3DM_PAPERCUT_BUDGET_MS` override).

