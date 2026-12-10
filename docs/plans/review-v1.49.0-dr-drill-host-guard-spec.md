# Blind review brief — v1.49.0 dr-drill host guard and leftover cluster (P2)

**Status:** REVIEW BRIEF round 1 — 2026-12-08 (spec rev 1) · reviewer: Neon medium (blind)
**Repo / branch:** k3d-manager `k3d-manager-v1.49.0`, read only
**Intent approved:** operator, 2026-12-08
**Intent approval words:** "spec to have this fixed now" (covers writing and blind-reviewing this spec; its own intents are approved separately)
**Role:** review — change no files, make no network request; your last message is the review.

## Files

| File | Change |
|---|---|
| `docs/bugs/2026-12-08-dr-drill-host-guard-and-leftover-cluster-refuse-without-fix.md` (the spec under review); `bin/dr-drill`; `scripts/tests/bin/dr_drill.bats`; `docs/howto/hub-dr-drill.md`; `docs/architecture/hub-dr-drill.md`; `Makefile` (`dr-drill` target); `docs/bugs/2026-10-10-dr-drill-keep-deletes-kubeconfig.md`; `docs/process/rules.md` | read only |

## Questions

1. Host guard: is accepting `scutil --get LocalHostName` = `m2-air` as strong as the old `hostname` check? Any host where
   `scutil` is missing (Linux CI) or prints something odd that would pass by accident? Is the printed fix command right?
2. Leftover cluster: can any path delete a cluster other than `dr-drill`, delete before a yes, or treat closed or
   non-TTY stdin as yes? The drill already requires a TTY unless `DR_DRILL_TEST_TTY=1`: does the prompt interact
   correctly with that? Is the order (keep flag first, delete, re-list, then remove kubeconfig) right on every refusal
   path through `_dr_drill_teardown`?
3. Does `DR_DRILL_REPLACE=1` reach `bin/dr-drill` from `make dr-drill` and from `DR_DRILL_REPLACE=1 make dr-drill`?
4. Acceptance: are N1–N5 each red on pre-fix or tied to a named non-equivalent mutant? Are the 8 new tests named and
   enough? Does `## Files` list every existing test that must change (the `k3d` stub and `run_drill` change affect all
   tests in the file)?
5. Contract readers: complete by grep (every reader of the refusal text, `DR_DRILL_CLUSTER`, the kubeconfig path)?

Also check generally: file:line citations accurate at HEAD.

## Output

A verdict (APPROVE / APPROVE WITH NITS / NEEDS FIXES / REJECT), then numbered findings: severity, file:line, problem,
concrete fix. No praise. Do not edit any file.
