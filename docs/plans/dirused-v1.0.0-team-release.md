# dirused v1.0.0 — team release (parent plan)

**Status:** READY
**Tracked:** dirused (OOB), release `v1.0.0`; branch `release-v1.0.0` from `main` (after PR #42 merges)
**Approval:** operator 2026-11-30 — "I just want to make sure that any of my team mates can use this tool not just me";
"once approved I will put that in the internal share go ahead to build release v1.0.0"
**Development rule:** all development and live checks on the lab Vagrant VM (`dirused-dev`) or an ACG Windows sandbox;
never on the jump box (operator, 2026-11-30)
**Filed:** 2026-11-30

## Goal

Any teammate can install dirused from the internal share, update it from the share, and use it safely, with a version
the security team has approved. v1.0.0 makes no internet calls and has no scheduled tasks.

## Plans (4 of at most 5)

| # | Plan | Kind | Who |
|---|---|---|---|
| 1 | [`dirused-v1.0.0-share-update-and-schedule-off.md`](dirused-v1.0.0-share-update-and-schedule-off.md) — `/update /from <share>`, no default internet check, `/schedule` and `/runplan` off in 1.0 | code | Luna, Claude verifies |
| 2 | User guide, cheat sheet, README split (developer VM notes move to `docs/development.md`), CHANGELOG 1.0.0 | docs | Claude |
| 3 | Security review package `docs/security-review.md`: behaviour, rights, files written, the one optional network path (none in 1.0), service control by `/purge /confirm`, build provenance and SHA-256 | docs | Claude, operator reads before sending |
| 4 | Team acceptance on the lab VM as a **second, non-admin account**, plus one x64 run on an ACG Windows Server sandbox; then tag `v1.0.0` | live | operator runs the VM steps; Claude writes the evidence |

## Release steps (operator parts marked YOU)

1. YOU: merge dirused PR #42 (hostname redaction). Claude creates `release-v1.0.0`.
2. Plan 1 dispatched, verified, landed; plans 2–3 written by Claude on the branch.
3. One PR `release-v1.0.0` → `main`, blind review (Argon when its quota returns, else Fable; operator decides), CI
   `windows` + `portable` green.
4. YOU: plan 4 steps on the lab VM (Claude gives them as cmd lines); ACG sandbox run.
5. YOU: merge; Claude tags `v1.0.0`; the release workflow builds `dirused-v1.0.0-win-x64.zip`, `-win-arm64.zip` and
   their `.sha256` files.
6. YOU: send `docs/security-review.md` and the two SHA-256 values to the security team.
7. YOU, after approval: copy the zip and `.sha256` files to the share (`\\<server>\<share>\dirused\`, flat folder, file
   names unchanged). Teammates install per the user guide.

## Not in v1.0.0

`/schedule` (back in a later release as the simpler mode from `docs/dirused/ideas.md`, with its own security request);
the PR #41 hardening P3 (`docs/dirused/bugs/2026-11-30-dirused-schedule-hardening-from-pr41-argon-review.md`) moves to
that release.
