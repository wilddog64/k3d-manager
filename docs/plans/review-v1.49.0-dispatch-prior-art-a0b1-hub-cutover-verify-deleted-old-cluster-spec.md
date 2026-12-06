# Blind review brief — v1.49.0 plan 3 child A0b1 (hub-cutover verify accepts a deleted old cluster, opt-in)

**Status:** REVIEW BRIEF round 1 — 2026-12-06 (spec rev 1) · reviewer: Neon (blind; medium risk)
**Repo / branch:** k3d-manager `k3d-manager-v1.49.0`, read only
**Intent approved:** operator, 2026-12-06
**Intent approval words:** "yes" (to capturing the bug and writing the fix spec, which includes the standard blind spec review; the spec's own intents are approved separately)
**Role:** review — change no files, make no network request; your last message is the review.

## Files

| File | Change |
|---|---|
| `docs/plans/v1.49.0-dispatch-prior-art-a0b1-hub-cutover-verify-deleted-old-cluster.md` (the spec under review); bin/hub-cutover (whole file; `verify_old_controller_stopped` ~123, `remote_kubectl` ~118, `old_ssh`, `verify_cutover` ~200, `verify_with_retries`, the `--verify` and `--forwards` modes); scripts/tests/bin/hub_cutover.bats (setup and ssh stub ~95-145, verify tests ~711-765); Makefile (`hub-cutover-*` ~134-145); docs/howto/m5-hub-migration.md; docs/bugs/2026-11-06-hub-cutover-verify-fails-forever-after-old-cluster-is-stopped.md (the original fix and its Recurrence); `docs/process/rules.md` (Acceptance block, test controls) | read only |

## Questions

1. Safety: can the new path ever pass while an old ArgoCD controller could still act (another kubeconfig, a cluster renamed, k3d not on PATH over ssh, a different Docker context on the old host, a kubeconfig set by KUBECONFIG in the ssh environment)? Is "the operator says deleted + old host proves it" the right trade-off versus N3 of the original fix?
2. Is the proof sound on the real outputs (the capture in the spec): exact-line context match, JSON list parsing on the hub side, the k3d- prefix rule? Any quoting or injection risk passing CONTEXT through old_ssh?
3. Is every `must_not` red on its named mutant as annotated, and are T1-T7 enough to kill each? Any equivalent mutant or vacuous test?
4. Do the existing tests :711, :728, :752 really stay green unchanged? Any other existing test or stub branch affected by the new ssh-stub branches?
5. Contract readers and Files: anything missing, by grep with file:line? Can the worker implement this from the spec alone?

## Output

A verdict (APPROVE / APPROVE WITH NITS / NEEDS FIXES / REJECT), then numbered findings: severity, file:line, problem, concrete fix. No praise. Do not edit any file.
