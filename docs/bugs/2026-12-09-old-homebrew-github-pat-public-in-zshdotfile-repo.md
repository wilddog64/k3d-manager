# A 2021 GitHub PAT (HOMEBREW_GITHUB_API_TOKEN) has been public in the zshdotfile repo for five years

**Status:** VERIFIED — the leaked token no longer exists (operator checked both token lists 2026-12-09: no 2021 token; every classic token expires 2027); alert #1 closed as revoked. Remaining: archive + private `zshdotfile` in the visibility plan
**Priority:** P0 — a publicly leaked GitHub credential with unknown validity; treat as live until revoked
**Introduced by:** wilddog64/zshdotfile commit 4da8d78b64 (2021-12-08, "update HOMEBREW_GITHUB_API_TOKEN"), `zshenv:18`
**Should have been caught by:** none (secret scanning was off on the repo until 2026-12-09)
**Introducing change reviewed:** no
**Waiting on:** operator decision — since 2026-12-09 (visibility plan: archive and make `zshdotfile` private)
**Prior art:** docs/bugs/2026-12-09-public-repos-secret-scanning-and-push-protection-off.md — the enablement that found it (same day)
**Category:** security, OWASP A02; zero-trust step 1

## What happened

Enabling secret scanning on every public repo (operator, 2026-12-09) ran a history scan; `wilddog64/zshdotfile`
(public, last push 2022-04-16, 0 forks) raised alert #1: GitHub Personal Access Token, `validity: unknown`,
`publicly_leaked: true`, `multi_repo: true`, location `zshenv` line 18 in commit 4da8d78b64. Claude read metadata only
(alert fields and location; never the secret field or the file's value).

Not the current token: `~/.zshenv` is a symlink into `~/.zsh`, a clone of the **private** repo `wilddog64/zshdotfiles`
(plural); a hash comparison inside one pipeline (only SAME/DIFFERENT printed) shows the current
`HOMEBREW_GITHUB_API_TOKEN` differs from the leaked one. The operator's working setup is not exposed by this alert.

## Fix

1. **Operator:** on github.com → Settings → Developer settings → Personal access tokens, revoke the token(s) created
   around December 2021 for Homebrew (classic tokens list a note and last-used date). Revoking it does not affect the
   current token.
2. Claude closes alert #1 as `revoked` (`gh api -X PATCH …/secret-scanning/alerts/1 -f state=resolved -f resolution=revoked`).
3. Archive `zshdotfile` and make it private (superseded by `zshdotfiles`); deleting the commit would not help.
4. `multi_repo: true`: the same value is seen in another repo; none of our other 111 public repos has an open alert,
   and `lib-acg` (archived) cannot be scanned until it is unarchived — check it in the visibility plan.
