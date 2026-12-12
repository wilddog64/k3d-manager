# HoverFocus R1: "Restart HoverFocus" menu item

**Status:** LIVE-VERIFIED 2026-12-06 (R1-EL1 both steps on m4, Claude: launchd 56087->58499; hand 62414->65564) — LANDED — hoverfocus@ac8db85f (auto: land 2026-12-06; verify pending); intents approved; Claude self-review (low risk, no blind review); dispatch after `hf004-u3` lands (one dispatch per file: `Sources/hoverfocus-selftest/main.swift`, `README.md`)
**Tracked:** hoverfocus (OOB repo), not a k3d-manager release.
**Source:** `docs/hoverfocus/ideas.md` row 2026-11-27 ("Restart HoverFocus" menu item)
**Approval:** operator 2026-12-06 — "go with that" (to: "ship it in v0.0.4 with F5 and U3, dispatched right after U3 lands ... I'll write the spec, review it myself, and bring you its intents")
**Repo / branch:** `wilddog64/hoverfocus-private`, task branch from `v0.0.4` (after U3 lands)
**Risk:** low (new menu action; no change to focus, tap, install or launchd plist)
**Implementer:** Luna (codex, `gpt-6-luna`). **Verifier:** Claude, from `## Acceptance` only.
**Filed:** 2026-12-06
**Intent approved:** operator, 2026-12-06
**Intent approval words:** "Approve" (R1-E1 and R1-EL1 as shown; dispatch to Luna as soon as U3 lands)

## Problem (self-contained)

Recovering a stuck HoverFocus (a dead event tap, a stuck border) needs Quit and a manual relaunch from Finder or a
terminal. Add a menu item "Restart HoverFocus" that brings back a fresh copy, owned the same way as the running one.

## External behaviour (proof, before dispatch)

- **launchd marks its job.** m4-air, macOS 26.5.2, 2026-12-06 ~18:50 PST, HoverFocus `ddd0fab` installed by
  `make install` (launchd pid 89904): `ps -E -ww -o command= -p 89904` contains
  `XPC_SERVICE_NAME=com.wilddog64.hoverfocus`, the plist `Label`. A copy started by hand (`open`) is not that job; its
  value differs (not captured; the rule below needs only "exactly equal to the label or not").
