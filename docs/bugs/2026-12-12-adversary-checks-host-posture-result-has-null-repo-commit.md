# adversary-checks: a completed host-posture result records repo_commit as null

**Status:** LIVE-VERIFIED — adversary-checks `b68007c` (private repo, 2026-12-12), rerun on the operator's Macs and confirmed by the operator
**Live evidence:** 2026-12-12 · run host-posture-e2 · env operator-macs · scenario rerun-after-fix · commit b68007cb7743c64338ba98b785c24b30c6e1723f · proves E2
**Fix commit:** `b68007cb7743c64338ba98b785c24b30c6e1723f` (adversary-checks)
**Priority:** P3 (proposed; unclassified until triage)
**Introduced by:** adversary-checks 99c8ca1
**Should have been caught by:** offline test
**Introducing change reviewed:** unknown
**Project:** OOB, `wilddog64/adversary-checks` (private), branch `slice-2`
**Prior art:** not run (grep for `host_posture` and `listen-ports` in docs/bugs and docs/issues: no match)

## What happened

First live run on m4, 2026-12-12: outcome `findings`, `repo_commit: null`. `_host_posture` in `adversary_checks/cli.py`
sets `commit = None` after the gate, with the comment "repo metadata is optional"; `secret-exposure` calls
`_repo_commit(root)`. The slice 2 spec requires null only for a refused run. A result therefore cannot be tied to the tool
version that produced it.

## Fix options (for triage)

Call `_repo_commit(root)` after the gate, as slice 1 does; keep null on refusal. The spec's closed command list must then
name `git rev-parse HEAD`.
