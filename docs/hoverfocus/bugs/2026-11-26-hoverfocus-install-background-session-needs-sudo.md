# Bug: HoverFocus `make install` from an SSH session does not restart the agent and asks for sudo instead

**Status:** LIVE-VERIFIED — hoverfocus `dc9bff0` (F3, Luna; Claude-verified offline 2026-11-29: install_test.sh cases 1–14b PASS; red controls: old Makefile stops at 13a, hint line alone stops at 14a)
**Live evidence:** 2026-11-29 · run operator-m4-f3-el1-ssh-install · env m4-air · scenario ssh-reinstall-kickstart-restart-no-sudo · commit dc9bff0 · proves fix
**Fix commit:** dc9bff0 (wilddog64/hoverfocus-private, branch v0.0.3)
**Priority:** P3
**Introduced by:** HoverFocus v0.0.2 F1 (install target)
**Should have been caught by:** spec
**Introducing change reviewed:** unknown
**Classified:** Fable blind classification from this doc alone, 2026-11-29 (stand-in for Argon: agy signed out)
**Triage:** P3 → hoverfocus v0.0.3 (operator 2026-11-29), fix option 1 (kickstart -k when already loaded in gui/$UID; option 2 message kept when not loaded); spec `docs/plans/hoverfocus-v0.0.3-f3-install-polish.md`
**Branch:** hoverfocus v0.0.3
**Prior art:** none (exact-slug glob: no `docs/bugs/*hoverfocus*`; `make find-similar-docs` retrieval unavailable)
**Severity:** low — files are installed but the old binary keeps running until the operator runs two `sudo launchctl asuser` commands
**Filed:** 2026-11-26, operator: "I consider these are bugs" (U2 E2 setup on m2)
**Component:** HoverFocus `Makefile` `install` target (lines 71-78)

## Symptom

From SSH (`launchctl managername` = `Background`), `make install` prints "not a GUI login session … the agent is not
loaded" and two `sudo launchctl asuser 501 launchctl bootout/bootstrap` commands, then exits 0.

## Proof of a no-sudo path (m2, macOS 26.5.1, 2026-11-26, Claude over SSH)

With the agent already loaded in `gui/501`, `launchctl kickstart -k gui/501/com.wilddog64.hoverfocus` from the SSH
session → rc 0, pid 35871 → 54312, `state = running`. The gui domain is also readable (`launchctl print` OK).

## Fix options (for triage)

1. Non-Aqua session and the service is already loaded in `gui/$UID`: `kickstart -k` it (picks up the new binary; the
   plist path is unchanged) instead of printing the sudo commands.
2. Not loaded: keep today's message (bootstrap into a gui domain from Background still needs `asuser`).

Test: stub `launchctl` with `managername` → Background and `print` → loaded; assert `kickstart -k` is called and no
`sudo` text is printed. Red on current `v0.0.3`.

## Live verification (2026-11-29)

F3-EL1 PASS (m4, 2026-11-29 14:07, HoverFocus v0.0.3 `dc9bff0`, operator SSH install + Claude read-only checks): output "restarted the running agent from this session (launchctl kickstart); no sudo needed.", no sudo text; launchctl print: state running, runs 3, new pid 37335 started 14:07:00 (install time); codesign Authority=HoverFocus Local Signing (not ad-hoc); operator menu screenshot: Running, Enabled.
