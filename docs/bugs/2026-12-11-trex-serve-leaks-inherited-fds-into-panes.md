# t-rex `serve` passes inherited file descriptors to every pane's shell

**Status:** OPEN — captured, not triaged
**Priority:** P2 (proposed; security finding, never below P2 — security track)
**Introduced by:** t-rex A1b-1 (`b7af761`)
**Should have been caught by:** offline test
**Introducing change reviewed:** yes (Neon, spec only)
**Waiting on:** operator decision — since 2026-12-11
**Prior art:** none above threshold (exact slug and `fds_0_to_2` / CLOEXEC grep; only the CI-red doc mentions the test)

## What happened

t-rex CI run 48909206791 on `d3e3ea5` (2026-12-11): `child_sees_only_fds_0_to_2` fails on ubuntu-latest and
macos-latest at `tests/pane.rs:560` (`wait_text(p, "FD_OK", 2 s)`); after `d3e3ea5` the fixture idles, so the pane
printed `FD_BAD`, not nothing. Before `d3e3ea5` the same test failed differently (the fixture exited), which hid this.

Reproduced on m4 (2026-12-11, t-rex `d3e3ea5`, macOS):

- `cargo test --locked --test pane -- --exact child_sees_only_fds_0_to_2` → ok.
- `bash -c 'exec 7</dev/null; cargo test … child_sees_only_fds_0_to_2'` → FAILED at `pane.rs:560`.

So any descriptor that the process starting `t-rex serve` holds open without close-on-exec reaches every pane shell
(GitHub runners hold such descriptors; a user's terminal or launcher may too). That breaks A1b-1's "children start
clean (fds 0-2 only)" rule and gives pane programs access to whatever the launcher had open.

## Fix options (for triage)

- `serve` at start-up marks every descriptor above 2 that it does not own close-on-exec (enumerate `/dev/fd`), or
  closes them; must stay within `#![forbid(unsafe_code)]` (no `pre_exec`), so check what the pinned `nix 0.32` offers
  safely.
- Regression test: start the server with an extra inherited descriptor (as the reproduction) and assert `FD_OK`.
