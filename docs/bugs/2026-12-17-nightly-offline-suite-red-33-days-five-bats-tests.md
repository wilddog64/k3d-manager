# The nightly offline suite has not passed for 33 days: the same five bats tests fail every night

**Status:** LANDED — `4c242d44`, v1.51.2 batch 8b/10, checked offline by Claude 2026-12-26; was: OPEN — captured; triaged 2026-12-20 (carry → v1.52.0)
**Priority:** P2 (proposed) — `OfflineSuiteStale` fires and stays firing, so a new regression in the nightly suite is hidden behind the old failures; workaround: read `k3dm_test_failure` by hand
**Classified:** P2 by Neon (gemini-4-neon-medium, blind, doc only), 2026-12-20 — agrees: "Persistent nightly test failures mask new regressions behind stale alerts; workaround is reading failure metrics manually."
**Triage:** carry → v1.51.1 — operator, groom 2026-12-20 (debt release: "cleanup all our debt than move on to next") (was v1.52.0; bug batches go in a patch release, operator, 2026-12-23)
**Branch:** `k3d-manager-v1.51.1`
**Introduced by:** unknown (five tests, likely different causes)
**Should have been caught by:** unknown
**Introducing change reviewed:** unknown
**Prior art:** docs/bugs/2026-11-30-hub-promote-record-tag-blocked-by-hub-only-test-failures.md (exact test name, Y-N3) — fixed v1.47.0, now failing again: Recurrence appended there; docs/bugs/2026-11-22-test-all-failures-not-attributable-to-host.md (names test 5 as an example) — different problem (host attribution), still open; similarity search not run

## What happened

Operator forwarded the alert e-mails (2026-12-17). Read-only on the hub Prometheus (via `ssh m5-air.local kubectl get --raw` service proxy, 2026-12-17 ~08:20 PST):

- `OfflineSuiteStale` firing; `time() - k3dm_test_last_success_timestamp_seconds` = 33.66 days (instance `test-all-local-last-success`).
- `k3dm_test_last_timestamp_seconds{instance="test-all-local"}` = 2026-12-17 05:51 PST: the suite runs every night; it just never passes.
- `k3dm_test_failure{instance="test-all-local"}` (last run), five cases:

| # | File | Test | First diagnostic |
|---|---|---|---|
| 1 | `scripts/tests/bin/ask_bash_network.bats` | G9: nothing the sandbox can write can be executed or loaded, even from a PATH directory | `ab 0 "g9echo G9_ RAN"; [ "$status" -eq 0 ]; [ "$output" = "G9_ RAN" ]` failed |
| 2 | `scripts/tests/lib/provider_active_set.bats` | `_acg_lock_acquire` creates a missing parent directory instead of spinning | `[ "$status" -eq 0 ]` failed |
| 3 | `scripts/tests/bin/makefile_install_pytest_venv.bats` | Y-N3: install target does not touch sudo, pip --user, or the real HOME | `[ ! -e "$real_home/.local/share/k3d-manager/pytest-venv" ]` failed |
| 4 | `scripts/tests/bin/web_console_sshd.bats` | [bug-2026-11-20] [E2] headless revoke stops without ticket under NOPASSWD /usr/bin/true | `[ "$status" = 0 ]` failed |
| 5 | `scripts/tests/bin/dispatch_stall_state.bats` | E2: live and stalled listings are read-only and restricted to newest version | `[ "$status" -eq 0 ]; [[ "$output" == *$'task\tv9.9.9\t'* && ... ]]` failed |

Which Mac runs the nightly is not in the metrics (that is the open 2026-11-22 bug). Test 3 fails because a real
`~/.local/share/k3d-manager/pytest-venv` exists on that machine, which the test treats as its own leak.

## Narrowed (2026-12-17, read-only)

- The nightly runs on **m5** (`com.k3d-manager.test-metrics` LaunchAgent, `make test-metrics`, log
  `~/Library/Logs/k3dm-test-metrics.log`, last run 05:51 PST at checkout `ccf913ee`).
- All five **pass on m4** at `c3b630c4` (clean env, bash 5; each `bats -f` ran exactly one test: `1..1 ok 1`;
  evidence ~/.local/share/k3d-manager/evidence/2026-12-17-nightly-five-on-m4.txt).
- `git diff ccf913ee..HEAD` is empty for the five test files and their main targets: the cause is **m5's environment**, not newer code.
- m5 facts: a real `~/.local/share/k3d-manager/pytest-venv` exists (created 2026-11-27 15:52), which test 3 (Y-N3) asserts must
  not exist; `sudo -n true` succeeds on m5 (NOPASSWD), plausibly relevant to test 4.
- Next: run each test with output on m5 (`bats -f`, offline, needs an operator go since m5 is the hub), then one fix per cause.

## On m5, each test alone (operator go, 2026-12-17 16:47Z, `bats --verbose-run -f`, checkout ccf913ee)

Evidence ~/.local/share/k3d-manager/evidence/2026-12-17-nightly-five-on-m5.txt. m5 has no coreutils (`timeout`, `gtimeout` absent).

1. `_acg_lock_acquire …` — fails: `timeout: command not found` (test runs `timeout 10 bash -c …` unguarded). Cause: test depends on coreutils.
2. G9 — fails, no diagnostic output; needs /diagnose on m5.
3. E2 listings — **passes alone**; fails only inside the full nightly run: order or leftover-state dependence.
4. headless revoke (bug-2026-11-20 E2) — fails: `web-console-sshd: revoke needs an open sudo ticket or a terminal`; the test's NOPASSWD `/usr/bin/true` stub does not take effect on m5.
5. Y-N3 — fails: m5's real, legitimately installed `pytest-venv` (2026-11-27) is read as a leak. Test bug (assert unchanged, not absent).

## Fix options (for triage)

- Run each test on the nightly machine with `bats -f` to get its full output, then split into one fix per cause.
- Test 3 is the 2026-11-30 Y-N3 fix option 1 (snapshot the real venv before and compare after), which seems not to
  have covered a venv created by a real `make install` on the nightly host.

## Fix A landed — 2026-12-17

`823a179c` (tests 1 and 5). Also seen while verifying: under bash 3.2 seven `provider_active_set.bats` tests
(`_acg_resolve_provider uses the single live set member when offline`, `... back-compat ...`, and five
`require-unambiguous-provider` cases) fail on the base too (`b58d76c4`); the nightly runs bash 5, so they are not part
of this bug's five. Capture separately if confirmed.

## G9 cause found and repaired — 2026-12-23

macOS 27.3 and 27.3.1 kill a plain copy of `/bin/echo` at start (rc 137). The test planted such copies, so its control
(sandbox off) failed. Proved the same day outside our code on m2 (27.3.1), m4 (27.3.1) and m5 (27.3): the copy gives rc
137; the same copy after `codesign -f -s -` runs. The m4 passed on 2026-12-17 and got 27.3.1 on 2026-12-22, after which
the push gate of a new branch failed. The test now signs its planted copies and checks that they run. All 7 tests pass
under bash 5 and 3.2; with the sandbox off for one check, G9 fails. Not yet seen in the nightly run on m5.
Production code copies no system program (grep of `bin` and `scripts`, 2026-12-23). Still open from the five: tests 3 and 4.
