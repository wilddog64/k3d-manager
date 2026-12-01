# cleanup-stale-sandbox aborts with "unbound variable" under bash 3.2 when no ApplicationSet matches

**Status:** LANDED — `e5247ef5` on `k3d-manager-v1.47.0` (2026-12-01, dispatch `v1470-bug-stale-cleanup-confirm`, Luna); offline-verified by Claude (both shells, must_not red on pre-fix, 7/7 named mutants killed); no live check by design (spec: destructive path)
**Priority:** P3 (proposed; the webhook and make run it with Homebrew bash 5, so today it shows only as 5 failing bats tests under bash 3.2)
**Classified:** P3 by Fable (blind, doc only), 2026-12-01 — the abort happens only under bash 3.2; the webhook and make paths use Homebrew bash 5, so today it shows as 5 failing bats tests plus a manual run avoided by putting bash 5 first on PATH
**Introduced by:** f2a5f7a3 (v1.46.0 release; `candidate_sets` array added)
**Should have been caught by:** offline test
**Introducing change reviewed:** unknown
**Triage:** carry → v1.47.0 — operator 2026-12-01 ("let's do what you recommend": fold into the stale-sandbox ambient-CONFIRM dispatch, same file)
**Branch:** `k3d-manager-v1.47.0`
**Prior art:** exact-slug glob: none; `make find-similar-docs` not run (vector store unavailable from this session)
**Found by:** Claude, while proving the pre-fix behaviour for `docs/bugs/2026-11-26-stale-sandbox-cleanup-inherits-ambient-confirm.md` (2026-12-01)

## What happened

m4-air, 2026-12-01, branch `k3d-manager-v1.47.0` at `a0f58bdf`:
`env -i HOME="$HOME" PATH="/usr/bin:/bin:/opt/homebrew/bin" bash --norc --noprofile -c 'bats scripts/tests/bin/cleanup_stale_sandbox.bats'`
(GNU bash 3.2.57) gives `not ok` for tests 8-12 ("preview makes no changes", "reports successful removals", "never
touches the Hostinger pushgateway agent", "removes the sandbox Prometheus agent", "returns failure for an agent
operation"); tests 1-7 and 13 pass. Under bash 5 (`/opt/homebrew/bin` first) all 13 pass.

`bin/cleanup-stale-sandbox` (`#!/usr/bin/env bash`, `set -u`) declares `candidate_sets=()` at `:37` and expands
`"${candidate_sets[@]}"` at `:74`. In bash before 4.4, expanding an empty array under `set -u` is an "unbound variable"
error, so the script aborts whenever no ApplicationSet targets the sandbox. Whatever `bash` comes first on `PATH`
runs it, so a manual run from a shell with `/usr/bin` first would hit the same abort.

## Fix options (for triage)

Guard the expansion (`${candidate_sets[@]+"${candidate_sets[@]}"}` or a length check before the loop), the same for
`delete_sets`; the bats tests 8-12 under bash 3.2 are the red-on-pre-fix check. It touches the same file as the
ambient-CONFIRM fix, so it can ride that dispatch if triaged into it.
