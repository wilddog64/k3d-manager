# hoverfocus v0.0.4 U3 — suspend the border while the pointer is on the other Mac (Universal Control)

**Status:** LANDED — hoverfocus@1c5465d9 (auto: land 2026-12-06; verify pending); Neon blind review addressed (findings 1-8), Claude adjudicated 2026-12-06; intents approved, dispatched 2026-12-06 (`hf004-u3`)
**Review:** rev 1 — Neon (`gemini-4-neon-high`, dispatch `hf004-u3-spec-review-neon`, brief `docs/plans/review-hoverfocus-v0.0.4-u3-spec.md`) NEEDS FIXES (1 blocker, 5 should-fix, 2 nits); all applied in rev 2: uc_probe_test.sh out of the worker gates (its check (e) needs a clean `Sources`); `CGCursorIsVisible` ABI (`boolean_t`); suspended guard in `onTick` and visibility-first probe; edge test only in `.away`, `.returned` change for one log line; checked `CGGetActiveDisplayList`; startup probe on unpause; false-pause cost documented; mirrored-display check and a border-restore live step.
**Tracked:** hoverfocus (OOB repo), not a k3d-manager release.
**Fixes:** [`2026-11-27-hoverfocus-universal-control-border-without-keyboard-and-stale-border.md`](../hoverfocus/bugs/2026-11-27-hoverfocus-universal-control-border-without-keyboard-and-stale-border.md) (P3), border half only
**Approval:** operator 2026-12-06 — "yes, go ahead to do that" (to: "write the fix spec for the border part, pause on leaving and wait for a click on return, as a second v0.0.4 item")
**Repo / branch:** `wilddog64/hoverfocus-private`, task branch from `v0.0.4` (head `ddd0fab`, F5 landed)
**Risk:** low-medium (changes when hover focus runs; a wrong "away" reading pauses hover focus until one click)
**Implementer:** Luna (codex, `gpt-6-luna`). **Verifier:** Claude, from `## Acceptance` only.
**Filed:** 2026-12-06
**Intent approved:** operator, 2026-12-06
**Intent approval words:** "Approve, dispatch" (U3-E1 and U3-EL1 as shown, rev 2); also "Yes, one click is fine", "Keep 500 ms", and "Cover it now" for the remaining arrival gap (→ child spec `docs/plans/hoverfocus-v0.0.4-u3b-arrival-without-seen-departure.md`; U3-EL1 runs after U3b lands, one install)

## Problem (self-contained; the worker cannot read the bug doc)

Two Macs (m2, m4) share one keyboard and pointer through Apple Universal Control, and HoverFocus runs on both.

1. **Border without keyboard.** When the pointer crosses onto a Mac, HoverFocus there hover-focuses the window under it
   and draws its blue border, but typed keys still go to the other Mac. macOS keeps the keyboard on the Mac that had the
   last click, not the one under the pointer (capture 1 below). The border promises something macOS will not do.
2. **Stale border.** On the Mac the pointer left, the border stays on the last window for the whole time the pointer is
   away. `onTick` (`Sources/HoverFocusPlatform/Controller.swift:108-133`) keeps polling every 250 ms while a window is
   tracked (`Sources/HoverFocusCore/TickPolicy.swift:6`), and `FocusIndicatorModel.observeFocused`
   (`Sources/HoverFocusCore/FocusIndicator.swift:48-58`) keeps confirming focused == tracked. The side cost is a 4 Hz
   `CGWindowListCopyWindowInfo` + AX loop while the user works on the other Mac.

HoverFocus cannot move the keyboard between Macs: the event tap is `.listenOnly` and mouse-only
(`Controller.swift:69-73`, `:99-106`), there is no public API, and a synthetic click would click into a window. So the
fix is: **suspend** while the pointer is away (no border, no polling, no dwell, no focus calls), stay suspended after
the pointer comes back, and **resume on the first click on this Mac** (that click is also what moves the keyboard here).
Typing right after a crossing still needs that one click; that part is a Universal Control limit and is documented,
not fixed.

The two reviews of the bug disagreed: suppress the border (Fable: a reset never redraws on return, because the Engine
returns `.none` for the still-focused window, `Sources/HoverFocusCore/Engine.swift:61`) versus reset it (Neon: so the
4 Hz tick stops). This spec does both with a suspended state: the indicator keeps its tracked window but draws nothing
and does not ask for ticks; on the resume click the existing click rule (`FocusIndicator.swift:41-46`: a click on the
tracked window keeps it, any other click resets) decides whether the border comes back.

## External behaviour (proof, before dispatch)

