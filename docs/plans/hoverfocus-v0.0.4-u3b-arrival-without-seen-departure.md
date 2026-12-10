# HoverFocus U3b: no border on arrival when this Mac never saw the pointer leave

**Status:** STUB — capture first (no proven signal yet); child of `docs/plans/hoverfocus-v0.0.4-u3-universal-control-suspend-border.md`
**Parent:** hf004-u3 (enabling/child work: same release, no slot)
**Tracked:** hoverfocus (OOB repo), not a k3d-manager release.
**Approval:** operator 2026-12-06 — "Cover it now" (to: "a Mac that never saw the pointer leave can still draw a border once on arrival, until one round trip ... OK to leave that for a follow-up?")
**Intent approved:** pending
**Filed:** 2026-12-06

## Gap

U3 enters `away` only on the departure signature (cursor hidden, pointer on an outer edge, within 500 ms of the last
movement). If a Mac misses that (its cursor hides later than 500 ms, or HoverFocus was busy), it stays `active`; when
the pointer later arrives from the other Mac, it draws a border for a window that cannot take the keyboard (the
keyboard follows the last click, capture 1, 2026-11-29). U3 covers start-up and unpause only.

## Capture needed before a spec (prove external behaviour)

Probe (`tools/uc-probe.swift`, extended read-only if needed) on both Macs during crossings, recording per sample:
cursor visible, position, outer edge, seconds since last mouse event, and seconds since last key-down
(`CGEventSourceSecondsSinceLastEventType`, combined session) — to learn whether key-down idle on the arrival Mac tells
"keyboard is on the other Mac" apart from local typing, and whether it needs Input Monitoring. Cases: late hide
(rest at the edge > 1 s before crossing), crossing with the keyboard left behind, local typing at an edge.

**Capture tool ready (Claude, 2026-12-07, hoverfocus@617529e):** `tools/uc-probe.swift --extended` adds `keydown_idle_sec`
and `epoch_ms`; `tools/uc-capture.sh --peer m2-air.local` runs the probe on both Macs in their GUI sessions (temporary
LaunchAgent), prompts the six cases (baseline, normal, late hide, keyboard left behind, local typing at an edge,
long-gap arrival) and runs `tools/uc-analyze.py`. Self-test 20261207T125257Z: m2 GUI-session samples valid (1 display,
Safari frontmost), clock offset 13 ms; m4 screen was locked (analyzer warned as designed). `tests/uc_probe_test.sh` 7/7.
Next: operator runs the guided capture from a local Terminal on m4 with both screens unlocked (~4 min).

## Candidate directions (decide after the capture)

- Arrival rule: on the first pointer movement after a long no-mouse-event gap with the pointer coming off an outer
  edge, enter `returned` (wait for a click) instead of focusing.
- Late-departure rule: hidden + outer edge + no mouse events for N s, guarded by recent local key-down.
