# wcb-capture api: team resolution always falls back (organization result is an object, not a list)

**Status:** CLOSED — won't fix (operator, 2026-12-27): still in the code (scripts/lib/wcb_capture/api.py:95-97), visible when it happens and harmless; a recurrence that hurts opens it again
**Priority:** P3 (proposed; the per-value fallback prompts work, so sitting 1 is not blocked; Argon classifies)
**Classified:** P2 by gemini-4-argon-medium, 2026-11-29 — Automatic team resolution in `wcb-capture api` fails due to expecting a list instead of an object, degrading functionality with a manual prompt workaround.
**Introduced by:** `6b479708` (capture kit child c)
**Should have been caught by:** live check (S-E4, the first sitting); the offline stubs encoded the assumed shapes
**Introducing change reviewed:** yes (both)
**Branch:** `k3d-manager-v1.50.2`
**Triage:** close — operator, 2026-12-27 (was: patch → v1.50.2)
**Prior art:** not run

## What happened (operator, m4-air, 2026-11-28 ~12:07)

`bin/k3dm-wcb-capture api` asked for the app ID, tunnel ID, hostname and team after the account ID, i.e. every lookup
fell back. The same run then captured `apps`, `app`, `policies`, `identity-providers` and `organization` through the
unfiltered endpoint loop before stopping at the app CA (no SSH CA generated yet; a setup step, not this bug).

Shape check of the captured raw responses by Claude (keys and booleans only, no values printed):
- `apps`: `success=true`, `result` array of length 1, `result_info.total_pages=1`; the one item has
  `name == "wcb-capture"`, an `id` matching the id shape, a string `domain`. Client-side matching on this unfiltered
  list would have resolved app and hostname.
- `organization`: `result` is an **object** (keys include `auth_domain`), not an array.

## Causes

1. Team: `_resolve` requires `result` to be a list (`scripts/lib/wcb_capture/api.py:95-97`); the organizations
   endpoint returns one object, so team always falls back with `unexpected shape`. The offline stub used a list.
2. App (and likely tunnel): the resolution calls use filtered queries (`?name=wcb-capture&exact=true`,
   `?name=k3dm-capture-tunnel&is_deleted=false`) while the unfiltered list succeeds. Exact reason unconfirmed
   (the run's `not resolved (<reason>)` lines were not captured); the likeliest is the filter query being refused
   or returning a different shape.

## Fix (small)

- Resolve app from `GET /accounts/{a}/access/apps` (no query) and tunnel from
  `GET /accounts/{a}/cfd_tunnel?is_deleted=false`, keeping client-side exact-name matching, `total_pages`, `success`.
- Accept an object `result` for the organization lookup.
- Tests: stubs built from the shapes above (real capture 2026-11-28, m4-air), including the object organization.

## Update — 2026-11-28 ~12:30 (operator rerun after generating the app SSH CA)

Operator output (m4-air): `app id: resolved`, `hostname: resolved`, `tunnel: resolved`,
`team: not resolved (unexpected shape)`, then `CA algorithm ecdsa-sha2-nistp256; body length 140` (all 8 endpoints
captured, twice). So the filtered app and tunnel queries **work**; cause 2 above is refuted. The earlier all-fallback
run is unexplained (its screenshot showed the a3-era prompt order); not reproduced. **Scope narrowed to cause 1
(team).** Fix: accept an object `result` in the organizations lookup; test stub from the real shape (object with
`auth_domain`).

