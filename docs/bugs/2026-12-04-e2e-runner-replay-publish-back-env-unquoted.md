# `e2e_runner_replay` puts the publish-back host and key path into the runner command unquoted

**Status:** OPEN — captured 2026-12-04
**Priority:** P3 (Neon 2026-12-05; was: P3 (hygiene: values come from the operator's local e2e config, not from a request))
**Classified:** P3 by Neon (gemini-4-neon-medium, blind, doc only), 2026-12-20 — agrees: "Quoting hygiene for operator-controlled local config variables; no untrusted input crosses a boundary."
**Triage:** deferred to the P3 backlog, batched by file at a later groom — operator, 2026-12-05 ("approved"; Neon classification docs/reviews/2026-12-05-v149-bug-triage-neon-classification.md)
**Branch:** unplaced (P3 backlog)
**Introduced by:** pre-existing (in `main` since v1.27.0, `62c9ff27`)
**Should have been caught by:** review
**Introducing change reviewed:** unknown
**Waiting on:** operator decision — since 2026-12-05
**Source:** Copilot review of PR #169, thread `4806759255`; dispositions `docs/issues/2026-12-04-pr169-copilot-review.md` (operator, 2026-12-04: "yes" to capture as P3, fix later)
**Prior art:** not run — `make find-similar-docs` had no vector store. Slug glob: `docs/bugs/2026-12-04-e2e-publish-back-lands-in-a-shell-not-the-forced-command.md` touches `e2e_runner_replay` (read, different root cause: ssh options of the publish-back call, not the replay command's quoting)

## What happened

`scripts/plugins/e2e_remote.sh`, `e2e_runner_replay` (`:948-961`): `backenv="export
E2E_PUBLISH_BACK_HOST=${E2E_M2_PUBLISH_BACK_HOST} E2E_PUBLISH_BACK_KEY=${E2E_M2_PUBLISH_BACK_KEY}; "` is placed
unquoted in the command string run on the runner over ssh. `repo_url_q` and `sha_q` in the same function use
`printf %q`. A key path with a space breaks the replay; a shell metacharacter would run on the runner. CLAUDE.md A03:
double-quote every expansion. `E2E_M2_REMOTE_REPORT_DIR` in `export E2E_REPORT_DIR=…` (`:961`) has the same shape.

## Fix direction (for triage)

`printf -v host_q '%q'` and `key_q` (and the report dir) and build `backenv` from the quoted values; a BATS test with a
stub `_e2e_remote_ssh` that captures the command and a key path containing a space. Publish-back was live-verified
2026-12-04, so the fix needs a fresh live replay check on m2.
