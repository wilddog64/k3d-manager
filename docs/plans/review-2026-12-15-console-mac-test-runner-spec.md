# Review brief — M2 test runner spec, parent and children A and B (blind, read-only)

**Status:** READY — 2026-12-15 (Claude)
**Reviewers:** Neon (`gemini-4-neon-medium`) and Fable, each blind. Do not read another review's output, `docs/assets/` or `memory-bank/`.
**Approval:** operator, 2026-12-15
**Intent approval words:** "please write spec and have fable/neon reviewed, send intent back" (2026-12-15)
**Intent approved:** operator, 2026-12-15
**Intent:** An independent reviewer checks that test code written by a model can run on the operator's personal M2 without reading its files, reaching the network or leaving anything behind, and that a remote run is never reported as passed when it did not pass, before anything is built.

## What to review

`docs/plans/v1.51.0-console-mac-test-runner.md` (parent) and its children
`docs/plans/v1.51.0-console-mac-test-runner-child-a-m2-job-server.md` and `docs/plans/v1.51.0-console-mac-test-runner-child-b-m4-client.md`, against the code at the head of `k3d-manager-v1.51.0`. Answer:

1. Isolation: with the `docker run` flags in child A step 4, can a test read a host file, reach the network (including the OrbStack host or `host.docker.internal`), reach the Docker socket, keep a process alive after the
   job, or exhaust the M2 (memory, disk via tmpfs, processes)? Is any needed flag missing, or any flag wrong for Docker 29 under OrbStack?
2. The forced command: can the M4 key do anything except start `remote_test_serve`? Check the `authorized_keys` options, `SSH_ORIGINAL_COMMAND` handling, the env file sourcing, and the dispatcher's own start-up
   (`scripts/k3d-manager:11-40`) running before the plugin.
3. Can any sequence make the client report `passed` for a run that did not pass on exactly the bytes sent: forged output, a cut session, a hash mismatch, a timeout, truncated output, the dispatcher's stderr line?
4. Lost jobs: is "rerun on the M4 once" sound, and is a container or lock always cleaned up (trap, sweep, stale lock age)? Is capture C3 enough to settle it?
5. Are the captures C1-C5 the right proofs, and is anything the design relies on about Docker, OrbStack, `pmset`, `memory_pressure` or OpenSSH still unproven?
6. Can one worker build each child from its spec alone? Name anything that must be guessed. Are the test names and mutants enough, and does each `must_not` have a test that would fail without the change?
7. Contract readers: is any reader or writer of the E2E lock, `authorized_keys`, the plugin lookup, `.PHONY`/`help` or the land path missing (grep with file:line)?
8. Are the intents honest about what each piece of evidence shows? Comment on the two open questions for the operator.

Report only findings that make a spec wrong, unsafe or not buildable, each with file:line and a way to show it.

## Files

- `docs/plans/v1.51.0-console-mac-test-runner.md`
- `docs/plans/v1.51.0-console-mac-test-runner-child-a-m2-job-server.md`
- `docs/plans/v1.51.0-console-mac-test-runner-child-b-m4-client.md`
- `scripts/plugins/e2e_remote.sh`, `scripts/tests/plugins/e2e_remote.bats` (patterns reused)
- `scripts/k3d-manager`, `scripts/lib/foundation/scripts/lib/system.sh`, `Makefile`, `.github/workflows/ci.yml`, `.github/actions/setup/action.yml`

## Rules

Read-only: no file edits, commits, network calls, Keychain, live clusters or hosts (no `ssh` to any Mac, no `docker run`). Never print an environment, a key or `~/.ssh` files other than `Host`/`HostName` lines.
One test command at a time, started with `nice -n 15`.

## Output

A verdict: READY / READY WITH FIXES / NOT READY. Findings as BLOCKING / SHOULD / NIT with file:line evidence and a
concrete fix. Say what you checked and found fine.
