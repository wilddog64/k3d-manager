# deploy_argocd silently ignores flags: its option parser is a placeholder comment

**Status:** OPEN — captured, triaged 2026-12-13
**Branch:** none, backlog
**Priority:** P3 (proposed) — defaults apply anyway; a caller passing `--enable-ldap`/`--enable-vault` gets no error
**Classified:** P3 by Neon (gemini-4-neon-medium, blind, doc only), 2026-12-20 — agrees: "CLI argument-parsing hygiene; defaults still apply and stale flag documentation is already fixed."
**Introduced by:** unknown
**Should have been caught by:** review
**Introducing change reviewed:** unknown
**Triage:** backlog, checked in the code 2026-12-27: silent, still there — operator, 2026-12-27 ("keep the other 26 open") (was: P3 backlog, batched by file at a later groom)
**Waiting on:** operator decision — since 2026-12-08
**Prior art:** exact-slug and identifier greps (docs/bugs, docs/issues): none; `make find-similar-docs` not run (m4, no local index)
**Filed:** 2026-12-08

## What happened

Found by the 2026-12-08 documentation audit. `scripts/plugins/argocd.sh:360-361` in `deploy_argocd`:
`local enable_ldap=1  # Default to smart enabled` followed by `# ... option parsing ...`. Only `-h/--help` is
handled; any other argument is dropped without a message. The old `docs/argocd-setup.md` documented
`--enable-ldap --enable-vault` (doc fixed 2026-12-08).

## Fix options (for triage)

Either reject unknown options with usage (smallest), or implement the flags the function actually needs.
