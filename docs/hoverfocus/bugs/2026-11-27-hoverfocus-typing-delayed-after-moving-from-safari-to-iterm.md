# Bug: after hovering from Safari to iTerm, the first keystrokes are delayed or go to Safari

**Status:** OPEN — triaged 2026-11-29
**Priority:** P3 (Fable P3 provisional; operator-approved triage 2026-11-29)
**Introduced by:** unknown
**Should have been caught by:** unknown
**Introducing change reviewed:** unknown
**Waiting on:** live check — since 2026-11-29
**Classified:** Fable blind classification from this doc alone, 2026-11-29 (stand-in for Argon: agy signed out)
**Triage:** P3, needs evidence (operator 2026-11-29): capture whether keys are late or misrouted, pause length, and dwellMs 0; re-triage on the capture (P2 if keys misroute or stall after the dwell)
**Branch:** none yet
**Prior art:** exact-slug glob: none; `make find-similar-docs` not run
**Filed:** 2026-11-27, Claude, from operator report (HoverFocus v0.0.3 branch `a4244b6`)
**Component:** `hoverfocus` `Sources/HoverFocusCore/Engine.swift` (dwell :78), `Controller.swift` `applyDecision` :322
(`enableAccessibilityTree`, `hf_focus_without_raise`)

## Report (operator, 2026-11-27)

"sometime HoverFocus delay the text input if focus on Safari and move cursor back to iTerm". Intermittent.

## What is known

- Focus changes only after the pointer has been still for `dwellMs` (default 150 ms, `docs/config.md:12`); keys typed
  before that go to the previous window by design.
- Each decision calls `enableAccessibilityTree(pid:)` and then the private no-raise focus call; either could stall when
  the previous app is Safari (a large accessibility tree).
- Not yet known: whether the keys are late (arrive in iTerm after a pause) or misrouted (land in Safari), and how long
  the pause is. Capture: `log stream --predicate 'subsystem CONTAINS "hoverfocus"'` while reproducing, plus whether it
  happens with `dwellMs` 0.

## Finding 2026-11-29 — iTerm2 aggressive focus-follows-mouse differs between hosts

- m4 (iTerm2 3.7.9, macOS 26.5.2): `AggressiveFocusFollowsMouse = 1`; iTerm2 raised itself when the pointer entered it
  behind Chrome. HoverFocus logged only `ax-enable` lines (no `focus failed`), default config (`raiseApps = []`), so the
  raise came from iTerm2, not HoverFocus.
- m2 (iTerm2 3.7.9, macOS 26.5.1): `AggressiveFocusFollowsMouse = 0`; no raise. `FocusFollowsMouse = 1` and
  `StealKeyFocus = 1` on both hosts.
- Operator chose to match m2: m4 set to `0` on 2026-11-29 (takes effect after iTerm2 restart). Retest the typing delay
  on m4 after the restart; two activators reacting to the same pointer entry is a candidate cause.
- v0.0.4 candidate: README "known conflicts" note for apps with their own focus-follows-mouse.
- 2026-11-29 live result (operator, m4 after iTerm2 restart): iTerm2 behind Chrome no longer raises on pointer entry.
  Raise symptom resolved by the setting; typing-delay retest on m4 still open.
