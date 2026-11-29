# Tier 2 passes the GHCR PAT on the kubectl command line (`--docker-password=`), unprotected by trace suppression

**Status:** OPEN
**Priority:** P2 (secret in process argv and in traces when tracing is on; single-user hosts, short-lived process, workaround: do not trace Tier 2)
**Introduced by:** pre-existing
**Should have been caught by:** review
**Introducing change reviewed:** unknown
**Waiting on:** operator decision — since 2026-11-29
**Prior art:** exact-slug glob none; manual grep for `docker-password` in docs/bugs none; `make find-similar-docs` unavailable (embeddings key in locked Keychain)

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

## Fix

1. Upstream in lib-foundation (rides with plan 1 child 0's `release/v0.5.13` if the operator agrees): add
   `--docker-password` / `--docker-password=*` to `_args_have_sensitive_flag`, with a test; subtree-pull.
2. In `e2e.sh`, stop passing the PAT in argv: render the dockerconfigjson from stdin (for example build the
   `.dockerconfigjson` JSON in the shell and `kubectl create secret generic --type=kubernetes.io/dockerconfigjson
   --from-file=.dockerconfigjson=/dev/stdin`), so no process argv carries it. Both call sites (`:371`, `:730`).

## Acceptance

```yaml
must:
  - id: GP-M1
    text: "Creating the ghcr pull secret runs no process whose argv contains the PAT; the resulting secret is byte-identical in shape (type kubernetes.io/dockerconfigjson, server ghcr.io, same username)."
  - id: GP-M2
    text: "_args_have_sensitive_flag returns true for --docker-password and --docker-password=x."
must_not:
  - id: GP-N1
    text: "A stubbed kubectl records the PAT in its argv (red on pre-fix)."
```
