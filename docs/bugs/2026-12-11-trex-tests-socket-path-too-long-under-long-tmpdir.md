# t-rex socket and pane tests fail when `TMPDIR` is long: test socket paths pass macOS's 103-byte limit

**Status:** LIVE-VERIFIED 2026-12-12 — fixed in t-rex `04dc0a2`; CI on `04dc0a2` itself was red for other causes (pane timing, fds), and is green three runs in a row on Ubuntu and macOS at `96417514`, which contains this fix
**Priority:** P3 (proposed; Neon classifies)
**Introduced by:** t-rex A1a (`fe5e489f`, `tests/socket.rs`, `tests/wire.rs`); repeated by A1b-1 (`tests/pane.rs` harness)
**Should have been caught by:** review
**Introducing change reviewed:** unknown
**Live evidence:** 2026-12-12 · run 48923989115 · env github-actions-ubuntu+macos · scenario ci-gates-x3 · commit 96417514 · proves fix
**Evidence file:** [`docs/assets/2026-12-11-trex-ci-green-x3.txt`](../assets/2026-12-11-trex-ci-green-x3.txt)
**Prior art:** not run — same session as docs/bugs/2026-12-11-trex-socket-test-counter-read-races-accept-thread.md (different root cause)

## What happened

`bin/k3dm-codex-dispatch land` for t-rex A1b-1 (m4-air, 2026-12-11) runs the test command with
`TMPDIR=$run/state/tmp` (`bin/k3dm-codex-dispatch:1655`). 23 of 25 `tests/pane.rs` tests failed with
`server did not bind: t-rex serve: listener setup failed`.

The harness puts the runtime dir at `<tempdir>/runtime`, so the socket is
`~/.local/share/k3d-manager/worktrees/v0.0.1/trex-v002-a1b1-server-panes.run/state/tmp/.tmpXXXXXX/runtime/sock`
(121 bytes). `runtime::socket_path` (`src/runtime.rs:147-157`) correctly refuses anything over 103 bytes on macOS
(`PathTooLong`), and `t-rex serve` reports it as a listener setup failure.

Reproduced in the task worktree:

```text
TMPDIR=<run>/state/tmp  cargo test --test pane pane_echoes_input   -> FAILED (server did not bind)
TMPDIR=/tmp             cargo test --test pane pane_echoes_input   -> ok
TMPDIR=<run>/state/tmp  cargo test --test socket --test wire        -> 4+ socket tests panic
```

The production check is right (its message tells the user to set `T_REX_RUNTIME_DIR`); the test harnesses depend on
the length of `TMPDIR`. GitHub CI and an interactive shell (`/tmp` or `/var/folders/.../T/`) are short enough.

## Fix options (for triage)

- Test harnesses create their socket dirs with `tempfile::Builder::new().tempdir_in("/tmp")` (short on macOS and
  Linux), in `tests/pane.rs`, `tests/socket.rs` and `tests/wire.rs`; keep asserting the dir is under the test root.
- Fold with the socket-test race fix (same file).

## Fix

**Fix commit:** `04dc0a21809bb325f66128f076b973886c417e13` (t-rex) (branch `v0.0.2`). Verified in the land environment:
`docs/assets/2026-12-11-t-rex-a1b1-verify-round3.txt` (land command green with the long TMPDIR; socket suite 0 of 30 failed).
