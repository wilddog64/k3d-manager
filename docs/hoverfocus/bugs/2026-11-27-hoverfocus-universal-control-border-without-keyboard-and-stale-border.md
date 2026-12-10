# Bug: HoverFocus under Universal Control draws the focus border on the second Mac but keys do not follow, and the border stays after the cursor leaves

**Status:** OPEN — captured, not triaged
**Priority:** P3 (operator approved 2026-11-28: "P3 approved", after Fable P3 / Neon P2-then-P3; rises to P2 if, with HoverFocus quit on both Macs, typing follows the pointer without a click)
**Classified:** P3 by gemini-4-argon-medium, 2026-11-29 — Universal Control natively requires a click to transfer keyboard focus across Macs; the misleading focus border and lingering stale border are cosmetic indicator issues.
**Introduced by:** pre-existing (cross-Mac use never designed for)
**Should have been caught by:** none
**Introducing change reviewed:** unknown
**Waiting on:** fix running — since 2026-12-06
**Triage:** → hoverfocus v0.0.4 — operator, grooming 2026-11-29
**Prior art:** exact-slug glob: none; `make find-similar-docs` not run
**Filed:** 2026-11-27, Claude, from operator report (HoverFocus v0.0.3 branch `a4244b6`, installed on m4 and m2)
**Component:** `hoverfocus` `Sources/HoverFocusPlatform/Controller.swift` (`handle` :141, `applyDecision` :322, indicator)

## Report (operator, 2026-11-27)

m2 and m4 share one keyboard and pointer through Apple Universal Control. Moving the cursor from m2 onto m4: HoverFocus
on m4 turns the hovered window's border blue, but typed text does not arrive there. Moving the cursor back to m2: the
blue border on m4 stays.

## What is known

- HoverFocus on m4 receives the pointer events (the border is drawn, so the tap saw `mouseMoved` and the engine
  decided). Pointer position comes only from tapped events (`lastPointer = event.location`, `Controller.swift:148`).
- Default focus path is `hf_focus_without_raise` (no app activation); the raise path sets `kAXFrontmostAttribute`.
- Not yet known: whether the keys stay on m2 (Universal Control keeps the keyboard on the Mac that last had a click)
  or are lost on m4 (activation did not take). Operator test: with the border showing and no click, type and see where
  the letters go.
- **Local control (operator screenshot, m4, 2026-11-27 18:52):** with m4's own keyboard and trackpad, hovering iTerm
  behind BetterTouchTool gives iTerm the blue border and typed text lands in iTerm while BetterTouchTool stays on top.
  Focus-without-raise works on m4, so the cross-Mac failure is not an m4 install, grant or focus-call problem; the
  leading explanation is that Universal Control keeps the keyboard on m2 until a click on m4 (still to confirm).
- Stale border: after the cursor leaves m4, m4's HoverFocus gets no more events, so the indicator keeps its last state.

## Possible directions (for triage, not a spec)

- Hide or dim the indicator when no pointer event has arrived for N seconds and the last pointer was at a display edge.
- If keys stay on m2: document as a Universal Control limit (hover cannot move the keyboard between Macs).

## Update — 2026-11-27 20:30 PST (after C1 `6bd845c`, signed build on m4)

Operator: crossing from m2 to m4, HoverFocus focuses the hovered m4 window ("it does have focus"), but typed text does
not arrive. Together with the m4-local control (keys reach a hover-focused, unraised window when m4's own keyboard is
used), this points to Universal Control keeping keyboard input on m2 until a click on m4. HoverFocus cannot move the
keyboard between Macs (no public API; a synthetic click would click into the window). Proposed resolution for triage:
document as a limitation with the workaround "click once after crossing"; keep the stale-border half as the fixable
part (hide the border when the pointer leaves the screen).

## Update — 2026-11-28 (operator report on m4; return trip)

Operator: "move cursor from m2 to m4 the iTerm window border will turn blue but not able to type. click the m4 iTerm2
and move cursor back to m2 iterm, m4 iterm blue line will not go away, and can't type on m2 iterm until I click it".

