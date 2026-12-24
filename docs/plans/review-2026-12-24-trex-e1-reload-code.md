# Review brief: t-rex window reload (code)

**Status:** READY for review, 2026-12-24
**Intent approved:** operator, 2026-12-24
**Approval words:** "yes" (the four checks of the two t-rex specs)
**Role:** blind, read-only review of a code change. Change no file. Do not run `make test`, `cargo test` or any full test suite: they have run.

The change is the last commit of the worktree `~/.local/share/k3d-manager/worktrees/v0.0.1/trex-e1-luna` (`git -C <worktree> show HEAD`).
Its plan is `docs/plans/t-rex-v0.0.2-child-e1-reload-window.md` in this repository. One person wrote the code and the
tests, so trust neither.

Answer these questions, each finding with file and line, what goes wrong, a concrete example, and blocking or not:

1. `ReloadCheck`, `end_check` and `watch_terminal`: is there a way to leave the check or its children running, to signal a process that is not ours, or to block the main loop?
2. The moment between a good check and `exec`, and a failed `exec`: is a key, a stop signal, the mouse mode or the terminal state lost?
3. `join_server`: can a retry start a second server, wait too long, or hide a real error? Did the first start (no server yet, last pane gone) change its behaviour?
4. `session.rs`: does the reload key behave like the detach key in each mode, with a paste behind it, during a drag, and after the last pane ended? Can it reach a pane?
5. `src/client/reload.rs` and its rule in `tests/static_scan.rs`: the operator approved exactly two program starts there. Is there a way to start something else that the rule does not see?
6. Does a test in `tests/attach.rs` pass without checking its point, or can it fail by chance on a slow machine?

End with one line: `VERDICT: READY`, `VERDICT: READY WITH FIXES` or `VERDICT: NOT READY`.

## Files

- `docs/plans/t-rex-v0.0.2-child-e1-reload-window.md` (read only)
