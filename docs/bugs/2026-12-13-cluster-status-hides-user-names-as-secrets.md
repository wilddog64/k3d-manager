# Cluster status hides ordinary words such as a user name as if they were secrets

**Status:** OPEN — captured, triaged 2026-12-13
**Priority:** P3 (proposed)
**Introduced by:** pre-existing
**Should have been caught by:** live check
**Introducing change reviewed:** unknown
**Triage:** carry → v1.51.0 — operator, groom 2026-12-13 ("go with your suggestion")
**Branch:** k3d-manager-v1.51.0
**Waiting on:** dispatch — since 2026-12-13
**Prior art:** `docs/bugs/2026-10-07-ask-docs-redacts-iso-dates-as-phone.md` — read, different root cause (a pattern, not a registered value)

## What happened

The `/cluster-status` details on 2026-12-13 read "Grafana login: ***REDACTED*** via Vault observability/grafana" and also hid parts of Secret names
(`identity/***REDACTED***-user`). `_redact_secrets` in `bin/k3dm-webhook` replaces every registered value of four characters or more; a registered value
that is also an ordinary word hides that word everywhere.

## To check first

Whether the registered value is only a user name, or whether some stored password equals that word. The second would be a weak credential and raises
the priority. Presence and equality checks only; never print the value.
