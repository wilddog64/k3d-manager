# `codex-dispatch status` shows a running project task as `state: unknown`

**Status:** LANDED — `254f6ccb` (v1.51.1, batch 4a); was: OPEN — captured 2026-11-18 from Argon's blind review of PR #163 (v1.44.2), verified by Claude
**Priority:** P2 — display only (triage 2026-11-25: was P3; Argon P2, Claude agreed)
**Triage:** carry → v1.51.1 — operator, groom 2026-12-20 (debt release: "cleanup all our debt than move on to next") (was v1.52.0; bug batches go in a patch release, operator, 2026-12-23)
**Branch:** `k3d-manager-v1.51.1`
**Introduced by:** 6972d10a (codex-dispatch multi-project M1, k3d-manager-v1.44.2)
**Should have been caught by:** offline test
**Introducing change reviewed:** no
**Classified:** P2 by gemini-4-argon-medium, 2026-11-22 (Degraded status display and `k3dm-codex-land-pending` matching for non-k3d-manager project tasks, with a workaround of checking `open` and landing directly.)
**Waiting on:** live check — since 2026-12-23
**Prior art:** none above threshold. Exact slug: no match; keyword grep of docs/bugs: no match. `make find-similar-docs` not run (vector store unreachable from this machine: no k3d-k3d-cluster context).
**Filed:** 2026-11-18

## Symptom

The second loop of `_dispatch_status` (`bin/k3dm-codex-dispatch:1300-1310`), which lists non-k3d-manager project
tasks, starts with `state=unknown` and only upgrades to `landed` or `exited (<rc>)`. It never checks for a live
process, so a running dirused task prints `state: unknown`. The first loop (k3d-manager tasks) reports `running`
correctly.

## Impact

Operator reads `unknown` for a task that is working; Claude counts WIP from `open`, which is unaffected.

## Fix sketch

Reuse the first loop's running check (pid file / process probe) in the second loop. Test: a project task with a live
pid and no `exit` shows `state: running`; with `exit` present it shows `exited (0)` (control).

## Fable confirmation (2026-11-18)

Fable reproduced it (live pid in `v0.0.5` → `state: unknown`). Also: the loop prints `exited (0)` where the first prints `exited successfully`, so `bin/k3dm-codex-land-pending:70,80` (release version only, greps `exited successfully`) cannot land project tasks.
