# Blind review brief — tw-stock-demo v0.0.21 child C: demo host one-command install

**Status:** review brief, 2026-12-09
**Repo / branch:** `k3d-manager`, `k3d-manager-v1.49.0`, read only (the tw-stock-demo code it wraps is at `~/src/gitrepo/personal/tw-stock-demo`, branch `v0.0.21` @ `4794e81`, read only)
**Intent approved:** operator, 2026-12-09
**Intent approval words:** "can you have fable/neon review, and send me intents for approval"
**Reviewer role:** blind, read-only; do not read other reviewers' output; change no files

## What to review

`docs/plans/tw-stock-demo-v0.0.21-child-c-demo-host-one-command-install.md` (rev 1) — a script on the operator's Mac
that checks out an exact commit on the demo host over ssh, runs `bootstrap.sh install|check` under sudo through
`ssh -t` (operator types passwords), deploys as the deployer, optionally runs backup + restore drill and a public port
probe, and prints a PASS/FAIL/SKIP summary. Risk: medium (drives a root install on a customer-facing host). Context:
child A and child B specs (`docs/plans/tw-stock-demo-v0.0.21-child-a-demo-host-infra.md`, `…-child-b-demo-host-undo.md`)
and the landed code in tw-stock-demo `deploy/demo-host/`.

## Files

| File | Change |
|---|---|
| `docs/plans/tw-stock-demo-v0.0.21-child-c-demo-host-one-command-install.md` | read only (review this) |
| tw-stock-demo `deploy/demo-host/*`, `Makefile`, `tests/test_demo_host.py` | read only (context) |

## Questions

1. **Root-step integrity:** can a root step run on code other than the named commit (race between checkout and
   install, hooks, submodules, `.git` config on the VM, a symlinked dir, fetch of a moved tag)? Is the HEAD re-check
   enough?
2. **Passwords and injection:** any path for the sudo or Grafana password to reach an argument, env, file, pipe or log?
   Is every value placed in an ssh command string validated or quoted correctly (remote shell re-parses it)? ssh
   option injection via host?
3. **Failure handling:** stop-on-first-failure across ssh exit codes (ssh's own 255 vs remote), partial phases,
   summary truthfulness; re-run safety on an installed host.
4. **Drills and probe:** dump-name parse from `backups` output robust? Can the wrapper ever touch the live database?
   Is the public probe meaningful (ports, timeouts, false PASS)?
5. **Tests and Acceptance:** is the stub harness faithful to the real scripts; each `must_not` guarded by a named
   mutant; intents true to the checks; missing tests; Files and Contract readers complete; bash 3.2 compatibility.

## Output

Findings tagged `BLOCKING | SHOULD FIX | NIT` with section and a one-line fix; verdict `READY`, `READY WITH FIXES` or
`NEEDS REWORK`.
