# Blind review brief — laptop power watch (v1.50.0, reliability track)

**Status:** review brief, 2026-12-10
**Repo / branch:** `k3d-manager`, `k3d-manager-v1.50.0`, read only
**Intent approved:** operator, 2026-12-10
**Intent approval words:** "Can we get plan 1, 2 started?" (blind review of the refreshed child spec before intents)
**Reviewer role:** blind, read-only; do not read other reviewers' output; change no files

## What to review

`docs/plans/v1.50.0-laptop-power-watch.md` against the code it names. Check especially: parsing against the real `pmset -g batt` captures in the spec (TAB separator, the on-battery line still owed); the state machine (once-only notices, thresholds and the jump rule, reset on AC, retry without advancing state, corrupt or missing state); the stationary/mobile/off profiles and the unknown-profile default; bash 3.2 compatibility; launchd plist and Makefile install pattern against `install-node-health-watch`; that the webhook URL never appears (all sending via `bin/k3dm-slack-notify`); whether the tests can run without touching the real machine (temp HOME, K3DM_AGENT_LOAD=0); whether each `must_not` is red on its named mutant and
every test can fail; gaps in Files, Regression tests, Contract readers, Proof owed, What NOT to Do; anything the worker
cannot do from the spec alone.

## Output

Verdict READY / READY WITH FIXES / NEEDS REWORK, then numbered findings (BLOCKING / SHOULD / NIT) with file:line evidence.

## Files

Read only: `docs/plans/v1.50.0-laptop-power-watch.md`, the bug doc and incident note it names, and the files it names.
