# Acceptance-driven verification runner

**Status:** PROPOSED — plan stub, 2026-12-06; backlog position 1; not reviewed, not dispatched
**Approval:** operator, groom 2026-12-06, "Backlog position 1": idea L236 promoted, merging L156 (auto-reject a landing
whose tests are not red on old code), L149 (land runs suites under the hub PATH) and L121 (mutation testing as a tool).
**Intent approved:** pending
**Release:** none yet (ordered backlog, position 1)
**Filed:** 2026-12-06 by Claude, from `docs/ideas.md` L236 (2026-12-05)

## Problem

Claude's own hand verification, not worker slots, limits how many dispatches can run (idea L101). Each landing needs:
- the worker gate re-run under bash 5 and the `/bin/bash` 3.2 shim;
- lint inside the worktree;
- every `must_not` shown red on pre-fix code;
- every named mutant applied with proof of application.

Today each of those is a script Claude writes by hand per task. The mistakes are documented:
- **2026-12-05 (`v149-skill-metrics`):**
  - an equivalent mutant was misread as a test gap;
  - lint ran in the main checkout and missed an unused import that CI then failed on (`4b644df9`).
- **2026-12-06:**
  - two of A0c's mutant verdicts flipped once a flaky harness was fixed;
  - a mutant written to dodge a specific fixture value was reported as a survivor (A0b1).

## Scope (to be specified)

One command, for example `bin/k3dm-verify-acceptance --slug <slug>`. It reads the frozen spec's `## Acceptance` and the
dispatch worktree, and:
1. runs the spec's gate under bash 5 and the 3.2 shim, in a clean environment with the hub-like PATH (L149);
2. runs lint inside the worktree, on tracked and untracked new files;
3. for each test named against a `must_not`, runs it against the pre-change production files and records red or green.
   Green must be declared an invariant in the spec (L156);
4. applies each mutant named in the spec. A mutant's replacement text is declared in a machine-readable block. The
   runner proves each replacement happened exactly once, runs the mapped test, restores, and proves `git status` is
   unchanged (L121);
5. writes one report and the evidence file for `codex-dispatch mark`.

Claude reviews the report rather than writing the scripts.

## Open questions (for the spec)

- Where do mutant definitions live: in the spec's Acceptance YAML, or in a sibling file the worker cannot edit
  (idea L220/L203)?
- How is "the pre-change production file" chosen for cross-repo and multi-file changes?
- Does `land` require a passing runner report, or does the report stay advisory first? (Idea L101 is the trial.)

## Acceptance

To be written with the spec (`must`, `must_not`, `evidence` with intents, `interface`).

## Contract readers

To be listed by grep when the spec is written: at least `bin/k3dm-codex-dispatch` (`mark`, `land`) and
`scripts/lib/spec_intent.py`.
