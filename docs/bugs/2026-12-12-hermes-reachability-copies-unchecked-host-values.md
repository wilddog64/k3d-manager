# Hermes copies host names from the public probe into its records without checking them

**Status:** OPEN — captured, triaged 2026-12-13
**Priority:** P3 (proposed; Neon classifies)
**Classified:** P3 by Neon (gemini-4-neon-medium, blind, doc only), 2026-12-20 — agrees: "Input-validation hygiene on a tracked repo config file; no external attacker controls the values."
**Introduced by:** pre-existing
**Should have been caught by:** review
**Introducing change reviewed:** unknown
**Triage:** carry → v1.51.0 — operator, groom 2026-12-13 ("go with your suggestion")
**Branch:** k3d-manager-v1.51.0
**Waiting on:** dispatch — since 2026-12-13
**Prior art:** `grep failed_hosts docs/bugs` — none with this cause; `make find-similar-docs` not run

## What happened

Found by Astra's blind review of v1.50.0 plan 5 (2026-12-12) and confirmed by reading the code. No leak is known.

`scripts/lib/hermes/sensors.py:547-555` copies `host`, else `name`, else `url` from the probe's JSON into `failed_hosts` and
the evidence text with no check. Those reach the `hermes-status` ConfigMap, the poll's output line and the Prometheus labels.
The values come from `hostname:` lines in the tracked `scripts/etc/cloudflared/config.yml`, so nobody outside controls them
and the file holds only public names today. A line with a trailing comment would put the comment text in all three places.

## Fix options (for triage)

1. Item 1 of `docs/plans/v1.50.0-autonomous-incident-investigation-child-a2-evidence-capture-wiring.md` is the fix: only
   configured host names pass, anything else reads `<unlisted>`. Close this when A2 lands.
