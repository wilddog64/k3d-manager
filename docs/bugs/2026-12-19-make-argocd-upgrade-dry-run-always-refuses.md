# `make argocd-upgrade DRY_RUN=1` always refuses: the shared dry run skips its reads

**Status:** LIVE-VERIFIED — 2026-12-20: the preview ran on the hub and changed nothing; `2c004193` (Luna; verified by Claude 2026-12-19: three tests green in bash 5 and 3.2, red on the old Makefile, mutants M-a to M-c red)
**Priority:** P2 (proposed; the documented preview never works, a direct command does)
**Introduced by:** `d0c247dc` (v1.43.7)
**Should have been caught by:** offline test
**Introducing change reviewed:** unknown
**Fix commit:** `2c004193`
**Live evidence:** 2026-12-20 · run operator-argocd-repair-0943-pst · env hub-m5 · scenario argocd-upgrade-preview · commit 2c004193 · proves fix
**Live evidence detail:** `docs/captures/2026-12-20-argocd-live-repair/README.md`
**Branch:** k3d-manager-v1.51.0
**Implementer:** Luna; **Verifier:** Claude
**Intent approval words:** "approved" (operator, 2026-12-19, to "Do you approve that check for the preview fix?", the check being: "Claude shows with tests that the make command for the ArgoCD upgrade preview works and that the preview can never start the real upgrade."; DR-E1)
**Intent approved:** operator, 2026-12-19
**Prior art:** exact-slug glob, no match; `make find-similar-docs` unavailable (no embeddings credential); grep `[dry-run]`: `docs/bugs/2026-11-13-dev-hub-dry-run-captures-preview-lines-as-values.md` — read, same class in another command, not changed here

## Symptom

m5, 2026-12-19 16:43 PST, `deploy/hub` at `2c8231f9`:

```
ERROR: [argocd-upgrade] current context '[dry-run] kubectl config current-context' is not the hub (k3d-k3d-cluster)
make: *** [argocd-upgrade] Error 1
```

Same on m4. Nothing was changed. `./scripts/k3d-manager argocd_upgrade --dry-run` works (m5, 16:44 PST).

## Cause

A variable given on the `make` command line is exported to the recipe. With `DRY_RUN=1` in the environment, `_run_command` (`scripts/lib/system_overrides.sh:36-62`) prints every command instead of running it, reads too. `argocd_upgrade` has its own preview, `--dry-run`, which must read the cluster. The tests call the function with a stand-in for `_kubectl`, so neither `make` nor `_run_command` is in them.

## Fix

1. `Makefile:58`, target `argocd-upgrade`: run the command with `env -u DRY_RUN ./scripts/k3d-manager argocd_upgrade "$${args[@]}"`. The `--dry-run` argument stays. Nothing else in the recipe changes.
2. `docs/howto/hub-argocd-upgrade.md`: one sentence: the preview reads the cluster and saves a snapshot on the Mac; it changes nothing on the cluster.

The real upgrade (no `DRY_RUN`) does not change. `argocd_upgrade` itself does not change: `DRY_RUN=1 ./scripts/k3d-manager argocd_upgrade` keeps refusing, because the shared meaning is "run nothing".

## Files

| File | Change |
|---|---|
| `Makefile` | fix 1 |
| `docs/howto/hub-argocd-upgrade.md` | fix 2 |
| `scripts/tests/bin/makefile_argocd_upgrade.bats` | new |

## New tests (copy of the Makefile in a scratch folder with a stub `scripts/k3d-manager`, as `makefile_flag_set.bats` does)

1. `the preview passes --dry-run and not DRY_RUN`: `make argocd-upgrade DRY_RUN=1` and `DRY_RUN=1 make argocd-upgrade`: the stub sees `argocd_upgrade --dry-run` and no `DRY_RUN` in its environment. Control: the stub does see another variable given the same way (`TO=10.10.6` gives `--to 10.10.6 --dry-run`).
2. `the real upgrade passes no dry run`: without `DRY_RUN`, with `DRY_RUN=0` and with `DRY_RUN=`: no `--dry-run`.
3. `the preview reads the cluster through the real runner`: the stub sources the real `scripts/lib/system.sh` and `system_overrides.sh` and prints `$(_kubectl --no-exit config current-context)`, with a fake `kubectl` first on `PATH` that prints `fake-hub`: the output is `fake-hub`, without `[dry-run]`. Control in the same test: with `DRY_RUN=1` in the environment the stub prints `[dry-run]`.

Mutants: M-a `env -u DRY_RUN` removed, red on 1 and 3; M-b `--dry-run` never passed, red on 1; M-c `--dry-run` always passed, red on 2.

## What NOT to Do

- No change to `_run_command`, `_dry_run_active`, `argocd.sh` or other targets. Nothing in a test may reach a real cluster: `KUBECONFIG=/dev/null`.
- No `--no-verify`, no change to `memory-bank/`, `CLAUDE.md`, `AGENTS.md`, `GEMINI.md`, no PR.

## Acceptance

```yaml
must:
  - id: M1
    text: make argocd-upgrade DRY_RUN=1 shows the planned upgrade.
must_not:
  - id: N1
    text: The preview upgrades anything.
    red_on_prefix: mutant M-b, red on test 1
  - id: N2
    text: The preview gets the text of a command where it needs an answer from the cluster.
    red_on_prefix: tests 1 and 3 red on the code before the fix
evidence:
  - id: DR-E1
    proves: [M1, N1, N2]
    kind: offline
    how: "the three tests in bash 5 and bash 3.2, red on the old Makefile, mutants M-a..M-c, run by Claude"
    intent: "Claude shows with tests that the make command for the ArgoCD upgrade preview works and that the preview can never start the real upgrade."
interface:
  - "make argocd-upgrade [DRY_RUN=1] [TO=<chart version>]"
```
