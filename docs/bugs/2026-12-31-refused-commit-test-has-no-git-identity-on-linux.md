# Bug: the test for a refused commit has no git identity, so it is red on Linux

**Status:** LANDED — `c27c82e6` on `k3d-manager-v1.52.1`, 2026-12-31 (Claude; test only)
**Priority:** P1 (CI of the release branch is red; the protection itself works)
**Branch:** `k3d-manager-v1.52.1`
**Introduced by:** da4a6b84
**Should have been caught by:** offline test
**Introducing change reviewed:** yes (Opus 4.8, on macOS only)
**Prior art:** `docs/bugs/2026-10-02-v1.40.0-pr-ci-red-negations-and-ask-docs-usage.md` — same family (a test green on macOS and red on Linux), other cause; no doc with this slug; similarity search not run

## Problem

CI run 52980272561 on `f350cc2b`, shard `test (1)`: `isolated commit refuses missing, wrong and mismatched tool entries` is red. The tool of the worker was still in the copy after the refused commit.

## Cause

The scratch copy in this test has no `user.name` and `user.email`. On Linux git then stops with "Author identity unknown" before the hook runs, so nothing is cleaned. On macOS git makes an identity from the login name, and the hook runs. The first two of the four cases were green on Linux for this wrong reason.

Reproduced on 2026-12-31 in a container `ubuntu:24.04` (git 2.43.0): "fatal: unable to auto-detect email address".

## Change

`scripts/tests/bin/codex_dispatch_isolated.bats`: the test sets an identity in the copy, and each of the four cases also asks for the reason that `clone-tools` prints.

## Proof

- Linux container: 26 of 26. macOS, bash 5: 26 of 26.
- Planted fault, in the Linux container: the hook goes on after a refusal of `clone-tools` (`|| true`). The test is red.
- CI on `c27c82e6`, 2026-12-31: `test (1)` is green. (`test-python` was red for another reason: `docs/bugs/2026-12-31-embedding-counter-stops-for-five-minutes-after-one-busy-database.md`.)
