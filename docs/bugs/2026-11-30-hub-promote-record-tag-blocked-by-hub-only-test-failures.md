# Hub promote: the promotion-record tag push is refused by hub-only test failures, so every promote stops before reconcile

**Status:** VERIFIED — fixed by `7e9a176b` (v1.47.0)
**Priority:** P2 (Neon 2026-12-05; was: P2 (proposed; Argon classifies) — workaround: re-run `make hub-deploy REF=<sha>`)
**Triage:** investigate first (/diagnose), then fix in v1.49.0 — operator, 2026-12-05 ("approved"; Neon classification docs/reviews/2026-12-05-v149-bug-triage-neon-classification.md)
**Branch:** k3d-manager `k3d-manager-v1.49.0`
**Introduced by:** unknown (pre-push full-gate on tag pushes, plus tests that assume the hub's real HOME is empty)
**Should have been caught by:** offline test
**Introducing change reviewed:** unknown
**Prior art:** not run (Pass 1 exact slug: no match; related, different root cause: `docs/bugs/2026-11-27-hub-webhook-python-has-no-pytest.md`, `docs/bugs/2026-11-06-machine-setup-leaves-nightly-suite-without-pyyaml.md`)

## What happened

Twice on 2026-11-30 (m5 hub, operator's tmux): `make hub-deploy REF=5ea0265e` and `REF=6e49dd31`.
`bin/k3dm-hub-promote` `record_move` moved `deploy/hub` (push OK), then pushing the annotated tag
(`hub-promote/20261201T…Z`, the second was `hub-promote/20261201T021943Z`) ran the pre-push hook, which ran ~150
touched-file tests for ~11 minutes; two suites failed and the hook refused the tag push:
`[hub-promote] ERROR: deploy/hub moved, but tag push failed`; `hub-deploy: stopped at promote`.
Re-running `make hub-deploy` took the "already at … nothing to promote" path (`bin/k3dm-hub-promote:409-411`) and
finished the reconcile both times.

Failing suites, hub only (both pass on m4 at `6e49dd31`, clean env):

1. `scripts/tests/bin/makefile_install_pytest_venv.bats` test 1 (`Y-N3`) asserts
   `[ ! -e "$real_home/.local/share/k3d-manager/pytest-venv" ]` (line 59). The hub has a real, legitimately installed
   venv there, so the assertion can never pass on the hub. The intent (the install must not touch the real HOME)
   needs a before/after comparison, not absence.
2. `scripts/tests/lib/provider_contract.bats` fails on the hub; the failing assertion was not visible in the pane
   (only trailing `ok` lines captured). Needs one read-only run on the hub to capture it.

Impact: the promotion history has no tag for the moves to `5ea0265e` and `6e49dd31`, so `make hub-rollback` computes
its target from the last recorded tag; and every promote now needs a second `hub-deploy` run.

## Fix options (for triage)

1. Fix `Y-N3` to snapshot the real venv path (exists? mtime/inode) before and assert unchanged after.
2. Capture and fix the `provider_contract.bats` hub failure.
3. Consider exempting tag-only pushes (no commits to test) from the pre-push full gate; never `--no-verify`.
4. Backfill the two missing promotion-record tags once pushes pass.

## Check — 2026-12-13 (Claude, read-only)

`.githooks/pre-push` skips the fast gate for `deploy/hub` and `hub-promote/*`. Live: today's two promotes pushed their tags
(`hub-promote/20261213T170113Z` and `hub-promote/20261213T204607Z` are on origin).

## Recurrence — 2026-12-17

`Y-N3` (`scripts/tests/bin/makefile_install_pytest_venv.bats`) fails again in the nightly offline suite
(`k3dm_test_failure{instance="test-all-local"}`, last run 2026-12-17 05:51 PST): `[ ! -e "$real_home/.local/share/k3d-manager/pytest-venv" ]` failed.
Tracked with four other nightly failures in docs/bugs/2026-12-17-nightly-offline-suite-red-33-days-five-bats-tests.md.