New: the **return trip** has the same shape. After a click on m4, moving back onto m2's iTerm2 does not bring typing
back to m2 without a click. On m2, `Engine.observe` returns no action when the hovered window already equals
`state.focusedWindowID` (hoverfocus `Sources/HoverFocusCore/Engine.swift:61`, v0.0.3 `6bd845c`); m2's iTerm2 was never
unfocused locally, so HoverFocus has nothing to do, consistent with Universal Control holding the keyboard on m4 until a
click on m2. The decisive capture is still open: with HoverFocus **quit on both Macs**, does typing follow the pointer
without a click? (A duplicate doc filed in the hoverfocus repo on 2026-11-28 was removed in favour of this one.)

## Blind reviews — 2026-11-28 (Fable; Neon `gemini-4-neon-high`, brief `docs/plans/review-hoverfocus-universal-control.md`)

**Priority:** Fable P3 (conditional); Neon P2 now, P3 once capture 1 rules HoverFocus out. Both: P2 if, with HoverFocus
quit on both Macs, typing follows the pointer without a click (then the suspect is the SkyLight focus sequence,
`Sources/CSkyLight/CSkyLight.c:79-97`).

Agreed findings:
- HoverFocus cannot touch keystrokes: the event tap is `.listenOnly` and mouse-only (`Controller.swift:69-73`, `:99-105`).
- `Engine.swift:61` is right for the return trip but is not the cause; a second gate, `firedWindow`
  (`Engine.swift:54-56`, `:65`, `:92`), blocks the same case. Re-firing would not help: on m4 the focus call succeeded
  and the window had focus, yet keys did not arrive.
- The stale border is designed behaviour, not "no more events": `onTick` keeps polling every 250 ms
  (`TickPolicy.swift:6`) and `observeFocused` sees focused == tracked (`FocusIndicator.swift:47-48`). It also stays on
  one Mac when the pointer goes to the desktop. Side cost: a 4 Hz CGWindowList + AX loop while the user is on the
  other Mac.
- Clicking the tracked window does not clear the border (`FocusIndicator.swift:37-42`, asserted in the selftest).
- No proven "pointer left this Mac" signal: Quartz may clamp the cursor to the edge; `CGCursorIsVisible` is unsafe
  (hidden while typing); edge + idle heuristics hide the border for someone parked at an edge, and must ignore seams
  between local displays. Needs a probe before a spec.
- Diagnostics: only `ax-enable` and `focus failed` are logged; no decision/skip lines.
- Keyboard: no public API; any synthetic click (title bar, desktop, content) is unproven to move Universal Control's
  keyboard and risks raising, tab hits, zoom or drags. Recommended: document the limitation.
- Disagreement to settle in the spec: Fable says **suppress** the border (a reset never redraws on return to the same
  still-focused window, since the Engine returns `.none`); Neon says **reset** (so the 4 Hz tick stops). Both goals hold
  with a suspended state: hide and stop polling while away, redraw on the next pointer event over the tracked window.
- Captures to add: keys land where (visible prompt on both Macs), both directions, with TextEdit as well as iTerm2;
  `lsappinfo front` on each Mac during the excursion; the physical keyboard used; macOS versions; whether
  BetterTouchTool or other taps run; border duration over 1 s.

## Capture 2, run 1 (operator, m4-air, macOS 26.5.2, 2026-11-29 ~14:50 PST; `tools/uc-probe.swift --seconds 30`, HoverFocus v0.0.3 running)

```text
uc-probe v1 macOS 26.5.2 displays=1 2:1920x1080@0,0
0      970.05   280.99   970.05   799.01   2  false  18.62  false  com.googlecode.iterm2
5012   970.05   280.99   970.05   799.01   2  false  23.59  false  com.googlecode.iterm2
10024  970.05   280.99   970.05   799.01   2  false  28.60  false  com.googlecode.iterm2
15032  970.05   280.99   970.05   799.01   2  false  33.61  false  com.googlecode.iterm2
20034  970.05   280.99   970.05   799.01   2  false  38.61  false  com.googlecode.iterm2
25134  970.05   280.99   970.05   799.01   2  false  43.71  false  com.googlecode.iterm2
28160  1691.92  406.14   1691.92  673.86   2  false  0.01   true   com.googlecode.iterm2
28264  1691.07  402.90   1691.07  677.10   2  false  0.06   true   com.googlecode.iterm2
...    (8 more samples 28.4–29.3 s, pointer moving locally, cursor_visible true, idle ≤ 0.10)
```

