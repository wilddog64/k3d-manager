# Programs started through k3dm-clean-env ignore SIGPIPE

**Status:** LANDED
**Fix commit:** ef5c82c2
**Priority:** P2
**Severity:** Medium
**Introduced by:** dde1bf06
**Should have been caught by:** review
**Introducing change reviewed:** yes
**Waiting on:** live check — since 2026-12-24
**Prior art:** exact-slug search only, no match; `make find-similar-docs` could not run (the Keychain is locked on the m4).

## Symptom

Found by the Neon review of the landed diff (live check AE-E2), 2026-12-24, and repeated by Claude on the m4. The first command of a pipe does not stop silently when the reader closes the pipe.

| `yes \| head -1`, exit code of `yes` | Result |
|---|---|
| direct | 141, no message |
| through `bin/k3dm-clean-env --` | 1, `yes: standard output: Broken pipe` |
| through a copy with the repair | 141, no message |

A land test, the fast gate or a worker can fail on that message or exit code. A program that ignores write errors can hang.

## Cause

Python sets `SIGPIPE` and `SIGXFSZ` to "ignore" at its start, and `exec` keeps that. `bin/k3dm-clean-env` calls `os.execvpe` without setting them back.

## Fix

Spec: [`v1.51.1-batch-3b-worker-shells.md`](../plans/v1.51.1-batch-3b-worker-shells.md).

Set both signals to `signal.SIG_DFL` directly before `os.execvpe`. Test: `kill -PIPE $$` in a shell started through the program ends it (exit code 141). Repair it together with `docs/bugs/2026-12-24-worker-shells-read-operator-start-files.md`.
