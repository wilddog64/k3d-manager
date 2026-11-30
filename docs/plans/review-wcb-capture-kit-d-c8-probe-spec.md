# Blind spec review brief — Web Console B capture kit child d (c8 no-login probe)

**Status:** REVIEW BRIEF — 2026-11-30 · reviewers: Fable, Neon (independent, blind)
**Repo / branch:** k3d-manager, `k3d-manager-v1.47.0`, read only
**Intent approved:** operator, 2026-11-30
**Intent approval words:** "yes, please start plan 5's kit-fix child spec, and have Fable/Neon review. send intents back to me for review and approval"
**Role:** review — change no files, make no network request to Cloudflare or any host; your last message is the review. Do not read other reviewers' output.

## What to review

The spec `docs/plans/web-console-b-capture-kit-d-c8-probe.md`, against the code in `scripts/lib/wcb_capture/` (mainly
`c8c9.py`, `isolation.py`, `filters.py`, `scan.py`, `requests.py`, `rootd.py`), the tests in `scripts/tests/bin/test_wcb_capture_*.py`,
the parent `docs/plans/web-console-b-capture-kit.md` §8, the capture plan `docs/plans/v1.45.0-web-console-b-captures.md` C8, and
the bug `docs/bugs/2026-11-28-wcb-capture-c8-cannot-send-a-request-without-a-jwt.md`. Answer:

1. Does the design make C8 answer its question (does the connector itself refuse a request without a valid Access JWT for
   the app's AUD)? Any way (a) or (d) can be classified `pass` without the connector having refused it, or `fail`/`void`
   wrongly?
2. Are the "Proof of the external behaviour" claims sufficient and correctly applied (cloudflared 2026.11.2 source lines as
   quoted)? Anything the design depends on that is not proved (edge behaviour for the uncovered hostname H2, websocket
   upgrade to an `ssh://` route, the reload log line, `cloudflared access token`)?
3. Security: the H2 exposure during (c), token handling for (d), TLS verification, deleting `cfhome` token files, anything
   the kit could leak or leave open.
4. Tests and Acceptance: is each `must_not` red on the pre-fix code, are the mutants testable as written, does the e2e
   test (`test_wcb_capture_e2e.py`) still work with the stated `main_c8` signature?
5. Missing from Files, Contract readers or What NOT to Do.

Rank findings blocker / should-fix / nit, each with file:line and a concrete failure. Say "none" for a question with no finding.

## Files

Read only: `docs/plans/web-console-b-capture-kit-d-c8-probe.md`, `scripts/lib/wcb_capture/c8c9.py`, `scripts/tests/bin/test_wcb_capture_browser.py`, `scripts/tests/bin/test_wcb_capture_e2e.py`, `docs/plans/web-console-b-capture-kit.md`, and the other files named above.
