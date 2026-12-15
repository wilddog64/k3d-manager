# wcb-capture: c8 requests (a) and (c) cannot run "without a JWT" — cloudflared access ssh always logs in or reuses a token

**Status:** LANDED — fix `bca42756` (2026-11-30, child d spec, Luna `v1470-wcb-c8probe`, Fable + Neon reviewed, intents approved 2026-11-30, ladder mark `offline_tested`); live redo of C8 still to run
**Fix commit:** bca42756
**Fix:** `docs/plans/web-console-b-capture-kit-d-c8-probe.md`
**Priority:** P2 (c8 a/c invalid; b valid; workaround: none in the kit)
**Classified:** P1 by gemini-4-argon-medium, 2026-11-29 — Capture kit c8 unauthenticated probes never send no-JWT requests (`cloudflared access ssh` prompts for login or reuses cached tokens), producing false verdicts without a workaround.
**Introduced by:** `7d51ca09` (capture kit a1, c8 design)
**Should have been caught by:** spec (external behaviour not proved before dispatch)
**Introducing change reviewed:** yes (both)
**Waiting on:** live check — since 2026-12-15
**Branch:** `k3d-manager-v1.51.0` (the fix is on it unchanged: `git diff bca42756 HEAD -- scripts/lib/wcb_capture/` is empty, 2026-12-15)
**Triage:** patch → v1.50.1 — operator, 2026-12-13 ("yes"); was v1.47.0, not fixed there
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

## Status recheck (2026-12-15, Claude)

Asked to write a fix spec, Claude found the fix already specified, reviewed and landed: spec
[`web-console-b-capture-kit-d-c8-probe.md`](../plans/web-console-b-capture-kit-d-c8-probe.md) (intents approved
2026-11-30), commit `bca42756` (in `archive/k3d-manager-v1.47.0`, carried to main by the v1.47.0 release), dispatch
ledger mark `offline_tested`. The "Waiting on: dispatch" line was stale. On `k3d-manager-v1.51.0` today
`scripts/tests/bin/test_wcb_capture_c8probe.py` and `test_wcb_capture_e2e.py` pass (27 passed, m4, 2026-12-15).

What is left is the spec's live evidence `E-C8P-live`, intent approved 2026-11-30: "In the redo sitting, C8 gives a
real answer on whether the connector itself refuses requests without a valid Access token for the app." It needs an
operator sitting with a rebuilt Access app and console tunnel (deleted 2026-11-28 17:19), re-staging the kit, then the
how-to's C8 steps. No new fix spec is needed.

