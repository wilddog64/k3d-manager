# Blind review brief — paper-cut hook timing test (fix spec rev 1)

**Status:** review brief, 2026-12-19
**Repo / branch:** `k3d-manager`, `k3d-manager-v1.51.0`, read only
**Intent approved:** operator, 2026-12-15
**Intent approval words:** "next review just go to fable/neo and send intents back to me. this does not need to ask approval" (operator, 2026-12-15, standing rule for spec reviews; no separate go was asked for this one)
**Note:** review only; the spec's own evidence intent goes to the operator after this review.
**Reviewer role:** blind, read-only; do not read other reviewers' output or `memory-bank/`; change no files

## Questions

1. Does the rule (median hook time under 40 ms, or median ratio hook / bare start under 4.0) still catch a hook that became clearly slower, on fast and on slow cores? Which slowdown does it miss, and does that matter?
2. Do the measurements in the spec support the ratio and the limit of 4.0? Is the arithmetic of the named cases right?
3. Is the bare start a fair baseline: same interpreter, same flags, same input, same order in each round?
4. Is the new test red on mutant PT-a, and the timing test red on PT-b both normally and under `taskpolicy -b`?
5. Missing files, readers of `K3DM_PAPERCUT_BUDGET_MS`, or other tests that change?

## Files

- `docs/bugs/2026-12-14-papercut-hook-timing-budget-fails-on-loaded-m4.md` (read only)
- `scripts/tests/bin/test_papercut_hook.py` (read only)
- `bin/k3dm-papercut-hook` (read only)

## Output

A verdict (READY / READY WITH FIXES / NOT READY), then numbered findings, blocking first, each with file:line and the smallest fix.
