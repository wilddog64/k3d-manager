# Review brief: t-rex window reload (spec)

**Status:** READY for review, 2026-12-24
**Intent approved:** operator, 2026-12-24
**Approval words:** "yes" (the four checks of the two t-rex specs)
**Role:** blind, read-only review of a spec. Change no file. Do not run `make test`, `cargo test` or any full test suite.

Read `docs/plans/t-rex-v0.0.2-child-e1-reload-window.md` in this repository and the code it names in the t-rex repository
(`~/src/gitrepo/personal/t-rex`, branch `v0.0.2`, commit `6aa16ee`): `src/client/attach.rs`, `src/client/terminal.rs`,
`src/client/session.rs`, `src/client/keys.rs`, `src/client/spawn.rs`, `src/wire.rs`, `src/server/`, `src/main.rs`.

Answer these questions, each finding with file and line, what goes wrong, a concrete example, and blocking or not:

1. Does the reload lose or leak anything: a pane, a key typed during the reload, a file descriptor, a child process, a signal setting, the state of the terminal?
2. The input thread waits in `event::read()` at the moment of `exec`, and `watch_terminal` runs beside it. Can they do harm before, during or after a failed `exec`?
3. Is `attach --check` really free of effects on the server and on a second attached client?
4. Is a fact in the spec wrong, or does a test in the list pass without checking its point?
5. Is there a simpler way with the same result?

End with one line: `VERDICT: READY`, `VERDICT: READY WITH FIXES` or `VERDICT: NOT READY`.

## Files

- `docs/plans/t-rex-v0.0.2-child-e1-reload-window.md` (read only)
