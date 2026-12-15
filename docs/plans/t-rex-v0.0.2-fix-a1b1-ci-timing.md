# t-rex v0.0.2 fix — A1b-1 CI red: shutdown reap margin, short-lived fixtures, slow readiness wait

**Status:** LIVE-VERIFIED 2026-12-12 — t-rex@d3e3ea50; offline mark recorded; CI green x3 Ubuntu + macOS at t-rex@96417514 (`docs/assets/2026-12-11-trex-ci-green-x3.txt`); rev 2, 2026-12-11 (Claude; Fable blind review NOT READY folded, table at end); intents approved (E1 rev 2 re-confirmed)
**Intent approved:** operator, 2026-12-11
Intent approval words: "approved both" (to "Do you approve intents E1 and E2 for the t-rex CI fix (from my previous message)?") — rev 1 wording. E1 rev 2 re-confirmed: "approved" (to "Do you approve that reworded E1 for the t-rex CI fix, so I can dispatch it to Luna?"), operator 2026-12-11.
**Bug:** [`docs/bugs/2026-12-11-trex-a1b1-ci-red-pane-tests-timing.md`](../bugs/2026-12-11-trex-a1b1-ci-red-pane-tests-timing.md) (P2 proposed)
**Review:** [`docs/assets/2026-12-11-t-rex-ci-fix-fable-review.md`](../assets/2026-12-11-t-rex-ci-fix-fable-review.md)
**Repo:** `wilddog64/t-rex`, branch `v0.0.2`, base `04dc0a2`
**Parent contract (inlined; the worker cannot read the parent):** A1b-1 M3: on SIGTERM the server hangs up every pane,
SIGKILLs any still alive 2 s later, sends one `pane_exited` per pane to the attached client, then `bye`, then exits 0
and removes its socket. A pushed `pane_exited` may arrive between any two reply frames. A `snapshot` of an exited pane
replies with error `pane exited` (`src/server/session.rs:799-806`), or `unknown pane` once it is removed.

## Root cause (from code at `04dc0a2`)

1. **Server margin (CI macOS `sigterm_hangs_up_panes_and_cleans_up`, EOF after two frames):** `orderly_shutdown`
   (`src/server/session.rs:238-241`) leaves its wait when `live_count() == 0` or after a fixed 2600 ms.
   `lifecycle_loop` SIGKILLs a HUP-ignoring pane 2 s after handling `Shutdown` (`:473`) and reaps on a later 50 ms tick.
   A stall over about 550 ms sends `bye` before that pane's `pane_exited`; the writer stops at `bye` (`close_after`),
   so the late exit is never written. Fits the evidence (`:647` passed, so the SIGKILL landed); not reproduced locally.
2. **Short-lived fixtures (CI both OSes `child_sees_only_fds_0_to_2`):** `fdcheck.pl`, `sigcheck.pl` and
   `envcheck.pl` exit 0.2 s after printing. On a slow runner the pane is reaped before `wait_text` sees the text; the
   next snapshot reply is a pushed `pane_exited` and then error `pane exited`, so the marker is unobservable. All
   three tests share the flake.
3. **Slow readiness (CI Ubuntu `stalled_client_does_not_stall_reaping`):** `wait_text(full, "REAP_READY", 15 s)` polls
   full snapshots of a 1000×1000 styled pane. Unproven whether the polling or the PTY output itself (about 25 MB) is
   the slow part; the worker measures it (Rules).

## Before You Start

- Work in the t-rex worktree on branch `v0.0.2` at `04dc0a2`; read this spec, `src/server/session.rs` (`:150-300`,
  `:425-545`, `:790-810`), `src/server/listen.rs:210-225`, `tests/pane.rs` in full and every fixture it names before
  editing.

## Change

- `src/server/session.rs`:
  - New `fn kill_after() -> Duration`: env `T_REX_SERVE_KILL_AFTER_MS` (test knob, same pattern as
    `T_REX_SERVE_WRITE_TIMEOUT_MS` at `src/server/listen.rs:218`); accepted 100–10000, else 2000. Read **once** when
    `lifecycle_loop` starts and used for the SIGKILL escalation instead of the literal 2 s at `:473`.
  - `orderly_shutdown`: keep the existing `live_count() == 0` polling loop; change only its deadline from 2600 ms to
    `kill_after() + 3000 ms`. The bound is reached only if a SIGKILLed child cannot be reaped, so normal shutdown
    timing is unchanged. All other ordering stays: pending exits, then `bye` with `close_after`, then the 500 ms wait.
