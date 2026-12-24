# Agent sessions inherit credentials from the login shell, so one failing test can print them

**Status:** LIVE-VERIFIED 2026-12-24 — `80215567`, and `ef5c82c2` for the shells of the workers (captured and triaged 2026-12-13)
**Live evidence:** 2026-12-24 · run v1511-b3b-live · env m4 · scenario AE-E2-worker-names · commit 092aa386 · proves fix
**Evidence file:** [`docs/assets/2026-12-24-worker-shells-live-ws-e2.txt`](../assets/2026-12-24-worker-shells-live-ws-e2.txt)
**Priority:** P2 (proposed; security, never below P2)
**Classified:** P2 by Neon (gemini-4-neon-medium, blind, doc only), 2026-12-20 — agrees: "Inherited login-shell credentials can leak via failing tests or traces; manual env stripping works around it."
**Introduced by:** pre-existing
**Should have been caught by:** review
**Introducing change reviewed:** unknown
**Triage:** carry → v1.51.1 — operator, groom 2026-12-20 (debt release: "cleanup all our debt than move on to next") (was v1.52.0; bug batches go in a patch release, operator, 2026-12-23)
**Branch:** `k3d-manager-v1.51.1`
**Fix commit:** `dde1bf06`, `80215567`
**Fix spec:** [`v1.51.1-batch-3-agent-environment.md`](../plans/v1.51.1-batch-3-agent-environment.md)
**Prior art:** not run on the hub index (operator away); exact slug: none; grep for inherited credentials in the environment read for overlap at triage

## What happened

On m4, 2026-12-13 04:36Z, an agent ran a draft test for the Slack admin-command fix against the old code. The test
compares a child's environment with an expected one. It failed, as it should, and pytest then printed the whole
environment, including real credentials the session had inherited from the operator's login shell.

The output reached one scratch log and the agent's session transcript on m4, and so the model's context. A scan by shape
and by variable name (file names and counts only) found no other copy under the repository, the session folders or the
other transcripts of this project. Nothing was committed or pushed.

Done the same evening: values removed from the scratch log and its mode set to 0600; the draft test now compares sorted
key names; the other running agents were told to start tests without those variables. Rotation is with the operator.

## Why it can happen again

Nothing removes credentials from an agent's environment before it starts. Any test, crash report or debug line that
shows the environment then leaks them. Telling agents to be careful is not a control.

## Fix options (for triage)

1. Start agent sessions and dispatch workers with an allowlisted environment, so the credentials are not there at all.
2. Move those credentials out of the login shell, to be read from the Keychain by the one tool that needs each.
3. A canary test: start a worker with a fake credential in the parent environment and prove the worker cannot see it.

Option 2 removes the cause for every program, not only agents. Options 1 and 3 fit the zero-trust track.
