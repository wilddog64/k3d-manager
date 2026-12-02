# wcb-capture c8 — a request without an Access token (proof first, then spec)

**Status:** design note rev 2, 2026-11-28 — parent `docs/bugs/2026-11-28-wcb-capture-c8-cannot-send-a-request-without-a-jwt.md`.
Not dispatchable: no Acceptance until the live proof below exists (rule: prove external behaviour before dispatch).
**Intent approved:** n/a (no evidence items yet)
**Review:** rev 1 Fable + Neon blind (folded below)
**Repo / branch:** k3d-manager, `k3d-manager-v1.47.0`

## Problem

C8 asks whether the origin side (cloudflared "Protect with Access", `originRequest.access.required`) refuses a request
that carries no valid Access JWT, versus the edge (the Access app policy) doing all the work. `c8c9.py:114-123` uses
`cloudflared access ssh`, which never sends a tokenless request: with no token it starts a browser login (request (a)
waited 9 min, 2026-11-28), with a cached token it reuses it (request (c), `exit=0`). The verdicts (`:21-35`) then read
"candidate-pass"/"reached" for requests that never tested the control.

## Proposed probe (to prove live before any spec)

From m4, with the app, tunnel and route present, Protect with Access ON and then OFF (connector log confirms each
config push before probing):

1. `curl -sS -o /dev/null -D - https://<host>/` — plain HTTPS, no cookie, no `cf-access-token`.
2. Same with WebSocket upgrade headers (`Connection: Upgrade`, `Upgrade: websocket`, `Sec-WebSocket-Version: 13`,
   random `Sec-WebSocket-Key`) — the shape `cloudflared access ssh` uses.
3. Same as 2 with a syntactically valid but wrong-audience/expired JWT in `cf-access-token` (if one can be obtained
   without a second app; otherwise skip).

Record status, `Location` host (team domain redacted), `cf-ray`, and whether the connector log shows any request
arriving (byte-offset slice) and whether sshd logs `Connection from`. Expected from Cloudflare docs (to be confirmed):
the edge answers 1–2 with a redirect/403 before the tunnel in both states, so the origin-side control is unobservable
from outside; if so, C8's answer is "edge-enforced; origin check is defence in depth" and (a)/(c) become curl probes,
(b) stays, (d) stays `not run` unless a second app exists.

## Design questions for review

1. Is the probe sound and safe (no token or cookie of the operator's ever passed to curl; output filtered)?
2. Is there any way to make a request reach the connector without passing the edge Access check (to observe the
   origin control), short of a Bypass policy — and should the kit try?
3. Should c8 delete `cfhome/.cloudflared/*-token` before (a)/(c) and refuse to run (c) until the connector log shows
   the new config?

## Review fold (rev 1 → rev 2, Fable + Neon blind, 2026-11-28; both NEEDS FIXES, agree)

- **Probe hardening:** `/usr/bin/curl -q --http1.1 --proto =https --max-time 10 -sS -o /dev/null`, URL via `-K -`
  (as `api.py`), `PATH=/usr/bin:/bin`, never `-L`, no cookie jar. Headers go to a 0600 file under `(1)/raw`; the shown and
  kept result is status, header names and the `Location` host class only — the Access redirect carries the team domain,
  the AUD (`kid=`, not in `terms`), an `eyJ…` value and `Set-Cookie`.
- **Probe 3:** a self-made junk JWT only (tests invalid-JWT rejection, not wrong-AUD (d)); never an operator token.
- **Reaching the connector without the edge check** (both reviewers; already sanctioned by the captures plan C8 (a)):
  a second temporary public hostname on the same throwaway tunnel and service with **no Access app**. Protect with
  Access ON → tokenless Upgrade probe (expect connector refusal, no `Connection from`); OFF → positive control (expect
  the SSH banner / `Connection from`). The OFF window exposes the capture sshd publicly (CA-only, publickey,
  ForceCommand): a timed step with explicit operator approval, route deleted right after. Without it C8 is `void`, not
  "edge-enforced" (the earlier conclusion contradicted the captures plan; withdrawn).
- **Token and config gate:** delete `cfhome/.cloudflared/*-token` (check_write, no symlink follow, print nothing) right
  after (b) and before (a)/(c); gate (a)/(c) on a new config-update line in `connector.log` after the operator's
  Return (exact text taken from the 2026-11-28 log), else `void`.
- **Kit defects to fix in the c8 spec:** `candidate-pass` needs a recorded HTTP status; client runner timeout; two
  back-to-back prompts swallowed buffered Returns ((c) ran before the toggle); the `c8` recorder profile demands a
  Return no client sends (`abandoned-c8-…`); `c8c9.py:95,151-157` stale `up c8` match and `:197-199` no waits (from the
  Luna review's contract readers).
- **Next step:** at the next sitting's rebuild, run probes 1–3 and the app-less route live (operator-approved), then
  write the dispatchable c8 spec with Acceptance.
