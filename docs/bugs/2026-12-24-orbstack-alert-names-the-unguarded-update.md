# The OrbStack update alert tells the operator to run the unguarded update

**Status:** LIVE-VERIFIED — `f8af10ac` on `k3d-manager-v1.52.1`, 2026-12-29 (Luna; verified by Claude)
**Live evidence:** 2027-01-01 · run orbstack-text-hub-20270101 · env hub-m5 · scenario alert-text-read-from-the-prometheus-of-the-hub · commit fd843ac3 · proves fix
**Live evidence detail:** Read only, from the rules of Prometheus on the hub, while the alert fires: it names `DRY_RUN=1 make orbstack-upgrade`, then `make orbstack-upgrade`, and the guide; no bare `orbctl update`.
**Fix commit:** f8af10ac
**Priority:** P2
**Classified:** P2 by Neon (gemini-4-neon-medium, blind, doc only), 2026-12-27 — agrees: "Alert instructs running unguarded orbctl update, skipping backups and Vault recovery; workaround is running make orbstack-upgrade."
**Branch:** `k3d-manager-v1.52.1`
**Triage:** patch → v1.52.1 — operator, 2026-12-29 ("yes") (was: carry → v1.52.0, groom 2026-12-27)
**Severity:** Medium
**Introduced by:** d0c247dc
**Should have been caught by:** review
**Introducing change reviewed:** unknown
**Spec:** `docs/plans/v1.52.1-orbstack-text-and-roadmap-test.md`
**Prior art:** `docs/bugs/2026-10-12-orbstack-update-is-invisible-to-monitoring.md` — added this alert; the guarded command came later (v1.43.9), and the text was not changed. `make find-similar-docs` could not run (the Keychain is locked on the m4).

## Symptom

The operator got the mail `OrbStackUpdateAvailable` for the hub on 2026-12-24 (OrbStack 2.2.5). It says: "run `orbctl update` when a short hub restart is acceptable, then check Vault is unsealed."
That skips each check of `make orbstack-upgrade`: fresh hub-data export, DR copy of the unseal keys, idle hub, recovery of Vault and the port-forwards, and the health comparison.

## Cause

`scripts/etc/prometheus/rules/host-orbstack.yaml:21` names `orbctl update`. `scripts/tests/bin/test_orbstack_metrics.py:85` even demands that text.

## Fix

- The text names `DRY_RUN=1 make orbstack-upgrade`, then `make orbstack-upgrade`, on the hub, and `docs/howto/orbstack-upgrade.md`.
- The test demands the guarded command and refuses a bare `orbctl update` in the text.
- Check the description of the OrbStack panel in `scripts/etc/argocd/platform-ops/grafana-dashboard-host-disk.yaml:28` for the same advice.
