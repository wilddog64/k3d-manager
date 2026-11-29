# wcb-capture c8 — a request without an Access token (proof first, then spec)

**Status:** design note rev 1, 2026-11-28 — parent `docs/bugs/2026-11-28-wcb-capture-c8-cannot-send-a-request-without-a-jwt.md`.
Not dispatchable: no Acceptance until the live proof below exists (rule: prove external behaviour before dispatch).
**Intent approved:** n/a (no evidence items yet)
**Review:** pending (Fable + Neon blind, design questions only)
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