- **launchd restarts only on failure.** `packaging/com.wilddog64.hoverfocus.plist.tmpl`: `KeepAlive` =
  `{ SuccessfulExit = false }`, `RunAtLoad` true. A clean Quit therefore stays down; restarting a launchd-owned copy must
  ask launchd: `launchctl kickstart -k gui/<uid>/com.wilddog64.hoverfocus` (kill and restart the job; no sudo in the
  user's own gui domain — the F3 install path already relies on this, live-verified 2026-12-06 step 2: "restarted the
  running agent from this session (launchctl kickstart); no sudo needed").
- **Single-instance guard.** `Sources/hoverfocus/main.swift:63-67`: a new copy exits 0 ("already running") when another
  copy with bundle id `com.wilddog64.hoverfocus` runs. A hand-started copy must therefore be relaunched only after the old
  process has exited.

## Before You Start

Read `Sources/hoverfocus/AppDelegate.swift` (`setupMenu` :60-121, `quit` :295-297), `Sources/hoverfocus/main.swift`
(:55-70), `Sources/HoverFocusCore/` (where pure logic lives), `Sources/hoverfocus-selftest/main.swift` (`check` :10),
`README.md`, `Makefile` (test targets). Do not touch `packaging/`, `Makefile`, `tests/`, `tools/`.

## Change

1. **`Sources/HoverFocusCore/RestartPlan.swift`** (new, pure, no AppKit):

   ```swift
   public enum RestartPlan: Equatable {
       case launchd(target: String)   // "gui/<uid>/<label>"
       case relaunch(bundlePath: String, waitPid: Int32)

       public static let label = "com.wilddog64.hoverfocus"

       public static func choose(xpcServiceName: String?, uid: UInt32, bundlePath: String, pid: Int32) -> RestartPlan {
           if xpcServiceName == label { return .launchd(target: "gui/\(uid)/\(label)") }
           return .relaunch(bundlePath: bundlePath, waitPid: pid)
       }

       /// Executable and argv for Process; never a single shell string with interpolated values.
       public var command: (executable: String, arguments: [String]) {
           switch self {
           case .launchd(let target):
               return ("/bin/launchctl", ["kickstart", "-k", target])
           case .relaunch(let path, let pid):
               return ("/bin/sh", ["-c",
                   "while /bin/kill -0 \"$1\" 2>/dev/null; do /bin/sleep 0.2; done; exec /usr/bin/open \"$2\"",
                   "hoverfocus-restart", String(pid), path])
           }
       }
   }
   ```

   The script text is a constant; pid and path travel only as positional arguments (`$1`, `$2`).

2. **`Sources/hoverfocus/AppDelegate.swift`:**
   - In `setupMenu`, add `NSMenuItem(title: "Restart HoverFocus", action: #selector(restart), keyEquivalent: "")`,
     `target = self`, immediately before the Quit item (after the separator that precedes Quit).
   - `@objc private func restart()`: build the plan with
     `ProcessInfo.processInfo.environment["XPC_SERVICE_NAME"]`, `getuid()`, `Bundle.main.bundlePath`,
     `ProcessInfo.processInfo.processIdentifier`; run `plan.command` with `Process` (`executableURL`, `arguments`), not
     waiting for it. For `.launchd`, do nothing more (launchd terminates and restarts this process). For `.relaunch`,
     call `NSApplication.shared.terminate(nil)` after `try process.run()` succeeds. If `run()` throws, keep running and
     show the error with the existing `postErrorNotification(body:)`; do not terminate.
3. **`README.md`:** one line under the menu description: "Restart HoverFocus — relaunches the app (through launchd when
   it was installed with `make install`, otherwise by reopening the app)."

## Tests (`Sources/hoverfocus-selftest/main.swift`)

Add `func restartPlanChecks()` called before the final summary line; existing checks unchanged.

- **R-T1** "Restart under launchd uses kickstart -k": `choose(xpcServiceName: "com.wilddog64.hoverfocus", uid: 501, …)`
  == `.launchd(target: "gui/501/com.wilddog64.hoverfocus")`; command == `("/bin/launchctl", ["kickstart","-k","gui/501/com.wilddog64.hoverfocus"])`.
- **R-T2** "Restart of a hand-started copy relaunches": `xpcServiceName: nil` → `.relaunch(bundlePath: P, waitPid: 4242)`.
- **R-T3** "Only the exact label means launchd": values `"application.com.wilddog64.hoverfocus.123"`,
  `"com.wilddog64.hoverfocus.extra"`, `"0"`, `""` each → `.relaunch`.
- **R-T4** "Relaunch waits for the old pid before opening": command executable `/bin/sh`, `arguments[1]` contains
  `kill -0 "$1"` before `open "$2"`, `arguments[3]` == `"4242"`, `arguments[4]` == P.
- **R-T5** "Relaunch passes the path as an argument, not in the script": with
  P = `"/Users/x/Apps/Hover \"$(touch /tmp/pwn)\".app"`, `arguments[1]` does not contain P, `$(`, or `pwn`, and
  `arguments[4]` == P exactly.

## Files

| File | Change |
|---|---|
| `Sources/HoverFocusCore/RestartPlan.swift` | new: `RestartPlan` |
| `Sources/hoverfocus/AppDelegate.swift` | menu item and `restart()` |
| `Sources/hoverfocus-selftest/main.swift` | R-T1..R-T5 (existing checks untouched) |
| `README.md` | one line |

## Contract readers

- `com.wilddog64.hoverfocus` label: readers `packaging/com.wilddog64.hoverfocus.plist.tmpl` (Label), `Makefile`
  (launchctl bootout/bootstrap/kickstart/print), `Sources/hoverfocus/main.swift:63` (bundle id, same string). R1 reads
  it; changes none.
