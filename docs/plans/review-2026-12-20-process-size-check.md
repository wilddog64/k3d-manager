# Neon review brief: process-size and PR-efficiency check (v1.52.0 exception plan)

**Status:** review brief, 2026-12-20
**Repo / branch:** `k3d-manager`, `k3d-manager-v1.52.0`, read only
**Intent approval words:** "next review just go to fable/neo and send intents back to me. this does not need to ask approval" (operator, 2026-12-15, standing rule for reviews)
**Intent approved:** operator, 2026-12-15

Review `docs/plans/process-size-check.md` blind, as a spec reviewer. You have read-only access to this repository. Do not change any file.

Check, with file:line evidence from the repository:

1. Every fact in "Facts" against the code (`bin/k3dm-codex-dispatch`, `bin/k3dm-dispatch-metrics`, `bin/k3dm-slack-notify`, `Makefile`, `scripts/etc/launchd/`).
2. Each count in "Change" item 1: can a worker build it exactly as written, and does it measure what the name says? Name any case that counts wrong (for example approval lines that quote an older date, PRs reopened, a slug landed twice, months across a year boundary, time zones).
3. Each `must_not`: does a named test go red on code without the protection, and on the named mutant?
4. The operator's policy answers: does anything in the spec contradict them (especially "never opens ~/.claude" and "posts only with --post")?
5. Anything a worker would have to guess.

## Files

- `docs/plans/process-size-check.md`

## Answer

Answer with **Verdict: READY**, **READY WITH FIXES** or **NOT READY**, then blocking and non-blocking findings, each with a fix.
