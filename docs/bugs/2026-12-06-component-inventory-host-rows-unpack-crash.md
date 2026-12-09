# `make component-inventory` always exits 3 "input unavailable" on the hub: host rows crash unpacking `_host()`'s single dict

**Status:** LIVE-VERIFIED — fix ddbdc5e1, E2 on m5 2026-12-06 (deploy/hub accad8b0)
**Live evidence:** 2026-12-06 · run component-inventory-1796560919 · env m5-hub · scenario component-inventory-report-and-push · commit ddbdc5e1 · proves E2
**Fix commit:** ddbdc5e1
**Priority:** P2 (proposed; Neon classifies) — the new report and push never run on a real hub (no workaround short of `--from-json`); nothing pre-existing is broken; blocks plan 5 child A verification
**Introduced by:** 68cf7c19 (v1.49.0 plan 5 child A, `v149-inventory-a`)
**Should have been caught by:** offline test
**Introducing change reviewed:** yes (Neon)
**Prior art:** none above threshold — identifier pass (`component_inventory`, `component-inventory`) found no doc; similarity not run (new component)

## What happened

Live E2 of `docs/plans/v1.49.0-component-inventory-a-hub-version-drift.md`, m5 hub, checkout and deploy/hub `10b4f207`,
2026-12-06 ~02:55Z: operator ran `make component-inventory && make component-inventory-push` →
`component inventory input unavailable`, `make: *** [component-inventory] Error 3`; the push never ran.

A per-row replay on m5 with the tool's own functions (`load_catalog`, `desired_value`, `collect`; read-only):

```
macos     collect EXC ValueError too many values to unpack (expected 2, got 4) at collect.py:104
orbstack  collect EXC ValueError too many values to unpack (expected 2, got 4) at collect.py:104
homebrew  collect EXC ValueError too many values to unpack (expected 2, got 4) at collect.py:104
```

Every other row (cloudflared, tailscale, argocd, external-secrets, kube-prometheus-stack, trivy-operator, vault,
keycloak, istio) collected. The real probes work on m5: `sw_vers` 26.5.1, `orbctl version` 2.2.5, `brew --version` 7.0.19.

## Cause (read from code)

`scripts/lib/component_inventory/collect.py:72-79`: `_host()` returns one `_probe(...)` dict for `macos`, `orbstack`
and `homebrew`; `collect()` at `:104` does `installed, running = _host(row)`, which unpacks the dict's 4 keys. The
`ValueError` is caught by the CLI's catch-all (`bin/k3dm-component-inventory:82-84`) and reported as "input
unavailable", hiding the row and the exception. `scripts/tests/bin/test_component_inventory.py` builds macos rows as
literal dicts (`:146`, `:334`) and never calls `collect()` for a host row, so no offline test could fail.

## Fix options (for triage)

1. `collect()` calls `_host()` once for the three single-command rows and uses the dict for both `installed` and
   `running` (what the spec says, `:51-52`); add a test that runs `collect()` on each host row with a stubbed `_run`.
2. Name the failing row in the "input unavailable" message (no exception text), so the next one is found in one step.
