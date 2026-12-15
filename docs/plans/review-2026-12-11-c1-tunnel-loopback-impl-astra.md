# Review brief — Hostinger child c1 implementation (independent read-only review, GPT-6.3-Astra trial run 1)

**Status:** READY — 2026-12-11 (Claude)
**Reviewer:** codex `gpt-6.3-astra` (trial, operator 2026-12-11: "we can at least give him a run or two to see how that works"), independent of Claude's own verification of the same diff
**Intent approved:** operator, 2026-12-11
Approval given in session ("intents approved", to c1's intents E1/E2; this review is a read-only check of that work).
**Spec:** [`v1.50.0-security-public-exposure-c1-tunnel-loopback.md`](v1.50.0-security-public-exposure-c1-tunnel-loopback.md)

**Intent:** An independent reviewer checks that Luna's uncommitted implementation of child c1 meets the spec: tunnels
default to loopback, a running all-interface tunnel is moved, bind addresses are validated, and every must-not has a
test that catches its mutant.

## Task

Read-only. Do not edit, commit, or run anything that touches launchd, `~/Library/LaunchAgents`, ssh or any host.
The implementation is uncommitted in the worktree
`~/.local/share/k3d-manager/worktrees/v1.50.0/security-c1-tunnel-loopback` (`git diff`, `git status`). Judge it against
the spec's Change, Files, New tests, Rules and Acceptance. You may copy the worktree to a scratch directory under
`$TMPDIR` and run `shellcheck -S warning` and `bats scripts/tests/plugins/tunnel.bats` there under bash 5 and
`/bin/bash` 3.2, and apply mutants there (never in the worktree).

Report: verdict LAND / LAND WITH FIXES / DO NOT LAND; numbered defects with file:line and evidence (command output);
which must-not mutants you applied and whether the named test went red; spec deviations; files changed outside Files.
Under 600 words.

## Files

Read only (the review changes nothing):

- `scripts/plugins/tunnel.sh`
- `scripts/etc/tunnel/vars.sh`
- `scripts/tests/plugins/tunnel.bats`
- `docs/howto/launchd-daemons.md`
- `docs/plans/v1.50.0-security-public-exposure-c1-tunnel-loopback.md`
