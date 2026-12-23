# The automatic ArgoCD login uses `--stdin`, a flag that `argocd login` does not have

**Status:** LANDED — 2026-12-23, `cbd9c6f4` (site 14 of batch 2c-1); offline tested against a stub that refuses unknown flags
**Priority:** P2 (proposed; `make`-driven paths do not use it, manual login is the workaround)
**Introduced by:** `e013d23b` (v1.1.0, 2026-04-24)
**Should have been caught by:** offline test
**Introducing change reviewed:** unknown
**Waiting on:** live check — since 2026-12-23
**Prior art:** `docs/bugs/2026-04-24-argocd-cli-login-plaintext-prompt.md` — same function, other fault (TLS prompt). The slug search found no match; `make find-similar-docs` was not available (login Keychain locked in this session).

## What happens

`scripts/plugins/argocd.sh:326` `_argocd_ensure_logged_in` runs `argocd login … --stdin`. The CLI answers
`Error: unknown flag: --stdin`, so the login always fails. Caller: `deploy_argocd` (`:371`), before the GitOps bootstrap.
Not seen live: found by reading and by a probe with a scratch config and a closed local port.

## Evidence (m4, 2026-12-23, argocd v3.6.7, made-up password, fake server on 127.0.0.1)

| Call | Result |
|---|---|
| `printf '%s' "$p" \| argocd login … --stdin` | `Error: unknown flag: --stdin` |
| `argocd login … --password "$p"` | login request with user and password |
| `printf '%s\n' "$p" \| argocd login …` (no password flag) | the same request |
| `printf '%s' "$p" \| argocd login …` (no line end) | `EOF`, no request |

`scripts/tests/plugins/argocd.bats:176-190` asserts `--stdin`, and its stub accepts every flag, so the test is green.

## Fix

Pipe the password with a line end and drop `--stdin`. In `docs/plans/v1.51.1-batch-2c1-status-webhook-keychain-secrets.md`, site 14.
The 2b parent spec lists this line as "already safe"; that is true for the password and false for the function.