- `tests/fixtures/fdcheck.pl`, `tests/fixtures/sigcheck.pl`, `tests/fixtures/envcheck.pl`: after printing, idle
  forever (`while (1) { select undef, undef, undef, 1; }`, as `full-screen.pl:14`) instead of exiting after 0.2 s.
- `tests/fixtures/reap-screen.pl`: after printing `REAP_READY`, create the file named by env `READY_FILE` if set.
- `tests/pane.rs`:
  - `Client` gains `pushed: VecDeque<Value>` (update the struct literals at `:121`, `:125`, `:274`). New
    `read_reply()`: reads frames, moves each `pane_exited` into `pushed`, returns the first other frame. `request` and
    `snapshot` use it. New `next_exit()`: pops `pushed` first, else reads; asserts `t == "pane_exited"`.
  - `stalled_client_does_not_stall_reaping`: pass `READY_FILE` and wait for that file (poll every 50 ms) instead of
    `wait_text(full, "REAP_READY")`. Timeout: the measured local time-to-marker × 4, at least 15 s, stated in a comment.
  - `snapshot_frames_never_exceed_max_frame` (`:436`, `:445`): if the measurement shows the same slow polling, apply the
    same marker-file wait; otherwise leave it.

## Files

- `src/server/session.rs`
- `tests/pane.rs`
- `tests/fixtures/*`

## New tests (`tests/pane.rs`)

1. `snapshot_tolerates_pushed_pane_exited` — pane A `cat.sh` (stays alive), pane B `exit3.sh` with `GO_FILE`. Create
   the go file; wait until B's pid is gone (`process_gone`) plus 100 ms; `all_text(A)` contains `READY` (the reply
   arrives after B's pushed `pane_exited`); then `next_exit()` returns B's `pane_exited`. Red on the pre-fix test
   client (snapshot asserts `screen`).
2. `sigterm_reports_late_killed_pane_before_bye` — server with `T_REX_SERVE_KILL_AFTER_MS=3000`; one HUP-ignoring pane
   (`ignore-hup.sh`), pid captured from its `READY <pid>` line and killed in a drop guard (no orphan on failure);
   SIGTERM; `s.wait_exit(Duration::from_secs(8))` returns `Some(0)` **first**, then read: that pane's `pane_exited`
   with `signal` 9, then `bye`; socket removed. Red against mutant N1 (old fixed 2600 ms deadline with the knob
   present). Control: the existing `sigterm_hangs_up_panes_and_cleans_up` (default kill-after) stays green.
3. `kill_after_knob_bounds` — with `T_REX_SERVE_KILL_AFTER_MS` set to `5`, `abc` and `20000`, a HUP-ignoring pane
   is not gone sooner than 1.9 s after SIGTERM (load cannot make that early) and is gone within 8 s. Red against
   mutant N4 (accept any parsed value: `5` kills at about 50 ms).

Changed existing tests: `child_sees_only_fds_0_to_2`, `child_signal_mask_empty_sigpipe_and_sighup_default`,
`pane_env_fixed_and_scrubbed` (fixtures now idle; test code unchanged unless a reader needs `next_exit()`),
`stalled_client_does_not_stall_reaping`, and `sigterm_hangs_up_panes_and_cleans_up` (raise its `wait_exit` at `:645`
from 5 s to 8 s and the server `Drop` wait at `:99` from 4 s to 8 s to match the new bound — these are the only timeout
changes allowed).

## Rules

- First, on `04dc0a2`, measure and paste: time from pane start to the `REAP_READY` text appearing in the PTY (marker
  file), and the time of one `all_text` on that pane, debug build. This decides root cause 3.
- Gates (paste output): `cargo fmt --check`; `cargo clippy --all-targets -- -D warnings`; `cargo test --locked`;
  `cargo deny check`; `cargo test --locked --test pane` 10 times in a row, all green; all of it again with `TMPDIR` set
  to a 70-character directory.
- No new crate, no `unsafe`, no other server timing or frame-order change. LF line endings.

## Definition of Done

- [ ] Measurement and all gates pass; output pasted.
- [ ] Each mutant below applied, its named test red, restored green (pasted); no stray `ignore-hup.sh` left after the
      N1 run (`pgrep -f ignore-hup.sh` empty, pasted).
