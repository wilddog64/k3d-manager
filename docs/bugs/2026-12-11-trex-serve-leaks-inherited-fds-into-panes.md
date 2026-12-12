# t-rex `serve` passes inherited file descriptors to every pane's shell

**Status:** LIVE-VERIFIED 2026-12-12 — fixed in t-rex `96417514` (`serve` closes every inherited descriptor ≥ 3 before anything else; spec `docs/plans/t-rex-v0.0.2-fix-serve-inherited-fds.md` rev 3); CI green three runs in a row on Ubuntu and macOS
**Priority:** P2 (proposed; security finding, never below P2 — security track)
**Introduced by:** t-rex A1b-1 (`b7af761`)
**Should have been caught by:** offline test
**Introducing change reviewed:** yes (Neon, spec only)
**Live evidence:** 2026-12-12 · run 48923989115 · env github-actions-ubuntu+macos · scenario ci-gates-x3 · commit 96417514 · proves E2
**Evidence file:** [`docs/assets/2026-12-11-trex-ci-green-x3.txt`](../assets/2026-12-11-trex-ci-green-x3.txt)
**Fix commit:** `96417514f6758f92b8e17c6e12757243625dceec` (t-rex) (branch `v0.0.2`); offline evidence: red on pre-fix `daemon.rs`, 15/15 stress, skip-close and metadata-filter mutants caught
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
