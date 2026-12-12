# Fable blind review — t-rex A1b-1 CI-red fix spec rev 1 (2026-12-11)

**Reviewer:** Fable (in-session subagent, read-only, no cargo; Neon unavailable: agy 429 quota)
**Spec:** [`docs/plans/t-rex-v0.0.2-fix-a1b1-ci-timing.md`](../plans/t-rex-v0.0.2-fix-a1b1-ci-timing.md) rev 1, against t-rex `04dc0a2`
**Verdict:** NOT READY (three blocking). Folded into rev 2 (table at the end of the spec). Both worktrees unchanged.

## BLOCKING

- B1 Test 2 is green on today's server: `04dc0a2` has no kill-after knob (`session.rs:473` hard-codes 2 s), so with
  the env set the pre-fix server still kills at about 2.05 s, inside its 2600 ms wait. Red only against the
  fixed-deadline mutant; E1's "fails on today's server" cannot be shown.
- B2 Test 1 is red on fixed code too: a snapshot of an exited pane returns error `pane exited` (`:799-806`) or
  `unknown pane`, so `DONE` is unobservable. Use a live pane A and an exiting pane B.
- B3 Buffering alone does not fix `child_sees_only_fds_0_to_2`: `fdcheck.pl`, `sigcheck.pl`, `envcheck.pl` exit 0.2 s
  after printing; after reap the reply is a pushed exit then an error. Make the fixtures idle.

## SHOULD

- S1 The condvar adds nothing over the existing `live_count()==0` loop; the fix only widens the margin (550 to 950 ms).
  Use `kill_after() + 3000 ms`; raise the matching test waits (`pane.rs:645`, `:99`).
- S2 Test 2 must `wait_exit` before reading, or it hits the 3 s read timeout (`:119`).
- S3 Test 3's "alive at 1.5 s" repeats the race; assert a lower bound; add a mutant for the range check.
- S4 Root cause 3 unproven (PTY parsing of about 25 MB may itself be slow); measure first; `:436` uses the same polling.
- S5 The N1 mutant run orphans `ignore-hup.sh`; kill it in a drop guard.
- S6 Frames after `bye` are never written (writer breaks at `bye`); `try_send` at `:271`/`:286` drops exits and `bye`
  on a full queue — state as out of scope.

## Design check: sound

Every `Add` precedes `Shutdown` (barrier `:229-237`, `stopping` check `:352`); `queue_exit` runs before
`children.remove`; no lock inversion; the bound covers a `try_wait` that keeps failing.

## NIT

`next_exit()` should assert the frame type; three `Client` literals need the new field (`:121`, `:125`, `:274`);
misordering untested; must_not ids skip N2; Files redundant; read `kill_after()` once.
