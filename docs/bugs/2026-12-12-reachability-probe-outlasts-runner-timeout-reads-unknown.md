# Hermes reachability reads "unknown" instead of degraded when every public host times out

**Status:** OPEN — captured, not triaged
**Priority:** P2 (proposed; Neon classifies)
**Introduced by:** pre-existing
**Should have been caught by:** review
**Introducing change reviewed:** unknown
**Waiting on:** operator decision — since 2026-12-12
**Prior art:** `docs/bugs/2026-09-20-hermes-correlator-never-re-pages-after-incident-latches.md` (grep match on `public-endpoint-probe`) — read, different root cause (401 treated as unhealthy); `make find-similar-docs` not run

## What happened

Found by the plan 5 rev 2 spec writer on 2026-12-12 and confirmed by Claude by reading the code on m4 at `9e8bf003`
(no live run).

- `bin/public-endpoint-probe` probes every `hostname:` in `scripts/etc/cloudflared/config.yml`: 9 today. It takes 5
  samples per host (`:43`), one at a time, each `curl --max-time 3` (`:142`), and sleeps 2 s between rounds
  (`:153-154`).
- Worst case, when every request hangs to its time limit: 9 × 5 × 3 s + 4 × 2 s = **143 s**.
- Hermes runs it through `_probe_run` with `timeout=60` (`bin/k3dm-hermes:132-135`). `subprocess.TimeoutExpired` is
  caught by the sensor's `except Exception` (`scripts/lib/hermes/sensors.py:556-557`), which records
  `reachability: unknown — public probe source unavailable`.
- So the outage the sensor exists to catch (edge or uplink black-holed, requests hang rather than fail fast) reads
  `unknown`, not `degraded`. Repairs R2/R3 and the planned incident capture (plan 5 child A), which key on
  reachability, never fire. A fast failure (DNS error, connection refused) stays under 60 s and is reported correctly.

Not reproduced live: which failure shape a real uplink loss on the hub produces (hang or fast fail) is unproven.

## Fix options (for triage)

1. Probe hosts in parallel within a round, so the worst case is 5 × 3 s + 4 × 2 s = 23 s.
2. Raise `_probe_run`'s timeout above the probe's worst case, computed from the host count.
3. Treat `TimeoutExpired` from this probe as `edge-down` rather than `unknown`. This is the smallest change, but a
   hung probe for another reason would then raise a false outage.
