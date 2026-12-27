# Hostname drifted to "Mac" on all three Macs; tools that key on `hostname` misbehave

**Status:** LANDED — `4c242d44`, v1.51.2 batch 8b/10, checked offline by Claude 2026-12-26; was: OPEN — captured, triaged 2026-12-13
**Priority:** P2 (proposed; Neon classifies) — the hub silently stops pushing repo-sync metrics, and the e2e lock can call a live remote lock stale; workaround: operator sets `HostName` on each Mac
**Classified:** P2 by Neon (gemini-4-neon-medium, blind, doc only), 2026-12-20 — agrees: "Hostname drift silently drops hub metrics and misclassifies live locks; workaround is setting HostName manually."
**Introduced by:** pre-existing (tools assume `hostname` is stable; the drift is macOS taking the name from DHCP when `HostName` is unset)
**Should have been caught by:** spec
**Introducing change reviewed:** unknown
**Triage:** carry → v1.51.1 — operator, groom 2026-12-20 (debt release: "cleanup all our debt than move on to next") (was v1.52.0; bug batches go in a patch release, operator, 2026-12-23)
**Branch:** `k3d-manager-v1.51.1`
**Prior art:** none by exact slug (`*hostname*` finds only 2026-12-05-ssh-readiness-hostname-test-flaky-on-second-boundary, read, different issue: a test timing flake); similarity pass not run (embeddings credential rc 36, Keychain locked)

## What happened

On 2026-12-08 `hostname` printed `Mac` on m2, m4 and m5. `scutil --get HostName` was unset (`HostName: not set` on
stderr, rc 1, m4-air capture); `scutil --get LocalHostName` still printed the right short name. Role checks are
safe (they read the role file). Places that key on `hostname`:

| Where | Effect while the name is `Mac` |
|---|---|
| `bin/dr-drill:17` | drill refuses on the M2 (fixed by docs/bugs/2026-12-08-dr-drill-host-guard-and-leftover-cluster-refuse-without-fix.md) |
| `bin/k3dm-repo-sync:602-606` | on m5, `Mac` ≠ `m5-air`, so the hub skips its Pushgateway update; only a WARNING on stderr |
| `scripts/plugins/e2e.sh:517,528` | every Mac writes `owner=Mac`; a lock taken on another Mac compares equal, `kill -0` checks a foreign pid and can report `stale: pid not running` for a live lock, inviting the printed `rm -rf` |
| `bin/k3dm-dispatch-metrics:2521` | agy series from all Macs share `host="Mac"` |

## Operator fix (2026-12-09)

`HostName` set on m2 (`m2-air.local`) and m5 (`m5-air.local`); Claude read both back over ssh (`hostname` and
`scutil --get HostName` agree). m5 first got `ComputerName` only, which does not change `hostname`. m4 prints
`m4-air.local` but `HostName` is still unset (DHCP-derived, can drift again); asked the operator to set it.

## Fix direction (for triage)

- `make machine-setup` checks `scutil --get HostName` and sets it (`sudo scutil --set HostName <short>.local`) when unset.
- A shared host-identity helper that prefers `scutil --get LocalHostName` on macOS, used by the three tools above.
