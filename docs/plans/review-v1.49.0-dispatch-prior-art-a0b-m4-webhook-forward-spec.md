# Blind review brief — v1.49.0 plan 3 child A0b (m4 webhook forward via hub-cutover)

**Status:** REVIEW BRIEF round 1 — 2026-12-06 (spec rev 1) · reviewer: Neon (blind; medium risk)
**Repo / branch:** k3d-manager `k3d-manager-v1.49.0`, read only
**Intent approved:** operator, 2026-12-06
**Intent approval words:** "Plan3, please spec out A0b and A0c" (writing the specs includes the standard blind spec review; the spec's own intents are approved separately)
**Role:** review — change no files, make no network request; your last message is the review.

## Files

| File | Change |
|---|---|
| `docs/plans/v1.49.0-dispatch-prior-art-a0b-m4-webhook-forward.md` (the spec under review); bin/hub-cutover (whole file, especially `change_forward` ~286, `install_forward_key` ~329, `for_each_forward` ~377, `forwards_ready` ~387, `repoint_forwards` ~398, `rollback` ~421, the `--forwards` gate ~505); scripts/etc/machine/hub-push-forwards.list; scripts/tests/bin/hub_cutover.bats (setup, ssh stub ~95-115, forward tests ~783-1010); scripts/tests/bin/makefile_hub_port_forward.bats; Makefile (`hub-cutover-*` ~134-145, hub forward recipes ~870-895); docs/howto/m5-hub-migration.md; bin/k3dm-machine-setup (`is_hub_agent`); scripts/tests/lib/webhook.bats:11; `docs/process/rules.md` (Acceptance block, contract readers, test controls) | read only |

## Questions

1. Security: does the `authorized_keys` rewrite keep every restriction, touch only the forward key's line, and stay atomic and 0600? Can a crafted manifest (port or local_port field) inject options into the key line or the remote command? Is widening `permitopen` to the hub webhook port acceptable given the webhook still needs a bearer token?
2. Is the create-when-missing path plus the `.created-by-cutover` marker correct across reruns, partial failures (marker written, plist not) and rollback? Can rollback ever delete an original plist?
3. Does the tokenless 401 readiness probe really prove the tunnel reaches the webhook (could something else on m4:19443 answer 401)? Is `200` as an accepted code a hole?
4. Is every `must_not` red on pre-change code or on its named mutant as annotated? Any equivalent mutant?
5. Are the listed edits to existing tests (808, 886, 898) complete — would any other existing test break because the copied manifest now has a third row whose plist is absent in OLD_HOME (e.g. tests that count launchctl calls, assert the exact readiness probe count, or rely on STUB_FORWARD_BODY / STUB_FORWARD_FAIL_FIRST counting probes)?
6. Contract readers: anything missing, by grep with file:line? Can the worker implement this from the spec alone?

## Output

A verdict (APPROVE / APPROVE WITH NITS / NEEDS FIXES / REJECT), then numbered findings: severity, file:line, problem, concrete fix. No praise. Do not edit any file.
