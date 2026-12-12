# t-rex `v0.0.2` CI red after A1b-1: three pane tests fail on GitHub runners, pass locally

**Status:** LIVE-VERIFIED 2026-12-12 — CI green three runs in a row on Ubuntu and macOS at t-rex `96417514` (timing fix `d3e3ea5` plus the fd fix `96417514`)
**Priority:** P2 (proposed; Neon classifies) — CI red on `v0.0.2` blocks the next t-rex child; one failure may be a
real reporting gap (M3)
**Introduced by:** t-rex A1b-1 (`b7af761`, landed with `04dc0a2`)
**Should have been caught by:** offline test
**Introducing change reviewed:** yes (Neon, spec only)
**Live evidence:** 2026-12-12 · run 48923989115 · env github-actions-ubuntu+macos · scenario ci-gates-x3 · commit 96417514 · proves E2
**Evidence file:** [`docs/assets/2026-12-11-trex-ci-green-x3.txt`](../assets/2026-12-11-trex-ci-green-x3.txt)
**Fix commit:** `d3e3ea505e` (t-rex) (pane test timing) and `96417514` (inherited fds; SIGTERM failure now dumps frames and log)
**Residual:** the one macOS SIGTERM failure was never reproduced (0/30 traced runs, 0 in these 3); its cause is unproven. If it recurs, the permanent failure dump in `tests/pane.rs` shows why: append a Recurrence here.
**Fix spec:** [`docs/plans/t-rex-v0.0.2-fix-a1b1-ci-timing.md`](../plans/t-rex-v0.0.2-fix-a1b1-ci-timing.md) (LANDED `d3e3ea5`)
**Prior art:** not run — new code landed today; related: docs/bugs/2026-12-11-trex-tests-socket-path-too-long-under-long-tmpdir.md (different cause)

## What happened

t-rex CI run 48901112129 on `04dc0a2` (2026-12-11): `gates (ubuntu-latest)` and `gates (macos-latest)` both fail in
`cargo test --locked`, 23 of 25 `tests/pane.rs` passing on each. Locally (m4-air) the suite passes, including 8 runs
under 10 CPU hogs (0 failures).

1. `child_sees_only_fds_0_to_2`, both OSes, `tests/pane.rs:160`:
   `assertion left == right failed: {"pane":1,"status":{"code":0},"t":"pane_exited"}` — the fixture
   (`tests/fixtures/fdcheck.pl`) exits 0.2 s after printing; on a slower runner the server's pushed `pane_exited`
   arrives during the test's `snapshot()` reply, and the helper asserts every frame is `screen`. The protocol allows
   that push at any time (spec §3); the test client is wrong. **Proven from the CI message.**
2. `stalled_client_does_not_stall_reaping`, Ubuntu, `tests/pane.rs:345`:
   `assertion failed: c.wait_text(full, "REAP_READY", Duration::from_secs(15))` — `wait_text` polls a 1000×1000
   styled pane with full snapshots (about 130 MB of JSON each in a debug build). Too slow on the runner.
3. `sigterm_hangs_up_panes_and_cleans_up`, macOS, `tests/pane.rs:132` (`read()` → `Io(UnexpectedEof)`): one of
   `pane_exited`, `pane_exited`, `bye` never arrived. **Hypothesis, not reproduced:** `Engine::orderly_shutdown`
   waits a fixed 2600 ms for `live_count() == 0`; the SIGHUP-ignoring pane is SIGKILLed at about 2.05 s (lifecycle
   50 ms tick) and reaped on a later tick. On a loaded runner, past 2.6 s the server sends `bye` without that pane's
   `pane_exited`, which breaks M3 ("reaps every pane, reports them"). The pane is still killed.

## Fix options (for triage)

- Test client: buffer pushed `pane_exited` frames instead of asserting inside `snapshot()`/`request()`; tests that
  expect a push read from that buffer.
- Test 5: wait for readiness via a marker file written by the fixture, not by polling snapshots of the 1000×1000 pane.
- Server: orderly exit waits for the lifecycle thread to report every pane reaped (bounded, e.g. 5 s after SIGKILL)
  before queuing `bye`, instead of a fixed 2.6 s; a test forces a slow reap to prove it.

## Fix

Landed t-rex `d3e3ea505e8c7cf96c17ee866a99d8399c9c3df7` (dispatch `trex-v002-fix-a1b1-ci-timing`, spec rev 2). Shutdown
wait is `kill_after() + 3000 ms`; three fixtures idle after printing; the test client buffers pushed `pane_exited`;
the stalled-client test waits on a marker file. Verified on m4 in the land TMPDIR (98 chars): fmt, clippy, all tests,
deny green; pane suite 10/10; new test 1 30/30 after correction 2 (it raced on pane B's pid); mutants N1, N3, N4
caught; no orphan. Local measurement: the 1000x1000 marker takes 3.24 s, one snapshot 3.79 s. CI run 48909206791.

## Recurrence (CI run 48909206791 on `d3e3ea5`, 2026-12-11)

Both OSes still red, 27/28 (Ubuntu) and 26/28 (macOS):

- `child_sees_only_fds_0_to_2` (both): a different, real cause, now visible because the fixture idles: inherited
  descriptors leak into panes. Reproduced on m4 with one extra open descriptor. Captured separately:
  `docs/bugs/2026-12-11-trex-serve-leaks-inherited-fds-into-panes.md`.
- `sigterm_hangs_up_panes_and_cleans_up` (macOS, `pane.rs:153`): the second `next_exit()` got `bye`, so one pane's
  `pane_exited` was still missing with the 5 s wait. The fixed-deadline hypothesis (root cause 1) was wrong or
  incomplete. Not reproduced locally (3/3 pass with and without extra descriptors). Needs investigation with CI-side
  evidence (which pane's exit is missing, server log).
- `stalled_client_does_not_stall_reaping` passed on Ubuntu (marker-file wait held).

## Investigation (2026-12-11, macOS CI diagnostic branch, deleted afterwards)

Throwaway branch `diag/sigterm-exit-report` (from `d3e3ea5`) traced every shutdown step to stderr and made the
SIGTERM test dump all frames and the server log on failure. macos-latest, full pane suite per run (fd test skipped):
run 48911704120, 10 runs: SIGTERM test passed 10/10 (an unrelated test failed: the first trace used `eprintln!`,
which panics on the closed stderr that `sighup_with_closed_stderr_keeps_serving` creates); run 48912374740, 20 runs:
0/20 failures. So 0 in 30 with tracing; the one CI failure on `d3e3ea5` is not reproduced and its cause is unknown.
A clean local trace shows the expected order: pane 1 reaped 102 ms, pane 2 SIGKILL 2075 ms and reaped 2135 ms, both
exits written, `bye` at 2165 ms.

Next: keep the frame-and-log dump on failure in `sigterm_hangs_up_panes_and_cleans_up` permanently (no trace lines),
so the next failure carries its own evidence; ride it with the fd-leak fix and watch CI.