- `XPC_SERVICE_NAME`: set by launchd; no existing reader in hoverfocus (`git grep XPC_SERVICE_NAME` empty at `ddd0fab`).

## What NOT to Do

- Do NOT build a shell string with the pid or path interpolated; no `sudo`; no `killall`/`pkill`.
- Do NOT `exit()` with a failure code to make launchd restart (ThrottleInterval delay, and it logs a crash-like exit).
- Do NOT open the new copy before the old one has exited (the single-instance guard would make it exit).
- Do NOT change the plist, Makefile, install tests, focus/tap code or U3 presence code.
- Do NOT commit, update memory-bank, or open a PR.

## Acceptance

```yaml
must:
  - id: R1-M1
    text: "The menu has 'Restart HoverFocus' just above Quit; choosing it in a launchd-started copy runs launchctl kickstart -k gui/<uid>/com.wilddog64.hoverfocus and leaves one copy, owned by launchd, with a new pid."
  - id: R1-M2
    text: "Choosing it in a hand-started copy starts a waiter that reopens the app bundle after this process exits, then quits; one copy remains, with a new pid."
  - id: R1-M3
    text: "If the restart command cannot be started, HoverFocus keeps running and posts an error notification."
must_not:
  - id: R1-N1
    text: "A copy whose XPC_SERVICE_NAME is anything other than the exact label is treated as launchd-owned (red against mutant a: hasPrefix/contains: R-T3)."
  - id: R1-N2
    text: "The relaunch opens the bundle without first waiting for the old pid (red against mutant b: wait loop removed: R-T4)."
  - id: R1-N3
    text: "The bundle path or pid is interpolated into the shell script text (red against mutant c: path in script: R-T5)."
  - id: R1-N4
    text: "kickstart runs without -k (red against mutant d: R-T1)."
  - id: R1-N5
    text: "Any existing selftest check or tests/install_test.sh changes or goes red."
evidence:
  - id: R1-E1
    proves: [R1-N1, R1-N2, R1-N3, R1-N4, R1-N5]
    kind: offline
    intent: "Shows the restart picks the right way to come back (through launchd only when launchd really started it, otherwise by reopening the app after the old copy has fully quit), never builds a command out of the app's path, and that all existing self-checks and install tests still pass."
    text: "swift build; swift run hoverfocus-selftest prints 'N passed, 0 failed' with R-T1..R-T5 by name; tests/install_test.sh under the F5 sandbox-exec command passes; mutants a-d each applied alone turn their named check FAIL; R-T1..R-T5 do not build against pre-fix sources."
  - id: R1-EL1
    proves: [R1-M1, R1-M2]
    kind: live
    intent: "On your Mac, Restart HoverFocus from the menu brings HoverFocus back within a few seconds, both when it was installed normally and when you opened it by hand, and there is only ever one copy running afterwards."
    text: "Operator on m4 after make install: (1) menu → Restart HoverFocus; Claude reads pgrep -x -U $(id -u) hoverfocus before and after (one pid, new, equal to launchctl print pid). (2) launchctl bootout the agent, open ~/Applications/HoverFocus.app, menu → Restart HoverFocus; Claude reads one pid, new, not the old one, and launchctl print still has no job."
interface:
  - "HoverFocusCore: RestartPlan (launchd, relaunch), RestartPlan.choose, RestartPlan.command"
  - "Menu: 'Restart HoverFocus' above Quit"
```

R1-M3 has no offline check (AppKit path); covered by Claude's diff review.

## Worker environment and gates

1. `swift build` and `swift run hoverfocus-selftest` (0 failed).
2. `tests/install_test.sh` under the same `sandbox-exec` command F5 used (see `tests/install_test.sh` header).
3. Mutants a-d: apply each alone with an exact-once replacement, run the selftest, show the named check FAIL, restore.
4. Do not run `tests/uc_probe_test.sh` (its check (e) fails on uncommitted `Sources/`; Claude runs it after commit).

## Worker definition of done

Report: files changed, selftest summary line, install test result, the four mutant results with the failing check names.
