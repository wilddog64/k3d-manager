# Dispatch metrics label Gemini 4 Neon and Carbon as `other` (4th recurrence of the hand-kept model allowlist)

**Status:** OPEN
**Priority:** P3 (dashboard attribution only; the runs are recorded, but by model `other`)
**Classified:** P3 by gemini-4-argon-medium, 2026-11-29 — Dispatch runs and metric collection still work; only dashboard model label attribution falls back to `other` due to a stale allowlist.
**Introduced by:** pre-existing (the allowlist design; Neon used for reviews since 2026-11-25, Carbon released 2026-11-29)
**Should have been caught by:** offline test
**Introducing change reviewed:** unknown
**Waiting on:** dispatch — since 2026-11-29
**Branch:** `k3d-manager-v1.50.2`
**Triage:** patch → v1.50.2 — operator, 2026-12-13 ("yes"); was v1.47.0, not fixed there
**Prior art:** `docs/bugs/2026-11-10-dispatch-table-shows-flash-and-fable-as-other.md`, `docs/bugs/2026-11-12-agent-cost-dashboard-misses-fable-5-2.md`, `docs/bugs/2026-11-18-dispatch-metrics-astra-model-unknown-and-unpriced.md` (manual grep; `make find-similar-docs` unavailable, embeddings key in locked Keychain) — each fixed by adding names by hand; same root cause, so this doc proposes the class fix

## What happened

2026-11-29: starting the plan 1 Neon review (`v1470-plan1-review-neon`, `gemini-4-neon-high`), Claude checked whether the
new Gemini 4 Carbon models (`agy models` on m4: `gemini-4-carbon-{low,medium,high}`) would be accepted. Dispatch accepts
any model `agy models` lists (`bin/k3dm-codex-dispatch` validates live), but the exporters keep their own hand list:

- `bin/k3dm-dispatch-metrics:45-51` `MODEL_IDENTITY_ALLOWLIST` has no `gemini-4-neon-*` and no `gemini-4-carbon-*`;
  `:1878-1879` rewrites any unlisted model to `other`.
- `bin/k3dm-dispatch-stall-diagnose:27-32` holds a second copy of the same list (`:290` check).
- `scripts/etc/agent/codex-model-prices.json:13-14` prices Argon and Hydrogen only.

So every Neon review since 2026-11-25 shows as `other` on the agent dispatch dashboards, which defeats the reason
reviews were routed through dispatch (Grafana visibility, `feedback_route_reviews_through_dispatch`).

## Root cause

Three places list models by hand and drift from what the agents actually offer. The three earlier bugs each added the
missing names and were verified, so the class keeps coming back with every model release.

## Fix (class level)

1. One shared allowlist file (for example `scripts/etc/agent/models.list`) read by `k3dm-dispatch-metrics` and
   `k3dm-dispatch-stall-diagnose`; accept model families by pattern (`gemini-4-<family>-<effort>`) with an explicit
   family list, so a new effort level needs no change.
2. Add `neon` and `carbon` families now; price entries only from a cited source (no guessed prices).
3. An offline test that fails when the two exporters' lists differ, and when a model recorded in a fixture ledger
   falls to `other`.

## Acceptance

```yaml
must:
  - id: MA-M1
    text: "a dispatch run with model gemini-4-neon-high or gemini-4-carbon-medium is exported with that model label, not other"
  - id: MA-M2
    text: "k3dm-dispatch-metrics and k3dm-dispatch-stall-diagnose read one shared model list"
must_not:
  - id: MA-N1
    text: "a model in the shared list is exported as other (red on pre-fix for gemini-4-neon-high)"
  - id: MA-N2
    text: "an unknown model string is exported under its own label (stays other: label cardinality guard; positive control)"
```
