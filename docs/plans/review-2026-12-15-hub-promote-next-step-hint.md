# Review brief — hub-promote next-step hint (blind, read-only)

**Status:** READY — 2026-12-15 (Claude); round 2: review spec rev 2 (blind, as round 1)
**Reviewers:** Neon (`gemini-4-neon-medium`), blind. Do not read `docs/assets/`, `docs/reviews/` or `memory-bank/`.
**Approval:** operator, 2026-12-15
**Intent approval words:** "next review just go to fable/neo and send intents back to me. this does not need to ask approval" (2026-12-15; this review only)
**Intent approved:** operator, 2026-12-15
**Intent:** An independent reviewer checks, before anything is built, that the new message after a promote can never tell the operator "nothing to run" when a cluster step is needed.

## What to review

`docs/bugs/2026-12-15-hub-promote-next-step-hint-ignores-what-changed.md` against the code on `k3d-manager-v1.51.0`
(`bin/k3dm-hub-promote`, `scripts/etc/machine/deploy-paths.tsv`, `bin/k3dm-repo-sync:470-500`, `bin/k3dm-hub-deploy:195-215`,
the `Makefile` targets `appsets-reapply`, `appsets-check`, `platform-ops`, `hub-deploy`, and `docs/howto/hub-promote.md`). Answer:

1. Is there any path change that needs a cluster step after a promote (ApplicationSets, platform-ops, launchd schedules,
   webhook, observability, Prometheus rules, anything `bin/k3dm-hub-deploy` does) that the spec's hint would report as
   "nothing to apply"? List each with file:line.
2. Is the platform-ops base (the `deployed-platform-ops` marker, else the old `deploy/hub`) right? What if the marker is
   newer than the old `deploy/hub` (after a rollback), on a different line of history, or written on another machine?
3. Can any failure (git error, missing table, unreadable marker, bootstrap all-zero old) end in "nothing to apply"?
4. Is adding an `appsets-reapply` row to `deploy-paths.tsv` really inert for `bin/k3dm-repo-sync` and its tests?
5. Are tests H-1..H-6 buildable against the existing `hub_promote.bats` fixtures, and does each named mutant get caught?
   Is every must_not either red on pre-fix or a stated invariant?
6. Anything in "What NOT to do" or Acceptance that a worker could misread.
7. (Rev 2) Is every row in the spec's new `deploy-paths.tsv` table right (each prefix really applied by the named step, and
   no row inert-breaks `bin/k3dm-repo-sync`)? Is any manual cluster step still missing?
8. (Rev 2) Are tests H-7..H-11 and mutants M-e..M-h buildable against the fixture, and is every test red on pre-fix as claimed?
9. (Rev 2) Can `print_next_steps` as specified be written bash 3.2 compatible, and can any branch of it make the promote exit non-zero?

## Files

- `docs/bugs/2026-12-15-hub-promote-next-step-hint-ignores-what-changed.md`
- Code: `bin/k3dm-hub-promote`, `scripts/etc/machine/deploy-paths.tsv`, `bin/k3dm-repo-sync`, `bin/k3dm-hub-deploy`,
  `Makefile`, `docs/howto/hub-promote.md`, `scripts/tests/bin/hub_promote.bats`

## Output

Verdict first (READY / READY WITH FIXES / NOT READY), then findings as Blocking / Should / Nit, each with file:line and a
concrete fix. Read-only: do not edit any file, run no cluster, hub or network command.
