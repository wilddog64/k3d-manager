# Blind review brief — v1.49.0 plan 3 child D1 (dispatch runs the prior-art lookup)

**Status:** REVIEW BRIEF round 1 — 2026-12-06 (spec rev 1) · reviewer: Neon (blind; medium risk)
**Repo / branch:** k3d-manager `k3d-manager-v1.49.0`, read only
**Intent approved:** operator, 2026-12-06
**Intent approval words:** "go ahead to start plan 2 and plan 3" (covers writing and blind-reviewing the child specs; the specs' own intents are approved separately)
**Role:** review — change no files, make no network request; your last message is the review.

## Files

| File | Change |
|---|---|
| `docs/plans/v1.49.0-dispatch-prior-art-d1-dispatch-lookup.md` (the spec under review); bin/k3dm-codex-dispatch (whole; _dispatch_start :949-1188, ledger helpers :70-94, worker :301-362); scripts/lib/prior_art_client.py; scripts/tests/bin/codex_dispatch_helpers.bash and every codex_dispatch*.bats; bin/k3dm-dispatch-metrics (read_ledger, _task_state); docs/howto/codex-dispatch.md; `docs/process/rules.md` (Acceptance block, test controls, contract readers) | read only |

## Questions

1. Safety: can _dispatch_prior_art, under set -euo pipefail, ever abort or delay a dispatch beyond the timeout, or leak query/spec text, a URL or a token into the ledger or logs?
2. Is the Problem-section extraction well defined for real specs in docs/plans and docs/bugs (CRLF, a '## Problem' later in a code block, cross-repo $run/spec.md)?
3. Is the prompt append safe from shell expansion and does it leave the existing prompt byte-identical when no block is added? Does any existing suite or tool read prompt.md in a way the block breaks?
4. Does the helpers default (K3DM_DISPATCH_PRIOR_ART=0) really keep every existing codex_dispatch*.bats away from the real client/Keychain? Any suite that does not load the helpers?
5. Are T1-T10 enough to kill each named mutant; any vacuous test? Is T10's ledger-failure setup feasible?

## Output

A verdict (APPROVE / APPROVE WITH NITS / NEEDS FIXES / REJECT), then numbered findings: severity, file:line, problem, concrete fix. No praise. Do not edit any file.
