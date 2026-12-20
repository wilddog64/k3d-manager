# Blind review brief — t-rex page child B2b, why a step is red (rev 1)

**Status:** review brief, 2026-12-19
**Repo / branch:** `k3d-manager`, `k3d-manager-v1.51.0`, read only
**Intent approved:** operator, 2026-12-15
**Intent approval words:** "next review just go to fable/neo and send intents back to me. this does not need to ask approval" (operator, 2026-12-15, standing rule for spec reviews; no separate go was asked for this one)
**Note:** review only; the spec's own evidence intent goes to the operator after this review.
**Reviewer role:** blind, read-only; do not read other reviewers' output or `memory-bank/`; change no files

## Questions

1. Can any part of a secret reach the output or the cache: order of steps in `clean_log`, gaps in `scripts/lib/webhook/redact.py` for GitHub logs, secrets that span lines, the `what` text?
2. Do `_ci`, the cache and the deadline in `scripts/lib/trex_projects.py` allow change 2 as written (who fetches, when, what `--offline` does, a job that fails again under a new id)?
3. Do the ledger and the run folder hold what change 3 needs (`bin/k3dm-codex-dispatch`, `land_refused`, `validation`, `land-fast-gate.log`)? Is a path check race or link trick left open?
4. Do the rules of `pick` fit the three real samples and other common failures (shellcheck, yamllint, Go, jest)?
5. Is each test red on its mutant? Which existing test changes? Missing files or readers?

## Files

- `docs/plans/t-rex-waiting-page-child-b2b-error-lines.md` (read only)
- `docs/captures/2026-12-19-ci-failure-logs/README.md` (read only)
- `scripts/lib/trex_projects.py` (read only)
- `scripts/lib/trex_steps.py` (read only)
- `scripts/lib/webhook/redact.py` (read only)
- `bin/k3dm-codex-dispatch` (read only)

## Output

A verdict (READY / READY WITH FIXES / NOT READY), then numbered findings, blocking first, each with file:line and the smallest fix.
