# Bug: `make install` leaves a hand-started HoverFocus running the old build

**Status:** LIVE-VERIFIED — 2026-12-06 by Claude (F5-EL1 both steps on m4: GUI quit pid 63360 -> launchd pid 79966; SSH-session quit pid 85507 -> kickstarted launchd pid 89904); landed `ddd0fab` on hoverfocus v0.0.4 (2026-11-29) — fix spec `docs/plans/hoverfocus-v0.0.4-f5-install-quits-stray-copy.md`; Claude verified (pre-fix red, 7 mutants red)
**Priority:** P2 — degraded with a workaround: after `make install` the old build keeps running, and once it is quit no HoverFocus runs until the next login or a manual `launchctl kickstart -k` (mechanism below)
**Introduced by:** pre-existing (`make install` manages only the LaunchAgent since v0.0.1)
**Should have been caught by:** none
**Introducing change reviewed:** unknown
**Triage:** P2 → hoverfocus v0.0.4 (Claude, delegated by operator 2026-11-29: "you can triage make install bug then have Fable and Neon review"). Claude's earlier P3 withdrawn: the source shows the stale build is not test-only (mechanism below).
**Classified:** P2 — Argon (`gemini-4-argon-medium`, blind), 2026-11-25: `make install` silently leaves the old binary running until quit and kickstarted.
**Prior art:** exact-slug glob over `docs/hoverfocus/bugs/` (no match); `make find-similar-docs` not run
**Filed:** 2026-11-25
**Detected by:** Claude, L4 live check on m2-air, 2026-11-25

## Observed

The operator had started HoverFocus by hand (`open ~/Applications/HoverFocus.app`, pid 59121, 19:58:47) during the U1
restart test, then pulled L4 and ran `make install` (binary rebuilt 20:03:06). `make install` booted out and
bootstrapped the LaunchAgent, but pid 59121 kept running the pre-L4 binary, so Slack and VS Code were first tested
against old code. After quitting it and `launchctl kickstart -k gui/$(id -u)/com.wilddog64.hoverfocus` (pid 60390,
20:07:21) the L4 check passed.

## Fix direction (for triage)

`make install` warns (or quits it) when a HoverFocus process is running that launchd does not own, e.g. compare
`pgrep -f HoverFocus.app/Contents/MacOS` with the agent's pid from `launchctl print`.

## Mechanism (Claude, 2026-11-29, from source at hoverfocus `f6f4092` and a read-only capture on m4-air)

- `Sources/hoverfocus/main.swift:61-68`: a new process that finds another process with bundle id
  `com.wilddog64.hoverfocus` prints `already running (pid N), exiting` and exits **0**.
- `packaging/com.wilddog64.hoverfocus.plist.tmpl`: `KeepAlive` = `{SuccessfulExit: false}`; `man launchd.plist`
  (m4-air, macOS 26.5.2 25F84, 2026-11-29): "If false, the job will be restarted in the inverse condition", so an exit 0
  is not restarted.
- So `make install` bootstraps the new agent, which sees the hand-started copy and exits 0; launchd leaves it stopped.
  The old build keeps running, and when it is quit nothing restarts HoverFocus. The SSH path has the same hole:
  `launchctl kickstart -k` restarts only the launchd job, which then exits 0 the same way.
- A hand-started copy (`open`) also has ppid 1 (capture: `87963 1 .../MacOS/hoverfocus`), so parentage cannot tell it
  from the agent; `launchctl print` (`pid = N`) is the only source of the agent's pid.

**Fix commit:** ddd0fab (hoverfocus, branch v0.0.4)
**Live evidence:** 2026-12-06 · run operator-m4-make-install · env m4-air · scenario hand-started-copy-gui-and-ssh · commit ddd0fab · proves F5-EL1
Details: step 1 GUI Terminal quit pid 63360, one launchd-owned pid 79966 started 17:43:40; step 2 ssh-started tmux (Background) with agent loaded not running quit pid 85507, kickstart, one launchd-owned pid 89904 started 17:46:18; plus S5 (tmux, agent not loaded) warned only. live_verified mark recorded (hf004-f5, v0.0.4).
