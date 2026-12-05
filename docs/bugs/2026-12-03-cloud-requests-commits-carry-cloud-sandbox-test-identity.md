# Cloud-session request commits on `cloud-requests` carry the sandbox's placeholder identity `t <t@t>`

**Status:** OPEN — captured, not triaged
**Priority:** P3 (proposed; Neon classifies)
**Introduced by:** unknown
**Should have been caught by:** review
**Introducing change reviewed:** unknown
**Waiting on:** operator decision — since 2026-12-03
**Prior art:** not run

## What happened

Found while checking author emails for the commit-email allowlist guard (2026-12-03, m4, read-only `git log`): 32
commits on the public `origin/cloud-requests` branch (2026-09-25..2026-10-28, message `cloud request`) have author and
committer `t <t@t>`. They are written by `bin/k3dm-cloud-request:65-93` with `git commit-tree` (no pre-commit hook),
taking whatever git identity the cloud session's sandbox had. The same branch also has 13 commits with `anthropic.com`
authors. Harmless data, but a placeholder identity in public history and no rule for what identity cloud requests use.

## Fix options (for triage)

1. Set an explicit identity for request commits in `k3dm-cloud-request` (e.g. `GIT_AUTHOR_NAME/EMAIL` = a GitHub noreply
   bot-style address) so they are consistent and pass the new allowlist if `cloud-requests` is ever checked.
2. Leave as is; `cloud-requests` is a machine queue and is excluded from the allowlist guard.