- [ ] Last message lists every file changed; changes left uncommitted.

## What NOT to do

- Do not update `memory-bank/`, commit, push, open a PR or skip hooks.
- Do not change files outside `## Files`; do not raise any test timeout except the two named above.
- Do not change the 2 s default SIGKILL delay or remove the 500 ms completion wait.

## Contract readers

- New env `T_REX_SERVE_KILL_AFTER_MS`: reader `src/server/session.rs` (new), writers `tests/pane.rs` (tests 2, 3).
  Neighbouring knobs (grep 2026-12-11): `T_REX_SERVE_WRITE_TIMEOUT_MS` `src/server/listen.rs:218`, `tests/pane.rs:400`;
  `T_REX_SERVE_IDLE_SECS` `src/server/daemon.rs:24`, `tests/pane.rs:591`. No docs mention these knobs.
- `orderly_shutdown` caller: `src/server/daemon.rs:107` (unchanged).
- Fixture env `READY_FILE`: reader `tests/fixtures/reap-screen.pl`, writer `tests/pane.rs`; not scrubbed by the pane
  env filter (test-only, intended).

## Out of scope (stated)

- `try_send` at `src/server/session.rs:271` and `:286` drops exits and `bye` when the 16-frame queue is full at
  shutdown (a stalled client). A1b-1 accepted that for stalled clients; not changed here.

## Acceptance

```yaml
must:
  - id: M1
    text: On SIGTERM the attached client receives one pane_exited for every pane, including one SIGKILLed late, before bye, and the server exits 0 with its socket removed.
  - id: M2
    text: The test client accepts a pushed pane_exited between reply frames and hands it to the test that expects it.
  - id: M3
    text: The pane suite passes 10 runs in a row locally and in CI on ubuntu-latest and macos-latest.
must_not:
  - id: N1
    text: bye is sent while a pane is still unreported because the shutdown wait ends before the SIGKILL reap.   # mutant: deadline back to a fixed 2600 ms (knob kept) → test 2 red
  - id: N3
    text: The client drops or misorders a pushed pane_exited.   # mutant: read_reply discards pane_exited instead of buffering → test 1 red
  - id: N4
    text: The kill-after knob accepts a value outside 100-10000.   # mutant: accept any parsed u64 → test 3 red
evidence:
  - id: E1
    kind: offline
    proves: [M1, M2, N1, N3, N4]
    intent: "On my Mac, Claude shows each sabotaged copy is caught by its new test: the old fixed shutdown wait (a late-killed pane's exit report goes missing), a client that loses exit messages, and an unchecked kill timer; and the pane suite passes 10 runs in a row."
  - id: E2
    kind: live
    proves: [M3]
    intent: "On GitHub, t-rex CI on the pushed fix is green on both Ubuntu and macOS, which unblocks marking A1b-1 verified."
interface:
  - env T_REX_SERVE_KILL_AFTER_MS (test knob, 100-10000, default 2000)
```

## Review findings folded in (rev 1 → rev 2; Fable blind review, NOT READY)

| Finding | Verified | Fold |
|---|---|---|
| B1 test 2 green on today's server (no knob at `04dc0a2`) | yes (`:473` literal 2 s) | test 2 red against mutant N1; E1 reworded (re-confirm owed) |
| B2 test 1 red on fixed code (snapshot of exited pane errors) | yes (`:799-806`) | two panes: snapshot the live one while the other's exit is pushed |
| B3 buffering alone does not fix failure 1 | yes (three fixtures exit after 0.2 s) | fixtures idle after printing |
| S1 condvar only widens the margin to about 950 ms | yes (old loop already exits at `live_count()==0`) | condvar dropped; deadline `kill_after() + 3000 ms` |
| S2 test 2 hits the 3 s read timeout | yes (`:119`) | `wait_exit` first, then read |
| S3 test 3 timing race, no mutant | accepted | lower bound 1.9 s and upper 8 s; mutant N4 |
| S4 root cause 3 unproven | accepted | worker measures first; marker timeout from the measurement; `:436` conditional |
| S5 N1 mutant leaks an orphan | accepted | pid drop guard; `pgrep` check in DoD |
| S6 frames after bye never written; full queue drops | yes | root cause wording fixed; full-queue drop stated out of scope |
| NITs | accepted | `next_exit` asserts; struct literals named; kill_after read once; Files deduplicated; N2 gap kept (dropped in rev 1) |
