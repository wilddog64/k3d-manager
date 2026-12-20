# Argo CD's ServiceMonitors get a second owner after each upgrade

**Status:** OPEN — 2026-12-19 (Neon's review, finding 5; captured by Claude, not proven)
**Priority:** P3 (proposed)
**Classified:** P3 by Neon (gemini-4-neon-medium, blind, doc only), 2026-12-20 — agrees: "Unproven field-ownership conflict that would cleanly halt a future upgrade rather than break it."
**Severity:** Low
**Introduced by:** pre-existing
**Should have been caught by:** review
**Introducing change reviewed:** unknown
**Waiting on:** operator decision — since 2026-12-19
**Prior art:** `docs/bugs/2026-09-13-hub-rebuild-skips-argocd-servicemonitors-and-promtail.md` (by name search) — the reason the step exists

`_argocd_ensure_servicemonitors` (`scripts/plugins/argocd.sh`) applies the chart's ServiceMonitors with a plain `kubectl apply` after Helm has run. `kubectl` then owns the label `helm.sh/chart` too. The next chart version changes that label, so Helm could meet a conflict on every ServiceMonitor.

The check planned in `docs/bugs/2026-12-19-argocd-upgrade-stops-on-field-conflicts-after-applying.md` would stop before any change, so this blocks an upgrade but does not break one. To prove: on a throwaway cluster, upgrade from chart 10.10.4 to 10.10.5 with this step in between.
