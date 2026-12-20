# The hub tries to extend an expired sandbox every 30 minutes

**Status:** OPEN — captured, triaged 2026-12-13
**Priority:** P3 (proposed)
**Classified:** P3 by Neon (gemini-4-neon-medium, blind, doc only), 2026-12-20 — agrees: "Background hygiene noise creating repeated failure screenshots for an already-expired sandbox."
**Introduced by:** pre-existing
**Should have been caught by:** live check
**Introducing change reviewed:** unknown
**Triage:** carry → v1.51.0 — operator, groom 2026-12-13 ("go with your suggestion")
**Branch:** k3d-manager-v1.51.0
**Waiting on:** dispatch — since 2026-12-13
**Prior art:** `docs/bugs/2026-11-18-federate-acg-targetdown-fires-for-days-after-sandbox-gone.md` (mentions the same files) and `docs/bugs/2026-12-01-acg-extend-swallows-cdp-error-launches-doomed-second-chrome.md` — read, different root cause

## What happened

Hub, 2026-12-13: 22 `acg-extend-failure-*-missing_extend_button.png` files since 22:16 the evening before, one every 30 minutes
(`com.k3d-manager.acg-watch`, interval 1800 s). The recorded sandbox dates from about 2026-11-11. Each run opens a browser page and fails because the
button is not there.

## Fix options (for triage)

Stop after a few failures in a row, or when the recorded sandbox is older than its longest possible life, and say so once.
