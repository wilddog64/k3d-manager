# `hub_promote.bats` fails 27 of 78 tests under macOS `/bin/bash` 3.2; CI (bash 5) does not see it

**Status:** CLOSED — won't fix (operator, 2026-12-27): still in the code (bin/k3dm-hub-promote:359, scripts/tests/bin/hub_promote.bats:330), visible when it happens and harmless; a recurrence that hurts opens it again
**Priority:** P3 (Neon 2026-12-05; was: P3 (proposed; Neon classifies) — test-only; CI and the hub run bash 5)
**Classified:** P3 by Neon (gemini-4-neon-medium, blind, doc only), 2026-12-20 — agrees: "Test-only bash 3.2 compatibility failure; CI and the hub run bash 5 cleanly."
**Triage:** close — operator, 2026-12-27 (was: deferred to the P3 backlog, batched by file at a later groom)
**Branch:** unplaced (P3 backlog)
**Introduced by:** unknown
**Should have been caught by:** offline test
**Introducing change reviewed:** unknown
**Prior art:** exact-slug and name scan (`hub-promote` + `bash`): none

## What happened

m4, 2026-12-03, while verifying the commit-email guard: `bats scripts/tests/bin/hub_promote.bats` in a clean env with
`/bin/bash` 3.2.57 first on PATH gives 51 ok, 27 not ok; the same on `k3d-manager-v1.48.0` without the guard (so not
caused by it); 78/78 under bash 5.3. First failures: "M2: rollback skips duplicate consecutive promotions and returns
to prior distinct commit", "E1: promote and rollback push hooks do not inherit promote make or env vars (M1, M2, M3,
N1)", "H1: promote and rollback use the real promote-ref hook without running the gate". The two-shell verification
rule cannot be met for this file until it is fixed or declared bash-5-only.

## Fix options (for triage)

1. Find the bash-4+ construct the promote path or its tests use under `/bin/bash`, and make it 3.2-safe.
2. Declare `hub_promote.bats` bash-5-only (skip with a reason under 3.2), since the promote tools run on the hub.