**Reading (Claude) — CORRECTED after run 2, see below: run 1 most likely never crossed. The pointer sat hidden-while-typing at (970, 281) and moved locally at 28 s; the claims below about a frozen in-screen position while away are withdrawn.**
- The pointer was already on m2 when the probe started (idle 18.6 s at t=0, cursor hidden), so this run caught the
  **return** at t≈28.2 s but not the departure.
- **While the pointer is on the other Mac, m4 reports a frozen, in-screen position** (970, 281; `outer_edge=false`,
  not at the screen edge it left through) with `cursor_visible=false` and `idle_sec` rising. A HoverFocus on m4 polling
  the pointer therefore still sees it over whatever window sits at that point. That explains the **stale border on
  m4**, and a dwell could fire on that window during the excursion.
- On return the position jumps (to 1691, 406, also not an edge), the cursor becomes visible and idle resets.
- Candidate "away" signal: cursor hidden **and** no mouse movement. Caveat: macOS also hides the cursor while typing
  (hide-until-mouse-moves), with the same two values, so a fix cannot use them alone without hiding the border while the
  user types. Needs the departure moment to look for a distinguishing jump.
- Still needed: run 2 starting with the pointer on m4 (to capture departure); capture 1 (HoverFocus quit on both Macs:
  where do keys land without a click); where keys landed during the excursion; BetterTouchTool running or not.

## Capture 2, run 2 (operator, m4-air, macOS 26.5.2, 2026-11-29 ~15:05 PST; same command, pointer started on m4, HoverFocus running)

Key samples (full output pasted in session; 77 samples):

```text
uc-probe v1 macOS 26.5.2 displays=1 2:1920x1080@0,0
0      812.57   478.96   812.57   601.04   2  false  3.70   false  com.googlecode.iterm2   <- hidden while typing, in-screen
3144   815.86   478.76   815.86   601.24   2  false  0.01   true   com.googlecode.iterm2   <- mouse moves, cursor shown
4083   1648.46  224.99   1648.46  855.01   2  false  0.00   true   com.googlecode.iterm2
4188   1919.98  0.00     1919.98  1080.00  2  true   0.03   false  com.googlecode.iterm2   <- crossed to m2
9203   1919.98  0.00     1919.98  1080.00  2  true   4.97   false  com.googlecode.iterm2
19389  1919.98  0.00     1919.98  1080.00  2  true   15.16  false  com.googlecode.iterm2
21363  1647.36  278.88   1647.36  801.12   2  false  0.00   true   com.googlecode.iterm2   <- back on m4
```

**Reading (Claude):**
- **Departure signature:** the pointer runs to the top-right corner and m4 then holds it **pinned at the outer edge**
  (1919.98, 0.00; `outer_edge=true`) with the cursor **hidden** and `idle_sec` rising, for the whole excursion
  (4.2 s → 19.4 s). Return: position jumps back into the screen, cursor visible, idle resets.
- **Hidden-while-typing signature** (run 2 t=0, and all of run 1 before 28 s): cursor hidden, idle rising, but the
  position is **inside** the screen (`outer_edge=false`).
- So **cursor hidden AND pointer on the outer edge** separates "pointer is on the other Mac" from "cursor hidden because
  the user is typing". A fix can enter a suspended state on that pair (hide the border, no dwell, no focus calls) and
  leave it on the next visible pointer movement.
- Stale border: while away, m4's pointer is parked at y=0 (menu bar row), over no app window, and HoverFocus keeps the
  border on the last window. Consistent with the report.
- Still needed: capture 1 (HoverFocus quit on both Macs; where keys land without a click), where keys landed during this
  excursion, BetterTouchTool running or not.

## Capture 1 (operator, 2026-11-29 ~15:15 PST)

HoverFocus quit on both Macs; click into iTerm2 on m4, move the pointer to m2 without clicking, type: **the characters
show in m4's iTerm2** (operator: "the characters will show on m4 iTerm").

