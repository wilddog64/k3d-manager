# The hub refuses e2e results since the home network changed its address range

**Status:** OPEN — hub key range corrected live 2026-12-13; the follow-up (report an unpublished result) remains
**Priority:** P2 (proposed; tests run and pass, but the hub shows them as stale)
**Classified:** P2 by Neon (gemini-4-neon-medium, blind, doc only), 2026-12-20 — agrees: "Live key fix is done, but silent publish failures still hide passing runs until stale alerts fire."
**Triage:** carry → v1.51.1 — operator, groom 2026-12-20 (debt release: "cleanup all our debt than move on to next") (was v1.52.0; bug batches go in a patch release, operator, 2026-12-23)
**Branch:** `k3d-manager-v1.51.1`
**Introduced by:** home network change, evening of 2026-12-05 (not a code change)
**Should have been caught by:** live check
**Introducing change reviewed:** no
**Waiting on:** scheduled run — since 2026-12-13
**Prior art:** `docs/bugs/2026-12-04-e2e-publish-back-lands-in-a-shell-not-the-forced-command.md` (found by slug) — read, different root cause: same step, the wrong key was used then

## Symptom

`E2EVerificationStale` fired for product-catalog (operator email, 2026-12-13): no passing run in over 3 days. The runs did happen and passed: Hermes
records `2026-12-09.json` (98 of 102 passed, 0 failed) and `2026-12-12.json` (97 of 102, 0 failed). The hub's metric stops at 2026-12-05 10:05Z.

## Cause (checked live, read-only, 2026-12-13 ~22:30Z)

- The m2 publisher key in the hub's `~/.ssh/authorized_keys` is limited with `from="192.168.39.0/24"`.
- The home network is `192.168.50.x` since the evening of 2026-12-05 (m2 192.168.50.77, hub 192.168.50.204).
- A test login from m2 with that key and empty input: `Permission denied (publickey)`. The key and the host key are right.
- Both results are kept on m2 as `publication_pending`: `1796810610-25632` and `1797070087-31059`.
- The check after the network change said that nothing depends on LAN addresses. It missed this file.
- m2's login key line has the same old range. It also allows Tailscale and IPv6 link-local, so logins still work.

## Fix

1. On the hub, replace `192.168.39.0/24` with `192.168.50.0/24` on both lines (live change, operator's go). Keep a copy of the file first.
2. `make e2e-replay RUNNER=m2` on the hub publishes the two kept results.
3. Follow-up: a failed publish is only a warning in the run's log, so it took an alert days later to notice. Hermes should report "passed, not published".

The 3-day limit still fires between the Saturday and Wednesday runs: `2026-11-10-e2e-stale-alert-fires-between-scheduled-runs.md`, closed as won't-fix,
"reopen on recurrence".

## Live result (operator approved, 2026-12-13 ~22:25Z)

- Both `from=` lines now say `192.168.50.0/24`; backup `~/.ssh/authorized_keys.bak-20261213-lan` on the hub. Logins from m4 and m2 still work.
- m2's publisher key reaches the forced command (empty test input rejected: `empty payload on stdin`).
- `make e2e-replay RUNNER=m2`: `published=2 still_pending=0`. Last success is now 2026-12-12 10:09Z and the `api+flows` alert cleared at 22:27Z.
- The `stripe` alert still fires, correctly: last pass 2026-12-02, and that tier runs only on a sandbox, which is on hold.
- Still to see: the Wednesday 2026-12-16 02:00 PST run publishes by itself.
