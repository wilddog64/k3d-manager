# Fast gate: `web_console_sshd.bats` takes ~580 s idle and exceeds the 900 s suite limit under host load

**Status:** CLOSED — won't fix (operator, 2026-12-27): still in the code (scripts/ci/fast_gate.sh:33, scripts/tests/bin/web_console_sshd.bats:126), visible when it happens and harmless; a recurrence that hurts opens it again
**Priority:** P3 (test/gate only; the installer behaves correctly; a land retry on a quieter host passes)
**Triage:** close — operator, 2026-12-27 (was: backlog)
**Introduced by:** unknown (the suite grew with v1.45.0 and R3 `totp-b` `d6e1e7a6`; the limit is `scripts/ci/fast_gate.sh:29`)
**Should have been caught by:** none
**Introducing change reviewed:** unknown
**Classified:** P3 by gemini-4-argon-medium, 2026-11-24 (test-suite/fast-gate timeout under heavy host load, not installer behaviour; a retry on a quieter host passes); matches Claude.
**Prior art:** slug ls found no match; `docs/bugs/2026-11-23-web-console-bats-lock-busy-test-races-10s-stale-window.md` (read, same suite family under load, different cause: a lock-age race, not run time); `make find-similar-docs` not run (vector store unavailable on m4)

## Symptom

`land` of `r2-b-web-installers-clt-git` on 2026-11-24 (m4-air, load average ~7 with an independent verifier and two
dispatch workers running) failed the fast gate after rebase: `FAIL scripts/tests/bin/web_console_sshd.bats 900s`,
`timed out after 900s`, with the TAP stream stopped after test 55 of 61. The same suite had passed in full under the
deny-priv sandbox 15 minutes earlier, and test 56 alone passed in 13 s.

## Cause

Not a hang: a timed full run at load ~4 passed 61/61 in **583 s**. The slowest tests: `[M2][M12][N5][N13] journal survives
crashes on both sides of every upgrade rename` 126 s, `[M4] C7 discovers process configs` 75 s, `[M4][N1][N4] local check`
49 s, `[M4][M11] C1 through C10` 48 s. The fast gate gives each suite `FAST_GATE_SUITE_TIMEOUT` (default 900 s,
`scripts/ci/fast_gate.sh:29`), so an idle run already uses about two thirds of it, and host load from parallel agents
pushes it over.

## Fix direction (for triage)

One of, cheapest first: raise the per-suite default for this suite only (an allowlist with its own limit), or split the
four slow tests into a separate suite file, or speed up the slow tests (the journal-crash test re-runs every rename
step; it could sample them). Do not just raise the global default: it hides real hangs in every suite.

## Workaround

Retry `land` when the host is quieter (no verifier or other workers running), or run the suite alone first.

## Recurrence — 2026-12-16 (m4, branch k3d-manager-v1.51.0)

Pushing `3e36f627` (docs only: `docs/roadmap.md`, plan renames) failed the pre-push fast gate twice with
`SLOWEST scripts/tests/bin/web_console_sshd.bats 900s` (suite limit), m4 load average ~5; the third try passed at 719 s.
Selected because the suite names `docs/roadmap.md` (`web_console_sshd.bats:126`, `grep -q 'Remote Login stays off'`),
which the 2026-12-14 fast-gate fix keeps as a path-named suite. A direct run with `BATS_TEST_TIMEOUT=60` showed no hang:
tests take 10-52 s each, and tests 27, 30 and 54 passed 60 s. Cost today: about 30 minutes of blocked pushes, and the
roadmap Plans line fix (`docs/bugs/2026-12-16-roadmap-plan-files-drift-unchecked.md`) will make roadmap edits more
frequent. Triage note (Claude): the cheapest cut is moving the one roadmap assertion at `:126` into a small pytest, so
roadmap pushes stop selecting the 61-test installer suite; the suite-limit question stays separate.
