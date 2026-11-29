# Tier 2 passes the GHCR PAT on the kubectl command line (`--docker-password=`), unprotected by trace suppression

**Status:** OPEN
**Priority:** P2 (secret in process argv and in traces when tracing is on; single-user hosts, short-lived process, workaround: do not trace Tier 2)
**Introduced by:** pre-existing
**Should have been caught by:** review
**Introducing change reviewed:** unknown
**Waiting on:** dispatch — since 2026-11-29 (after plan 1 child a lands: same file `e2e.sh`, one-per-file)
**Intent approved:** operator, 2026-11-29
**Prior art:** `docs/bugs/2026-09-21-rotate-ghcr-pat-targets-wrong-cluster-and-leaks-pat-in-argv.md` (manual grep) — same leak fixed for `bin/rotate-ghcr-pat` and `shopping_cart.sh` (Defect 4, `3d33d687`: PAT applied via a stdin manifest); this is a Recurrence at three more sites, so the fix reuses that pattern and adds a guard

## What happened

Found by all three blind reviewers of v1.47.0 plan 1 (Fable, Neon, Carbon, 2026-11-29); Claude confirmed in code.
`scripts/plugins/e2e.sh:371` and `:730` build the sandbox pull secret with

`_e2e_sandbox_kc create secret docker-registry ghcr-pull-secret ... --docker-password="${_ghcr_pat}" ... --dry-run=client -o yaml | _e2e_sandbox_kc apply -f -`

so the GHCR PAT is in the argv of a `kubectl` process (visible to `ps` for its lifetime) and is printed by any
`set -x` / `_run_command` trace. `_args_have_sensitive_flag`
(`scripts/lib/foundation/scripts/lib/system.sh:210-222`) recognises only `--password`, `--token`, `--username` (and
their `=` forms), so `--docker-password=` is not suppressed. This breaks the repo rule "no tokens in arguments" and
"register new sensitive flags in `_args_have_sensitive_flag` upstream".

With v1.47.0 plan 1 these runs also start unattended from the webhook, so the window is no longer only the operator's
own terminal.

## Correction (2026-11-29, after reading `system.sh`)

`_args_have_sensitive_flag` is used only by `_load_plugin_function` (`system.sh:1433`) to pause `set -x` for the
dispatcher's own arguments; `_run_command` never consults it. The bigger leak is `_run_command_handle_failure`, which on
any failure prints the full argv (`printf '%q ' "$@"`) to stderr and into `_err`, so a failed pull-secret `kubectl` writes
the PAT into `make.log` and `~/.k3dm/e2e/*.log`. A third site exists: `scripts/plugins/argocd.sh:1177` (plain `kubectl`,
argv visible in `ps`). Presence check on m4-air 2026-11-29: no log under `~/.k3dm` holds a real PAT value (10 matches,
all repo source/docs in a Hermes checkout, 0 with a value of 20+ chars). The hub was not checked.

**Correction 2 (2026-11-29, Fable review of lib-foundation PR #97):** k3d-manager overrides
`_run_command_handle_failure` (`scripts/lib/system_overrides.sh:90-116`) and that override **does** consult
`_args_have_sensitive_flag`: on a match it prints `[redacted command containing secrets]` and forces quiet. So once
lib-foundation v0.5.13 (which adds `--docker-password` to that list) is subtree-pulled, a failed pull-secret `kubectl`
in k3d-manager no longer prints the PAT. The argv/`ps` exposure remains until the stdin fix below.

## Fix (revised)

1. **k3d-manager (the fix that removes the PAT everywhere):** at `e2e.sh:371`, `e2e.sh:730` and `argocd.sh:1177`,
   build the `.dockerconfigjson` in the shell and pipe a Secret manifest to `kubectl apply -f -` on stdin, the pattern
   of `3d33d687`. No argv then carries the PAT, so `ps`, traces and `_run_command`'s failure message cannot show it.
   Add a guard test that fails if `--docker-password` appears anywhere under `scripts/` (stops a third recurrence).
2. **lib-foundation (defence in depth, optional rider on `release/v0.5.13`):** `_run_command_handle_failure` masks the
   value after `--password`, `--token`, `--docker-password` (and `=` forms) before printing; add `--docker-password` to
   `_args_have_sensitive_flag`.

## Acceptance

```yaml
must:
  - id: GP-M1
    text: "Creating the ghcr pull secret at all three sites runs no process whose argv contains the PAT; the resulting secret has the same shape (type kubernetes.io/dockerconfigjson, server ghcr.io, same username)."
  - id: GP-M2
    text: "A guard test fails if --docker-password appears under scripts/ (red on pre-fix: three hits)."
must_not:
  - id: GP-N1
    text: "A stubbed kubectl records the PAT in its argv (red on pre-fix)."
evidence:
  - id: GP-E1
    proves: [GP-M1, GP-M2, GP-N1]
    kind: offline
    intent: "Shows the GHCR PAT never appears on a command line at any of the three places that create the pull secret, so no process list, trace, error message or log we manage can contain it, and a test stops the pattern from coming back."
    text: "BATS with kubectl stubbed to record argv and stdin for e2e.sh (both sites) and argocd.sh: PAT absent from every recorded argv, present only in the stdin manifest with the right type/server/username; guard test greps scripts/ for --docker-password; pre-fix red pasted."
interface:
  - "scripts/plugins/e2e.sh ghcr-pull-secret creation (2 sites); scripts/plugins/argocd.sh ghcr-pull-secret creation"
```

## Files

| File | Change |
|---|---|
| `scripts/plugins/e2e.sh` | stdin manifest at `:371`, `:730` |
| `scripts/plugins/argocd.sh` | stdin manifest at `:1177` |
| `scripts/tests/plugins/ghcr_pull_secret_no_argv.bats` (new) | argv/stdin capture + guard |