All captures by the operator with `tools/uc-probe.swift` (reads `CGEvent(source: nil).location`, `NSEvent.mouseLocation`,
`CGCursorIsVisible()` via `@_silgen_name`, `CGEventSource.secondsSinceLastEventType(.combinedSessionState, .mouseMoved)`,
outer edge within 2 px of the union of `CGGetActiveDisplayList` bounds with shared seams removed). Sample columns: time
ms, cg x, cg y, ns x, ns y, display, outer_edge, idle s, cursor_visible, frontmost.

- **Capture 1 — keyboard follows the click** (operator, 2026-11-29 ~15:15 PST, HoverFocus quit on both Macs): click
  into iTerm2 on m4, move the pointer to m2 without clicking, type: the characters show in m4's iTerm2.
- **Capture 2 run 2 — departure from m4** (m4-air, macOS 26.5.2, 1920x1080 at 0,0, 2026-11-29 ~15:05 PST):
  ```text
  0      812.57   478.96   ...  false  3.70   false   <- hidden while typing, pointer in-screen
  3144   815.86   478.76   ...  false  0.01   true    <- mouse moves, cursor shown
  4083   1648.46  224.99   ...  false  0.00   true
  4188   1919.98  0.00     ...  true   0.03   false   <- crossed to m2: pinned on the outer edge, hidden
  19389  1919.98  0.00     ...  true   15.16  false   <- still away, idle rising
  21363  1647.36  278.88   ...  false  0.00   true    <- back on m4
  ```
- **Capture 2 run 3 — departure from m2, re-entry flicker** (m2, macOS 26.5.1, 3440x1440 at 0,0, 2026-11-29 ~15:25 PST):
  ```text
  2081   57.16    620.48  ...  false  0.01   true
  2185   0.00     602.87  ...  true   0.01   false   <- left for m4 (left edge), hidden
  14271  0.00     519.00  ...  true   0.01   true    <- re-entry flicker: visible once, still on the edge
  14390  0.00     540.78  ...  true   0.06   false   <- hidden again
  14798  389.23   488.39  ...  false  0.00   true    <- back on m2 (driven from m4's trackpad), off the edge
  19459  0.00     896.73  ...  true   0.03   false   <- left again
  ```
- **Capture 2 run 1** (m4, macOS 26.5.2, ~14:50 PST): cursor hidden for 28 s at the in-screen point (970.05, 280.99),
  outer_edge false: the hidden-while-typing signature.

What this proves, and what the design relies on:

- **Away = cursor hidden AND pointer on the outer edge**, symmetric on both Macs (runs 2 and 3). Hidden while typing has
  the pointer in-screen (run 1; run 2 t=0), so the pair separates the two.
- **The hide is immediate:** the first sample on the edge is already hidden, 0.01-0.03 s after the last mouse movement
  (run 2 4188 ms, run 3 2185 ms; probe interval 100 ms). The design only accepts "away" within 500 ms of the last
  tapped pointer event, which is exactly the window in which `TickPolicy` already ticks at 50 ms (`TickPolicy.swift:5`).
- **Re-entry flickers at the edge** (run 3 14271 ms): one visible sample while still pinned on the edge.
- **A pointer driven from the other Mac is indistinguishable from local input** once it is back (run 3 14.8-19.4 s:
  visible, idle 0.01, in-screen). No probed signal says where the keyboard is; only a click on this Mac does
  (capture 1). Hence resume on click.
- While away the departed Mac's pointer does not move, so its tap gets no events; on return the tap gets `mouseMoved`
  again (the original report: the arriving Mac drew a border, so its tap saw the events).

## Before You Start

1. Read `Sources/HoverFocusPlatform/Controller.swift` (whole: `isPaused` :29-38, `start` :60-97, `eventMask` :99-106,
   `onTick` :108-133, `handle` :146-184, `stop` :364-375, `rearmTimer` :387-421), `Sources/HoverFocusCore/Engine.swift`,
   `FocusIndicator.swift`, `TickPolicy.swift`, `tools/uc-probe.swift` (edge geometry :34-149, cursor visibility
   :28-30, pointer read :233), `Sources/hoverfocus-selftest/main.swift` (`check` :10-17, TickPolicy checks :58-71,
   Engine checks :72-154, `focusIndicatorChecks` :628-849) and `README.md` (Known Limitations :126-137).
2. `git log --oneline -3`; confirm HEAD is `ddd0fab` on the task branch.
3. Run the gates once before changing anything and record each rc (see Worker environment).

## Behaviour

### Core (pure, unit-testable; no AppKit, no CoreGraphics)

