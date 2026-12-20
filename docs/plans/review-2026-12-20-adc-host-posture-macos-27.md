# Blind review brief: adversary-checks, Mac check on macOS 27

**Status:** review brief, 2026-12-20
**Repo / branch:** spec in `k3d-manager`, `k3d-manager-v1.51.0`, read only
**Intent approval words:** "next review just go to fable/neo and send intents back to me. this does not need to ask approval" (operator, 2026-12-15, standing rule for spec reviews; no separate go was asked for this one)
**Intent approved:** operator, 2026-12-15
**Note:** review only; the spec's own evidence intents go to the operator after this review.
**Reviewer role:** blind, read-only; do not read `memory-bank/`; change no files, build nothing outside your own temp folder

## What to review

The bug spec under Files. Landed code, read only: `~/src/gitrepo/personal/adversary-checks`, branch `v0.1.0`, commit `07bf3f6`, above all
`adversary_checks/checks/host_posture.py` and `tests/test_host_posture.py`. You may run `/usr/bin/nettop -m tcp -L 1 -n -x -J state` on this Mac to compare
the format; write no address, program name or port from it into your answer.

## Questions

1. Can a listener that others can reach be missing from the result while the status is `pass`? Think of program names, line forms, families, states and cut replies.
2. Does a harmless Mac get `unknown` for ever, because a usual line of `nettop` does not fit the strict forms?
3. Which other items of the check could be wrong on macOS 27 without saying `unknown`?
4. Are the tests buildable with the helpers that exist, red on their mutants, and does every moved case keep its meaning?
5. Is anything here still a choice for the operator and not for the spec?

## Files

- `docs/bugs/2026-12-20-adversary-checks-host-posture-cannot-read-two-items-on-macos-27.md` (read only)

## Output

A verdict (READY / READY WITH FIXES / NOT READY), then numbered findings, blocking first, each with file:line and the smallest fix.
