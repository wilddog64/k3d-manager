# /ask claude system prompt lists tools the sandbox denies (python3, dig, nslookup, ping)

**Status:** OPEN — captured 2026-12-08 by Claude (Neon's round-2 egress review noted it; confirmed by reading the prompt)
**Priority:** P3 (wasted agent turns and confusing refusals; no security effect, the sandbox refuses them)
**Classified:** P3 by Neon (gemini-4-neon-medium, blind, doc only), 2026-12-20 — agrees: "Prompt hygiene listing sandbox-denied tools; wastes turns without affecting security enforcement."
**Introduced by:** pre-existing (`python3`); the dig/nslookup/ping part arrives with `docs/plans/v1.49.0-fix-ask-sandbox-network-egress.md`
**Should have been caught by:** spec
**Introducing change reviewed:** unknown
**Triage:** carry → v1.51.0 — operator, groom 2026-12-13 ("go with your suggestion")
**Branch:** k3d-manager-v1.51.0
**Waiting on:** operator decision — since 2026-12-08 (triage: carry beside the egress fix, which makes the network tools fail)
**Prior art:** none above threshold (manual check of `docs/bugs/*ask*prompt*`); `make find-similar-docs` not run

## What

`scripts/lib/webhook/agent.py:743-747`, the `/ask claude` system prompt's "ALLOWED diagnostic tools" list, includes:
- `python3`: the wrapper's profile already denies exec of `python*` (`bin/k3dm-ask-bash:368`);
- `dig, nslookup, ping`: with the egress fix, the sandbox allows TCP only to the loopback API port, so these fail
  (no DNS, no ICMP).

## Fix direction

Remove `python3` from the list. Replace the network line with `ss, netstat` (local socket state only) and a sentence
that the sandbox has no network access beyond the cluster API. Ship it beside or after the egress fix. `agent.py`
changes need a webhook restart on the hub.