1. **New file `Sources/HoverFocusCore/Presence.swift`:**

   ```swift
   public enum PresenceState: Sendable, Equatable { case active, away, returned }
   public enum PresenceChange: Sendable, Equatable { case none, suspended, returned, resumed }

   public struct PresenceTracker: Sendable, Equatable {
       public static let freshPointerMs: UInt64 = 500
       public private(set) var state: PresenceState = .active
       public var isSuspended: Bool { state != .active }
       public init() {}
       public func wantsProbe(msSinceLastPointerEvent: UInt64?) -> Bool
       public mutating func probe(cursorVisible: Bool, onOuterEdge: Bool, msSinceLastPointerEvent: UInt64?) -> PresenceChange
       public mutating func startProbe(cursorVisible: Bool, onOuterEdge: Bool) -> PresenceChange
       public mutating func pointerMoved(onOuterEdge: Bool) -> PresenceChange
       public mutating func mouseDown(onOuterEdge: Bool) -> PresenceChange
   }
   ```

   Transitions (anything not listed: no state change, returns `.none`):

   | From | Input | To | Returns |
   |---|---|---|---|
   | active | `probe` with `!cursorVisible && onOuterEdge && ms != nil && ms < freshPointerMs` | away | `.suspended` |
   | active | `startProbe` with `!cursorVisible && onOuterEdge` (no freshness test) | away | `.suspended` |
   | away | `pointerMoved(onOuterEdge: false)` | returned | `.returned` |
   | away | `pointerMoved(onOuterEdge: true)` (re-entry flicker) | away | `.none` |
   | away | `mouseDown(onOuterEdge: false)` | active | `.resumed` |
   | away | `mouseDown(onOuterEdge: true)` | away | `.none` |
   | returned | `mouseDown` (either edge value) | active | `.resumed` |
   | returned | `pointerMoved` (either) | returned | `.none` |
   | away, returned | `probe`, `startProbe` | unchanged | `.none` |

   `wantsProbe` is true only when `state == .active` and `ms != nil && ms < freshPointerMs`.

2. **New file `Sources/HoverFocusCore/ScreenEdges.swift`:** `public enum ScreenEdges` with
   `public static func isOnOuterEdge(x: Double, y: Double, displays: [IndicatorRect], tolerance: Double = 2.0) -> Bool`,
   a port of `computeOuterEdges` and `isPointWithinOuterEdge` from `tools/uc-probe.swift:34-149` (same seam rule: a
   display edge segment covered by an adjacent display within 1 px, or by an overlapping display, is not outer; same
   2 px distance test to the remaining segments). `IndicatorRect` here is Quartz coordinates (top-left origin, as
   `CGDisplayBounds`). Empty `displays` → `false`. Leave `tools/uc-probe.swift` unchanged (it is a standalone script
   and cannot import the package).

3. **`Engine.swift`:** add `public mutating func cancelPending()` that sets `candidate`, `lastSample`, `lastTarget`
   and `firedWindow` to nil. Nothing else in `Engine` changes.

4. **`FocusIndicator.swift` (`FocusIndicatorModel`):** add `public private(set) var isSuspended = false`,
   `public mutating func suspend()` (sets it; keeps `trackedWindowID`, `isConfirmed`, `decidedMs`) and
   `public mutating func resume()` (clears it). While suspended: `frame(...)` returns nil without calling `bounds`;
   `tracksForTick` returns false; `observeFocused` does nothing. `reset()` also clears `isSuspended`. `decided` and
   `mouseDown` are unchanged.

5. **`TickPolicy.swift`:** add a trailing parameter `suspended: Bool = false` to `interval`; when true it returns nil
   before any other rule. The default keeps every existing caller and test unchanged.

### Platform (`Sources/HoverFocusPlatform/Controller.swift`): only feeds the Core

6. New private state `private var presence = PresenceTracker()`. New private helpers:
   - `displayBounds() -> [IndicatorRect]`: first `CGGetActiveDisplayList(0, nil, &count)`, then
     `CGGetActiveDisplayList(count, &displays, &count)`; both must return `.success`, otherwise return `[]`. Map only
     `displays.prefix(Int(count))` through `CGDisplayBounds` (the second call can return fewer displays than the first
     if one is unplugged in between; the unused slots are 0). Read on each call (no cache: a display change must take
     effect). Do not copy `fetchActiveDisplays` from `tools/uc-probe.swift:199-206`, which ignores both errors and maps
     every slot.
   - `cursorIsVisible() -> Bool`: the SDK declares `CG_EXTERN boolean_t CGCursorIsVisible(void)`
     (`CoreGraphics/CGRemoteOperation.h:203`; `boolean_t` is a 32-bit int). Declare at **file scope** in
     `Controller.swift` (not inside the class; `@_silgen_name` cannot attach to a method):
     `@_silgen_name("CGCursorIsVisible") private func cgCursorIsVisible() -> Int32`, and implement
     `cursorIsVisible() -> Bool { cgCursorIsVisible() != 0 }`. Do not reuse uc-probe's `DarwinBoolean` return type
     (1 byte, wrong ABI) and do not name the Swift function `CGCursorIsVisible` (it would shadow the SDK symbol).
   - `currentPointer() -> CGPoint?`: `CGEvent(source: nil)?.location` (as `tools/uc-probe.swift:233`).
   - `onOuterEdge(_ p: CGPoint) -> Bool`: `ScreenEdges.isOnOuterEdge(x: p.x, y: p.y, displays: displayBounds())`.
