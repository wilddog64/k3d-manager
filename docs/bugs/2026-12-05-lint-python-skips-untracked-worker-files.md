# `make lint-python` never lints a dispatched worker's new files

**Status:** VERIFIED — af9b34e4 (2026-12-07, Luna; Claude verify outside the sandbox: 13/13 under bash 5 and 3.2, 8 red on the pre-fix Makefile, 9/9 named mutants killed; all evidence offline by spec)
**Priority:** P2
**Classified:** P2 by Neon (gemini-4-neon-medium), 2026-12-06 — new worker files pass lint unread; raised from P3 (operator accepted)
**Triage:** fix now → v1.49.0 (operator, groom 2026-12-06)
**Branch:** `k3d-manager-v1.49.0`
**Introduced by:** unknown
**Should have been caught by:** review
**Introducing change reviewed:** unknown
**Prior art:** docs/bugs/2026-10-28-offline-test-all-grep-guard-and-e2e-dispatch-regressions.md (pass 2, `untracked` + `lint`) — read, different root cause; pass 3 not run

## What happened

`Makefile:1637-1641` (`lint-python`, read on m4, 2026-12-05, branch `k3d-manager-v1.49.0`) builds its file list from
`git ls-files` (Python files plus Python-shebang scripts). A codex worker cannot `git add`, so every new file it
creates is untracked and `make lint-python` exits 0 without reading it. Specs list `make lint-python` as the worker
gate, so new-file lint errors pass the worker's gate and surface only at Claude's verify or in CI. Matches the 12-05
case where a worker's unused import was missed by a lint run in the main checkout and failed CI pyflakes (`4b644df9`).
Found by Neon in the blind reviews `v149-hostctl-a-spec-neon` and `v149-inventory-a-spec-neon`; confirmed by Claude
reading the Makefile.

Workaround: specs add `ruff check -- <new paths>` to the worker gate (done for both v1.49.0 child A specs).

## Fix options (for triage)

- Include untracked, non-ignored files: `git ls-files --cached --others --exclude-standard`.
- Or accept an explicit `FILES=` override for the worker gate.
