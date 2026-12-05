# `shopping_cart.bats` "SSH readiness stops immediately when the target hostname cannot resolve" fails when the run crosses a second boundary

**Status:** VERIFIED — CI green on `d289aeb2` (`test (2)` passed in push run 47463316370 and pull_request run 47463321177); was LANDED — test-only fix in `scripts/tests/plugins/shopping_cart.bats`, same commit as this status (operator, 2026-12-05: "go with your recommendation"); Claude verify: file 42/42 bash 5 and 3.2, 30/30 repeats, forced `after 1s` passes new / fails old, mutants (retry → hangs to timeout, probe twice → red); VERIFIED once CI is green
**Priority:** P1 (release-branch CI red on the v1.48.0 release PR head; test-only, production behaviour is correct)
**Introduced by:** v1.43.5 (`401e4eca`, the test's exact `after 0s` assertion)
**Should have been caught by:** review
**Introducing change reviewed:** unknown
**Prior art:** not run — vector store unavailable. Slug glob `ssh-readiness`: `docs/bugs/2026-10-21-k3s-aws-ssh-readiness-timeout-hides-failure-cause.md` (read, different root cause: it added the classified message this test checks)

## What happened

CI run 47460564766 (`push`, head `fe6fa9d0`, 2026-12-05 01:33Z), job `test (2)`:
`not ok 20 SSH readiness stops immediately when the target hostname cannot resolve`
(`scripts/tests/plugins/shopping_cart.bats:283`): `[[ "$output" == *"after 0s (budget 180s): hostname resolution failed"* ]]`
failed. The `pull_request` run on the same sha (47460571089) passed the same shard.

Cause: `_ubuntu_k3s_wait_ssh_ready` (`scripts/plugins/shopping_cart.sh:1172-1202`) records `started="${SECONDS}"` and
computes `elapsed` from `SECONDS`, which counts whole wall-clock seconds. The stubbed `ssh` fails at once, so the
function stops on its first probe, but if a second boundary falls between `started` and the `elapsed` read
(milliseconds apart), the message says `after 1s`. The test asserts the exact `0s`, so it fails about as often as the
probe straddles a boundary. Neither file changed in v1.48.0.

## Fix direction

Test-only: keep the behaviour the test is named for (one probe, no retry, stop at once) and allow `after 0s` or
`after 1s`, e.g. `[[ "$output" =~ after\ [01]s\ \(budget\ 180s\):\ hostname\ resolution\ failed ]]`, plus an assertion
that `ssh` ran exactly once (a counter file in the stub), so a retry loop still fails the test.
