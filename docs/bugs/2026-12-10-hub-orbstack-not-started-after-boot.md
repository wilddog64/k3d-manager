# Hub m5: OrbStack does not start after boot, so nothing on the hub serves until someone runs `orb start`

**Status:** OPEN — found in the 2026-12-10 power-loss incident; fix is an operator-run setting change on m5
**Priority:** P2 (proposed; Neon classifies) — hub stays down after any reboot; workaround `orb start`
**Introduced by:** unknown
**Should have been caught by:** live check
**Introducing change reviewed:** unknown
**Waiting on:** operator decision — since 2026-12-10
**Prior art:** not run (embeddings credential unavailable this session; exact-slug glob found no match)

## What happened

After m5 booted at 2026-12-10T19:43:09Z and the operator unlocked FileVault, `orb status` said `Stopped`; Docker and
the k3d cluster stayed down until `orb start` (~19:53Z). Incident: `docs/issues/2026-12-10-hub-m5-power-loss-incident.md`.

## Cause

`orb config show` on m5 (OrbStack 2.2.5, read 2026-12-10): `app.start_at_login: false`.

## Fix (operator, on m5)

`orb config set app.start_at_login true`, then confirm with `orb config show`. FileVault stays on, so a cold boot still
needs the console unlock; after that, OrbStack and the cluster come back without help. Verify at the next planned
restart (or the DR cold-boot drill): unlock, then `orb status` Running and nodes Ready with no other step.
