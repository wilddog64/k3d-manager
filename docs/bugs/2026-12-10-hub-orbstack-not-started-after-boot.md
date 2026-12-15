# Hub m5: OrbStack does not start after boot, so nothing on the hub serves until someone runs `orb start`

**Status:** LANDED — operator ran `orb config set app.start_at_login true` on m5 2026-12-10; `orb config show` reads `app.start_at_login: true` (Claude, 2026-12-10T22:0xZ); proof of a hands-off start owed at the next restart
**Priority:** P2 (proposed; Neon classifies) — hub stays down after any reboot; workaround `orb start`
**Introduced by:** unknown
**Should have been caught by:** live check
**Introducing change reviewed:** unknown
**Waiting on:** live check — since 2026-12-10 (next planned restart or DR cold-boot drill)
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

## Fix applied

Operator, 2026-12-10: `orb config set app.start_at_login true` on m5. Read back by Claude (read-only):
`app.start_at_login: true`, `orb status` Running. Not yet proven: that OrbStack and the cluster come up after a reboot
with only the FileVault unlock.