**Reading (Claude):** macOS does not move the keyboard to the other Mac when the pointer crosses; it stays with the last
click. So the doubtful P2 condition in the Priority line ("typing follows the pointer without a click") is **not met:
P3 stands**. The reported "border on m2 but keys don't follow" is HoverFocus on m2 drawing a border for a window that
cannot receive the keyboard until the user clicks, i.e. the border promises something macOS will not do. Fix direction:
m4 suspends on (cursor hidden AND pointer on the outer edge) per run 2; m2 needs its own signal for "pointer arrived via
Universal Control, keyboard still on the other Mac". Next capture: the probe **on m2** during an m4 → m2 → m4 crossing,
to see what m2 reports for an arriving remote pointer.

## Capture 2, run 3 — probe on m2 (operator, m2, macOS 26.5.1, 2026-11-29 ~15:25 PST; display 3440x1440; HoverFocus running)

Key samples (full output pasted in session):

```text
uc-probe v1 macOS 26.5.1 displays=1 2:3440x1440@0,0
0      1851.58  579.79  ...  2  false  0.00   true   com.googlecode.iterm2   <- local movement on m2
2081   57.16    620.48  ...  2  false  0.01   true   com.googlecode.iterm2
2185   0.00     602.87  ...  2  true   0.01   false  com.googlecode.iterm2   <- left for m4 (left edge)
12189  0.00     602.87  ...  2  true   10.02  false  com.googlecode.iterm2
14271  0.00     519.00  ...  2  true   0.01   true   com.googlecode.iterm2   <- re-entry flicker at the edge
14390  0.00     540.78  ...  2  true   0.06   false  com.googlecode.iterm2
14798  389.23   488.39  ...  2  false  0.00   true   com.googlecode.iterm2   <- back on m2, driven from m4's trackpad
19356  134.62   922.57  ...  2  false  0.01   true   com.googlecode.iterm2
19459  0.00     896.73  ...  2  true   0.03   false  com.googlecode.iterm2   <- left again at 19.5 s
```

**Reading (Claude):**
- **The away signature is symmetric:** m2 leaving to m4 looks exactly like m4 leaving to m2 (pinned on the outer edge,
  cursor hidden, idle rising). One rule covers both Macs.
- **A pointer driven from the other Mac's trackpad is indistinguishable** in these fields from local input (14.8–19.4 s:
  visible, idle ≈ 0.01, in-screen, m2's own frontmost app). The probe has no signal for "remote pointer, keyboard elsewhere".
- **Re-entry flickers** at the edge (one visible sample, then hidden again) before the pointer moves in; a state machine
  must require visible **and** off the edge to count as "returned".
- **Fix direction that needs no new signal** (from capture 1: the keyboard follows clicks, not the pointer): on
  away → returned, HoverFocus stays **suspended until the first click on this Mac** (no border, no dwell, no focus calls),
  then resumes normal hover focus. Cost: after a round trip where the keyboard never left, one click is needed to resume.
  Alternative to evaluate in the spec: read the event-source pid of mouse events in the existing listen-only tap to tell
  Universal Control-injected events apart (unproven; needs its own probe).

## Other input tools (operator screenshot of m2's Accessibility list, 2026-11-29)

Granted Accessibility on m2: BetterMouse, BetterSnapTool, BetterTouchTool, Hammerspoon, SteerMouse (and its manager),
Show Desktop, KeyboardCleanTool, Parallels, iTerm, Claude, HoverFocus. Several are pointer/event tools that can install
event taps; whether they are running during the captures is not recorded. None changes the probe readings (the probe reads
macOS state, not other taps), but the fix spec should be tested with them running.

## Fix plan — 2026-12-06

Operator: border half fixed by U3 (`docs/plans/hoverfocus-v0.0.4-u3-universal-control-suspend-border.md`, dispatched `hf004-u3`, intents approved; one click to resume and the 500 ms window accepted). Remaining arrival case ("Cover it now") → child `docs/plans/hoverfocus-v0.0.4-u3b-arrival-without-seen-departure.md`, capture first. Keyboard-follows-click stays a documented Universal Control limit.
