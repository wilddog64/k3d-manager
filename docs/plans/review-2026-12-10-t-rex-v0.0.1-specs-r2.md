# Blind review brief (round 2) — t-rex v0.0.1 children A and B, rev 2

**Status:** review brief, 2026-12-10
**Repo / branch:** `k3d-manager`, `k3d-manager-v1.50.0`, read only
**Intent approved:** operator, 2026-12-10
**Intent approval words:** "Can we get started with t-rex", then "t-rex should provide an interface to allow integration with different agents and not tightly couple with k3d-manager. Treat k3d-manager as its first contract client" (round-2 blind review of the redesign, before intents)
**Reviewer role:** blind, read-only; do not read other reviewers' output; change no files

## What to review

Rev 2 of `docs/plans/t-rex-v0.0.1-child-a-dispatch-open-json.md` and `docs/plans/t-rex-v0.0.1-child-b-tui-scaffold.md`
(parent `docs/plans/t-rex-v0.0.1-live-agent-view.md`). The design changed: t-rex now owns a versioned source protocol
`t-rex/v1` and runs configured sources; k3d-manager provides the first source through a new adapter
`bin/k3dm-trex-source`.

## Check especially

- Coupling: does anything in child B still assume k3d-manager (names, paths, fields, behaviour)? Is t-rex/v1 general
  enough for other agents (Claude Code hooks, Codex, Pi with OSC 7501) without breaking changes, and is its versioning
  rule sound?
- Child A: the adapter's state mapping against real ledger events (`codex_exit`, `agent_exit`, `land_refused`,
  `resume` in `bin/k3dm-codex-dispatch`), the nine `open --json` keys and coercions, the per-repo guard in
  `scripts/lib/waiting_queue.py` `prs()` and its effect on existing callers and tests, whether tests 1-12 can fail.
- Child B: the config permission rule (owner, mode, directory) on macOS and Linux; process-group kill without `unsafe`;
  thread/mpsc refresh and terminal restore; sanitizer coverage; whether each `must_not` is red on its named mutant;
  anything a worker without access to k3d-manager cannot do from the spec alone.
- Missing items in Files, Regression tests, Contract readers, Proof owed or What NOT to Do.

## Output

Verdict per child: READY / READY WITH FIXES / NEEDS REWORK, then numbered findings (BLOCKING / SHOULD / NIT) with the
file:line evidence you checked.

## Files

Read only: the three specs, `bin/k3dm-codex-dispatch`, `scripts/etc/projects.list`,
`scripts/tests/bin/codex_dispatch_project.bats`, `scripts/lib/waiting_queue.py`, `scripts/tests/bin/test_waiting_queue.py`,
`bin/k3dm-waiting`, `bin/k3dm-vectordb-metrics`, `docs/bugs/2026-12-07-codex-dispatch-project-p2-p4-fail-under-bash32.md`,
`docs/bugs/2026-11-17-open-count-ignores-linked-review-role.md`.