7. **`onTick`**: replace the existing first line `guard isRunning, !isPaused else { rearmTimer(); return }` with
   `guard isRunning, !isPaused, !presence.isSuspended else { rearmTimer(); return }` (a timer already queued when
   suspension began must not reach `onScreenWindows()` or AX). Then, before `onScreenWindows()`: if
   `presence.wantsProbe(msSinceLastPointerEvent:)` (same `since` computation as `rearmTimer` :394), call
   `cursorIsVisible()` **first**; only if it is false, read `currentPointer()` and `onOuterEdge(_:)` and call
   `presence.probe(cursorVisible: false, onOuterEdge:, msSinceLastPointerEvent:)` (no pointer → do not probe). With the
   cursor visible, no pointer read and no display-list call happen, so normal mousing (20 Hz ticks for 500 ms after
   each move) costs one `CGCursorIsVisible` call per tick. On `.suspended`, call `suspendForAway()`, then
   `rearmTimer()` and return.
8. **`suspendForAway()`**: `engine.cancelPending()`; `indicator.suspend()`; `indicatorPanel.hide()`;
   `logger.notice("presence away")`.
9. **`handle`**, after the `isPaused` guard and after recording `lastPointerEventMs` and `lastPointer`, before the
   `tapState.target` lookup: if `presence.isSuspended`, compute `let edge = presence.state == .away ?
   onOuterEdge(event.location) : false` (the edge test, and its display-list call, runs only in `.away`, where it
   matters; in `.returned` the tracker ignores it, and this path sees every `mouseMoved`). Call
   `presence.mouseDown(onOuterEdge: edge)` for `.leftMouseDown`, `.rightMouseDown`, `.otherMouseDown`, else
   `presence.pointerMoved(onOuterEdge: edge)`. On `.returned`: `logger.notice("presence returned")` (the tracker
   returns `.returned` only on the away → returned transition, so it logs once per return). Unless the call returned
   `.resumed`: `rearmTimer()` and return (no lookup, no AX, no `indicator.mouseDown`, no `engine.observe`). On
   `.resumed`: `indicator.resume()`, `logger.notice("presence resumed")`, then continue down the existing path
   unchanged (so the click's own `indicator.mouseDown(onWindow:)` decides whether the border comes back, and the click
   sample reaches `engine.observe` as today).
10. **`rearmTimer`** passes `suspended: presence.isSuspended` to `TickPolicy.interval`, so no timer runs while
    suspended; the tap's next event re-arms it after the resume click.
11. **Startup probe**, a private `probeAtStart()`: if `cursorIsVisible()` is false and `currentPointer()` is non-nil,
    call `presence.startProbe(cursorVisible: false, onOuterEdge: onOuterEdge(point))`; on `.suspended` call
    `suspendForAway()`. Call it in **`start`** after `isRunning = true` and before `rearmTimer()` (covers HoverFocus
    restarting, e.g. `make install`, while the pointer is on the other Mac).
12. **`isPaused` didSet** (when it changes) and **`stop`**: set `presence = PresenceTracker()`. In addition, when
    `isPaused` goes true → false and `isRunning`, call `probeAtStart()` after the reset and before the existing
    `rearmTimer()`: the menu's timed pause auto-unpauses after 1800 s (`Sources/hoverfocus/AppDelegate.swift:253-258`),
    possibly while the pointer is on the other Mac, and must then start suspended. `apply(_:)` unchanged. Steps 11-12
    are Platform-only: covered by Claude's diff review and the live check, not the selftest (the selftest covers
    `startProbe` itself, T22).
13. Log lines use `.notice` (persisted, so `log show` finds them) and fixed text exactly `presence away`,
    `presence returned`, `presence resumed`; no other new log lines.

