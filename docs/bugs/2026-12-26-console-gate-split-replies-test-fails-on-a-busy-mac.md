# Bug: the test for split terminal replies fails on a busy Mac

**Status:** LANDED with this document, checked offline by Claude 2026-12-26
**Priority:** P3 (test only; the gate is right)
**Introduced by:** pre-existing
**Should have been caught by:** review
**Introducing change reviewed:** unknown
**Prior art:** `docs/bugs/2026-11-22-web-console-totp-tests-connect-before-listen.md` (by name) — also a test that depends on timing, other cause

## Symptom

A nightly run was red in `test_web_console_totp.py::test_N2_M6_gate_relay_at_pty[split-replies]`. Repeated on a quiet Mac it passes.

## Cause

`scripts/libexec/k3dm-console-gate.py` holds half a terminal reply for 0.1 s, then hands it on, so that a single Esc key is not kept back.
The test sends each reply in two halves with 0.05 s between them. When the Mac stops the test for more than 0.1 s, the gate rightly hands on
the first half alone, and the test waits for the whole reply. Shown with a pause of 0.1 s: the same assertion is red each time, also with a longer
idle time. The traceback of the nightly run was not kept, so this cause is proven for the test, and probable for that run.

## Fix

The test gives the gate a clock that runs four times slower (`slow_clock`), so half a reply may take 0.4 s, and idle comes after 3 s. The
gate itself does not change.

## Checks

- green as it is, and green with a pause of 0.2 s
- red when a reply counts as activity, red when the gate does not hold half a reply
