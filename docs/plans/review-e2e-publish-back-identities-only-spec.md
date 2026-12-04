# Blind spec review brief — m2 e2e publish-back lands in a hub login shell (P0 fix)

**Status:** REVIEW BRIEF — 2026-12-04 · reviewer: Neon (blind; medium risk) · round 2: review rev 2 of the spec; check that each rev 1 finding is fixed and that nothing new broke
**Repo / branch:** k3d-manager, `k3d-manager-v1.48.0`, read only
**Intent approved:** operator, 2026-12-04
**Intent approval words:** "P0 and P1 all have to fix before v1.48.0 ship so go ahead to write a spec to fix" (the fix and its review; the spec's E1/E2 intents go to the operator after this review)
**Role:** review — change no files, make no network request; your last message is the review.

## Files

| File | Change |
|---|---|
| `docs/bugs/2026-12-04-e2e-publish-back-lands-in-a-shell-not-the-forced-command.md`, `scripts/plugins/e2e_remote.sh`, `scripts/tests/plugins/e2e_remote.bats`, `bin/k3dm-machine-setup` | read only |

## What to review

The fix spec in `docs/bugs/2026-12-04-e2e-publish-back-lands-in-a-shell-not-the-forced-command.md` (sections "Fix spec"
and "Acceptance"), against `scripts/plugins/e2e_remote.sh` (`_e2e_publish_back_push`, `_e2e_remote_ssh_opts`, the
dispatch at about lines 450-530, the replay) and `scripts/tests/plugins/e2e_remote.bats`.

## Questions

1. Does adding `-o IdentitiesOnly=yes -o IdentityAgent=none` close the hole, using the proof the spec quotes (m2
   OpenSSH 10.2p1 `ssh -G`, ssh_config(5))? Could ssh still use a key other than `-i`, for example from `~/.ssh/config`
   `IdentityFile` entries for that host, or a default key file?
2. Is the evidence enough to say the payload was run by a shell? Is a must or must_not missing, for example that the
   hub-side forced command stays the only reader, or that the replay must not run before the fix is on m2?
3. Can each test assertion fail? Does N1 go red on pre-fix code? Is the agent-env test meaningful when `ssh` is a
   shell function stub?
4. Are the Files and Contract readers complete? Grep for other runner-to-hub ssh calls that send data, and for any
   other place `E2E_PUBLISH_BACK_KEY` is used.
5. E2 replays two retained payloads into the hub. Is that safe, and does it prove M2?

## Output

A verdict (APPROVE / APPROVE WITH NITS / NEEDS FIXES / REJECT), then numbered findings: severity, file:line or spec
section, the problem and a concrete fix. No praise.
