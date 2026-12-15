# t-rex `tests/socket.rs` flakes: counter read races the accept thread, then a poisoned mutex fails a second test

**Status:** LIVE-VERIFIED 2026-12-12 — fixed in t-rex `04dc0a2`; CI on `04dc0a2` itself was red for other causes (pane timing, fds), and is green three runs in a row on Ubuntu and macOS at `96417514`, which contains this fix
**Priority:** P3 (proposed; Neon classifies)
**Introduced by:** t-rex A1a (`fe5e489f` + `361b1b11`, branch `v0.0.2`)
**Should have been caught by:** review
**Introducing change reviewed:** unknown
**Live evidence:** 2026-12-12 · run 48923989115 · env github-actions-ubuntu+macos · scenario ci-gates-x3 · commit 96417514 · proves fix
**Evidence file:** [`docs/assets/2026-12-11-trex-ci-green-x3.txt`](../assets/2026-12-11-trex-ci-green-x3.txt)
**Prior art:** docs/bugs/v1.6.0-bugfix-webhook-concurrent-job-race.md (0.708) — read, different root cause

## What happened

Found while verifying t-rex A1b-1 (m4-air, 2026-12-11, rustc 1.100.1). `cargo test --locked --test socket` fails
intermittently with two failures together:

```text
thread 'client_refuses_unsafe_dir_before_connecting' panicked at tests/socket.rs:102:5:
assertion `left == right` failed
  left: 0
 right: 1
thread 'listen_creates_owner_only_socket_and_restores_umask' panicked at tests/socket.rs:29:32:
called `Result::unwrap()` on an `Err` value: PoisonError { .. }
```

Rate: base t-rex `361b1b1` failed 1 of 30 runs (and again on run 23 of a later loop); the A1b-1 candidate failed 4 of
30 (the socket tests do not call the new code, so the difference is noise at this sample size).

Cause (read from the test, not yet proven by a fix): in `client_refuses_unsafe_dir_before_connecting` the accept thread
does `tx.send(())` and only then `C.fetch_add(1)` (`tests/socket.rs:93-94`). The main thread wakes on `recv_timeout`
and can read `C` (`:102`) before the increment. That test panics while holding `TEST_UMASK`, poisoning it, so the next
test's `TEST_UMASK.lock().unwrap()` (`:29`) fails too.

Test-only: production code is not involved. Effect: a red CI run or a failed `land` test gate needs a rerun.

## Fix options (for triage)

- Increment `C` before `tx.send(())`, and lock `TEST_UMASK` with `unwrap_or_else(|e| e.into_inner())` so one failure
  cannot cascade.

## Fix

**Fix commit:** `04dc0a21809bb325f66128f076b973886c417e13` (t-rex) (branch `v0.0.2`). Verified in the land environment:
`docs/assets/2026-12-11-t-rex-a1b1-verify-round3.txt` (land command green with the long TMPDIR; socket suite 0 of 30 failed).
