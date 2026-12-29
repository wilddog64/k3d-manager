# A push that changes docs/roadmap.md runs all 62 web-console sshd tests (about 11 minutes)

**Status:** LANDED — `f8af10ac` on `k3d-manager-v1.52.1`, 2026-12-29 (Luna; verified by Claude with the real test selection in a separate clone)
**Fix commit:** f8af10ac
**Priority:** P2 (proposed: every roadmap push on m4 takes 11 minutes and fails when m4 is busy; workaround: push roadmap changes when m4 is quiet)
**Classified:** P2 by Neon (gemini-4-neon-medium, blind, doc only), 2026-12-27 — agrees: "Degrades every roadmap push with an 11-minute gate that times out under load; workaround is pushing when quiet."
**Branch:** `k3d-manager-v1.52.1`
**Triage:** patch → v1.52.1 — operator, 2026-12-29 ("yes") (was: carry → v1.52.0, groom 2026-12-27)
**Introduced by:** 0c27b830 (2026-11-23, the roadmap line check in `web_console_sshd.bats`)
**Should have been caught by:** review
**Introducing change reviewed:** unknown
**Spec:** `docs/plans/v1.52.1-orbstack-text-and-roadmap-test.md`
**Prior art:** docs/bugs/2026-12-14-fast-gate-runs-unrelated-heavy-suites-on-docs-only-pushes.md (by name; the similarity search was unavailable, Keychain locked) — its fix works: only suites that name the full path run. Here one test does name it. Related: docs/bugs/2026-11-24-fast-gate-sshd-suite-exceeds-900s-under-load.md

## Symptom

2026-12-20, m4, docs-only pushes of `k3d-manager-v1.52.0`: two pushes at 17:06 PST failed with
`FAIL scripts/tests/bin/web_console_sshd.bats 900s ... timed out after 900s` (load average about 24, from leftover test
processes). The next push passed in 659 s, of which that file took 650 s.

## Cause

`scripts/tests/bin/web_console_sshd.bats:126`, test "[M9] operator instructions describe the accepted risks", greps
`docs/roadmap.md` for one sentence. The push gate runs every test file that names a changed path
(`scripts/ci/fast_gate.sh`, `patterns`), so a roadmap change selects the whole file.

**Again 2026-12-29, m4, quiet machine:** a push with a changed roadmap took 645 s, of which `web_console_sshd.bats` took 642 s.

## Fix idea

Move that one test to its own small bats file. The other 61 tests then run only when the sshd files change.
