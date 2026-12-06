# Blind review brief — v1.49.0 plan 3 child A0b1 (hub-cutover verify accepts a deleted old cluster, opt-in)

**Status:** REVIEW BRIEF round 2 — 2026-12-06 (spec rev 2) · reviewer: Neon (blind; medium risk)
**Repo / branch:** k3d-manager `k3d-manager-v1.49.0`, read only
**Intent approved:** operator, 2026-12-06
**Intent approval words:** "yes" (to capturing the bug and writing the fix spec, which includes the standard blind spec review; the spec's own intents are approved separately)
**Role:** review — change no files, make no network request; your last message is the review.

## Files

| File | Change |
|---|---|
| `docs/plans/v1.49.0-dispatch-prior-art-a0b1-hub-cutover-verify-deleted-old-cluster.md` (the spec under review); bin/hub-cutover (whole file; `verify_old_controller_stopped` ~123, `remote_kubectl` ~118, `old_ssh`, `verify_cutover` ~200, `verify_with_retries`, the `--verify` and `--forwards` modes); scripts/tests/bin/hub_cutover.bats (setup and ssh stub ~95-145, verify tests ~711-765); Makefile (`hub-cutover-*` ~134-145); docs/howto/m5-hub-migration.md; docs/bugs/2026-11-06-hub-cutover-verify-fails-forever-after-old-cluster-is-stopped.md (the original fix and its Recurrence); `docs/process/rules.md` (Acceptance block, test controls) | read only |

## Questions

Round 1 (NEEDS FIXES, 7 findings) is applied in rev 2: T6 clean-proof stubs; CONTEXT pattern and no CONTEXT to the old host; per-element dict/str-name JSON check via argv; non-empty k3d capture from m5; docker failure and ssh cases in T5; PATH prefix asserted in T7; T2 empty value and last-row report checks; multi-line T3 and non-index-0 T4; unset in setup(); line numbers and the :590 regex words.

1. Is each round-1 finding actually closed by rev 2, judged from the spec and the code? Name any that is not.
2. New defects introduced by rev 2: does the CONTEXT pattern reject anything the default `k3d-k3d-cluster` needs; can the per-case `run env` isolation and `.[-1].verify` reads work with the existing setup and report format; is the T7 literal `$HOME`/`$PATH` assertion consistent with how `remote_kubectl` quotes the prefix through `old_ssh`?
3. Is every must_not still red on its named mutant, with no equivalent mutant or vacuous test?

## Output

A verdict (APPROVE / APPROVE WITH NITS / NEEDS FIXES / REJECT), then numbered findings: severity, file:line, problem, concrete fix. No praise. Do not edit any file.
