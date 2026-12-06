# Blind review brief — v1.49.0 plan 3 child A0b (m4 webhook forward via hub-cutover)

**Status:** REVIEW BRIEF round 2 — 2026-12-06 (spec rev 2) · reviewer: Neon (blind; medium risk)
**Repo / branch:** k3d-manager `k3d-manager-v1.49.0`, read only
**Intent approved:** operator, 2026-12-06
**Intent approval words:** "Plan3, please spec out A0b and A0c" (writing the specs includes the standard blind spec review; the spec's own intents are approved separately)
**Role:** review — change no files, make no network request; your last message is the review.

## Files

| File | Change |
|---|---|
| `docs/plans/v1.49.0-dispatch-prior-art-a0b-m4-webhook-forward.md` (the spec under review); bin/hub-cutover (whole file, especially `change_forward` ~286, `install_forward_key` ~329, `for_each_forward` ~377, `forwards_ready` ~387, `repoint_forwards` ~398, `rollback` ~421, the `--forwards` gate ~505); scripts/etc/machine/hub-push-forwards.list; scripts/tests/bin/hub_cutover.bats (setup, ssh stub ~95-115, forward tests ~783-1010); scripts/tests/bin/makefile_hub_port_forward.bats; Makefile (`hub-cutover-*` ~134-145, hub forward recipes ~870-895); docs/howto/m5-hub-migration.md; bin/k3dm-machine-setup (`is_hub_agent`); scripts/tests/lib/webhook.bats:11; `docs/process/rules.md` (Acceptance block, contract readers, test controls) | read only |

## Questions

The spec is at rev 2. Its "Rev 2 changes" section lists what a first review raised. Review the **whole spec**
against the code at this commit; do not limit yourself to the listed changes.

1. Does each rev 2 change close its problem in the code as it stands: the single `validate_forwards` (also in rollback), the create/marker/backup ordering, rename-instead-of-delete on rollback, the strict 401+body probe, the comment/duplicate handling in the key rewrite, the pinned stub precedence? Does any rev 2 change open a new path that writes `authorized_keys` or a plist before validation, deletes a plist, or breaks an existing test not listed in What NOT to do?
2. Does rename-to-`.disabled-by-rollback` interact badly with a later `make hub-cutover-forwards` (a stale `.disabled-by-rollback` file present), with `hub_cutover.bats:580-583`, or with `bin/k3dm-machine-setup`?
3. Is every `must_not` red on pre-change code or on its named mutant as annotated? Any equivalent mutant or vacuous test left?
4. Contract readers and Files: anything still missing, by grep with file:line? Can the worker implement this from the spec alone?

## Output

A verdict (APPROVE / APPROVE WITH NITS / NEEDS FIXES / REJECT), then numbered findings: severity, file:line, problem, concrete fix. No praise. Do not edit any file.
