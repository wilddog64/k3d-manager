# Blind review brief: adversary-checks, agent files on our own Macs, two rules

**Status:** review brief, 2026-12-20
**Repo / branch:** spec in `k3d-manager`, `k3d-manager-v1.51.0`, read only
**Intent approval words:** "next review just go to fable/neo and send intents back to me. this does not need to ask approval" (operator, 2026-12-15, standing rule for spec reviews; no separate go was asked for this one)
**Intent approved:** operator, 2026-12-15
**Note:** review only; the spec's own evidence intents go to the operator after this review.
**Reviewer role:** blind, read-only; do not read `memory-bank/`; change no files, build nothing outside your own temp folder

## What to review

The spec under Files. Landed code, read only: `~/src/gitrepo/personal/adversary-checks`, branch `v0.1.0`, commit `4a96084`, above all
`adversary_checks/checks/agent_files.py`, `adversary_checks/cli.py` and `tests/test_agent_files.py`. The two operator answers are decided; do not argue against them.

## Questions

1. How does an attacker who can write in a checkout on the Mac get something that runs, connects or changes the mode past change 1? Think of keys Claude Code
   knows in `settings.local.json`, of entry forms, letter case, Unicode forms and repeated keys.
2. Can change 2 accept a link whose place, target or content changed, or open a target nobody approved?
3. Does change 3 miss a folder that `direnv` would use, or enter one it must not?
4. Are the new tests buildable with the helpers that exist, red on their mutants, and do the landed tests really stay green unmodified?
5. Is anything here still a choice for the operator and not for the spec?

## Files

- `docs/plans/adversary-checks-agent-files-local-rules.md` (read only)
- `docs/plans/adversary-checks-agent-config-files.md` (read only)

## Output

A verdict (READY / READY WITH FIXES / NOT READY), then numbered findings, blocking first, each with file:line and the smallest fix.
