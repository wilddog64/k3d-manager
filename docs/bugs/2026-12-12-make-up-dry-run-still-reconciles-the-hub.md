# A dry run of make up still applies the hub's monitoring and platform settings

**Status:** LANDED — `9c28e8d1`, `docs/plans/v1.51.2-batch-8a-hub-deploy.md`, checked offline by Claude 2026-12-26; was: OPEN — captured, triaged 2026-12-13
**Priority:** P2 (proposed; Neon classifies)
**Classified:** P2 by Neon (gemini-4-neon-medium, blind, doc only), 2026-12-20 — agrees: "Dry-run mode still applies live hub configs after claiming no changes; workaround is avoiding dry-run."
**Introduced by:** unknown
**Should have been caught by:** review
**Introducing change reviewed:** unknown
**Triage:** carry → v1.51.1 — operator, groom 2026-12-20 (debt release: "cleanup all our debt than move on to next") (was v1.52.0; bug batches go in a patch release, operator, 2026-12-23)
**Branch:** `k3d-manager-v1.51.1`
**Prior art:** `docs/bugs/v1.25.0-bugfix-dry-run-phase4-slack-cluster-commands.md` (exact-word search, not scored) — read, different root cause: it wired `DRY_RUN` into Slack and relied on the scripts' own guards; similarity search not run

## What happened

Found by Fable and Astra while reviewing the Slack admin fix, child 1 rev 4, and checked by Claude by reading the code at `d4c62b82` on 2026-12-12 (m4). Nobody ran it: lifecycle commands are not run for a test.

- `DRY_RUN=1 make up CLUSTER_PROVIDER=k3s-aws` runs `bin/cluster-up`, which prints its plan, says "no changes were made" and exits 0 (`bin/cluster-up:664-674`).
- The `up` recipe then goes on to `make observability` and `make platform-ops` (`Makefile:216-217`). Neither looks at `DRY_RUN`: `deploy_observability` applies a namespace, a secret definition and ApplicationSets (`scripts/plugins/observability.sh:18-40`), and `platform-ops` applies the `deploy/hub` version of the platform settings (`Makefile:1511`).
- So a preview re-applies settings to the hub for real, right after saying that nothing changed. These are the normal reconcile steps, not a teardown.
- It can be started from the console and from Slack (`cluster-up <provider> dry-run`, `scripts/lib/webhook/lifecycle.py:387`).

Workaround: do not use the dry run of `cluster-up` or `make up`.

## Fix options (for triage)

1. Skip the two follow-up targets in the `up` recipe when `DRY_RUN=1`, and print that they were skipped.
2. Make `observability` and `platform-ops` honour `DRY_RUN` themselves. Wider, because both can be run alone.

The Slack side is handled separately: the Slack admin fix, child 1 rev 5, proposes to remove previews from Slack (operator question). The console side stays open here.
