# bin/ldap-bulk-import defaults to the `directory` namespace; LDAP runs in `identity`

**Status:** LANDED — `7d401bbd`, `docs/plans/v1.51.2-batch-7-9a-drill-and-monitoring.md`, checked offline by Claude 2026-12-26; was: OPEN — captured, triaged 2026-12-13
**Priority:** P2 (proposed; Neon classifies) — the import cannot find the LDAP pod by default; `-n identity` works around it
**Classified:** P2 by Neon (gemini-4-neon-medium, blind, doc only), 2026-12-20 — agrees: "Default namespace does not exist so import fails out of the box; `-n` flag works around it."
**Introduced by:** unknown (the LDAP namespace moved to `identity`; the script kept the old default)
**Should have been caught by:** offline test
**Introducing change reviewed:** unknown
**Triage:** carry → v1.51.1 — operator, groom 2026-12-20 (debt release: "cleanup all our debt than move on to next") (was v1.52.0; bug batches go in a patch release, operator, 2026-12-23)
**Branch:** `k3d-manager-v1.51.1`
**Prior art:** exact-slug and identifier greps (docs/bugs, docs/issues): none; `make find-similar-docs` not run (m4, no local index)
**Filed:** 2026-12-08

## What happened

Found by the 2026-12-08 documentation audit (`docs/reviews/2026-12-08-doc-freshness-audit.md`).
`bin/ldap-bulk-import:41` documents `-n, --namespace NS ... (default: directory)` and `:81` sets
`LDAP_NAMESPACE="directory"`. The deployed LDAP namespace defaults to `identity`
(`scripts/etc/ldap/vars.sh:1`, `export LDAP_NAMESPACE="${LDAP_NAMESPACE:-identity}"`), so `--import` without
`-n identity` looks for the pod in a namespace that does not exist. `docs/howto/ldap-bulk-user-import.md` now tells
the reader to pass `-n identity`.

## Fix options (for triage)

Default the script to `${LDAP_NAMESPACE:-identity}` (same source as `vars.sh`), with a test pinning the default.