**Known cost (accepted, documented in README):** the away signal can also match on this Mac alone, and then hover
focus pauses until one click: typing within 500 ms of pushing the pointer onto an outer edge (the top 2 px, i.e. the
menu-bar row, the Dock edge, a hot corner); or HoverFocus starting or auto-unpausing while you type with the pointer
resting on an outer edge (`startProbe` has no freshness test). No border is wrongly drawn in either case; the cost is
one click.

### README

14. Add one Known Limitations bullet (`README.md`, after :137):
    "With Universal Control, macOS keeps the keyboard on the Mac you last clicked, not the one under the pointer. While
    the pointer is on the other Mac, HoverFocus hides its border and stops working; when the pointer comes back it stays
    paused until you click once on this Mac, then hover focus works as usual. So typing right after a crossing needs
    one click, and so does hover focus after a round trip in which you did not click on the other Mac. The same pause
    can happen without a second Mac if you start typing within half a second of pushing the pointer onto a screen
    edge (menu bar, Dock edge, a hot corner), or if HoverFocus starts while you type with the pointer on an edge; one
    click resumes it."

No config key is added; `make install`, packaging, `CSkyLight`, `AppCoordinator`, `AppDelegate` and `tools/` are
unchanged.

## Tests (`Sources/hoverfocus-selftest/main.swift`)

New checks, pure Core only (the selftest must not start a `HoverFocusController` with a real tap). Use these exact
`check` names. Add T1-T11, T22 and T23 in a new `@MainActor func presenceChecks()` called before the final summary line;
T12-T15 and T24 in `screenEdgeChecks()`; T16 next to the TickPolicy checks; T17 next to the Engine checks; T18-T21 inside
`focusIndicatorChecks()` as new numbered blocks after block 20.

- **T1** "Presence hidden on edge with fresh pointer suspends": `probe(false, true, 30)` → `.suspended`, state `.away`.
- **T2** "Presence hidden mid-screen does not suspend" (hidden while typing; T1 is its positive control):
  `probe(false, false, 30)` → `.none`, `.active`.
- **T3** "Presence visible on edge does not suspend": `probe(true, true, 30)` → `.none`, `.active`.
- **T4** "Presence freshness boundary": `probe(false, true, 499)` → `.suspended`; on a fresh tracker
  `probe(false, true, 500)` → `.none`; and `probe(false, true, nil)` → `.none`.
- **T5** "Presence edge flicker stays away": from away, `pointerMoved(onOuterEdge: true)` → `.none`, `.away`;
  `mouseDown(onOuterEdge: true)` → `.none`, `.away`, `isSuspended`.
- **T6** "Presence off-edge move returns but stays suspended": away → `pointerMoved(false)` → `.returned`, state
  `.returned`, `isSuspended` true.
- **T7** "Presence click after return resumes": returned → `mouseDown(onOuterEdge: true)` → `.resumed`, `.active`;
  second tracker, returned → `mouseDown(false)` → `.resumed`.
- **T8** "Presence off-edge click while away resumes": away → `mouseDown(false)` → `.resumed`, `.active`.
- **T9** "Presence active pointer events never suspend": active → `pointerMoved(true)`, `pointerMoved(false)`,
  `mouseDown(true)`, `mouseDown(false)` all `.none`, state `.active`.
- **T10** "Presence probes ignored while suspended": away and returned → `probe(false, true, 0)` and
  `startProbe(false, true)` → `.none`, state unchanged.
- **T11** "Presence wantsProbe only active and fresh": active 0 → true, 499 → true, 500 → false, nil → false; away 0 →
  false; returned 0 → false.
- **T12** "ScreenEdges single display uses captured points": display 1920x1080 at 0,0: (1919.98, 0.00) true (run 2),
  (970.05, 280.99) false (run 1), (812.57, 478.96) false; display 3440x1440 at 0,0: (0.00, 602.87) true (run 3),
  (389.23, 488.39) false, (3439.99, 700) true, (1000, 1439.99) true.
