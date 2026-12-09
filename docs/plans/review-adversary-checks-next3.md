# Blind review brief — adversary-checks follow-ups: pre-commit hook, one-read digest, slice 2 (laptops) design

**Status:** review brief, 2026-12-09
**Repo / branch:** `k3d-manager`, `k3d-manager-v1.49.0`, read only
**Intent approved:** operator, 2026-12-09
**Intent approval words:** "go ahead to start next 3 steps"
**Reviewer role:** blind, read-only; do not read other reviewers' output; change no files

## What to review

1. `docs/plans/adc-s1d-precommit-hook.md` — pre-commit gitleaks hook and checksum-pinned installer (low risk).
2. `docs/plans/adc-s1e-one-read-digest-and-early-version-gate.md` — two ordering fixes (low risk).
3. `docs/plans/adc-s2-laptops-presence-only.md` — slice 2 design (high risk: opens files holding real credentials on
   the operator's Macs). Answer its "Questions for reviewers" section.

Background (read only): `docs/plans/adversary-checks-harness-bootstrap.md` (Goal, What NOT, slice 1 as built),
`docs/security/threat-intel/2026-12-09-artex.md`. The code lives in a private repo you cannot see; review the specs.

## Files

| File | Change |
|---|---|
| `docs/plans/adc-s1d-precommit-hook.md`, `docs/plans/adc-s1e-one-read-digest-and-early-version-gate.md`, `docs/plans/adc-s2-laptops-presence-only.md` | read only (review these) |
| `docs/plans/adversary-checks-harness-bootstrap.md`, `docs/security/threat-intel/2026-12-09-artex.md` | read only (background) |

## Questions

1. **Defensive only:** can any of the three be pointed at something we do not own, or turned into a general
   credential finder if the private repo leaked?
2. **Secret handling:** any path where a value (or fragment) reaches output, logs, temp files, results, or Claude's
   context? Hook: is discarding gitleaks output and failing closed enough? Slice 2: gitleaks `dir`, `ssh-keygen -y`.
3. **Acceptance:** is every `must_not` red on the pre-fix code (or marked invariant), with a named mutant? Is each
   evidence `intent` true to what the test shows? Missing tests?
4. **Scope:** anything in the Files tables missing (existing tests whose behaviour changes) or out of scope?

## Output

A list of findings, each `BLOCKING | SHOULD FIX | NIT`, with file:section and a one-line fix. End with a verdict per
spec: `READY`, `READY WITH FIXES`, or `NEEDS REWORK`.
