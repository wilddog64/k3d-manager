# wcb-capture: c8 requests (a) and (c) cannot run "without a JWT" — cloudflared access ssh always logs in or reuses a token

**Status:** OPEN
**Fix:** `docs/plans/web-console-b-capture-kit-d-c8-probe.md`
**Priority:** P2 (c8 a/c invalid; b valid; workaround: none in the kit)
**Classified:** P1 by gemini-4-argon-medium, 2026-11-29 — Capture kit c8 unauthenticated probes never send no-JWT requests (`cloudflared access ssh` prompts for login or reuses cached tokens), producing false verdicts without a workaround.
**Introduced by:** `7d51ca09` (capture kit a1, c8 design)
**Should have been caught by:** spec (external behaviour not proved before dispatch)
**Introducing change reviewed:** yes (both)
**Waiting on:** dispatch — since 2026-11-29
**Branch:** `k3d-manager-v1.47.0`
**Triage:** enabling work → v1.47.0 plan 5 child (web console part B; no slot) — operator, grooming 2026-11-29
**Prior art:** `make find-similar-docs` (n/a: vector store unavailable; exact-slug glob none) — none above threshold

## What happened (operator, sitting 2, 2026-11-28 16:35–16:58 PST)

- (a) Access required ON, "no JWT": `cloudflared access ssh --hostname …` under scratch HOME printed "A browser
  window should have opened…" and waited; ended by Claude after 9 min (`exit=-15`). The kit verdict says
  `candidate-pass`, but no request was sent.
- (b) after the operator's One-time PIN login: token saved under `cfhome/.cloudflared/`, connection reached sshd —
  valid.
- (c) ran before the dashboard toggle (two Returns) and reused (b)'s cached token (`exit=0`, no login): a repeat of
  (b), not a no-JWT request. Kit verdict `reached` is wrong.
- (d) not run (no second app).

## Cause

`scripts/lib/wcb_capture/c8c9.py:114-123` uses the official client for every request; it never sends an
unauthenticated request. The verdict logic (`:21-35`) cannot tell "client waited for login" from "refused".

## Fix direction

A no-token probe that does not log in (e.g. plain HTTPS/WebSocket request to the hostname, recording status and
`cf-access` headers), proved live first; delete the cached token before (a)/(c); refuse to run (c) until the connector
log shows the new config. Redo needs a rebuilt app/tunnel (deleted 2026-11-28 17:19 before c9).