- **T13** "ScreenEdges seam between side-by-side displays is not outer": A 1920x1080 at 0,0, B 2560x1440 at 1920,0:
  (1919.99, 500) false, (1920.0, 500) false, (0, 500) true, (4479.98, 500) true, (1920.0, 1200) true (B's left edge
  below A's bottom is not shared).
- **T14** "ScreenEdges seam between stacked displays is not outer": A 1920x1080 at 0,0, B 2560x1440 at 0,-1440:
  (500, 0) false, (500, -0.01) false, (2200, 0) true (B's bottom beyond A's width), (500, -1440) true.
- **T15** "ScreenEdges no displays": any point → false.
- **T16** "TickPolicy suspended stops timer": `interval(candidatePending: true, tracked: true,
  msSinceLastPointerEvent: 0, suspended: true)` == nil, and the same call with `suspended: false` == 0.05 (control).
- **T17** "Engine cancelPending clears candidate": dwell 10; `observe` → pending; `cancelPending()` →
  `!hasPendingCandidate` and `tick(nowMs: 110)` == `.none`; control on a second engine without the cancel:
  `tick(nowMs: 110)` == `.focus(target)`.
- **T18** "Indicator suspended draws nothing and stops tick": decided focus 42; `suspend()` → `frame(...)` nil with a
  counting `bounds` closure never called, `tracksForTick(enabled: true)` false, `trackedWindowID` still 42.
- **T19** "Indicator ignores focus changes while suspended": decided 42 at 100; `observeFocused(42, 200)` (confirms);
  `suspend()`; `observeFocused(99, 5000)` → `trackedWindowID` still 42; control: same steps without `suspend()` →
  nil.
- **T20** "Indicator resume click rule": decided 42, `suspend()`, `resume()`, `mouseDown(onWindow: 42)` →
  tracked 42 and `frame` non-nil; second model: same with `mouseDown(onWindow: 99)` → tracked nil.
- **T21** "Indicator reset clears suspension": decided 42, `suspend()`, `reset()` → `isSuspended` false; then decided
  77 → `frame` non-nil.
- **T22** "Presence start probe ignores freshness": fresh tracker `startProbe(false, true)` → `.suspended`;
  `startProbe(false, false)` and `startProbe(true, true)` on fresh trackers → `.none`.
- **T23** "Presence returned is reported once": away → `pointerMoved(false)` → `.returned`; then
  `pointerMoved(false)`, `pointerMoved(true)`, `pointerMoved(false)` each → `.none`, state still `.returned`; over the
  whole sequence exactly one `.returned` (count them).
- **T24** "ScreenEdges mirrored and overlapping displays": two identical displays 1920x1080 at 0,0 (mirrored): (0, 500)
  true, (1919.98, 500) true, (960, 0) true, (960, 540) false; A 1920x1080 at 0,0 and B 1920x1080 at 960,0 (overlap):
  (1440, 0) true, (960, 500) false (B's left edge lies inside A), (1920, 500) false (A's right edge lies inside B),
  (2879.98, 500) true.

All existing selftest checks stay unchanged and green; `tests/install_test.sh` and `tests/uc_probe_test.sh` are not
edited. The worker does not run `tests/uc_probe_test.sh`: its check (e) (`tests/uc_probe_test.sh:129-135`,
`git diff --quiet -- Package.swift Sources Makefile packaging`) fails on any uncommitted change under `Sources`, which
this task makes by design. Claude runs it after committing the worktree (clean `git diff`).

Red controls (Claude repeats them): the new selftest against the pre-fix sources does not compile (the new types do not
exist), which is red for every new check. The behavioural proof is the mutants, each applied alone to a scratch copy:

| Mutant | Change | Caught by |
|---|---|---|
| a | `probe` ignores `cursorVisible` | T3 |
| b | `probe` ignores `onOuterEdge` | T2 |
| c | `probe` ignores freshness | T4 |
| d | `pointerMoved(false)` from away goes to active | T6 |
| d2 | `.returned` is returned on every `pointerMoved` in `.returned` | T23 |
| e | `mouseDown(true)` from away resumes | T5 |
| f | `ScreenEdges` keeps shared seams as outer (no subtraction) | T13, T14, T24 |
| g | `TickPolicy.interval` ignores `suspended` | T16 |
| h | `cancelPending` is a no-op | T17 |
| i | `frame` ignores `isSuspended` | T18 |
| j | `observeFocused` runs while suspended | T19 |
| k | `reset` leaves `isSuspended` set | T21 |
| l | `startProbe` requires freshness like `probe` (always `.none` with no pointer age) | T22 |

The Controller wiring (steps 6-13) cannot run in the selftest (it needs a real event tap and Accessibility); it is
proven by Claude's diff review against steps 6-13 and by the live evidence U3-EL1.

## Files

| File | Change |
|---|---|
| `Sources/HoverFocusCore/Presence.swift` | new: `PresenceState`, `PresenceChange`, `PresenceTracker` |
| `Sources/HoverFocusCore/ScreenEdges.swift` | new: `ScreenEdges.isOnOuterEdge` (port of the uc-probe geometry) |
| `Sources/HoverFocusCore/Engine.swift` | `cancelPending()` |
| `Sources/HoverFocusCore/FocusIndicator.swift` | `isSuspended`, `suspend()`, `resume()`; `frame`, `tracksForTick`, `observeFocused`, `reset` honour it |
| `Sources/HoverFocusCore/TickPolicy.swift` | `interval(..., suspended: Bool = false)` |
| `Sources/HoverFocusPlatform/Controller.swift` | presence state, helpers, `onTick`/`handle`/`start`/`stop`/`isPaused`/`rearmTimer` wiring, three log lines |
| `Sources/hoverfocus-selftest/main.swift` | T1-T24 (existing checks untouched) |
| `README.md` | one Known Limitations bullet |

## Contract readers

- `TickPolicy.interval` (writer `Sources/HoverFocusCore/TickPolicy.swift:4`): readers `Controller.swift:395`
  (passes the new argument) and `Sources/hoverfocus-selftest/main.swift:58-65` (unchanged, use the default).
- `FocusIndicatorModel` (writer `FocusIndicator.swift:13`): readers `Controller.swift:50`, `:116`, `:118`, `:124`,
  `:161-162`, `:365`, `:381`, `:397`, and the selftest blocks at `main.swift:633-849`. Existing methods keep their
  behaviour when not suspended.
- `Engine` (writer `Engine.swift:3`): readers `Controller.swift:55`, `:112-114`, `:181`, `:378`, `:396`; selftest
  `main.swift:72-154`. `cancelPending` is new, called only from `Controller`.
- `PresenceTracker`, `ScreenEdges` (new): reader `Controller.swift` and the selftest only.
  `grep -rn 'Presence\|ScreenEdges\|cancelPending' Sources tests tools` is empty before the change.
- Log lines `presence away|returned|resumed` (new, subsystem `com.wilddog64.hoverfocus`, category `focus`): read only
  by the live check below; nothing in the repo parses logs (`grep -rn 'log show\|log stream' tests tools` empty).
- `tools/uc-probe.swift` edge geometry: copied, not shared; the script and `tests/uc_probe_test.sh` are unchanged.
- README Known Limitations: human readers only.

## What NOT to Do

- Do not try to move the keyboard: no synthetic clicks, no `CGEventPost`, no activation or AX call to take focus on
  arrival; the event tap stays `.listenOnly` with the same `eventMask`.
- Do not use cursor visibility alone, idle time alone, or edge alone as the away signal; do not hide the border when
  the cursor hides while typing with the pointer in-screen.
- Do not treat seams between local displays as outer edges; do not cache display bounds across display changes.
- Do not read the pointer position or the display list in `onTick` while the cursor is visible, and do not run the
  edge test in `handle` outside `.away`; `onTick` must return before `onScreenWindows()` whenever
  `presence.isSuspended`.
- Do not declare `CGCursorIsVisible` with a `DarwinBoolean`/`Bool` return or inside the class.
- While suspended: no `onScreenWindows()`, no `frontmostWindowID()`, no AX lookup, no `engine.observe`/`tick`, no focus
  call, no timer.
- Do not resume on pointer movement, on a timeout, or on the return itself; only a mouse-down on this Mac resumes.
- Do not change `Engine.observe`/`tick` logic, the dwell rules, `TickPolicy`'s existing intervals, the menu, config
  keys, packaging, `tools/uc-probe.swift` or the install test. Do not edit existing selftest checks.
- Do not start a real `HoverFocusController`, event tap or `log` command in the selftest. Commit nothing; Claude lands.

## Acceptance

```yaml
must:
  - id: U3-M1
    text: "When the cursor is hidden and the pointer sits on an outer edge of this Mac's screens within 500 ms of the last pointer movement (the Universal Control departure signature), HoverFocus hides its border, drops any pending dwell, and runs no ticks, window-list or AX calls until it resumes."
  - id: U3-M2
    text: "After such a departure, HoverFocus stays suspended (no border, no hover focus) when the pointer comes back, including the edge flicker, and resumes on the first mouse-down on this Mac; a click on the window that had the border brings the border back, any other click leaves it off."
  - id: U3-M3
    text: "If HoverFocus starts while the pointer is already away (cursor hidden on an outer edge), it starts suspended."
  - id: U3-M4
    text: "README Known Limitations says the keyboard follows the last click under Universal Control, that HoverFocus hides its border while the pointer is away and waits for one click after it returns."
must_not:
  - id: U3-N1
    text: "The border is hidden or hover focus paused when the cursor hides while typing with the pointer in-screen, or when the pointer rests on an edge with the cursor visible, or when the cursor hides at an edge more than 500 ms after the last movement (invariant; red against mutants a, b, c: T2, T3, T4)."
  - id: U3-N2
    text: "Pointer movement alone (return, edge flicker) resumes hover focus (red against mutants d, e: T5, T6)."
  - id: U3-N3
    text: "A seam between two local displays counts as an outer edge (red against mutant f: T13, T14)."
  - id: U3-N4
    text: "While suspended, a tick timer runs, a stale dwell fires, the border is drawn, or the indicator drops or changes its window on a focus poll (red against mutants g, h, i, j, k: T16-T21; pre-fix: the new checks do not compile)."
  - id: U3-N5
    text: "Any existing selftest check or tests/install_test.sh changes or goes red (worker run); tests/uc_probe_test.sh changes or goes red (Claude's run after committing the worktree)."
  - id: U3-N6
    text: "Each return from the other Mac is reported more than once (red against mutant d2: T23)."
evidence:
  - id: U3-E1
    proves: [U3-M1, U3-M2, U3-M3, U3-N1, U3-N2, U3-N3, U3-N4, U3-N5, U3-N6]
    kind: offline
    intent: "Shows that HoverFocus's new 'pointer is on the other Mac' logic pauses only on the exact pattern your two Macs showed when the pointer crossed (cursor hidden and stuck on the screen edge right after moving), never while you are just typing or resting the pointer on an edge, waits for your click after the pointer comes back, and treats the line between two local monitors as part of the screen; all the existing self-checks still pass."
    text: "swift build and swift run hoverfocus-selftest: 'selftest: N passed, 0 failed' with T1-T24 present by name; tests/install_test.sh under the F5 sandbox-exec command passes; mutants a-l and d2 each applied alone (diff shown) and the named checks print FAIL; the new selftest against pre-fix sources fails to build. tests/uc_probe_test.sh is run by Claude after committing the worktree (clean git diff), not by the worker."
  - id: U3-EL1
    proves: [U3-M1, U3-M2, U3-N1]
    kind: live
    intent: "With the new HoverFocus on both Macs: when you move the pointer from one Mac to the other, the blue border on the Mac you left goes away and no border appears on the Mac you arrive at until you click there; after that one click hover focus works normally again, in both directions. Typing on one Mac with the pointer in the middle of the screen still keeps its border."
    text: "Operator, v0.0.4 build with U3 installed on m2 and m4 (make install on each). Warm-up: pointer on m2, click an m2 window; cross to m4; click an m4 window. Step 1 (m4 to m2): on m4 hover a background window until its border shows; cross to m2 without clicking: the m4 border is gone within about a second; hover m2 windows: no border and no focus change; type: letters land in m4 (unchanged limit); click an m2 window; hover another m2 window: border shows and typing lands there. Step 2: the same from m2 to m4. Step 2b (border restore): on m4 hover a background window until its border shows; cross to m2 and back to m4 without clicking on m2; click once on that same m4 window: its border comes back and hover focus works again. Step 3 control on m4 alone: hover a window until the border shows, leave the pointer mid-screen over it and type until the cursor hides: the border stays; move the pointer to the bottom edge, wait 2 s, type: the border stays. Claude reads (read-only) on m4, and on m2 by ssh or from the operator's paste: log show --last 15m --predicate 'subsystem == \"com.wilddog64.hoverfocus\" AND eventMessage BEGINSWITH \"presence\"' shows on the departed Mac 'presence away' at each crossing, then 'presence returned' and 'presence resumed' on the click, in that order, and no 'presence away' during step 3."
interface:
  - "HoverFocusCore: PresenceTracker, PresenceState, PresenceChange, ScreenEdges.isOnOuterEdge, Engine.cancelPending, FocusIndicatorModel.suspend/resume/isSuspended, TickPolicy.interval(suspended:)"
  - "Log lines (notice): presence away, presence returned, presence resumed"
  - "README.md: Known Limitations, Universal Control bullet"
```

## Worker environment and gates

Run from the hoverfocus checkout on the task branch. Gates, each with its rc and the proving lines in the report:

1. `swift build --disable-sandbox`
2. `swift run --disable-sandbox hoverfocus-selftest` → `selftest: N passed, 0 failed`; list the 24 new check names
   from the source.
3. `sandbox-exec -p '(version 1)(allow default)(deny process-exec (literal "/usr/bin/sudo") (literal "/bin/launchctl") (literal "/usr/bin/pgrep") (literal "/bin/kill"))' env SWIFT_BUILD_FLAGS=--disable-sandbox bash tests/install_test.sh`
4. For each mutant a-l and d2: apply it alone, run gate 2, show the FAIL lines, restore, show `git diff --stat` is
   the change only.

Do not run `tests/uc_probe_test.sh` (its check (e) needs a clean `Sources`; Claude runs it after committing).

## Worker definition of done

- Change only the files in the table. Report each command, its rc and the proving lines; list every error seen; show
  each mutant's failing output and the restore. Commit nothing; Claude lands.
