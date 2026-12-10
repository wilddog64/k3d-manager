# Blind spec review brief — v1.49.0 bug-fix spec `component-inventory-a-fix-host-rows-and-cloudflared-running`

**Status:** REVIEW BRIEF — 2026-12-06 · reviewer: Neon (blind; low-medium risk)
**Repo / branch:** k3d-manager `k3d-manager-v1.49.0`, read only
**Intent approved:** operator, 2026-12-06
**Intent approval words:** "for P0 ... P2 need to address now. P3 can be left for triage" (fix now, which includes the standard spec review; the spec's own intents are approved separately)
**Role:** review — change no files, make no network request; your last message is the review.

## Files

| File | Change |
|---|---|
| `docs/plans/v1.49.0-component-inventory-a-fix-host-rows-and-cloudflared-running.md` (the spec under review); scripts/lib/component_inventory/collect.py, bin/k3dm-component-inventory, scripts/etc/component-inventory/components.tsv, scripts/tests/bin/test_component_inventory.py, scripts/tests/fixtures/component-inventory/ (incl. the new lsof-cloudflared-txt.txt), docs/howto/component-inventory.md, both docs/bugs/2026-12-06-component-inventory-*.md; `docs/process/rules.md` (Acceptance block, contract readers, test controls) | read only |

## Questions

1. Is every `must_not` red on pre-fix code or on the named mutant, and is each "no effect" item paired with a positive control?
2. Does the committed lsof capture support the parsing rule (first `n` line, Cellar regex, `_N` revision strip, missing-pid exit 1)? Name any case the rule gets wrong (e.g. a non-Homebrew install, an Intel `/usr/local/Cellar` path, a path with spaces, a replaced-in-place binary).
3. Are Files and Contract readers complete (grep with file:line)? Will any existing test break that the spec says stays green?
4. Can the worker build this from the spec alone (no parent spec access), with no network or live host? What is ambiguous?
5. Any path to a state change, privileged call, or secret reaching output?

## Output

A verdict (APPROVE / APPROVE WITH NITS / NEEDS FIXES / REJECT), then numbered findings: severity, file:line, problem, concrete fix. No praise.
