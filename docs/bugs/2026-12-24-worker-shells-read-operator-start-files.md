# The shells of a worker read the operator's zsh start files and get the ssh agent back

**Status:** LIVE-VERIFIED 2026-12-24
**Live evidence:** 2026-12-24 · run v1511-b3b-live · env m4 · scenario WS-E2-worker-names · commit 092aa386 · proves fix
**Evidence file:** [`docs/assets/2026-12-24-worker-shells-live-ws-e2.txt`](../assets/2026-12-24-worker-shells-live-ws-e2.txt)
**Fix commit:** `ef5c82c2` (branch `k3d-manager-v1.51.1`)
**Priority:** P2 (security, so not parked below P2)
**Severity:** Medium
**Introduced by:** pre-existing
**Should have been caught by:** spec
**Introducing change reviewed:** yes
**Prior art:** `docs/bugs/2026-12-12-agent-sessions-inherit-shell-credentials.md` (same goal; its repair `80215567` cleans the worker, not the shells that the worker starts). Exact-slug search has no match; `make find-similar-docs` could not run (the Keychain is locked on the m4).

## Symptom

Live check AE-E2 of `docs/plans/v1.51.1-batch-3-agent-environment.md`, 2026-12-24, m4, codex-cli 0.180.0. The Codex review started through `bin/k3dm-clean-env` and finished its work. Its shell command still listed about 100 names that are not on the allowed list. Among them:

- `SSH_AUTH_SOCK`: the address of the ssh key agent. This one has a value.
- `ZPLUG_SUDO_PASSWORD`: from zplug. It is empty.

So the Codex half of AE-E2 did not pass.

## Cause (measured on the m4, 2026-12-24)

Codex runs its commands in zsh. Each zsh reads `~/.zshenv`, also when it is not a login shell. Lines 204 to 207 of that file set `SSH_AUTH_SOCK` when it is missing.

| Shell, started from a clean environment | Names | Suspicious names |
|---|---|---|
| `zsh -c` and `zsh -lc`, as today | 60 | `SSH_AUTH_SOCK` (and `KEYTIMEOUT`, `FTP_PASSIVE`, which are harmless) |
| `zsh -c`, `ZDOTDIR` = an empty folder | 15 | none |
| `zsh -lc`, `ZDOTDIR` = an empty folder | 16 | none |

Not tested: whether the Codex sandbox lets a command use the agent.

## Fix

Spec: [`v1.51.1-batch-3b-worker-shells.md`](../plans/v1.51.1-batch-3b-worker-shells.md).

- `bin/k3dm-clean-env` sets `ZDOTDIR` to a folder that we own, for workers, land tests and the fast gate.
- That folder needs one start file that sets `PATH` again. With an empty folder, a login shell puts the system folders first and finds bash 3.2, Python 3.9 and the system git.
- `docs/howto/codex-dispatch.md` says today that a login shell can read the start files again. Every zsh does; correct the sentence.

A worker can still read files in the home folder. This repair stops the automatic load, not a deliberate read.
